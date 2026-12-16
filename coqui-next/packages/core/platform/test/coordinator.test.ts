// The coordinator's rules of order: one activity at a time, preemption, interruption, stale
// callbacks, bounded stops.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AudioSlot } from '../src/audio/audio-slot';
import { createAudioCoordinator, type CaptureResult } from '../src/index';
import { BASE, drive } from './audio-fakes';
import { harness } from './audio-harness';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);

async function ready(overrides: Parameters<typeof harness>[0] = {}) {
  const h = harness(overrides);
  // the voice list and the event listeners load
  await step();
  return h;
}

describe('one activity at a time', () => {
  it('a new request ends the one before it at once', async () => {
    const { coordinator, voice } = await ready();
    const states: string[] = [];
    coordinator.onStateChange((state) => states.push(state));
    const clip = coordinator.clips.play('c1');
    await step(10);
    const said = coordinator.voice.speak('1', 'es-US');
    expect(await clip).toBe(false);
    expect(coordinator.state).toBe('speaking');
    expect(await drive(said)).toBe(true);
    expect(voice.spoken).toHaveLength(1);
    expect(states).toEqual(['clip', 'speaking', 'idle']);
  });

  it('a clip over listening starts after the playback session is back', async () => {
    const { coordinator, session, graph } = await ready();
    const turn = coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 });
    await step(40);
    const clip = coordinator.clips.play('c1');
    expect(await turn.result).toMatchObject({ error: 'aborted', kind: 'cancelled' });
    await turn.speechEnd;
    expect(graph.sources.some((s) => s.starts.length > 0)).toBe(false);
    expect(await drive(clip)).toBe(true);
    expect(session.modes).toEqual(['record', 'playback']);
    expect(coordinator.state).toBe('idle');
  });

  it('a request replaced before it started never starts', async () => {
    const { coordinator, voice } = await ready();
    void coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 }).result;
    await step(40);
    const first = coordinator.voice.speak('1', 'es-US');
    const second = coordinator.voice.speak('2', 'es-US');
    expect(await first).toBe(false);
    expect(await drive(second)).toBe(true);
    expect(voice.spoken.map((s) => s.text)).toEqual(['2']);
  });

  it('stop and cancel end their own kind only', async () => {
    const { coordinator } = await ready();
    const old = coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 });
    await step(40);
    const said = coordinator.voice.speak('1', 'es-US');
    old.cancel();
    await coordinator.clips.stop();
    expect(coordinator.state).toBe('speaking');
    await coordinator.voice.stop();
    expect(await said).toBe(false);
    expect(coordinator.state).toBe('idle');
  });

  it('a turn that ends by itself leaves the audio idle and the session playback', async () => {
    const { coordinator, speech, session } = await ready();
    const turn = coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 });
    await step(60);
    const id = speech.listens.at(-1)?.sessionId ?? -1;
    speech.result(id, ['1']);
    speech.outcome(id);
    expect(await drive(turn.result)).toMatchObject({ alternatives: ['1'], error: null });
    await step(40);
    expect(coordinator.state).toBe('idle');
    expect(session.modes).toEqual(['record', 'playback']);
  });

  it('what cannot be played or said ends nothing else', async () => {
    const { coordinator } = await ready();
    void coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 });
    expect(await coordinator.clips.play('unknown')).toBe(false);
    expect(await coordinator.voice.speak('  ', 'es-US')).toBe(false);
    expect(await coordinator.voice.speak('1', 'fr-FR')).toBe(false);
    expect(coordinator.voice.canSpeak('es-US')).toBe(true);
    expect(coordinator.state).toBe('listening');
    await expect(coordinator.clips.playAtRate('c1', { rate: 0 })).rejects.toThrow(RangeError);
  });

  it('tells which clip started; a throwing listener changes nothing', async () => {
    const { coordinator, fetched } = await ready();
    const started: string[] = [];
    const remove = coordinator.onClipStart(() => {
      throw new Error('listener');
    });
    coordinator.onClipStart((id) => started.push(id));
    await coordinator.clips.preload(['c1']);
    expect(await drive(coordinator.clips.playAtRate('c1'))).toBe(true);
    remove();
    expect(started).toEqual(['c1']);
    expect(fetched).toEqual([`${BASE}audio/c1.mp3`]);
  });

  it('passes the made sounds and the mute through', async () => {
    const { coordinator, graph } = await ready();
    await drive(coordinator.clips.unlock());
    coordinator.clips.tone(440, { dur: 0.1 });
    coordinator.clips.noiseBurst(0.1);
    coordinator.clips.loop('rain', true);
    coordinator.clips.loop('rain', false);
    expect(graph.log).toContain('oscillator');
    coordinator.clips.muted = true;
    expect(coordinator.clips.muted).toBe(true);
  });
});

