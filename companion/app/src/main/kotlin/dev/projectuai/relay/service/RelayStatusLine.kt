package dev.projectuai.relay.service

import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.JobState

/** How long after its last call Roblox still counts as connected. */
const val CLIENT_FRESH_MS = 45_000L

/** @param since when the current reply began, so Android can show a running timer; 0 for none. */
internal data class RelayStatusLine(val title: String, val detail: String, val since: Long = 0)

/** One plain sentence about the relay, for its notification and Quick Settings tile. */
internal fun relayStatusLine(running: Boolean, paused: Boolean, activity: ActivitySnapshot, lastClientAt: Long, now: Long): RelayStatusLine {
    val active = activity.recent.filter { it.state == JobState.RUNNING }
    return when {
        paused -> RelayStatusLine("Paused for an update", "Finish or cancel it in UAI Relay")
        !running -> RelayStatusLine("Starting UAI Relay", "This takes a moment")
        active.isNotEmpty() -> {
            val first = active.minBy { it.startedAt }
            RelayStatusLine(if (active.size > 1) "Working on ${active.size} replies" else "Working on your reply",
                first.model.ifEmpty { first.provider }, first.startedAt)
        }
        lastClientAt > 0 && now - lastClientAt <= CLIENT_FRESH_MS -> RelayStatusLine("Connected to Roblox", "Replies come back in your chat")
        lastClientAt > 0 -> RelayStatusLine("Waiting for Roblox", "Return to Project UAI to reconnect")
        else -> RelayStatusLine("Waiting for Roblox", "Open Roblox and run Project UAI")
    }
}
