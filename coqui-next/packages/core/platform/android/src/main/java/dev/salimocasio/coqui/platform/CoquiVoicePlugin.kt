package dev.salimocasio.coqui.platform

import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import com.getcapacitor.JSArray
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import java.util.Locale

/**
 * The phone's own offline voice: android.speech.tts.TextToSpeech. The protocol is
 * `NativeVoicePlugin` in `src/audio/native-audio-plugins.ts` (the Flutter app's PhoneVoiceChannel).
 */
@CapacitorPlugin(name = "CoquiVoice")
class CoquiVoicePlugin : Plugin() {
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var ready = false

    @Volatile
    private var disposed = false
    private var tts: TextToSpeech? = null

    override fun load() {
        try {
            tts = TextToSpeech(context.applicationContext) { status ->
                if (disposed) return@TextToSpeech
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    send("voicesChanged", JSObject())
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

    // PhoneVoiceChannel.kt: "voices"
    @PluginMethod
    fun voices(call: PluginCall) {
        val list = JSArray()
        if (ready) {
            for (voice in voiceList()) {
                list.put(
                    JSObject()
                        .put("id", voice.name)
                        .put("lang", tagOf(voice.locale))
                        .put("local", isLocal(voice)),
                )
            }
        }
        call.resolve(JSObject().put("voices", list))
    }

    @PluginMethod
    fun speak(call: PluginCall) {
        val started = try {
            start(call)
        } catch (e: Exception) {
            false
        }
        call.resolve(JSObject().put("started", started))
    }

    @PluginMethod
    fun stop(call: PluginCall) {
        try {
            tts?.stop()
        } catch (e: Exception) {
            // Nothing to stop.
        }
        call.resolve()
    }

    // PhoneVoiceChannel.kt: dispose
    override fun handleOnDestroy() {
        disposed = true
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (e: Exception) {
            // Already gone.
        }
        tts = null
        ready = false
        super.handleOnDestroy()
    }

    // PhoneVoiceChannel.kt: speak
    private fun start(call: PluginCall): Boolean {
        val engine = tts
        if (!ready || engine == null) return false
        val id = (call.data.opt("id") as? Number)?.toInt() ?: return false
        val text = call.getString("text") ?: return false
        val name = call.getString("voice") ?: return false
        val voice = voiceList().firstOrNull { it.name == name } ?: return false
        if (!isLocal(voice)) return false
        if (engine.setVoice(voice) != TextToSpeech.SUCCESS) return false
        return engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id.toString()) == TextToSpeech.SUCCESS
    }

    private fun send(event: String, data: JSObject) {
        if (disposed) return
        main.post {
            if (disposed) return@post
            notifyListeners(event, data)
        }
    }

    private fun done(utteranceId: String?, ok: Boolean) {
        val id = utteranceId?.toIntOrNull() ?: return
        send("done", JSObject().put("id", id).put("ok", ok))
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
}
