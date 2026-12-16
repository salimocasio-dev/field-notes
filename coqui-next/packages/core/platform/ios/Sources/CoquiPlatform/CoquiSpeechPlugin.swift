import AVFoundation
import Capacitor
import Foundation
import Speech

/// The phone's speech recogniser: SFSpeechRecognizer. The protocol is `NativeSpeechPlugin` in
/// `src/audio/native-audio-plugins.ts` (the Flutter app's SpeechChannel): `hasPermission`,
/// `initialize`, `listen` (`{sessionId, localeId, onDevice}`), `stop`, `cancel`, and the events
/// `status`, `result` and `outcome`, each tagged with its `sessionId`.
///
/// There is no timer here and no pause or length setting: every stop comes from the TypeScript timers.
///
/// Each task has its own `SpeechTaskDelegate` holding that session's id. A delegate whose id is not
/// the current one never touches the audio engine, the input tap, the current task or any result: it
/// only removes its own entry and reports its one outcome, tagged, which TypeScript drops when stale.
@objc(CoquiSpeechPlugin)
public class CoquiSpeechPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiSpeechPlugin"
    public let jsName = "CoquiSpeech"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "hasPermission", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "initialize", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "listen", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cancel", returnType: CAPPluginReturnPromise)
    ]

    // Everything below is touched on the main thread only.
    private var audioEngine: AVAudioEngine?
    private var currentSessionId = 0
    private var currentRecognizer: SFSpeechRecognizer?
    private var currentRequest: SFSpeechAudioBufferRecognitionRequest?
    private var currentTask: SFSpeechRecognitionTask?
    private var listening = false
    // SFSpeechRecognitionTask holds its delegate weakly: an entry stays until its task has finished
    // or been cancelled.
    fileprivate var delegates: [Int: SpeechTaskDelegate] = [:]

    // MARK: permissions

    private var permitted: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
            && MicrophonePermission.status == .granted
    }

    private func recognizerExists() -> Bool {
        !SFSpeechRecognizer.supportedLocales().isEmpty
    }

    @objc func hasPermission(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve(["granted": self.permitted])
        }
    }

    // SpeechChannel: initialize
    @objc func initialize(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let answer: (Bool) -> Void = { call.resolve(["available": $0]) }
            let finishWithMicrophone: () -> Void = {
                switch MicrophonePermission.status {
                case .granted: answer(self.recognizerExists())
                case .denied: answer(false)
                case .undetermined:
                    MicrophonePermission.request { granted in
                        answer(granted && self.recognizerExists())
                    }
                }
            }
            switch SFSpeechRecognizer.authorizationStatus() {
            case .notDetermined:
                SFSpeechRecognizer.requestAuthorization { status in
                    DispatchQueue.main.async {
                        if status == .authorized {
                            finishWithMicrophone()
                        } else {
                            answer(false)
                        }
                    }
                }
            case .authorized:
                finishWithMicrophone()
            default:
                answer(false)
            }
        }
    }

    // MARK: calls

    @objc func listen(_ call: CAPPluginCall) {
        guard let sessionId = call.getInt("sessionId"), let localeId = call.getString("localeId")
        else {
            call.reject("listen needs sessionId and localeId", "error_client")
            return
        }
        let onDevice = call.getBool("onDevice") ?? false
        DispatchQueue.main.async {
            self.start(call, sessionId: sessionId, localeId: localeId, onDevice: onDevice)
        }
    }

    @objc func stop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if self.addresses(call) { self.stopCurrent() }
            call.resolve()
        }
    }

    @objc func cancel(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if self.addresses(call) { self.cancelCurrent() }
            call.resolve()
        }
    }

    /// `stop` and `cancel` act on the current session when they carry no `sessionId` or carry its
    /// id; a call that names another session does nothing.
    private func addresses(_ call: CAPPluginCall) -> Bool {
        guard let id = call.getInt("sessionId") else { return true }
        return id == currentSessionId
    }

    // SpeechChannel: listen
    private func start(_ call: CAPPluginCall, sessionId: Int, localeId: String, onDevice: Bool) {
        guard permitted else {
            call.reject("speech or microphone not allowed", "error_permission")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)) else {
            call.reject("no recogniser for the locale", "error_language_not_supported")
            return
        }
        if onDevice && !recognizer.supportsOnDeviceRecognition {
            call.reject("no on-device recognition", "error_language_unavailable")
            return
        }
        // The previous session goes first; it is the current one, so its teardown is allowed.
        cancelCurrent()

        currentSessionId = sessionId
        do {
            try AudioSessionController.shared.apply(.record)

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            if inputNode.inputFormat(forBus: 0).channelCount == 0 {
                throw SpeechInputError.noInput
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = false
            request.requiresOnDeviceRecognition = onDevice
            request.taskHint = .confirmation
            if #available(iOS 16.0, *) {
                request.addsPunctuation = false
            }
            let delegate = SpeechTaskDelegate(sessionId: sessionId, owner: self)
            delegates[sessionId] = delegate
            currentRecognizer = recognizer
            currentRequest = request
            audioEngine = engine
            currentTask = recognizer.recognitionTask(with: request, delegate: delegate)

            // AVAudioEngine raises Objective-C exceptions, which Swift cannot catch: a node with no
            // usable format is refused here, and the tap takes the node's own format.
            let tapFormat = inputNode.outputFormat(forBus: 0)
            if tapFormat.channelCount == 0 || tapFormat.sampleRate == 0 {
                throw SpeechInputError.noInput
            }
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()

            listening = true
            // `listening` goes out before `listen` answers, tagged with the id captured here.
            send("status", ["sessionId": sessionId, "status": "listening"])
            call.resolve()
        } catch {
            // This session is the current one, so it may tear down what it set up.
            finishSession(sessionId, cancelTask: true)
            // An input node with no channels or a zero sample rate is a brief microphone loss, not a
            // missing on-device recogniser: TypeScript reads error_audio_error as audio-capture and
            // keeps on-device recognition.
            let code = error is SpeechInputError ? "error_audio_error" : "error_listen_failed"
            call.reject(error.localizedDescription, code, error)
        }
    }

    /// Asks the current session to finish its audio; its result and outcome follow from its delegate.
    private func stopCurrent() {
        guard listening, currentSessionId != 0 else { return }
        let id = currentSessionId
        currentRequest?.endAudio()
        stopCapture()
        currentTask?.finish()
        delegates[id]?.sendNotListening()
    }

    /// Ends the current session without an outcome: its later events carry its old id.
    private func cancelCurrent() {
        guard currentSessionId != 0 else { return }
        finishSession(currentSessionId, cancelTask: true)
    }

    private func stopCapture() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
    }

    /// The current session's teardown. Callers pass the id they hold; anything but the current one
    /// does nothing. The audio session is put back by the coordinator, not here.
    fileprivate func finishSession(_ sessionId: Int, cancelTask: Bool) {
        guard sessionId == currentSessionId else { return }
        currentSessionId = 0
        currentRequest?.endAudio()
        stopCapture()
        let task = currentTask
        currentTask = nil
        currentRequest = nil
        currentRecognizer = nil
        audioEngine = nil
        listening = false
        if cancelTask { task?.cancel() }
    }

    fileprivate func isCurrent(_ sessionId: Int) -> Bool {
        sessionId == currentSessionId
    }

    fileprivate func send(_ event: String, _ data: [String: Any]) {
        notifyListeners(event, data: data)
    }
}

