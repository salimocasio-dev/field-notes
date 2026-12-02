/// ElevenLabs Scribe backend and transport seam for generated subtitles.
/// Pure Dart: no Flutter imports.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';

/// Build-time proxy URL for ElevenLabs Scribe (`--dart-define=COQUI_SCRIBE_PROXY_URL=...`).
const String kScribeProxyUrl = String.fromEnvironment(
  'COQUI_SCRIBE_PROXY_URL',
  defaultValue: '',
);

/// ElevenLabs Scribe model id used by transcription requests.
const String kScribeModelId = 'scribe_v2';

/// Cumulative testing spend cap in USD enforced server-side.
const double kScribeTestingCapUsd = 5.0;

/// Approximate ElevenLabs Scribe cost per audio hour in USD.
const double kScribeCostPerHourUsd = 0.20;

/// Audio/video file extensions accepted by the local audio picker.
const List<String> kAllowedAudioExtensions = [
  'mp3',
  'm4a',
  'wav',
  'ogg',
  'webm',
  'mp4',
  'aac',
  'flac',
];

const Set<String> _blockedYouTubeHosts = {
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
  'googlevideo.com',
  'ytimg.com',
};

const List<String> _blockedSsrfHostSuffixes = [
  '.localhost',
  '.local',
  '.internal',
  '.arpa',
];

final RegExp _ipv4Literal = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

const _retryDelay = Duration(milliseconds: 500); // non-motion
const _maxRetry = Duration(seconds: 10); // non-motion

/// Whether [uri] is a permitted non-YouTube HTTPS creator audio URL.
bool isAllowedCreatorAudioUri(Uri uri) {
  if (uri.scheme.toLowerCase() != 'https') return false;
  var host = uri.host.trim().toLowerCase();
  while (host.endsWith('.')) {
    host = host.substring(0, host.length - 1);
  }
  if (host.isEmpty) return false;
  if (host == 'localhost' ||
      _blockedSsrfHostSuffixes.any(host.endsWith) ||
      !host.contains('.') ||
      _ipv4Literal.hasMatch(host) ||
      host.contains(':') ||
      host.startsWith('[') ||
      host.endsWith(']')) {
    return false;
  }
  for (final blocked in _blockedYouTubeHosts) {
    if (host == blocked || host.endsWith('.$blocked')) {
      return false;
    }
  }
  return true;
}

/// Maps [fileName]'s extension to its MIME type, or `null` when unsupported.
String? mimeTypeForAudioFileName(String fileName) {
  final slash = math.max(fileName.lastIndexOf('/'), fileName.lastIndexOf(r'\'));
  final base = slash >= 0 ? fileName.substring(slash + 1) : fileName;
  final dot = base.lastIndexOf('.');
  if (dot < 0 || dot == base.length - 1) return null;
  final ext = base.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'wav' => 'audio/wav',
    'ogg' => 'audio/ogg',
    'webm' => 'audio/webm',
    'mp4' => 'video/mp4',
    'aac' => 'audio/aac',
    'flac' => 'audio/flac',
    _ => null,
  };
}

/// Permitted audio source for Scribe transcription.
sealed class ScribeAudioSource {
  const ScribeAudioSource();
}

/// A learner-imported local audio or video file.
final class LocalAudioFile extends ScribeAudioSource {
  const LocalAudioFile({
    required this.fileName,
    required this.bytes,
    required this.mimeType,
  });

  final String fileName;
  final Uint8List bytes;
  final String mimeType;
}

/// A creator-licensed non-YouTube HTTPS audio URL.
final class CreatorLicensedAudioUrl extends ScribeAudioSource {
  CreatorLicensedAudioUrl(this.uri) {
    if (!isAllowedCreatorAudioUri(uri)) {
      throw ArgumentError.value(
        uri,
        'uri',
        'Must be a non-YouTube HTTPS audio URL.',
      );
    }
  }

  final Uri uri;
}

/// Resolves the audio source for [videoId], or returns `null` when cancelled.
typedef ScribeAudioSourceResolver = Future<ScribeAudioSource?> Function(
  String videoId,
);

/// Adapts [ImportFilePicker] into a [ScribeAudioSourceResolver] for local audio.
ScribeAudioSourceResolver filePickerAudioSourceResolver(
  ImportFilePicker? picker,
) {
  return (String videoId) async {
    if (picker == null) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.unconfigured,
        'No audio file picker is available on this platform.',
      );
    }
    final file = await picker.pick(allowedExtensions: kAllowedAudioExtensions);
    if (file == null) return null;
    final mime = mimeTypeForAudioFileName(file.name);
    if (file.bytes.isEmpty || mime == null) {
      throw AutoTranscriptException(
        AutoTranscriptErrorKind.invalidAudioSource,
        file.bytes.isEmpty
            ? 'Selected audio file "${file.name}" is empty.'
            : 'Unsupported audio format for "${file.name}".',
      );
    }
    return LocalAudioFile(
      fileName: file.name,
      bytes: file.bytes,
      mimeType: mime,
    );
  };
}

