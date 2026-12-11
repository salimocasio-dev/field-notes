import AVFoundation
import Flutter
import Speech
import UIKit

/// The phone's own offline voice for Dart: AVSpeechSynthesizer behind the method channel
/// `dev.salimocasio.coqui/phone_voice`. The protocol is owned by coqui_platform's channel_synthesizer.dart.
final class PhoneVoiceChannel: NSObject, AVSpeechSynthesizerDelegate {
  private let synth = AVSpeechSynthesizer()
  private let channel: FlutterMethodChannel
  private var ids: [ObjectIdentifier: Int] = [:]
  private var voicesObserver: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.salimocasio.coqui/phone_voice", binaryMessenger: messenger)
    super.init()
    synth.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    if #available(iOS 17.0, *) {
      voicesObserver = NotificationCenter.default.addObserver(
        forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.channel.invokeMethod("voicesChanged", arguments: nil)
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

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "voices":
      let list = AVSpeechSynthesisVoice.speechVoices()
        .filter { isAllowed($0) }
        .map { ["id": $0.identifier, "lang": $0.language, "local": true] as [String: Any] }
      result(list)
    case "speak":
      guard let args = call.arguments as? [String: Any],
        let id = (args["id"] as? NSNumber)?.intValue,
        let text = args["text"] as? String,
        let voiceId = args["voice"] as? String,
        let voice = AVSpeechSynthesisVoice(identifier: voiceId),
        isAllowed(voice)
      else {
        result(false)
        return
      }
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = voice
      ids[ObjectIdentifier(utterance)] = id
      synth.speak(utterance)
      result(true)
    case "stop":
      synth.stopSpeaking(at: .immediate)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func finish(_ utterance: AVSpeechUtterance, ok: Bool) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let id = self.ids.removeValue(forKey: ObjectIdentifier(utterance)) else { return }
      self.channel.invokeMethod("done", arguments: ["id": id, "ok": ok])
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    finish(utterance, ok: true)
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    finish(utterance, ok: false)
  }
}

/// Opens an http or https link outside Coquí, in the phone's browser, behind the method channel `coqui/external_url`.
/// The protocol is owned by coqui_platform's channel_external_url_opener.dart: `openUrl` with `{"url": String}`,
/// answered with a bool. Anything that is not http or https with a host answers false.
final class ExternalUrlChannel: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "coqui/external_url", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      guard call.method == "openUrl" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
        let text = args["url"] as? String,
        let url = URL(string: text),
        let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
        let host = url.host, !host.isEmpty
      else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
    }
  }
}

/// The phone's speech recogniser for Dart: SFSpeechRecognizer behind the method channel
/// `dev.salimocasio.coqui/speech`. The protocol is owned by coqui_platform's phone_speech.dart
/// (`ChannelSpeechPlugin`): `hasPermission`, `initialize`, `listen` (`{sessionId, localeId, onDevice}`),
/// `stop`, `cancel`, and the events `status`, `result` and `outcome`, each tagged with its `sessionId`.
///
/// There is no timer here and no pause or length setting: every stop comes from coqui_platform's timers.
///
/// Each task has its own `TaskDelegate` holding that session's id. A delegate whose id is not
/// `currentSessionId` never touches the audio engine, the input tap, the current task, the audio
/// session or any result: it only removes its own entry and reports its one outcome, tagged, which
/// Dart drops when it is stale.
final class SpeechChannel: NSObject {
  private let channel: FlutterMethodChannel
  private let audioSession = AVAudioSession.sharedInstance()
  private var audioEngine: AVAudioEngine?
  private var currentSessionId = 0
  private var currentRecognizer: SFSpeechRecognizer?
  private var currentRequest: SFSpeechAudioBufferRecognitionRequest?
  private var currentTask: SFSpeechRecognitionTask?
  private var listening = false
  private var rememberedCategory: AVAudioSession.Category?
  private var rememberedOptions: AVAudioSession.CategoryOptions?
  // SFSpeechRecognitionTask holds its delegate weakly: an entry stays until its task has finished or been cancelled.
  fileprivate var delegates: [Int: TaskDelegate] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dev.salimocasio.coqui/speech", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  // MARK: permissions

