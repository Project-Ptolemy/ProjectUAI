package dev.projectuai.relay.ui

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.os.PowerManager
import android.provider.Settings
import android.widget.Toast
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import dev.projectuai.relay.Diagnostics
import dev.projectuai.relay.R
import dev.projectuai.relay.RelayApp
import dev.projectuai.relay.data.Appearance
import dev.projectuai.relay.service.RelayService
import dev.projectuai.relay.service.RelayState
import dev.projectuai.relay.service.RelayTileService
import dev.projectuai.relay.service.Roblox
import dev.projectuai.relay.update.RelayUpdater
import kotlinx.coroutines.delay

internal enum class Page(val label: String, val icon: Int) {
    HOME("Home", R.drawable.ic_home), ACTIVITY("Activity", R.drawable.ic_activity), SETTINGS("Settings", R.drawable.ic_settings)
}

/** Connects the running service, saved settings and Android's own screens to the pages. */
@Composable
fun RelayScreen(app: RelayApp, appearance: Appearance, onAppearance: (Appearance) -> Unit, onInstall: () -> Unit, onAllowInstall: () -> Unit) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val settings = app.settings
    val updates = app.updates
    val state by RelayService.state.collectAsStateWithLifecycle()
    val pairedToken by RelayService.token.collectAsStateWithLifecycle()
    val place by RelayService.place.collectAsStateWithLifecycle()
    val lastClientAt by RelayService.lastClientAt.collectAsStateWithLifecycle()
    val activity by RelayService.activity.collectAsStateWithLifecycle()
    val kilo by RelayService.kilo.collectAsStateWithLifecycle()
    val install by updates.install.collectAsStateWithLifecycle()
    val update by updates.state.collectAsStateWithLifecycle()
    val automatic by updates.automatic.collectAsStateWithLifecycle()
    val lastChecked by updates.lastChecked.collectAsStateWithLifecycle()
    val installAllowed by updates.installAllowed.collectAsStateWithLifecycle()
    val log by app.log.lines.collectAsStateWithLifecycle()

    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    var checks by remember { mutableStateOf(deviceChecks(context)) }
    var canOpenRoblox by remember { mutableStateOf(false) }
    // Settings are plain values, so a change made here redraws the page through this counter.
    var edits by remember { mutableIntStateOf(0) }
    LaunchedEffect(lifecycle) {
        // Nothing ticks while the app is in the background.
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { now = System.currentTimeMillis(); delay(1000) } }
    }
    LaunchedEffect(lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            checks = deviceChecks(context)
            canOpenRoblox = Roblox.launchIntent(context) != null
        }
    }

    val ui = remember(state, pairedToken, place, lastClientAt, activity, kilo, install, update, automatic, lastChecked, installAllowed, log, now,
        checks, canOpenRoblox, edits, appearance) {
        RelayUi(state = state, activity = activity, lastClientAt = lastClientAt, place = place, now = now, token = settings.token, port = settings.port,
            autoStart = settings.autoStart, kiloEnabled = settings.kiloEnabled, kilo = kilo, appearance = appearance, checks = checks,
            batteryNoticeHidden = settings.batteryNoticeHidden, canOpenRoblox = canOpenRoblox, canOfferTile = RelayTileService.canOffer, version = updates.currentVersion,
            update = update, install = install, installAllowed = installAllowed, automaticUpdates = automatic, lastChecked = lastChecked,
            updatePending = settings.updateInstallPending || installationPausesRelay(install.phase), log = log)
    }
    fun report() = Diagnostics.report(ui.version, ui.state, ui.port, ui.token.isNotEmpty(),
        if (ui.lastClientAt > 0) (System.currentTimeMillis() - ui.lastClientAt).coerceAtLeast(0) / 1000 else null, ui.activity,
        ui.checks.battery, ui.checks.notifications, ui.checks.exactAlarms, ui.kilo.message, "${ui.update.phase} ${ui.update.version.orEmpty()}".trim(), ui.log)

    val actions = RelayActions(
        start = { RelayService.start(context, userInitiated = true) },
        stop = { RelayService.kill(context) },
        openRoblox = { open(context, Roblox.launchIntent(context)) },
        setPort = { value -> settings.port = value; edits++; if (ui.running) RelayService.restart(context) else if (state is RelayState.Failed) RelayService.start(context, true) },
        setAutoStart = { settings.autoStart = it; edits++ },
        setKilo = { settings.kiloEnabled = it; edits++ },
        setAppearance = onAppearance,
        copyToken = { copy(context, "UAI Relay code", settings.token, secret = true) },
        resetPairing = { settings.rotateToken(); edits++; if (ui.running) RelayService.restart(context) },
        allowBattery = { open(context, Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri(context)), appDetails(context)) },
        hideBatteryNotice = { settings.batteryNoticeHidden = true; edits++ },
        allowNotifications = { open(context, Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName), appDetails(context)) },
        allowAlarms = {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) open(context, Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, packageUri(context)), appDetails(context))
        },
        openAppSettings = { open(context, appDetails(context)) },
        addTile = { RelayTileService.offer(context) },
        checkUpdates = updates::checkNow,
        setAutomaticUpdates = updates::automaticDownloads,
        install = onInstall,
        allowInstall = onAllowInstall,
        resumeRelay = updates::resumeRelay,
        openReleaseNotes = { version -> open(context, Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/${RelayUpdater.REPOSITORY}/releases/tag/v$version"))) },
        shareDiagnostics = {
            open(context, Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_SUBJECT, "UAI Relay report")
                .putExtra(Intent.EXTRA_TEXT, report()), "Share report"))
        },
        copyDiagnostics = { copy(context, "UAI Relay report", report()) },
    )
    RelayPages(ui, actions)
}

