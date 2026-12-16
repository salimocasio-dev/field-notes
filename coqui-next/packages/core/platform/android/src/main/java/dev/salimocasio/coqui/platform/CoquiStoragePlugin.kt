package dev.salimocasio.coqui.platform

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.getcapacitor.JSArray
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import java.io.File
import java.io.IOException
import kotlinx.coroutines.flow.first
import org.json.JSONObject

// shared_preferences_android SharedPreferencesPlugin.kt: SHARED_PREFERENCES_NAME
private const val DATA_STORE_NAME = "FlutterSharedPreferences"

// shared_preferences_android strings.dart: listPrefix (also starts jsonListPrefix),
// doublePrefix and bigIntPrefix. Such a value is not a string.
private val RESERVED_PREFIXES = listOf(
    "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu",
    "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBEb3VibGUu",
    "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBCaWdJbnRlZ2Vy",
)

private const val KEY_PREFIX = "coqui."
private const val BOOK_FOLDER = "coqui_books"
private const val JOURNAL_FILE = "coqui_restore_journal.json"
private val BOOK_FILE_NAME = Regex("^[0-9a-f]+\\.book$")
// What `writeAtomically` leaves behind when the app is killed before the rename.
private val BOOK_STAGING_NAME = Regex("^[0-9a-f]+\\.book\\.[0-9]+-[0-9]+\\.tmp$")
private val JOURNAL_STAGING_NAME = Regex("^coqui_restore_journal\\.json\\.[0-9]+-[0-9]+\\.tmp$")
private const val MAX_BOOK_FILE_NAME = 205

// One DataStore per process for this file; a second instance would throw.
private val Context.coquiPreferences: DataStore<Preferences> by
    preferencesDataStore(DATA_STORE_NAME)

/** Preferences, book files and the restore journal, where the Flutter app kept them. */
@CapacitorPlugin(name = "CoquiStorage")
class CoquiStoragePlugin : Plugin() {
    private val preferences: DataStore<Preferences>
        get() = context.applicationContext.coquiPreferences

    @PluginMethod
    fun prefsGetAll(call: PluginCall) = PluginWork.run(call) {
        val entries = JSObject()
        for ((key, value) in preferences.data.first().asMap()) {
            if (key.name.startsWith(KEY_PREFIX) && value is String && !isReserved(value)) {
                entries.put(key.name, value)
            }
        }
        JSObject().put("entries", entries)
    }

    @PluginMethod
    fun prefsSet(call: PluginCall) = PluginWork.run(call) {
        val key = preferenceKey(call)
        val value = call.requireString("value")
        if (isReserved(value)) throw BadArgumentException("The value has a reserved prefix")
        preferences.edit { it[stringPreferencesKey(key)] = value }
        null
    }

    @PluginMethod
    fun prefsRemove(call: PluginCall) = PluginWork.run(call) {
        val key = preferenceKey(call)
        // Preference keys are equal by name, so this removes a value of any type.
        preferences.edit { it.remove(stringPreferencesKey(key)) }
        null
    }

    @PluginMethod
    fun prefsKeys(call: PluginCall) = PluginWork.run(call) {
        val keys = JSArray()
        for (key in preferences.data.first().asMap().keys) {
            if (key.name.startsWith(KEY_PREFIX)) keys.put(key.name)
        }
        JSObject().put("keys", keys)
    }

    // `edit` returns only once the change is on disk; running after the earlier calls is enough.
    @PluginMethod
    fun prefsFlush(call: PluginCall) = PluginWork.run(call) { null }

    @PluginMethod
    fun booksWrite(call: PluginCall) = PluginWork.run(call) {
        val file = bookFile(call)
        writeAtomically(file, call.requireString("content").toByteArray(Charsets.UTF_8))
        null
    }

    @PluginMethod
    fun booksRead(call: PluginCall) = PluginWork.run(call) {
        JSObject().put("content", readUtf8(bookFile(call)) ?: JSONObject.NULL)
    }

    @PluginMethod
    fun booksDelete(call: PluginCall) = PluginWork.run(call) {
        deleteIfPresent(bookFile(call))
        null
    }

    @PluginMethod
    fun booksList(call: PluginCall) = PluginWork.run(call) {
        val names = JSArray()
        val staging = JSArray()
        for (file in filesIn(bookFolder())) {
            names.put(file.name)
            if (BOOK_STAGING_NAME.matches(file.name)) staging.put(file.name)
        }
        JSObject().put("fileNames", names).put("stagingNames", staging)
    }

    @PluginMethod
    fun booksDeleteStaging(call: PluginCall) = PluginWork.run(call) {
        val name = call.requireString("fileName")
        if (!BOOK_STAGING_NAME.matches(name)) throw BadArgumentException("Not a staging file name")
        deleteIfPresent(File(bookFolder(), name))
        null
    }

    @PluginMethod
    fun journalRead(call: PluginCall) = PluginWork.run(call) {
        JSObject().put("text", readUtf8(journalFile()) ?: JSONObject.NULL)
    }

    @PluginMethod
    fun journalWrite(call: PluginCall) = PluginWork.run(call) {
        writeAtomically(journalFile(), call.requireString("text").toByteArray(Charsets.UTF_8))
        null
    }

    @PluginMethod
    fun journalClear(call: PluginCall) = PluginWork.run(call) {
        var failure: Exception? = null
        try {
            for (file in filesIn(context.filesDir)) {
                if (JOURNAL_STAGING_NAME.matches(file.name)) {
                    try {
                        deleteIfPresent(file)
                    } catch (e: Exception) {
                        if (failure == null) failure = e
                    }
                }
            }
        } catch (e: Exception) {
            failure = e
        }
        try {
            deleteIfPresent(journalFile())
        } catch (e: Exception) {
            if (failure == null) failure = e
        }
        failure?.let { throw it }
        null
    }

    @PluginMethod
    fun journalStagingNames(call: PluginCall) = PluginWork.run(call) {
        val names = JSArray()
        for (file in filesIn(context.filesDir)) {
            if (JOURNAL_STAGING_NAME.matches(file.name)) names.put(file.name)
        }
        JSObject().put("names", names)
    }

    private fun filesIn(folder: File): List<File> {
        if (!folder.exists()) return emptyList()
        val files = folder.listFiles() ?: throw IOException("Could not list ${folder.name}")
        return files.filter { it.isFile }
    }

    private fun isReserved(value: String) = RESERVED_PREFIXES.any { value.startsWith(it) }

    private fun preferenceKey(call: PluginCall): String {
        val key = call.requireString("key")
        if (!key.startsWith(KEY_PREFIX)) throw BadArgumentException("Not a $KEY_PREFIX key")
        return key
    }

    // path_provider's application support folder on Android is filesDir.
    private fun bookFolder() = File(context.filesDir, BOOK_FOLDER)

    private fun journalFile() = File(context.filesDir, JOURNAL_FILE)

    private fun bookFile(call: PluginCall): File {
        val name = call.requireString("fileName")
        if (name.length > MAX_BOOK_FILE_NAME || !BOOK_FILE_NAME.matches(name)) {
            throw BadArgumentException("Not a book file name")
        }
        return File(bookFolder(), name)
    }
}
