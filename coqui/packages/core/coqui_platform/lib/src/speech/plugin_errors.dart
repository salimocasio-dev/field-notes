import 'package:coqui_contracts/coqui_contracts.dart' show SpeechResult;

/// The speech plugin's error names (speech_to_text, Android and iOS) as the Web Speech names juego.js
/// knows, so a phone build's errors are counted as the web's are: a miss ("no-speech"), an interruption
/// ("aborted"), a failure of this one turn ("network", "audio-capture") or "speaking cannot work here"
/// (the kinds whose [SpeechErrorKindRules.disablesSession] is true). [classifySpeechError] reads them.
String webSpeechError(String pluginError) {
  switch (pluginError) {
    case 'error_no_match':
    case 'error_speech_timeout':
      return 'no-speech';
    case 'error_network':
    case 'error_network_timeout':
    case 'error_server':
    case 'error_server_disconnected':
    case 'error_too_many_requests':
      return 'network';
    case 'error_audio_error':
      return 'audio-capture';
    case 'error_permission':
    case 'error_speech_recognizer_request_not_authorized':
      return 'not-allowed';
    case 'error_language_not_supported':
    case 'error_language_unavailable':
    case 'error_assets_not_installed':
      return 'language-not-supported';
    case 'error_speech_recognizer_disabled':
    case 'error_listen_failed':
      return 'service-not-allowed';
    case 'error_busy':
    case 'error_client':
    case 'error_request_cancelled':
    case 'error_retry':
    case 'error_speech_recognizer_already_active':
    case 'error_speech_recognizer_connection_interrupted':
    case 'error_speech_recognizer_connection_invalidated':
      return 'aborted';
  }
  return pluginError.isEmpty ? 'error' : pluginError;
}

/// What a recognition's end means. The error names on the wire ([SpeechResult.error]) stay the Web
/// Speech ones every caller already reads; the kind tells apart what those names merge.
enum SpeechErrorKind {
  /// It ended with no error (alternatives or none).
  none,

  /// "no-speech": nothing usable was heard. A miss, never the device's fault.
  noSpeech,

  /// "aborted" from the turn's own `cancel()`: the learner or the app walked away.
  cancelled,

  /// "aborted" from the recogniser (busy, another session took the microphone, the OS interrupted it).
  interrupted,

  /// "audio-capture" from the turn's watchdog: the microphone never started capturing in
  /// `SpeechSettings.preAudioStart`.
  captureTimeout,

  /// "aborted" from the turn's limit: stopped at its limit, the recogniser never ended and was aborted.
  resultTimeout,

  /// "network" while the device is online: the recognition service failed this once.
  network,

  /// "network" while the device is offline.
  offline,

  /// "audio-capture" from the recogniser: the microphone failed for this turn.
  audioCapture,

  /// "not-allowed": the microphone or speech permission was refused.
  permissionDenied,

  /// "service-not-allowed": the recognition service is disabled or missing here.
  serviceUnavailable,

  /// "language-not-supported": the recogniser cannot hear this language.
  languageUnsupported,

  /// Any other error name.
  other,
}

/// How each [SpeechErrorKind] counts.
extension SpeechErrorKindRules on SpeechErrorKind {
  /// Speaking cannot work here: no more turns this session until a re-probe clears it (juego.js:
  /// NODISP, which also counted "network" and "audio-capture"; one Wi-Fi hiccup or one silent
  /// microphone no longer turns speaking off for the session).
  bool get disablesSession => switch (this) {
    SpeechErrorKind.permissionDenied ||
    SpeechErrorKind.serviceUnavailable ||
    SpeechErrorKind.languageUnsupported => true,
    _ => false,
  };

  /// A failure of this one turn that a new turn may get past: the learner may try again at once, with
  /// no penalty and with touch still there.
  bool get retryable => switch (this) {
    SpeechErrorKind.interrupted ||
    SpeechErrorKind.captureTimeout ||
    SpeechErrorKind.resultTimeout ||
    SpeechErrorKind.network ||
    SpeechErrorKind.offline ||
    SpeechErrorKind.audioCapture => true,
    _ => false,
  };

  /// A session latch set for this kind is cleared when the microphone permission is seen granted
  /// again ([other] is the latch of an older build, whose reason is not known).
  bool get clearsOnGrantedPermission =>
      this == SpeechErrorKind.permissionDenied || this == SpeechErrorKind.other;
}

/// The kind of a Web Speech error name, as far as the name alone tells. "aborted" reads as
/// [SpeechErrorKind.interrupted], "audio-capture" as [SpeechErrorKind.audioCapture], and "network"
/// as [SpeechErrorKind.offline] only when [online] is false.
SpeechErrorKind classifySpeechError(String? error, {bool? online}) {
  final e = error?.trim().toLowerCase() ?? '';
  return switch (e) {
    '' => SpeechErrorKind.none,
    'no-speech' || 'no_speech' => SpeechErrorKind.noSpeech,
    'aborted' => SpeechErrorKind.interrupted,
    'network' =>
      online == false ? SpeechErrorKind.offline : SpeechErrorKind.network,
    'audio-capture' => SpeechErrorKind.audioCapture,
    'not-allowed' => SpeechErrorKind.permissionDenied,
    'service-not-allowed' => SpeechErrorKind.serviceUnavailable,
    'language-not-supported' => SpeechErrorKind.languageUnsupported,
    _ => SpeechErrorKind.other,
  };
}

/// A [SpeechResult] that also says what its end means. Every field of [SpeechResult] is as before, so
/// a caller that reads only [SpeechResult.error] sees what it always saw.
class ClassifiedSpeechResult extends SpeechResult {
  ClassifiedSpeechResult({
    super.alternatives,
    super.error,
    super.msToSound,
    super.confidence,
    required this.kind,
  });

  final SpeechErrorKind kind;
}

/// The kind of [result]: its own when the platform classified it, otherwise read from its error name.
SpeechErrorKind speechErrorKindOf(SpeechResult result) =>
    result is ClassifiedSpeechResult
    ? result.kind
    : classifySpeechError(result.error);