@Composable
internal fun RelayPages(ui: RelayUi, actions: RelayActions, initial: Page = Page.HOME) {
    var page by rememberSaveable { mutableStateOf(initial) }
    val saved = rememberSaveableStateHolder()
    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets.safeDrawing,
        bottomBar = { PageBar(page, ui.updateReady || ui.installWaiting) { page = it } },
    ) { inner ->
        Crossfade(page, animationSpec = tween(160), label = "page") { shown ->
            saved.SaveableStateProvider(shown.name) { PageBody(inner) {
                when (shown) {
                    Page.HOME -> HomePage(ui, actions, openSettings = { page = Page.SETTINGS }, openActivity = { page = Page.ACTIVITY })
                    Page.ACTIVITY -> ActivityPage(ui)
                    Page.SETTINGS -> SettingsPage(ui, actions)
                }
            } }
        }
    }
}

@Composable
private fun PageBody(inner: PaddingValues, content: @Composable () -> Unit) {
    Box(Modifier.fillMaxSize().padding(inner).verticalScroll(rememberScrollState()), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 560.dp).fillMaxWidth().padding(horizontal = 16.dp).padding(top = 8.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp)) { content() }
    }
}

@Composable
private fun PageBar(page: Page, attention: Boolean, onSelect: (Page) -> Unit) {
    val colors = LocalRelayColors.current
    Column {
        HorizontalDivider(color = colors.line)
        NavigationBar(containerColor = colors.sunk, tonalElevation = 0.dp) {
            Page.entries.forEach { item ->
                NavigationBarItem(
                    selected = item == page, onClick = { onSelect(item) },
                    icon = {
                        BadgedBox(badge = { if (item == Page.SETTINGS && attention) Badge(containerColor = MaterialTheme.colorScheme.primary) }) {
                            Icon(painterResource(item.icon), contentDescription = null, modifier = Modifier.size(24.dp))
                        }
                    },
                    label = { Text(item.label) },
                    colors = NavigationBarItemDefaults.colors(
                        selectedIconColor = MaterialTheme.colorScheme.secondary, selectedTextColor = MaterialTheme.colorScheme.onSurface,
                        indicatorColor = colors.brandSoft, unselectedIconColor = colors.quiet, unselectedTextColor = colors.quiet),
                )
            }
        }
    }
}

private fun deviceChecks(context: Context) = DeviceChecks(
    battery = context.getSystemService(PowerManager::class.java)?.isIgnoringBatteryOptimizations(context.packageName) != false,
    notifications = context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() != false,
    exactAlarms = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || context.getSystemService(AlarmManager::class.java)?.canScheduleExactAlarms() != false,
)

private fun packageUri(context: Context): Uri = Uri.parse("package:${context.packageName}")
private fun appDetails(context: Context) = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri(context))

/** Phones leave out some Android screens, so the next choice is tried before giving up. */
private fun open(context: Context, vararg choices: Intent?) {
    if (choices.filterNotNull().none { runCatching { context.startActivity(it) }.isSuccess }) {
        Toast.makeText(context, "This phone could not open that screen.", Toast.LENGTH_SHORT).show()
    }
}

private fun copy(context: Context, label: String, text: String, secret: Boolean = false) {
    val clip = ClipData.newPlainText(label, text)
    // Android 13 previews copied text on screen unless it is marked private.
    if (secret && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
    }
    val copied = runCatching { context.getSystemService(ClipboardManager::class.java)!!.setPrimaryClip(clip) }.isSuccess
    // Newer Android versions show their own message after a copy.
    if (!copied) Toast.makeText(context, "Could not copy that.", Toast.LENGTH_SHORT).show()
    else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) Toast.makeText(context, "Copied", Toast.LENGTH_SHORT).show()
}
