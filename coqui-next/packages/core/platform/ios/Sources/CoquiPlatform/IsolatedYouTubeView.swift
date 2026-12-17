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
    private var embedHost: String
    private var videoId: String
    private let captionLanguage: String
    private let autoPlay: Bool
    private let emit: (_ event: String, _ data: [String: Any]) -> Void
    // Called once when the web content process is lost and the view has torn itself down.
    private let onGone: (IsolatedYouTubeView) -> Void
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

    // Each load of the host page has its own number; a snapshot or command of another is ignored.
    private var generation = 0
    private var scriptReady = false
    private var queued: [String] = []
    private var lastTime = 0.0
    private var pendingTimes: [PendingTime] = []

    private final class PendingTime {
        let done: (Double) -> Void
        var settled = false
        var timeout: DispatchWorkItem?
        init(done: @escaping (Double) -> Void) { self.done = done }
    }

    private static let states: Set<Int> = [-1, 0, 1, 2, 3, 5]
    private static let maxText = 300

    init(
        playerId: String, embedHost: String, videoId: String, captionLanguage: String, autoPlay: Bool,
        appOrigin: String,
        emit: @escaping (_ event: String, _ data: [String: Any]) -> Void,
        onGone: @escaping (IsolatedYouTubeView) -> Void
    ) {
        self.playerId = playerId
        self.embedHost = embedHost
        self.videoId = videoId
        self.captionLanguage = captionLanguage
        self.autoPlay = autoPlay
        self.appOrigin = appOrigin
        self.emit = emit
        self.onGone = onGone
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
    func loadVideo(embedHost: String, videoId: String) {
        self.embedHost = embedHost
        self.videoId = videoId
        lastState = nil
        lastRate = nil
        lastTitle = nil
        lastAuthor = nil
        lastDuration = nil
        hasMeta = false
        lastErrorSeq = 0
        // Commands queued for the old video do not belong to the new one.
        queued.removeAll()
        load(autoPlayNow: true)
    }

    func play() { command("play()") }

    func pause() { command("pause()") }

    func seekTo(_ seconds: Double) { command(String(format: "seekTo(%f)", seconds)) }

    func setRate(_ rate: Double) { command(String(format: "setRate(%f)", rate)) }

    /// Settles exactly once: the page's time, or the last polled time on a timeout or teardown.
    func currentTime(_ done: @escaping (Double) -> Void) {
        if destroyed {
            done(lastTime)
            return
        }
        let pending = PendingTime(done: done)
        let requestGen = generation
        pendingTimes.append(pending)
        // Weak, so nothing holds the player or the call once it has settled.
        let timeout = DispatchWorkItem { [weak self, weak pending] in
            guard let self = self, let pending = pending else { return }
            self.settle(pending, self.lastTime)
        }
        pending.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + YouTubeEmbedPolicy.timeTimeout, execute: timeout)
        webView.evaluateJavaScript(
            "window.coquiYT && window.coquiYT.gen === \(requestGen) ? window.coquiYT.time() : null"
        ) { [weak self, weak pending] result, _ in
            guard let self = self, let pending = pending else { return }
            // A read of an older load, or of a view that is gone, never touches the cached time.
            if pending.settled || self.destroyed || requestGen != self.generation {
                self.settle(pending, self.lastTime)
                return
            }
            if let seconds = self.number(result), seconds >= 0 { self.lastTime = seconds }
            self.settle(pending, self.lastTime)
        }
    }

    private func settle(_ pending: PendingTime, _ seconds: Double) {
        if pending.settled { return }
        pending.settled = true
        pending.timeout?.cancel()
        pending.timeout = nil
        pendingTimes.removeAll { $0 === pending }
        pending.done(seconds)
    }

    func destroy() { teardown(navigate: true) }

    private func teardown(navigate: Bool) {
        if destroyed { return }
        destroyed = true
        timer?.invalidate()
        timer = nil
        Array(pendingTimes).forEach { settle($0, lastTime) }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        // A lost web content process must not be navigated.
        if navigate { webView.load(URLRequest(url: URL(string: "about:blank")!)) }
        webView.removeFromSuperview()
    }

    private func load(autoPlayNow: Bool? = nil) {
        generation += 1
        scriptReady = false
        lastTime = 0
        // A read made on the old page is answered with the new video's time.
        Array(pendingTimes).forEach { settle($0, 0) }
        expectOwnLoad = true
        let embedUrl = YouTubeEmbedPolicy.buildEmbedUrl(
            host: embedHost, videoId: videoId, captionLanguage: captionLanguage, appOrigin: appOrigin,
            autoPlay: autoPlayNow ?? autoPlay)
        webView.loadHTMLString(
            YouTubeEmbedPolicy.hostPage(embedUrl: embedUrl, generation: generation),
            baseURL: URL(string: appOrigin + "/"))
    }

    // Composed only from numbers native has checked, never from text JavaScript sent.
    private func command(_ call: String) {
        if !scriptReady {
            queued.append(call)
            if queued.count > YouTubeEmbedPolicy.maxQueued { queued.removeFirst() }
            return
        }
        runCommand(call)
    }

    // Never runs on an older page: the page must still be this generation.
    private func runCommand(_ call: String) {
        webView.evaluateJavaScript(
            "window.coquiYT && window.coquiYT.gen === \(generation) && window.coquiYT." + call,
            completionHandler: nil)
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
        guard whole(snapshot["gen"]) == generation else { return }
        if !scriptReady {
            scriptReady = true
            let waiting = queued
            queued.removeAll()
            waiting.forEach { runCommand($0) }
        }
        if let time = number(snapshot["time"]), time >= 0 { lastTime = time }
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
        let duration = number(snapshot["durationMs"]).flatMap {
            $0 >= 0 && $0 <= YouTubeEmbedPolicy.maxDurationMs ? Int64(exactly: $0.rounded()) : nil
        }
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

    // The dead view is torn down here, not navigated, and the plugin forgets it.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webResourceError(isForMainFrame: true, description: "web content process ended")
        teardown(navigate: false)
        onGone(self)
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