/// Configuration for the build-time Scribe proxy endpoint.
class ScribeProxyConfig {
  const ScribeProxyConfig({
    this.proxyUrl = kScribeProxyUrl,
    this.modelId = kScribeModelId,
    this.testingCapUsd = kScribeTestingCapUsd,
  });

  final String proxyUrl;
  final String modelId;
  final double testingCapUsd;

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
}

/// Timestamp granularity requested from ElevenLabs Scribe.
enum ScribeTimestampsGranularity { word, character, none }

/// Request sent to [ScribeTranscriptTransport.transcribe].
class ScribeTranscribeRequest {
  const ScribeTranscribeRequest({
    required this.videoId,
    required this.source,
    this.languageCode,
    this.modelId = kScribeModelId,
    this.timestampsGranularity = ScribeTimestampsGranularity.word,
  });

  final String videoId;
  final ScribeAudioSource source;
  final String? languageCode;
  final String modelId;
  final ScribeTimestampsGranularity timestampsGranularity;
}

/// One timed word or token from ElevenLabs Scribe.
class ScribeWord {
  const ScribeWord({
    required this.text,
    required this.startSeconds,
    required this.endSeconds,
    this.type = 'word',
    this.speakerId,
  });

  factory ScribeWord.fromJson(Map<String, dynamic> json) {
    final start = (json['start'] as num?)?.toDouble() ?? 0.0;
    final end = (json['end'] as num?)?.toDouble() ?? start;
    return ScribeWord(
      text: (json['text'] as String?) ?? '',
      startSeconds: start,
      endSeconds: end,
      type: (json['type'] as String?) ?? 'word',
      speakerId: json['speaker_id']?.toString(),
    );
  }

  final String text;
  final double startSeconds;
  final double endSeconds;
  final String type;
  final String? speakerId;
}

/// One timed segment or utterance from ElevenLabs Scribe.
class ScribeSegment {
  const ScribeSegment({
    required this.text,
    required this.startSeconds,
    required this.endSeconds,
    this.speakerId,
  });

  factory ScribeSegment.fromJson(Map<String, dynamic> json) {
    final start = (json['start'] as num?)?.toDouble() ?? 0.0;
    final end = (json['end'] as num?)?.toDouble() ?? start;
    return ScribeSegment(
      text: (json['text'] as String?) ?? '',
      startSeconds: start,
      endSeconds: end,
      speakerId: json['speaker_id']?.toString(),
    );
  }

  final String text;
  final double startSeconds;
  final double endSeconds;
  final String? speakerId;
}

/// Parsed JSON response from ElevenLabs Scribe.
class ScribeTranscriptResponse {
  const ScribeTranscriptResponse({
    this.text = '',
    this.languageCode,
    this.words = const [],
    this.segments = const [],
  });

  factory ScribeTranscriptResponse.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'];
    final words = <ScribeWord>[
      if (rawWords is List)
        for (final item in rawWords)
          if (item is Map<String, dynamic>)
            ScribeWord.fromJson(item)
          else if (item is Map)
            ScribeWord.fromJson(Map<String, dynamic>.from(item)),
    ];
    final rawSegments = json['segments'] ?? json['utterances'];
    final segments = <ScribeSegment>[
      if (rawSegments is List)
        for (final item in rawSegments)
          if (item is Map<String, dynamic>)
            ScribeSegment.fromJson(item)
          else if (item is Map)
            ScribeSegment.fromJson(Map<String, dynamic>.from(item)),
    ];
    return ScribeTranscriptResponse(
      text: (json['text'] as String?) ?? '',
      languageCode: json['language_code'] as String?,
      words: words,
      segments: segments,
    );
  }

  final String text;
  final String? languageCode;
  final List<ScribeWord> words;
  final List<ScribeSegment> segments;
}

/// Platform HTTP transport seam for ElevenLabs Scribe proxy calls.
///
/// Transport implementations must map genuine network, timeout, and 5xx
/// failures to `AutoTranscriptException(AutoTranscriptErrorKind.transient, ...)`
/// and HTTP 429 rate-limit responses to
/// `AutoTranscriptException(AutoTranscriptErrorKind.rateLimited, ...)`.
/// Other thrown exceptions (such as `FormatException` from a malformed response
/// body) are treated as non-retryable `AutoTranscriptErrorKind.failed` errors so
/// a completed upstream call is never re-billed.
abstract interface class ScribeTranscriptTransport {
  Future<ScribeTranscriptResponse> transcribe(ScribeTranscribeRequest request);
}

