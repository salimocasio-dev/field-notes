package dev.salimocasio.coqui

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var phoneVoice: PhoneVoiceChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        phoneVoice = PhoneVoiceChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        phoneVoice?.dispose()
        phoneVoice = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
