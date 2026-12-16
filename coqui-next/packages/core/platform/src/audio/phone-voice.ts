// phone_voice.dart: the choice of the offline voice and one text at a time, on a Synthesizer; and
// channel_synthesizer.dart: the phone's own text-to-speech (`CoquiVoice`) as that Synthesizer.
// The browser's Synthesizer is web-phone-voice.ts.
import type { PhoneVoice } from '@coqui/contracts';
import { remover } from '../native-listener';
import type { NativeVoice, NativeVoicePlugin } from './native-audio-plugins';
import { takeNativeId } from './native-ids';
import { deferred, startTimeout, type StartTimer } from './timers';

/** One voice of the device's speech synthesis, as far as choosing one needs. */
export interface SynthesisVoice {
  /** The voice's language tag as the platform reports it (`es-US`, `es_US`). */
  readonly lang: string;
  /** Whether the voice runs on the device (works offline, costs nothing). */
  readonly local: boolean;
}

/** The device's speech synthesis. Any member may throw: SynthesisPhoneVoice guards every call. */
export interface Synthesizer<V extends SynthesisVoice = SynthesisVoice> {
  voices(): readonly V[];
  /** `listener` runs whenever the list of voices may have changed. */
  onVoicesChanged(listener: () => void): void;
  /** Whether something is being said or waits to be said, also text this voice did not start. */
  readonly busy: boolean;
  /** Starts saying `text` at once. Exactly one of the callbacks runs when it is over. */
  speak(text: string, voice: V, callbacks: { onEnd(): void; onError(): void }): void;
  /** Stops all speech. The platform may then call a callback of the text it stopped. */
  cancel(): void;
}

const AMERICAS = new Set(
  '419 ar bo cl co cr cu do ec gt hn mx ni pa pe pr py sv us uy ve'.split(' '),
);

/** The Americas in the order a learner of US or Puerto Rican Spanish wants them. */
const AMERICAS_ORDER = ['us', 'mx', '419', 'pr', 'co'];

const REGION_TAG = /^(?:[a-z]{2}|\d{3})$/;

function parseTag(raw: string): { tag: string; language: string; region: string } {
  const tag = raw.trim().replaceAll('_', '-').toLowerCase();
  const parts = tag.split('-');
  const region = parts.slice(1).find((part) => REGION_TAG.test(part)) ?? '';
  return { tag, language: parts[0] ?? '', region };
}

// phone_voice.dart: chooseVoice
/**
 * The offline voice that says `locale` best, or null. Network voices are never chosen. Order: the
 * same tag, else the same language. For a Spanish locale of the Americas, the Americas come first
 * (US, MX, 419, PR, CO, any other), then plain `es`, then Spain. Otherwise the platform's own
 * order of the language.
 */
export function chooseVoice<V extends SynthesisVoice>(
  voices: Iterable<V>,
  locale: string,
): V | null {
  const want = parseTag(locale);
  if (want.language === '') return null;
  const americas = want.language === 'es' && AMERICAS.has(want.region);
  let best: V | null = null;
  let bestRank = Number.MAX_SAFE_INTEGER;
  for (const voice of voices) {
    let rank: number;
    try {
      if (!voice.local) continue;
      const have = parseTag(voice.lang);
      if (have.language === '') continue;
      if (have.tag === want.tag) return voice;
      if (have.language !== want.language) continue;
      if (!americas) {
        rank = 0;
      } else {
        const i = AMERICAS_ORDER.indexOf(have.region);
        rank =
          i >= 0
            ? i
            : AMERICAS.has(have.region)
              ? AMERICAS_ORDER.length
              : have.region === ''
                ? AMERICAS_ORDER.length + 1
                : AMERICAS_ORDER.length + 2;
      }
    } catch {
      continue;
    }
    if (rank < bestRank) {
      best = voice;
      bestRank = rank;
    }
  }
  return best;
}

/** A browser can swallow an utterance without any event, so a text is given up after this. */
const defaultLimitMs = (text: string): number => 10_000 + 250 * text.length;

