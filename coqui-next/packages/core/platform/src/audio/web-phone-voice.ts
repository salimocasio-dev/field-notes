// web_phone_voice.dart: the browser's speech synthesis as the platform's PhoneVoice, with offline
// voices only (`localService`).
import type { PhoneVoice } from '@coqui/contracts';
import {
  SynthesisPhoneVoice,
  type Synthesizer,
  type SynthesisPhoneVoiceOptions,
  type SynthesisVoice,
} from './phone-voice';

interface WebVoice extends SynthesisVoice {
  readonly js: SpeechSynthesisVoice;
}

// web_phone_voice.dart: _WebVoice
function webVoice(js: SpeechSynthesisVoice): WebVoice {
  const lang: unknown = Reflect.get(js, 'lang');
  // only a real boolean true is a voice on the device
  const local: unknown = Reflect.get(js, 'localService');
  return {
    js,
    lang: typeof lang === 'string' ? lang : '',
    local: local === true,
  };
}

// web_phone_voice.dart: _WebSynthesizer
class WebSynthesizer implements Synthesizer<WebVoice> {
  // Chrome collects an utterance that nothing refers to and then never fires its end.
  private live: SpeechSynthesisUtterance | null = null;

  constructor(
    private readonly speech: SpeechSynthesis,
    private readonly Utterance: typeof SpeechSynthesisUtterance,
  ) {}

  voices(): readonly WebVoice[] {
    const out: WebVoice[] = [];
    for (const entry of this.speech.getVoices() as readonly unknown[]) {
      // entries are read one by one, so one bad entry cannot stop the loop
      if (typeof entry === 'object' && entry !== null) out.push(webVoice(entry as SpeechSynthesisVoice));
    }
    return out;
  }

  onVoicesChanged(listener: () => void): void {
    this.speech.addEventListener('voiceschanged', () => {
      listener();
    });
  }

  get busy(): boolean {
    return this.speech.speaking || this.speech.pending;
  }

  speak(text: string, voice: WebVoice, callbacks: { onEnd(): void; onError(): void }): void {
    const utterance = new this.Utterance(text);
    utterance.voice = voice.js;
    utterance.lang = voice.lang;
    const over = (then: () => void): void => {
      if (this.live === utterance) this.live = null;
      then();
    };
    utterance.onend = () => {
      over(() => {
        callbacks.onEnd();
      });
    };
    utterance.onerror = () => {
      over(() => {
        callbacks.onError();
      });
    };
    this.live = utterance;
    try {
      this.speech.speak(utterance);
    } catch (error) {
      this.live = null;
      throw error;
    }
  }

  cancel(): void {
    this.live = null;
    this.speech.cancel();
  }
}

// web_phone_voice.dart: WebPhoneVoice.create. Null when this browser has no synthesis.
export function createWebPhoneVoice(
  options: SynthesisPhoneVoiceOptions & { scope?: object } = {},
): PhoneVoice | null {
  try {
    const scope = options.scope ?? globalThis;
    const speech: unknown = Reflect.get(scope, 'speechSynthesis');
    const utterance: unknown = Reflect.get(scope, 'SpeechSynthesisUtterance');
    if (typeof speech !== 'object' || speech === null || typeof utterance !== 'function') {
      return null;
    }
    return new SynthesisPhoneVoice(
      new WebSynthesizer(
        speech as SpeechSynthesis,
        utterance as typeof SpeechSynthesisUtterance,
      ),
      options,
    );
  } catch {
    return null;
  }
}
