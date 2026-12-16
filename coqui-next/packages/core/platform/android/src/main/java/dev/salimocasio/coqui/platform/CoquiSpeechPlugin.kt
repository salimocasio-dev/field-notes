package dev.salimocasio.coqui.platform

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import com.getcapacitor.JSArray
import com.getcapacitor.JSObject
import com.getcapacitor.PermissionState
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import com.getcapacitor.annotation.Permission
import com.getcapacitor.annotation.PermissionCallback
import java.util.Locale
import org.json.JSONObject

private const val MICROPHONE = "microphone"
private const val DESTROY_DELAY_MS = 50L

// speech_to_text 7.5.0's threshold: a "no match" that never heard a sound is a speech timeout.
private const val SPEECH_THRESHOLD_RMS = 9

/**
 * The phone's speech recogniser: android.speech.SpeechRecognizer. The protocol is
 * `NativeSpeechPlugin` in `src/audio/native-audio-plugins.ts` (the Flutter app's SpeechChannel):
 * `hasPermission`, `initialize`, `listen` (`{sessionId, localeId, onDevice}`), `stop` and `cancel`
 * (each with an optional `{sessionId}`: they act only when it is absent or the current session's),
 * and the events `status`, `result` and `outcome`, each tagged with its `sessionId`.
 *
 * `listening` goes out when audio capture is ready: from the session's `onReadyForSpeech`, which may
 * come after `listen` answers.
 *
 * There is no timer here and no pause or length extra: every stop comes from the TypeScript timers.
 *
 * Every `listen` makes a new recogniser and binds a new [SessionListener] holding that session's id.
 * A listener whose id is not the current one touches no shared state (not `listening`, not the
 * recogniser): it only reports, tagged, what it saw, and TypeScript drops what is stale.
 */
@CapacitorPlugin(
    name = "CoquiSpeech",
    permissions = [Permission(alias = MICROPHONE, strings = [android.Manifest.permission.RECORD_AUDIO])],
)
class CoquiSpeechPlugin : Plugin() {
    private val main = Handler(Looper.getMainLooper())

    // Everything below is touched on the main thread only, as SpeechRecognizer requires.
    private var disposed = false
    private var currentSessionId = 0
    private var listening = false
    private var current: SessionListener? = null
    private val pendingInitialize = mutableListOf<PluginCall>()

    // SpeechChannel.kt: "hasPermission"
    @PluginMethod
    fun hasPermission(call: PluginCall) {
        main.post {
            call.resolve(JSObject().put("granted", MicPermission.granted(context) && recognitionAvailable()))
        }
    }

    // SpeechChannel.kt: initialize
    @PluginMethod
    fun initialize(call: PluginCall) {
        main.post {
            if (MicPermission.granted(context)) {
                answerInitialize(call, recognitionAvailable())
                return@post
            }
            val first = pendingInitialize.isEmpty()
            pendingInitialize.add(call)
            if (first) {
                MicPermission.markAsked(context)
                requestPermissionForAlias(MICROPHONE, call, "permissionResult")
            }
        }
    }

    // SpeechChannel.kt: onRequestPermissionsResult
    @PermissionCallback
    private fun permissionResult(call: PluginCall) {
        val answer = getPermissionState(MICROPHONE) == PermissionState.GRANTED && recognitionAvailable()
        main.post {
            val waiting = pendingInitialize.toList()
            pendingInitialize.clear()
            for (each in waiting) answerInitialize(each, answer)
        }
    }

    // SpeechChannel.kt: listen
    @PluginMethod
    fun listen(call: PluginCall) {
        val sessionId = call.getInt("sessionId")
        val localeId = call.getString("localeId")
        val onDevice = call.getBoolean("onDevice", false) == true
        if (sessionId == null || localeId == null) {
            call.reject("listen needs sessionId and localeId", "error_client")
            return
        }
        main.post { start(call, sessionId, localeId, onDevice) }
    }

    @PluginMethod
    fun stop(call: PluginCall) {
        main.post {
            if (addresses(call)) {
                try {
                    if (listening) current?.recognizer?.stopListening()
                } catch (e: Exception) {
                    // The session's own outcome reports a failure.
                }
            }
            call.resolve()
        }
    }

    @PluginMethod
    fun cancel(call: PluginCall) {
        main.post {
            if (addresses(call)) cancelCurrent()
            call.resolve()
        }
    }

    // SpeechChannel.kt: dispose
    override fun handleOnDestroy() {
        main.post {
            cancelCurrent()
            disposed = true
            for (call in pendingInitialize) answerInitialize(call, false)
            pendingInitialize.clear()
        }
        super.handleOnDestroy()
    }

    private fun answerInitialize(call: PluginCall, available: Boolean) {
        call.resolve(JSObject().put("available", available))
    }

