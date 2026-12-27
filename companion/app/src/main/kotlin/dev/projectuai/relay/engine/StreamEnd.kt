package dev.projectuai.relay.engine

import okio.Buffer

/** Recognises a provider event stream whose final event has fully arrived. */
object StreamEnd {
    private const val TAIL = 4096L

    fun reached(buffer: Buffer): Boolean {
        val start = (buffer.size - TAIL).coerceAtLeast(0)
        val copy = Buffer()
        buffer.copyTo(copy, start, buffer.size - start)
        val tail = copy.readUtf8().replace("\r\n", "\n")
        if (!tail.endsWith("\n")) return false
        val events = tail.trimEnd('\n').split("\n\n").last().lines()
        // Chat Completions ends with [DONE], Messages with message_stop.
        return events.any { it == "data: [DONE]" || it == "data:[DONE]" || it == "event: message_stop" }
    }
}
