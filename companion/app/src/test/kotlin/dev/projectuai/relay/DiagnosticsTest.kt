package dev.projectuai.relay

import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.JobActivity
import dev.projectuai.relay.service.RelayState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DiagnosticsTest {
    private fun report(state: RelayState, activity: ActivitySnapshot = ActivitySnapshot(), age: Long? = null, log: List<String> = emptyList()) =
        Diagnostics.report("9.9.9", state, 8790, true, age, activity, battery = false, notifications = true, exactAlarms = true,
            kilo = "Kilo tunnel is off.", update = "idle", log = log, phone = "Test Phone", android = "15 (API 35)")

    @Test fun describesTheRelayPhoneAndRecentReplies() {
        val job = JobActivity("private-id", "provider.test", "failed", "receiving", 1_000, 13_000, 2048, 0, "timeout", "some-model")
        val text = report(RelayState.Running(8791, "private-instance", true, 1), ActivitySnapshot(0, 1, 0, 1, 0, listOf(job)), 12, listOf("first", "second"))
        listOf("UAI Relay 9.9.9", "Phone: Test Phone, Android 15 (API 35)", "Relay: running on port 8791", "Roblox: paired, last contact 12s ago",
            "Allowed: background no, notification yes", "- provider.test some-model: failed (timeout), 12s, 2048 bytes").forEach { assertTrue(it, it in text) }
        assertTrue(text.endsWith("second\nfirst"))
        assertTrue("identifiers stay out", "private-id" !in text && "private-instance" !in text)
    }

    @Test fun namesTheStateThatNeedsHelp() {
        assertTrue("Relay: could not open port 8790" in report(RelayState.Failed(8790)))
        assertTrue("no contact since the relay started" in report(RelayState.Stopped))
        assertEquals("None", report(RelayState.Stopped).lines().last())
    }
}