  /// 0 undetermined, 1 granted, 2 denied.
  private var microphoneStatus: Int {
    if #available(iOS 17.0, *) {
      switch AVAudioApplication.shared.recordPermission {
      case .granted: return 1
      case .denied: return 2
      default: return 0
      }
    }
    switch audioSession.recordPermission {
    case .granted: return 1
    case .denied: return 2
    default: return 0
    }
  }

  private func requestMicrophone(_ done: @escaping (Bool) -> Void) {
    let finish: (Bool) -> Void = { granted in DispatchQueue.main.async { done(granted) } }
    if #available(iOS 17.0, *) {
      AVAudioApplication.requestRecordPermission(completionHandler: finish)
    } else {
      audioSession.requestRecordPermission(finish)
    }
  }

  private func hasPermission() -> Bool {
    return SFSpeechRecognizer.authorizationStatus() == .authorized && microphoneStatus == 1
  }

  private func recognizerExists() -> Bool {
    return !SFSpeechRecognizer.supportedLocales().isEmpty
  }

  private func initialize(_ result: @escaping FlutterResult) {
    let finishWithMicrophone: () -> Void = { [weak self] in
      guard let self = self else { return }
      switch self.microphoneStatus {
      case 1: result(self.recognizerExists())
      case 2: result(false)
      default:
        self.requestMicrophone { granted in result(granted && self.recognizerExists()) }
      }
    }
    switch SFSpeechRecognizer.authorizationStatus() {
    case .notDetermined:
      SFSpeechRecognizer.requestAuthorization { status in
        DispatchQueue.main.async {
          if status == .authorized {
            finishWithMicrophone()
          } else {
            result(false)
          }
        }
      }
    case .authorized:
      finishWithMicrophone()
    default:
      result(false)
    }
  }

  // MARK: calls

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "hasPermission":
      result(hasPermission())
    case "initialize":
      initialize(result)
    case "listen":
      listen(call, result: result)
    case "stop":
      if addresses(call) { stopCurrent() }
      result(nil)
    case "cancel":
      if addresses(call) { cancelCurrent() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// `stop` and `cancel` act on the current session when they carry no `sessionId` or carry its id;
  /// a call that names another session does nothing.
  private func addresses(_ call: FlutterMethodCall) -> Bool {
    guard let args = call.arguments as? [String: Any],
      let id = (args["sessionId"] as? NSNumber)?.intValue
    else { return true }
    return id == currentSessionId
  }

  private func listen(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
      let sessionId = (args["sessionId"] as? NSNumber)?.intValue,
      let localeId = args["localeId"] as? String
    else {
      result(FlutterError(code: "error_client", message: "listen needs sessionId and localeId", details: nil))
      return
    }
    let onDevice = (args["onDevice"] as? Bool) ?? false
    guard hasPermission() else {
      result(FlutterError(code: "error_permission", message: "speech or microphone not allowed", details: nil))
      return
    }
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)) else {
      result(FlutterError(code: "error_language_not_supported", message: "no recogniser for the locale", details: nil))
      return
    }
    if onDevice && !recognizer.supportsOnDeviceRecognition {
      result(FlutterError(code: "error_language_unavailable", message: "no on-device recognition", details: nil))
      return
    }
    // The previous session goes first; it is the current one, so its teardown is allowed.
    cancelCurrent()

    currentSessionId = sessionId
    do {
      rememberedCategory = audioSession.category
      rememberedOptions = audioSession.categoryOptions
      try audioSession.setCategory(
        .playAndRecord, options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP, .mixWithOthers])
      try audioSession.setMode(.default)
      try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
      try audioSession.setAllowHapticsAndSystemSoundsDuringRecording(false)

      let engine = AVAudioEngine()
      let inputNode = engine.inputNode
      if inputNode.inputFormat(forBus: 0).channelCount == 0 {
        throw SpeechChannelError.noInput
      }
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.shouldReportPartialResults = false
      request.requiresOnDeviceRecognition = onDevice
      request.taskHint = .confirmation
      if #available(iOS 16.0, *) {
        request.addsPunctuation = false
      }
      let delegate = TaskDelegate(sessionId: sessionId, owner: self)
      delegates[sessionId] = delegate
      currentRecognizer = recognizer
      currentRequest = request
      audioEngine = engine
      currentTask = recognizer.recognitionTask(with: request, delegate: delegate)

      // The node's own negotiated format: a format rebuilt from the session's sample rate can be refused.
      let tapFormat = inputNode.outputFormat(forBus: 0)
      if tapFormat.channelCount == 0 || tapFormat.sampleRate == 0 {
        throw SpeechChannelError.noInput
      }
      // AVAudioEngine raises Objective-C exceptions, which Swift cannot catch.
      var engineError: Error? = nil
      let exception = CoquiCatchObjC {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { buffer, _ in
          request.append(buffer)
        }
        engine.prepare()
        do {
          try engine.start()
        } catch {
          engineError = error
        }
      }
      if let exception = exception {
        throw SpeechChannelError.audioEngine(exception.reason ?? exception.name.rawValue)
      }
      if let engineError = engineError {
        throw engineError
      }
      listening = true
      // `listening` goes out before `listen` answers, tagged with the id captured here.
      send("status", ["sessionId": sessionId, "status": "listening"])
      result(true)
    } catch {
      // This session is the current one, so it may tear down what it set up.
      finishSession(sessionId, cancelTask: true)
      // An input node with no channels or a zero sample rate is a brief microphone loss, not a missing
      // on-device recogniser: Dart reads error_audio_error as audio-capture and keeps on-device recognition.
      let code: String
      if case SpeechChannelError.noInput = error {
        code = "error_audio_error"
      } else {
        code = "error_listen_failed"
      }
      result(FlutterError(code: code, message: error.localizedDescription, details: nil))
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

  /// Ends the current session without an outcome for Dart: its later events carry its old id.
  private func cancelCurrent() {
    guard currentSessionId != 0 else { return }
    finishSession(currentSessionId, cancelTask: true)
  }

  private func stopCapture() {
    audioEngine?.stop()
    audioEngine?.inputNode.removeTap(onBus: 0)
  }

  /// The current session's teardown. Callers pass the id they hold; anything but the current one does nothing.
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
    if let category = rememberedCategory, let options = rememberedOptions {
      try? audioSession.setCategory(category, options: options)
    }
    try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    rememberedCategory = nil
    rememberedOptions = nil
  }

  fileprivate func isCurrent(_ sessionId: Int) -> Bool {
    return sessionId == currentSessionId
  }

  fileprivate func send(_ method: String, _ args: [String: Any?]) {
    let post: () -> Void = { [weak self] in
      self?.channel.invokeMethod(method, arguments: args.mapValues { $0 ?? NSNull() })
    }
    if Thread.isMainThread {
      post()
    } else {
      DispatchQueue.main.async(execute: post)
    }
  }
}

