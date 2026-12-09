package dev.salimocasio.coqui

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var phoneVoice: PhoneVoiceChannel? = null
    private var externalUrl: ExternalUrlChannel? = null
    private var backupFile: BackupFileChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        phoneVoice = PhoneVoiceChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        externalUrl = ExternalUrlChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        backupFile = BackupFileChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backupFile?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        phoneVoice?.dispose()
        phoneVoice = null
        externalUrl?.dispose()
        externalUrl = null
        backupFile?.dispose()
        backupFile = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
