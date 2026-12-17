package dev.salimocasio.coqui.platform

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.activity.result.ActivityResult
import com.getcapacitor.JSArray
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
import java.util.concurrent.atomic.AtomicReference
import org.json.JSONObject

// In cacheDir; holds only backups on their way to the file the learner picked.
private const val STAGING_FOLDER = "coqui_backup_staging"
private const val PENDING_NAME = "pendingName"

// Per process, not per plugin instance: there can be more than one instance, and none may
// take the staged file of a save that is still running or start a second one.
private val purgedAtStart = AtomicBoolean(false)
// The pending file of the one running save: from `save` until it is copied and removed.
private val activeFile = AtomicReference<String?>(null)

/** Saves the backup file where the learner picks on the system "create document" screen. */
@CapacitorPlugin(name = "CoquiBackupFile")
class CoquiBackupFilePlugin : Plugin() {
    // No save can be active when the process starts, so every staged file is an abandoned one.
    override fun load() {
        if (purgedAtStart.compareAndSet(false, true)) {
            stagingFolder().listFiles()?.forEach { it.delete() }
        }
    }

    @PluginMethod
    fun purgeStaging(call: PluginCall) {
        try {
            val files = stagedFiles()
            val active = activeFile.get()
            val remaining = JSArray()
            for (file in files) {
                // The running save's file, or the temporary file it is being written to.
                val inUse = active != null &&
                    (file.name == active || file.name.startsWith("$active."))
                if (inUse || (!file.delete() && file.exists())) remaining.put(file.name)
            }
            call.resolve(JSObject().put("remaining", remaining))
        } catch (e: Exception) {
            call.reject(e.message ?: e.javaClass.simpleName, "IO", e)
        }
    }

    @PluginMethod
    fun save(call: PluginCall) {
        val fileName = call.getString("fileName")
        val text = call.getString("text")
        if (fileName.isNullOrEmpty() || text == null) {
            call.reject("save needs fileName and text", "BAD_ARGUMENT")
            return
        }
        startSave(call, fileName, text, "application/json", "json")
    }

    /** Saves UTF-8 text under the exact name; the picker is given the MIME essence. */
    @PluginMethod
    fun saveText(call: PluginCall) {
        val fileName = call.getString("fileName")
        val mimeType = call.getString("mimeType")
        val text = call.getString("text")
        val essence = mimeType?.let { TextMime.essence(it) }
        if (fileName == null || !TextMime.isPlainFileName(fileName) || essence == null || text == null) {
            call.reject("saveText needs a plain fileName, a UTF-8 text mimeType and text", "BAD_ARGUMENT")
            return
        }
        startSave(call, fileName, text, essence, "txt")
    }

    private fun startSave(call: PluginCall, fileName: String, text: String, mimeEssence: String, extension: String) {
        // Its own name, so no other save can overwrite or delete it.
        val marker = "${UUID.randomUUID()}.$extension"
        if (!activeFile.compareAndSet(null, marker)) {
            call.reject("A backup file is already being saved", "BUSY")
            return
        }
        try {
            // Capacitor copies the pending call into the saved instance state, which has a
            // small limit: the text waits in a file instead.
            writeAtomically(File(stagingFolder(), marker), text.toByteArray(Charsets.UTF_8))
            call.data.remove("text")
            call.data.put(PENDING_NAME, marker)
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(mimeEssence)
                .putExtra(Intent.EXTRA_TITLE, fileName)
            startActivityForResult(call, intent, "saveResult")
        } catch (e: Exception) {
            finish(marker)
            call.reject(e.message ?: e.javaClass.simpleName, "IO", e)
        }
    }

    @ActivityCallback
    private fun saveResult(call: PluginCall?, result: ActivityResult) {
        val name = call?.getString(PENDING_NAME)
        if (call == null || name == null) {
            activeFile.get()?.let { finish(it) }
            call?.reject("The backup to save is gone", "IO")
            return
        }
        // A process started again while the picker was open has not seen `save`.
        activeFile.compareAndSet(null, name)
        val uri = result.data?.data
        if (result.resultCode != Activity.RESULT_OK || uri == null) {
            finish(name)
            call.resolve(JSObject().put("location", JSONObject.NULL))
            return
        }
        PluginWork.run(call) {
            try {
                write(File(stagingFolder(), name), uri)
            } finally {
                finish(name)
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

    private fun finish(name: String) {
        File(stagingFolder(), name).delete()
        // `compareAndSet` matches identity: `name` may be an equal copy of the marker that is held.
        val held = activeFile.get()
        if (held == name) activeFile.compareAndSet(held, null)
    }

    private fun stagingFolder() = File(context.cacheDir, STAGING_FOLDER)

    // A listing that fails must not look like an empty folder.
    private fun stagedFiles(): List<File> {
        val folder = stagingFolder()
        if (!folder.exists()) return emptyList()
        return folder.listFiles()?.toList() ?: throw IOException("Could not list ${folder.name}")
    }
}
