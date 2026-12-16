// A coordinator made while the page is already hidden gets no `background` change: it asks the
// lifecycle for the state, and starts no audio until the app is in front.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createAppLifecycle, type AppLifecycle } from '../src/index';
import { drive } from './audio-fakes';
import { harness } from './audio-harness';

class FakeDocument extends EventTarget {
  visibilityState: DocumentVisibilityState = 'visible';

  show(state: DocumentVisibilityState): void {
    this.visibilityState = state;
    this.dispatchEvent(new Event('visibilitychange'));
  }
}

let doc: FakeDocument;

beforeEach(() => {
  vi.useFakeTimers();
  doc = new FakeDocument();
  vi.stubGlobal('document', doc);
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);
const LISTEN = { locale: 'es-US', limitMs: 6000 };

/** A harness on the default lifecycle, with the microphone already allowed. */
function make() {
  const h = harness({ lifecycle: createAppLifecycle() });
  h.permissions.granted = true;
  return h;
}

/** Asks for every kind of audio and expects each to be refused without touching the system. */
async function expectRefused(h: ReturnType<typeof make>): Promise<void> {
  expect(await drive(h.coordinator.mic.start())).toEqual({ ok: false, error: 'aborted' });
  const turn = h.coordinator.speech.listen(LISTEN);
  expect(await drive(turn.result)).toMatchObject({ error: 'aborted', kind: 'interrupted' });
  expect(await drive(h.coordinator.clips.play('c1'))).toBe(false);
  expect(await drive(h.coordinator.voice.speak('hola', 'es-MX'))).toBe(false);
  await step(3000);
  expect(h.media.constraints).toEqual([]);
  expect(h.speech.listens).toEqual([]);
  expect(h.speech.calls).not.toContain('initialize');
  expect(h.voice.spoken).toEqual([]);
  expect(h.coordinator.stats.liveMicTracks).toBe(0);
  expect(h.coordinator.state).toBe('interrupted');
}

describe('a coordinator made while the page is hidden', () => {
  it('starts no capture and no listen', async () => {
    doc.visibilityState = 'hidden';
    const h = make();
    await step();
    await expectRefused(h);
    // hidden again is no change
    doc.show('hidden');
    await expectRefused(h);
  });

  it('also one that replaces a disposed one', async () => {
    const first = make();
    await step();
    doc.show('hidden');
    first.coordinator.dispose();
    await step(100);
    const second = make();
    await step();
    await expectRefused(second);
  });

  it('works once the page is visible', async () => {
    doc.visibilityState = 'hidden';
    const h = make();
    await step();
    doc.show('visible');
    expect(h.coordinator.state).toBe('idle');
    expect(await drive(h.coordinator.mic.start())).toMatchObject({ ok: true });
    expect(h.coordinator.stats.liveMicTracks).toBe(1);
  });
});

describe('an injected lifecycle without current', () => {
  it('counts as in front', async () => {
    doc.visibilityState = 'hidden';
    const lifecycle = {
      onStateChange: () => () => undefined,
      onNewIntent: () => () => undefined,
      launchIntent: () => Promise.resolve(null),
    } as unknown as AppLifecycle;
    const h = harness({ lifecycle });
    await step();
    expect(await drive(h.coordinator.mic.start())).toMatchObject({ ok: true });
  });
});
