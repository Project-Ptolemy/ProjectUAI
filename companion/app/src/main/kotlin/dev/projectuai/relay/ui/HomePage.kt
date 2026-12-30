package dev.projectuai.relay.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.projectuai.relay.protocol.JobActivity
import dev.projectuai.relay.protocol.JobState
import dev.projectuai.relay.service.RelayState

@Composable
internal fun HomePage(ui: RelayUi, actions: RelayActions, openSettings: () -> Unit, openActivity: () -> Unit) {
    val view = ui.presentation
    var confirmStop by rememberSaveable { mutableStateOf(false) }

    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Spacer(Modifier.height(20.dp))
        RelayEmblem(view.mood, Modifier.size(168.dp))
        Spacer(Modifier.height(22.dp))
        Column(Modifier.widthIn(max = 420.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(view.title, Modifier.semantics { heading() }, fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.SemiBold,
                letterSpacing = (-0.6).sp, textAlign = TextAlign.Center)
            Text(view.detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                lineHeight = 21.sp, textAlign = TextAlign.Center)
        }
    }

    ui.activity.recent.filter { it.state == JobState.RUNNING }.take(3).forEach { LiveReply(it, ui.now) }

    Route(view)

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (!ui.running) {
            MainButton(if (ui.state is RelayState.Failed) "Try again" else "Start relay", Modifier.fillMaxWidth(),
                enabled = !ui.updatePending, onClick = actions.start)
            if (ui.state is RelayState.Failed) MainButton("Change port", Modifier.fillMaxWidth(), strong = false, onClick = openSettings)
        } else {
            if (ui.canOpenRoblox) MainButton("Open Roblox", Modifier.fillMaxWidth(), onClick = actions.openRoblox)
            MainButton("Stop relay", Modifier.fillMaxWidth(), strong = false) { if (ui.busy) confirmStop = true else actions.stop() }
        }
    }

    if (ui.installWaiting) Notice("An update is waiting", "Finish it in Android, or cancel it so new replies can start.",
        if (ui.install.phase == "confirmation_ready") "Continue installation" else "Cancel the update",
        if (ui.install.phase == "confirmation_ready") actions.install else actions.resumeRelay)
    else if (ui.updateReady) Notice("Version ${ui.update.version} is ready",
        if (ui.busy) "Install it when your reply is finished." else "It is downloaded and verified. Installing takes a few seconds.",
        if (ui.installAllowed) "Install update" else "Allow app updates", if (ui.installAllowed) actions.install else actions.allowInstall)

    if (!ui.checks.battery && !ui.batteryNoticeHidden) Notice("Android may stop long replies",
        "Let UAI Relay run in the background, so a reply can finish while you play.", "Allow", actions.allowBattery, actions.hideBatteryNotice)

    ui.activity.recent.firstOrNull { it.state != JobState.RUNNING }?.takeIf { ui.running && !ui.busy }?.let { latest ->
        Section("Last reply") { JobRow(latest, ui.now, onClick = openActivity) }
    }

    if (ui.token.isEmpty()) FirstSteps(ui.running)
    else if (view.mood == Mood.WAITING) Text("Not connecting? In Project UAI open Cowork, set Relay to Auto, then tap Scan now.",
        Modifier.fillMaxWidth().padding(horizontal = 12.dp), style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
        color = LocalRelayColors.current.quiet, lineHeight = 18.sp)

    if (confirmStop) AlertDialog(
        onDismissRequest = { confirmStop = false },
        title = { Text("Stop during a reply?") },
        text = { Text("Stopping now ends the reply. It is not sent again.") },
        confirmButton = { TextButton(onClick = { confirmStop = false; actions.stop() }) { Text("Stop relay") } },
        dismissButton = { TextButton(onClick = { confirmStop = false }) { Text("Keep running") } },
    )
}

/** What the provider is doing right now. Only the model's name and sizes, never the text. */
@Composable
private fun LiveReply(job: JobActivity, now: Long) {
    val colors = LocalRelayColors.current
    Panel(color = colors.brandSoft, line = colors.brandLine) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(jobTitle(job), style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(jobSummary(job) + if (job.receivedBytes > 0) "  ·  ${dataSize(job.receivedBytes)}" else "",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Text(elapsed(now - job.startedAt), fontSize = 20.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.primary,
                style = MaterialTheme.typography.titleMedium.copy(fontFeatureSettings = "tnum"))
        }
    }
}

/** Roblox, this phone and the AI provider in order, so a break is easy to place. */
@Composable
private fun Route(view: RelayPresentation) {
    val good = LocalRelayColors.current.good
    val idle = MaterialTheme.colorScheme.outline
    val bad = MaterialTheme.colorScheme.error
    val working = view.mood == Mood.WORKING
    val relay = when (view.mood) {
        Mood.OFF -> idle
        Mood.FAILED -> bad
        Mood.PAUSED -> LocalRelayColors.current.brand
        else -> good
    }
    val roblox = if (view.connected) good else idle
    val provider = when (view.providerLabel) {
        "Replying" -> LocalRelayColors.current.brand
        "Last one failed" -> bad
        "Replied" -> good
        else -> idle
    }
    Panel {
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).padding(horizontal = 8.dp, vertical = 16.dp)) {
            Stop("Roblox", view.robloxLabel, roblox, null, if (view.connected) good else null, Modifier.weight(1f))
            Stop("Relay", view.relayLabel, relay, if (view.connected) good else null, if (working) LocalRelayColors.current.brand else null, Modifier.weight(1f))
            Stop("AI provider", view.providerLabel, provider, if (working) LocalRelayColors.current.brand else null, null, Modifier.weight(1f), last = true)
        }
    }
}

@Composable
private fun Stop(name: String, value: String, dot: Color, before: Color?, after: Color?, modifier: Modifier, last: Boolean = false) {
    val line = MaterialTheme.colorScheme.outlineVariant
    Column(modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f).height(2.dp).background(if (name == "Roblox") Color.Transparent else before ?: line))
            Box(Modifier.padding(horizontal = 6.dp).size(12.dp).background(dot, CircleShape))
            Box(Modifier.weight(1f).height(2.dp).background(if (last) Color.Transparent else after ?: line))
        }
        Text(name, style = MaterialTheme.typography.labelMedium, color = LocalRelayColors.current.quiet, textAlign = TextAlign.Center)
        Text(value, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)
    }
}

@Composable
private fun FirstSteps(running: Boolean) {
    Section("First time here") {
        Step("1", "Start the relay", if (running) "Done. It stays on in the background." else "Tap Start relay above.", running)
        RowLine()
        Step("2", "Run Project UAI in Roblox", "Use the same phone. The script finds the relay and pairs by itself.")
        RowLine()
        Step("3", "Send a message", "Replies come back in your Roblox chat.")
    }
}

@Composable
private fun Step(number: String, title: String, detail: String, done: Boolean = false) {
    Row(Modifier.fillMaxWidth().padding(16.dp).semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(if (done) "✓" else number, Modifier.widthIn(min = 18.dp), style = MaterialTheme.typography.titleMedium,
            color = if (done) LocalRelayColors.current.good else MaterialTheme.colorScheme.primary, textAlign = TextAlign.Center)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = LocalRelayColors.current.quiet, lineHeight = 17.sp)
        }
    }
}
