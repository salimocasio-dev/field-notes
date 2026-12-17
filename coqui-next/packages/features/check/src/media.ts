import type { ClipPlayer, SpeechListener, SpeechResult, SpeechTurn } from '@coqui/contracts';

// motion.dart: assessment waits and recognition limits, in milliseconds.
export const assessmentTiming = {
  tick: 1000, preRead: 2000, betweenPlays: 3000, soundGap: 1500,
  micTest: 10000, examTurn: 10000, examPause: 200, examQuiet: 8000,
  examSilentTurns: 6, examErrors: 3,
} as const;

export const fatalSpeechErrors = new Set(['not-allowed', 'service-not-allowed', 'audio-capture']);
export type ClipOutcome = 'played' | 'failed' | 'unavailable';
export type AudioPhase = 'preRead' | 'between' | 'playing' | 'finished' | 'failed';

export function unlockAudio(player: ClipPlayer): Promise<boolean> {
  try {
    return player.unlock().then(() => true, () => false);
  } catch {
    return Promise.resolve(false);
  }
}

/** One media lifetime. Cancel wakes waits and severs every pending provider result. */
export class MediaTurn {
  readonly #abort = new AbortController();
  #turn: SpeechTurn | undefined;
  #playing = false;

  constructor(readonly clips: ClipPlayer, readonly speech: SpeechListener, readonly stillCurrent: () => boolean) {}

  live(): boolean {
    return !this.#abort.signal.aborted && this.stillCurrent();
  }
  cancel(): void {
    this.#abort.abort();
    this.#turn?.cancel();
    this.#turn = undefined;
    if (this.#playing) void this.clips.stop().catch(() => undefined);
  }
  async wait(ms: number): Promise<boolean> {
    if (!this.live() || ms <= 0) return this.live();
    const signal = this.#abort.signal;
    return new Promise((resolve) => {
      const finish = () => {
        clearTimeout(timer);
        signal.removeEventListener('abort', finish);
        resolve(this.live());
      };
      const timer = setTimeout(finish, ms);
      signal.addEventListener('abort', finish, { once: true });
    });
  }
  async play(ids: readonly string[], onStart?: () => void): Promise<ClipOutcome> {
    if (ids.length === 0 || !this.live()) return 'unavailable';
    let started = false;
    try {
      const failed = await this.clips.preload(ids);
      if (!this.live() || failed.length > 0) return 'unavailable';
      started = true;
      onStart?.();
      for (const id of ids) {
        if (!this.live()) return 'unavailable';
        this.#playing = true;
        const played = await this.clips.play(id);
        if (!played || !this.live()) return 'failed';
      }
      return 'played';
    } catch {
      return started ? 'failed' : 'unavailable';
    } finally {
      this.#playing = false;
    }
  }
  async listen(locale: string, limitMs: number): Promise<SpeechResult | null> {
    if (!this.live() || limitMs <= 0) return null;
    try {
      const turn = this.speech.listen({ locale, limitMs });
      this.#turn = turn;
      const result = await turn.result;
      return this.live() ? result : null;
    } catch {
      return this.live() ? { alternatives: [], error: 'audio-capture', confidence: null, msToSound: null } : null;
    } finally {
      this.#turn = undefined;
    }
  }
}

export async function playSequence(
  turn: MediaTurn, ids: readonly string[], options: {
    readonly initial: number;
    readonly max: number;
    readonly preReadMs: number;
    readonly countOnStart: boolean;
    readonly updateCount: (count: number) => void;
    readonly status: (phase: AudioPhase) => void;
  },
): Promise<void> {
  const { initial, max, preReadMs, countOnStart, updateCount, status } = options;
  if (!turn.live()) return;
  for (let count = initial; count < max; count++) {
    status(count === 0 ? 'preRead' : 'between');
    if (!await turn.wait(count === 0 ? preReadMs : assessmentTiming.betweenPlays)) return;
    status('playing');
    const played = await turn.play(ids, () => {
      if (countOnStart) updateCount(count + 1);
    });
    if (!turn.live()) return;
    if (played !== 'played') {
      if (countOnStart && played === 'failed') updateCount(count);
      status('failed');
      return;
    }
    if (!countOnStart) updateCount(count + 1);
  }
  if (turn.live()) status('finished');
}
