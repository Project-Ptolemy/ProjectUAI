package dev.projectuai.relay.engine

import dev.projectuai.relay.protocol.PreviewFrame
import dev.projectuai.relay.protocol.PreviewPage
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.ByteArrayOutputStream

/**
 * Reads a provider's event stream while it is still arriving, so Roblox can show the
 * reply as it is written. This is a bounded copy for display only: the relay always
 * returns the provider's original bytes, and a preview problem never fails a reply.
 * The page format matches previewPage in bridge/inference.js.
 */
internal class LivePreview(private val maxTextChars: Int = 512 * 1024) {
    private class Frame(val seq: Long, val channel: String, val text: StringBuilder) { var sealed = false }

    private val lock = Any()
    private val frames = ArrayDeque<Frame>()
    private var seq = 0L
    private var released = 0L
    private var heldChars = 0
    private var stopped = false
    private var model: String? = null

    // Parser state belongs to the one thread that reads the provider's response.
    private val line = ByteArrayOutputStream(1024)
    private val event = StringBuilder()
    private var started = false
    private var ignored = false
    private var skippingLine = false
    private var sawText = false
    private var sawReasoning = false

    /** The provider sent its final event; only trailing usage can still follow. */
    @Volatile var finished = false
        private set

    val servedModel: String? get() = synchronized(lock) { model }

    /** What the provider sent most recently: [TEXT], [REASONING], or null before either. */
    @Volatile var channel: String? = null
        private set

    fun feed(bytes: ByteArray) {
        if (ignored) return
        for (byte in bytes) {
            val value = byte.toInt()
            if (!started) {
                if (value == ' '.code || value == '\r'.code || value == '\n'.code) continue
                started = true
                // A whole JSON reply has nothing to show early.
                if (value == '{'.code || value == '['.code || value == '<'.code) { ignored = true; return }
            }
            if (value == '\n'.code) endLine()
            else if (!skippingLine) {
                if (line.size() >= MAX_EVENT_BYTES) skipEvent() else line.write(value)
            }
        }
    }

    /** Frames after the client's cursor. A cursor also confirms everything before it. */
    fun page(after: Long): PreviewPage = synchronized(lock) {
        while (frames.isNotEmpty() && frames.first().seq <= after) drop()
        if (after > seq || released > after) return PreviewPage(after = after, cursor = seq, model = model, gap = true)
        val out = ArrayList<PreviewFrame>()
        var cursor = after
        var bytes = 0
        for (frame in frames) {
            if (out.size >= PAGE_FRAMES || bytes >= PAGE_BYTES) break
            // Text already handed out never changes, so a repeated page is identical.
            frame.sealed = true
            val text = frame.text.toString()
            out.add(PreviewFrame(frame.seq, frame.channel, text))
            cursor = frame.seq
            bytes += text.length * 3
        }
        PreviewPage(after = after, cursor = cursor, frames = out, model = model, limited = stopped && cursor == seq)
    }

    private fun drop() {
        val frame = frames.removeFirst()
        released = frame.seq
        heldChars -= frame.text.length
    }

    private fun add(channel: String, text: String) {
        if (text.isEmpty()) return
        this.channel = channel
        if (channel == TEXT) sawText = true else sawReasoning = true
        synchronized(lock) {
            if (stopped) return
            var from = 0
            while (from < text.length) {
                val last = frames.lastOrNull()
                val open = last?.takeIf { !it.sealed && it.channel == channel && it.text.length < FRAME_CHARS }
                val target = open ?: Frame(++seq, channel, StringBuilder()).also(frames::addLast)
                var to = minOf(text.length, from + FRAME_CHARS - target.text.length)
                // Keep both halves of an emoji in the same frame.
                if (to < text.length && text[to - 1].isHighSurrogate()) to += 1
                target.text.append(text, from, to)
                heldChars += to - from
                from = to
            }
            while (heldChars > maxTextChars && frames.size > 1) drop()
        }
    }

    private fun skipEvent() {
        line.reset()
        event.setLength(0)
        skippingLine = true
        synchronized(lock) { stopped = true }
    }

    private fun endLine() {
        if (skippingLine) { skippingLine = false; return }
        val text = line.toString(Charsets.UTF_8.name()).removePrefix("\uFEFF").removeSuffix("\r")
        line.reset()
        if (text.isEmpty()) { dispatch(); return }
        if (!text.startsWith("data:")) return
        val data = text.substring(5).removePrefix(" ")
        if (data == "[DONE]") { finished = true; return }
        if (event.length + data.length > MAX_EVENT_BYTES) { skipEvent(); skippingLine = false; return }
        if (event.isNotEmpty()) event.append('\n')
        event.append(data)
    }

