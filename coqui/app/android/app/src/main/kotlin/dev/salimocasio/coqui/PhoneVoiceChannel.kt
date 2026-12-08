package dev.salimocasio.coqui

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.Locale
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

    @Volatile
    private var disposed = false
    private var tts: TextToSpeech? = null

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
        try {
            tts = TextToSpeech(context.applicationContext) { status ->
                if (disposed) return@TextToSpeech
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
        } catch (e: Exception) {
            tts = null
        }
    }

    private fun send(method: String, args: Any?) {
        if (disposed) return
        main.post {
            if (disposed) return@post
            try {
                channel.invokeMethod(method, args)
            } catch (e: Exception) {
            }
        }
    }

    private fun done(utteranceId: String?, ok: Boolean) {
        val id = utteranceId?.toIntOrNull() ?: return
        send("done", mapOf("id" to id, "ok" to ok))
    }

    private val languages: Map<String, String> by lazy {
        val m = HashMap<String, String>()
        for (code in Locale.getISOLanguages()) {
            runCatching { m[Locale(code).isO3Language] = code }
        }
        m
    }

    private val countries: Map<String, String> by lazy {
        val m = HashMap<String, String>()
        for (code in Locale.getISOCountries()) {
            runCatching { m[Locale("", code).isO3Country] = code }
        }
        m
    }

    /** `es-US` for a locale, also when the engine reports ISO-3 codes such as `spa` and `USA`. */
    private fun tagOf(locale: Locale): String {
        var lang = locale.language
        if (lang.length == 3) lang = languages[lang] ?: lang
        var country = locale.country
        if (country.length == 3 && country.all { it.isLetter() }) {
            country = countries[country] ?: country
        }
        return if (country.isEmpty()) lang else "$lang-$country"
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
        } catch (e: Exception) {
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
                                "lang" to tagOf(it.locale),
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
        } catch (e: Exception) {
            try {
                result.success(if (call.method == "speak") false else null)
            } catch (e: Exception) {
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
        disposed = true
        try {
            channel.setMethodCallHandler(null)
            tts?.stop()
            tts?.shutdown()
        } catch (e: Exception) {
        }
        tts = null
        ready = false
    }
}
