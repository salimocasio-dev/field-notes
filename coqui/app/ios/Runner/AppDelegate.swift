import AVFoundation
import Flutter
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

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var phoneVoice: PhoneVoiceChannel?
  private var externalUrl: ExternalUrlChannel?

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
  }
}
