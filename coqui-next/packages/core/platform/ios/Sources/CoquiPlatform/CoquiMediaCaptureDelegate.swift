import UIKit
import WebKit

/// The WebView's UI delegate in front of Capacitor's own: it decides who gets the microphone
/// (`MicOriginPolicy`) and passes every other message on. Capacitor's handler trusts
/// `allowNavigation` hosts. It never answers `.prompt`: WebKit would ask again on every page load.
final class CoquiMediaCaptureDelegate: NSObject, WKUIDelegate {
    // Strong: the WebView holds its delegate weakly, and nothing else may let the original go.
    private let original: WKUIDelegate?
    private let app: MicOriginPolicy.Origin

    /// `appURL` is the bridge's `config.localURL`.
    init(original: WKUIDelegate?, appURL: URL?) {
        self.original = original
        app = appURL.map { MicOriginPolicy.Origin(url: $0) } ?? MicOriginPolicy.fallbackApp
        super.init()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let original = original, original.responds(to: aSelector) {
            return original
        }
        return super.forwardingTarget(for: aSelector)
    }

    @objc(webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:)
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        let asked: String
        switch type {
        case .microphone: asked = "microphone"
        case .camera: asked = "camera"
        default: asked = "cameraAndMicrophone"
        }
        let requesting = MicOriginPolicy.Origin(
            scheme: origin.protocol, host: origin.host, port: origin.port)
        let framed = MicOriginPolicy.Origin(
            scheme: frame.securityOrigin.protocol, host: frame.securityOrigin.host,
            port: frame.securityOrigin.port)
        guard
            MicOriginPolicy.allows(
                isMainFrame: frame.isMainFrame, app: app, origin: requesting, frame: framed,
                type: asked)
        else {
            decisionHandler(.deny)
            return
        }
        switch MicrophonePermission.status {
        case .granted:
            decisionHandler(.grant)
        case .denied:
            decisionHandler(.deny)
        case .undetermined:
            MicrophonePermission.request { granted in
                MainActor.assumeIsolated {
                    decisionHandler(granted ? .grant : .deny)
                }
            }
        }
    }
}
