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
        preferences.edit { it.remove(stringPreferencesKey(key)) }
        null
    }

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
        val folder = bookFolder()
        val names = JSArray()
        if (folder.exists()) {
            val files = folder.listFiles() ?: throw IOException("Could not list the books")
            for (file in files) if (file.isFile) names.put(file.name)
        }
        JSObject().put("fileNames", names)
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
        deleteIfPresent(journalFile())
        null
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
