package dev.salimocasio.coqui.platform

import android.os.Handler
import android.os.Looper
import android.webkit.WebView
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import org.json.JSONObject

/** A call that cannot be done now; the code is the one JavaScript sees. */
private class PlayerException(val code: String, message: String) : Exception(message)

/**
 * The isolated YouTube player: one child web view per player id over the app's web view, with no
 * channel from its page to native code. Everything JavaScript sends is checked again here, and
 * everything runs on the main thread.
 */
@CapacitorPlugin(name = "CoquiYouTubePlayer")
class CoquiYouTubePlayerPlugin : Plugin() {
    private val main = Handler(Looper.getMainLooper())

    // Main thread only.
    private val players = HashMap<String, IsolatedYouTubeView>()

    @PluginMethod
    fun mount(call: PluginCall) = onMain(call) {
        val data = call.data
        if (data.opt("bridgeFree") != true || data.opt("allowCapacitorBridge") != false ||
            data.opt("allowMicrophone") != false || data.opt("allowCamera") != false ||
            data.opt("showControls") != true || data.opt("enableCaption") != true
        ) {
            throw BadArgumentException("The player must be isolated")
        }
        val playerId = playerId(call)
        val videoId = call.requireString("videoId")
        if (!YouTubeEmbedPolicy.isVideoId(videoId)) throw BadArgumentException("videoId is not accepted")
        val appOrigin = YouTubeEmbedPolicy.validateAppOrigin(call.requireString("appOrigin"))
        if (call.requireString("referer") != "$appOrigin/") throw BadArgumentException("referer is not accepted")
        val embedHost = call.requireString("host")
        // The caller's URL is only checked; native builds the one it loads.
        YouTubeEmbedPolicy.validateEmbedUrl(call.requireString("embedUrl"), videoId, embedHost)
        val captionLanguage = call.requireString("captionLanguage")
        if (!YouTubeEmbedPolicy.isCaptionLanguage(captionLanguage)) {
            throw BadArgumentException("captionLanguage is not accepted")
        }
        val autoPlay = data.opt("autoPlay") as? Boolean ?: throw BadArgumentException("autoPlay must be a boolean")
        val bounds = bounds(data.opt("bounds") as? JSONObject)
        val host = hostView()

        // A second mount of the same id replaces the first.
        players.remove(playerId)?.destroy()
        if (players.size >= YouTubeEmbedPolicy.MAX_PLAYERS) {
            throw PlayerException("BUSY", "Too many players are mounted")
        }
        val view = IsolatedYouTubeView(
            context, playerId, embedHost, videoId, captionLanguage, autoPlay, appOrigin,
            { event, payload -> notifyListeners(event, payload) },
            // Only the same instance: a newer mount of this id must stay.
            { gone -> if (players[gone.playerId] === gone) players.remove(gone.playerId) },
        )
        try {
            view.attach(host, bounds)
        } catch (e: Exception) {
            view.destroy()
            throw PlayerException("UNAVAILABLE", e.message ?: e.javaClass.simpleName)
        }
        players[playerId] = view
        null
    }

    @PluginMethod
    fun updateBounds(call: PluginCall) = onMain(call) {
        val view = player(call)
        view.place(hostView(), bounds(call.data.opt("bounds") as? JSONObject))
        null
    }

    @PluginMethod
    fun play(call: PluginCall) = onMain(call) {
        player(call).play()
        null
    }

    @PluginMethod
    fun pause(call: PluginCall) = onMain(call) {
        player(call).pause()
        null
    }

    @PluginMethod
    fun seekTo(call: PluginCall) = onMain(call) {
        val view = player(call)
        val seconds = number(call.data, "seconds")
        if (seconds < 0) throw BadArgumentException("seconds must not be negative")
        view.seekTo(seconds)
        null
    }

    @PluginMethod
    fun setRate(call: PluginCall) = onMain(call) {
        val view = player(call)
        val rate = number(call.data, "rate")
        if (!YouTubeEmbedPolicy.isValidRate(rate)) throw BadArgumentException("rate is not accepted")
        view.setRate(rate)
        null
    }

    @PluginMethod
    fun loadVideo(call: PluginCall) = onMain(call) {
        val view = player(call)
        val videoId = call.requireString("videoId")
        val embedUrl = call.requireString("embedUrl")
        val host = embedUrl.substringBefore("/embed/", "")
        YouTubeEmbedPolicy.validateEmbedUrl(embedUrl, videoId, host)
        view.loadVideo(host, videoId)
        null
    }

    @PluginMethod
    fun getCurrentTime(call: PluginCall) {
        main.post {
            try {
                player(call).currentTime { call.resolve(JSObject().put("seconds", it)) }
            } catch (e: Exception) {
                reject(call, e)
            }
        }
    }

    @PluginMethod
    fun destroy(call: PluginCall) = onMain(call) {
        players.remove(playerId(call))?.destroy()
        null
    }

    @PluginMethod
    fun destroyAll(call: PluginCall) = onMain(call) {
        destroyEverything()
        null
    }

    override fun handleOnDestroy() {
        destroyEverything()
        super.handleOnDestroy()
    }

    private fun destroyEverything() {
        val all = players.values.toList()
        players.clear()
        all.forEach { it.destroy() }
    }

    private fun onMain(call: PluginCall, work: () -> JSObject?) {
        main.post {
            try {
                val result = work()
                if (result == null) call.resolve() else call.resolve(result)
            } catch (e: Exception) {
                reject(call, e)
            }
        }
    }

    private fun reject(call: PluginCall, error: Exception) {
        val code = when (error) {
            is BadArgumentException -> "BAD_ARGUMENT"
            is PlayerException -> error.code
            else -> "UNAVAILABLE"
        }
        call.reject(error.message ?: error.javaClass.simpleName, code, error)
    }

    private fun hostView(): WebView =
        bridge?.webView ?: throw PlayerException("UNAVAILABLE", "The web view is not there")

    private fun playerId(call: PluginCall): String {
        val id = call.requireString("playerId")
        if (!YouTubeEmbedPolicy.isPlayerId(id)) throw BadArgumentException("playerId is not accepted")
        return id
    }

    private fun player(call: PluginCall): IsolatedYouTubeView =
        players[playerId(call)] ?: throw PlayerException("NOT_MOUNTED", "No such player")

    private fun number(data: JSONObject, name: String): Double {
        val value = (data.opt(name) as? Number)?.toDouble()
        if (value == null || !value.isFinite()) throw BadArgumentException("$name must be a number")
        return value
    }

    private fun bounds(data: JSONObject?): PlayerBounds {
        if (data == null) throw BadArgumentException("bounds must be an object")
        val bounds = PlayerBounds(
            number(data, "x"), number(data, "y"), number(data, "width"), number(data, "height"),
            number(data, "devicePixelRatio"),
        )
        if (bounds.width <= 0 || bounds.height <= 0 || bounds.pixelRatio <= 0 ||
            bounds.pixelRatio > YouTubeEmbedPolicy.MAX_PIXEL_RATIO
        ) {
            throw BadArgumentException("bounds are not accepted")
        }
        return bounds
    }
}
