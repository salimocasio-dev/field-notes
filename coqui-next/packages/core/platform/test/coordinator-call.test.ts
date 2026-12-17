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
