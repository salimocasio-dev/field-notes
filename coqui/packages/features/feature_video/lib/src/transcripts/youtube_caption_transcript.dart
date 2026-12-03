/// Live YouTube caption fetcher through a build-time caption proxy URL.
/// Pure Dart: no Flutter imports.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';

/// Build-time URL for the YouTube caption proxy
/// (`--dart-define=COQUI_CAPTION_PROXY_URL=https://...`).
///
/// Empty by default so no public endpoint is hardcoded in source.
const String kCaptionProxyUrl = String.fromEnvironment(
  'COQUI_CAPTION_PROXY_URL',
  defaultValue: '',
);

const _defaultRetryDelay = Duration(milliseconds: 400); // non-motion
const _defaultMaxRetryDelay = Duration(seconds: 5); // non-motion

/// Configuration for the build-time YouTube caption proxy endpoint.
class CaptionProxyConfig {
  const CaptionProxyConfig({this.proxyUrl = kCaptionProxyUrl});

  final String proxyUrl;

  Uri? get parsedUri {
    final trimmed = proxyUrl.trim();
    if (trimmed.isEmpty) return null;
    return Uri.tryParse(trimmed);
  }

  bool get isConfigured {
    final uri = parsedUri;
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return true;
    final host = uri.host.toLowerCase();
    return scheme == 'http' && (host == 'localhost' || host == '127.0.0.1');
  }

  /// Builds the proxy GET URI for [videoId] and optional [languageCode].
  ///
  /// Throws [AutoTranscriptException] with [AutoTranscriptErrorKind.unconfigured]
  /// when [isConfigured] is `false`.
  Uri buildRequestUri(String videoId, {String? languageCode}) {
    if (!isConfigured) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.unconfigured,
        'Caption proxy URL is not configured.',
      );
    }
    final base = parsedUri!;
    final query = <String, String>{...base.queryParameters, 'v': videoId};
    final lang = (languageCode ?? '').trim();
    if (lang.isNotEmpty) {
      query['lang'] = lang;
    }
    return base.replace(queryParameters: query);
  }
}

final RegExp _json3Spaces = RegExp(r'\s+');
final RegExp _stageOnlyCue = RegExp(r'^(?:\[[^\]]*\]|\([^)]*\)|♪|♫|\s)+$');

String _decodeHtmlEntities(String input) => input
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

String _cleanJson3Text(String raw) =>
    _decodeHtmlEntities(raw)
        .replaceAll('\r\n', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('-->', '->')
        .replaceAll(_json3Spaces, ' ')
        .trim();

String _formatVttMs(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final hours = clamped ~/ 3600000;
  final minutes = (clamped % 3600000) ~/ 60000;
  final seconds = (clamped % 60000) ~/ 1000;
  final millis = clamped % 1000;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}.'
      '${millis.toString().padLeft(3, '0')}';
}

/// Converts YouTube `json3` caption JSON into clean, non-overlapping WebVTT.
///
/// Drops empty events and pure sound-effect cues (e.g. `[Música]`), merges
/// consecutive identical lines, and clamps overlapping end times to the next
/// cue's start time. Returns `''` when malformed or when no cues are found.
String youtubeJson3ToWebVtt(String rawJson) {
  final Object? decoded;
  try {
    decoded = jsonDecode(rawJson);
  } on Object {
    return '';
  }
  if (decoded is! Map) return '';
  final events = decoded['events'];
  if (events is! List) return '';

  final rawCues = <({int startMs, int endMs, String text})>[];
  for (final item in events) {
    if (item is! Map) continue;
    final startRaw = item['tStartMs'];
    final segs = item['segs'];
    if (startRaw is! num || segs is! List) continue;

    final buffer = StringBuffer();
    for (final seg in segs) {
      if (seg is Map && seg['utf8'] is String) {
        buffer.write(seg['utf8'] as String);
      }
    }
    final text = _cleanJson3Text(buffer.toString());
    if (text.isEmpty || _stageOnlyCue.hasMatch(text)) continue;

    final startMs = math.max(0, startRaw.round());
    final durRaw = item['dDurationMs'];
    final durationMs = durRaw is num && durRaw > 0 ? durRaw.round() : 2500;
    rawCues.add((startMs: startMs, endMs: startMs + durationMs, text: text));
  }

  if (rawCues.isEmpty) return '';

  rawCues.sort((a, b) => a.startMs.compareTo(b.startMs));

  final merged = <({int startMs, int endMs, String text})>[];
  for (final cue in rawCues) {
    if (merged.isNotEmpty &&
        merged.last.text == cue.text &&
        cue.startMs - merged.last.endMs <= 300) {
      final prev = merged.removeLast();
      merged.add((
        startMs: prev.startMs,
        endMs: math.max(prev.endMs, cue.endMs),
        text: prev.text,
      ));
    } else {
      merged.add(cue);
    }
  }

  final out = StringBuffer('WEBVTT\n\n');
  for (var i = 0; i < merged.length; i++) {
    final cue = merged[i];
    var endMs = cue.endMs;
    if (i + 1 < merged.length) {
      final nextStart = merged[i + 1].startMs;
      if (nextStart > cue.startMs && endMs > nextStart) {
        endMs = nextStart;
      }
    }
    if (endMs <= cue.startMs) {
      endMs = cue.startMs + 250;
    }
    out
      ..writeln('${_formatVttMs(cue.startMs)} --> ${_formatVttMs(endMs)}')
      ..writeln(cue.text)
      ..writeln();
  }
  return out.toString();
}

