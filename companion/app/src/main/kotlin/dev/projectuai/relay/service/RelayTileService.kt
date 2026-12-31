package dev.projectuai.relay.service

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import dev.projectuai.relay.MainActivity
import dev.projectuai.relay.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Starts and stops the relay from Quick Settings, so nobody has to leave Roblox for it. */
class RelayTileService : TileService() {
    private var watching: CoroutineScope? = null

    override fun onStartListening() {
        // Follow the relay while Quick Settings is open; a tap starts it a moment later.
        watching?.cancel()
        watching = CoroutineScope(Dispatchers.Main).also { it.launch { RelayService.state.collect(::show) } }
    }

    override fun onStopListening() {
        watching?.cancel()
        watching = null
    }

    override fun onDestroy() {
        watching?.cancel()
        super.onDestroy()
    }

    override fun onClick() {
        val busy = RelayService.activity.value.activeJobs > 0
        when {
            // Stopping would end a reply, so the app asks first.
            RelayService.state.value is RelayState.Running && busy -> openApp()
            RelayService.state.value is RelayState.Running -> RelayService.kill(this)
            !RelayService.tryStart(this, userInitiated = true) -> openApp()
        }
    }

    private fun show(state: RelayState) {
        val tile = qsTile ?: return
        tile.state = if (state is RelayState.Running) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = getString(R.string.tile_label)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when (state) {
                is RelayState.Running -> "On"
                is RelayState.Failed -> "Port in use"
                RelayState.Stopped -> "Off"
            }
        }
        tile.updateTile()
    }

    // The Intent overload is only reached before Android 14, where it still works.
    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 4, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION") startActivityAndCollapse(intent)
        }
    }

    companion object {
        val canOffer: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

        /** Android shows its own confirmation before adding the tile. */
        fun offer(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
            runCatching {
                context.getSystemService(StatusBarManager::class.java)?.requestAddTileService(
                    ComponentName(context, RelayTileService::class.java), context.getString(R.string.tile_label),
                    Icon.createWithResource(context, R.drawable.ic_brand), context.mainExecutor) {}
            }
        }
    }
}