final RegExp _cueSpaces = RegExp(r'\s+');
final RegExp _closingPunctuation = RegExp(r'''^[,.;:!?…،؛؟)\]}»"']+$''');
final RegExp _sentenceEndingPunctuation = RegExp(r'''[.!?…؟。！？]["'”»)\]]*$''');

String _sanitizeCueText(String raw) => raw
    .replaceAll('\r\n', ' ')
    .replaceAll('\r', ' ')
    .replaceAll('\n', ' ')
    .replaceAll('-->', '->')
    .replaceAll(_cueSpaces, ' ')
    .trim();

String _formatVttTimestamp(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final hours = clamped ~/ 3600000;
  final minutes = (clamped % 3600000) ~/ 60000;
  final seconds = (clamped % 60000) ~/ 1000;
  final millis = clamped % 1000;
  final hh = hours.toString().padLeft(2, '0');
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  final mmm = millis.toString().padLeft(3, '0');
  return '$hh:$mm:$ss.$mmm';
}

String _formatCue(double startSeconds, double endSeconds, String text) {
  final startMs = math.max(
    0,
    startSeconds.isFinite ? (startSeconds * 1000).round() : 0,
  );
  var endMs = math.max(
    0,
    endSeconds.isFinite ? (endSeconds * 1000).round() : 0,
  );
  if (endMs <= startMs) {
    endMs = startMs + 250;
  }
  return '${_formatVttTimestamp(startMs)} --> ${_formatVttTimestamp(endMs)}\n'
      '$text';
}

/// Converts an ElevenLabs Scribe response into WebVTT text.
///
/// Returns `''` when [response] yields no subtitle cues.
String scribeToWebVtt(
  ScribeTranscriptResponse response, {
  int maxWordsPerCue = 12,
  double maxCueDurationSeconds = 6.0,
  double maxPauseSeconds = 0.8,
}) {
  final cues = <String>[];

  if (response.segments.isNotEmpty) {
    for (final segment in response.segments) {
      final clean = _sanitizeCueText(segment.text);
      if (clean.isEmpty) continue;
      cues.add(_formatCue(segment.startSeconds, segment.endSeconds, clean));
    }
  } else if (response.words.isNotEmpty) {
    final buffer = StringBuffer();
    double? cueStart;
    var cueEnd = 0.0;
    double? lastWordEnd;
    String? currentSpeaker;
    var cueWordCount = 0;
    var sawSpacing = false;

    void flush() {
      final clean = _sanitizeCueText(buffer.toString());
      if (clean.isNotEmpty && cueStart != null) {
        cues.add(_formatCue(cueStart!, cueEnd, clean));
      }
      buffer.clear();
      cueStart = null;
      cueEnd = 0.0;
      currentSpeaker = null;
      cueWordCount = 0;
      sawSpacing = false;
    }

    for (final word in response.words) {
      if (word.type == 'audio_event') continue;
      if (word.type == 'spacing') {
        sawSpacing = true;
        continue;
      }
      final token = _sanitizeCueText(word.text);
      if (token.isEmpty) continue;

      final wordStart = word.startSeconds;
      final wordEnd = word.endSeconds < wordStart ? wordStart : word.endSeconds;

      if (cueWordCount > 0) {
        final pauseBreak =
            lastWordEnd != null && (wordStart - lastWordEnd) >= maxPauseSeconds;
        final speakerBreak =
            currentSpeaker != null &&
            word.speakerId != null &&
            word.speakerId != currentSpeaker;
        final durationBreak =
            cueStart != null && (wordEnd - cueStart!) > maxCueDurationSeconds;
        final countBreak = cueWordCount >= maxWordsPerCue;
        if (pauseBreak || speakerBreak || durationBreak || countBreak) {
          flush();
        }
      }

      if (buffer.isEmpty) {
        cueStart = wordStart;
        cueEnd = wordEnd;
        currentSpeaker = word.speakerId;
        buffer.write(token);
      } else {
        final attachWithoutSpace =
            !sawSpacing && _closingPunctuation.hasMatch(token);
        if (!attachWithoutSpace) {
          buffer.write(' ');
        }
        buffer.write(token);
        if (wordEnd > cueEnd) {
          cueEnd = wordEnd;
        }
        currentSpeaker ??= word.speakerId;
      }

      lastWordEnd = wordEnd;
      cueWordCount++;
      sawSpacing = false;

      if (_sentenceEndingPunctuation.hasMatch(token)) {
        flush();
      }
    }

    if (buffer.isNotEmpty) {
      flush();
    }
  }

  if (cues.isEmpty) return '';
  return 'WEBVTT\n\n${cues.join('\n\n')}\n';
}

