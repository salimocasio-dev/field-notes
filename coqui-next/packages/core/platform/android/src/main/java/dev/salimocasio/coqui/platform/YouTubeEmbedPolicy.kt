package dev.salimocasio.coqui.platform

import java.net.URI

/**
 * What the isolated YouTube player accepts, checked again here whatever the TypeScript side
 * checked: the app origin, the embed URL, the ids, and the page native itself writes around the
 * embed. The same rules are in `src/youtube-player.ts` and `YouTubeEmbedPolicy.swift`.
 */
internal object YouTubeEmbedPolicy {
    const val MAX_PLAYERS = 4
    const val MIN_RATE = 0.25
    const val MAX_RATE = 2.0
    const val MAX_PIXEL_RATIO = 8.0
    const val POLL_MS = 250L
    const val TIME_TIMEOUT_MS = 1000L
    const val MAX_QUEUED = 16
    const val MAX_DURATION_MS = 1e12

    val embedHosts = setOf("https://www.youtube-nocookie.com", "https://www.youtube.com")

    // Where a new window or a main-frame link may go: the system browser.
    private val externalHosts = setOf("youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be")

    private val playerIdPattern = Regex("^[A-Za-z0-9_-]{1,64}$")
    private val videoIdPattern = Regex("^[A-Za-z0-9_-]{11}$")
    private val captionLanguagePattern = Regex("^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$")
    private val ipv4 = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")
    private val blockedSuffixes = listOf(".localhost", ".local", ".internal", ".arpa")

    fun isPlayerId(id: String) = playerIdPattern.matches(id)

    fun isVideoId(id: String) = videoIdPattern.matches(id)

    fun isCaptionLanguage(language: String) = language.isEmpty() || captionLanguagePattern.matches(language)

    fun isValidRate(rate: Double) = rate.isFinite() && rate >= MIN_RATE && rate <= MAX_RATE

    /** A bare https domain origin; throws [BadArgumentException] otherwise. Returns it. */
    fun validateAppOrigin(origin: String): String {
        val trimmed = origin.trim()
        if (trimmed.isEmpty() || trimmed.contains('?') || trimmed.contains('#')) bad("appOrigin")
        val uri = parse(trimmed) ?: bad("appOrigin")
        val host = uri.host?.lowercase() ?: bad("appOrigin")
        if (uri.scheme?.lowercase() != "https" || uri.userInfo != null) bad("appOrigin")
        if (!(uri.rawPath.isNullOrEmpty() || uri.rawPath == "/") || uri.rawQuery != null || uri.fragment != null) {
            bad("appOrigin")
        }
        if (isLoopbackOrIp(host)) bad("appOrigin")
        return "https://" + host + (if (uri.port != -1) ":${uri.port}" else "")
    }

    /** `https://<host>/embed/<videoId>` with a query only; throws [BadArgumentException]. */
    fun validateEmbedUrl(embedUrl: String, videoId: String, host: String): String {
        if (host !in embedHosts || !isVideoId(videoId) || embedUrl.contains('#')) bad("embedUrl")
        val uri = parse(embedUrl) ?: bad("embedUrl")
        val actual = uri.host?.lowercase() ?: bad("embedUrl")
        if (uri.scheme?.lowercase() != "https" || "https://$actual" != host || uri.port != -1) bad("embedUrl")
        if (uri.userInfo != null || uri.rawPath != "/embed/$videoId") bad("embedUrl")
        return embedUrl
    }

    /** The player's own document: `https://<embed host>/embed/...`. */
    fun isPlayerDocument(url: String?): Boolean {
        val uri = url?.let { parse(it) } ?: return false
        val host = uri.host?.lowercase() ?: return false
        return uri.scheme?.lowercase() == "https" && "https://$host" in embedHosts &&
            uri.rawPath?.startsWith("/embed/") == true
    }

    /** An https link to YouTube itself, which opens in the system browser. */
    fun isExternalYouTubeLink(url: String?): Boolean {
        val uri = url?.let { parse(it) } ?: return false
        return uri.scheme?.lowercase() == "https" && uri.host?.lowercase() in externalHosts
    }

    /** What a sub frame may load: https, or the blank frame. */
    fun isFrameUrl(url: String?): Boolean {
        if (url == "about:blank" || url == "about:srcdoc") return true
        return url?.let { parse(it) }?.scheme?.lowercase() == "https"
    }

    /**
     * The page native writes: a black full-size iframe on the embed, and a script that talks to the
     * YouTube iframe API. It has no way to call native code; native polls `snapshot()`.
     */
    // The generation goes in first: the URL is inserted last, so text in it is never rewritten.
    fun hostPage(embedUrl: String, generation: Int): String = HOST_PAGE
        .replace("__GEN__", generation.toString())
        .replace("__EMBED_URL__", escapeAttribute(embedUrl))

    /**
     * The embed URL native loads, built from settings it trusts: never the query JavaScript sent.
     * The same list as `buildYouTubeEmbedUrl` in `@coqui/feature-video`, in the same order.
     */
    fun buildEmbedUrl(
        host: String,
        videoId: String,
        captionLanguage: String,
        appOrigin: String,
        autoPlay: Boolean,
    ): String {
        val query = mutableListOf("enablejsapi=1", "controls=1", "cc_load_policy=1")
        if (captionLanguage.isNotEmpty()) query.add("cc_lang_pref=" + encode(captionLanguage))
        query.add("playsinline=1")
        query.add("rel=0")
        query.add("origin=" + encode(appOrigin))
        query.add("widget_referrer=" + encode(appOrigin))
        if (autoPlay) query.add("autoplay=1")
        return "$host/embed/$videoId?" + query.joinToString("&")
    }

    private fun encode(value: String): String = java.net.URLEncoder.encode(value, "UTF-8")

    private fun escapeAttribute(value: String) = value
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        .replace("\"", "&quot;").replace("'", "&#39;")

    private fun isLoopbackOrIp(host: String): Boolean =
        host.isEmpty() || host.endsWith(".") || host == "localhost" || blockedSuffixes.any { host.endsWith(it) } ||
            !host.contains('.') || ipv4.matches(host) || host.contains(':') ||
            host.startsWith("[") || host.endsWith("]")

    private fun parse(text: String): URI? = try {
        URI(text)
    } catch (_: Exception) {
        null
    }

    private fun bad(name: String): Nothing = throw BadArgumentException("$name is not accepted")

    private const val HOST_PAGE = """<!doctype html>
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
</body></html>"""
}
