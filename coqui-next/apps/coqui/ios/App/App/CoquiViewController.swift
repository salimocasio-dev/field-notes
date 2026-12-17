import Capacitor
import UIKit

/// The one screen of the app: Capacitor's WebView on the app's own files.
///
/// The plugins of `@coqui/platform` register themselves from `capacitor.config.json`, and
/// `CoquiAudioSession` installs the microphone delegate of the WebView. Do not set another here.
final class CoquiViewController: CAPBridgeViewController {
    /// Upright, as the Flutter app is (`orientation.dart`: `uprightOnly`). Info.plist still allows
    /// landscape for the full-screen video player of M28, which is what will turn the phone.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
}
