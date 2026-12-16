// phone_speech_test.dart: on-device preference and fallback, session ordering, error names.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { PhoneSpeech, type PhoneSpeechOptions } from '../src/audio/native-recognizer';
import { speechErrorKindOf } from '../src/index';
import { drive, FakeSpeechPlugin } from './audio-fakes';
import { pluginError } from './fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

function setup(overrides: Partial<PhoneSpeechOptions> = {}) {
  const plugin = new FakeSpeechPlugin();
  plugin.auto = false;
  const onStale = vi.fn();
  const speech = new PhoneSpeech({ plugin, onStale, nowMs: () => Date.now(), ...overrides });
  const listener = speech.listener();
  const listen = () => listener.listen({ locale: 'es-PR', limitMs: 6000 });
  const settle = () => vi.advanceTimersByTimeAsync(1);
  return { plugin, speech, listener, listen, settle, onStale };
}

const id = (plugin: FakeSpeechPlugin): number => plugin.listens.at(-1)?.sessionId ?? -1;

describe('a turn', () => {
  it('listens on device, carrying only the session, locale and onDevice', async () => {
    const { plugin, listen, settle } = setup();
    const turn = listen();
    await settle();
    expect(plugin.listens).toEqual([{ sessionId: id(plugin), localeId: 'es-PR', onDevice: true }]);
    const s = id(plugin);
    plugin.status(s, 'listening');
    plugin.status(s, 'listening');
    plugin.status(s, 'notListening');
    plugin.result(s, ['hola', 'ola'], -1);
    plugin.outcome(s);
    expect(await turn.result).toMatchObject({
      alternatives: ['hola', 'ola'],
      confidence: null,
      error: null,
    });
  });

  it('stops at the limit counted from "listening"', async () => {
    const { plugin, listen, settle } = setup();
    const turn = listen();
    await settle();
    plugin.auto = true;
    plugin.status(id(plugin), 'listening');
    const result = await drive(turn.result);
    expect(plugin.calls).toContain('stop');
    expect(result.error).toBe('no-speech');
  });

  it('drops events of a session that is over, and counts them', async () => {
    const { plugin, listen, settle, onStale } = setup();
    const first = listen();
    await settle();
    const a = id(plugin);
    first.cancel();
    const second = listen();
    await settle();
    const b = id(plugin);
    plugin.status(a, 'listening');
    plugin.result(a, ['de A']);
    plugin.outcome(a, 'error_network');
    plugin.status(b, 'listening');
    plugin.result(b, ['de B']);
    plugin.outcome(b);
    expect((await second.result).alternatives).toEqual(['de B']);
    expect(onStale).toHaveBeenCalledTimes(3);
  });

  it('a newer turn supersedes the live one, which ends "aborted"', async () => {
    const { plugin, listen, settle } = setup();
    const first = listen();
    await settle();
    listen();
    expect((await first.result).error).toBe('aborted');
    await settle();
    expect(plugin.listens).toHaveLength(2);
  });
});

describe('on-device fallback', () => {
  it('a refused listen is retried once without on-device, and remembered', async () => {
    const { plugin, listen, settle } = setup();
    plugin.listenError = (call) =>
      call.onDevice ? pluginError('error_language_unavailable') : null;
    listen();
    await settle();
    expect(plugin.listens.map((l) => l.onDevice)).toEqual([true, false]);
    listen();
    await settle();
    expect(plugin.listens.at(-1)?.onDevice).toBe(false);
  });

  it('an on-device outcome error retries; the retry failing ends the turn', async () => {
    const { plugin, listen, settle, listener } = setup();
    const turn = listen();
    await settle();
    plugin.outcome(id(plugin), 'error_assets_not_installed');
    await settle();
    expect(plugin.listens.map((l) => l.onDevice)).toEqual([true, false]);
    plugin.status(id(plugin), 'listening');
    plugin.outcome(id(plugin), 'error_language_not_supported');
    expect((await turn.result).error).toBe('language-not-supported');
    expect(await listener.available()).toBe(false);
  });

  it('no retry once the audio is over: "no-speech"', async () => {
    const { plugin, listen, settle } = setup();
    const turn = listen();
    await settle();
    plugin.status(id(plugin), 'listening');
    plugin.status(id(plugin), 'notListening');
    plugin.outcome(id(plugin), 'error_assets_not_installed');
    expect((await turn.result).error).toBe('no-speech');
    expect(plugin.listens).toHaveLength(1);
  });

  it.each([
    ['error_busy', 'aborted'],
    ['UNIMPLEMENTED', 'service-not-allowed'],
  ])('a listen failing with %s ends "%s"', async (code, error) => {
    const { plugin, listen } = setup({ onDeviceSupported: () => Promise.resolve(false) });
    plugin.listenError = () => pluginError(code);
    expect((await drive(listen().result)).error).toBe(error);
  });
});

describe('permissions and availability', () => {
  it('asks once, telling the owner; a refusal is not-allowed', async () => {
    const asked = vi.fn();
    const { plugin, listen, listener } = setup({ onPermissionRequest: asked });
    plugin.permissions.refuse = true;
    const result = await drive(listen().result);
    expect([result.error, speechErrorKindOf(result)]).toEqual([
      'not-allowed',
      'permissionDenied',
    ]);
    expect(asked).toHaveBeenCalledOnce();
    expect(await listener.available()).toBe(false);
  });

  it('before it was ever asked, the mic is not denied', async () => {
    const { speech, plugin } = setup();
    expect(await speech.micDenied()).toBe(false);
    plugin.permissions.granted = true;
    expect(await speech.micDenied()).toBe(false);
    expect(await speech.micGranted()).toBe(true);
    expect(plugin.calls.filter((c) => c === 'initialize')).toHaveLength(1);
    expect(plugin.events.count('outcome')).toBe(1);
  });

  it('online needs no lookup by default; a probe is asked only without on-device', async () => {
    expect(await setup().speech.online()).toBe(true);
    const probe = vi.fn(() => Promise.resolve(false));
    expect(await setup({ onlineProbe: probe }).speech.online()).toBe(true);
    expect(probe).not.toHaveBeenCalled();
    const off = setup({ onlineProbe: probe, onDeviceSupported: () => Promise.resolve(false) });
    expect(await off.speech.online()).toBe(false);
  });
});
