// A state listener that disposes or starts something from inside the notification.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { AudioState } from '../src/index';
import { drive, pause } from './audio-fakes';
import { harness } from './audio-harness';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);
const LISTEN = { locale: 'es-US', limitMs: 6000 };

async function ready() {
  const h = harness();
  await step();
  /** Runs `react` once, from inside the first notification of `state`. */
  const when = (state: AudioState, react: () => void): void => {
    let done = false;
    h.coordinator.onStateChange((now) => {
      if (done || now !== state) return;
      done = true;
      react();
    });
  };
  return { ...h, when };
}

describe('a listener that disposes as the activity is announced', () => {
  it('capture never asks for the mic', async () => {
    const h = await ready();
    h.when('capture', () => {
      h.coordinator.dispose();
    });
    expect(await drive(h.coordinator.mic.start())).toEqual({ ok: false, error: 'aborted' });
    await drive(pause(200));
    expect(h.media.constraints).toEqual([]);
    expect(h.coordinator.stats.liveMicTracks).toBe(0);
    expect(h.coordinator.state).toBe('interrupted');
  });

  it('a clip, a turn and a text never start', async () => {
    const clip = await ready();
    clip.when('clip', () => {
      clip.coordinator.dispose();
    });
    expect(await drive(clip.coordinator.clips.play('c1'))).toBe(false);

    const turn = await ready();
    turn.when('listening', () => {
      turn.coordinator.dispose();
    });
    expect(await drive(turn.coordinator.speech.listen(LISTEN).result)).toMatchObject({
      error: 'aborted',
    });

    const text = await ready();
    text.when('speaking', () => {
      text.coordinator.dispose();
    });
    expect(await drive(text.coordinator.voice.speak('1', 'es-US'))).toBe(false);

    await drive(pause(200));
    expect(clip.fetched).toEqual([]);
    expect(turn.speech.calls).not.toContain('listen');
    expect(turn.session.modes).toEqual([]);
    expect(text.voice.spoken).toEqual([]);
  });
});

describe('a listener that starts something as the activity is announced', () => {
  it('replaces it before it starts', async () => {
    const h = await ready();
    const captures: Promise<unknown>[] = [];
    h.when('listening', () => {
      captures.push(h.coordinator.mic.start());
    });
    const turn = h.coordinator.speech.listen(LISTEN);
    expect(await turn.result).toMatchObject({ error: 'aborted', kind: 'cancelled' });
    expect(await drive(captures[0] ?? Promise.resolve(null))).toMatchObject({ ok: true });
    await drive(pause(200));
    expect(h.speech.calls).not.toContain('listen');
    expect(h.coordinator.state).toBe('capture');
  });
});

describe('a capture started from the idle listener', () => {
  it('after speech keeps the session in duplex', async () => {
    const h = await ready();
    const captures: Promise<unknown>[] = [];
    h.when('idle', () => {
      captures.push(h.coordinator.mic.start());
    });
    expect(await drive(h.coordinator.voice.speak('1', 'es-US'))).toBe(true);
    expect(await drive(captures[0] ?? Promise.resolve(null))).toMatchObject({ ok: true });
    await drive(pause(200));
    expect(h.session.modes).toEqual(['spoken', 'playback', 'duplex']);
  });

  it('after the app comes back keeps the session in duplex', async () => {
    const h = await ready();
    void h.coordinator.speech.listen(LISTEN).result;
    await step(100);
    h.lifecycle.emit('background');
    await step(100);
    const captures: Promise<unknown>[] = [];
    h.when('idle', () => {
      captures.push(h.coordinator.mic.start());
    });
    h.lifecycle.emit('active');
    expect(await drive(captures[0] ?? Promise.resolve(null))).toMatchObject({ ok: true });
    await drive(pause(200));
    expect(h.session.modes.at(-1)).toBe('duplex');
  });
});
