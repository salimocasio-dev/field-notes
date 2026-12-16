// recognition.dart: the speech turn, ported from juego.js (`habSR`, `habDisp`, `habEmpieza`,
// `habCorta`'s abort, `habNd` and `habPon`), on a Recognizer and whatever the page knows about
// the phone. The browser's recogniser is web-recognizer.ts, the phone's native-recognizer.ts.
import {
  normalizeConfidence,
  type ListenOptions,
  type SpeechListener,
  type SpeechTurn,
} from '@coqui/contracts';
import {
  classifySpeechError,
  clearsOnGrantedPermission,
  disablesSession,
  type ClassifiedSpeechResult,
  type SpeechErrorKind,
} from './speech-errors';
import { deferred, startTimeout, type StartTimer } from './timers';

/** The recogniser juego.js makes, as far as juego.js uses it (recognition.dart: Recognizer). */
export interface Recognizer {
  lang: string;
  interimResults: boolean;
  maxAlternatives: number;
  continuous: boolean;
  onspeechstart: (() => void) | null;
  onspeechend: (() => void) | null;
  onaudioend: (() => void) | null;
  /** Capture started for the current attempt. The turn's limit runs from here, not from start. */
  onaudiostart: (() => void) | null;
  /** The recogniser began a fresh attempt (a retry) on its own. The web never does. */
  onattemptstart: (() => void) | null;
  /** The last result's transcripts and the top one's confidence in (0, 1], or null. */
  onresult: ((alternatives: readonly string[], confidence: number | null) => void) | null;
  /** The event's `error` (null when it has none). */
  onerror: ((error: string | null) => void) | null;
  onend: (() => void) | null;
  start(): void;
  stop(): void;
  abort(): void;
}

// recognition.dart: SpeechSettings
export const speechSettings = {
  /** After stop at the limit, how long the recogniser has to end before it is aborted. */
  graceMs: 2500,
  /** How long one attempt may go without audio start before it ends with `audio-capture`. */
  preAudioStartMs: 12_000,
} as const;

// recognition.dart: SpeechLatch. The session's "speaking cannot work here" mark, with why.
export interface SpeechLatch {
  readonly reason: SpeechErrorKind | null;
  set(reason: SpeechErrorKind): void;
  clear(): void;
}

// recognition.dart: MemorySpeechLatch
export class MemorySpeechLatch implements SpeechLatch {
  reason: SpeechErrorKind | null = null;

  set(reason: SpeechErrorKind): void {
    this.reason = reason;
  }

  clear(): void {
    this.reason = null;
  }
}

export interface RecognizerSpeechListenerOptions {
  /** Null when there is no recogniser here. */
  makeRecognizer: (() => Recognizer) | null;
  online: () => Promise<boolean>;
  micDenied: () => Promise<boolean>;
  latch: SpeechLatch;
  /** Runs after every recognition and after a cancel. */
  afterRecognition: () => void;
  nowMs: () => number;
  /** The re-probe: the microphone permission is granted now. */
  micGranted?: () => Promise<boolean>;
  /** Whether the device is online at this moment, read when a turn ends with "network". */
  onlineNow?: () => boolean;
  startTimer?: StartTimer;
}

// recognition.dart: RecognizerSpeechListener
export class RecognizerSpeechListener implements SpeechListener {
  constructor(private readonly options: RecognizerSpeechListenerOptions) {}

  // recognition.dart: available (juego.js: habDisp)
  async available(): Promise<boolean> {
    const { makeRecognizer, online, micDenied, micGranted, latch } = this.options;
    if (makeRecognizer === null) return false;
    // offline is never latched: the next probe online is available again
    if (!(await online())) return false;
    try {
      if (await micDenied()) return false;
    } catch {
      // cannot tell: not denied
    }
    const reason = latch.reason;
    if (reason !== null) {
      if (!clearsOnGrantedPermission(reason)) return false;
      let granted = false;
      try {
        granted = (await micGranted?.()) ?? false;
      } catch {
        // cannot tell: the latch stays
      }
      if (!granted) return false;
      latch.clear();
    }
    return true;
  }

  // The recogniser is made and started inside this call (the phone wants that inside the tap).
  listen(options: ListenOptions): SpeechTurn {
    return new Turn(this.options, options);
  }
}

// recognition.dart: _Turn (juego.js: habEmpieza, the recogniser part, and habCorta, the cancel)
class Turn implements SpeechTurn {
  private attemptNo = 0;
  private readonly t0: number;
  private onset: number | null = null;
  private alts: readonly string[] | null = null;
  private conf: number | null = null;
  private err = '';
  /** Set where the turn itself decides why it ended; otherwise read from `err` at the end. */
  private kind: SpeechErrorKind | null = null;
  private rec: Recognizer | null = null;
  private cancelPreAudio: (() => void) | null = null;
  private cancelStop: (() => void) | null = null;
  private cancelForce: (() => void) | null = null;
  private over = false;
  private readonly outcome = deferred<ClassifiedSpeechResult>();
  private readonly speechEnded = deferred<undefined>();
  private readonly startTimer: StartTimer;
  private readonly limitMs: number;

