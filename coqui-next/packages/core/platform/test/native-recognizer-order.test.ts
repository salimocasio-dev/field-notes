// phone_speech_test.dart: session ordering (the tagged orders, then error before terminal), end of
// speech, ownership, old turns, fallback codes and the timing through the phone adapter.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { PhoneSpeech, type PhoneSpeechOptions } from '../src/audio/native-recognizer';
import { speechErrorKindOf } from '../src/index';
import { drive, FakeSpeechPlugin, type ListenCall } from './audio-fakes';
import { pluginError } from './fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

/** The fake, also writing each call with the fake clock's time and its session id. */
class LoggedPlugin extends FakeSpeechPlugin {
  readonly log: string[] = [];
  holdListen: Promise<void> | null = null;
  holdInitialize: Promise<void> | null = null;
  private readonly start = Date.now();

  private write(what: string, id: number | undefined): void {
    this.log.push(`${String(Date.now() - this.start)}:${what}:${String(id ?? '-')}`);
  }

  override async initialize(): Promise<{ available: boolean }> {
    const answer = super.initialize();
    await this.holdInitialize;
    return answer;
  }

  override async listen(call: ListenCall): Promise<void> {
    this.write('listen', call.sessionId);
    const held = this.holdListen;
    await super.listen(call);
    await held;
  }

  override stop(options?: { sessionId?: number }): Promise<void> {
    this.write('stop', options?.sessionId);
    return super.stop(options);
  }

  override cancel(options?: { sessionId?: number }): Promise<void> {
    this.write('cancel', options?.sessionId);
    return super.cancel();
  }
}

const pump = () => vi.advanceTimersByTimeAsync(0);

function setup(overrides: Partial<PhoneSpeechOptions> = {}) {
  const n = new LoggedPlugin();
  n.auto = false;
  const phone = new PhoneSpeech({ plugin: n, nowMs: () => Date.now(), ...overrides });
  const listener = phone.listener();
  const listen = () => listener.listen({ locale: 'es-US', limitMs: 6000 });
  const last = (): number => n.listens.at(-1)?.sessionId ?? -1;
  const onDevice = () => n.listens.map((l) => l.onDevice);
  return { n, phone, listener, listen, last, onDevice };
}

/** One recogniser with every callback written into `ev`. */
function rec(phone: PhoneSpeech) {
  const r = phone.recognizer();
  const ev: string[] = [];
  r.lang = 'es-US';
  r.onaudiostart = () => ev.push('audiostart');
  r.onattemptstart = () => ev.push('attemptstart');
  r.onspeechend = () => ev.push('speechend');
  r.onaudioend = () => ev.push('audioend');
  r.onresult = (a) => ev.push(`result:${a.join('|')}`);
  r.onerror = (e) => ev.push(`error:${String(e)}`);
  r.onend = () => ev.push('end');
  return { r, ev };
}

async function started(h: ReturnType<typeof setup>) {
  const one = rec(h.phone);
  one.r.start();
  await pump();
  return { ...one, id: h.last() };
}

