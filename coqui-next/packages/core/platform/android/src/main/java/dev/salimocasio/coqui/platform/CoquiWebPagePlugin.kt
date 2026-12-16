package dev.salimocasio.coqui.platform

import android.util.Base64
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import java.util.concurrent.ScheduledThreadPoolExecutor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import org.json.JSONObject

// One timer thread for the process; a cancelled deadline lets go of its call at once.
private val deadlines = ScheduledThreadPoolExecutor(1).apply { removeOnCancelPolicy = true }

/** The SSRF-guarded page download. */
@CapacitorPlugin(name = "CoquiWebPage")
class CoquiWebPagePlugin : Plugin() {
    @PluginMethod
    fun fetch(call: PluginCall) {
        val url = call.getString("url")
        if (url == null) {
            call.reject("url must be a string", "BAD_URL")
            return
        }
        val limits = DownloadLimits(
            call.data.optLong("maxBytes", Long.MAX_VALUE),
            call.data.optLong("timeoutMs", Long.MAX_VALUE),
            call.data.optLong("maxRedirects", Long.MAX_VALUE),
        )
        val userAgent = call.getString("userAgent") ?: "Coqui/1.0"
        val download = GuardedDownload(limits, userAgent)
        settleWithin(
            limits.timeoutMs,
            Dispatchers.IO.asExecutor(),
            deadlines,
            { result(download.run(url)) },
            download::cancel,
        ) { outcome ->
            outcome.fold({ call.resolve(it) }, { reject(call, it) })
        }
    }

    private fun result(page: DownloadedPage) = JSObject()
        .put("url", page.url)
        .put("status", page.status)
        .put("contentType", page.contentType ?: JSONObject.NULL)
        .put("bodyBase64", Base64.encodeToString(page.body, Base64.NO_WRAP))

    private fun reject(call: PluginCall, error: Throwable) {
        if (error is FetchFailure) {
            val data = error.status?.let { JSObject().put("status", it) }
            call.reject(error.message, error.code, data)
        } else {
            call.reject(error.message ?: error.javaClass.simpleName, "NETWORK", error as? Exception)
        }
    }
}
