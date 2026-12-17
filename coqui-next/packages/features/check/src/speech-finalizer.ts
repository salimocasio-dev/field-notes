import type { SpeechResult } from '@coqui/contracts';
import { fatalSpeechErrors, type MediaTurn } from './media.ts';
import type { AssessmentRun } from './run.ts';
import { confidencesKey } from './objective.ts';
import { mapNumbers, string } from './models.ts';

// Flutter CheckMotion.examLastWords. Recognition may deliver its final result
// up to 2.5 seconds after capture stops. Never start a new turn in this window.
const lastWordsMs = 3000;

/** The answer timer and the paper timer share the same in-flight save. */
export class SpeechFinalizer {
  #pending: undefined | {
    readonly saved: Promise<SpeechResult | null>;
    readonly turn: MediaTurn;
    readonly expiresAt: number;
  };

  constructor(private readonly run: AssessmentRun) {}

  listen(turn: MediaTurn, id: string, limitMs: number, answerLeftMs = limitMs): Promise<SpeechResult | null> {
    const { services } = this.run;
    // A DELE answer spans multiple short turns. Only the answer/paper
    // deadline bounds saving, as an individual turn may take time to start.
    const expiresAt = services.clock.nowMs() + answerLeftMs + lastWordsMs;
    const saved: Promise<SpeechResult | null> = turn.listen(services.language.recognitionLocale, limitMs).then((result) => {
      if (!turn.live() || result === null || services.clock.nowMs() > expiresAt) return null;
      const heard = result.alternatives[0]?.trim() ?? '';
      // Recognition can report words before a network error. Placement
      // returns to the microphone gate only for a fatal capture failure.
      if (this.run.mode === 'level' && result.error !== null && fatalSpeechErrors.has(result.error)) return result;
      if (heard === '') return result;
      // This turn began before the deadline. Only its transcript can be written
      // after the paper clock expires. All normal UI changes still use live().
      const answers = this.run.state.answers;
      const confidence = mapNumbers(answers[confidencesKey]);
      this.run.update({ answers: this.run.mode === 'exam'
        ? { ...answers, [id]: `${string(answers[id])} ${heard}`.trim() }
        : { ...answers, [id]: heard,
            [confidencesKey]: result.confidence === null ? confidence : { ...confidence, [id]: result.confidence } },
      });
      return result;
    }).finally(() => {
      if (this.#pending?.saved === saved) this.#pending = undefined;
    });
    this.#pending = { saved, turn, expiresAt };
    return saved;
  }

  get pending(): boolean {
    return this.#pending?.turn.live() === true;
  }

  async finish(): Promise<void> {
    const pending = this.#pending;
    if (pending === undefined || !pending.turn.live()) return;
    const left = Math.min(lastWordsMs, pending.expiresAt - this.run.services.clock.nowMs());
    if (left <= 0) { pending.turn.cancel(); return; }
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      await Promise.race([
        pending.saved,
        new Promise<void>((resolve) => {
          timer = setTimeout(() => {
            pending.turn.cancel();
            resolve();
          }, left);
        }),
      ]);
    } finally {
      clearTimeout(timer);
    }
  }
}
