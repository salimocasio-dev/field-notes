package dev.salimocasio.coqui.platform

import android.content.Intent
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import org.json.JSONObject

/**
 * Foreground/background and incoming intents. With `singleTop` the running activity gets
 * later intents, so the latest one is kept here.
 */
@CapacitorPlugin(name = "CoquiLifecycle")
class CoquiLifecyclePlugin : Plugin() {
    private var latest: Intent? = null

    override fun load() {
        latest = activity?.intent
    }

    override fun handleOnResume() {
        super.handleOnResume()
        stateChanged("active")
    }

    override fun handleOnPause() {
        super.handleOnPause()
        stateChanged("background")
    }

    override fun handleOnNewIntent(intent: Intent) {
        super.handleOnNewIntent(intent)
        // BridgeActivity replays the launch intent here once; launchIntent() already has it.
        if (intent === latest) return
        latest = intent
        // Kept until a listener is there.
        notifyListeners("newIntent", describe(intent), true)
    }

    @PluginMethod
    fun launchIntent(call: PluginCall) {
        call.resolve(JSObject().put("intent", latest?.let { describe(it) } ?: JSONObject.NULL))
    }

    private fun stateChanged(state: String) {
        notifyListeners("appStateChange", JSObject().put("state", state))
    }

    private fun describe(intent: Intent) = JSObject()
        .put("action", intent.action ?: JSONObject.NULL)
        .put("data", intent.dataString ?: JSONObject.NULL)
        .put("type", intent.type ?: JSONObject.NULL)
        .put("text", intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: JSONObject.NULL)
}
