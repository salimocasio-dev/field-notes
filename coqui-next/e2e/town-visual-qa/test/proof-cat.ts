// Pure judgement of the cat's movement from a sampled timeline (no browser). The timeline is cut into
// contiguous legs of one clip class; movement is measured inside each walk leg and stillness inside each
// contiguous stand interval. A cat that walks out, stops, walks back and stops again ends where it
// started, so a first-to-last comparison or one anchor for every stand would call a correct round trip wrong.
export interface CatSample { readonly t: number; readonly clip: string; readonly x: number; readonly z: number }

export type LegKind = 'walk' | 'stand' | 'other';
export interface CatLeg {
  readonly kind: LegKind;
  readonly from: number;
  readonly to: number;
  readonly samples: number;
  /** Distance travelled along the samples of this leg. */
  readonly path: number;
  /** Farthest distance of any sample of this leg from its first sample. */
  readonly extent: number;
}

export const CAT_WALK_MIN = 0.05;
export const CAT_STAND_MAX = 0.02;

export const kindOf = (clip: string): LegKind => (/^(walk|trot)/.test(clip) ? 'walk' : clip === 'stand' ? 'stand' : 'other');

export function catLegs(timeline: readonly CatSample[]): CatLeg[] {
  const legs: CatLeg[] = [];
  let run: CatSample[] = [];
  const close = () => {
    const first = run[0];
    const last = run.at(-1);
    if (!first || !last) return;
    let path = 0;
    let extent = 0;
    run.forEach((sample, index) => {
      const before = run[index - 1];
      if (before) path += Math.hypot(sample.x - before.x, sample.z - before.z);
      extent = Math.max(extent, Math.hypot(sample.x - first.x, sample.z - first.z));
    });
    legs.push({ kind: kindOf(first.clip), from: first.t, to: last.t, samples: run.length, path, extent });
    run = [];
  };
  for (const sample of timeline) {
    const first = run[0];
    if (first && kindOf(first.clip) !== kindOf(sample.clip)) close();
    run.push(sample);
  }
  close();
  return legs;
}

/** The distinct clip names in order, with consecutive repeats removed. */
export function compress(timeline: readonly { clip: string }[]): string[] {
  const names: string[] = [];
  for (const { clip } of timeline) if (names[names.length - 1] !== clip) names.push(clip);
  return names;
}

const matches = (name: string, want: string | undefined) => name === want || (want === 'walk' && /^(walk|trot)/.test(name));

/** Whether the wanted clips appear in this order (as a subsequence) among the seen ones. */
export function containsInOrder(seen: readonly string[], wanted: readonly string[]): boolean {
  let at = 0;
  for (const name of seen) if (matches(name, wanted[at])) at += 1;
  return at === wanted.length;
}

/** The same test, one clip at a time (the page stops sampling the moment the order has been seen). */
export function orderTracker(wanted: readonly string[]) {
  let at = 0;
  return {
    push(clip: string) { if (at < wanted.length && matches(clip, wanted[at])) at += 1; },
    get done() { return at === wanted.length; },
  };
}

/** Sample times must be contiguous: a gap larger than one step means frames were drawn that the timeline never recorded (a harness error, not a cat fault). */
export function sampleGaps(timeline: readonly CatSample[], stepSec: number): string[] {
  const gaps: string[] = [];
  timeline.forEach((sample, index) => {
    const before = timeline[index - 1];
    if (before && sample.t - before.t > stepSec + 1e-6) gaps.push(`samples at ${before.t.toFixed(2)} s and ${sample.t.toFixed(2)} s are more than one ${stepSec.toFixed(2)} s step apart`);
  });
  return gaps;
}

export interface CatVerdict {
  readonly legs: readonly CatLeg[];
  /** Walk legs with at least two samples (a one-sample leg cannot show movement either way). */
  readonly measuredWalks: number;
  /** Stand intervals with at least two samples (a one-sample stand cannot show stillness). */
  readonly measuredStands: number;
  readonly moved: boolean;
  readonly stillWhenStopped: boolean;
  readonly problems: readonly string[];
}

export function judgeCat(timeline: readonly CatSample[], walkMin = CAT_WALK_MIN, standMax = CAT_STAND_MAX): CatVerdict {
  const legs = catLegs(timeline);
  const walks = legs.filter((leg) => leg.kind === 'walk' && leg.samples >= 2);
  const stands = legs.filter((leg) => leg.kind === 'stand');
  const problems: string[] = [];
  const moved = walks.length > 0 && walks.every((leg) => leg.extent >= walkMin);
  if (walks.length === 0) problems.push('no walk leg with two or more samples');
  for (const leg of walks) if (leg.extent < walkMin) problems.push(`walk leg ${leg.from.toFixed(1)}-${leg.to.toFixed(1)} s moved ${(leg.extent * 100).toFixed(1)} cm (needs ${(walkMin * 100).toFixed(0)})`);
  const measuredStands = stands.filter((leg) => leg.samples >= 2).length;
  let stillWhenStopped = measuredStands > 0;
  if (measuredStands === 0) problems.push('stand: no stand interval with two or more samples to measure stillness on');
  for (const leg of stands) {
    if (leg.extent > standMax) { stillWhenStopped = false; problems.push(`stand interval ${leg.from.toFixed(1)}-${leg.to.toFixed(1)} s drifted ${(leg.extent * 100).toFixed(1)} cm (allows ${(standMax * 100).toFixed(0)})`); }
  }
  return { legs, measuredWalks: walks.length, measuredStands, moved, stillWhenStopped, problems };
}

/**
 * The index of the first sample of the matched cycle: the earliest sample of the wanted first clip from which the rest of the
 * timeline still shows the whole wanted order. A cat that is mid-walk when the page opens is not part of that cycle. Null when
 * no cycle matches (the caller then judges the whole timeline, so the cycle failure still shows).
 */
export function cycleStart(timeline: readonly CatSample[], wanted: readonly string[]): number | null {
  for (let index = 0; index < timeline.length; index += 1) {
    const sample = timeline[index];
    if (sample && matches(sample.clip, wanted[0]) && containsInOrder(compress(timeline.slice(index)), wanted)) return index;
  }
  return null;
}

/** judgeCat on the matched cycle only (everything before its first sample is dropped), or on the whole timeline when no cycle matches. */
export function judgeCatCycle(timeline: readonly CatSample[], wanted: readonly string[], walkMin = CAT_WALK_MIN, standMax = CAT_STAND_MAX): CatVerdict & { readonly start: number | null; readonly dropped: number } {
  const start = cycleStart(timeline, wanted);
  const verdict = judgeCat(start === null ? timeline : timeline.slice(start), walkMin, standMax);
  return { ...verdict, start, dropped: start ?? 0 };
}
