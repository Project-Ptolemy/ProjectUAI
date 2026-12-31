package dev.projectuai.relay.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LivePreviewTest {
    private fun preview(vararg chunks: String, maxTextChars: Int = 512 * 1024) =
        LivePreview(maxTextChars).also { live -> chunks.forEach { live.feed(it.toByteArray()) } }

    private fun LivePreview.read(after: Long = 0) = page(after).frames.map { it.channel to it.text }

    @Test
    fun `reads chat completion text and reasoning split at any byte`() {
        val wire = ("data: {\"model\":\"served\",\"choices\":[{\"delta\":{\"reasoning_content\":\"Thinking\"}}]}\r\n\r\n" +
            ": keep-alive\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"Hé 👋\"}}]}\n\n" +
            "data: {\"choices\":[{\"delta\":{\"content\":\" there\"}}]}\n\n").toByteArray()
        for (size in 1..7) {
            val live = LivePreview()
            wire.toList().chunked(size).forEach { live.feed(it.toByteArray()) }
            assertEquals(listOf("reasoning" to "Thinking", "text" to "Hé 👋 there"), live.read())
            assertEquals("served", live.page(0).model)
            assertFalse(live.finished)
        }
    }

    @Test
    fun `reads Anthropic, Responses and Gemini events`() {
        val anthropic = preview("event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"model\":\"claude\"}}\n\n",
            "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"Plan\"}}\n\n",
            "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Done\"}}\n\n",
            "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\"}}\n\n")
        assertEquals(listOf("reasoning" to "Plan", "text" to "Done"), anthropic.read())
        assertEquals("claude", anthropic.page(0).model)
        val responses = preview("data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"Why\"}\n\n",
            "data: {\"type\":\"response.output_text.delta\",\"delta\":\"Answer\"}\n\n")
        assertEquals(listOf("reasoning" to "Why", "text" to "Answer"), responses.read())
        val gemini = preview("data: {\"modelVersion\":\"gemini\",\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"Hmm\",\"thought\":true},{\"text\":\"Yes\"}]}}]}\n\n")
        assertEquals(listOf("reasoning" to "Hmm", "text" to "Yes"), gemini.read())
    }

    @Test
    fun `a final copy fills only what never arrived as deltas`() {
        val final = "data: {\"type\":\"response.completed\",\"response\":{\"output\":[{\"type\":\"message\",\"content\":[{\"type\":\"output_text\",\"text\":\"Answer\"}]}]}}\n\n"
        assertEquals(listOf("text" to "Answer"), preview(final).read())
        assertEquals(listOf("text" to "Answer"), preview("data: {\"type\":\"response.output_text.delta\",\"delta\":\"Answer\"}\n\n", final).read())
    }

    @Test
    fun `recognises every provider's final event`() {
        listOf("data: [DONE]\n", "data: {\"type\":\"message_stop\"}\n\n", "data: {\"type\":\"response.completed\"}\n\n",
            "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"}}\n\n",
            "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n",
            "data: {\"candidates\":[{\"finishReason\":\"STOP\"}]}\n\n",
            "data: {\"promptFeedback\":{\"blockReason\":\"SAFETY\"}}\n\n",
            "data: {\"type\":\"response.incomplete\",\"response\":{\"status\":\"incomplete\"}}\n\n",
            "data: {\"type\":\"response.failed\",\"response\":{\"status\":\"failed\"}}\n\n",
            "event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\"}}\n\n",
            "data: {\"error\":{\"message\":\"upstream failed\",\"code\":502}}\n\n").forEach { assertTrue(it, preview(it).finished) }
        assertFalse(preview("data: {\"error\":null,\"choices\":[{\"delta\":{\"content\":\"a\"}}]}\n\n").finished)
        assertFalse(preview("data: {\"choices\":[{\"delta\":{\"content\":\"[DONE]\"},\"finish_reason\":null}]}\n\n").finished)
    }

    @Test
    fun `a repeated cursor returns the same frames and later text gets a new one`() {
        fun delta(text: String) = "data: {\"choices\":[{\"delta\":{\"content\":\"$text\"}}]}\n\n".toByteArray()
        val live = LivePreview()
        live.feed(delta("One")); live.feed(delta(" two"))
        val first = live.page(0)
        assertEquals(listOf("One two"), first.frames.map { it.text })
        live.feed(delta(" three"))
        val retry = live.page(0)
        assertEquals(first.frames, retry.frames.take(1))
        assertEquals(" three", retry.frames.last().text)
        val next = live.page(first.cursor)
        assertEquals(listOf(" three"), next.frames.map { it.text })
        assertTrue(next.frames.all { it.seq > first.cursor && it.seq <= next.cursor })
        val idle = live.page(next.cursor)
        assertTrue(idle.frames.isEmpty() && idle.cursor == next.cursor && !idle.gap)
    }

    @Test
    fun `pages and frames stay inside the client's limits`() {
        val live = LivePreview()
        val text = "漢😀".repeat(20_000)
        live.feed("data: {\"choices\":[{\"delta\":{\"content\":\"$text\"}}]}\n\n".toByteArray())
        val read = StringBuilder()
        var cursor = 0L
        while (true) {
            val page = live.page(cursor)
            if (page.frames.isEmpty()) break
            assertTrue(page.frames.size <= 128)
            assertTrue(page.frames.all { it.text.toByteArray().size <= 8192 && !it.text.first().isLowSurrogate() })
            page.frames.forEach { read.append(it.text) }
            cursor = page.cursor
        }
        assertEquals(text, read.toString())
    }

    @Test
    fun `dropped or skipped text is reported instead of joined`() {
        val dropped = preview(*Array(40) { "data: {\"choices\":[{\"delta\":{\"content\":\"${"x".repeat(1000)}\"}}]}\n\n" }, maxTextChars = 5000)
        assertTrue(dropped.page(0).gap)
        assertTrue(dropped.page(0).frames.isEmpty())
        val live = preview("data: {\"choices\":[{\"delta\":{\"content\":\"kept\"}}]}\n\n", "data: " + "y".repeat(1100 * 1024) + "\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"lost\"}}]}\n\n")
        assertEquals(listOf("text" to "kept"), live.read())
        assertTrue(live.page(0).limited)
        assertTrue(preview().page(4).gap)
    }

    @Test
    fun `whole replies and broken events have no preview`() {
        assertTrue(preview("  {\"choices\":[{\"delta\":{\"content\":\"no\"}}]}\n\n").read().isEmpty())
        assertTrue(preview("<html>\ndata: {\"choices\":[]}\n\n").read().isEmpty())
        assertEquals(listOf("text" to "ok"), preview("data: {broken\n\ndata: [1]\n\ndata: {\"choices\":[7,{\"delta\":{\"content\":\"ok\"}}]}\n\n").read())
    }
}
