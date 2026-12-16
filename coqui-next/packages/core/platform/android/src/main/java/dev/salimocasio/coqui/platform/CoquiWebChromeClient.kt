package dev.salimocasio.coqui.platform

import android.Manifest
import android.webkit.PermissionRequest
import androidx.activity.result.contract.ActivityResultContracts
import com.getcapacitor.Bridge
import com.getcapacitor.BridgeWebChromeClient

/**
 * Capacitor's WebChromeClient with a stricter permission rule: the only thing a page is ever given
 * is the microphone, and only the app's own origin ([MicOriginPolicy]). Capacitor's own handler
 * trusts `allowNavigation` hosts. Everything else is inherited.
 *
 * Must be created while the activity is being created: the permission launcher cannot be registered
 * later.
 */
class CoquiWebChromeClient(private val bridge: Bridge) : BridgeWebChromeClient(bridge) {
    private val launcher = bridge.registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted: Boolean -> answer(granted) }

    // The one request waiting for the system dialog. Main thread only.
    private var pending: PermissionRequest? = null

    override fun onPermissionRequest(request: PermissionRequest) {
        if (!MicOriginPolicy.allows(request.resources, request.origin?.toString(), bridge.appUrl)) {
            request.deny()
            return
        }
        val context = bridge.context
        if (MicPermission.granted(context)) {
            grant(request)
            return
        }
        if (pending != null || MicPermission.asked(context)) {
            request.deny()
            return
        }
        pending = request
        MicPermission.markAsked(context)
        launcher.launch(Manifest.permission.RECORD_AUDIO)
    }

    override fun onPermissionRequestCanceled(request: PermissionRequest) {
        if (pending === request) pending = null
        super.onPermissionRequestCanceled(request)
    }

    private fun answer(granted: Boolean) {
        val request = pending ?: return
        pending = null
        if (granted) grant(request) else request.deny()
    }

    private fun grant(request: PermissionRequest) {
        request.grant(arrayOf(MicOriginPolicy.AUDIO_CAPTURE))
    }
}
