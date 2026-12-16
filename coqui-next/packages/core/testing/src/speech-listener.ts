import type { ListenOptions, SpeechListener, SpeechResult, SpeechTurn } from "@coqui/contracts";
import { deferred, FakeAudioCoordinator } from "./audio-coordinator.ts";

function speechError(error: string): SpeechResult {
  return { alternatives: [], error, msToSound: null, confidence: null };
}

interface FakeSpeechTurn extends SpeechTurn {
  readonly options: ListenOptions;
  endSpeech(): void;
  finish(result: SpeechResult): void;
}

export class FakeSpeechListener implements SpeechListener {
  readonly calls: FakeSpeechTurn[] = [];
  readonly outcomes: (SpeechResult | "pending")[] = [];
  isAvailable = true;

  constructor(private readonly audio = new FakeAudioCoordinator()) {}

  available(): Promise<boolean> {
    return Promise.resolve(this.isAvailable);
  }

  listen(options: ListenOptions): FakeSpeechTurn {
    const speechEnd = deferred<undefined>();
    const endSpeech = () => { speechEnd.resolve(undefined); };
    const operation = this.audio.start("speech", speechError("aborted"), endSpeech);
    const maxAlternatives = Math.max(0, options.maxAlternatives ?? 5);
    const turn: FakeSpeechTurn = {
      options: { ...options },
      result: operation.result,
      speechEnd: speechEnd.promise,
      cancel: operation.cancel,
      endSpeech,
      finish: (result) => {
        operation.finish({ ...result, alternatives: result.alternatives.slice(0, maxAlternatives) });
      },
    };
    this.calls.push(turn);
    const outcome = this.isAvailable
      ? this.outcomes.shift() ?? speechError("no-speech")
      : speechError("not-allowed");
    if (outcome !== "pending") turn.finish(outcome);
    return turn;
  }
}
