package dev.salimocasio.coqui.platform

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.activity.result.ActivityResult
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.ActivityCallback
import com.getcapacitor.annotation.CapacitorPlugin
import java.io.File
import java.io.IOException
import org.json.JSONObject

private const val PENDING_FILE = "coqui_backup_pending.json"

/** Saves the backup file where the learner picks on the system "create document" screen. */
@CapacitorPlugin(name = "CoquiBackupFile")
class CoquiBackupFilePlugin : Plugin() {
    private var picking = false

    @PluginMethod
    fun save(call: PluginCall) {
        val fileName = call.getString("fileName")
        val text = call.getString("text")
        if (fileName.isNullOrEmpty() || text == null) {
            call.reject("save needs fileName and text", "BAD_ARGUMENT")
            return
        }
        if (picking) {
            call.reject("A backup file is already being saved", "BUSY")
            return
        }
        try {
            // Capacitor copies the pending call into the saved instance state, which has a
            // small limit: the text waits in a file instead.
            writeAtomically(pendingFile(), text.toByteArray(Charsets.UTF_8))
            call.data.remove("text")
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/json")
                .putExtra(Intent.EXTRA_TITLE, fileName)
            picking = true
            startActivityForResult(call, intent, "saveResult")
        } catch (e: Exception) {
            picking = false
            pendingFile().delete()
            call.reject(e.message ?: e.javaClass.simpleName, "IO", e)
        }
    }

    @ActivityCallback
    private fun saveResult(call: PluginCall?, result: ActivityResult) {
        picking = false
        if (call == null) return
        val uri = result.data?.data
        if (result.resultCode != Activity.RESULT_OK || uri == null) {
            pendingFile().delete()
            call.resolve(JSObject().put("location", JSONObject.NULL))
            return
        }
        PluginWork.run(call) {
            try {
                write(uri)
            } finally {
                pendingFile().delete()
            }
            JSObject().put("location", uri.toString())
        }
    }

    private fun write(uri: Uri) {
        try {
            val stream = context.contentResolver.openOutputStream(uri, "wt")
                ?: throw IOException("The file could not be opened for writing")
            stream.use { out -> pendingFile().inputStream().use { it.copyTo(out) } }
        } catch (e: Exception) {
            // Do not leave half a backup under its name.
            runCatching { DocumentsContract.deleteDocument(context.contentResolver, uri) }
            throw e
        }
    }

    private fun pendingFile() = File(context.cacheDir, PENDING_FILE)
}
