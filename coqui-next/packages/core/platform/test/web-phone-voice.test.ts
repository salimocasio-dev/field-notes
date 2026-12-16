// phone_voice_web_test.dart.
import { describe, expect, it } from 'vitest';
import { createWebPhoneVoice } from '../src/audio/web-phone-voice';

class Utterance {
  voice: unknown = null;
  lang = '';
  onend: (() => void) | null = null;
  onerror: (() => void) | null = null;
  constructor(readonly text: string) {}
}

function browser(voices: unknown[]) {
  const said: Utterance[] = [];
  const calls: string[] = [];
  let changed = (): void => undefined;
  const speech = {
    speaking: false,
    pending: false,
    getVoices: () => voices,
    addEventListener: (_name: string, listener: () => void) => {
      changed = listener;
    },
    speak: (u: Utterance) => {
      calls.push('speak');
      said.push(u);
    },
    cancel: () => {
      calls.push('cancel');
    },
  };
  const scope = { speechSynthesis: speech, SpeechSynthesisUtterance: Utterance };
  return { scope, said, calls, change: () => {
    changed();
  }, voices };
}

describe('the browser voice', () => {
  it('is null without speech synthesis or utterances', () => {
    expect(createWebPhoneVoice({ scope: {} })).toBeNull();
    expect(createWebPhoneVoice({ scope: { speechSynthesis: {} } })).toBeNull();
  });

  it('counts only localService voices, skipping bad entries, and sets up the utterance', async () => {
    const b = browser([
      null,
      7,
      { lang: 5, localService: true },
      { lang: 'es-US', localService: 'yes' },
      { lang: 'es-ES', localService: true },
      { lang: 'es-MX', localService: true },
    ]);
    const voice = createWebPhoneVoice({ scope: b.scope });
    const spoken = voice?.speak('1', 'es-US');
    expect(b.said[0]).toMatchObject({ text: '1', lang: 'es-MX', voice: { lang: 'es-MX' } });
    b.said[0]?.onend?.();
    expect(await spoken).toBe(true);
  });

  it('follows voiceschanged; an error is false; stop cancels', async () => {
    const b = browser([]);
    const voice = createWebPhoneVoice({ scope: b.scope });
    expect(voice?.canSpeak('es-US')).toBe(false);
    b.voices.push({ lang: 'es-US', localService: true });
    b.change();
    expect(voice?.canSpeak('es-US')).toBe(true);
    const failed = voice?.speak('1', 'es-US');
    b.said[0]?.onerror?.();
    expect(await failed).toBe(false);
    const stopped = voice?.speak('2', 'es-US');
    await voice?.stop();
    expect(await stopped).toBe(false);
    expect(b.calls.at(-1)).toBe('cancel');
  });

  it('a throwing speak is false', async () => {
    const b = browser([{ lang: 'es-US', localService: true }]);
    b.scope.speechSynthesis.speak = () => {
      throw new Error('no');
    };
    expect(await createWebPhoneVoice({ scope: b.scope })?.speak('1', 'es-US')).toBe(false);
  });
});
