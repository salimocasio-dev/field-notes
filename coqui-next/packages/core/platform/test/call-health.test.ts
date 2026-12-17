import { describe, expect, it } from 'vitest';
import { createOutageWatch, micIsReady, waitForMic } from '../src/call/call-health';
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

describe('createOutageWatch', () => {
  function make(track = new FakeTrack()) {
    const t = timers();
    const state = { running: true, resumes: 0, expired: 0 };
    const watch = createOutageWatch({
      stream: streamOf(track),
      contextRunning: () => state.running,
      resume: () => {
        state.resumes++;
      },
      startTimer: t.start,
      deadlineMs: 3000,
      onExpired: () => {
        state.expired++;
      },
    });
    return { track, t, state, watch };
  }

  it('a short mute does nothing; a mute that lasts expires once', () => {
    const { track, t, state, watch } = make();
    track.setMuted(true);
    t.advance(2000);
    track.setMuted(false);
    t.advance(5000);
    expect(state.expired).toBe(0);
    track.setMuted(true);
    t.advance(3000);
    expect(state.expired).toBe(1);
    t.advance(10_000);
    expect(state.expired).toBe(1);
    watch.cancel();
    expect(track.allListeners).toBe(0);
    expect(t.pending).toBe(0);
  });

  it('a context loss asks for one resume per outage, and a switch of cause keeps the deadline', () => {
    const { track, t, state, watch } = make();
    state.running = false;
    watch.evaluate();
    expect(state.resumes).toBe(1);
    t.advance(1000);
    // interrupted to suspended: the context change is reported again
    watch.evaluate();
    track.setMuted(true);
    state.running = true;
    watch.evaluate();
    t.advance(1999);
    expect(state.expired).toBe(0);
    t.advance(1);
    expect(state.expired).toBe(1);
    expect(state.resumes).toBe(1);
    watch.cancel();
  });

  it('a mute and then a context loss in one outage: one deadline, one resume', () => {
    const { track, t, state, watch } = make();
    track.setMuted(true);
    t.advance(1000);
    state.running = false;
    watch.evaluate();
    expect(state.resumes).toBe(1);
    expect(t.pending).toBe(1);
    t.advance(2000);
    expect(state.expired).toBe(1);
    watch.cancel();
  });

  it('a recovered outage cancels its deadline, and a new one gets a new resume', () => {
    const { t, state, watch } = make();
    state.running = false;
    watch.evaluate();
    state.running = true;
    watch.evaluate();
    expect(t.pending).toBe(0);
    state.running = false;
    watch.evaluate();
    expect(state.resumes).toBe(2);
    watch.cancel();
    t.advance(10_000);
    expect(state.expired).toBe(0);
  });
});
