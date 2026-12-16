package dev.salimocasio.coqui.platform

import java.io.IOException
import java.io.InterruptedIOException
import java.net.InetAddress
import java.net.Proxy
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit
import okhttp3.CookieJar
import okhttp3.Dns
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okio.Buffer

internal class FetchFailure(val code: String, message: String, val status: Int? = null) :
    Exception(message)

private class BlockedAddressException(host: String) :
    UnknownHostException("$host is a blocked address")

internal class DownloadedPage(
    val url: String,
    val status: Int,
    val contentType: String?,
    val body: ByteArray,
)

/** The hard ceilings: JavaScript can only ask for less. */
internal class DownloadLimits(maxBytes: Long, timeoutMs: Long, maxRedirects: Long) {
    val maxBytes = maxBytes.coerceIn(0, 20L * 1024 * 1024)
    val timeoutMs = timeoutMs.coerceIn(1, 20_000)
    val maxRedirects = maxRedirects.coerceIn(0, 5)
}

private val REDIRECTS = setOf(301, 302, 303, 307, 308)

private fun refuseBlocked(host: String, addresses: List<InetAddress>) {
    if (addresses.any { BlockedAddress.isBlocked(it) }) throw BlockedAddressException(host)
}

// The connection only ever goes to addresses vetted here.
private object GuardedDns : Dns {
    override fun lookup(hostname: String): List<InetAddress> =
        Dns.SYSTEM.lookup(hostname).also { refuseBlocked(hostname, it) }
}

/** One GET of one page, following redirects by hand so every hop is checked. */
internal class GuardedDownload(private val limits: DownloadLimits, private val userAgent: String) {
    private val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(limits.timeoutMs)

    private val client = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .cookieJar(CookieJar.NO_COOKIES)
        .cache(null)
        // A proxy would resolve names itself, past the guard.
        .proxy(Proxy.NO_PROXY)
        .dns(GuardedDns)
        // OkHttp does not ask Dns about some address literals; this sees every connection
        // before the request is sent.
        .addNetworkInterceptor { chain ->
            val connected = chain.connection()?.socket()?.inetAddress
                ?: throw IOException("No connection to check")
            refuseBlocked(chain.request().url.host, listOf(connected))
            chain.proceed(chain.request())
        }
        .build()

    private class Step(val next: HttpUrl?, val page: DownloadedPage?)

    fun run(address: String): DownloadedPage {
        try {
            var current = address.toHttpUrlOrNull()
                ?: throw FetchFailure("BAD_URL", "Not an http or https URL")
            var redirects = 0
            while (true) {
                check(current)
                val step = hop(current, redirects)
                step.page?.let { return it }
                current = step.next ?: throw FetchFailure("NETWORK", "No page")
                redirects++
            }
        } catch (e: FetchFailure) {
            throw e
        } catch (e: Exception) {
            val causes = generateSequence<Throwable>(e) { it.cause }.toList() + e.suppressed
            val code = when {
                causes.any { it is BlockedAddressException } -> "BLOCKED_ADDRESS"
                e is InterruptedIOException -> "TIMEOUT"
                else -> "NETWORK"
            }
            throw FetchFailure(code, e.message ?: e.javaClass.simpleName)
        }
    }

    private fun check(url: HttpUrl) {
        if (url.encodedUsername.isNotEmpty() || url.encodedPassword.isNotEmpty()) {
            throw FetchFailure("BAD_URL", "The URL has a user name or password")
        }
        val host = url.host.trimEnd('.')
        if (host.isEmpty()) throw FetchFailure("BAD_URL", "The URL has no host")
        if (host == "localhost" || host.endsWith(".localhost")) {
            throw FetchFailure("BLOCKED_ADDRESS", "$host is this device")
        }
        // Address literals (also short forms like 127.1) are read without a name lookup.
        if (host.contains(':') || host.all { it.isDigit() || it == '.' }) {
            refuseBlocked(host, InetAddress.getAllByName(url.host).toList())
        }
    }

    private fun hop(url: HttpUrl, redirects: Int): Step {
        val remaining = TimeUnit.NANOSECONDS.toMillis(deadline - System.nanoTime())
        if (remaining <= 0) throw FetchFailure("TIMEOUT", "Timed out")
        val bounded = client.newBuilder()
            .callTimeout(remaining, TimeUnit.MILLISECONDS)
            .connectTimeout(remaining, TimeUnit.MILLISECONDS)
            .readTimeout(remaining, TimeUnit.MILLISECONDS)
            .build()
        val request = Request.Builder().url(url).header("User-Agent", userAgent).get().build()
        return bounded.newCall(request).execute().use { response ->
            val location = response.header("Location")?.trim()
            if (response.code in REDIRECTS && !location.isNullOrEmpty()) {
                if (redirects >= limits.maxRedirects) {
                    throw FetchFailure("TOO_MANY_REDIRECTS", "Too many redirects")
                }
                val next = url.resolve(location)
                    ?: throw FetchFailure("BAD_URL", "Bad redirect location")
                Step(next, null)
            } else {
                Step(null, page(url, response))
            }
        }
    }

    private fun page(url: HttpUrl, response: Response): DownloadedPage {
        if (!response.isSuccessful) {
            throw FetchFailure("HTTP_STATUS", "HTTP ${response.code}", response.code)
        }
        val body = response.body ?: throw FetchFailure("NETWORK", "No body")
        if (body.contentLength() > limits.maxBytes) {
            throw FetchFailure("TOO_LARGE", "The page is too large")
        }
        val buffer = Buffer()
        val source = body.source()
        while (source.read(buffer, 8192) != -1L) {
            if (buffer.size > limits.maxBytes) {
                throw FetchFailure("TOO_LARGE", "The page is too large")
            }
        }
        val contentType = response.header("Content-Type")?.trim()?.ifEmpty { null }
        return DownloadedPage(url.toString(), response.code, contentType, buffer.readByteArray())
    }
}
