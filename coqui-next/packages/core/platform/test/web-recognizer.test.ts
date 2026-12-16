// web_test.dart: the browser recogniser by interop, and web_platform.dart's session latch.
import { describe, expect, it, vi } from 'vitest';
import {
  createWebSpeechListener,
  SessionSpeechLatch,
  WebRecognizer,
  webRecognizerClass,
  type BrowserRecognition,
} from '../src/audio/web-recognizer';
import { FakeStorage } from './fakes';

class FakeRecognition implements BrowserRecognition {
  static last: FakeRecognition;
  lang = '';
  interimResults = true;
  maxAlternatives = 0;
  continuous = true;
  onspeechstart: BrowserRecognition['onspeechstart'] = null;
  onspeechend: BrowserRecognition['onspeechend'] = null;
  onaudioend: BrowserRecognition['onaudioend'] = null;
  onaudiostart: BrowserRecognition['onaudiostart'] = null;
  onresult: BrowserRecognition['onresult'] = null;
  onerror: BrowserRecognition['onerror'] = null;
  onend: BrowserRecognition['onend'] = null;
  readonly calls: string[] = [];
  constructor() {
    FakeRecognition.last = this;
  }
  start(): void {
    this.calls.push('start');
  }
  stop(): void {
    this.calls.push('stop');
  }
  abort(): void {
    this.calls.push('abort');
  }
  give(said: { transcript: string; confidence?: unknown }[][]): void {
    const results = said.map((alts) => ({
      length: alts.length,
      item: (i: number) => alts[i] as { transcript: string },
    }));
    this.onresult?.({
      results: {
        length: results.length,
        item: (i: number) => results[i] as (typeof results)[number],
      },
    });
  }
}

describe('the browser recogniser', () => {
  it('is found under either name, or not at all', () => {
    expect(webRecognizerClass({})).toBeNull();
    expect(webRecognizerClass({ webkitSpeechRecognition: FakeRecognition })).toBe(FakeRecognition);
  });

  it('gives the last result, capped, with the first confidence', async () => {
    const after = vi.fn();
    const listener = createWebSpeechListener({
      afterRecognition: after,
      recognizerClass: FakeRecognition,
    });
    const turn = listener.listen({ locale: 'es-US', limitMs: 5000, maxAlternatives: 2 });
    const r = FakeRecognition.last;
    expect(r.maxAlternatives).toBe(2);
    r.onaudiostart?.(null);
    r.onspeechstart?.(null);
    r.give([[{ transcript: 'x' }], [{ transcript: 'casa', confidence: 0.84 }, { transcript: 'caza' }, { transcript: 'cosa' }]]);
    r.onspeechend?.(null);
    r.onaudioend?.(null);
    r.onend?.(null);
    expect(await turn.result).toMatchObject({ alternatives: ['casa', 'caza'], confidence: 0.84 });
    expect(after).toHaveBeenCalledOnce();
  });

  it('an empty event is an empty list; a bad confidence is null; errors are read', () => {
    const recognizer = new WebRecognizer(FakeRecognition);
    const seen: unknown[] = [];
    recognizer.onresult = (a, c) => seen.push([a, c]);
    recognizer.onerror = (e) => seen.push(e);
    const r = FakeRecognition.last;
    r.give([]);
    r.give([[{ transcript: 'a', confidence: 'high' }]]);
    r.onerror?.({ error: 'network' });
    r.onerror?.({});
    expect(seen).toEqual([[[], null], [['a'], null], 'network', null]);
    recognizer.stop();
    recognizer.abort();
    expect(r.calls).toEqual(['stop', 'abort']);
    recognizer.onresult = null;
    recognizer.onerror = null;
    recognizer.onend = null;
    expect([r.onresult, r.onerror, r.onend]).toEqual([null, null, null]);
  });

  it('is not available without a recogniser', async () => {
    const listener = createWebSpeechListener({ afterRecognition: () => undefined, recognizerClass: null });
    expect(await listener.available()).toBe(false);
  });
});

describe('the session latch', () => {
  it("keeps the reason's name in sessionStorage; an old '1' reads as other", () => {
    const storage = new FakeStorage();
    const latch = new SessionSpeechLatch(() => storage);
    expect(latch.reason).toBeNull();
    latch.set('permissionDenied');
    expect(storage.getItem('coqui.habla.nodisp')).toBe('permissionDenied');
    storage.setItem('coqui.habla.nodisp', '1');
    expect(latch.reason).toBe('other');
    latch.clear();
    expect(latch.reason).toBeNull();
  });

  it('works in memory when storage is blocked', () => {
    const latch = new SessionSpeechLatch(() => {
      throw new Error('blocked');
    });
    latch.set('languageUnsupported');
    expect(latch.reason).toBe('languageUnsupported');
    latch.clear();
    expect(latch.reason).toBeNull();
  });
});
