// phone_voice_test.dart and phone_voice_channel_test.dart.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  chooseVoice,
  NativeSynthesizer,
  SynthesisPhoneVoice,
  type Synthesizer,
  type SynthesisVoice,
} from '../src/audio/phone-voice';
import { drive, FakeVoicePlugin } from './audio-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const v = (lang: string, local = true): SynthesisVoice => ({ lang, local });
const pick = (voices: SynthesisVoice[], locale: string) => chooseVoice(voices, locale)?.lang;

describe('chooseVoice', () => {
  it('only local voices, the exact tag first, never another language', () => {
    expect(pick([v('es-US', false), v('es-ES')], 'es-US')).toBe('es-ES');
    expect(pick([v('es-MX'), v('es-US')], 'es-US')).toBe('es-US');
    expect(pick([v('en-US')], 'es-US')).toBeUndefined();
    expect(pick([v('es-ES')], '')).toBeUndefined();
    expect(pick([v('ES_us')], 'es-US')).toBe('ES_us');
  });

  it('for the Americas: the Americas before plain es and Spain, in order', () => {
    const voices = [v('es-ES'), v('es'), v('es-CL'), v('es-CO'), v('es-419'), v('es-MX')];
    expect(pick(voices, 'es-US')).toBe('es-MX');
    expect(pick(voices.slice(0, 3), 'es-PR')).toBe('es-CL');
    expect(pick(voices.slice(0, 2), 'es-US')).toBe('es');
    expect(pick([v('es-MX'), v('es-ES')], 'es-ES')).toBe('es-ES');
    expect(pick([v('es-CO'), v('es-MX')], 'es-ES')).toBe('es-CO');
  });
});

class FakeSynth implements Synthesizer {
  list: SynthesisVoice[] = [v('es-US')];
  busy = false;
  readonly calls: string[] = [];
  end: (() => void)[] = [];
  error: (() => void)[] = [];
  changed = (): void => undefined;
  voices() {
    return this.list;
  }
  onVoicesChanged(listener: () => void) {
    this.changed = listener;
  }
  speak(text: string, _voice: SynthesisVoice, on: { onEnd(): void; onError(): void }) {
    this.calls.push(`speak ${text}`);
    this.end.push(() => {
      on.onEnd();
    });
    this.error.push(() => {
      on.onError();
    });
  }
  cancel() {
    this.calls.push('cancel');
  }
}

describe('SynthesisPhoneVoice', () => {
  it('asks again while no voice is known, and follows voiceschanged', () => {
    const synth = new FakeSynth();
    synth.list = [];
    const voice = new SynthesisPhoneVoice(synth);
    expect(voice.canSpeak('es-US')).toBe(false);
    synth.list = [v('es-US')];
    expect(voice.canSpeak('es-US')).toBe(true);
    synth.list = [];
    synth.changed();
    expect(voice.canSpeak('es-US')).toBe(false);
  });

  it('speaks inside the call; true at its end, false on an error', async () => {
    const synth = new FakeSynth();
    const voice = new SynthesisPhoneVoice(synth);
    const first = voice.speak('1', 'es-US');
    expect(synth.calls).toEqual(['speak 1']);
    synth.end[0]?.();
    expect(await first).toBe(true);
    const second = voice.speak('2', 'es-US');
    synth.error[1]?.();
    expect(await second).toBe(false);
  });

  it('one text at a time: a replacement ends the old one before cancel', async () => {
    const synth = new FakeSynth();
    const voice = new SynthesisPhoneVoice(synth);
    const first = voice.speak('1', 'es-US');
    const second = voice.speak('2', 'es-US');
    synth.end[0]?.();
    expect(await first).toBe(false);
    synth.end[1]?.();
    expect(await second).toBe(true);
    expect(synth.calls).toEqual(['speak 1', 'cancel', 'speak 2']);
  });

  it('cancels speech it did not start; stop is silent when idle', async () => {
    const synth = new FakeSynth();
    synth.busy = true;
    const voice = new SynthesisPhoneVoice(synth);
    const said = voice.speak('1', 'es-US');
    expect(synth.calls[0]).toBe('cancel');
    await voice.stop();
    expect(await said).toBe(false);
    const count = synth.calls.length;
    await voice.stop();
    expect(synth.calls).toHaveLength(count);
  });

  it('blank text and an unknown locale are false', async () => {
    const voice = new SynthesisPhoneVoice(new FakeSynth());
    expect(await voice.speak('  ', 'es-US')).toBe(false);
    expect(await voice.speak('1', 'fr-FR')).toBe(false);
  });

  it('gives up a swallowed text and cancels', async () => {
    const synth = new FakeSynth();
    const voice = new SynthesisPhoneVoice(synth);
    const said = voice.speak('12', 'es-US');
    await vi.advanceTimersByTimeAsync(10_499);
    expect(synth.calls).toEqual(['speak 12']);
    await vi.advanceTimersByTimeAsync(1);
    expect(await said).toBe(false);
    expect(synth.calls).toEqual(['speak 12', 'cancel']);
  });

  it('nothing throws and every promise resolves when everything throws', async () => {
    const boom = (): never => {
      throw new Error('boom');
    };
    const voice = new SynthesisPhoneVoice({
      voices: () => [v('es-US')],
      onVoicesChanged: boom,
      get busy(): boolean {
        return boom();
      },
      speak: boom,
      cancel: boom,
    });
    expect(await voice.speak('1', 'es-US')).toBe(false);
    await voice.stop();
  });
});

