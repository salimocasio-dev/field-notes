import {
  normalizeForLanguage,
  SPANISH,
  type Clock,
  type KeyValueStore,
  type Language,
  type SpeechListener,
  type SpeechResult,
  type SpeechTurn,
} from '@coqui/contracts';
import { dartTrim } from './call-text.ts';
import { SPEAK_WORDING } from './wording.ts';

export interface VoiceTarget {
  readonly word: string;
  readonly forms: readonly string[];
}

export interface VoiceLine {
  readonly text: string;
  readonly hint?: string;
  readonly targets: readonly VoiceTarget[];
}

export interface VoiceTestLabels {
  readonly listening: string;
  readonly processing: string;
  readonly unavailable: string;
  readonly again: string;
  readonly mic: string;
  readonly next: string;
  readonly progress: string;
}

export interface VoiceTestContent {
  readonly lines: readonly VoiceLine[];
  readonly labels: VoiceTestLabels;
}

export const VOICE_TEST_STATES = ['load', 'ready', 'listen', 'proc', 'done', 'end'] as const;
export type VoiceTestState = (typeof VOICE_TEST_STATES)[number];

export interface VoiceLineRun {
  readonly i: number;
  readonly line: string;
  tried: boolean;
  ok: boolean;
  alts: string[];
  ms: number;
  err: string;
}

export const VOICE_TEST_LIMIT_MS = 6000;
export const VOICE_TEST_UNAVAILABLE_ERRORS: ReadonlySet<string> = new Set([
  'not-allowed',
  'service-not-allowed',
  'network',
  'audio-capture',
  'language-not-supported',
]);

export const VOICE_TEST_SPACE = 'hablaprueba';
export const VOICE_TEST_RUN_KEY = 'run';

export interface VoiceTestSnapshot {
  readonly state: VoiceTestState;
  readonly index: number;
  readonly total: number;
  readonly tried: number;
  readonly right: number;
  readonly runDone: boolean;
  readonly unavailable: string;
  readonly status: string;
  readonly result: string;
  readonly currentLine: VoiceLine | null;
  readonly currentRun: VoiceLineRun | null;
  readonly runLines: readonly VoiceLineRun[];
}

/**
 * Rule for "heard right": for EVERY target, at least one accepted form appears
 * in at least one recognition alternative on word boundaries (`voiceHeard`).
 */
export function voiceHeard(
  line: VoiceLine,
  alternatives: readonly string[],
  language: Language = SPANISH,
): boolean {
  const normalizedAlts = alternatives.map((alt) => normalizeForLanguage(language, alt));
  return line.targets.every((target) =>
    target.forms.some((form) => {
      const needle = ` ${dartTrim(normalizeForLanguage(language, form))} `;
      if (dartTrim(needle) === '') return false;
      return normalizedAlts.some((alt) => alt.includes(needle));
    }),
  );
}

/** Twelve-line voice readiness test controller (`voice_test_controller.dart`). */
export class VoiceTestController {
  readonly speech: SpeechListener;
  readonly clock: Clock;
  readonly content: VoiceTestContent;
  readonly store: KeyValueStore | null;
  readonly language: Language;

  #state: VoiceTestState = 'load';
  #index = 0;
  #runLines: VoiceLineRun[] = [];
  #right = 0;
  #runDone = false;
  #unavailable = '';
  #runTime = '';
  #disposed = false;
  #activeTurn: SpeechTurn | null = null;
  #attemptId = 0;
  readonly #listeners = new Set<() => void>();
  #snapshot: VoiceTestSnapshot;

  constructor(options: {
    readonly speech: SpeechListener;
    readonly clock: Clock;
    readonly content: VoiceTestContent;
    readonly store?: KeyValueStore | null;
    readonly language?: Language;
  }) {
    this.speech = options.speech;
    this.clock = options.clock;
    this.content = options.content;
    this.store = options.store ?? null;
    this.language = options.language ?? SPANISH;
    this.#newRun();
    this.#snapshot = this.#buildSnapshot();
  }

