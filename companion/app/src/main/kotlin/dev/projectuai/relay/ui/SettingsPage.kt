package dev.projectuai.relay.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.projectuai.relay.data.Appearance
import java.text.DateFormat
import java.util.Date

@Composable
internal fun SettingsPage(ui: RelayUi, actions: RelayActions) {
    var portOpen by rememberSaveable { mutableStateOf(false) }
    var pairingOpen by rememberSaveable { mutableStateOf(false) }
    var logOpen by rememberSaveable { mutableStateOf(false) }
    val locked = ui.busy || ui.updatePending

    PageTitle("Settings")

    UpdateSection(ui, actions)

    Section("Keep replies running") {
        Check("Run in the background", if (ui.checks.battery) "Android lets long replies finish." else "Android may stop a long reply while you play.",
            ui.checks.battery, actions.allowBattery)
        RowLine()
        Check("Notification", if (ui.checks.notifications) "Shows the connection and a running timer." else "Turn it on to see the connection and stop the relay from anywhere.",
            ui.checks.notifications, actions.allowNotifications)
        RowLine()
        Check("Quick recovery", if (ui.checks.exactAlarms) "The relay comes back soon if Android closes it." else "Allow alarms so the relay comes back sooner if Android closes it.",
            ui.checks.exactAlarms, actions.allowAlarms)
        RowLine()
        ToggleRow("Start with the phone", "After a restart. If you stopped the relay, it stays off.", ui.autoStart, onChange = actions.setAutoStart)
        if (ui.canOfferTile) {
            RowLine()
            SettingRow("Quick Settings tile", "Start or stop the relay without leaving Roblox.", actions.addTile) { RowValue("Add", action = true) }
        }
        RowLine()
        SettingRow("Android app settings", "Some phones also need Auto-start or Unrestricted battery there.", actions.openAppSettings) { RowValue("Open", action = true) }
    }

    Section("Appearance") {
        Segments(listOf("Phone", "Light", "Dark"), ui.appearance.ordinal) { actions.setAppearance(Appearance.entries[it]) }
    }

    Section("Connection") {
        SettingRow("Port", when {
            ui.busy -> "Finish the current reply before changing it."
            ui.updatePending -> "Finish or cancel the update before changing it."
            else -> "Project UAI must use the same one."
        }, { portOpen = true }, enabled = !locked) { RowValue(ui.port.toString()) }
        RowLine()
        SettingRow("Pairing", if (ui.token.isEmpty()) "Roblox pairs by itself when it connects." else "Saved. There is nothing to copy for normal use.",
            if (ui.token.isEmpty()) null else ({ pairingOpen = true })) {
            RowValue(if (ui.token.isEmpty()) "Not paired" else "Paired", good = ui.token.isNotEmpty())
        }
        if (ui.place > 0) {
            RowLine()
            SettingRow("Last Roblox place") { RowValue(ui.place.toString()) }
        }
        RowLine()
        ToggleRow("Kilo tunnel", if (ui.running) "${ui.kilo.message} Stop the relay to change this."
            else "Tries another connection after a free Kilo limit. Every connection still has its own limit.",
            ui.kiloEnabled, enabled = !ui.running && !locked, onChange = actions.setKilo)
    }

    Section("Help") {
        SettingRow("Share a report", "App version, phone model and recent events. No messages or keys.", actions.shareDiagnostics) { RowValue("Share", action = true) }
        RowLine()
        SettingRow("Copy the report", null, actions.copyDiagnostics) { RowValue("Copy", action = true) }
        RowLine()
        SettingRow("Recent events", if (ui.log.isEmpty()) "Nothing yet." else ui.log.last(), if (ui.log.isEmpty()) null else ({ logOpen = !logOpen })) {
            if (ui.log.isNotEmpty()) RowValue(if (logOpen) "Hide" else "Show", action = true)
        }
        if (logOpen) Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ui.log.asReversed().take(60).forEach {
                Text(it, fontFamily = FontFamily.Monospace, fontSize = 11.sp, lineHeight = 16.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }

    if (portOpen) PortDialog(ui, { portOpen = false }) { portOpen = false; actions.setPort(it) }
    if (pairingOpen) AlertDialog(
        onDismissRequest = { pairingOpen = false },
        title = { Text("Saved pairing") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("The private code ends in ${ui.token.takeLast(4)}. Reset it only if someone else could have copied it. Project UAI then pairs again by itself.")
                if (locked) Text("Finish the current reply or update before resetting.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextAction("Copy the private code", { actions.copyToken(); pairingOpen = false })
            }
        },
        confirmButton = { TextButton(onClick = { pairingOpen = false; actions.resetPairing() }, enabled = !locked) { Text("Reset pairing") } },
        dismissButton = { TextButton(onClick = { pairingOpen = false }) { Text("Close") } },
    )
}

@Composable
private fun Check(title: String, detail: String, allowed: Boolean, onAllow: () -> Unit) =
    SettingRow(title, detail, if (allowed) null else onAllow) { RowValue(if (allowed) "Allowed" else "Allow", action = !allowed, good = allowed) }

@Composable
private fun UpdateSection(ui: RelayUi, actions: RelayActions) {
    val update = ui.update
    val working = update.phase == "checking" || update.phase == "downloading"
    Section("Updates") {
        SettingRow("UAI Relay ${ui.version}", when {
            ui.install.detail.isNotBlank() -> ui.install.detail
            update.phase == "ready" -> "Version ${update.version} is downloaded and verified."
            update.phase == "downloading" && update.totalBytes > 0 -> "Downloading ${update.version}: ${dataSize(update.downloadedBytes)} of ${dataSize(update.totalBytes)}"
            update.phase == "idle" && ui.lastChecked > 0 ->
                "${update.detail} Checked ${DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(ui.lastChecked))}."
            else -> update.detail
        }, if (working || ui.installing || ui.installWaiting || ui.updateReady) null else actions.checkUpdates) {
            if (!working && !ui.installing && !ui.installWaiting && !ui.updateReady) RowValue(if (update.phase == "available") "Download" else "Check", action = true)
        }
        if (update.phase == "downloading" && update.totalBytes > 0) LinearProgressIndicator(
            progress = { (update.downloadedBytes.toFloat() / update.totalBytes).coerceIn(0f, 1f) },
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 16.dp))
        if (ui.updateReady || ui.installWaiting) Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (ui.updateReady) MainButton(if (ui.installAllowed) "Install ${update.version}" else "Allow app updates", Modifier.fillMaxWidth(),
                onClick = if (ui.installAllowed) actions.install else actions.allowInstall)
            if (ui.install.phase == "confirmation_ready") MainButton("Continue installation", Modifier.fillMaxWidth(), onClick = actions.install)
            if (ui.installWaiting) MainButton("Cancel the update", Modifier.fillMaxWidth(), strong = false, onClick = actions.resumeRelay)
        }
        RowLine()
        ToggleRow("Download updates by itself", "You always confirm the installation.", ui.automaticUpdates, onChange = actions.setAutomaticUpdates)
        RowLine()
        val notes = update.version ?: ui.version
        SettingRow("What's new in $notes", null, { actions.openReleaseNotes(notes) }) { RowValue("Read", action = true) }
    }
}

@Composable
private fun PortDialog(ui: RelayUi, onClose: () -> Unit, onApply: (Int) -> Unit) {
    var text by rememberSaveable { mutableStateOf(ui.port.toString()) }
    val problem = portProblem(text)
    fun apply() { if (problem == null) text.toIntOrNull()?.let { if (it == ui.port && ui.running) onClose() else onApply(it) } }
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text("Port") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("Set the same port in Project UAI under Cowork. The usual one is 8790." + if (ui.running) " The relay restarts to use it." else "")
                OutlinedTextField(value = text, onValueChange = { text = it.filter(Char::isDigit).take(5) }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    isError = problem != null, supportingText = { Text(problem ?: "On this phone only") }, label = { Text("Port") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { apply() })
            }
        },
        confirmButton = { TextButton(onClick = ::apply, enabled = problem == null) { Text("Save") } },
        dismissButton = { TextButton(onClick = onClose) { Text("Cancel") } },
    )
}