describe('session ordering', () => {
  it('(a) a late terminal of A after the retry started is dropped', async () => {
    const h = setup();
    const { ev, id: a } = await started(h);
    h.n.outcome(a, 'error_assets_not_installed');
    await pump();
    expect(h.onDevice()).toEqual([true, false]);
    const b = h.last();
    h.n.outcome(a);
    h.n.status(a, 'notListening');
    expect(ev).toEqual(['attemptstart']);
    h.n.status(b, 'listening');
    h.n.status(b, 'notListening');
    h.n.result(b, ['hola']);
    h.n.outcome(b);
    expect(ev).toEqual(['attemptstart', 'audiostart', 'speechend', 'audioend', 'result:hola', 'end']);
  });

  it('(b) listening, notListening and done: audio start once, end once', async () => {
    const h = setup();
    const { ev, id } = await started(h);
    h.n.status(id, 'listening');
    h.n.status(id, 'listening');
    h.n.status(id, 'notListening');
    h.n.status(id, 'done');
    h.n.status(id, 'done');
    h.n.outcome(id);
    expect(ev).toEqual(['audiostart', 'speechend', 'audioend', 'end']);
  });

  it("(c) A's listen answering late cancels only A, by its id, and B keeps working", async () => {
    const h = setup();
    let release: () => void = () => undefined;
    h.n.holdListen = new Promise((resolve) => {
      release = resolve;
    });
    const first = await started(h);
    first.r.abort();
    h.n.holdListen = null;
    const second = await started(h);
    h.n.status(second.id, 'listening');
    const before = h.n.log.length;
    release();
    await pump();
    expect(h.n.log.slice(before)).toEqual([`0:cancel:${String(first.id)}`]);
    h.n.status(second.id, 'notListening');
    h.n.outcome(second.id);
    expect(second.ev).toEqual(['audiostart', 'speechend', 'audioend', 'end']);
    expect(first.ev.filter((e) => e === 'end')).toHaveLength(1);
  });

  it("(d) A's late events after B listens are dropped; B delivers its own", async () => {
    const h = setup();
    const { ev, id: a } = await started(h);
    h.n.outcome(a, 'error_assets_not_installed');
    await pump();
    const b = h.last();
    h.n.status(b, 'listening');
    h.n.status(a, 'notListening');
    h.n.outcome(a);
    h.n.outcome(a, 'error_network');
    h.n.result(a, ['de A']);
    expect(ev).toEqual(['attemptstart', 'audiostart']);
    h.n.result(b, ['de B']);
    h.n.status(b, 'notListening');
    h.n.outcome(b);
    expect(ev).toEqual(['attemptstart', 'audiostart', 'result:de B', 'speechend', 'audioend', 'end']);
  });

  it('(e) a retryable error after the terminal is dropped: no retry, no second end', async () => {
    const h = setup();
    const { ev, id: a } = await started(h);
    h.n.status(a, 'listening');
    h.n.outcome(a);
    h.n.outcome(a, 'error_assets_not_installed');
    const next = await started(h);
    h.n.status(next.id, 'listening');
    h.n.outcome(a, 'error_permission');
    await pump();
    expect(h.n.listens).toHaveLength(2);
    expect([ev, next.ev]).toEqual([['audiostart', 'end'], ['audiostart']]);
  });

  it('(e) a terminal before any listening is left alone; its retryable error then retries', async () => {
    const h = setup();
    const { ev, id: a } = await started(h);
    h.n.outcome(a);
    await pump();
    expect(ev).toEqual([]);
    h.n.outcome(a, 'error_assets_not_installed');
    await pump();
    expect(h.onDevice()).toEqual([true, false]);
    const b = h.last();
    h.n.status(b, 'listening');
    h.n.status(b, 'notListening');
    h.n.outcome(b);
    expect(ev).toEqual(['attemptstart', 'audiostart', 'speechend', 'audioend', 'end']);
  });

  it('(f, h) one fallback; then nothing of A counts', async () => {
    const h = setup();
    const { ev, id: a } = await started(h);
    h.n.status(a, 'listening');
    h.n.outcome(a, 'error_assets_not_installed');
    await pump();
    const b = h.last();
    h.n.outcome(a, 'error_network');
    h.n.outcome(a, 'error_permission');
    h.n.outcome(a);
    expect(ev).toEqual(['audiostart', 'attemptstart']);
    h.n.status(b, 'listening');
    h.n.outcome(b);
    expect(ev).toEqual(['audiostart', 'attemptstart', 'audiostart', 'end']);
    expect(h.n.listens).toHaveLength(2);
  });

  it.each([
    ['error_permission', 'not-allowed'],
    ['error_speech_recognizer_request_not_authorized', 'not-allowed'],
    ['error_no_match', 'no-speech'],
  ])('(g) listening, then %s: ends once with %s, no retry', async (code, name) => {
    const h = setup();
    const { ev, id } = await started(h);
    h.n.status(id, 'listening');
    h.n.outcome(id, code);
    await pump();
    expect(h.n.listens).toHaveLength(1);
    expect(ev).toEqual(['audiostart', `error:${name}`, 'end']);
  });
});

