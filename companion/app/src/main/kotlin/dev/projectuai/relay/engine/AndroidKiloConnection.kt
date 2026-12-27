package dev.projectuai.relay.engine

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.IBinder
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import dev.projectuai.relay.protocol.KiloCapability
import okhttp3.ConnectionPool
import okhttp3.OkHttpClient
import okhttp3.Protocol
import org.torproject.jni.TorService
import java.io.IOException
import java.io.InterruptedIOException
import java.net.InetSocketAddress
import java.net.Proxy
import java.util.concurrent.TimeUnit

/** Owns a bound in-app Tor service; never changes Android's VPN or proxy settings. */
class AndroidKiloConnection(context: Context, private val direct: OkHttpClient) : KiloConnection {
    private val context = context.applicationContext
    private val broadcasts = LocalBroadcastManager.getInstance(this.context)
    @Volatile private var service: TorService? = null
    @Volatile private var state = "standby"
    @Volatile private var closed = false
    @Volatile override var generation = 0
        private set
    private var bound = false
    private var registered = false
    private var lastRotation = 0L
    // A failed tunnel is rebuilt by a later request instead of staying down until
    // the relay is restarted. The pause stops a burst of jobs restarting it repeatedly.
    @Volatile private var failedAt = 0L
    @Volatile private var restartedAt = 0L
    private val rotationLock = Any()
    private var proxyClient: OkHttpClient? = null
    private val binding = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (!closed) service = (binder as TorService.LocalBinder).service
        }
        override fun onServiceDisconnected(name: ComponentName) { service = null; fail() }
    }
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (closed || intent.getStringExtra(TorService.EXTRA_SERVICE_PACKAGE_NAME) != context.packageName) return
            when (intent.getStringExtra(TorService.EXTRA_STATUS)) {
                TorService.STATUS_ON -> state = "ready"
                TorService.STATUS_STARTING -> state = "starting"
                // The previous service reports its own stop after a restart begins.
                else -> if (restartedAt == 0L || millis() - restartedAt > RESTART_SETTLE_MS) fail()
            }
        }
    }
    private fun millis() = System.nanoTime() / 1_000_000L
    private fun fail() { if (!closed) { state = "failed"; failedAt = millis() } }
    private fun release() {
        if (registered) { broadcasts.unregisterReceiver(receiver); registered = false }
        if (bound) { context.unbindService(binding); bound = false }
        proxyClient?.connectionPool?.evictAll(); proxyClient = null
        service = null
    }
    @Synchronized private fun start() {
        if (closed) return
        if (state == "failed" && millis() - failedAt >= RETRY_AFTER_MS) {
            release()
            restartedAt = millis()
            state = "standby"
        }
        if (state != "standby") return
        state = "starting"
        try {
            broadcasts.registerReceiver(receiver, IntentFilter(TorService.ACTION_STATUS)); registered = true
            // The library uses a private Unix control socket. Public proxy listeners
            // are restricted to loopback and selected dynamically.
            // TorService discovers both listeners during setup, so its SOCKS
            // listener must remain enabled even though UAI uses HTTP CONNECT.
            TorService.getTorrc(this.context).writeText("SocksPort 127.0.0.1:auto\nHTTPTunnelPort 127.0.0.1:auto\nMaxCircuitDirtiness 3600\nAvoidDiskWrites 1\n")
            bound = this.context.bindService(Intent(this.context, TorService::class.java), binding, Context.BIND_AUTO_CREATE)
            if (!bound) fail()
        } catch (error: IOException) { fail() }
        catch (error: RuntimeException) { fail() }
        catch (error: UnsatisfiedLinkError) { fail() }
    }
    override fun capability() = KiloCapability(enabled = true, available = state == "ready" || state == "rotating", state = state,
        message = when (state) {
            "disabled" -> "Kilo tunnel is off."
            "standby" -> "Starts automatically after an anonymous Kilo quota response."
            "ready" -> "Kilo tunnel is ready. Each outbound address still has an hourly allowance."
            "rotating" -> "Trying another Kilo connection after a quota response."
            "failed" -> "Kilo tunnel could not connect. Your next message tries again automatically."
            else -> "Connecting the Kilo tunnel."
        })
    override fun client(check: () -> Unit): OkHttpClient {
        start()
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(120)
        while (!closed && state != "failed") {
            check()
            val port = service?.httpTunnelPort ?: -1
            if (state == "ready" && port in 1..65535) return synchronized(this) {
                check()
                if (closed) throw IOException("Kilo tunnel stopped")
                proxyClient ?: direct.newBuilder().proxy(Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port)))
                    .connectionPool(ConnectionPool(0, 1, TimeUnit.SECONDS)).protocols(listOf(Protocol.HTTP_1_1))
                    .build().also { proxyClient = it }
            }
            if (System.nanoTime() >= deadline) { fail(); break }
            pause()
        }
        throw KiloUnavailableException("Kilo tunnel is unavailable")
    }
    override fun rotate(expected: Int, check: () -> Unit) = synchronized(rotationLock) {
        if (expected != generation) return@synchronized
        while (System.nanoTime() / 1_000_000L - lastRotation < 15000) { check(); if (closed) throw IOException("Kilo tunnel stopped"); pause() }
        check()
        if (closed) throw IOException("Kilo tunnel stopped")
        val control = service?.torControlConnection ?: throw IOException("Kilo tunnel control is unavailable")
        state = "rotating"
        try {
            control.signal("NEWNYM")
            generation++; lastRotation = System.nanoTime() / 1_000_000L
            synchronized(this) {
                proxyClient?.connectionPool?.evictAll(); proxyClient = null
                if (!closed) state = "ready"
            }
        } catch (error: IOException) { fail(); throw error }
    }
    private fun pause() {
        try { Thread.sleep(100) } catch (error: InterruptedException) {
            Thread.currentThread().interrupt()
            throw InterruptedIOException("Kilo tunnel stopped")
        }
    }
    @Synchronized override fun close() {
        if (closed) return
        closed = true; state = "disabled"
        release()
    }
    private companion object {
        const val RETRY_AFTER_MS = 5_000L
        const val RESTART_SETTLE_MS = 10_000L
    }
}
