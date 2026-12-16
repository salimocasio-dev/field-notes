package dev.salimocasio.coqui.platform

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin

/**
 * Audio focus while the app listens or speaks, and its loss as `interruption` events. It also
 * installs [CoquiWebChromeClient], which decides who gets the microphone in the WebView.
 */
@CapacitorPlugin(name = "CoquiAudioSession")
class CoquiAudioSessionPlugin : Plugin() {
    private val main = Handler(Looper.getMainLooper())

    // Main thread only.
    private var held = false
    private var focusRequest: AudioFocusRequest? = null

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                // Gone for good: no "gain" follows, the next request asks again.
                held = false
                interruption("began", false)
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> interruption("began", false)
            AudioManager.AUDIOFOCUS_GAIN -> interruption("ended", true)
            // A duck request does not end anything.
        }
    }

    override fun load() {
        val client = CoquiWebChromeClient(bridge)
        // The bridge sets its own client after the plugins load, so this one goes in a turn later.
        main.post { bridge.webView.webChromeClient = client }
    }

    @PluginMethod
    fun setMode(call: PluginCall) {
        when (call.getString("mode")) {
            "playback" -> main.post {
                abandonFocus()
                call.resolve()
            }
            "record", "duplex", "spoken" -> main.post {
                requestFocus()
                call.resolve()
            }
            else -> call.reject("setMode needs playback, record, duplex or spoken", "BAD_ARGUMENT")
        }
    }

    override fun handleOnDestroy() {
        main.post { abandonFocus() }
        super.handleOnDestroy()
    }

    private fun audioManager() = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private fun requestFocus() {
        if (held) return
        val manager = audioManager()
        val answer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setOnAudioFocusChangeListener(focusListener, main)
                .build()
            focusRequest = request
            manager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            manager.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
            )
        }
        held = answer == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonFocus() {
        val manager = audioManager()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { manager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            manager.abandonAudioFocus(focusListener)
        }
        held = false
    }

    private fun interruption(phase: String, shouldResume: Boolean) {
        notifyListeners("interruption", JSObject().put("phase", phase).put("shouldResume", shouldResume))
    }
}