    private fun dispatch() {
        if (event.isEmpty()) return
        val data = event.toString()
        event.setLength(0)
        val frame = try { JSON.parseToJsonElement(data) as? JsonObject } catch (_: Exception) { null } ?: return
        read(frame)
    }

    private fun read(frame: JsonObject) {
        val response = frame.obj("response")
        val served = frame.text("modelVersion") ?: frame.obj("message")?.text("model") ?: response?.text("model") ?: frame.text("model")
        if (!served.isNullOrBlank()) synchronized(lock) { model = served.take(MODEL_CHARS) }

        // Gemini sends whole parts and ends with a reason instead of [DONE].
        val candidates = frame.list("candidates")
        if (candidates != null) {
            val first = candidates.firstOrNull() as? JsonObject
            first?.obj("content")?.list("parts")?.forEach { part ->
                if (part is JsonObject) part.text("text")?.let { add(if (part.flag("thought")) REASONING else TEXT, it) }
            }
            if (!first?.text("finishReason").isNullOrEmpty()) finished = true
            return
        }
        if (!frame.obj("promptFeedback")?.text("blockReason").isNullOrEmpty()) finished = true

        when (frame.text("type")) {
            "response.output_text.delta" -> frame.text("delta")?.let { add(TEXT, it) }
            "response.reasoning_summary_text.delta", "response.reasoning_text.delta" -> frame.text("delta")?.let { add(REASONING, it) }
            "response.completed" -> { fillFromFinal(response); finished = true }
            "content_block_delta" -> frame.obj("delta")?.let { delta ->
                delta.text("text")?.let { add(TEXT, it) } ?: delta.text("thinking")?.let { add(REASONING, it) }
            }
            "message_delta" -> if (!frame.obj("delta")?.text("stop_reason").isNullOrEmpty()) finished = true
            "message_stop" -> finished = true
            // A refusal or cut-off is final too: keep the provider's own explanation
            // instead of reporting a dropped connection.
            "response.incomplete", "response.failed", "response.cancelled", "error" -> finished = true
        }
        if (frame["error"] is JsonObject || !frame.text("error").isNullOrEmpty()) finished = true
        frame.list("choices")?.forEach { choice -> if (choice is JsonObject) readChoice(choice) }
    }

    private fun readChoice(choice: JsonObject) {
        choice.obj("delta")?.let { delta ->
            val reasoning = REASONING_KEYS.firstNotNullOfOrNull { key -> delta[key]?.takeIf { it is JsonObject || it.asText() != null } }
                ?: choice["reasoning_content"] ?: choice["reasoning"]
            (reasoning?.asText() ?: (reasoning as? JsonObject)?.let { it.text("text") ?: it.text("thinking") })?.let { add(REASONING, it) }
            delta.text("content")?.let { add(TEXT, it) }
            delta.list("content")?.forEach { piece ->
                if (piece is JsonObject) {
                    val thought = piece.text("type") == "thinking" || piece.text("type") == "reasoning"
                    (if (thought) piece.text("thinking") ?: piece.text("text") else piece.text("text"))
                        ?.let { add(if (thought) REASONING else TEXT, it) }
                }
            }
        }
        if (!choice.text("finish_reason").isNullOrEmpty()) finished = true
    }

    /** Some gateways send only the final output. Never repeat text already shown. */
    private fun fillFromFinal(response: JsonObject?) {
        val hadText = sawText
        val hadReasoning = sawReasoning
        response?.list("output")?.forEach { item ->
            if (item !is JsonObject) return@forEach
            if (item.text("type") == "message" && !hadText) item.list("content")?.forEach { part ->
                if (part is JsonObject && part.text("type") == "output_text") part.text("text")?.let { add(TEXT, it) }
            }
            if (item.text("type") == "reasoning" && !hadReasoning) item.list("summary")?.forEach { part ->
                if (part is JsonObject) part.text("text")?.let { add(REASONING, it) }
            }
        }
    }

    private fun JsonObject.obj(key: String) = this[key] as? JsonObject
    private fun JsonObject.list(key: String) = this[key] as? JsonArray
    private fun JsonObject.text(key: String) = this[key]?.asText()
    private fun JsonObject.flag(key: String) = (this[key] as? JsonPrimitive)?.let { !it.isString && it.content == "true" } == true
    private fun JsonElement.asText() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

    companion object {
        const val TEXT = "text"
        const val REASONING = "reasoning"
        private const val PAGE_FRAMES = 128
        private const val PAGE_BYTES = 48 * 1024
        // Three UTF-8 bytes per character keeps every frame under the client's 8 KiB.
        private const val FRAME_CHARS = 2048
        private const val MODEL_CHARS = 300
        private const val MAX_EVENT_BYTES = 1024 * 1024
        private val REASONING_KEYS = listOf("reasoning_content", "reasoning", "thinking")
        private val JSON = Json { isLenient = false; ignoreUnknownKeys = true }
    }
}
