package dev.projectuai.relay.ui

import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.JobActivity
import dev.projectuai.relay.protocol.JobState
import dev.projectuai.relay.service.CLIENT_FRESH_MS
import dev.projectuai.relay.service.RelayState

internal enum class Mood { OFF, FAILED, PAUSED, WAITING, CONNECTED, WORKING }

/** Status follows this service run's authenticated contact, never a saved token. */
internal data class RelayPresentation(
    val mood: Mood,
    val title: String,
    val detail: String,
    val relayLabel: String,
    val robloxLabel: String,
    val providerLabel: String,
    val connected: Boolean = false,
)

internal fun relayPresentation(state: RelayState, activity: ActivitySnapshot, lastClientAt: Long, now: Long, updatePending: Boolean): RelayPresentation {
    val running = state is RelayState.Running
    val fresh = lastClientAt > 0 && now - lastClientAt <= CLIENT_FRESH_MS
    val roblox = when {
        !running -> "Not connected"
        fresh -> "Connected"
        lastClientAt > 0 -> "Seen ${elapsed(now - lastClientAt)} ago"
        else -> "Waiting"
    }
    val latest = activity.recent.firstOrNull()
    val provider = when {
        running && activity.activeJobs > 0 -> "Replying"
        running && latest != null && failed(latest) -> "Last one failed"
        running && latest != null -> "Replied"
        else -> "Not used yet"
    }
    return when {
        updatePending -> RelayPresentation(Mood.PAUSED, "Paused for an update",
            "New replies wait until the update is installed or cancelled.", if (running) "Paused" else "Off", roblox, provider)
        state is RelayState.Failed -> RelayPresentation(Mood.FAILED, "Port ${state.port} is taken",
            "Another app is using it, so the relay could not start. Try again, or choose another port in Settings.", "Not started", roblox, provider)
        !running -> RelayPresentation(Mood.OFF, "Relay is off",
            "Start it, then play. Your replies keep coming while Roblox is open.", "Off", roblox, provider)
        activity.activeJobs > 0 -> RelayPresentation(Mood.WORKING,
            if (activity.activeJobs > 1) "Working on ${activity.activeJobs} replies" else "Working on your reply",
            "You can go back to Roblox. It appears in your chat.", "On", roblox, provider, connected = fresh)
        fresh -> RelayPresentation(Mood.CONNECTED, "Connected",
            "Send a message in Project UAI. Leave the relay on while you play.", "On", roblox, provider, connected = true)
        lastClientAt > 0 -> RelayPresentation(Mood.WAITING, "Roblox went quiet",
            "The relay is still on. Return to Project UAI and it reconnects.", "On", roblox, provider)
        else -> RelayPresentation(Mood.WAITING, "Waiting for Roblox",
            "Open Roblox and run Project UAI. It connects by itself.", "On", roblox, provider)
    }
}

internal fun installationPausesRelay(phase: String): Boolean =
    phase == "confirming" || phase == "confirmation_ready" || phase == "interrupted" || phase == "replacing"

private fun failed(job: JobActivity) = job.state == JobState.FAILED || job.state == JobState.COMPLETED && job.status !in 200..299

internal enum class JobTone { ACTIVE, GOOD, BAD, QUIET }

internal fun jobTone(job: JobActivity): JobTone = when {
    job.state == JobState.RUNNING -> JobTone.ACTIVE
    failed(job) -> JobTone.BAD
    job.state == JobState.COMPLETED -> JobTone.GOOD
    else -> JobTone.QUIET
}

/** The model that answered, or the provider when neither side named one. */
internal fun jobTitle(job: JobActivity): String = job.model.substringAfterLast('/').ifEmpty { job.provider }

internal fun jobSummary(job: JobActivity): String = when (job.state) {
    JobState.RUNNING -> when (job.stage) {
        "thinking" -> "Thinking"
        "writing" -> "Writing"
        "receiving" -> "Receiving the reply"
        else -> "Waiting for the first words"
    }
    JobState.COMPLETED -> if (job.status in 200..299) "Delivered to your chat" else "Your provider refused it (error ${job.status})"
    JobState.CANCELLED -> if (job.errorCode == "client_disconnected") "Stopped because Roblox disconnected" else "Stopped"
    else -> when (job.errorCode) {
        "dns" -> "Your provider's address was not found"
        "connection" -> "Could not reach your provider"
        "tls" -> "No secure connection to your provider"
        "timeout" -> "Your provider took too long"
        "response_limit" -> "The reply was too large"
        else -> "The connection broke. It was not sent again"
    }
}

internal fun elapsed(millis: Long): String {
    val seconds = millis.coerceAtLeast(0) / 1000
    return when {
        seconds < 60 -> "${seconds}s"
        seconds < 3600 -> "${seconds / 60}m ${(seconds % 60).toString().padStart(2, '0')}s"
        else -> "${seconds / 3600}h ${(seconds % 3600 / 60).toString().padStart(2, '0')}m"
    }
}

internal fun dataSize(bytes: Long): String = when {
    bytes < 1024 -> "$bytes B"
    bytes < 1024 * 1024 -> "${bytes / 1024} KB"
    else -> "${bytes / (1024 * 1024)}.${bytes % (1024 * 1024) * 10 / (1024 * 1024)} MB"
}

internal fun portProblem(text: String): String? {
    val value = text.toIntOrNull()
    return if (value == null || value !in dev.projectuai.relay.data.RELAY_PORTS) "Use a number from 1024 to 65535." else null
}
