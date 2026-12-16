package dev.salimocasio.coqui.platform

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager

/**
 * RECORD_AUDIO, and whether the app has ever asked for it. Android cannot tell "never asked" from
 * "denied for good", so the speech plugin and the WebView's own request both note that they asked.
 */
internal object MicPermission {
    private const val PREFERENCES = "coqui_mic"
    private const val ASKED = "asked"

    fun granted(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    fun asked(context: Context): Boolean = preferences(context).getBoolean(ASKED, false)

    fun markAsked(context: Context) {
        preferences(context).edit().putBoolean(ASKED, true).apply()
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
}
