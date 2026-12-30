package dev.projectuai.relay.ui

import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.JobActivity
import dev.projectuai.relay.protocol.JobState
import dev.projectuai.relay.service.RelayState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RelayPresentationTest {
    private val running = RelayState.Running(8790, "instance", true, 1)
    private fun view(state: RelayState = running, activity: ActivitySnapshot = ActivitySnapshot(), lastClientAt: Long = 0, updatePending: Boolean = false) =
        relayPresentation(state, activity, lastClientAt, now = 100_000, updatePending = updatePending)
    private fun job(state: String, stage: String = "receiving", status: Int = 200, error: String? = null, model: String = "") =
        JobActivity("id", "provider.test", state, stage, 1, 0, 0, status, error, model)

    @Test fun stoppedRelayNeverReportsOldClientContactAsConnected() {
        val view = view(RelayState.Stopped, lastClientAt = 99_000)
        assertEquals(Mood.OFF, view.mood)
        assertEquals("Off", view.relayLabel)
        assertEquals("Not connected", view.robloxLabel)
        assertFalse(view.connected)
    }

    @Test fun listenerWithoutAuthenticatedContactStillWaitsForRoblox() {
        val view = view()
        assertEquals(Mood.WAITING, view.mood)
        assertEquals("On", view.relayLabel)
        assertEquals("Waiting", view.robloxLabel)
        assertFalse(view.connected)
    }

    @Test fun recentContactExpiresWithoutPretendingTheRelayStopped() {
        val recent = view(lastClientAt = 55_000)
        assertEquals(Mood.CONNECTED, recent.mood)
        assertTrue(recent.connected)
        val stale = view(lastClientAt = 54_000)
        assertEquals(Mood.WAITING, stale.mood)
        assertEquals("On", stale.relayLabel)
        assertEquals("Seen 46s ago", stale.robloxLabel)
        assertFalse(stale.connected)
    }

    @Test fun aReplyInProgressIsShownEvenWhileRobloxIsQuiet() {
        val busy = ActivitySnapshot(activeJobs = 1, acceptedJobs = 1, recent = listOf(job(JobState.RUNNING)))
        val view = view(activity = busy, lastClientAt = 1)
        assertEquals(Mood.WORKING, view.mood)
        assertEquals("Replying", view.providerLabel)
        assertFalse(view.connected)
        assertEquals("Working on 3 replies", view(activity = busy.copy(activeJobs = 3)).title)
    }

    @Test fun theProviderLabelFollowsTheLatestReply() {
        fun label(job: JobActivity) = view(activity = ActivitySnapshot(acceptedJobs = 1, recent = listOf(job))).providerLabel
        assertEquals("Not used yet", view().providerLabel)
        assertEquals("Replied", label(job(JobState.COMPLETED)))
        assertEquals("Last one failed", label(job(JobState.COMPLETED, status = 429)))
        assertEquals("Last one failed", label(job(JobState.FAILED, status = 0, error = "dns")))
    }

    @Test fun aTakenPortExplainsItselfInsteadOfLookingStopped() {
        val view = view(RelayState.Failed(8790))
        assertEquals(Mood.FAILED, view.mood)
        assertEquals("Port 8790 is taken", view.title)
        assertEquals("Not started", view.relayLabel)
    }

    @Test fun pendingInstallationDoesNotInviteMessagesEvenWhenRobloxIsConnected() {
        val view = view(lastClientAt = 99_000, updatePending = true)
        assertEquals(Mood.PAUSED, view.mood)
        assertEquals("Paused", view.relayLabel)
        assertEquals("Connected", view.robloxLabel)
        assertFalse(view.connected)
        assertEquals("Off", view(RelayState.Stopped, updatePending = true).relayLabel)
    }

    @Test fun onlyOwnedInstallationPhasesPauseTheRelay() {
        listOf("confirming", "confirmation_ready", "interrupted", "replacing").forEach {
            assertTrue(it, installationPausesRelay(it))
        }
        listOf("idle", "preparing", "permission", "waiting", "error").forEach {
            assertFalse(it, installationPausesRelay(it))
        }
    }

    @Test fun jobsNameTheModelAndSayWhatHappened() {
        assertEquals("claude-sonnet", jobTitle(job(JobState.RUNNING, model = "anthropic/claude-sonnet")))
        assertEquals("provider.test", jobTitle(job(JobState.RUNNING)))
        assertEquals("Thinking", jobSummary(job(JobState.RUNNING, "thinking")))
        assertEquals("Waiting for the first words", jobSummary(job(JobState.RUNNING, "connecting")))
        assertEquals("Your provider refused it (error 429)", jobSummary(job(JobState.COMPLETED, status = 429)))
        assertEquals(JobTone.BAD, jobTone(job(JobState.COMPLETED, status = 429)))
        assertEquals(JobTone.GOOD, jobTone(job(JobState.COMPLETED)))
        assertEquals(JobTone.QUIET, jobTone(job(JobState.CANCELLED)))
    }

    @Test fun timesAndSizesStayShort() {
        assertEquals(listOf("0s", "59s", "1m 00s", "2m 05s", "1h 02m"), listOf(-5L, 59_900L, 60_000L, 125_000L, 3_725_000L).map(::elapsed))
        assertEquals(listOf("0 B", "1023 B", "1 KB", "1.5 MB"), listOf(0L, 1023L, 1024L, 1_572_864L).map(::dataSize))
    }

    @Test fun portsAndroidReservesAreRefused() {
        listOf("", "0", "80", "1023", "65536", "x").forEach { assertNotNull(it, portProblem(it)) }
        listOf("1024", "8790", "65535").forEach { assertNull(it, portProblem(it)) }
    }
}
