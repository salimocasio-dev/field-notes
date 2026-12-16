// plugin_errors.dart: the names and the kinds.
import { describe, expect, it } from 'vitest';
import {
  classifySpeechError,
  clearsOnGrantedPermission,
  disablesSession,
  retryable,
  SPEECH_ERROR_KINDS,
  speechErrorKindOf,
  webSpeechError,
} from '../src/index';

describe('plugin errors as the web names', () => {
  it.each([
    ['error_no_match', 'no-speech'],
    ['error_speech_timeout', 'no-speech'],
    ['error_server_disconnected', 'network'],
    ['error_audio_error', 'audio-capture'],
    ['error_speech_recognizer_request_not_authorized', 'not-allowed'],
    ['error_assets_not_installed', 'language-not-supported'],
    ['error_listen_failed', 'service-not-allowed'],
    ['error_busy', 'aborted'],
    ['error_unknown (99)', 'error_unknown (99)'],
    ['', 'error'],
  ])('%s is %s', (from, to) => {
    expect(webSpeechError(from)).toBe(to);
  });

  it('classifies the Web Speech names', () => {
    expect(classifySpeechError(null)).toBe('none');
    expect(classifySpeechError(' No_Speech ')).toBe('noSpeech');
    expect(classifySpeechError('aborted')).toBe('interrupted');
    expect(classifySpeechError('network')).toBe('network');
    expect(classifySpeechError('network', false)).toBe('offline');
    expect(classifySpeechError('bad-grammar')).toBe('other');
  });

  it('keeps the rules of each kind', () => {
    expect(SPEECH_ERROR_KINDS.filter(disablesSession)).toEqual([
      'permissionDenied',
      'serviceUnavailable',
      'languageUnsupported',
    ]);
    expect(SPEECH_ERROR_KINDS.filter(retryable)).toEqual([
      'interrupted',
      'captureTimeout',
      'resultTimeout',
      'network',
      'offline',
      'audioCapture',
    ]);
    expect(SPEECH_ERROR_KINDS.filter(clearsOnGrantedPermission)).toEqual([
      'permissionDenied',
      'other',
    ]);
  });

  it('reads the kind of an unclassified result from its name', () => {
    const result = { alternatives: [], error: 'not-allowed', msToSound: null, confidence: null };
    expect(speechErrorKindOf(result)).toBe('permissionDenied');
  });
});
