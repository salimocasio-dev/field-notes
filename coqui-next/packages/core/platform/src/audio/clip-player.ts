// graph_clip_player.dart: the recorded lines and the made sounds, all through one AudioGraph. A
// clip's file is `base` + `ClipInfo.url`; it is fetched and decoded once (preload, or the first
// play) and played from its start mark to its end mark, or the whole decoded file when both
// marks are 0.
//
// Every preload and play finishes, and a play finishes exactly once: at the clip's end (true),
// at stop or its limit (false). A clip's fetch and decode together are bounded by
// `loadTimeoutMs`; its playing by its length at the rate plus `completionSlackMs`, so a source
// whose "ended" never comes gives false at that deadline instead of leaving the caller waiting.
import type {
  ClipInfo,
  ClipPlayer,
  RateOptions,
  ToneOptions,
  VariableSpeedClipPlayer,
} from '@coqui/contracts';
import { assertRate, type GraphClip, type SoundCore } from './sound-core';
import { startTimeout, within, type StartTimer } from './timers';

/** Finds a clip's ClipInfo (the app passes `CourseCatalog.clip`). */
export type ClipLookup = (clipId: string) => ClipInfo | null;

export type FetchBytes = (url: string) => Promise<Uint8Array>;

// web_audio_graph.dart: webFetchBytes. An HTTP error is an error.
export const fetchBytes: FetchBytes = async (url) => {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`HTTP ${String(response.status)} for ${url}`);
  return new Uint8Array(await response.arrayBuffer());
};

export interface GraphClipPlayerOptions {
  core: SoundCore;
  clipInfo: ClipLookup;
  base: string;
  fetchBytes?: FetchBytes;
  /** Runs inside unlock, before the context is made or resumed. */
  onUnlock?: () => void;
  loadTimeoutMs?: number;
  completionSlackMs?: number;
  /** The safety deadline of a whole-file clip whose decoded length is not known. */
  unknownLengthCapMs?: number;
  startTimer?: StartTimer;
}

export class GraphClipPlayer implements ClipPlayer, VariableSpeedClipPlayer {
  private readonly core: SoundCore;
  private readonly loadTimeoutMs: number;
  private readonly completionSlackMs: number;
  private readonly unknownLengthCapMs: number;
  private readonly startTimer: StartTimer;
  private readonly loading = new Map<string, Promise<GraphClip | null>>();
  /** The one load attempt of each clip that may still publish its buffer (see load). */
  private readonly attempts = new Map<string, symbol>();
  /** Bumped by stop; a play whose load finishes in a later epoch does not start. */
  private stopEpoch = 0;

  constructor(private readonly options: GraphClipPlayerOptions) {
    this.core = options.core;
    this.loadTimeoutMs = options.loadTimeoutMs ?? 15_000;
    this.completionSlackMs = options.completionSlackMs ?? 3000;
    this.unknownLengthCapMs = options.unknownLengthCapMs ?? 60_000;
    this.startTimer = options.startTimer ?? startTimeout;
  }

  // graph_clip_player.dart: unlock
  async unlock(): Promise<void> {
    this.options.onUnlock?.();
    try {
      await this.core.ac().resume();
    } catch {
      // a context that will not resume is left to the next tap
    }
  }

  // graph_clip_player.dart: load. An attempt that ran past `loadTimeoutMs` never publishes its
  // buffer, so its late answer cannot replace the buffer of a retry that already succeeded.
  load(clipId: string): Promise<GraphClip | null> {
    const have = this.core.clips.get(clipId);
    if (have !== undefined) return Promise.resolve(have);
    const going = this.loading.get(clipId);
    if (going !== undefined) return going;
    const attempt = Symbol(clipId);
    this.attempts.set(clipId, attempt);
    const work = this.fetchAndDecode(clipId, attempt);
    const bounded: Promise<GraphClip | null> = within(
      work,
      this.loadTimeoutMs,
      null,
      this.startTimer,
    ).then((clip) => {
      if (clip === null && this.attempts.get(clipId) === attempt) this.attempts.delete(clipId);
      if (this.loading.get(clipId) === bounded) this.loading.delete(clipId);
      return clip;
    });
    this.loading.set(clipId, bounded);
    return bounded;
  }