describe('end of speech', () => {
  it("a failed session sends none; the fallback's own end completes speechEnd", async () => {
    const h = setup();
    const turn = h.listen();
    let ended = false;
    void turn.speechEnd.then(() => (ended = true));
    await pump();
    h.n.status(h.last(), 'listening');
    h.n.outcome(h.last(), 'error_assets_not_installed');
    await pump();
    h.n.status(h.last(), 'listening');
    await pump();
    expect(ended).toBe(false);
    h.n.status(h.last(), 'notListening');
    await pump();
    expect(ended).toBe(true);
    h.n.outcome(h.last());
  });

  it('no fallback after the limit stopped the turn: no-speech, and the next skips on-device', async () => {
    const h = setup();
    const turn = h.listen();
    await pump();
    const a = h.last();
    h.n.status(a, 'listening');
    await vi.advanceTimersByTimeAsync(6000);
    expect(h.n.log.at(-1)).toBe(`6000:stop:${String(a)}`);
    h.n.outcome(a, 'error_assets_not_installed');
    expect((await turn.result).error).toBe('no-speech');
    expect(h.n.listens).toHaveLength(1);
    expect(await h.listener.available()).toBe(true);
    const next = h.listen();
    await pump();
    expect(h.onDevice()).toEqual([true, false]);
    next.cancel();
  });
});

