// speech_test.dart: the turn's settings, results, limit, watchdog, cancel, availability.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  MemorySpeechLatch,
  RecognizerSpeechListener,
  type Recognizer,
  type RecognizerSpeechListenerOptions,
} from '../src/audio/speech-listener';
import { speechErrorKindOf } from '../src/index';
import { drive } from './audio-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

class FakeRecognizer implements Recognizer {
  lang = '';
  interimResults = true;
  maxAlternatives = 0;
  continuous = true;
  onspeechstart: (() => void) | null = null;
  onspeechend: (() => void) | null = null;
  onaudioend: (() => void) | null = null;
  onaudiostart: (() => void) | null = null;
  onattemptstart: (() => void) | null = null;
  onresult: ((alternatives: readonly string[], confidence: number | null) => void) | null = null;
  onerror: ((error: string | null) => void) | null = null;
  onend: (() => void) | null = null;
  readonly calls: string[] = [];
  start(): void {
    this.calls.push('start');
  }
  stop(): void {
    this.calls.push('stop');
  }
  abort(): void {
    this.calls.push('abort');
  }
}

function setup(overrides: Partial<RecognizerSpeechListenerOptions> = {}) {
  const made: FakeRecognizer[] = [];
  const latch = new MemorySpeechLatch();
  const after = vi.fn();
  const listener = new RecognizerSpeechListener({
    makeRecognizer: () => {
      const r = new FakeRecognizer();
      made.push(r);
      return r;
    },
    online: () => Promise.resolve(true),
    micDenied: () => Promise.resolve(false),
    latch,
    afterRecognition: after,
    nowMs: () => Date.now(),
    ...overrides,
  });
  const recognizer = (): FakeRecognizer => {
    const r = made.at(-1);
    if (!r) throw new Error('none made');
    return r;
  };
  return { listener, latch, after, recognizer };
}

const options = { locale: 'es-US', limitMs: 6000 };

describe('settings and results', () => {
  it('passes the locale, no interim results, 5 alternatives, not continuous', () => {
    const { listener, recognizer } = setup();
    listener.listen(options);
    const r = recognizer();
    expect([r.lang, r.interimResults, r.maxAlternatives, r.continuous]).toEqual([
      'es-US',
      false,
      5,
      false,
    ]);
    expect(r.calls).toEqual(['start']);
  });

  it('gives the last result, the confidence and the ms to speech start', async () => {
    const { listener, recognizer, after } = setup();
    const turn = listener.listen({ ...options, maxAlternatives: 2 });
    const r = recognizer();
    await vi.advanceTimersByTimeAsync(250);
    r.onspeechstart?.();
    r.onresult?.(['x'], 0.2);
    r.onresult?.(['uno', 'dos', 'tres'], 1.5);
    r.onaudioend?.();
    await turn.speechEnd;
    r.onend?.();
    expect(await turn.result).toEqual({
      alternatives: ['uno', 'dos'],
      error: null,
      msToSound: 250,
      confidence: 1,
      kind: 'none',
    });
    expect(after).toHaveBeenCalledOnce();
    r.onresult?.(['late'], 1);
    expect((await turn.result).alternatives).toEqual(['uno', 'dos']);
  });

  it('keeps the error code; an event without one is "error"', async () => {
    const { listener, recognizer } = setup();
    const turn = listener.listen(options);
    recognizer().onerror?.(null);
    recognizer().onend?.();
    expect((await turn.result).error).toBe('error');
  });
});

describe('timers', () => {
  it('stops at the limit from audio start, aborts 2.5 s later: a result timeout', async () => {
    const { listener, recognizer } = setup();
    const turn = listener.listen(options);
    const r = recognizer();
    await vi.advanceTimersByTimeAsync(3000);
    r.onaudiostart?.();
    r.onaudiostart?.();
    await vi.advanceTimersByTimeAsync(5999);
    expect(r.calls).toEqual(['start']);
    await vi.advanceTimersByTimeAsync(1);
    expect(r.calls).toEqual(['start', 'stop']);
    await vi.advanceTimersByTimeAsync(2500);
    expect(r.calls).toEqual(['start', 'stop', 'abort']);
    const result = await turn.result;
    expect(result.error).toBe('aborted');
    expect(speechErrorKindOf(result)).toBe('resultTimeout');
  });

  it('a result already in at the grace is the result, with no error', async () => {
    const { listener, recognizer } = setup();
    const turn = listener.listen(options);
    recognizer().onaudiostart?.();
    recognizer().onresult?.(['si'], 0.5);
    await vi.advanceTimersByTimeAsync(8500);
    expect(await turn.result).toMatchObject({ alternatives: ['si'], error: null });
  });

  it('12 s without audio start: audio-capture, this turn only', async () => {
    const { listener, recognizer, latch } = setup();
    const turn = listener.listen(options);
    const result = await drive(turn.result);
    expect(result).toMatchObject({ error: 'audio-capture' });
    expect(speechErrorKindOf(result)).toBe('captureTimeout');
    expect(recognizer().calls).toEqual(['start', 'abort']);
    expect(latch.reason).toBeNull();
  });
});

