package dev.projectuai.relay.service

import android.content.Context
import android.content.Intent

/** Opens the Roblox app on this phone. The manifest names the same packages under queries. */
internal object Roblox {
    private val PACKAGES = listOf("com.roblox.client", "com.roblox.client.vnggames")

    fun launchIntent(context: Context): Intent? =
        PACKAGES.firstNotNullOfOrNull { runCatching { context.packageManager.getLaunchIntentForPackage(it) }.getOrNull() }
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
}
