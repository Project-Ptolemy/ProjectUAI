package dev.projectuai.relay.engine

import dev.projectuai.relay.protocol.KiloCapability
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okhttp3.Headers
import okhttp3.Protocol
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** The tunnel could not carry a request. By definition nothing was submitted. */
class KiloUnavailableException(message: String) : IOException(message)

/** Runs once a connection is ready and before the request is written to it. */
internal fun OkHttpClient.observingSend(onSent: () -> Unit): OkHttpClient =
    newBuilder().addNetworkInterceptor { chain -> onSent(); chain.proceed(chain.request()) }.build()

interface KiloConnection {
    val generation: Int
    fun client(check: () -> Unit): OkHttpClient
    fun rotate(expected: Int, check: () -> Unit)
    fun capability(): KiloCapability
    fun close()
}

/** Only a completed anonymous quota refusal permits resending a POST that was sent. */
class KiloRoute(private val connection: KiloConnection, private val clock: () -> Long = System::currentTimeMillis) {
    @Volatile private var directUntil = 0L
    private data class Refusal(val until: Long, val headers: Headers, val body: String)
    @Volatile private var refusal: Refusal? = null
    fun capability(): KiloCapability {
        val current = connection.capability()
        return if (refusal?.let { clock() < it.until } == true) current.copy(available = false, state = "limited",
            message = "Kilo free access is limited on the available connections. Wait a minute or choose another provider.")
        else current
    }
    fun close() = connection.close()

    /**
     * [onSent] fires before the first byte of a POST can leave this device. A failure
     * before that point submitted nothing, so another connection is safe; after it,
     * only the complete quota refusal above may be followed by a second send.
     */
    fun execute(request: Request, direct: OkHttpClient, timeout: Int, cancelled: () -> Boolean, onSent: () -> Unit = {}, onCall: (Call) -> Unit): Response {
        val started = System.nanoTime()
        fun remaining(): Long = if (timeout == 0) Long.MAX_VALUE else timeout * 1000L - (System.nanoTime() - started) / 1_000_000L
        val check = { if (cancelled() || remaining() <= 0) throw InterruptedIOException("Kilo request stopped") }
        refusal?.takeIf { clock() < it.until }?.let {
            check()
            return refused(request, it)
        }
        var tunnel = clock() < directUntil
        var tunnelLost = false
        var rotated = false
        var held: Refusal? = null
        while (true) {
            check()
            val client = if (!tunnel) direct else try { connection.client(check) } catch (error: KiloUnavailableException) {
                // Nothing was sent through the tunnel. Report the real quota refusal,
                // or give the direct route another chance instead of failing for an hour.
                check()
                directUntil = 0L
                held?.let { return refused(request, it) }
                tunnel = false; tunnelLost = true
                continue
            }
            val epoch = connection.generation
            check()
            val sent = AtomicBoolean(false)
            val call = client.observingSend { sent.set(true); onSent() }.newCall(request)
            onCall(call)
            check()
            call.timeout().timeout(if (timeout == 0) 0 else remaining().coerceAtLeast(1), TimeUnit.MILLISECONDS)
            val response = try { call.execute() } catch (error: IOException) {
                check()
                if (!tunnel || sent.get()) throw error
                if (!rotated) {
                    rotated = true
                    if (rotate(epoch, check)) continue
                }
                directUntil = 0L
                held?.let { return refused(request, it) }
                tunnel = false; tunnelLost = true
                continue
            }
            if (response.code != 429) return response
            val quotaBytes = try { response.peekBody(65537).bytes() } catch (error: Exception) { response.close(); throw error }
            // A replay requires the entire refusal, never a truncated prefix.
            if (quotaBytes.size > 65536) return response
            val quotaBody = quotaBytes.toString(Charsets.UTF_8)
            if (!quota(quotaBody)) return response
            val latest = Refusal(clock() + 60_000L, response.headers, quotaBody)
            response.close()
            held = latest
            if (!tunnel) {
                if (tunnelLost) return refused(request, latest)
                directUntil = clock() + 3_600_000L
                tunnel = true
            } else {
                if (!rotated) {
                    rotated = true
                    if (rotate(epoch, check)) continue
                }
                refusal = latest
                return refused(request, latest)
            }
        }
    }

    private fun rotate(epoch: Int, check: () -> Unit): Boolean = try {
        connection.rotate(epoch, check); true
    } catch (error: InterruptedIOException) { throw error }
    catch (error: IOException) { check(); false }

    private fun refused(request: Request, refusal: Refusal): Response =
        Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(429).message("Too Many Requests")
            .headers(refusal.headers).header("x-should-retry", "false").body(refusal.body.toResponseBody()).build()

    companion object {
        private val paths = listOf("/api/gateway", "/api/gateway/v1", "/api/v1").flatMap { base ->
            listOf("/chat/completions", "/responses", "/messages").map { base + it }
        }.toSet()
        fun eligible(request: Request, body: String): Boolean {
            val url = request.url
            if (url.scheme != "https" || url.port != 443 || url.host !in setOf("api.kilo.ai", "ai-gateway.kilo.ai") ||
                url.encodedPath !in paths || url.query != null || url.username.isNotEmpty() || url.password.isNotEmpty()) return false
            if (request.headers.names().any { Regex("authorization|api[-_]?key|token|cookie|organization", RegexOption.IGNORE_CASE).containsMatchIn(it) }) return false
            return runCatching {
                val model = Json.parseToJsonElement(body).jsonObject["model"]?.jsonPrimitive?.content.orEmpty()
                // Mirror the bridge rule. Not every free Kilo model has "free" in its name.
                // The gateway refuses a paid model without credentials before it runs, and
                // only its explicit anonymous free-quota refusal ever reaches the tunnel.
                model.isNotBlank() && model != "null"
            }.getOrDefault(false)
        }
        fun quota(body: String): Boolean = runCatching {
            Json.parseToJsonElement(body).jsonObject["error"]?.jsonObject?.get("code")?.jsonPrimitive?.content == "PROMOTION_MODEL_LIMIT_REACHED"
        }.getOrDefault(false)
    }
}
