/// The seam for subtitles made by Coquí instead of imported by the learner.
library;

/// One-line kill switch for generated subtitles.
///
/// Setting this to `false` disables auto-transcripts everywhere while keeping
/// creator-bundled and learner-imported `.srt`/`.vtt` tracks working.
const bool kEnableAutoTranscripts = true;

/// Build-time switch for personal-use transcripts
/// (`--dart-define=COQUI_PERSONAL_TRANSCRIPTS=true`).
///
/// Off by default so public builds never load bundled transcripts for
/// `personalUsePendingPermission` playlists or run the live YouTube caption
/// fetcher. `ccBy`, `licensed`, and learner-imported transcripts do not
/// depend on this switch.
const bool kPersonalUseTranscripts = bool.fromEnvironment(
  'COQUI_PERSONAL_TRANSCRIPTS',
  defaultValue: false,
);

/// Categorizes why [AutoTranscriptProvider.generate] did not return subtitles.
enum AutoTranscriptErrorKind {
  /// Kill switch ([kEnableAutoTranscripts] or provider switch) is off.
  disabled,

  /// Learner cancelled the audio file picker.
  cancelled,

  /// Missing proxy URL, transport, or audio file picker.
  unconfigured,

  /// Empty file, unsupported extension, or forbidden YouTube URL.
  invalidAudioSource,

  /// Server-side $5 cumulative testing cap reached.
  capReached,

  /// HTTP 429 rate limit (retryable).
  rateLimited,

  /// HTTP 401/403 origin or credential rejection.
  unauthorized,

  /// Network, timeout, or 5xx server error (retryable).
  transient,

  /// Response produced no subtitle cues.
  emptyTranscript,

  /// Other non-retryable failure.
  failed,
}

/// Typed failure thrown by [AutoTranscriptProvider.generate].
class AutoTranscriptException implements Exception {
  const AutoTranscriptException(
    this.kind,
    this.message, {
    this.retryAfterSeconds,
    this.spentUsd,
    this.capUsd,
  });

  final AutoTranscriptErrorKind kind;
  final String message;
  final int? retryAfterSeconds;
  final double? spentUsd;
  final double? capUsd;

  bool get isRetryable =>
      kind == AutoTranscriptErrorKind.transient ||
      kind == AutoTranscriptErrorKind.rateLimited;

  @override
  String toString() => 'AutoTranscriptException(${kind.name}: $message)';
}

/// Makes subtitles for one video.
abstract interface class AutoTranscriptProvider {
  /// The raw `.vtt` or `.srt` text for [videoId].
  ///
  /// [languageCode] is the active course's BCP-47 language code
  /// (`course.language.code`, e.g. `'es'`, `'ar'`, `'fr'`), and is never
  /// hardcoded to Spanish; `null` lets the backend auto-detect. Throws
  /// [AutoTranscriptException] when it cannot produce subtitles.
  Future<String> generate(String videoId, {String? languageCode});
}
