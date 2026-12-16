export const micBars = {
  perSide: 5,
  width: 4,
  radius: 2,
  gap: 4,
  groupGap: 16,
  minHeight: 8,
  maxHeight: 56,
} as const;

const startWeights = [1 / 6, 3 / 6, 5 / 6, 2 / 6, 4 / 6] as const;
const endWeights = [4 / 6, 2 / 6, 6 / 6, 3 / 6, 1 / 6] as const;

const clamp = (value: number, low: number, high: number): number => Math.min(high, Math.max(low, value));
const tenth = (value: number): number => Math.round(value * 10) / 10;

function weightsFor(startSide: boolean): readonly number[] {
  return startSide ? startWeights : endWeights;
}

/** The five bar heights (8 to 56 px) for a level from 0 to 1, on the start or the end side of the disc. */
export function barHeightsForLevel(level: number, startSide: boolean): number[] {
  const level01 = Number.isFinite(level) ? clamp(level, 0, 1) : 0;
  return weightsFor(startSide).map((weight) =>
    clamp(micBars.minHeight + (micBars.maxHeight - micBars.minHeight) * level01 * weight, micBars.minHeight, micBars.maxHeight),
  );
}

export interface BarMotion {
  /** Height when nothing moves (reduced motion): the level, or the middle height when the level is 0. */
  readonly still: number;
  /** The smallest and largest height of the loop, in px. */
  readonly lo: number;
  readonly hi: number;
  /** Where in its cycle the bar starts, as a fraction of a cycle from 0 to 1. */
  readonly phase: number;
}

/**
 * One bar's loop as a two-key CSS animation: a sine between `lo` and `hi`, shifted by `phase`.
 * It reproduces the Flutter level modulation (a sine per bar, offset 0.17 per bar and 0.35 on
 * the end side; a one-sided pulse when the level is 0), before the 8 to 56 clamp.
 */
export function barMotion(level: number, startSide: boolean, index: number): BarMotion {
  const level01 = Number.isFinite(level) ? clamp(level, 0, 1) : 0;
  const weight = weightsFor(startSide)[index] ?? 0;
  const base = barHeightsForLevel(level01, startSide)[index] ?? micBars.minHeight;
  const still = barHeightsForLevel(level01 > 0 ? level01 : 0.5, startSide)[index] ?? micBars.minHeight;
  if (level01 === 0) {
    return { still, lo: base, hi: clamp(base + 4 + 12 * weight, micBars.minHeight, micBars.maxHeight), phase: 0 };
  }
  const offset = index * 0.17 + (startSide ? 0 : 0.35);
  const half = (8 + 8 * level01) * 0.5;
  const centre = base - half * Math.sin(2 * Math.PI * offset);
  return {
    still,
    lo: tenth(clamp(centre - half, micBars.minHeight, micBars.maxHeight)),
    hi: tenth(clamp(centre + half, micBars.minHeight, micBars.maxHeight)),
    phase: tenth(((offset + 0.25) % 1) * 1000) / 1000,
  };
}