describe('the microphone', () => {
  const open = (result: CaptureResult) => {
    if (!result.ok) throw new Error(result.error);
    return result;
  };

  it('gives a stream; stop ends the tracks and restores playback', async () => {
    const { coordinator, session } = await ready();
    const mic = open(await drive(coordinator.mic.start()));
    expect(coordinator.state).toBe('capture');
    expect(coordinator.stats.liveMicTracks).toBe(1);
    await drive(mic.stop());
    expect(coordinator.stats.liveMicTracks).toBe(0);
    expect(coordinator.state).toBe('idle');
    expect(session.modes).toEqual(['duplex', 'playback']);
    await drive(open(await drive(coordinator.mic.start())).stop());
    expect(coordinator.stats.permissionRequests).toBe(1);
  });

  it('a permission already given is not counted', async () => {
    const { coordinator, permissions } = await ready();
    permissions.granted = true;
    await drive(open(await drive(coordinator.mic.start())).stop());
    expect(coordinator.stats.permissionRequests).toBe(0);
  });

  it('a stream that arrives after preemption is stopped and counted as stale', async () => {
    const { coordinator, media } = await ready();
    media.delayMs = 100;
    const capture = coordinator.mic.start();
    await step(50);
    const clip = coordinator.clips.play('c1');
    expect(await capture).toEqual({ ok: false, error: 'aborted' });
    await drive(clip);
    await step(200);
    expect(media.tracks.map((t) => t.readyState)).toEqual(['ended']);
    expect(coordinator.stats.staleDropped).toBeGreaterThan(0);
  });

  it('a capture ended before the session was set never asks for the mic', async () => {
    const { coordinator, media } = await ready();
    const capture = coordinator.mic.start();
    coordinator.interrupt();
    expect(await capture).toEqual({ ok: false, error: 'aborted' });
    await step(100);
    expect(media.constraints).toEqual([]);
  });

  it('an open error is named and frees the audio', async () => {
    const { coordinator, media } = await ready();
    media.error = Object.assign(new Error('none'), { name: 'NotFoundError' });
    expect(await drive(coordinator.mic.start())).toEqual({ ok: false, error: 'audio-capture' });
    expect(coordinator.state).toBe('idle');
  });
});

