// plugin_errors.dart: the speech plugin's error names (speech_to_text, Android and iOS) as the
// Web Speech names juego.js knows, and what each end of a recognition means.
import type { SpeechResult } from '@coqui/contracts';

// plugin_errors.dart: webSpeechError
export function webSpeechError(pluginError: string): string {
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
  return pluginError === '' ? 'error' : pluginError;
}

/**
 * What a recognition's end means. The error names on the wire (`SpeechResult.error`) stay the Web
 * Speech ones every caller already reads; the kind tells apart what those names merge.
 */
export const SPEECH_ERROR_KINDS = [
  /** It ended with no error (alternatives or none). */
  'none',
  /** "no-speech": nothing usable was heard. A miss, never the device's fault. */
  'noSpeech',
  /** "aborted" from the turn's own cancel: the learner or the app walked away. */
  'cancelled',
  /** "aborted" from the recogniser (busy, another session took the microphone, the OS). */
  'interrupted',
  /** "audio-capture" from the turn's watchdog: the microphone never started capturing. */
  'captureTimeout',
  /** "aborted" from the turn's limit: stopped, the recogniser never ended and was aborted. */
  'resultTimeout',
  /** "network" while the device is online: the recognition service failed this once. */
  'network',
  /** "network" while the device is offline. */
  'offline',
  /** "audio-capture" from the recogniser: the microphone failed for this turn. */
  'audioCapture',
  /** "not-allowed": the microphone or speech permission was refused. */
  'permissionDenied',
  /** "service-not-allowed": the recognition service is disabled or missing here. */
  'serviceUnavailable',
  /** "language-not-supported": the recogniser cannot hear this language. */
  'languageUnsupported',
  /** Any other error name. */
  'other',
] as const;

export type SpeechErrorKind = (typeof SPEECH_ERROR_KINDS)[number];

// plugin_errors.dart: disablesSession. Speaking cannot work here: no more turns this session
// until a re-probe clears it.
export function disablesSession(kind: SpeechErrorKind): boolean {
  return (
    kind === 'permissionDenied' || kind === 'serviceUnavailable' || kind === 'languageUnsupported'
  );
}

// plugin_errors.dart: retryable. A failure of this one turn that a new turn may get past.
export function retryable(kind: SpeechErrorKind): boolean {
  return (
    kind === 'interrupted' ||
    kind === 'captureTimeout' ||
    kind === 'resultTimeout' ||
    kind === 'network' ||
    kind === 'offline' ||
    kind === 'audioCapture'
  );
}

// plugin_errors.dart: clearsOnGrantedPermission (`other` is the latch of an older build).
export function clearsOnGrantedPermission(kind: SpeechErrorKind): boolean {
  return kind === 'permissionDenied' || kind === 'other';
}

// plugin_errors.dart: classifySpeechError
export function classifySpeechError(
  error: string | null,
  online: boolean | null = null,
): SpeechErrorKind {
  switch (error?.trim().toLowerCase() ?? '') {
    case '':
      return 'none';
    case 'no-speech':
    case 'no_speech':
      return 'noSpeech';
    case 'aborted':
      return 'interrupted';
    case 'network':
      return online === false ? 'offline' : 'network';
    case 'audio-capture':
      return 'audioCapture';
    case 'not-allowed':
      return 'permissionDenied';
    case 'service-not-allowed':
      return 'serviceUnavailable';
    case 'language-not-supported':
      return 'languageUnsupported';
    default:
      return 'other';
  }
}

// plugin_errors.dart: ClassifiedSpeechResult
/** A SpeechResult that also says what its end means. */
export interface ClassifiedSpeechResult extends SpeechResult {
  readonly kind: SpeechErrorKind;
}

// plugin_errors.dart: speechErrorKindOf
export function speechErrorKindOf(result: SpeechResult): SpeechErrorKind {
  return 'kind' in result
    ? (result as ClassifiedSpeechResult).kind
    : classifySpeechError(result.error);
}
