package dev.salimocasio.coqui.platform

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.webkit.GeolocationPermissions
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import com.getcapacitor.JSObject
import org.json.JSONObject
import org.json.JSONTokener

/** CSS pixels of the Capacitor web view's viewport. */
internal data class PlayerBounds(
    val x: Double,
    val y: Double,
    val width: Double,
    val height: Double,
    val pixelRatio: Double,
)

/**
 * One child web view over the Capacitor web view. It is made from nothing: no JavaScript interface,
 * no message listener, so the page it shows has no way to call native code. Native writes the host
 * page itself and polls `window.coquiYT.snapshot()` for the player state. Main thread only.
 */
@SuppressLint("SetJavaScriptEnabled")
internal class IsolatedYouTubeView(
    private val context: Context,
    val playerId: String,
    private var embedUrl: String,
    private val appOrigin: String,
    private val emit: (event: String, data: JSObject) -> Unit,
) {
    private val webView = WebView(context)
    private val main = Handler(Looper.getMainLooper())
    private var destroyed = false

    // What was last emitted, so only a change is sent again.
    private var lastState: Int? = null
    private var lastRate: Double? = null
    private var lastMeta: Triple<String?, String?, Long?>? = null
    private var lastErrorSeq = 0

    private val poll = object : Runnable {
        override fun run() {
            if (destroyed) return
            webView.evaluateJavascript("window.coquiYT?window.coquiYT.snapshot():null") { read(it) }
            main.postDelayed(this, YouTubeEmbedPolicy.POLL_MS)
        }
    }

    init {
        webView.setBackgroundColor(Color.BLACK)
        webView.overScrollMode = WebView.OVER_SCROLL_NEVER
        webView.isVerticalScrollBarEnabled = false
        webView.isHorizontalScrollBarEnabled = false
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
            setGeolocationEnabled(false)
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(true)
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        webView.webViewClient = Client()
        webView.webChromeClient = Chrome()
    }

    /** Puts the view on top of [host] at [bounds] and starts the page and the polling. */
    fun attach(host: WebView, bounds: PlayerBounds) {
        val parent = host.parent as? ViewGroup ?: throw IllegalStateException("The web view has no parent")
        parent.addView(webView, ViewGroup.LayoutParams(1, 1))
        place(host, bounds)
        load()
        main.postDelayed(poll, YouTubeEmbedPolicy.POLL_MS)
    }

    fun place(host: WebView, bounds: PlayerBounds) {
        val ratio = bounds.pixelRatio
        val params = webView.layoutParams
        params.width = Math.round(bounds.width * ratio).toInt()
        params.height = Math.round(bounds.height * ratio).toInt()
        webView.layoutParams = params
        webView.x = host.x + (bounds.x * ratio).toFloat()
        webView.y = host.y + (bounds.y * ratio).toFloat()
    }

    /** Rebuilds the host page for another video; the next poll sends fresh events. */
    fun loadVideo(newEmbedUrl: String) {
        embedUrl = newEmbedUrl
        lastState = null
        lastRate = null
        lastMeta = null
        lastErrorSeq = 0
        load()
    }

    fun play() = command("play()")

    fun pause() = command("pause()")

    fun seekTo(seconds: Double) = command(String.format(java.util.Locale.US, "seekTo(%f)", seconds))

    fun setRate(rate: Double) = command(String.format(java.util.Locale.US, "setRate(%f)", rate))

    fun currentTime(done: (Double) -> Unit) {
        webView.evaluateJavascript("window.coquiYT?window.coquiYT.time():0") { raw ->
            val seconds = raw?.toDoubleOrNull()
            done(if (seconds != null && seconds.isFinite()) seconds else 0.0)
        }
    }

    fun destroy() {
        if (destroyed) return
        destroyed = true
        main.removeCallbacks(poll)
        (webView.parent as? ViewGroup)?.removeView(webView)
        webView.stopLoading()
        webView.loadUrl("about:blank")
        webView.destroy()
    }

    private fun load() {
        webView.loadDataWithBaseURL(
            "$appOrigin/", YouTubeEmbedPolicy.hostPage(embedUrl), "text/html", "utf-8", null,
        )
    }

    // Composed only from numbers native has checked, never from text JavaScript sent.
    private fun command(call: String) {
        webView.evaluateJavascript("window.coquiYT&&window.coquiYT.$call", null)
    }

    private fun read(raw: String?) {
        if (destroyed || raw == null) return
        val snapshot = try {
            val text = JSONTokener(raw).nextValue() as? String ?: return
            JSONObject(text)
        } catch (_: Exception) {
            return
        }
        val state = (snapshot.opt("state") as? Number)?.let { whole(it) }?.takeIf { it in STATES }
        val rate = (snapshot.opt("rate") as? Number)?.toDouble()
            ?.takeIf { it.isFinite() && it >= YouTubeEmbedPolicy.MIN_RATE && it <= YouTubeEmbedPolicy.MAX_RATE }
        if (state != null && (state != lastState || rate != lastRate)) {
            lastState = state
            lastRate = rate
            val data = JSObject().put("playerId", playerId).put("stateCode", state)
            if (rate != null) data.put("rate", rate)
            emit("stateChange", data)
        }
        val title = (snapshot.opt("title") as? String)?.take(MAX_TEXT)
        val author = (snapshot.opt("author") as? String)?.take(MAX_TEXT)
        val duration = (snapshot.opt("durationMs") as? Number)?.toDouble()
            ?.takeIf { it.isFinite() && it >= 0 }?.let { Math.round(it) }
        val meta = Triple(title, author, duration)
        if (meta != lastMeta && (title != null || author != null || duration != null)) {
            lastMeta = meta
            val data = JSObject().put("playerId", playerId)
            if (title != null) data.put("title", title)
            if (author != null) data.put("author", author)
            if (duration != null) data.put("durationMs", duration)
            emit("metadata", data)
        }
        val errorSeq = (snapshot.opt("errorSeq") as? Number)?.let { whole(it) } ?: 0
        if (errorSeq > lastErrorSeq) {
            lastErrorSeq = errorSeq
            val code = (snapshot.opt("errorCode") as? Number)?.let { whole(it) } ?: 0
            emit("error", JSObject().put("playerId", playerId).put("code", code))
        }
    }

    private fun whole(number: Number): Int? {
        val value = number.toDouble()
        return if (value.isFinite() && value == Math.floor(value) && Math.abs(value) < Int.MAX_VALUE) {
            value.toInt()
        } else {
            null
        }
    }

    private fun webResourceError(isForMainFrame: Boolean, description: String) {
        if (destroyed) return
        emit(
            "webResourceError",
            JSObject().put("playerId", playerId).put("isForMainFrame", isForMainFrame)
                .put("description", description),
        )
    }

    // YouTube's own links go to the system browser; anything else is dropped.
    private fun openExternally(url: String?) {
        if (url == null || !YouTubeEmbedPolicy.isExternalYouTubeLink(url)) return
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            // No browser: nothing to open.
        }
    }

    private inner class Client : WebViewClient() {
        // Only a navigation the page started gets here; native's own load does not.
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val url = request.url.toString()
            if (request.isForMainFrame) {
                openExternally(url)
                return true
            }
            return !YouTubeEmbedPolicy.isFrameUrl(url)
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            val url = request.url.toString()
            val fatal = request.isForMainFrame || YouTubeEmbedPolicy.isPlayerDocument(url)
            webResourceError(fatal, error.description?.toString() ?: "error ${error.errorCode}")
        }

        override fun onReceivedHttpError(
            view: WebView,
            request: WebResourceRequest,
            errorResponse: WebResourceResponse,
        ) {
            if (errorResponse.statusCode < 400) return
            if (request.isForMainFrame || YouTubeEmbedPolicy.isPlayerDocument(request.url.toString())) {
                webResourceError(true, "HTTP ${errorResponse.statusCode}")
            }
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            webResourceError(true, "web content process ended")
            return true
        }
    }

    private inner class Chrome : WebChromeClient() {
        // The microphone and the camera are never given to this page.
        override fun onPermissionRequest(request: PermissionRequest) {
            request.deny()
        }

        override fun onGeolocationPermissionsShowPrompt(
            origin: String,
            callback: GeolocationPermissions.Callback,
        ) {
            callback.invoke(origin, false, false)
        }

        // A new window never opens. A throwaway view only tells where it was going.
        override fun onCreateWindow(
            view: WebView,
            isDialog: Boolean,
            isUserGesture: Boolean,
            resultMsg: android.os.Message,
        ): Boolean {
            val transport = resultMsg.obj as? WebView.WebViewTransport ?: return false
            val probe = WebView(context)
            var done = false
            val finish = { target: String? ->
                if (!done) {
                    done = true
                    openExternally(target)
                    main.post {
                        probe.stopLoading()
                        probe.destroy()
                    }
                }
            }
            probe.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    finish(request.url.toString())
                    return true
                }

                override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                    finish(url)
                }
            }
            transport.webView = probe
            resultMsg.sendToTarget()
            main.postDelayed({ finish(null) }, PROBE_MS)
            return true
        }
    }

    private companion object {
        val STATES = setOf(-1, 0, 1, 2, 3, 5)
        const val MAX_TEXT = 300
        const val PROBE_MS = 10_000L
    }
}
