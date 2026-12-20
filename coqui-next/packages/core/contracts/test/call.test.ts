// Port of call_contracts_test.dart and call_token_test.dart.
import { describe, expect, test, vi } from 'vitest';
import {
  CALL_CLEAR_PICTURE_TOOL,
  CALL_CONTROLS,
  CALL_SHOW_PICTURE_TOOL,
  CALL_START_FAILURES,
  CallStartError,
  UNAVAILABLE_CALL_SESSION,
  supportsCallControls,
  makeCallBrief,
  makeConversationCallToken,
  makeSignedUrlCallToken,
  type CallBrief,
  type CallControl,
  type CallEvent,
  type CallSession,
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

describe('UNAVAILABLE_CALL_SESSION controls and Town briefs', () => {
  const townMeta = {
    callId: 'call_a1_1',
    stage: 'a1_1',
    keyWords: ['phrase_hello', 'item_mom', 'adv_well'],
    words: [
      'phrase_hello',
      'item_mom',
      'adv_well',
      'item_grandparent',
      'item_sister',
      'item_family',
      'item_house',
      'adv_here',
      'phrase_how_are_you',
      'phrase_see_you_tomorrow',
    ],
    catalogVersion: 'es-town-calls-1',
  };

  test('is unavailable, quiet and frozen', async () => {
    const legacy = makeCallBrief({ placeId: 'casa', minutes: 3, job: 'Saluda', opening: 'Hola' });
    const town = makeCallBrief({
      placeId: 'family_house',
      minutes: 5,
      job: 'Tell Juan',
      opening: 'Hola',
      town: townMeta,
    });
    expect(UNAVAILABLE_CALL_SESSION.available).toBe(false);
    for (const b of [legacy, town]) {
      const error: unknown = await UNAVAILABLE_CALL_SESSION.start(b, {}).catch((e: unknown) => e);
      expect(error).toBeInstanceOf(CallStartError);
      expect((error as CallStartError).kind).toBe('unavailable');
      expect(String(error)).toBe('NotAvailable: Calls are off on this build.');
    }
    const listener = vi.fn();
    const stop = UNAVAILABLE_CALL_SESSION.events.subscribe(listener);
    expect(typeof stop).toBe('function');
    const unsubscribe: () => unknown = stop;
    expect(unsubscribe()).toBeUndefined();
    expect(listener).not.toHaveBeenCalled();
    const send: (text: string) => unknown = UNAVAILABLE_CALL_SESSION.send.bind(UNAVAILABLE_CALL_SESSION);
    const setVolume: (volume: number) => unknown = UNAVAILABLE_CALL_SESSION.setVolume.bind(UNAVAILABLE_CALL_SESSION);
    const sendControl: (control: CallControl) => unknown = UNAVAILABLE_CALL_SESSION.sendControl.bind(UNAVAILABLE_CALL_SESSION);
    expect(send('x')).toBeUndefined();
    expect(setVolume(0.5)).toBeUndefined();
    expect(sendControl('help')).toBeUndefined();
    expect(sendControl('finish')).toBeUndefined();
    expect(UNAVAILABLE_CALL_SESSION.inputVolume()).toBe(0);
    expect(UNAVAILABLE_CALL_SESSION.outputVolume()).toBe(0);
    await expect(UNAVAILABLE_CALL_SESSION.end()).resolves.toBeUndefined();
    expect(Object.isFrozen(UNAVAILABLE_CALL_SESSION)).toBe(true);
  });

  test('supportsCallControls tells sessions with sendControl from plain ones', () => {
    expect(supportsCallControls(UNAVAILABLE_CALL_SESSION)).toBe(true);
    const plain: CallSession = {
      available: true,
      start: () => Promise.resolve(),
      events: { subscribe: () => () => undefined },
      send: () => undefined,
      setVolume: () => undefined,
      inputVolume: () => 0,
      outputVolume: () => 0,
      end: () => Promise.resolve(),
    };
    expect(supportsCallControls(plain)).toBe(false);
  });
});

describe('call controls and tools', () => {
  test('constants', () => {
    expect(CALL_CONTROLS).toEqual(['help', 'finish']);
    expect(CALL_SHOW_PICTURE_TOOL).toBe('show_picture');
    expect(CALL_CLEAR_PICTURE_TOOL).toBe('clear_picture');
  });

  test('CallEvent takes legacy and turn-aware events', () => {
    const events: CallEvent[] = [
      { type: 'agentLine', text: 'Hola' },
      { type: 'heard', text: 'mamá' },
      { type: 'tool', name: 'show_picture', args: {} },
      { type: 'agentLine', text: 'Hola', turnId: 1, revision: 0 },
      { type: 'heard', text: 'mamá', turnId: 1, final: true },
      { type: 'tool', name: CALL_SHOW_PICTURE_TOOL, args: { picture: 'item_mom' }, turnId: 2, revision: 1 },
    ];
    expect(events.map((e) => e.type)).toEqual(['agentLine', 'heard', 'tool', 'agentLine', 'heard', 'tool']);
  });
});
