// Android pauses the activity for its own permission dialog, which arrives as "background". A
// request of the coordinator's own that is waiting for the answer outlives it; an app that is
// still in the background when the answer comes does not.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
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

/** A harness whose `initialize` waits for `answer()`, as behind a permission dialog. */
async function dialog() {
  const h = harness();
  const initialize = h.speech.initialize.bind(h.speech);
  let answer: () => void = () => undefined;
  const answered = new Promise<void>((resolve) => {
    answer = resolve;
  });
  h.speech.initialize = async () => {
    await answered;
    return initialize();
  };
  await step();
  return { ...h, answer };
}

describe('the permission dialog of the first speech turn', () => {
  it('pause, grant and resume end in one native listen', async () => {
    const h = await dialog();
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    expect(h.coordinator.state).toBe('listening');
    h.lifecycle.emit('active');
    h.answer();
    await step(40);
    expect(h.speech.listens).toHaveLength(1);
    expect(h.coordinator.state).toBe('listening');
    h.speech.result(h.speech.listens[0]?.sessionId ?? -1, ['hola']);
    h.speech.outcome(h.speech.listens[0]?.sessionId ?? -1);
    expect(await drive(turn.result)).toMatchObject({ alternatives: ['hola'], error: null });
  });

  it('a background that is still there at the answer interrupts', async () => {
    const h = await dialog();
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    h.answer();
    expect(await drive(turn.result)).toMatchObject({ error: 'aborted', kind: 'interrupted' });
    await step(100);
    expect(h.speech.listens).toEqual([]);
    expect(h.coordinator.state).toBe('interrupted');
    expect(await h.coordinator.clips.play('c1')).toBe(false);
  });

  it('a turn cancelled while the dialog is up stays cancelled', async () => {
    const h = await dialog();
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    turn.cancel();
    h.lifecycle.emit('active');
    h.answer();
    await step(100);
    expect(h.speech.listens).toEqual([]);
    expect(h.coordinator.state).toBe('idle');
  });

  it('with the permission already given, a background interrupts at once', async () => {
    const h = await dialog();
    h.permissions.granted = true;
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    expect(await turn.result).toMatchObject({ error: 'aborted', kind: 'interrupted' });
    expect(h.coordinator.state).toBe('interrupted');
  });
});

describe('the permission dialog of the first mic capture', () => {
  async function capture() {
    const h = harness();
    await step();
    // the dialog is up while getUserMedia waits
    h.media.delayMs = 100;
    const started = h.coordinator.mic.start();
    await step(50);
    h.lifecycle.emit('background');
    return { ...h, started };
  }

  it('pause, grant and resume end with one live track', async () => {
    const h = await capture();
    expect(h.coordinator.state).toBe('capture');
    h.lifecycle.emit('active');
    expect(await drive(h.started)).toMatchObject({ ok: true });
    expect(h.coordinator.stats.liveMicTracks).toBe(1);
    expect(h.media.constraints).toHaveLength(1);
    expect(h.coordinator.state).toBe('capture');
  });

  it('a background that is still there at the answer interrupts', async () => {
    const h = await capture();
    expect(await drive(h.started)).toEqual({ ok: false, error: 'aborted' });
    await drive(pause(200));
    expect(h.coordinator.stats.liveMicTracks).toBe(0);
    expect(h.coordinator.state).toBe('interrupted');
  });
});

describe('the background exception is the asking activity\'s own', () => {
  const settle = () => step(50);

  /** A first capture whose `getUserMedia` waits `askMs`, as behind the dialog. */
  async function asking(askMs: number) {
    const h = harness();
    await step();
    h.media.delayMs = askMs;
    const first = h.coordinator.mic.start();
    await settle();
    return { ...h, first };
  }

  it('a capture that replaced the asking one is interrupted at once', async () => {
    const h = await asking(10_000);
    h.permissions.granted = true;
    h.media.delayMs = 5;
    const second = h.coordinator.mic.start();
    expect(await h.first).toEqual({ ok: false, error: 'aborted' });
    expect(await drive(second)).toMatchObject({ ok: true });
    expect(h.coordinator.stats.liveMicTracks).toBe(1);

    h.lifecycle.emit('background');
    expect(h.coordinator.stats.liveMicTracks).toBe(0);
    expect(h.coordinator.state).toBe('interrupted');

    // the first request is answered now: nothing changes
    await step(11_000);
    expect(h.media.tracks).toHaveLength(2);
    expect(h.coordinator.stats.liveMicTracks).toBe(0);
    expect(h.coordinator.state).toBe('interrupted');
  });

  it('nothing new starts during a deferred background', async () => {
    const h = await asking(100);
    h.lifecycle.emit('background');

    expect(await drive(h.coordinator.mic.start())).toEqual({ ok: false, error: 'aborted' });
    expect(await drive(h.coordinator.clips.play('c1'))).toBe(false);
    const turn = h.coordinator.speech.listen(LISTEN);
    expect(await drive(turn.result)).toMatchObject({ error: 'aborted', kind: 'interrupted' });
    expect(await drive(h.coordinator.voice.speak('hola', 'es-MX'))).toBe(false);
    expect(h.media.constraints).toHaveLength(1);
    expect(h.speech.listens).toEqual([]);
    expect(h.voice.spoken).toEqual([]);

    // the asking capture is untouched
    expect(h.coordinator.state).toBe('capture');
    h.lifecycle.emit('active');
    expect(await drive(h.first)).toMatchObject({ ok: true });
    expect(h.coordinator.stats.liveMicTracks).toBe(1);
  });

  it('cancelling the asking turn during a deferred background interrupts at once', async () => {
    const h = await dialog();
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    turn.cancel();
    expect(h.coordinator.state).toBe('interrupted');
    expect(await drive(h.coordinator.mic.start())).toEqual({ ok: false, error: 'aborted' });
    expect(h.media.constraints).toEqual([]);
    h.answer();
    await step(100);
    expect(h.speech.listens).toEqual([]);
    expect(h.coordinator.state).toBe('interrupted');
  });

  it('a turn that ends by itself during a deferred background leaves it interrupted', async () => {
    const h = await dialog();
    const turn = h.coordinator.speech.listen(LISTEN);
    await step(40);
    h.lifecycle.emit('background');
    // the turn's audio-start watchdog runs out while the dialog is still up
    expect(await drive(turn.result)).toMatchObject({ error: 'audio-capture' });
    expect(h.coordinator.state).toBe('interrupted');
    expect(await drive(h.coordinator.clips.play('c1'))).toBe(false);
    h.answer();
    await step(100);
    expect(h.speech.listens).toEqual([]);
    expect(h.coordinator.state).toBe('interrupted');
  });

  it('an audio interruption during a deferred background keeps the background', async () => {
    const h = await asking(100);
    h.lifecycle.emit('background');
    h.session.interruption('began');
    expect(await h.first).toEqual({ ok: false, error: 'aborted' });
    h.session.interruption('ended');
    expect(h.coordinator.state).toBe('interrupted');
    expect(await drive(h.coordinator.mic.start())).toEqual({ ok: false, error: 'aborted' });
    await step(200);
    expect(h.media.constraints).toHaveLength(1);
    expect(h.coordinator.stats.liveMicTracks).toBe(0);
    h.lifecycle.emit('active');
    expect(h.coordinator.state).toBe('idle');
  });
});