/// Delay function signature for retry backoff (injectable for tests).
typedef CaptionRetryWait = Future<void> Function(Duration delay);

/// [AutoTranscriptProvider] that fetches YouTube captions via a build-time
/// caption proxy using [WebPageFetcher] and caches them in [TranscriptStore].
class YouTubeCaptionTranscriptProvider implements AutoTranscriptProvider {
  YouTubeCaptionTranscriptProvider({
    required this._fetcher,
    required this._store,
    this.config = const CaptionProxyConfig(),
    this.enabled = kEnableAutoTranscripts,
    this.personalUseTranscripts = kPersonalUseTranscripts,
    int maxRetries = 1,
    this.initialRetryDelay = _defaultRetryDelay,
    this.maxRetryDelay = _defaultMaxRetryDelay,
    CaptionRetryWait? wait,
  }) : maxRetries = maxRetries < 0 ? 0 : maxRetries,
       _wait = wait ?? Future<void>.delayed;

  final WebPageFetcher _fetcher;
  final TranscriptStore _store;
  final CaptionProxyConfig config;
  final bool enabled;
  final bool personalUseTranscripts;
  final int maxRetries;
  final Duration initialRetryDelay;
  final Duration maxRetryDelay;
  final CaptionRetryWait _wait;

  int _backoffMs(int attempt) {
    final shift = math.min(attempt, 20);
    final raw = initialRetryDelay.inMilliseconds * (1 << shift);
    return math.max(0, math.min(raw, maxRetryDelay.inMilliseconds));
  }

  @override
  Future<String> generate(String videoId, {String? languageCode}) async {
    if (!enabled || !personalUseTranscripts) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.disabled,
        'Auto-transcripts are disabled.',
      );
    }

    final cached = _store.read(videoId);
    if (cached != null && parseSubtitles(cached).isNotEmpty) {
      return cached;
    }

    if (!isYouTubeVideoId(videoId)) {
      throw AutoTranscriptException(
        AutoTranscriptErrorKind.failed,
        'Invalid YouTube video id "$videoId".',
      );
    }

    final uri = config.buildRequestUri(videoId, languageCode: languageCode);

    late final FetchedWebPage page;
    for (var attempt = 0; ; attempt++) {
      try {
        page = await _fetcher.fetch(uri);
        break;
      } on WebPageBlockedException {
        throw const AutoTranscriptException(
          AutoTranscriptErrorKind.unauthorized,
          'Caption proxy blocked by cross-origin policy.',
        );
      } on AutoTranscriptException {
        rethrow;
      } on Object catch (e) {
        if (attempt >= maxRetries) {
          throw AutoTranscriptException(
            AutoTranscriptErrorKind.transient,
            e.toString(),
          );
        }
        await _wait(Duration(milliseconds: _backoffMs(attempt))); // non-motion
      }
    }

    final raw = utf8.decode(page.bytes, allowMalformed: true).trim();
    if (raw.isEmpty) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.emptyTranscript,
        'Caption proxy returned an empty response.',
      );
    }

    final normalized = raw.startsWith('{') ? youtubeJson3ToWebVtt(raw) : raw;
    if (parseSubtitles(normalized).isEmpty) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.emptyTranscript,
        'Caption proxy returned no timed subtitles.',
      );
    }

    final concurrent = _store.read(videoId);
    if (concurrent != null && parseSubtitles(concurrent).isNotEmpty) {
      return concurrent;
    }

    await _store.save(videoId, normalized);
    return normalized;
  }
}