private enum SpeechChannelError: Error {
  case noInput
  case audioEngine(String)
}

/// One task's delegate. It holds its session's id and sends that session's one outcome.
fileprivate final class TaskDelegate: NSObject, SFSpeechRecognitionTaskDelegate {
  let sessionId: Int
  private weak var owner: SpeechChannel?
  private var finalResult: SFSpeechRecognitionResult?
  private var notListeningSent = false
  private var outcomeSent = false

  init(sessionId: Int, owner: SpeechChannel) {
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
    _ task: SFSpeechRecognitionTask, didFinishRecognition recognitionResult: SFSpeechRecognitionResult
  ) {
    onMain { [self] in
      guard let owner = owner, owner.isCurrent(sessionId) else { return }
      if recognitionResult.isFinal { finalResult = recognitionResult }
    }
  }

  func speechRecognitionTaskWasCancelled(_ task: SFSpeechRecognitionTask) {
    onMain { [self] in
      // A current task that was cancelled from outside still reports through didFinishSuccessfully, which removes it.
      guard let owner = owner, !owner.isCurrent(sessionId) else { return }
      owner.delegates.removeValue(forKey: sessionId)
    }
  }

  func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
    onMain { [self] in
      guard let owner = owner else { return }
      let current = owner.isCurrent(sessionId)
      var error: String? = nil
      if !successfully, let err = task.error as NSError? {
        error = TaskDelegate.errorName(err.code)
      }
      if current {
        // A failed task is not an end of speech: its error outcome alone is the terminal.
        if successfully { sendNotListening() }
        if successfully, let final = finalResult, let message = TaskDelegate.resultMessage(sessionId, final) {
          owner.send("result", message)
        }
      }
      if !outcomeSent {
        outcomeSent = true
        owner.send("outcome", ["sessionId": sessionId, "error": error])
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

  /// The best transcription first, then the others; the confidence is the best one's average segment score.
  private static func resultMessage(_ sessionId: Int, _ result: SFSpeechRecognitionResult) -> [String: Any?]? {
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
      "final": true,
    ]
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var phoneVoice: PhoneVoiceChannel?
  private var externalUrl: ExternalUrlChannel?
  private var speech: SpeechChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoquiPhoneVoice") {
      phoneVoice = PhoneVoiceChannel(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoquiExternalUrl") {
      externalUrl = ExternalUrlChannel(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoquiSpeech") {
      speech = SpeechChannel(messenger: registrar.messenger())
    }
  }
}
