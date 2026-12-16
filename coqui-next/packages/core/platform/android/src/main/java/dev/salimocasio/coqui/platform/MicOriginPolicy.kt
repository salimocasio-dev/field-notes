package dev.salimocasio.coqui.platform

import java.net.URI

/**
 * Who may use the microphone from a page in the WebView: audio capture and nothing else, from an
 * origin whose scheme, host and effective port are the app URL's. `allowNavigation` hosts are not
 * the app. The same rule as `src/audio/mic-origin.ts`; no Android types, so it runs on a plain JVM.
 */
object MicOriginPolicy {
    /** `PermissionRequest.RESOURCE_AUDIO_CAPTURE`. */
    const val AUDIO_CAPTURE = "android.webkit.resource.AUDIO_CAPTURE"

    fun allows(resources: Array<String>, origin: String?, appUrl: String?): Boolean {
        if (resources.size != 1 || resources[0] != AUDIO_CAPTURE) return false
        val asking = originParts(origin) ?: return false
        return asking == originParts(appUrl)
    }

    private fun originParts(url: String?): String? {
        if (url == null) return null
        return try {
            val parsed = URI(url)
            val scheme = parsed.scheme?.lowercase() ?: return null
            val host = parsed.host?.lowercase()
            if (host.isNullOrEmpty() || parsed.rawUserInfo != null) return null
            // only no port (-1) is the scheme's default; an explicit 0 is a port of its own
            val port = if (parsed.port != -1) {
                parsed.port
            } else {
                when (scheme) {
                    "http" -> 80
                    "https" -> 443
                    else -> -1
                }
            }
            "$scheme://$host:$port"
        } catch (e: Exception) {
            null
        }
    }
}
