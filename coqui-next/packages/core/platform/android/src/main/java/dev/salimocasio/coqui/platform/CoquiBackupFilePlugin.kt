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
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONObject

private const val PENDING_PREFIX = "coqui_backup_pending"
private const val PENDING_NAME = "pendingName"

/** Saves the backup file where the learner picks on the system "create document" screen. */
@CapacitorPlugin(name = "CoquiBackupFile")
class CoquiBackupFilePlugin : Plugin() {
    // From `save` until its pending file is copied and removed.
    private val busy = AtomicBoolean(false)

    @PluginMethod
    fun save(call: PluginCall) {
        val fileName = call.getString("fileName")
        val text = call.getString("text")
        if (fileName.isNullOrEmpty() || text == null) {
            call.reject("save needs fileName and text", "BAD_ARGUMENT")
            return
        }
        if (!busy.compareAndSet(false, true)) {
            call.reject("A backup file is already being saved", "BUSY")
            return
        }
        // Its own name, so no other save can overwrite or delete it.
        val pending = File(context.cacheDir, "$PENDING_PREFIX-${UUID.randomUUID()}.json")
        try {
            deleteLeftovers()
            // Capacitor copies the pending call into the saved instance state, which has a
            // small limit: the text waits in a file instead.
            writeAtomically(pending, text.toByteArray(Charsets.UTF_8))
            call.data.remove("text")
            call.data.put(PENDING_NAME, pending.name)
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/json")
                .putExtra(Intent.EXTRA_TITLE, fileName)
            startActivityForResult(call, intent, "saveResult")
        } catch (e: Exception) {
            pending.delete()
            busy.set(false)
            call.reject(e.message ?: e.javaClass.simpleName, "IO", e)
        }
    }

    @ActivityCallback
    private fun saveResult(call: PluginCall?, result: ActivityResult) {
        val name = call?.getString(PENDING_NAME)
        if (call == null || name == null) {
            busy.set(false)
            call?.reject("The backup to save is gone", "IO")
            return
        }
        // An instance made again while the picker was open has not seen `save`.
        busy.set(true)
        val pending = File(context.cacheDir, name)
        val uri = result.data?.data
        if (result.resultCode != Activity.RESULT_OK || uri == null) {
            pending.delete()
            busy.set(false)
            call.resolve(JSObject().put("location", JSONObject.NULL))
            return
        }
        PluginWork.run(call) {
            try {
                write(pending, uri)
            } finally {
                pending.delete()
                busy.set(false)
            }
            JSObject().put("location", uri.toString())
        }
    }

    private fun write(pending: File, uri: Uri) {
        try {
            val stream = context.contentResolver.openOutputStream(uri, "wt")
                ?: throw IOException("The file could not be opened for writing")
            stream.use { out -> pending.inputStream().use { it.copyTo(out) } }
        } catch (e: Exception) {
            // Do not leave half a backup under its name.
            runCatching { DocumentsContract.deleteDocument(context.contentResolver, uri) }
            throw e
        }
    }

    // Backups of an earlier run that never came back from the picker.
    private fun deleteLeftovers() {
        context.cacheDir.listFiles()
            ?.filter { it.name.startsWith(PENDING_PREFIX) }
            ?.forEach { it.delete() }
    }
}