describe('ownership and old turns', () => {
  it('B cancelled before any yield: both aborted, the native session released', async () => {
    const h = setup();
    const a = h.listen();
    await pump();
    h.n.status(h.last(), 'listening');
    const before = h.n.log.length;
    const b = h.listen();
    b.cancel();
    await pump();
    expect([(await a.result).error, (await b.result).error]).toEqual(['aborted', 'aborted']);
    const since = h.n.log.slice(before);
    expect(since.length).toBeGreaterThan(0);
    expect(since.every((line) => line.endsWith(':cancel:-'))).toBe(true);
    await vi.advanceTimersByTimeAsync(20_000);
    expect(h.n.listens).toHaveLength(1);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('B shares the initialize that is in flight; only B listens', async () => {
    const h = setup();
    let release: () => void = () => undefined;
    h.n.holdInitialize = new Promise((resolve) => {
      release = resolve;
    });
    const a = h.listen();
    const b = h.listen();
    await pump();
    expect((await a.result).error).toBe('aborted');
    release();
    await pump();
    expect(h.n.calls.filter((c) => c === 'initialize')).toHaveLength(1);
    expect(h.n.listens).toHaveLength(1);
    const id = h.last();
    h.n.status(id, 'listening');
    h.n.result(id, ['de B']);
    h.n.outcome(id);
    expect((await b.result).alternatives).toEqual(['de B']);
  });

  it('a failed initialize is not remembered: the next turn asks again', async () => {
    const h = setup();
    h.n.permissions.refuse = true;
    expect((await drive(h.listen().result)).error).not.toBeNull();
    h.n.permissions.refuse = false;
    const turn = h.listen();
    await pump();
    h.n.status(h.last(), 'listening');
    h.n.result(h.last(), ['hola']);
    h.n.outcome(h.last());
    expect((await turn.result).alternatives).toEqual(['hola']);
    expect(h.n.calls.filter((c) => c === 'initialize')).toHaveLength(2);
  });

  it('cancelling an old turn leaves the live one alone', async () => {
    const h = setup();
    const a = h.listen();
    await pump();
    const b = h.listen();
    await pump();
    a.cancel();
    await pump();
    expect((await a.result).error).toBe('aborted');
    h.n.status(h.last(), 'listening');
    h.n.result(h.last(), ['de B']);
    h.n.outcome(h.last());
    expect(await b.result).toMatchObject({ alternatives: ['de B'], error: null });
  });
});

describe('fallback codes', () => {
  it.each(['error_assets_not_installed', 'error_listen_failed'])(
    'an on-device listen failing with %s falls back and stays available',
    async (code) => {
      const h = setup();
      h.n.listenError = (call) => (call.onDevice ? pluginError(code) : null);
      h.listen();
      await pump();
      expect(h.onDevice()).toEqual([true, false]);
      expect(await h.listener.available()).toBe(true);
    },
  );

  it.each([
    ['error_listen_failed', 'service-not-allowed', [true, false]],
    ['error_language_not_supported', 'language-not-supported', [true, false]],
    ['error_permission', 'not-allowed', [true]],
  ])('listen always failing with %s ends %s and is unavailable', async (code, name, calls) => {
    const h = setup();
    h.n.listenError = () => pluginError(code);
    const result = await drive(h.listen().result);
    expect(result.error).toBe(name);
    expect(h.onDevice()).toEqual(calls);
    h.n.permissions.granted = code !== 'error_permission';
    expect(await h.listener.available()).toBe(false);
  });

  it('no recogniser although permitted is service-not-allowed', async () => {
    const h = setup();
    h.n.permissions.granted = true;
    h.n.initialize = () => Promise.resolve({ available: false });
    expect((await drive(h.listen().result)).error).toBe('service-not-allowed');
    expect(h.n.listens).toEqual([]);
  });

  it('a permission latch clears once the permission is granted again', async () => {
    const h = setup();
    h.n.listenError = () => pluginError('error_permission');
    const result = await drive(h.listen().result);
    expect(speechErrorKindOf(result)).toBe('permissionDenied');
    h.n.permissions.granted = false;
    expect(await h.listener.available()).toBe(false);
    h.n.permissions.granted = true;
    expect(await h.listener.available()).toBe(true);
  });

  it.each([0, -0.5, Number.NaN, Number.POSITIVE_INFINITY])(
    'a confidence of %s is none; above 1 is 1; no rating is none',
    async (raw) => {
      const h = setup();
      const heard = async (confidence: number) => {
        const turn = h.listen();
        await pump();
        h.n.status(h.last(), 'listening');
        h.n.result(h.last(), ['3'], confidence);
        h.n.outcome(h.last());
        return (await turn.result).confidence;
      };
      expect(await heard(raw)).toBeNull();
      expect(await heard(1.35)).toBe(1);
    },
  );
});

describe('timing through the phone adapter', () => {
  const retried = async () => {
    const h = setup();
    const turn = h.listen();
    let done = false;
    void turn.result.then(() => (done = true));
    await pump();
    await vi.advanceTimersByTimeAsync(2000);
    h.n.outcome(h.last(), 'error_assets_not_installed');
    await pump();
    return { h, turn, done: () => done, b: h.last(), before: h.n.log.length };
  };

  it('a late "listening" of the retry: stop 6 s after it, abort 2.5 s later', async () => {
    const { h, turn, done, b, before } = await retried();
    await vi.advanceTimersByTimeAsync(6000);
    h.n.status(b, 'listening');
    await vi.advanceTimersByTimeAsync(5999);
    expect(h.n.log.slice(before)).toEqual([]);
    await vi.advanceTimersByTimeAsync(1);
    expect(h.n.log.slice(before)).toEqual([`14000:stop:${String(b)}`]);
    await vi.advanceTimersByTimeAsync(2499);
    expect(done()).toBe(false);
    await vi.advanceTimersByTimeAsync(1);
    expect(h.n.log.slice(before)).toEqual([`14000:stop:${String(b)}`, '16500:cancel:-']);
    expect((await turn.result).error).toBe('aborted');
  });

  it('a silent retry ends by its own 12 s watchdog, the mic still available', async () => {
    const { h, turn, done } = await retried();
    await vi.advanceTimersByTimeAsync(11_999);
    expect(done()).toBe(false);
    await vi.advanceTimersByTimeAsync(1);
    const result = await turn.result;
    expect([result.error, speechErrorKindOf(result)]).toEqual(['audio-capture', 'captureTimeout']);
    expect(await h.listener.available()).toBe(true);
    expect(h.n.log.filter((line) => line.includes(':stop:'))).toEqual([]);
  });
});
