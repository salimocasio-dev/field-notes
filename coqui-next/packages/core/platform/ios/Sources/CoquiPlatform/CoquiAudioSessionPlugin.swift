import AVFoundation
import Capacitor
import Foundation
import WebKit

/// The audio session, its interruptions and route changes. It also installs
/// `CoquiMediaCaptureDelegate`, which decides who gets the microphone in the WebView.
@objc(CoquiAudioSessionPlugin)
public class CoquiAudioSessionPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiAudioSessionPlugin"
    public let jsName = "CoquiAudioSession"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setMode", returnType: CAPPluginReturnPromise)
    ]

    // The WebView holds its delegate weakly.
    private var captureDelegate: CoquiMediaCaptureDelegate?

    override public func load() {
        if let webView = bridge?.webView {
            let delegate = CoquiMediaCaptureDelegate(
                original: webView.uiDelegate, appURL: bridge?.config.localURL)
            captureDelegate = delegate
            webView.uiDelegate = delegate
        }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(interrupted),
            name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(
            self, selector: #selector(routeChanged),
            name: AVAudioSession.routeChangeNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc func setMode(_ call: CAPPluginCall) {
        guard let mode = call.getString("mode").flatMap(AudioSessionController.Mode.init(rawValue:))
        else {
            call.reject("setMode needs playback, record, duplex or spoken", "BAD_ARGUMENT")
            return
        }
        DispatchQueue.main.async {
            do {
                try AudioSessionController.shared.apply(mode)
                call.resolve()
            } catch {
                call.reject(error.localizedDescription, "IO", error)
            }
        }
    }

    @objc private func interrupted(_ notification: Notification) {
        guard let info = notification.userInfo,
            let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw)
        else { return }
        if type == .began {
            // Raw value 1 is "the app was suspended": told late, about a time it was not running.
            // The app lifecycle has already ended everything; the named case is deprecated.
            if #available(iOS 14.5, *), info[AVAudioSessionInterruptionReasonKey] as? UInt == 1 {
                return
            }
            send("interruption", ["phase": "began", "shouldResume": false])
        } else {
            let options = AVAudioSession.InterruptionOptions(
                rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            send("interruption", ["phase": "ended", "shouldResume": options.contains(.shouldResume)])
        }
    }

    @objc private func routeChanged(_ notification: Notification) {
        let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
        send("routeChange", ["reason": reasonName(AVAudioSession.RouteChangeReason(rawValue: raw))])
    }

    private func reasonName(_ reason: AVAudioSession.RouteChangeReason?) -> String {
        switch reason {
        case .newDeviceAvailable: return "newDeviceAvailable"
        case .oldDeviceUnavailable: return "oldDeviceUnavailable"
        case .categoryChange: return "categoryChange"
        case .override: return "override"
        case .wakeFromSleep: return "wakeFromSleep"
        case .noSuitableRouteForCategory: return "noSuitableRouteForCategory"
        case .routeConfigurationChange: return "routeConfigurationChange"
        default: return "unknown"
        }
    }

    // Audio notifications arrive on any thread.
    private func send(_ event: String, _ data: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.notifyListeners(event, data: data)
        }
    }
}
