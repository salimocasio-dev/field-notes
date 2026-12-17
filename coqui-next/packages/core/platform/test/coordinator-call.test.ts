// The coordinator's call audio: a duplex activity that ends like a capture, and says why.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { type CallAudioResult } from '../src/index';
import { drive } from './audio-fakes';
import { harness } from './audio-harness';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);

async function ready() {
  const h = harness();
  await step();
  return h;
}

const open = (result: CallAudioResult) => {
  if (!result.ok) throw new Error(result.error);
  return result;
};

describe('call audio', () => {
  it('starts in duplex, state call, with a live mic track', async () => {
    const { coordinator, session } = await ready();
    const call = open(await drive(coordinator.call.start()));
    expect(coordinator.state).toBe('call');
    expect(session.modes).toEqual(['duplex']);
    expect(coordinator.stats.liveMicTracks).toBe(1);
    await drive(call.stop());
  });

  it('stop restores playback, goes idle, frees the mic, and is safe twice', async () => {
    const { coordinator, session } = await ready();
    const call = open(await drive(coordinator.call.start()));
    await drive(call.stop());
    await drive(call.stop());
    expect(coordinator.state).toBe('idle');
    expect(coordinator.stats.liveMicTracks).toBe(0);
    expect(session.modes).toEqual(['duplex', 'playback']);
    let ended = false;
    void call.ended.then(() => {
      ended = true;
    });
    await step(100);
    expect(ended).toBe(false);
  });

  it('a clip request ends the call as cancelled', async () => {
    const { coordinator } = await ready();
    const call = open(await drive(coordinator.call.start()));
    const clip = coordinator.clips.play('c1');
    expect(await call.ended).toBe('cancelled');
    await drive(clip);
    expect(coordinator.stats.liveMicTracks).toBe(0);
  });

  it('the app going to the background ends it as interrupted', async () => {
    const { coordinator, lifecycle } = await ready();
    const call = open(await drive(coordinator.call.start()));
    lifecycle.emit('background');
    expect(await call.ended).toBe('interrupted');
    await step(100);
    expect(coordinator.stats.liveMicTracks).toBe(0);
    expect(coordinator.state).toBe('interrupted');
  });

  it('a refused microphone gives not-allowed and frees the audio', async () => {
    const { coordinator, permissions } = await ready();
    permissions.refuse = true;
    expect(await drive(coordinator.call.start())).toEqual({ ok: false, error: 'not-allowed' });
    expect(coordinator.state).toBe('idle');
    expect(coordinator.stats.liveMicTracks).toBe(0);
  });

  it('a request that takes over before the mic opened gives aborted', async () => {
    const { coordinator } = await ready();
    const call = coordinator.call.start();
    coordinator.interrupt();
    expect(await call).toEqual({ ok: false, error: 'aborted' });
  });
});

describe('call audio cancelled by a signal', () => {
  it('a signal that is aborted already gives aborted and asks for nothing', async () => {
    const { coordinator, media } = await ready();
    const abort = new AbortController();
    abort.abort();
    expect(await coordinator.call.start(abort.signal)).toEqual({ ok: false, error: 'aborted' });
    await step(200);
    expect(media.constraints).toEqual([]);
    expect(coordinator.state).toBe('idle');
  });

  it('an abort before the mode is set never asks for the microphone', async () => {
    const { coordinator, media } = await ready();
    const abort = new AbortController();
    const call = coordinator.call.start(abort.signal);
    abort.abort();
    expect(await call).toEqual({ ok: false, error: 'aborted' });
    await step(200);
    expect(media.constraints).toEqual([]);
    expect(coordinator.state).toBe('idle');
  });

  it('an abort while the microphone is opening frees the audio at once; a late stream is stopped', async () => {
    const { coordinator, media, session } = await ready();
    media.delayMs = 1500;
    const abort = new AbortController();
    const call = coordinator.call.start(abort.signal);
    await step(100);
    abort.abort();
    expect(await call).toEqual({ ok: false, error: 'aborted' });
    await step(500);
    expect(coordinator.state).toBe('idle');
    expect(session.modes.at(-1)).toBe('playback');
    await step(1500);
    expect(media.tracks.map((track) => track.readyState)).toEqual(['ended']);
    expect(coordinator.stats.liveMicTracks).toBe(0);
    expect(coordinator.state).toBe('idle');
  });

  it('an abort after the call started changes nothing', async () => {
    const { coordinator } = await ready();
    const abort = new AbortController();
    const call = open(await drive(coordinator.call.start(abort.signal)));
    abort.abort();
    await step(100);
    expect(coordinator.state).toBe('call');
    await drive(call.stop());
    expect(coordinator.state).toBe('idle');
  });
});

describe('call audio cancelled inside a coordinator listener', () => {
  it('a state listener that aborts on call: no microphone request, idle again within 1 s', async () => {
    const { coordinator, media, session } = await ready();
    const abort = new AbortController();
    coordinator.onStateChange((state) => {
      if (state === 'call') abort.abort();
    });
    const call = coordinator.call.start(abort.signal);
    expect(await call).toEqual({ ok: false, error: 'aborted' });
    await step(1000);
    expect(media.constraints).toEqual([]);
    expect(coordinator.state).toBe('idle');
    expect(session.modes.at(-1)).toBe('playback');
    await step(2000);
    expect(media.constraints).toEqual([]);
    expect(coordinator.stats.permissionRequests).toBe(0);
  });
});

describe('a microphone track that is lost', () => {
  it('ends the call as interrupted, stops the microphone and frees the audio', async () => {
    const { coordinator, media, session } = await ready();
    const call = open(await drive(coordinator.call.start()));
    expect(media.tracks[0]?.listenerCount).toBe(1);
    media.tracks[0]?.endBySystem();
    expect(await call.ended).toBe('interrupted');
    await step(600);
    expect(coordinator.state).toBe('idle');
    expect(coordinator.stats.liveMicTracks).toBe(0);
    expect(session.modes.at(-1)).toBe('playback');
    expect(media.tracks[0]?.listenerCount).toBe(0);
  });

  it('a track that is ended when the microphone opens ends the call at once', async () => {
    const { coordinator, media } = await ready();
    media.openEnded = true;
    const call = open(await drive(coordinator.call.start()));
    expect(await call.ended).toBe('interrupted');
    await step(600);
    expect(coordinator.state).toBe('idle');
  });

  it('the listeners are gone after the holder stops the call', async () => {
    const { coordinator, media } = await ready();
    const call = open(await drive(coordinator.call.start()));
    await drive(call.stop());
    expect(media.tracks[0]?.listenerCount).toBe(0);
    media.tracks[0]?.endBySystem();
    expect(coordinator.state).toBe('idle');
  });

  it('a lost track of a plain capture is not a call event', async () => {
    const { coordinator, media } = await ready();
    const capture = await drive(coordinator.mic.start());
    expect(capture.ok).toBe(true);
    expect(media.tracks[0]?.listenerCount).toBe(0);
  });
});

