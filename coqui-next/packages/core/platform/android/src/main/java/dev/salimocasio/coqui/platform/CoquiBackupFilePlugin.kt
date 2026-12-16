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
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import org.json.JSONObject

// In cacheDir; holds only backups on their way to the file the learner picked.
private const val STAGING_FOLDER = "coqui_backup_staging"
private const val PENDING_NAME = "pendingName"

private class ActiveSave(val pending: File, val marker: String)

// Per process, not per plugin instance: an instance made again with the activity must not
// take the staged file of a save that is still running.
private val purgedAtStart = AtomicBoolean(false)
private val activeFile = AtomicReference<String?>(null)
private val activeSaves = ConcurrentHashMap<String, ActiveSave>()

/** Saves the backup file where the learner picks on the system "create document" screen. */
@CapacitorPlugin(name = "CoquiBackupFile")
class CoquiBackupFilePlugin : Plugin() {
    // From `save` until its pending file is copied and removed.
    private val busy = AtomicBoolean(false)
    @Volatile private var currentSave: ActiveSave? = null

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
        if (!busy.compareAndSet(false, true)) {
            call.reject("A backup file is already being saved", "BUSY")
            return
        }
        // Its own name, so no other save can overwrite or delete it.
        // Keep the exact String reference put in `activeFile`, so `compareAndSet` matches identity.
        val marker = "${UUID.randomUUID()}.json"
        val state = ActiveSave(File(stagingFolder(), marker), marker)
        currentSave = state
        activeSaves[marker] = state
        activeFile.set(marker)
        try {
            // Capacitor copies the pending call into the saved instance state, which has a
            // small limit: the text waits in a file instead.
            writeAtomically(state.pending, text.toByteArray(Charsets.UTF_8))
            call.data.remove("text")
            call.data.put(PENDING_NAME, marker)
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/json")
                .putExtra(Intent.EXTRA_TITLE, fileName)
            startActivityForResult(call, intent, "saveResult")
        } catch (e: Exception) {
            finish(state)
            call.reject(e.message ?: e.javaClass.simpleName, "IO", e)
        }
    }

    @ActivityCallback
    private fun saveResult(call: PluginCall?, result: ActivityResult) {
        val name = call?.getString(PENDING_NAME)
        if (call == null || name == null) {
            currentSave?.let { finish(it) }
            busy.set(false)
            call?.reject("The backup to save is gone", "IO")
            return
        }
        // An instance made again while the picker was open has not seen `save`.
        // Look up the original state by value so `finish` CASes with the exact stored reference.
        busy.set(true)
        val state = activeSaves[name] ?: ActiveSave(File(stagingFolder(), name), name).also {
            activeSaves[it.marker] = it
            activeFile.compareAndSet(null, it.marker)
        }
        val uri = result.data?.data
        if (result.resultCode != Activity.RESULT_OK || uri == null) {
            finish(state)
            call.resolve(JSObject().put("location", JSONObject.NULL))
            return
        }
        PluginWork.run(call) {
            try {
                write(state.pending, uri)
            } finally {
                finish(state)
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

    private fun finish(state: ActiveSave) {
        if (currentSave === state) currentSave = null
        activeSaves.remove(state.marker, state)
        state.pending.delete()
        activeFile.compareAndSet(state.marker, null)
        busy.set(false)
    }

    private fun stagingFolder() = File(context.cacheDir, STAGING_FOLDER)

    // A listing that fails must not look like an empty folder.
    private fun stagedFiles(): List<File> {
        val folder = stagingFolder()
        if (!folder.exists()) return emptyList()
        return folder.listFiles()?.toList() ?: throw IOException("Could not list ${folder.name}")
    }
}
