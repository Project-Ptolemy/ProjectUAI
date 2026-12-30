package dev.projectuai.relay.service

import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.JobActivity
import dev.projectuai.relay.protocol.JobState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class RelayStatusLineTest {
    private fun line(running: Boolean = true, paused: Boolean = false, activity: ActivitySnapshot = ActivitySnapshot(), lastClientAt: Long = 0) =
        relayStatusLine(running, paused, activity, lastClientAt, now = 200_000)
    private fun job(state: String, startedAt: Long, model: String = "") = JobActivity("id$startedAt", "provider.test", state, "receiving", startedAt, model = model)

    @Test fun followsTheConnection() {
        assertEquals("Starting UAI Relay", line(running = false).title)
        assertEquals("Open Roblox and run Project UAI", line().detail)
        assertEquals("Connected to Roblox", line(lastClientAt = 160_000).title)
        assertEquals("Return to Project UAI to reconnect", line(lastClientAt = 100_000).detail)
        assertEquals("Paused for an update", line(paused = true, lastClientAt = 199_000).title)
    }

    @Test fun aRunningReplyShowsItsModelAndStartTime() {
        val finished = job(JobState.COMPLETED, 50_000)
        val one = line(activity = ActivitySnapshot(1, 2, 1, recent = listOf(job(JobState.RUNNING, 150_000, "some-model"), finished)))
        assertEquals(RelayStatusLine("Working on your reply", "some-model", 150_000), one)
        val two = line(activity = ActivitySnapshot(2, 2, recent = listOf(job(JobState.RUNNING, 190_000), job(JobState.RUNNING, 150_000))))
        assertEquals(RelayStatusLine("Working on 2 replies", "provider.test", 150_000), two)
        assertEquals(0L, line(activity = ActivitySnapshot(0, 1, 1, recent = listOf(finished))).since)
    }

    @Test fun neverShowsPortsOrAddresses() {
        listOf(line(running = false), line(), line(lastClientAt = 1), line(lastClientAt = 199_000), line(paused = true)).forEach {
            assertFalse(it.toString(), Regex("127\\.0|port", RegexOption.IGNORE_CASE).containsMatchIn(it.title + it.detail))
        }
    }
}
