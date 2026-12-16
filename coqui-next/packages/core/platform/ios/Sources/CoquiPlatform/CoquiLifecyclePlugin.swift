import Capacitor
import Foundation
import UIKit

/// Foreground/background and opened URLs.
@objc(CoquiLifecyclePlugin)
public class CoquiLifecyclePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiLifecyclePlugin"
    public let jsName = "CoquiLifecycle"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "launchIntent", returnType: CAPPluginReturnPromise)
    ]

    override public func load() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(becameActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(enteredBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(openedURL), name: .capacitorOpenURL, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func becameActive() {
        notifyListeners("appStateChange", data: ["state": "active"])
    }

    @objc private func enteredBackground() {
        notifyListeners("appStateChange", data: ["state": "background"])
    }

    @objc private func openedURL(_ notification: Notification) {
        guard let object = notification.object as? [String: Any?], let url = object["url"] as? URL else {
            return
        }
        // Kept until a listener is there.
        notifyListeners("newIntent", data: intent(url), retainUntilConsumed: true)
    }

    @objc func launchIntent(_ call: CAPPluginCall) {
        let url = ApplicationDelegateProxy.shared.lastURL
        call.resolve(["intent": url.map { intent($0) as Any } ?? NSNull()])
    }

    private func intent(_ url: URL) -> [String: Any] {
        ["action": NSNull(), "data": url.absoluteString, "type": NSNull(), "text": NSNull()]
    }
}
