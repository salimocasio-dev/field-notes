// web_recognizer.dart: the browser's recogniser (`SpeechRecognition`), and web_platform.dart's
// createSpeechListener with its session latch.
import type { SpeechListener } from '@coqui/contracts';
import { normalizeConfidence } from '@coqui/contracts';
import { SPEECH_ERROR_KINDS, type SpeechErrorKind } from './speech-errors';
import {
  RecognizerSpeechListener,
  type Recognizer,
  type SpeechLatch,
} from './speech-listener';
import type { StartTimer } from './timers';

interface BrowserAlternative {
  readonly transcript: string;
  readonly confidence?: unknown;
}

interface BrowserResult {
  readonly length: number;
  item(index: number): BrowserAlternative;
}

/** The part of the browser's `SpeechRecognition` used here. */
export interface BrowserRecognition {
  lang: string;
  interimResults: boolean;
  maxAlternatives: number;
  continuous: boolean;
  onspeechstart: ((event: unknown) => void) | null;
  onspeechend: ((event: unknown) => void) | null;
  onaudioend: ((event: unknown) => void) | null;
  onaudiostart: ((event: unknown) => void) | null;
  onresult:
    | ((event: {
        readonly results: { readonly length: number; item(index: number): BrowserResult };
      }) => void)
    | null;
  onerror: ((event: { readonly error?: unknown }) => void) | null;
  onend: ((event: unknown) => void) | null;
  start(): void;
  stop(): void;
  abort(): void;
}

export type BrowserRecognitionClass = new () => BrowserRecognition;

// web_recognizer.dart: webRecognizerClass (juego.js: habSR). Null when neither.
export function webRecognizerClass(scope: object = globalThis): BrowserRecognitionClass | null {
  for (const name of ['SpeechRecognition', 'webkitSpeechRecognition']) {
    const found: unknown = Reflect.get(scope, name);
    if (typeof found === 'function') return found as BrowserRecognitionClass;
  }
  return null;
}

const forward = (listener: (() => void) | null): ((event: unknown) => void) | null =>
  listener === null
    ? null
    : () => {
        listener();
      };

// web_recognizer.dart: WebRecognizer
export class WebRecognizer implements Recognizer {
  private readonly r: BrowserRecognition;
  private max = 5;
  onattemptstart: (() => void) | null = null;

  constructor(make: BrowserRecognitionClass) {
    this.r = new make();
  }

  get lang(): string {
    return this.r.lang;
  }

  set lang(value: string) {
    this.r.lang = value;
  }

  get interimResults(): boolean {
    return this.r.interimResults;
  }

  set interimResults(value: boolean) {
    this.r.interimResults = value;
  }

  get maxAlternatives(): number {
    return this.max;
  }

  set maxAlternatives(value: number) {
    this.max = value < 1 ? 1 : value;
    this.r.maxAlternatives = this.max;
  }

  get continuous(): boolean {
    return this.r.continuous;
  }

  set continuous(value: boolean) {
    this.r.continuous = value;
  }

  get onspeechstart(): (() => void) | null {
    return null;
  }

  set onspeechstart(listener: (() => void) | null) {
    this.r.onspeechstart = forward(listener);
  }

  get onspeechend(): (() => void) | null {
    return null;
  }

  set onspeechend(listener: (() => void) | null) {
    this.r.onspeechend = forward(listener);
  }

  get onaudioend(): (() => void) | null {
    return null;
  }

  set onaudioend(listener: (() => void) | null) {
    this.r.onaudioend = forward(listener);
  }

  get onaudiostart(): (() => void) | null {
    return null;
  }

  set onaudiostart(listener: (() => void) | null) {
    this.r.onaudiostart = forward(listener);
  }

  get onresult(): Recognizer['onresult'] {
    return null;
  }

  set onresult(listener: Recognizer['onresult']) {
    this.r.onresult =
      listener === null
        ? null
        : (event) => {
            if (event.results.length === 0) {
              listener([], null);
              return;
            }
            const last = event.results.item(event.results.length - 1);
            const count = Math.min(last.length, this.max);
            const alternatives: string[] = [];
            for (let i = 0; i < count; i++) alternatives.push(last.item(i).transcript);
            const raw = count > 0 ? last.item(0).confidence : undefined;
            listener(alternatives, normalizeConfidence(typeof raw === 'number' ? raw : null));
          };
  }

  get onerror(): Recognizer['onerror'] {
    return null;
  }

  set onerror(listener: Recognizer['onerror']) {
    this.r.onerror =
      listener === null
        ? null
        : (event) => {
            listener(typeof event.error === 'string' ? event.error : null);
          };
  }

  get onend(): (() => void) | null {
    return null;
  }

  set onend(listener: (() => void) | null) {
    this.r.onend = forward(listener);
  }

  start(): void {
    this.r.start();
  }

  stop(): void {
    this.r.stop();
  }

  abort(): void {
    this.r.abort();
  }
}

const LATCH_KEY = 'coqui.habla.nodisp';

const asKind = (value: string): SpeechErrorKind =>
  SPEECH_ERROR_KINDS.find((kind) => kind === value) ?? 'other';

// web_platform.dart: _SessionSpeechLatch (juego.js: HAB.nd and habNd / habPon), kept in
// sessionStorage as the reason's name. An older build wrote '1' for every reason.
export class SessionSpeechLatch implements SpeechLatch {
  private memory: SpeechErrorKind | null = null;

  constructor(private readonly storage: () => Storage = () => sessionStorage) {}

  get reason(): SpeechErrorKind | null {
    try {
      const value = this.storage().getItem(LATCH_KEY);
      if (value !== null && value !== '') return asKind(value);
    } catch {
      // storage blocked: the memory copy
    }
    return this.memory;
  }

  set(reason: SpeechErrorKind): void {
    this.memory = reason;
    try {
      this.storage().setItem(LATCH_KEY, reason);
    } catch {
      // memory only
    }
  }

  clear(): void {
    this.memory = null;
    try {
      this.storage().removeItem(LATCH_KEY);
    } catch {
      // memory only
    }
  }
}

export interface WebSpeechListenerOptions {
  /** Runs after every recognition: the audio context is resumed. */
  afterRecognition: () => void;
  recognizerClass?: BrowserRecognitionClass | null;
  latch?: SpeechLatch;
  nowMs?: () => number;
  startTimer?: StartTimer;
}

// web_platform.dart: _micState. "granted", "denied", "prompt", or null when it cannot tell.
async function micState(): Promise<string | null> {
  const permissions = (globalThis.navigator as { permissions?: Permissions } | undefined)
    ?.permissions;
  if (permissions === undefined) return null;
  return (await permissions.query({ name: 'microphone' })).state;
}

const isOnline = (): boolean => (globalThis.navigator as { onLine?: boolean }).onLine !== false;

// web_platform.dart: createSpeechListener
export function createWebSpeechListener(options: WebSpeechListenerOptions): SpeechListener {
  const make = options.recognizerClass === undefined ? webRecognizerClass() : options.recognizerClass;
  return new RecognizerSpeechListener({
    makeRecognizer: make === null ? null : () => new WebRecognizer(make),
    online: () => Promise.resolve(isOnline()),
    onlineNow: isOnline,
    micDenied: async () => (await micState()) === 'denied',
    micGranted: async () => (await micState()) === 'granted',
    latch: options.latch ?? new SessionSpeechLatch(),
    afterRecognition: options.afterRecognition,
    nowMs: options.nowMs ?? (() => performance.now()),
    ...(options.startTimer === undefined ? {} : { startTimer: options.startTimer }),
  });
}
