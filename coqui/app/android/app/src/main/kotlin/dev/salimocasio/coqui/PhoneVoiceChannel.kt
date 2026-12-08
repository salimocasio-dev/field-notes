package dev.salimocasio.coqui

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's own offline voice for Dart: android.speech.tts.TextToSpeech behind the method channel
 * `dev.salimocasio.coqui/phone_voice`. The protocol is owned by coqui_platform's channel_synthesizer.dart.
 */
class PhoneVoiceChannel(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dev.salimocasio.coqui/phone_voice")
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var ready = false
    private var tts: TextToSpeech? = null

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
        try {
            tts = TextToSpeech(context.applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    send("voicesChanged", null)
                }
            }
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}

                override fun onDone(utteranceId: String?) = done(utteranceId, true)

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) = done(utteranceId, false)

                override fun onError(utteranceId: String?, errorCode: Int) = done(utteranceId, false)

                override fun onStop(utteranceId: String?, interrupted: Boolean) = done(utteranceId, false)
            })
        } catch (_: Exception) {
            tts = null
        }
    }

    private fun send(method: String, args: Any?) {
        main.post {
            try {
                channel.invokeMethod(method, args)
            } catch (_: Exception) {
            }
        }
    }

    private fun done(utteranceId: String?, ok: Boolean) {
        val id = utteranceId?.toIntOrNull() ?: return
        send("done", mapOf("id" to id, "ok" to ok))
    }

    private fun isLocal(v: Voice): Boolean {
        val features = v.features
        return !v.isNetworkConnectionRequired &&
            (features == null ||
                (!features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) &&
                    !features.contains(TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS)))
    }

    private fun voiceList(): Set<Voice> {
        return try {
            tts?.voices ?: emptySet()
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "voices" -> {
                    if (!ready) {
                        result.success(emptyList<Map<String, Any>>())
                        return
                    }
                    result.success(
                        voiceList().map {
                            mapOf(
                                "id" to it.name,
                                "lang" to it.locale.toLanguageTag(),
                                "local" to isLocal(it),
                            )
                        },
                    )
                }

                "speak" -> result.success(speak(call))
                "stop" -> {
                    tts?.stop()
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            try {
                result.success(if (call.method == "speak") false else null)
            } catch (_: Exception) {
            }
        }
    }

    private fun speak(call: MethodCall): Boolean {
        val engine = tts
        if (!ready || engine == null) return false
        val id = (call.argument<Any>("id") as? Number)?.toInt() ?: return false
        val text = call.argument<String>("text") ?: return false
        val name = call.argument<String>("voice") ?: return false
        val voice = voiceList().firstOrNull { it.name == name } ?: return false
        if (!isLocal(voice)) return false
        if (engine.setVoice(voice) != TextToSpeech.SUCCESS) return false
        return engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id.toString()) == TextToSpeech.SUCCESS
    }

    fun dispose() {
        try {
            channel.setMethodCallHandler(null)
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {
        }
        tts = null
        ready = false
    }
}