/// Delay function signature for retry backoff (injectable for deterministic tests).
typedef RetryDelay = Future<void> Function(Duration delay);

/// [AutoTranscriptProvider] backed by ElevenLabs Scribe through [ScribeTranscriptTransport].
class ElevenLabsScribeAutoTranscriptProvider implements AutoTranscriptProvider {
  ElevenLabsScribeAutoTranscriptProvider({
    required this._transport,
    required this._store,
    required this._audioSourceResolver,
    this.proxyConfig,
    this.defaultLanguageCode,
    this.modelId = kScribeModelId,
    this.enabled = kEnableAutoTranscripts,
    int maxRetries = 2,
    this.initialRetryDelay = _retryDelay,
    this.maxRetryDelay = _maxRetry,
    RetryDelay? wait,
  }) : maxRetries = maxRetries < 0 ? 0 : maxRetries,
       _wait = wait ?? Future<void>.delayed;

  final ScribeTranscriptTransport _transport;
  final TranscriptStore _store;
  final ScribeAudioSourceResolver _audioSourceResolver;
  final ScribeProxyConfig? proxyConfig;
  final String? defaultLanguageCode;
  final String modelId;
  final bool enabled;
  final int maxRetries;
  final Duration initialRetryDelay;
  final Duration maxRetryDelay;
  final RetryDelay _wait;

  int _backoffMs(int attempt) {
    final shift = math.min(attempt, 20);
    final raw = initialRetryDelay.inMilliseconds * (1 << shift);
    return math.max(0, math.min(raw, maxRetryDelay.inMilliseconds));
  }

  @override
  Future<String> generate(String videoId, {String? languageCode}) async {
    if (!enabled) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.disabled,
        'Auto-transcripts are disabled.',
      );
    }

    final cached = _store.read(videoId);
    if (cached != null && parseSubtitles(cached).isNotEmpty) {
      return cached;
    }

    if (proxyConfig != null && !proxyConfig!.isConfigured) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.unconfigured,
        'Scribe proxy URL is not configured.',
      );
    }

    final source = await _audioSourceResolver(videoId);
    if (source == null) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.cancelled,
        'Audio selection was cancelled.',
      );
    }

    switch (source) {
      case LocalAudioFile(:final bytes, :final fileName, :final mimeType):
        if (bytes.isEmpty ||
            fileName.trim().isEmpty ||
            mimeType.trim().isEmpty) {
          throw const AutoTranscriptException(
            AutoTranscriptErrorKind.invalidAudioSource,
            'Audio file is empty or invalid.',
          );
        }
      case CreatorLicensedAudioUrl(:final uri):
        if (!isAllowedCreatorAudioUri(uri)) {
          throw const AutoTranscriptException(
            AutoTranscriptErrorKind.invalidAudioSource,
            'Audio URL is not an allowed non-YouTube HTTPS source.',
          );
        }
    }

    final trimmedLanguage = (languageCode ?? defaultLanguageCode ?? '').trim();
    final effectiveLanguage = trimmedLanguage.isEmpty ? null : trimmedLanguage;

    late final ScribeTranscriptResponse response;
    for (var attempt = 0; ; attempt++) {
      final request = ScribeTranscribeRequest(
        videoId: videoId,
        source: source,
        languageCode: effectiveLanguage,
        modelId: modelId,
      );
      try {
        response = await _transport.transcribe(request);
        break;
      } on AutoTranscriptException catch (e) {
        if (!e.isRetryable || attempt >= maxRetries) rethrow;
        final retryAfterSeconds = e.retryAfterSeconds;
        if (retryAfterSeconds != null &&
            retryAfterSeconds * 1000 > maxRetryDelay.inMilliseconds) {
          rethrow;
        }
        final backoffMs = _backoffMs(attempt);
        final retryAfterMs = retryAfterSeconds != null && retryAfterSeconds > 0
            ? retryAfterSeconds * 1000
            : 0;
        final waitMs = math.max(
          0,
          math.min(
            math.max(backoffMs, retryAfterMs),
            maxRetryDelay.inMilliseconds,
          ),
        );
        await _wait(Duration(milliseconds: waitMs)); // non-motion
      } on Exception catch (e) {
        throw AutoTranscriptException(
          AutoTranscriptErrorKind.failed,
          e.toString(),
        );
      }
    }

    final vtt = scribeToWebVtt(response);
    if (parseSubtitles(vtt).isEmpty) {
      throw const AutoTranscriptException(
        AutoTranscriptErrorKind.emptyTranscript,
        'Transcription returned no timed subtitles.',
      );
    }

    final concurrent = _store.read(videoId);
    if (concurrent != null && parseSubtitles(concurrent).isNotEmpty) {
      return concurrent;
    }

    await _store.save(videoId, vtt);
    return vtt;
  }
}