interface Turn {
  readonly done: ReturnType<typeof deferred<boolean>>;
  over: boolean;
  cancelTimer: (() => void) | null;
}

export interface SynthesisPhoneVoiceOptions {
  limitMs?: (text: string) => number;
  startTimer?: StartTimer;
}

// phone_voice.dart: SynthesisPhoneVoice. `speak` calls the synthesizer's own speak before it
// returns: a browser lets speech start only inside the learner's tap.
export class SynthesisPhoneVoice<V extends SynthesisVoice> implements PhoneVoice {
  private known: readonly V[] = [];
  private turn: Turn | null = null;
  private readonly limitMs: (text: string) => number;
  private readonly startTimer: StartTimer;

  constructor(
    private readonly synth: Synthesizer<V>,
    options: SynthesisPhoneVoiceOptions = {},
  ) {
    this.limitMs = options.limitMs ?? defaultLimitMs;
    this.startTimer = options.startTimer ?? startTimeout;
    try {
      synth.onVoicesChanged(() => {
        this.refresh();
      });
    } catch {
      // asked again while nothing is known
    }
    this.refresh();
  }

  private refresh(): void {
    try {
      this.known = [...this.synth.voices()];
    } catch {
      this.known = [];
    }
  }

  // Older Safari has no voiceschanged: while nothing is known, ask again.
  private pick(locale: string): V | null {
    if (this.known.length === 0) this.refresh();
    return chooseVoice(this.known, locale);
  }

  private busy(): boolean {
    try {
      return this.synth.busy;
    } catch {
      return false;
    }
  }

  private cancel(): void {
    try {
      this.synth.cancel();
    } catch {
      // nothing to stop
    }
  }

  private settle(turn: Turn, said: boolean): void {
    if (turn.over) return;
    turn.over = true;
    turn.cancelTimer?.();
    turn.cancelTimer = null;
    if (this.turn === turn) this.turn = null;
    turn.done.resolve(said);
  }

  canSpeak(locale: string): boolean {
    try {
      return this.pick(locale) !== null;
    } catch {
      return false;
    }
  }

  speak(text: string, locale: string): Promise<boolean> {
    try {
      return this.say(text, locale);
    } catch {
      return Promise.resolve(false);
    }
  }

  private say(text: string, locale: string): Promise<boolean> {
    // The old turn ends before cancel: Safari ends it and Chrome errors it, both on cancel.
    const previous = this.turn;
    if (previous !== null) this.settle(previous, false);
    // No cancel when idle: some browsers swallow a speak that follows a needless cancel.
    if (previous !== null || this.busy()) this.cancel();
    if (text.trim() === '') return Promise.resolve(false);
    const voice = this.pick(locale);
    if (voice === null) return Promise.resolve(false);
    const turn: Turn = { done: deferred<boolean>(), over: false, cancelTimer: null };
    this.turn = turn;
    try {
      this.synth.speak(text, voice, {
        onEnd: () => {
          this.settle(turn, true);
        },
        onError: () => {
          this.settle(turn, false);
        },
      });
    } catch {
      this.settle(turn, false);
      return turn.done.promise;
    }
    if (this.turn === turn) {
      let limit: number;
      try {
        limit = this.limitMs(text);
      } catch {
        limit = defaultLimitMs(text);
      }
      turn.cancelTimer = this.startTimer(limit, () => {
        if (this.turn !== turn) return;
        this.settle(turn, false);
        this.cancel();
      });
    }
    return turn.done.promise;
  }

  stop(): Promise<void> {
    const turn = this.turn;
    if (turn !== null) {
      this.settle(turn, false);
      this.cancel();
    }
    return Promise.resolve();
  }
}

const sameVoices = (a: readonly NativeVoice[], b: readonly NativeVoice[]): boolean =>
  a.length === b.length &&
  a.every((x, i) => {
    const y = b[i];
    return y !== undefined && x.id === y.id && x.lang === y.lang && x.local === y.local;
  });

