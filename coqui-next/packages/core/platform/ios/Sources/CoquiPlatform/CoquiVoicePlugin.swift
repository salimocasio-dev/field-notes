import AVFoundation
import Capacitor
import Foundation

/// The phone's own offline voice: AVSpeechSynthesizer. The protocol is `NativeVoicePlugin` in
/// `src/audio/native-audio-plugins.ts` (the Flutter app's PhoneVoiceChannel).
@objc(CoquiVoicePlugin)
public class CoquiVoicePlugin: CAPPlugin, CAPBridgedPlugin, AVSpeechSynthesizerDelegate {
    public let identifier = "CoquiVoicePlugin"
    public let jsName = "CoquiVoice"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "voices", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "speak", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise)
    ]

    // Main thread only.
    private var synth = AVSpeechSynthesizer()
    private var ids: [ObjectIdentifier: Int] = [:]
    private var voicesObserver: NSObjectProtocol?

    override public func load() {
        synth.delegate = self
        if #available(iOS 17.0, *) {
            voicesObserver = NotificationCenter.default.addObserver(
                forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.notifyListeners("voicesChanged", data: [:])
            }
        }
    }

    deinit {
        if let observer = voicesObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Personal and novelty voices are never offered.
    private func isAllowed(_ voice: AVSpeechSynthesisVoice) -> Bool {
        if #available(iOS 17.0, *) {
            return !voice.voiceTraits.contains(.isPersonalVoice)
                && !voice.voiceTraits.contains(.isNoveltyVoice)
        }
        return true
    }

    // PhoneVoiceChannel: "voices"
    @objc func voices(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let list: [[String: Any]] = AVSpeechSynthesisVoice.speechVoices()
                .filter { self.isAllowed($0) }
                .map { ["id": $0.identifier, "lang": $0.language, "local": true] }
            call.resolve(["voices": list])
        }
    }

    // PhoneVoiceChannel: "speak"
    @objc func speak(_ call: CAPPluginCall) {
        guard let id = call.getInt("id"), let text = call.getString("text"),
            let voiceId = call.getString("voice")
        else {
            call.resolve(["started": false])
            return
        }
        DispatchQueue.main.async {
            guard let voice = AVSpeechSynthesisVoice(identifier: voiceId), self.isAllowed(voice) else {
                call.resolve(["started": false])
                return
            }
            // Speaking still works in the session that is there, so a refused change is not fatal.
            try? AudioSessionController.shared.apply(.spoken)
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            self.ids[ObjectIdentifier(utterance)] = id
            self.synth.speak(utterance)
            call.resolve(["started": true])
        }
    }

    @objc func stop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            self.synth.stopSpeaking(at: .immediate)
            call.resolve()
        }
    }

    private func finish(_ utterance: AVSpeechUtterance, ok: Bool) {
        let key = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let id = self.ids.removeValue(forKey: key) else { return }
            self.notifyListeners("done", data: ["id": id, "ok": ok])
        }
    }

    public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        finish(utterance, ok: true)
    }

    public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        finish(utterance, ok: false)
    }
}
