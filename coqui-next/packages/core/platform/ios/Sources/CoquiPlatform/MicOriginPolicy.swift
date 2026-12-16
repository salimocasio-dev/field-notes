import Foundation

/// Who may use the microphone from a page in the WebView: the app's own main frame at
/// `capacitor://localhost`, asking for the microphone only. The same rule as
/// `src/audio/mic-origin.ts`; no UIKit or WebKit types, so it runs in a macOS probe.
enum MicOriginPolicy {
    /// `type` is `microphone`, `camera` or `cameraAndMicrophone`.
    static func allows(isMainFrame: Bool, scheme: String, host: String, type: String) -> Bool {
        isMainFrame && scheme == "capacitor" && host == "localhost" && type == "microphone"
    }
}