  // graph_clip_player.dart: _load
  private async fetchAndDecode(id: string, attempt: symbol): Promise<GraphClip | null> {
    try {
      const info = this.options.clipInfo(id);
      if (info === null) return null;
      const url = new URL(info.url, this.options.base).toString();
      const bytes = await (this.options.fetchBytes ?? fetchBytes)(url);
      const buf = await this.core.ac().decodeAudioData(bytes);
      if (this.attempts.get(id) !== attempt) return null;
      const whole = info.startMs === 0 && info.endMs === 0;
      const clip: GraphClip = whole
        ? { buf, t0: 0, t1: buf.duration }
        : { buf, t0: info.startMs / 1000, t1: info.endMs / 1000 };
      this.core.clips.set(id, clip);
      return clip;
    } catch {
      return null;
    } finally {
      // every way out (an unknown clip, a failure, a publish) clears this attempt if current
      if (this.attempts.get(id) === attempt) this.attempts.delete(id);
    }
  }

  // graph_clip_player.dart: preload
  async preload(clipIds: Iterable<string>): Promise<readonly string[]> {
    const ids = [...new Set(clipIds)];
    const loaded = await Promise.all(ids.map((id) => this.load(id)));
    return ids.filter((_, i) => loaded[i] === null);
  }

  play(clipId: string, limitMs: number | null = null): Promise<boolean> {
    return this.playAtRate(clipId, { rate: 1, limitMs });
  }

  // graph_clip_player.dart: play
  async playAtRate(clipId: string, options: RateOptions = {}): Promise<boolean> {
    const rate = options.rate ?? 1;
    const limitMs = options.limitMs ?? null;
    assertRate(rate);
    const epoch = this.stopEpoch;
    if (!this.core.clips.has(clipId)) {
      if ((await this.load(clipId)) === null) return false;
      if (epoch !== this.stopEpoch) return false;
    }
    const clip = this.core.clips.get(clipId);
    if (clip === undefined) return false;
    const safety = this.safetyMs(clip, rate);
    const deadline = limitMs !== null && limitMs < safety ? limitMs : safety;
    return this.core.playClip(clipId, { limitMs: deadline, rate });
  }

  // The clip's length at its rate (at least 50 ms, as playClip) and the slack.
  private safetyMs(clip: GraphClip, rate: number): number {
    const length = clip.t1 - clip.t0;
    // phone_clip_player.dart: unknownLengthCap
    if (!Number.isFinite(length) || (clip.t0 === 0 && length <= 0)) return this.unknownLengthCapMs;
    const seconds = Math.max(0.05, length) / rate;
    return Math.ceil(seconds * 1e6) / 1000 + this.completionSlackMs;
  }

  tone(hz: number, options: ToneOptions = {}): void {
    this.core.tone(
      hz,
      options.at ?? 0,
      options.dur ?? 0.1,
      options.wave ?? 'square',
      options.vol ?? 0.05,
      options.toHz ?? null,
    );
  }

  noiseBurst(vol = 1): void {
    this.core.trueno(vol);
  }

  /** 'rain' is the only loop juego.js has. Other names do nothing. */
  loop(name: string, on: boolean): void {
    if (name !== 'rain') return;
    if (on) this.core.lluvia();
    else this.core.calla();
  }

  get muted(): boolean {
    return this.core.muted;
  }

  set muted(muted: boolean) {
    this.core.muted = muted;
  }

  // graph_clip_player.dart: stop. Every clip playing stops and gives false; a play still loading
  // gives false and never starts. Tones already made and the rain go on.
  stop(): Promise<void> {
    this.stopEpoch++;
    this.core.hush();
    return Promise.resolve();
  }
}