    private fun start(call: PluginCall, sessionId: Int, localeId: String, onDevice: Boolean) {
        if (disposed || !MicPermission.granted(context)) {
            call.reject("microphone permission not granted", "error_permission")
            return
        }
        // The previous session goes first, and nothing of it is touched again.
        cancelCurrent()

        val recognizer: SpeechRecognizer? = try {
            // On-device (API 31+) when asked for and available, or when it is all the phone has;
            // otherwise the default service, and `recognizerIntent` asks it to prefer offline
            // recognition, as speech_to_text 7.5.0 did.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && onDeviceAvailable() &&
                (onDevice || !SpeechRecognizer.isRecognitionAvailable(context))
            ) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            } else {
                SpeechRecognizer.createSpeechRecognizer(context)
            }
        } catch (e: Exception) {
            null
        }
        if (recognizer == null) {
            call.reject("no speech recognizer", "error_listen_failed")
            return
        }

        val listener = SessionListener(sessionId, recognizer)
        recognizer.setRecognitionListener(listener)
        current = listener
        currentSessionId = sessionId
        try {
            recognizer.startListening(recognizerIntent(localeId, onDevice))
        } catch (e: Exception) {
            current = null
            currentSessionId = 0
            destroyLater(recognizer)
            call.reject(e.message ?: "startListening failed", "error_listen_failed")
            return
        }
        // The shared flag is true from the start so `stop` works; `listening` itself goes out from
        // the session's onReadyForSpeech.
        listening = true
        call.resolve()
    }

    /**
     * `stop` and `cancel` act on the current session when they carry no `sessionId` or carry its id;
     * a call that names another session does nothing.
     */
    private fun addresses(call: PluginCall): Boolean {
        val id = call.getInt("sessionId") ?: return true
        return id == currentSessionId
    }

    private fun onDeviceAvailable(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    // A phone with only the on-device recogniser (no general service) still has recognition.
    private fun recognitionAvailable(): Boolean =
        SpeechRecognizer.isRecognitionAvailable(context) || onDeviceAvailable()

    private fun recognizerIntent(localeId: String, onDevice: Boolean): Intent =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            if (localeId != Locale.getDefault().toLanguageTag()) {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, localeId)
            }
            if (onDevice) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 10)
        }

    /** Ends the current session's recogniser; later events of that session carry its old id. */
    private fun cancelCurrent() {
        val old = current
        current = null
        currentSessionId = 0
        listening = false
        val recognizer = old?.recognizer ?: return
        try {
            recognizer.cancel()
        } catch (e: Exception) {
            // Destroyed below.
        }
        destroyLater(recognizer)
    }

    /** Destroys exactly [recognizer], the object captured by the caller, never whatever is current later. */
    private fun destroyLater(recognizer: SpeechRecognizer) {
        main.postDelayed({
            try {
                recognizer.destroy()
            } catch (e: Exception) {
                // Already gone.
            }
        }, DESTROY_DELAY_MS)
    }

    private fun send(event: String, data: JSObject) {
        if (disposed) return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            notifyListeners(event, data)
        } else {
            main.post { if (!disposed) notifyListeners(event, data) }
        }
    }

    /** One session's callbacks. It holds its own id and recogniser and sends exactly one outcome. */
    private inner class SessionListener(val sessionId: Int, val recognizer: SpeechRecognizer) :
        RecognitionListener {
        private var done = false
        private var notListeningSent = false
        private var listeningSent = false
        private var maxRms = -100.0f

        private val isCurrent: Boolean
            get() = sessionId == currentSessionId

        private fun sendStatus(status: String) {
            send("status", JSObject().put("sessionId", sessionId).put("status", status))
        }

        private fun sendNotListening() {
            if (notListeningSent) return
            notListeningSent = true
            sendStatus("notListening")
        }

        private fun finish(error: String?) {
            if (done) return
            done = true
            send("outcome", JSObject().put("sessionId", sessionId).put("error", error ?: JSONObject.NULL))
            if (isCurrent) {
                listening = false
                current = null
                currentSessionId = 0
                destroyLater(recognizer)
            }
        }

        override fun onEndOfSpeech() {
            if (done) return
            sendNotListening()
        }

        override fun onResults(results: Bundle?) {
            if (done) return
            val said = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            if (!said.isNullOrEmpty()) {
                val score = results.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)?.firstOrNull()
                val alternates = JSArray()
                for (text in said) alternates.put(text)
                send(
                    "result",
                    JSObject()
                        .put("sessionId", sessionId)
                        .put("alternates", alternates)
                        .put("confidence", score?.toDouble() ?: -1.0)
                        .put("hasConfidenceRating", score != null)
                        .put("final", true),
                )
            }
            finish(null)
        }

        override fun onError(errorCode: Int) {
            if (done) return
            val code = if (errorCode == SpeechRecognizer.ERROR_NO_MATCH && maxRms < SPEECH_THRESHOLD_RMS) {
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT
            } else {
                errorCode
            }
            finish(errorName(code))
        }

        override fun onRmsChanged(rmsdB: Float) {
            if (rmsdB > maxRms) maxRms = rmsdB
        }

        override fun onPartialResults(partialResults: Bundle?) {}

        override fun onReadyForSpeech(params: Bundle?) {
            if (done || listeningSent || !isCurrent) return
            listeningSent = true
            sendStatus("listening")
        }

        override fun onBeginningOfSpeech() {}

        override fun onBufferReceived(buffer: ByteArray?) {}

        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    // SpeechChannel.kt: errorName. The newer codes are compile-time constants, safe on old phones.
    private fun errorName(code: Int): String = when (code) {
        SpeechRecognizer.ERROR_AUDIO -> "error_audio_error"
        SpeechRecognizer.ERROR_CLIENT -> "error_client"
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "error_permission"
        SpeechRecognizer.ERROR_NETWORK -> "error_network"
        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "error_network_timeout"
        SpeechRecognizer.ERROR_NO_MATCH -> "error_no_match"
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "error_busy"
        SpeechRecognizer.ERROR_SERVER -> "error_server"
        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "error_speech_timeout"
        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> "error_language_not_supported"
        SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "error_language_unavailable"
        SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> "error_server_disconnected"
        SpeechRecognizer.ERROR_TOO_MANY_REQUESTS -> "error_too_many_requests"
        else -> "error_unknown ($code)"
    }
}
