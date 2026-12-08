package dev.salimocasio.coqui

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Opens an http or https link outside Coquí, in the phone's browser, behind the method channel
 * `coqui/external_url`. The protocol is owned by coqui_platform's channel_external_url_opener.dart: `openUrl` with
 * `{'url': String}`, answered with a bool. Anything that is not http or https with a host, or that cannot be
 * opened, answers false; nothing is thrown.
 */
class ExternalUrlChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "coqui/external_url")

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "openUrl") {
            result.notImplemented()
            return
        }
        result.success(open(call.argument<String>("url")))
    }

    private fun open(text: String?): Boolean {
        if (text == null) return false
        return try {
            val uri = Uri.parse(text)
            val scheme = uri.scheme?.lowercase()
            if ((scheme != "http" && scheme != "https") || uri.host.isNullOrEmpty()) return false
            val intent = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
            activity.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: Exception) {
            false
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