  constructor(
    private readonly listener: RecognizerSpeechListenerOptions,
    { locale, limitMs, maxAlternatives = 5 }: ListenOptions,
  ) {
    this.startTimer = listener.startTimer ?? startTimeout;
    this.limitMs = limitMs;
    this.t0 = listener.nowMs();
    let rc: Recognizer;
    try {
      if (listener.makeRecognizer === null) throw new Error('no recogniser');
      rc = listener.makeRecognizer();
    } catch {
      this.err = 'service-not-allowed';
      this.kind = 'serviceUnavailable';
      this.finish();
      return;
    }
    const effectiveMax = maxAlternatives < 1 ? 1 : maxAlternatives;
    rc.lang = locale;
    rc.interimResults = false;
    rc.maxAlternatives = effectiveMax;
    rc.continuous = false;
    this.rec = rc;
    rc.onspeechstart = () => {
      this.onset ??= listener.nowMs();
    };
    rc.onspeechend = () => {
      this.processing();
    };
    rc.onaudioend = () => {
      this.processing();
    };
    rc.onaudiostart = () => {
      this.audioStart();
    };
    rc.onattemptstart = () => {
      this.armAttempt();
    };
    rc.onresult = (alternatives, confidence) => {
      if (this.over) return; // a late result changes nothing
      const limited = alternatives.slice(0, effectiveMax);
      this.alts = limited;
      this.conf = limited.length === 0 ? null : normalizeConfidence(confidence);
    };
    rc.onerror = (error) => {
      if (this.over) return;
      this.err = error === null || error === '' ? 'error' : error;
    };
    rc.onend = () => {
      this.finish();
    };
    try {
      rc.start();
    } catch {
      this.err = 'aborted';
      this.kind = 'interrupted';
      this.finish();
      return;
    }
    this.armAttempt();
  }

  get result(): Promise<ClassifiedSpeechResult> {
    return this.outcome.promise;
  }

  get speechEnd(): Promise<void> {
    return this.speechEnded.promise;
  }

  private processing(): void {
    this.speechEnded.resolve(undefined);
  }

  private cancelTimers(): void {
    this.cancelPreAudio?.();
    this.cancelStop?.();
    this.cancelForce?.();
    this.cancelPreAudio = this.cancelStop = this.cancelForce = null;
  }

  // A new attempt (the first, or a retry the recogniser began): the old attempt's timers go,
  // and the audio-start watchdog starts afresh.
  private armAttempt(): void {
    if (this.over) return;
    this.attemptNo++;
    this.cancelTimers();
    const n = this.attemptNo;
    this.cancelPreAudio = this.startTimer(speechSettings.preAudioStartMs, () => {
      if (this.over || n !== this.attemptNo) return;
      this.err = 'audio-capture';
      this.kind = 'captureTimeout';
      try {
        this.rec?.abort();
      } catch {
        // gone already
      }
      this.finish();
    });
  }

  // The current attempt is capturing audio: the watchdog is done and the limit starts now.
  private audioStart(): void {
    if (this.over || this.cancelStop !== null) return;
    this.cancelPreAudio?.();
    this.cancelPreAudio = null;
    const n = this.attemptNo;
    this.cancelStop = this.startTimer(this.limitMs, () => {
      if (this.over || n !== this.attemptNo) return;
      this.processing();
      const rc = this.rec;
      try {
        rc?.stop();
      } catch {
        // the grace abort follows
      }
      this.cancelForce = this.startTimer(speechSettings.graceMs, () => {
        if (this.over || n !== this.attemptNo) return;
        try {
          rc?.abort();
        } catch {
          // gone already
        }
        // an empty result list is no result: still a result timeout, not a clean end
        if (this.err === '' && (this.alts?.length ?? 0) === 0) {
          this.err = 'aborted';
          this.kind = 'resultTimeout';
        }
        this.finish();
      });
    });
  }

  private release(): void {
    this.cancelTimers();
    this.rec = null;
  }

  private finish(): void {
    if (this.over) return;
    this.over = true;
    this.release();
    try {
      this.listener.afterRecognition(); // iPhone: the sound comes back only after this
    } catch {
      // the turn ends all the same
    }
    const kind = this.kind ?? this.classify();
    if (disablesSession(kind)) this.listener.latch.set(kind);
    else if (kind === 'none' || kind === 'noSpeech') this.listener.latch.clear();
    const onset = this.onset;
    this.processing();
    this.outcome.resolve({
      alternatives: this.alts ?? [],
      error: this.err === '' ? null : this.err,
      // the tap to the recogniser's speechstart; none when there was none
      msToSound: onset === null ? null : Math.floor(onset - this.t0 + 0.5),
      confidence: this.conf,
      kind,
    });
  }

  private classify(): SpeechErrorKind {
    let online: boolean | null = null;
    if (this.err === 'network') {
      try {
        online = this.listener.onlineNow?.() ?? null;
      } catch {
        // cannot tell
      }
    }
    return classifySpeechError(this.err, online);
  }

  // juego.js: habCorta. The recogniser is aborted, the sound resumed, and the turn ends at once
  // with "aborted".
  cancel(): void {
    if (this.over) return;
    this.over = true;
    const rec = this.rec;
    this.release();
    if (rec !== null) {
      try {
        rec.abort();
      } catch {
        // gone already
      }
      try {
        this.listener.afterRecognition();
      } catch {
        // the turn ends all the same
      }
    }
    this.processing();
    this.outcome.resolve({
      alternatives: [],
      error: 'aborted',
      msToSound: null,
      confidence: null,
      kind: 'cancelled',
    });
  }
}
