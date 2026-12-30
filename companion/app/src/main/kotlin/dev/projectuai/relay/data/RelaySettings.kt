package dev.projectuai.relay.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import java.security.KeyStore
import java.util.concurrent.ConcurrentHashMap
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

/**
 * Persisted relay state. The token is stable across restarts so a killed-and-restarted
 * service never forces a re-pair; `userStopped` is the one flag watchdogs must respect.
 */
interface RelaySettings {
    var port: Int
    var token: String
    var userStopped: Boolean
    var autoStart: Boolean
    var automaticUpdates: Boolean
    var kiloEnabled: Boolean
    var lastUpdateCheckAt: Long
    var lastInstallVersion: String
    var resumeAfterUpdate: Boolean
    var updateInstallPending: Boolean
    var updateInstallSessionId: Int
    var appearance: Appearance
    var batteryNoticeHidden: Boolean
    fun rotateToken() { token = "" }
}

/** Colors for the app's own screens. */
enum class Appearance { SYSTEM, LIGHT, DARK }

/** Ports below 1024 belong to Android and can never be opened by an app. */
val RELAY_PORTS = 1024..65535

/**
 * Encrypted on disk and read once. Decrypting on every authenticated call and every
 * screen refresh cost far more than the values are worth.
 */
class PrefsSettings(context: Context) : RelaySettings {
    /** The saved settings could not be read, so this run began with the defaults. */
    var wasReset = false
        private set
    private val prefs: SharedPreferences
    private val saved: MutableMap<String, Any>

    init {
        // The keystore can be briefly unavailable right after a restart; ask twice.
        val opened = runCatching { open(context) }.recoverCatching { Thread.sleep(150); open(context) }.getOrElse {
            // A restored phone or a cleared keystore leaves settings nobody can decrypt.
            // Starting again costs one automatic pairing; failing here costs the whole app.
            wasReset = true
            discard(context)
            runCatching { open(context) }.getOrElse {
                context.getSharedPreferences("relay-local", Context.MODE_PRIVATE).let { it to it.all.present() }
            }
        }
        prefs = opened.first
        saved = ConcurrentHashMap(opened.second)
    }

    private fun open(context: Context): Pair<SharedPreferences, Map<String, Any>> {
        val opened = EncryptedSharedPreferences.create(
            context,
            FILE,
            MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build(),
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
        return opened to opened.all.present()
    }

    private fun discard(context: Context) {
        runCatching { context.deleteSharedPreferences(FILE) }
        runCatching { KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(MasterKey.DEFAULT_MASTER_KEY_ALIAS) }
    }

    private fun Map<String, *>.present(): Map<String, Any> =
        entries.mapNotNull { (key, value) -> value?.let { key to it } }.toMap()

    /** @param durable the value must reach the disk before the caller continues. */
    private inner class Stored<T : Any>(private val default: T, private val durable: Boolean = false) : ReadWriteProperty<Any, T> {
        @Suppress("UNCHECKED_CAST")
        override fun getValue(thisRef: Any, property: KProperty<*>): T {
            val value = saved[property.name]
            return if (value != null && value::class == default::class) value as T else default
        }

        override fun setValue(thisRef: Any, property: KProperty<*>, value: T) {
            val edit = prefs.edit()
            when (value) {
                is Boolean -> edit.putBoolean(property.name, value)
                is Int -> edit.putInt(property.name, value)
                is Long -> edit.putLong(property.name, value)
                else -> edit.putString(property.name, value.toString())
            }
            if (durable) check(edit.commit()) { "Could not save ${property.name}" } else edit.apply()
            saved[property.name] = value
        }
    }

    override var port: Int
        get() = (saved["port"] as? Int)?.takeIf { it in RELAY_PORTS } ?: DEFAULT_PORT
        set(value) = value.coerceIn(RELAY_PORTS).let { prefs.edit().putInt("port", it).apply(); saved["port"] = it }

    override var token by Stored("")
    override var userStopped by Stored(false, durable = true)
    override var autoStart by Stored(true)
    override var automaticUpdates by Stored(true)
    override var kiloEnabled by Stored(true)
    override var lastUpdateCheckAt by Stored(0L)
    override var lastInstallVersion by Stored("", durable = true)
    override var resumeAfterUpdate by Stored(false, durable = true)
    override var updateInstallPending by Stored(false, durable = true)
    override var updateInstallSessionId by Stored(-1, durable = true)
    override var batteryNoticeHidden by Stored(false)
    private var appearanceName by Stored(Appearance.SYSTEM.name)
    override var appearance: Appearance
        get() = Appearance.entries.firstOrNull { it.name == appearanceName } ?: Appearance.SYSTEM
        set(value) { appearanceName = value.name }

    companion object {
        const val DEFAULT_PORT = 8790
        private const val FILE = "relay"
    }
}

/** JVM tests and previews: no Android dependency. */
class MemorySettings(
    override var port: Int = 8790,
    override var token: String = "",
    override var userStopped: Boolean = false,
    override var autoStart: Boolean = true,
    override var automaticUpdates: Boolean = true,
    override var lastUpdateCheckAt: Long = 0,
    override var lastInstallVersion: String = "",
    override var resumeAfterUpdate: Boolean = false,
    override var updateInstallPending: Boolean = false,
    override var updateInstallSessionId: Int = -1,
    override var kiloEnabled: Boolean = true,
    override var appearance: Appearance = Appearance.SYSTEM,
    override var batteryNoticeHidden: Boolean = false,
) : RelaySettings
