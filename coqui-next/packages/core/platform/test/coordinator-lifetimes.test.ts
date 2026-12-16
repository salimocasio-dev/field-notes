// A coordinator made after another was disposed, over the same native plugins: the old one's late
// events and listeners do not reach the new one.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { drive, FakeSpeechPlugin, FakeVoicePlugin, pause } from './audio-fakes';
import { harness } from './audio-harness';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);
const LISTEN = { locale: 'es-US', limitMs: 6000 };

const listeners = (speech: FakeSpeechPlugin, voice: FakeVoicePlugin): number[] => [
  speech.events.count('status'),
  speech.events.count('result'),
  speech.events.count('outcome'),
  voice.events.count('done'),
  voice.events.count('voicesChanged'),
];

describe('a second coordinator over the same plugins', () => {
  it('ignores the late events of the disposed one', async () => {
    const speech = new FakeSpeechPlugin();
    const voice = new FakeVoicePlugin();
    voice.auto = false;
    const shared = { speechPlugin: speech, voicePlugin: voice };
    const a = harness(shared).coordinator;
    await step();
    void a.voice.speak('uno', 'es-US');
    await step(40);
    void a.speech.listen(LISTEN).result;
    await step(100);
    const oldSession = speech.listens[0]?.sessionId ?? -1;
    const oldUtterance = voice.spoken[0]?.id ?? -1;
    a.dispose();
    await step(100);

    const b = harness(shared).coordinator;
    await step();
    const settled: unknown[] = [];
    const turn = b.speech.listen(LISTEN);
    void turn.result.then((value) => settled.push(value));
    await step(100);
    const session = speech.listens.at(-1)?.sessionId ?? -1;
    expect(session).not.toBe(oldSession);
    speech.result(oldSession, ['viejo']);
    speech.outcome(oldSession);
    await step(40);
    expect(settled).toEqual([]);
    speech.result(session, ['nuevo']);
    speech.outcome(session);
    expect(await drive(turn.result)).toMatchObject({ alternatives: ['nuevo'], error: null });

    const said: boolean[] = [];
    void b.voice.speak('dos', 'es-US').then((value) => said.push(value));
    await step(100);
    const utterance = voice.spoken.at(-1)?.id ?? -1;
    expect(utterance).not.toBe(oldUtterance);
    voice.done(oldUtterance, true);
    await step(40);
    expect(said).toEqual([]);
    voice.done(utterance, true);
    await step(40);
    expect(said).toEqual([true]);
  });
});

describe('dispose', () => {
  it('removes every speech and voice listener', async () => {
    const h = harness();
    await step();
    void h.coordinator.speech.listen(LISTEN).result;
    await step(100);
    expect(listeners(h.speech, h.voice)).toEqual([1, 1, 1, 1, 1]);
    h.coordinator.dispose();
    await step(100);
    expect(listeners(h.speech, h.voice)).toEqual([0, 0, 0, 0, 0]);
  });

  it('also those still being added', async () => {
    const speech = new FakeSpeechPlugin();
    const voice = new FakeVoicePlugin();
    for (const plugin of [speech, voice]) {
      const add = plugin.addListener.bind(plugin);
      plugin.addListener = async (name: string, listener: (event: never) => void) => {
        await pause(50);
        return add(name, listener);
      };
    }
    const h = harness({ speechPlugin: speech, voicePlugin: voice });
    void h.coordinator.speech.listen(LISTEN).result;
    await step(10);
    h.coordinator.dispose();
    await step(200);
    expect(listeners(speech, voice)).toEqual([0, 0, 0, 0, 0]);
    // and nothing is asked of a disposed coordinator
    expect(speech.calls).not.toContain('initialize');
  });
});
