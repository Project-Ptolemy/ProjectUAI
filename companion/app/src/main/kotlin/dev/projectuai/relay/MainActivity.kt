package dev.projectuai.relay

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import dev.projectuai.relay.ui.RelayScreen
import dev.projectuai.relay.ui.RelayTheme
import dev.projectuai.relay.ui.appearanceIsDark

class MainActivity : ComponentActivity() {
    private val installer = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        (application as RelayApp).updates.installerReturned()
    }
    private val installationPermission = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        (application as RelayApp).updates.permissionReturned()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        val app = application as RelayApp
        setContent {
            var appearance by remember { mutableStateOf(app.settings.appearance) }
            val dark = appearanceIsDark(appearance)
            LaunchedEffect(dark) {
                // The status bar icons follow the app's own colors, not only the phone's.
                val bars = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT) { dark }
                enableEdgeToEdge(bars, bars)
            }
            RelayTheme(dark) {
                RelayScreen(app, appearance, onAppearance = { app.settings.appearance = it; appearance = it },
                    onInstall = { app.updates.requestInstall(this, installer::launch) },
                    onAllowInstall = { app.updates.allowInstallation(this, installationPermission::launch) })
            }
        }
    }

    override fun onResume() {
        super.onResume()
        (application as RelayApp).updates.refreshInstallPermission()
    }
}
