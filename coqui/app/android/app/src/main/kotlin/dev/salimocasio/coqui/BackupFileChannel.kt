package dev.salimocasio.coqui

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Saves the backup file where the learner picks, behind the method channel `coqui/backup_file`. The protocol is owned
 * by coqui_platform's backup_file_saver.dart: `saveDocument` with `{'fileName': String, 'mimeType': String, 'bytes':
 * ByteArray}`. It opens the system "save as" screen; the answer is true when the bytes are written, false when the
 * learner cancelled, and an error (`write_failed`) when the write fails. One save at a time: a second call while one
 * is open answers `busy`.
 */
class BackupFileChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "coqui/backup_file")
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "saveDocument") {
            result.notImplemented()
            return
        }
        val fileName = call.argument<String>("fileName")
        val mimeType = call.argument<String>("mimeType")
        val bytes = call.argument<ByteArray>("bytes")
        if (fileName.isNullOrEmpty() || mimeType.isNullOrEmpty() || bytes == null) {
            result.error("bad_args", "saveDocument needs fileName, mimeType and bytes", null)
            return
        }
        if (pending != null) {
            result.error("busy", "A backup file is already being saved", null)
            return
        }
        pending = result
        pendingBytes = bytes
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(mimeType)
                .putExtra(Intent.EXTRA_TITLE, fileName)
            activity.startActivityForResult(intent, REQUEST_CODE)
        } catch (e: Exception) {
            finish { it.error("write_failed", e.message, null) }
        }
    }

    /** Called from the activity's onActivityResult; true when the result was this channel's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        val bytes = pendingBytes
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            finish { it.success(false) }
            return true
        }
        pending = null
        pendingBytes = null
        Thread {
            try {
                val stream = activity.contentResolver.openOutputStream(uri, "wt")
                    ?: throw IllegalStateException("The file could not be opened for writing")
                stream.use { it.write(bytes) }
                main.post { result.success(true) }
            } catch (e: Exception) {
                main.post { result.error("write_failed", e.message, null) }
            }
        }.start()
        return true
    }

    private fun finish(answer: (MethodChannel.Result) -> Unit) {
        val result = pending
        pending = null
        pendingBytes = null
        if (result != null) answer(result)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        finish { it.error("disposed", "The app closed before the file was saved", null) }
    }

    private companion object {
        const val REQUEST_CODE = 0x0C0B
    }
}