describe('the native synthesizer', () => {
  const setup = async (plugin = new FakeVoicePlugin()) => {
    const onStale = vi.fn();
    const voice = new SynthesisPhoneVoice(new NativeSynthesizer(plugin, onStale));
    await vi.advanceTimersByTimeAsync(1);
    return { plugin, voice, onStale };
  };

  it('skips malformed voices and never takes a network one', async () => {
    const plugin = new FakeVoicePlugin();
    plugin.list = ['junk', { id: 'n', lang: 'es-US', local: false }, { id: 'ok', lang: 'es-ES', local: true }] as never;
    const { voice } = await setup(plugin);
    void voice.speak('1', 'es-US');
    expect(plugin.spoken[0]?.voice).toBe('ok');
  });

  it('true only after "done" for its id; an unknown id is counted and ignored', async () => {
    const plugin = new FakeVoicePlugin();
    plugin.auto = false;
    const { voice, onStale } = await setup(plugin);
    let said: boolean | null = null;
    void voice.speak('1', 'es-US').then((value) => (said = value));
    plugin.done(99, true);
    await vi.advanceTimersByTimeAsync(1);
    expect(said).toBeNull();
    expect(onStale).toHaveBeenCalledOnce();
    plugin.done(0, true);
    await vi.advanceTimersByTimeAsync(1);
    expect(said).toBe(true);
  });

  it('a speak that did not start, or rejects, is false', async () => {
    const plugin = new FakeVoicePlugin();
    const { voice } = await setup(plugin);
    plugin.speak = () => Promise.resolve({ started: false });
    expect(await drive(voice.speak('1', 'es-US'))).toBe(false);
    plugin.speak = () => Promise.reject(new Error('no engine'));
    expect(await drive(voice.speak('1', 'es-US'))).toBe(false);
  });

  it('a second speak stops the first; voicesChanged loads the list again', async () => {
    const plugin = new FakeVoicePlugin();
    plugin.auto = false;
    plugin.list = [];
    const { voice } = await setup(plugin);
    expect(voice.canSpeak('es-US')).toBe(false);
    plugin.list = [{ id: 'us', lang: 'es-US', local: true }];
    plugin.events.emit('voicesChanged');
    await vi.advanceTimersByTimeAsync(1);
    const first = voice.speak('1', 'es-US');
    void voice.speak('2', 'es-US');
    expect(await first).toBe(false);
    expect(plugin.calls.slice(-3)).toEqual(['speak', 'stop', 'speak']);
  });
});
