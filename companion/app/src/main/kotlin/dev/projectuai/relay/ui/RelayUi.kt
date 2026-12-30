package dev.projectuai.relay.ui

import dev.projectuai.relay.data.Appearance
import dev.projectuai.relay.protocol.ActivitySnapshot
import dev.projectuai.relay.protocol.KiloCapability
import dev.projectuai.relay.service.RelayState
import dev.projectuai.relay.update.InstallState
import dev.projectuai.relay.update.UpdateState

/** What Android currently allows. Every item has a row in Settings that fixes it. */
internal data class DeviceChecks(val battery: Boolean = true, val notifications: Boolean = true, val exactAlarms: Boolean = true)

/** Everything the screens draw. They hold no service, so each state can be shown and tested alone. */
internal data class RelayUi(
    val state: RelayState = RelayState.Stopped,
    val activity: ActivitySnapshot = ActivitySnapshot(),
    val lastClientAt: Long = 0,
    val place: Long = 0,
    val now: Long = 0,
    val token: String = "",
    val port: Int = 8790,
    val autoStart: Boolean = true,
    val kiloEnabled: Boolean = true,
    val kilo: KiloCapability = KiloCapability(),
    val appearance: Appearance = Appearance.SYSTEM,
    val checks: DeviceChecks = DeviceChecks(),
    val batteryNoticeHidden: Boolean = false,
    val canOpenRoblox: Boolean = false,
    val canOfferTile: Boolean = false,
    val version: String = "",
    val update: UpdateState = UpdateState(),
    val install: InstallState = InstallState(),
    val installAllowed: Boolean = true,
    val automaticUpdates: Boolean = true,
    val lastChecked: Long = 0,
    val updatePending: Boolean = false,
    val log: List<String> = emptyList(),
) {
    val running get() = state is RelayState.Running
    val busy get() = activity.activeJobs > 0
    val presentation get() = relayPresentation(state, activity, lastClientAt, now, updatePending)
    val installWaiting get() = install.phase == "confirming" || install.phase == "confirmation_ready" || install.phase == "interrupted"
    val installing get() = install.phase == "preparing" || install.phase == "confirming" || install.phase == "replacing"
    val updateReady get() = update.phase == "ready" && !installWaiting && !installing
}

internal class RelayActions(
    val start: () -> Unit = {},
    val stop: () -> Unit = {},
    val openRoblox: () -> Unit = {},
    val setPort: (Int) -> Unit = {},
    val setAutoStart: (Boolean) -> Unit = {},
    val setKilo: (Boolean) -> Unit = {},
    val setAppearance: (Appearance) -> Unit = {},
    val copyToken: () -> Unit = {},
    val resetPairing: () -> Unit = {},
    val allowBattery: () -> Unit = {},
    val hideBatteryNotice: () -> Unit = {},
    val allowNotifications: () -> Unit = {},
    val allowAlarms: () -> Unit = {},
    val openAppSettings: () -> Unit = {},
    val addTile: () -> Unit = {},
    val checkUpdates: () -> Unit = {},
    val setAutomaticUpdates: (Boolean) -> Unit = {},
    val install: () -> Unit = {},
    val allowInstall: () -> Unit = {},
    val resumeRelay: () -> Unit = {},
    val openReleaseNotes: (String) -> Unit = {},
    val shareDiagnostics: () -> Unit = {},
    val copyDiagnostics: () -> Unit = {},
)