describe('cannot start and cancel', () => {
  it('no recogniser: service-not-allowed, latched', async () => {
    const { listener, latch } = setup({ makeRecognizer: null });
    expect((await listener.listen(options).result).error).toBe('service-not-allowed');
    expect(latch.reason).toBe('serviceUnavailable');
    expect(await listener.available()).toBe(false);
  });

  it('start throws: aborted', async () => {
    const { listener } = setup({
      makeRecognizer: () => {
        const r = new FakeRecognizer();
        r.start = () => {
          throw new Error('busy');
        };
        return r;
      },
    });
    const result = await listener.listen(options).result;
    expect([result.error, speechErrorKindOf(result)]).toEqual(['aborted', 'interrupted']);
  });

  it('cancel aborts, resumes the sound and ends at once with "aborted"', async () => {
    const { listener, recognizer, after } = setup();
    const turn = listener.listen(options);
    turn.cancel();
    turn.cancel();
    expect(recognizer().calls).toEqual(['start', 'abort']);
    expect(after).toHaveBeenCalledOnce();
    await turn.speechEnd;
    const result = await turn.result;
    expect([result.error, speechErrorKindOf(result)]).toEqual(['aborted', 'cancelled']);
  });
});

describe('available and the latch', () => {
  it('needs a recogniser, a connection and a mic not denied', async () => {
    expect(await setup().listener.available()).toBe(true);
    expect(await setup({ online: () => Promise.resolve(false) }).listener.available()).toBe(false);
    expect(await setup({ micDenied: () => Promise.resolve(true) }).listener.available()).toBe(false);
    const broken = setup({ micDenied: () => Promise.reject(new Error('no query')) });
    expect(await broken.listener.available()).toBe(true);
  });

  it('a refused permission latches until it is granted again', async () => {
    let granted = false;
    const { listener, recognizer, latch } = setup({ micGranted: () => Promise.resolve(granted) });
    const turn = listener.listen(options);
    recognizer().onerror?.('not-allowed');
    recognizer().onend?.();
    await turn.result;
    expect(latch.reason).toBe('permissionDenied');
    expect(await listener.available()).toBe(false);
    granted = true;
    expect(await listener.available()).toBe(true);
    expect(latch.reason).toBeNull();
  });

  it('"network" and "audio-capture" never latch; an unsupported language stays latched', async () => {
    const { listener, recognizer, latch } = setup({
      micGranted: () => Promise.resolve(true),
      onlineNow: () => false,
    });
    const end = async (error: string) => {
      const turn = listener.listen(options);
      recognizer().onerror?.(error);
      recognizer().onend?.();
      return speechErrorKindOf(await turn.result);
    };
    expect(await end('network')).toBe('offline');
    expect(await end('audio-capture')).toBe('audioCapture');
    expect(latch.reason).toBeNull();
    expect(await end('language-not-supported')).toBe('languageUnsupported');
    expect(await listener.available()).toBe(false);
    expect(await end('no-speech')).toBe('noSpeech');
    expect(latch.reason).toBeNull();
  });
});

// speech_test.dart: confidence, maxAlternatives and the timers of a new attempt.
describe('confidence and alternatives', () => {
  const heard = async (
    say: (r: FakeRecognizer) => void,
    maxAlternatives?: number,
  ) => {
    const { listener, recognizer } = setup();
    const turn = listener.listen(
      maxAlternatives === undefined ? options : { ...options, maxAlternatives },
    );
    say(recognizer());
    recognizer().onend?.();
    return { result: await turn.result, asked: recognizer().maxAlternatives };
  };

  it.each([0, -1, Number.NaN, Number.POSITIVE_INFINITY, null])('%s is no confidence', async (raw) => {
    const { result } = await heard((r) => r.onresult?.(['hola'], raw));
    expect([result.confidence, result.alternatives]).toEqual([null, ['hola']]);
  });

  it('the latest result replaces the alternatives and the confidence', async () => {
    const { result } = await heard((r) => {
      r.onresult?.(['uno'], 0.8);
      r.onresult?.([], 0.95);
    });
    expect([result.alternatives, result.confidence]).toEqual([[], null]);
  });

  it.each([0, -3])('maxAlternatives %s is 1', async (asked) => {
    const got = await heard((r) => r.onresult?.(['uno', 'dos'], 0.7), asked);
    expect([got.asked, got.result.alternatives]).toEqual([1, ['uno']]);
  });
});

describe('a new attempt', () => {
  it('re-arms: the old timers never fire, and the new one has its own limit', async () => {
    const { listener, recognizer } = setup();
    listener.listen(options);
    const r = recognizer();
    await vi.advanceTimersByTimeAsync(10_000);
    r.onattemptstart?.();
    await vi.advanceTimersByTimeAsync(11_000);
    expect(r.calls).toEqual(['start']);
    r.onaudiostart?.();
    await vi.advanceTimersByTimeAsync(6000);
    expect(r.calls).toEqual(['start', 'stop']);
  });

  it('a finished turn leaves no timer', async () => {
    const { listener, recognizer } = setup();
    const turn = listener.listen(options);
    recognizer().onaudiostart?.();
    recognizer().onresult?.(['hola'], null);
    recognizer().onend?.();
    await turn.result;
    expect(vi.getTimerCount()).toBe(0);
  });
});
