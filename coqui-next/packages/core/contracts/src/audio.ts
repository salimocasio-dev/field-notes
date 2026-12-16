import { hasMethods } from './capability';

export interface ToneOptions {
  /** Seconds from now; default 0. */
  readonly at?: number;
  /** Seconds; default 0.1. */
  readonly dur?: number;
  /** Default `square`. */
  readonly wave?: string;
  /** Default 0.05. */
  readonly vol?: number;
  readonly toHz?: number | null;
}

// audio.dart: ClipPlayer (a Dart Duration limit is `limitMs` here)
/** The recorded lines and the made sounds. */
export interface ClipPlayer {
  /** Call inside the first tap. */
  unlock(): Promise<void>;
  /**
   * Makes clips ready and resolves the ids that could not be, in the order given and
   * without duplicates. Never rejects for a clip that fails.
   */
  preload(clipIds: Iterable<string>): Promise<readonly string[]>;
  /** True when it played to its end mark. */
  play(clipId: string, limitMs?: number | null): Promise<boolean>;
  tone(hz: number, options?: ToneOptions): void;
  noiseBurst(vol?: number): void;
  loop(name: string, on: boolean): void;
  muted: boolean;
  stop(): Promise<void>;
}

export interface RateOptions {
  /** 1 is normal speed. */
  readonly rate?: number;
  readonly limitMs?: number | null;
}

// audio.dart: VariableSpeedClipPlayer
export interface VariableSpeedClipPlayer {
  playAtRate(clipId: string, options?: RateOptions): Promise<boolean>;
}

export function supportsVariableSpeed(
  player: ClipPlayer,
): player is ClipPlayer & VariableSpeedClipPlayer {
  return hasMethods(player, 'playAtRate');
}

// audio.dart: ClipPlayerSpeed.playAtRate
/** Falls back to `play` at normal speed. */
export function playAtRate(
  player: ClipPlayer,
  clipId: string,
  options: RateOptions = {},
): Promise<boolean> {
  const limitMs = options.limitMs ?? null;
  if (supportsVariableSpeed(player)) {
    return player.playAtRate(clipId, { rate: options.rate ?? 1, limitMs });
  }
  return player.play(clipId, limitMs);
}
