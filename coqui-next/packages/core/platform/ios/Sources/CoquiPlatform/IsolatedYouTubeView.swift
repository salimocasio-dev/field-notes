import UIKit
import WebKit

/// CSS pixels of the Capacitor web view's viewport.
struct PlayerBounds {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

/// One child web view over the Capacitor web view. It is made from a fresh configuration: not the
/// bridge's, with no script message handler, so the page it shows has no way to call native code.
/// Native writes the host page itself and polls `window.coquiYT.snapshot()` for the player state.
/// Main thread only.
final class IsolatedYouTubeView: NSObject, WKNavigationDelegate, WKUIDelegate {
    let playerId: String
    private let appOrigin: String
    private var embedUrl: String
    private let emit: (_ event: String, _ data: [String: Any]) -> Void
    private let webView: WKWebView
    private var timer: Timer?
    private var destroyed = false
    // True from native's own load until the navigation it starts has been allowed.
    private var expectOwnLoad = false

    // What was last emitted, so only a change is sent again.
    private var lastState: Int?
    private var lastRate: Double?
    private var lastTitle: String?
    private var lastAuthor: String?
    private var lastDuration: Int64?
    private var hasMeta = false
    private var lastErrorSeq = 0

    private static let states: Set<Int> = [-1, 0, 1, 2, 3, 5]
    private static let maxText = 300

    init(
        playerId: String, embedUrl: String, appOrigin: String,
        emit: @escaping (_ event: String, _ data: [String: Any]) -> Void
    ) {
        self.playerId = playerId
        self.embedUrl = embedUrl
        self.appOrigin = appOrigin
        self.emit = emit
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        if #available(iOS 16.4, *) { webView.isInspectable = false }
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    /// Puts the view on top of `host` at `bounds` and starts the page and the polling.
    func attach(to host: WKWebView, bounds: PlayerBounds) -> Bool {
        guard let parent = host.superview else { return false }
        parent.addSubview(webView)
        place(over: host, bounds: bounds)
        load()
        let timer = Timer(timeInterval: YouTubeEmbedPolicy.pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        return true
    }

    func place(over host: WKWebView, bounds: PlayerBounds) {
        webView.frame = CGRect(
            x: host.frame.minX + bounds.x, y: host.frame.minY + bounds.y,
            width: bounds.width, height: bounds.height)
    }

    /// Rebuilds the host page for another video; the next poll sends fresh events.
    func loadVideo(embedUrl: String) {
        self.embedUrl = embedUrl
        lastState = nil
        lastRate = nil
        lastTitle = nil
        lastAuthor = nil
        lastDuration = nil
        hasMeta = false
        lastErrorSeq = 0
        load()
    }

    func play() { command("play()") }

    func pause() { command("pause()") }

    func seekTo(_ seconds: Double) { command(String(format: "seekTo(%f)", seconds)) }

    func setRate(_ rate: Double) { command(String(format: "setRate(%f)", rate)) }

    func currentTime(_ done: @escaping (Double) -> Void) {
        webView.evaluateJavaScript("window.coquiYT ? window.coquiYT.time() : 0") { result, _ in
            let seconds = (result as? NSNumber)?.doubleValue
            done(seconds.flatMap { $0.isFinite ? $0 : nil } ?? 0)
        }
    }

    func destroy() {
        if destroyed { return }
        destroyed = true
        timer?.invalidate()
        timer = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        webView.removeFromSuperview()
    }

    private func load() {
        expectOwnLoad = true
        webView.loadHTMLString(
            YouTubeEmbedPolicy.hostPage(embedUrl: embedUrl), baseURL: URL(string: appOrigin + "/"))
    }

    // Composed only from numbers native has checked, never from text JavaScript sent.
    private func command(_ call: String) {
        webView.evaluateJavaScript("window.coquiYT && window.coquiYT." + call, completionHandler: nil)
    }

    private func poll() {
        if destroyed { return }
        webView.evaluateJavaScript("window.coquiYT ? window.coquiYT.snapshot() : null") {
            [weak self] result, _ in
            self?.read(result)
        }
    }

    // A JSON number as a Double: not a boolean, finite.
    private func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private func whole(_ value: Any?) -> Int? {
        guard let double = number(value), double == double.rounded(), abs(double) < Double(Int32.max)
        else { return nil }
        return Int(double)
    }

    private func read(_ result: Any?) {
        guard !destroyed, let text = result as? String, let data = text.data(using: .utf8),
            let snapshot = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return }
        let state = whole(snapshot["state"]).flatMap { Self.states.contains($0) ? $0 : nil }
        let rate = number(snapshot["rate"]).flatMap {
            $0 >= YouTubeEmbedPolicy.minRate && $0 <= YouTubeEmbedPolicy.maxRate ? $0 : nil
        }
        if let state = state, state != lastState || rate != lastRate {
            lastState = state
            lastRate = rate
            var event: [String: Any] = ["playerId": playerId, "stateCode": state]
            if let rate = rate { event["rate"] = rate }
            emit("stateChange", event)
        }
        let title = (snapshot["title"] as? String).map { String($0.prefix(Self.maxText)) }
        let author = (snapshot["author"] as? String).map { String($0.prefix(Self.maxText)) }
        let duration = number(snapshot["durationMs"]).flatMap { $0 >= 0 ? Int64($0.rounded()) : nil }
        let changed = !hasMeta || title != lastTitle || author != lastAuthor || duration != lastDuration
        if changed && (title != nil || author != nil || duration != nil) {
            hasMeta = true
            lastTitle = title
            lastAuthor = author
            lastDuration = duration
            var event: [String: Any] = ["playerId": playerId]
            if let title = title { event["title"] = title }
            if let author = author { event["author"] = author }
            if let duration = duration { event["durationMs"] = duration }
            emit("metadata", event)
        }
        let errorSeq = whole(snapshot["errorSeq"]) ?? 0
        if errorSeq > lastErrorSeq {
            lastErrorSeq = errorSeq
            emit("error", ["playerId": playerId, "code": whole(snapshot["errorCode"]) ?? 0])
        }
    }

    private func webResourceError(isForMainFrame: Bool, description: String) {
        if destroyed { return }
        emit(
            "webResourceError",
            ["playerId": playerId, "isForMainFrame": isForMainFrame, "description": description])
    }

    // YouTube's own links go to the system browser; anything else is dropped.
    private func openExternally(_ url: URL?) {
        guard let url = url, YouTubeEmbedPolicy.isExternalYouTubeLink(url) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: WKNavigationDelegate

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let url = navigationAction.request.url
        // A link meant for a new window, or any move of the main frame, is not shown here.
        guard let frame = navigationAction.targetFrame else {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }
        if frame.isMainFrame {
            if expectOwnLoad {
                expectOwnLoad = false
                decisionHandler(.allow)
            } else {
                openExternally(url)
                decisionHandler(.cancel)
            }
            return
        }
        decisionHandler(YouTubeEmbedPolicy.isFrameUrl(url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled { return }
        webResourceError(isForMainFrame: true, description: failure.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webResourceError(isForMainFrame: true, description: "web content process ended")
    }

    // MARK: WKUIDelegate

    // A new window never opens.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        openExternally(navigationAction.request.url)
        return nil
    }

    // The microphone and the camera are never given to this page.
    @available(iOS 15.0, *)
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }

    @available(iOS 15.0, *)
    func webView(
        _ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }
}