describe('interruption and the background', () => {
  it('ends the activity, refuses requests while away, and restarts nothing', async () => {
    const { coordinator, lifecycle, session } = await ready();
    const turn = coordinator.speech.listen({ locale: 'es-US', limitMs: 6000 });
    await step(40);
    lifecycle.emit('background');
    expect(await turn.result).toMatchObject({ error: 'aborted', kind: 'interrupted' });
    expect(coordinator.state).toBe('interrupted');
    expect(await coordinator.clips.play('c1')).toBe(false);
    expect(await coordinator.voice.speak('1', 'es-US')).toBe(false);
    coordinator.resume();
    expect(coordinator.state).toBe('interrupted');
    lifecycle.emit('active');
    expect(coordinator.state).toBe('idle');
    await step(40);
    expect(session.modes).toEqual(['record', 'playback']);
    expect(await drive(coordinator.clips.play('c1'))).toBe(true);
  });

  it('follows the session plugin; a request during a call takes over', async () => {
    const { coordinator, session } = await ready();
    const clip = coordinator.clips.play('c1');
    session.interruption('began');
    expect(await clip).toBe(false);
    expect(coordinator.state).toBe('interrupted');
    session.interruption('ended');
    expect(coordinator.state).toBe('idle');
    session.interruption('began');
    expect(await drive(coordinator.clips.play('c1'))).toBe(true);
  });

  it('dispose ends everything and removes the listeners', async () => {
    const { coordinator, session, lifecycle } = await ready();
    const clip = coordinator.clips.play('c1');
    coordinator.dispose();
    await step();
    expect(await clip).toBe(false);
    expect([lifecycle.size, session.events.count('interruption')]).toEqual([0, 0]);
    expect(await coordinator.clips.play('c1')).toBe(false);
  });
});

describe('a lease of the caller', () => {
  it('owns the audio until released or ended', async () => {
    const { coordinator, lifecycle } = await ready();
    const lease = await coordinator.acquire('capture');
    expect([lease.current(), lease.generation]).toEqual([true, coordinator.generation]);
    await drive(lease.release());
    expect([lease.current(), coordinator.state]).toEqual([false, 'idle']);
    lifecycle.emit('background');
    const refused = await coordinator.acquire('clip');
    expect(refused.current()).toBe(false);
    await refused.release();
  });
});

describe('the browser', () => {
  it('uses no session plugin; without a recogniser or voice there is neither', async () => {
    const { coordinator, session } = await ready({
      native: false,
      recognizerClass: null,
      webVoice: null,
    });
    expect(await coordinator.speech.available()).toBe(false);
    const turn = coordinator.speech.listen({ locale: 'es-US', limitMs: 100 });
    expect((await drive(turn.result)).error).not.toBeNull();
    expect(coordinator.voice.canSpeak('es-US')).toBe(false);
    expect(await coordinator.voice.speak('1', 'es-US')).toBe(false);
    expect(await drive(coordinator.clips.play('c1'))).toBe(true);
    expect(session.modes).toEqual([]);
  });

  it('can be built with every default', () => {
    const coordinator = createAudioCoordinator({ base: BASE, clipInfo: () => null });
    expect(coordinator.state).toBe('idle');
    coordinator.dispose();
  });
});

describe('the slot', () => {
  const slot = () => new AudioSlot({ restore: () => Promise.resolve(), stopTimeoutMs: 500 });

  it('a hung stop holds the next activity for the timeout only', async () => {
    const audio = slot();
    const begun: string[] = [];
    audio.request(
      'speaking',
      () => () => new Promise(() => undefined),
      () => undefined,
    );
    audio.request(
      'clip',
      () => {
        begun.push('clip');
        return () => undefined;
      },
      () => undefined,
    );
    await step(499);
    expect(begun).toEqual([]);
    await step(1);
    expect(begun).toEqual(['clip']);
  });

  it('survives a throwing start, stop and listener', async () => {
    const audio = slot();
    audio.onStateChange(() => {
      throw new Error('listener');
    });
    const ended: string[] = [];
    audio.request(
      'clip',
      () => {
        throw new Error('start');
      },
      (why) => ended.push(why),
    );
    expect([audio.state, ended]).toEqual(['idle', ['cancelled']]);
    await step();
    audio.request(
      'clip',
      () => () => {
        throw new Error('stop');
      },
      (why) => ended.push(why),
    );
    audio.interrupt(false);
    expect(ended).toEqual(['cancelled', 'interrupted']);
    expect(audio.state).toBe('interrupted');
  });

  it('halts an activity that was ended while it was starting', () => {
    const audio = slot();
    const halted = vi.fn();
    audio.request(
      'clip',
      () => {
        audio.interrupt(false);
        return halted;
      },
      () => undefined,
    );
    expect(halted).toHaveBeenCalledOnce();
  });
});
