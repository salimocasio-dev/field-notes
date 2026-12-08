package dev.salimocasio.coqui

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var phoneVoice: PhoneVoiceChannel? = null
    private var externalUrl: ExternalUrlChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        phoneVoice = PhoneVoiceChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        externalUrl = ExternalUrlChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        phoneVoice?.dispose()
        phoneVoice = null
        externalUrl?.dispose()
        externalUrl = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