  get state(): VoiceTestState {
    return this.#state;
  }
  get i(): number {
    return this.#index;
  }
  get n(): number {
    return this.content.lines.length;
  }
  get tried(): number {
    return this.#runLines.filter((entry) => entry.tried).length;
  }
  get right(): number {
    return this.#right;
  }
  get runDone(): boolean {
    return this.#runDone;
  }
  get unavailable(): string {
    return this.#unavailable;
  }
  get runLines(): readonly VoiceLineRun[] {
    return this.#runLines;
  }
  get line(): VoiceLine | undefined {
    return this.content.lines[this.#index];
  }
  get current(): VoiceLineRun | undefined {
    return this.#runLines[this.#index];
  }
  get status(): string {
    if (this.#state === 'listen') return this.content.labels.listening;
    if (this.#state === 'proc') return this.content.labels.processing;
    return '';
  }
  get result(): string {
    return SPEAK_WORDING.voiceTestResult(this.#right, this.n);
  }

  getSnapshot(): VoiceTestSnapshot {
    return this.#snapshot;
  }

  subscribe(listener: () => void): () => void {
    this.#listeners.add(listener);
    return () => {
      this.#listeners.delete(listener);
    };
  }

  #buildSnapshot(): VoiceTestSnapshot {
    return Object.freeze({
      state: this.#state,
      index: this.#index,
      total: this.n,
      tried: this.tried,
      right: this.#right,
      runDone: this.#runDone,
      unavailable: this.#unavailable,
      status: this.status,
      result: this.result,
      currentLine: this.line ?? null,
      currentRun: this.current ?? null,
      runLines: this.#runLines.map((entry) => ({ ...entry, alts: [...entry.alts] })),
    });
  }

  #notify(): void {
    if (this.#disposed) return;
    this.#snapshot = this.#buildSnapshot();
    for (const listener of [...this.#listeners]) {
      listener();
    }
  }

  #set(nextState: VoiceTestState): void {
    this.#state = nextState;
    this.#notify();
  }

  #countRight(): number {
    return this.#runLines.filter((entry) => entry.ok).length;
  }

  #newRun(): void {
    this.#index = 0;
    this.#right = 0;
    this.#runDone = false;
    this.#unavailable = '';
    this.#runTime = new Date(this.clock.nowMs()).toISOString();
    this.#runLines = this.content.lines.map((entry, idx) => ({
      i: idx + 1,
      line: entry.text,
      tried: false,
      ok: false,
      alts: [],
      ms: 0,
      err: '',
    }));
  }

  #save(): void {
    if (this.store === null) return;
    try {
      const payload = JSON.stringify({
        v: 1,
        t: this.#runTime,
        lang: this.language.recognitionLocale,
        src: 'mic',
        ua: '',
        n: this.n,
        right: this.#right,
        done: this.#runDone,
        unavailable: this.#unavailable,
        lines: this.#runLines.map((entry) => ({
          i: entry.i,
          line: entry.line,
          tried: entry.tried,
          ok: entry.ok,
          alts: entry.alts,
          conf: [],
          ms: entry.ms,
          err: entry.err,
        })),
      });
      void this.store.write(VOICE_TEST_RUN_KEY, payload).catch(() => undefined);
    } catch {
      // Never block voice test flow on storage failure.
    }
  }

  #cancelActiveTurn(): void {
    const turn = this.#activeTurn;
    this.#activeTurn = null;
    if (turn === null) return;
    try {
      turn.cancel();
    } catch {
      // Safe no-op if turn already settled.
    }
  }

  async start(): Promise<void> {
    this.#attemptId += 1;
    this.#cancelActiveTurn();
    this.#newRun();
    this.#set('load');
    let ok: boolean;
    try {
      ok = await this.speech.available();
    } catch {
      ok = false;
    }
    if (this.#disposed) return;
    if (!ok) {
      this.#unavailable = 'unavailable';
      this.#runDone = true;
      this.#showEnd();
      return;
    }
    if (this.n === 0) {
      this.#runDone = true;
      this.#showEnd();
      return;
    }
    this.#set('ready');
  }

  #showEnd(): void {
    this.#right = this.#countRight();
    this.#set('end');
  }

  async onMic(): Promise<void> {
    if (this.#state !== 'ready') return;
    this.#cancelActiveTurn();
    const attempt = ++this.#attemptId;
    this.#set('listen');
    const k = this.#index;
    let proc = false;
    let settled = false;
    let turn: SpeechTurn | null = null;
    let speechResult: SpeechResult;

    try {
      turn = this.speech.listen({
        locale: this.language.recognitionLocale,
        limitMs: VOICE_TEST_LIMIT_MS,
        maxAlternatives: 5,
      });
      this.#activeTurn = turn;
      void turn.speechEnd
        .then(() => {
          if (settled || proc || this.#disposed || attempt !== this.#attemptId) return;
          proc = true;
          if (this.#state === 'listen') this.#set('proc');
        })
        .catch(() => undefined);
      speechResult = await turn.result;
    } catch {
      speechResult = {
        alternatives: [],
        error: 'not-allowed',
        msToSound: null,
        confidence: null,
      };
    }

    if (turn !== null && this.#activeTurn === turn) {
      this.#activeTurn = null;
    }
    settled = true;
    if (this.#disposed || attempt !== this.#attemptId || k !== this.#index) return;
    const entry = this.#runLines[k];
    const targetLine = this.content.lines[k];
    if (entry === undefined || targetLine === undefined) return;

    entry.tried = true;
    entry.alts = [...speechResult.alternatives];
    entry.ms =
      speechResult.msToSound === null || speechResult.msToSound < 0
        ? 0
        : speechResult.msToSound;
    entry.err = speechResult.error ?? '';

    if (entry.err !== '' && VOICE_TEST_UNAVAILABLE_ERRORS.has(entry.err)) {
      entry.ok = false;
      this.#unavailable = entry.err;
      this.#runDone = true;
      this.#save();
      this.#showEnd();
      return;
    }

    entry.ok =
      entry.alts.length > 0 && voiceHeard(targetLine, entry.alts, this.language);
    this.#right = this.#countRight();
    this.#save();
    this.#set('done');
  }

  onNext(): void {
    if (this.#state !== 'done') return;
    if (this.#index < this.n - 1) {
      this.#index += 1;
      this.#set('ready');
    } else {
      this.#runDone = true;
      this.#save();
      this.#showEnd();
    }
  }

  dispose(): void {
    this.#disposed = true;
    this.#attemptId += 1;
    this.#cancelActiveTurn();
    this.#listeners.clear();
  }
}