const ignore = (): void => undefined;

/** The plugin's answer as this code reads it: a malformed entry is skipped. */
function readVoices(raw: unknown): readonly NativeVoice[] | null {
  if (!Array.isArray(raw)) return null;
  return (raw as unknown[]).filter((entry): entry is NativeVoice => {
    if (typeof entry !== 'object' || entry === null) return false;
    return (
      typeof Reflect.get(entry, 'id') === 'string' &&
      typeof Reflect.get(entry, 'lang') === 'string' &&
      typeof Reflect.get(entry, 'local') === 'boolean'
    );
  });
}

// channel_synthesizer.dart: ChannelSynthesizer. The native side lists no network voice as local,
// and a voice that is not local is never chosen.
export class NativeSynthesizer implements Synthesizer<NativeVoice> {
  private readonly listeners: (() => void)[] = [];
  private readonly pending = new Map<number, { onEnd(): void; onError(): void }>();
  private known: readonly NativeVoice[] = [];
  private loaded = false;
  private loading = false;
  private loadAgain = false;
  private disposed = false;
  private readonly removers: (() => void)[];

  constructor(
    private readonly plugin: NativeVoicePlugin,
    /** A `done` for a text that is over was dropped. */
    private readonly onStale: () => void = ignore,
  ) {
    // Both listener calls reach native before any later call, so no event is missed.
    this.removers = [
      remover(
        plugin.addListener('voicesChanged', () => {
          this.requestLoad();
        }),
      ),
      remover(
        plugin.addListener('done', (event) => {
          this.finish(event.id, event.ok);
        }),
      ),
    ];
    this.requestLoad();
  }

  /** Removes the native listeners, also those still being added. */
  dispose(): void {
    this.disposed = true;
    for (const remove of this.removers.splice(0)) remove();
  }

  private requestLoad(): void {
    if (this.disposed) return;
    if (this.loading) {
      this.loadAgain = true;
      return;
    }
    this.loading = true;
    void this.load();
  }

  // channel_synthesizer.dart: _load
  private async load(): Promise<void> {
    try {
      const list = readVoices((await this.plugin.voices()).voices);
      if (list !== null) {
        this.loaded = true;
        const changed = !sameVoices(this.known, list);
        this.known = list;
        if (changed) {
          for (const listener of [...this.listeners]) {
            try {
              listener();
            } catch {
              // one listener's failure is not another's
            }
          }
        }
      }
    } catch {
      // A failed load keeps the voices already known.
    } finally {
      this.loading = false;
      if (this.loadAgain) {
        this.loadAgain = false;
        this.requestLoad();
      }
    }
  }

  voices(): readonly NativeVoice[] {
    // One good load answers every later ask, also an empty one; only voicesChanged loads again.
    if (!this.loaded && !this.loading) this.requestLoad();
    return this.known;
  }

  onVoicesChanged(listener: () => void): void {
    this.listeners.push(listener);
  }

  get busy(): boolean {
    return this.pending.size > 0;
  }

  private finish(id: number, ok: boolean): void {
    const callbacks = this.pending.get(id);
    if (callbacks === undefined) {
      this.onStale();
      return;
    }
    this.pending.delete(id);
    if (ok) callbacks.onEnd();
    else callbacks.onError();
  }

  // The answer of `speak` itself for a text already cancelled says nothing.
  private fail(id: number): void {
    if (this.pending.has(id)) this.finish(id, false);
  }

  speak(text: string, voice: NativeVoice, callbacks: { onEnd(): void; onError(): void }): void {
    const id = takeNativeId(this.plugin, 0);
    this.pending.set(id, callbacks);
    void this.plugin.speak({ id, text, voice: voice.id }).then(
      ({ started }) => {
        if (!started) this.fail(id);
      },
      () => {
        this.fail(id);
      },
    );
  }

  cancel(): void {
    this.pending.clear();
    void this.plugin.stop().catch(ignore);
  }
}
