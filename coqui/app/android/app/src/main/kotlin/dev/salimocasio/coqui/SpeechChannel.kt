package dev.salimocasio.coqui

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.util.Locale
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's speech recogniser for Dart: android.speech.SpeechRecognizer behind the method channel
 * `dev.salimocasio.coqui/speech`. The protocol is owned by coqui_platform's phone_speech.dart
 * (`ChannelSpeechPlugin`): `hasPermission`, `initialize`, `listen` (`{sessionId, localeId, onDevice}`),
 * `stop` and `cancel` (each with an optional `{sessionId}`: they act only when it is absent or the
 * current session's), and the events `status`, `result` and `outcome`, each tagged with its `sessionId`.
 *
 * `listening` goes out when audio capture is ready: from the session's `onReadyForSpeech`, which may
 * come after `listen` answers.
 *
 * There is no timer here and no pause or length extra: every stop comes from coqui_platform's timers.
 *
 * Every `listen` makes a new recogniser and binds a new [SessionListener] holding that session's id.
 * A listener whose id is not [currentSessionId] touches no shared state (not [listening], not the
 * recogniser): it only reports, tagged, what it saw, and Dart drops what is stale.
 */
class SpeechChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dev.salimocasio.coqui/speech")
    private val main = Handler(Looper.getMainLooper())

    private var disposed = false
    private var currentSessionId = 0
    private var listening = false
    private var current: SessionListener? = null
    private val pendingInitialize = mutableListOf<MethodChannel.Result>()

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasPermission" -> result.success(permissionGranted() && recognitionAvailable())
            "initialize" -> initialize(result)
            "listen" -> listen(call, result)
            "stop" -> {
                if (addresses(call)) {
                    try {
                        if (listening) current?.recognizer?.stopListening()
                    } catch (e: Exception) {
                        // The session's own outcome reports a failure.
                    }
                }
                result.success(null)
            }
            "cancel" -> {
                if (addresses(call)) cancelCurrent()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * `stop` and `cancel` act on the current session when they carry no `sessionId` or carry its id;
     * a call that names another session does nothing.
     */
    private fun addresses(call: MethodCall): Boolean {
        val id = call.argument<Int>("sessionId") ?: return true
        return id == currentSessionId
    }

    private fun permissionGranted(): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun onDeviceAvailable(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    // A phone with only the on-device recogniser (no general service) still has recognition.
    private fun recognitionAvailable(): Boolean =
        SpeechRecognizer.isRecognitionAvailable(activity) || onDeviceAvailable()

    private fun initialize(result: MethodChannel.Result) {
        if (permissionGranted()) {
            result.success(recognitionAvailable())
            return
        }
        val first = pendingInitialize.isEmpty()
        pendingInitialize.add(result)
        if (first) activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_CODE)
    }

    /** Called from the activity's onRequestPermissionsResult; true when the result was this channel's. */
    fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_CODE) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val answer = granted && recognitionAvailable()
        val waiting = pendingInitialize.toList()
        pendingInitialize.clear()
        for (r in waiting) r.success(answer)
        return true
    }

    private fun listen(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<Int>("sessionId")
        val localeId = call.argument<String>("localeId")
        val onDevice = call.argument<Boolean>("onDevice") ?: false
        if (sessionId == null || localeId == null) {
            result.error("error_client", "listen needs sessionId and localeId", null)
            return
        }
        if (!permissionGranted()) {
            result.error("error_permission", "microphone permission not granted", null)
            return
        }
        // The previous session goes first, and nothing of it is touched again.
        cancelCurrent()

        val recognizer: SpeechRecognizer? = try {
            // On-device (API 31+) when asked for and available, or when it is all the phone has;
            // otherwise the default service, and `recognizerIntent` asks it to prefer offline
            // recognition, as speech_to_text 7.5.0 did.
            if (onDeviceAvailable() && (onDevice || !SpeechRecognizer.isRecognitionAvailable(activity))) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            } else {
                SpeechRecognizer.createSpeechRecognizer(activity)
            }
        } catch (e: Exception) {
            null
        }
        if (recognizer == null) {
            result.error("error_listen_failed", "no speech recognizer", null)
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
            result.error("error_listen_failed", e.message, null)
            return
        }
        // The shared flag is true from the start so `stop` works; `listening` itself goes out from the
        // session's onReadyForSpeech.
        listening = true
        result.success(true)
    }

    private fun recognizerIntent(localeId: String, onDevice: Boolean): Intent =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.applicationInfo.packageName)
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

    private fun send(method: String, args: Map<String, Any?>) {
        if (disposed) return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            channel.invokeMethod(method, args)
        } else {
            main.post { if (!disposed) channel.invokeMethod(method, args) }
        }
    }

    fun dispose() {
        cancelCurrent()
        disposed = true
        channel.setMethodCallHandler(null)
        for (r in pendingInitialize) r.success(false)
        pendingInitialize.clear()
    }

    /** One session's callbacks. It holds its own id and recogniser and sends exactly one outcome. */
    private inner class SessionListener(val sessionId: Int, val recognizer: SpeechRecognizer) : RecognitionListener {
        private var done = false
        private var notListeningSent = false
        private var listeningSent = false
        private var maxRms = -100.0f

        private val isCurrent: Boolean
            get() = sessionId == currentSessionId

        private fun sendNotListening() {
            if (notListeningSent) return
            notListeningSent = true
            send("status", mapOf("sessionId" to sessionId, "status" to "notListening"))
        }

        private fun finish(error: String?) {
            if (done) return
            done = true
            send("outcome", mapOf("sessionId" to sessionId, "error" to error))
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
            if (said != null && said.isNotEmpty()) {
                val scores = results?.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)
                val hasScore = scores != null && scores.isNotEmpty()
                send(
                    "result",
                    mapOf(
                        "sessionId" to sessionId,
                        "alternates" to said.toList(),
                        "confidence" to (if (hasScore) scores!![0].toDouble() else -1.0),
                        "hasConfidenceRating" to hasScore,
                        "final" to true,
                    ),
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
            send("status", mapOf("sessionId" to sessionId, "status" to "listening"))
        }
        override fun onBeginningOfSpeech() {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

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

    private companion object {
        const val PERMISSION_CODE = 28411
        const val DESTROY_DELAY_MS = 50L

        // speech_to_text 7.5.0's threshold: a "no match" that never heard a sound is a speech timeout.
        const val SPEECH_THRESHOLD_RMS = 9
    }
}
