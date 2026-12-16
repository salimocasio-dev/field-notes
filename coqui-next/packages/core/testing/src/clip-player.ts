import type { ClipPlayer, RateOptions, ToneOptions, VariableSpeedClipPlayer } from "@coqui/contracts";
import { FakeAudioCoordinator } from "./audio-coordinator.ts";

type PlayCall = {
  readonly kind: "play" | "playAtRate";
  readonly clipId: string;
  readonly options: RateOptions;
  readonly finish: (playedToEnd?: boolean) => void;
};

type ClipCall =
  | PlayCall
  | { readonly kind: "preload"; readonly clipIds: readonly string[] }
  | { readonly kind: "tone"; readonly hz: number; readonly options: ToneOptions }
  | { readonly kind: "noiseBurst"; readonly vol: number | undefined }
  | { readonly kind: "loop"; readonly name: string; readonly on: boolean }
  | { readonly kind: "unlock" | "stop" };

export class FakeClipPlayer implements ClipPlayer, VariableSpeedClipPlayer {
  readonly calls: ClipCall[] = [];
  readonly missingClips = new Set<string>();
  readonly outcomes: (boolean | "pending")[] = [];
  muted = false;

  constructor(private readonly audio = new FakeAudioCoordinator()) {}

  unlock(): Promise<void> {
    this.calls.push({ kind: "unlock" });
    return Promise.resolve();
  }

  preload(clipIds: Iterable<string>): Promise<readonly string[]> {
    const ids = [...clipIds];
    this.calls.push({ kind: "preload", clipIds: ids });
    return Promise.resolve([...new Set(ids.filter((id) => this.missingClips.has(id)))]);
  }

  play(clipId: string, limitMs: number | null = null): Promise<boolean> {
    return this.start("play", clipId, { rate: 1, limitMs });
  }

  playAtRate(clipId: string, options: RateOptions = {}): Promise<boolean> {
    return this.start("playAtRate", clipId, {
      rate: options.rate ?? 1,
      limitMs: options.limitMs ?? null,
    });
  }

  tone(hz: number, options: ToneOptions = {}): void {
    this.calls.push({ kind: "tone", hz, options: { ...options } });
  }

  noiseBurst(vol?: number): void {
    this.calls.push({ kind: "noiseBurst", vol });
  }

  loop(name: string, on: boolean): void {
    this.calls.push({ kind: "loop", name, on });
  }

  stop(): Promise<void> {
    this.calls.push({ kind: "stop" });
    this.audio.stop("clip");
    return Promise.resolve();
  }

  private start(kind: PlayCall["kind"], clipId: string, options: RateOptions): Promise<boolean> {
    const operation = this.audio.start("clip", false);
    this.calls.push({
      kind,
      clipId,
      options,
      finish: (playedToEnd = true) => { operation.finish(playedToEnd); },
    });
    const outcome = this.muted || this.missingClips.has(clipId) ? false : this.outcomes.shift() ?? true;
    if (outcome !== "pending") operation.finish(outcome);
    return operation.result;
  }
}
