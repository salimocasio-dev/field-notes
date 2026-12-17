import Foundation

/// What the isolated YouTube player accepts, checked again here whatever the TypeScript side
/// checked: the app origin, the embed URL, the ids, and the page native itself writes around the
/// embed. The same rules are in `src/youtube-player.ts` and `YouTubeEmbedPolicy.kt`.
enum YouTubeEmbedPolicy {
    static let maxPlayers = 4
    static let minRate = 0.25
    static let maxRate = 2.0
    static let maxPixelRatio = 8.0
    static let pollInterval = 0.25
    static let timeTimeout = 1.0
    static let maxQueued = 16
    static let maxDurationMs = 1e12

    static let embedHosts: Set<String> = ["https://www.youtube-nocookie.com", "https://www.youtube.com"]

    // Where a new window or a main-frame link may go: the system browser.
    private static let externalHosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"
    ]
    private static let blockedSuffixes = [".localhost", ".local", ".internal", ".arpa"]

    // Constant patterns: a failure here is a mistake in this file, found by the first run.
    private static let playerIdPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,64}$")
    private static let videoIdPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{11}$")
    private static let captionPattern = try! NSRegularExpression(
        pattern: "^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$")
    private static let ipv4Pattern = try! NSRegularExpression(pattern: "^\\d{1,3}(\\.\\d{1,3}){3}$")

    private static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
            != nil
    }

    static func isPlayerId(_ id: String) -> Bool { matches(playerIdPattern, id) }

    static func isVideoId(_ id: String) -> Bool { matches(videoIdPattern, id) }

    static func isCaptionLanguage(_ language: String) -> Bool {
        language.isEmpty || matches(captionPattern, language)
    }

    static func isValidRate(_ rate: Double) -> Bool {
        rate.isFinite && rate >= minRate && rate <= maxRate
    }

    /// A bare https domain origin; nil otherwise. Returns it.
    static func validateAppOrigin(_ origin: String) -> String? {
        let trimmed = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("?"), !trimmed.contains("#"),
            let url = URL(string: trimmed), url.scheme?.lowercased() == "https",
            let host = url.host?.lowercased(), url.user == nil, url.password == nil,
            url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil,
            !isLoopbackOrIp(host)
        else { return nil }
        return "https://" + host + (url.port.map { ":\($0)" } ?? "")
    }

    /// `https://<host>/embed/<videoId>` with a query only; nil otherwise. Returns it.
    static func validateEmbedUrl(_ embedUrl: String, videoId: String, host: String) -> String? {
        guard embedHosts.contains(host), isVideoId(videoId), !embedUrl.contains("#"),
            let url = URL(string: embedUrl), url.scheme?.lowercased() == "https",
            let actual = url.host?.lowercased(), "https://\(actual)" == host, url.port == nil,
            url.user == nil, url.password == nil, url.path == "/embed/\(videoId)"
        else { return nil }
        return embedUrl
    }

    /// An https link to YouTube itself, which opens in the system browser.
    static func isExternalYouTubeLink(_ url: URL?) -> Bool {
        guard let url = url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased()
        else { return false }
        return externalHosts.contains(host)
    }

    /// What a sub frame may load: https, or the blank frame.
    static func isFrameUrl(_ url: URL?) -> Bool {
        guard let url = url else { return false }
        let text = url.absoluteString
        return text == "about:blank" || text == "about:srcdoc" || url.scheme?.lowercased() == "https"
    }

    /// The page native writes: a black full-size iframe on the embed, and a script that talks to the
    /// YouTube iframe API. It has no way to call native code; native polls `snapshot()`.
    static func hostPage(embedUrl: String, generation: Int) -> String {
        // The generation goes in first: the URL is inserted last, so text in it is never rewritten.
        hostPageTemplate
            .replacingOccurrences(of: "__GEN__", with: String(generation))
            .replacingOccurrences(of: "__EMBED_URL__", with: escapeAttribute(embedUrl))
    }

    /// The embed URL native loads, built from settings it trusts: never the query JavaScript sent.
    /// The same list as `buildYouTubeEmbedUrl` in `@coqui/feature-video`, in the same order.
    static func buildEmbedUrl(
        host: String, videoId: String, captionLanguage: String, appOrigin: String, autoPlay: Bool
    ) -> String {
        var query = ["enablejsapi=1", "controls=1", "cc_load_policy=1"]
        if !captionLanguage.isEmpty { query.append("cc_lang_pref=" + encode(captionLanguage)) }
        query.append("playsinline=1")
        query.append("rel=0")
        query.append("origin=" + encode(appOrigin))
        query.append("widget_referrer=" + encode(appOrigin))
        if autoPlay { query.append("autoplay=1") }
        return "\(host)/embed/\(videoId)?" + query.joined(separator: "&")
    }

    // Letters, digits and "*-._" stay; the rest is percent-encoded, as a form encoder does.
    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "*-._")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func escapeAttribute(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func isLoopbackOrIp(_ host: String) -> Bool {
        host.isEmpty || host.hasSuffix(".") || host == "localhost" || blockedSuffixes.contains { host.hasSuffix($0) }
            || !host.contains(".") || matches(ipv4Pattern, host) || host.contains(":")
            || host.hasPrefix("[") || host.hasSuffix("]")
    }

    private static let hostPageTemplate = """
<!doctype html>
<html><head><meta charset="utf-8">
<meta name="referrer" content="strict-origin-when-cross-origin">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:absolute;left:0;top:0;width:100%;height:100%;border:0;background:#000}</style>
</head><body>
<iframe id="player" src="__EMBED_URL__" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
<script>
(function () {
  var s = { ready: false, state: -1, rate: null, title: null, author: null, durationMs: null, errorCode: 0, errorSeq: 0 };
  var p = null, queue = [];
  function run(f) { if (p) { try { f(); } catch (e) {} } else { queue.push(f); } }
  function refresh() {
    if (!p) { return; }
    try {
      var r = p.getPlaybackRate();
      if (typeof r === 'number') { s.rate = r; }
      var d = p.getVideoData();
      if (d && typeof d.title === 'string' && d.title !== '') { s.title = d.title; }
      if (d && typeof d.author === 'string' && d.author !== '') { s.author = d.author; }
      var t = p.getDuration();
      if (typeof t === 'number' && t > 0) { s.durationMs = Math.round(t * 1000); }
    } catch (e) {}
  }
  function fail(code) { s.errorCode = code; s.errorSeq += 1; }
  window.coquiYT = {
    gen: __GEN__,
    play: function () { run(function () { p.playVideo(); }); },
    pause: function () { run(function () { p.pauseVideo(); }); },
    seekTo: function (x) { run(function () { p.seekTo(x, true); }); },
    setRate: function (x) { run(function () { p.setPlaybackRate(x); }); },
    time: function () { try { return p ? p.getCurrentTime() : 0; } catch (e) { return 0; } },
    snapshot: function () {
      refresh();
      var tm = 0;
      try { tm = p ? p.getCurrentTime() : 0; } catch (e) {}
      return JSON.stringify({ gen: __GEN__, time: tm, ready: s.ready, state: s.state, rate: s.rate, title: s.title, author: s.author, durationMs: s.durationMs, errorCode: s.errorCode, errorSeq: s.errorSeq });
    }
  };
  window.onYouTubeIframeAPIReady = function () {
    new YT.Player('player', { events: {
      onReady: function (e) {
        p = e.target; s.ready = true;
        var f = queue; queue = [];
        for (var i = 0; i < f.length; i++) { try { f[i](); } catch (x) {} }
        refresh();
      },
      onStateChange: function (e) { if (typeof e.data === 'number') { s.state = e.data; } },
      onPlaybackRateChange: function (e) { if (typeof e.data === 'number') { s.rate = e.data; } },
      onError: function (e) { fail(typeof e.data === 'number' ? e.data : 0); }
    } });
  };
  var tag = document.createElement('script');
  tag.src = 'https://www.youtube.com/iframe_api';
  document.head.appendChild(tag);
  setTimeout(function () { if (!s.ready) { fail(-1); } }, 15000);
})();
</script>
</body></html>
"""
}
