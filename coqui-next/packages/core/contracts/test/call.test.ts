// Port of call_contracts_test.dart and call_token_test.dart.
import { describe, expect, test } from 'vitest';
import {
  CALL_START_FAILURES,
  CallStartError,
  UNAVAILABLE_CALL_SESSION,
  makeConversationCallToken,
  makeSignedUrlCallToken,
  type CallBrief,
  type CallEvent,
  type CallStartFailure,
} from '../src/index';

const brief: CallBrief = {
  id: 'casa',
  placeId: 'casa',
  title: 'La casa',
  jobEn: 'Say hello',
  minutes: 3,
  job: 'Saluda',
  opening: 'Hola',
  photo: null,
  isMain: true,
  agentId: 'agent_x',
};

describe('CallStartFailure', () => {
  test('are the Dart enum names in order', () => {
    expect(CALL_START_FAILURES).toEqual([
      'microphone',
      'library',
      'failed',
      'unavailable',
      'dailyLimit',
      'authRequired',
      'serviceBusy',
    ]);
  });
});

describe('CallStartError', () => {
  const names: Record<CallStartFailure, string> = {
    microphone: 'NotAllowedError',
    library: 'LibraryError',
    failed: 'Error',
    unavailable: 'NotAvailable',
    dailyLimit: 'DailyLimitError',
    authRequired: 'AuthRequiredError',
    serviceBusy: 'ServiceBusyError',
  };

  test.each(CALL_START_FAILURES)('%s has its default name and prints as "name: message"', (kind) => {
    const error = new CallStartError(kind, 'no luck');
    expect(error).toBeInstanceOf(Error);
    expect(error.kind).toBe(kind);
    expect(error.name).toBe(names[kind]);
    expect(error.message).toBe('no luck');
    expect(String(error)).toBe(`${names[kind]}: no luck`);
  });

  test('keeps the client\'s own name, even an empty one, as Dart does', () => {
    expect(new CallStartError('microphone', 'denied', 'PermissionDeniedError').name).toBe(
      'PermissionDeniedError',
    );
    expect(String(new CallStartError('failed', 'x', 'NotFoundError'))).toBe('NotFoundError: x');
    expect(new CallStartError('failed', 'x', '').name).toBe('');
  });
});

describe('CallToken', () => {
  test('a signed URL token is a websocket token with null meta by default', () => {
    const token = makeSignedUrlCallToken('wss://example.test/session');
    expect(token).toEqual({
      signedUrl: 'wss://example.test/session',
      conversationToken: null,
      connectionType: 'websocket',
      expiresAtMs: null,
      maxDurationSeconds: null,
      dailyLimit: null,
      remainingToday: null,
    });
    expect(Object.isFrozen(token)).toBe(true);
  });

  test('a conversation token is a webrtc token and keeps the server\'s meta', () => {
    const token = makeConversationCallToken('conv_123', {
      expiresAtMs: 1_800_000_000_000,
      maxDurationSeconds: 300,
      dailyLimit: 5,
      remainingToday: 2,
    });
    expect(token).toEqual({
      signedUrl: null,
      conversationToken: 'conv_123',
      connectionType: 'webrtc',
      expiresAtMs: 1_800_000_000_000,
      maxDurationSeconds: 300,
      dailyLimit: 5,
      remainingToday: 2,
    });
  });

  test('a conversation token may name another connection type', () => {
    expect(makeConversationCallToken('c', { connectionType: 'websocket' }).connectionType).toBe(
      'websocket',
    );
  });

  test('refuses an empty or blank value', () => {
    expect(() => makeSignedUrlCallToken('')).toThrow(TypeError);
    expect(() => makeSignedUrlCallToken('   ')).toThrow(/signedUrl/);
    expect(() => makeConversationCallToken('')).toThrow(TypeError);
    expect(() => makeConversationCallToken(' \t')).toThrow(/conversationToken/);
  });

  test('refuses an empty connection type', () => {
    expect(() => makeConversationCallToken('c', { connectionType: ' ' })).toThrow(/connectionType/);
    expect(() => makeSignedUrlCallToken('wss://x', { connectionType: '' })).toThrow(/connectionType/);
  });

  test('a signed URL requires the websocket connection type', () => {
    expect(() => makeSignedUrlCallToken('wss://x', { connectionType: 'webrtc' })).toThrow(
      /requires connectionType "websocket"/,
    );
    expect(makeSignedUrlCallToken('wss://x', { connectionType: 'websocket' }).connectionType).toBe(
      'websocket',
    );
  });
});

describe('CallEvent', () => {
  test('is a union the type field tells apart', () => {
    const events: CallEvent[] = [
      { type: 'connected' },
      { type: 'agentLine', text: 'Hola' },
      { type: 'heard', text: 'hola' },
      { type: 'mode', mode: 'speaking' },
      { type: 'tool', name: 'show_picture', args: { picture: 'casa' } },
      { type: 'callError', message: 'x' },
      { type: 'ended', reason: 'user' },
    ];
    expect(events.map((event) => event.type)).toEqual([
      'connected',
      'agentLine',
      'heard',
      'mode',
      'tool',
      'callError',
      'ended',
    ]);
  });
});

describe('UNAVAILABLE_CALL_SESSION', () => {
  test('is frozen, unavailable, quiet and rejects start with an unavailable CallStartError', async () => {
    expect(Object.isFrozen(UNAVAILABLE_CALL_SESSION)).toBe(true);
    expect(UNAVAILABLE_CALL_SESSION.available).toBe(false);
    await expect(UNAVAILABLE_CALL_SESSION.start(brief, {})).rejects.toMatchObject({
      kind: 'unavailable',
      name: 'NotAvailable',
    });
    await expect(UNAVAILABLE_CALL_SESSION.start(brief, {})).rejects.toBeInstanceOf(CallStartError);
    const stop = UNAVAILABLE_CALL_SESSION.events.subscribe(() => undefined);
    expect(() => {
      stop();
      UNAVAILABLE_CALL_SESSION.send('hola');
      UNAVAILABLE_CALL_SESSION.setVolume(1);
    }).not.toThrow();
    expect(UNAVAILABLE_CALL_SESSION.inputVolume()).toBe(0);
    expect(UNAVAILABLE_CALL_SESSION.outputVolume()).toBe(0);
    await expect(UNAVAILABLE_CALL_SESSION.end()).resolves.toBeUndefined();
  });
});
