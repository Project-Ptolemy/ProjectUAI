package dev.projectuai.relay

import android.os.Build
import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.service.RelayState

/** A report people can share when asking for help. Never message text, codes or keys. */
internal object Diagnostics {
    fun report(version: String, state: RelayState, port: Int, paired: Boolean, lastClientAgeSeconds: Long?, activity: ActivitySnapshot,
        battery: Boolean, notifications: Boolean, exactAlarms: Boolean, kilo: String, update: String, log: List<String>,
        phone: String = "${Build.MANUFACTURER} ${Build.MODEL}", android: String = "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"): String = buildString {
        appendLine("UAI Relay $version")
        appendLine("Phone: $phone, Android $android")
        appendLine("Relay: " + when (state) {
            is RelayState.Running -> "running on port ${state.port}"
            is RelayState.Failed -> "could not open port ${state.port}"
            RelayState.Stopped -> "stopped (port $port)"
        })
        appendLine("Roblox: " + (if (paired) "paired, " else "not paired, ") +
            (lastClientAgeSeconds?.let { "last contact ${it}s ago" } ?: "no contact since the relay started"))
        appendLine("Replies: ${activity.acceptedJobs} accepted, ${activity.activeJobs} active, ${activity.completedJobs} finished, " +
            "${activity.failedJobs} failed, ${activity.cancelledJobs} stopped")
        appendLine("Allowed: background ${yes(battery)}, notification ${yes(notifications)}, exact alarms ${yes(exactAlarms)}")
        appendLine("Kilo tunnel: $kilo")
        appendLine("Update: $update")
        if (activity.recent.isNotEmpty()) {
            appendLine()
            appendLine("Recent replies")
            activity.recent.take(12).forEach { job ->
                val seconds = if (job.finishedAt > 0) (job.finishedAt - job.startedAt).coerceAtLeast(0) / 1000 else null
                appendLine("- ${job.provider} ${job.model}: ${job.state}" + (if (job.status > 0) " ${job.status}" else "") +
                    (job.errorCode?.let { " ($it)" } ?: "") + (seconds?.let { ", ${it}s" } ?: "") + ", ${job.receivedBytes} bytes")
            }
        }
        appendLine()
        appendLine("Recent events")
        if (log.isEmpty()) appendLine("None") else log.asReversed().take(120).forEach(::appendLine)
    }.trimEnd()

    private fun yes(value: Boolean) = if (value) "yes" else "no"
}