private enum SpeechInputError: Error {
    case noInput
}

/// One task's delegate. It holds its session's id and sends that session's one outcome.
private final class SpeechTaskDelegate: NSObject, SFSpeechRecognitionTaskDelegate {
    let sessionId: Int
    private weak var owner: CoquiSpeechPlugin?
    private var finalResult: SFSpeechRecognitionResult?
    private var notListeningSent = false
    private var outcomeSent = false

    init(sessionId: Int, owner: CoquiSpeechPlugin) {
        self.sessionId = sessionId
        self.owner = owner
        super.init()
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func sendNotListening() {
        guard !notListeningSent, let owner = owner else { return }
        notListeningSent = true
        owner.send("status", ["sessionId": sessionId, "status": "notListening"])
    }

    func speechRecognitionTaskFinishedReadingAudio(_ task: SFSpeechRecognitionTask) {
        onMain { [self] in
            guard let owner = owner, owner.isCurrent(sessionId) else { return }
            sendNotListening()
        }
    }

    func speechRecognitionTask(
        _ task: SFSpeechRecognitionTask,
        didFinishRecognition recognitionResult: SFSpeechRecognitionResult
    ) {
        onMain { [self] in
            guard let owner = owner, owner.isCurrent(sessionId) else { return }
            if recognitionResult.isFinal { finalResult = recognitionResult }
        }
    }

    func speechRecognitionTaskWasCancelled(_ task: SFSpeechRecognitionTask) {
        onMain { [self] in
            // A current task that was cancelled from outside still reports through
            // didFinishSuccessfully, which removes it.
            guard let owner = owner, !owner.isCurrent(sessionId) else { return }
            owner.delegates.removeValue(forKey: sessionId)
        }
    }

    func speechRecognitionTask(
        _ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool
    ) {
        onMain { [self] in
            guard let owner = owner else { return }
            let current = owner.isCurrent(sessionId)
            var error: String?
            if !successfully, let failure = task.error as NSError? {
                error = SpeechTaskDelegate.errorName(failure.code)
            }
            if current {
                // A failed task is not an end of speech: its error outcome alone is the terminal.
                if successfully { sendNotListening() }
                if successfully, let final = finalResult,
                    let message = SpeechTaskDelegate.resultMessage(sessionId, final) {
                    owner.send("result", message)
                }
            }
            if !outcomeSent {
                outcomeSent = true
                owner.send(
                    "outcome", ["sessionId": sessionId, "error": error.map { $0 as Any } ?? NSNull()])
            }
            // Only the current session tears down the shared audio; a stale task only removes itself.
            if current { owner.finishSession(sessionId, cancelTask: false) }
            owner.delegates.removeValue(forKey: sessionId)
        }
    }

    /// speech_to_text 7.5.0's names for the task's NSError codes.
    private static func errorName(_ code: Int) -> String {
        switch code {
        case 102: return "error_assets_not_installed"
        case 201: return "error_speech_recognizer_disabled"
        case 203: return "error_retry"
        case 301: return "error_request_cancelled"
        case 1100: return "error_speech_recognizer_already_active"
        case 1101: return "error_speech_recognizer_connection_invalidated"
        case 1107: return "error_speech_recognizer_connection_interrupted"
        case 1110: return "error_no_match"
        case 1700: return "error_speech_recognizer_request_not_authorized"
        default: return "error_unknown (\(code))"
        }
    }

    /// The best transcription first, then the others; the confidence is the best one's average
    /// segment score.
    private static func resultMessage(
        _ sessionId: Int, _ result: SFSpeechRecognitionResult
    ) -> [String: Any]? {
        let best = result.bestTranscription
        let others = result.transcriptions.filter { $0 !== best }
        let alternates = ([best] + others).map { $0.formattedString }
        if alternates.allSatisfy({ $0.isEmpty }) { return nil }
        var confidence = -1.0
        var hasRating = false
        if !best.segments.isEmpty {
            let total = best.segments.reduce(Float(0)) { $0 + $1.confidence }
            let average = ((total / Float(best.segments.count)) * 1000).rounded() / 1000
            if average > 0 {
                confidence = Double(average)
                hasRating = true
            }
        }
        return [
            "sessionId": sessionId,
            "alternates": alternates,
            "confidence": confidence,
            "hasConfidenceRating": hasRating,
            "final": true
        ]
    }
}
