package dev.salimocasio.coqui.platform

import android.util.Base64
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONObject

/** The SSRF-guarded page download. */
@CapacitorPlugin(name = "CoquiWebPage")
class CoquiWebPagePlugin : Plugin() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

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
        scope.launch {
            try {
                val page = GuardedDownload(limits, userAgent).run(url)
                call.resolve(
                    JSObject()
                        .put("url", page.url)
                        .put("status", page.status)
                        .put("contentType", page.contentType ?: JSONObject.NULL)
                        .put("bodyBase64", Base64.encodeToString(page.body, Base64.NO_WRAP)),
                )
            } catch (e: FetchFailure) {
                val data = e.status?.let { JSObject().put("status", it) }
                call.reject(e.message, e.code, data)
            } catch (e: Exception) {
                call.reject(e.message ?: e.javaClass.simpleName, "NETWORK", e)
            }
        }
    }
}
