import { describe, expect, it } from 'vitest';
import { micIsReady, waitForMic, watchMic } from '../src/call/call-health';
import { FakeTrack } from './audio-fakes';

function timers() {
  const pending = new Map<number, { at: number; run: () => void }>();
  let now = 0;
  let id = 0;
  return {
    start: (ms: number, run: () => void) => {
      const mine = ++id;
      pending.set(mine, { at: now + ms, run });
      return () => {
        pending.delete(mine);
      };
    },
    advance: (ms: number) => {
      now += ms;
      for (const [key, timer] of [...pending]) {
        if (timer.at <= now) {
          pending.delete(key);
          timer.run();
        }
      }
    },
    get pending() {
      return pending.size;
    },
  };
}

const streamOf = (...tracks: FakeTrack[]) =>
  ({ getAudioTracks: () => tracks }) as unknown as MediaStream;

describe('micIsReady', () => {
  it('needs a live, enabled, unmuted track', () => {
    const track = new FakeTrack();
    expect(micIsReady(streamOf(track))).toBe(true);
    track.muted = true;
    expect(micIsReady(streamOf(track))).toBe(false);
    track.muted = false;
    track.enabled = false;
    expect(micIsReady(streamOf(track))).toBe(false);
    track.enabled = true;
    track.stop();
    expect(micIsReady(streamOf(track))).toBe(false);
    expect(micIsReady(streamOf())).toBe(false);
  });
});

describe('waitForMic', () => {
  it('is true at once for a ready microphone and adds nothing', async () => {
    const track = new FakeTrack();
    const t = timers();
    expect(await waitForMic(streamOf(track), 3000, t.start, new AbortController().signal)).toBe(true);
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('an unmute resolves it and removes the listeners and the timer', async () => {
    const track = new FakeTrack();
    track.muted = true;
    const t = timers();
    const work = waitForMic(streamOf(track), 3000, t.start, new AbortController().signal);
    expect(track.allListeners).toBe(1);
    track.setMuted(false);
    expect(await work).toBe(true);
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('the time limit resolves false and cleans up', async () => {
    const track = new FakeTrack();
    track.muted = true;
    const t = timers();
    const work = waitForMic(streamOf(track), 3000, t.start, new AbortController().signal);
    t.advance(3000);
    expect(await work).toBe(false);
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('an abort resolves false and cleans up', async () => {
    const track = new FakeTrack();
    track.muted = true;
    const t = timers();
    const abort = new AbortController();
    const work = waitForMic(streamOf(track), 3000, t.start, abort.signal);
    abort.abort();
    expect(await work).toBe(false);
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('an already aborted signal resolves false and cleans up', async () => {
    const track = new FakeTrack();
    track.muted = true;
    const t = timers();
    const abort = new AbortController();
    abort.abort();
    expect(await waitForMic(streamOf(track), 3000, t.start, abort.signal)).toBe(false);
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });
});

describe('watchMic', () => {
  it('fires once after a mute that lasts, not after a short one', () => {
    const track = new FakeTrack();
    const t = timers();
    let stalled = 0;
    const cancel = watchMic(streamOf(track), 3000, t.start, () => {
      stalled++;
    });
    track.setMuted(true);
    t.advance(2000);
    track.setMuted(false);
    t.advance(5000);
    expect(stalled).toBe(0);
    track.setMuted(true);
    t.advance(3000);
    expect(stalled).toBe(1);
    cancel();
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('cancel stops a pending stall', () => {
    const track = new FakeTrack();
    const t = timers();
    let stalled = 0;
    const cancel = watchMic(streamOf(track), 3000, t.start, () => {
      stalled++;
    });
    track.setMuted(true);
    cancel();
    t.advance(10_000);
    expect(stalled).toBe(0);
  });
});
