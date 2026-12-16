import Foundation

/// Who may use the microphone from a page in the WebView: the app's own main frame, asking for the
/// microphone only, where both the origin WebKit names and the frame's own origin are exactly the
/// app's (scheme, host and effective port). The same rule as `src/audio/mic-origin.ts`; no UIKit or
/// WebKit types, so it runs in a macOS probe.
enum MicOriginPolicy {
    struct Origin: Equatable {
        let scheme: String
        let host: String
        /// The effective port; nil for a scheme without a default that names none.
        let port: Int?

        /// A port of 0, -1 or nil is the scheme's default. `capacitor` and other custom schemes
        /// have no default.
        init(scheme: String, host: String, port: Int?) {
            self.scheme = scheme.lowercased()
            self.host = host.lowercased()
            if let port = port, port > 0 {
                self.port = port
            } else {
                switch self.scheme {
                case "http": self.port = 80
                case "https": self.port = 443
                default: self.port = nil
                }
            }
        }

        init(url: URL) {
            self.init(scheme: url.scheme ?? "", host: url.host ?? "", port: url.port)
        }
    }

    /// The app's origin when the bridge has no configuration to name it.
    static let fallbackApp = Origin(scheme: "capacitor", host: "localhost", port: nil)

    /// `type` is `microphone`, `camera` or `cameraAndMicrophone`.
    static func allows(
        isMainFrame: Bool, app: Origin, origin: Origin, frame: Origin, type: String
    ) -> Bool {
        isMainFrame && type == "microphone" && !app.scheme.isEmpty && !app.host.isEmpty
            && origin == app && frame == app
    }
}
