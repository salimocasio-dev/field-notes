import {
  courseLanguage,
  flushProgress,
  languageTokens,
  normalizeForLanguage,
  type CourseCatalog,
  type Language,
  type ProgressStore,
} from '@coqui/contracts';
import type { Cue } from './cue-parser.ts';
import { readRepasoWords } from './repaso-catalog.ts';
import { WordLookup } from './word-lookup.ts';

/** A timestamped playback position snapshot emitted by the player wrapper. */
export interface PlaybackSample {
  readonly seq: number;
  readonly seconds: number;
  readonly playing: boolean;
  readonly rate: number;
  readonly nowMs: number;
  readonly seek?: boolean | undefined;
  readonly closing?: boolean | undefined;
}

/** Resolves subtitle tokens strictly against the course's words. */
export class CourseWordResolver {
  private readonly language: Language;
  private readonly exact = new Map<string, string>();
  private readonly normalized = new Map<string, string>();

  constructor(course: CourseCatalog, language?: Language) {
    this.language = language ?? courseLanguage(course);
    for (const entry of readRepasoWords(course)) {
      this.add(entry.word);
    }
    for (const pair of course.pairs) {
      this.add(pair.word);
    }
    for (const item of course.levelItems) {
      this.add(item.word);
    }
  }

  private add(word: string): void {
    const trimmed = word.trim();
    if (trimmed === '') return;
    const lower = trimmed.toLowerCase();
    if (!this.exact.has(lower)) {
      this.exact.set(lower, word);
    }
    const edgeTrimmed = WordLookup.trimEdges(trimmed).toLowerCase();
    if (edgeTrimmed !== '' && !this.exact.has(edgeTrimmed)) {
      this.exact.set(edgeTrimmed, word);
    }
    const norm = normalizeForLanguage(this.language, WordLookup.trimEdges(trimmed)).trim();
    if (norm !== '' && !this.normalized.has(norm)) {
      this.normalized.set(norm, word);
    }
  }

  /**
   * Returns the canonical course word matching `rawToken`, or null when
   * `rawToken` is not a course word.
   */
  resolve(rawToken: string): string | null {
    const exactHit = this.exact.get(rawToken.toLowerCase());
    if (exactHit !== undefined) return exactHit;
    const edgeTrimmed = WordLookup.trimEdges(rawToken).toLowerCase();
    if (edgeTrimmed !== '') {
      const edgeHit = this.exact.get(edgeTrimmed);
      if (edgeHit !== undefined) return edgeHit;
    }
    const norm = normalizeForLanguage(this.language, WordLookup.trimEdges(rawToken)).trim();
    if (norm === '') return null;
    return this.normalized.get(norm) ?? null;
  }

  /** Returns the distinct canonical course words appearing in `line`. */
  courseWordsIn(line: string): Set<string> {
    const words = new Set<string>();
    for (const token of languageTokens(this.language, line)) {
      const resolved = this.resolve(token.text);
      if (resolved !== null) {
        words.add(resolved);
      }
    }
    return words;
  }
}

interface PlayedSpan {
  readonly start: number;
  readonly end: number;
}

/**
 * Tracks continuous playback over a viewing's subtitle cues and credits each
 * finished cue's course words once per line per viewing.
 */
export class SubtitleHeardTracker {
  private readonly resolver: CourseWordResolver;
  private readonly progress: ProgressStore;

  private cues: readonly Cue[] = [];
  private readonly countedIndices = new Set<number>();
  private playedSpans: PlayedSpan[] = [];
  private lastSeconds: number | null = null;
  private lastWallMs: number | null = null;
  private pausedAtSeconds: number | null = null;

  constructor(options: {
    readonly course: CourseCatalog;
    readonly progress: ProgressStore;
    readonly language?: Language | undefined;
  }) {
    this.resolver = new CourseWordResolver(options.course, options.language);
    this.progress = options.progress;
  }

  /** Resets all per-viewing state for a new track or viewing. */
  reset(cues: readonly Cue[]): void {
    this.cues = cues;
    this.countedIndices.clear();
    this.playedSpans = [];
    this.pausedAtSeconds = null;
    this.clearAnchor();
  }

  /**
   * Replaces cues on initial async load of a bundled track while preserving
   * any active playback anchor and played spans from the current viewing.
   * Resets all state if cues were already loaded.
   */
  setCues(cues: readonly Cue[]): void {
    if (this.cues.length > 0) {
      this.reset(cues);
      return;
    }
    this.cues = cues;
    this.countedIndices.clear();
  }

  /**
   * Clears the continuous-playback anchor without forgetting counted lines or
   * played spans for the current viewing.
   */
  clearAnchor(): void {
    this.lastSeconds = null;
    this.lastWallMs = null;
  }

  private discardUnfinished(): void {
    this.playedSpans = [];
    this.pausedAtSeconds = null;
    this.clearAnchor();
  }

  /**
   * Processes `sample` and returns the course words credited for any cues
   * completed by this continuous playback step.
   */
  record(sample: PlaybackSample): readonly string[] {
    const isSeek = sample.seek === true;
    const isClosing = sample.closing === true;

    if (!Number.isFinite(sample.seconds) || sample.seconds < 0) {
      if (isSeek) {
        this.discardUnfinished();
      } else if (!sample.playing) {
        this.clearAnchor();
      }
      return [];
    }
    if (isSeek) {
      this.discardUnfinished();
      if (sample.playing) {
        this.lastSeconds = sample.seconds;
        this.lastWallMs = sample.nowMs;
      }
      return [];
    }
    if (!sample.playing && !isClosing) {
      if (this.lastSeconds !== null) {
        this.pausedAtSeconds = this.lastSeconds;
      }
      this.clearAnchor();
      return [];
    }
    if (this.lastSeconds === null || this.lastWallMs === null) {
      if (sample.playing) {
        if (
          this.pausedAtSeconds !== null &&
          Math.abs(sample.seconds - this.pausedAtSeconds) > 0.5
        ) {
          this.playedSpans = [];
        }
        this.pausedAtSeconds = null;
        this.lastSeconds = sample.seconds;
        this.lastWallMs = sample.nowMs;
      } else {
        this.clearAnchor();
      }
      return [];
    }

    const fromSec = this.lastSeconds;
    const toSec = sample.seconds;
    const dtMedia = toSec - fromSec;
    const dtWallSec = Math.max(0, sample.nowMs - this.lastWallMs) / 1000.0;
    const effectiveRate = sample.rate > 0 ? sample.rate : 1.0;
    const maxNatural = (dtWallSec * 1.25 + 0.75) * effectiveRate;

    if (sample.playing) {
      this.lastSeconds = toSec;
      this.lastWallMs = sample.nowMs;
      this.pausedAtSeconds = null;
    } else {
      this.pausedAtSeconds = toSec;
      this.clearAnchor();
    }

    if (dtMedia === 0) {
      return [];
    }
    if (dtMedia < 0 || dtMedia > maxNatural) {
      this.playedSpans = [];
      if (!sample.playing) {
        this.pausedAtSeconds = null;
      }
      return [];
    }

    this.addPlayedSpan(fromSec, toSec);

    const credited: string[] = [];
    for (let i = 0; i < this.cues.length; i++) {
      if (this.countedIndices.has(i)) continue;
      const cue = this.cues[i];
      if (cue === undefined) continue;
      const startSec = cue.startMs / 1000.0;
      const endSec = cue.endMs / 1000.0;
      const cueLen = endSec - startSec;
      if (cueLen <= 0) continue;
      if (
        fromSec < endSec &&
        toSec >= endSec - 1e-9 &&
        this.playedCoverage(startSec, endSec) >= cueLen * 0.5 - 1e-9
      ) {
        this.countedIndices.add(i);
        for (const word of this.resolver.courseWordsIn(cue.text)) {
          this.progress.heard(word);
          credited.push(word);
        }
      }
    }

    if (credited.length > 0) {
      flushProgress(this.progress);
    }
    return credited;
  }

  private addPlayedSpan(start: number, end: number): void {
    let s = start;
    let e = end;
    const next: PlayedSpan[] = [];
    let inserted = false;
    for (const span of this.playedSpans) {
      if (span.end < s - 1e-6) {
        next.push(span);
      } else if (e < span.start - 1e-6) {
        if (!inserted) {
          next.push({ start: s, end: e });
          inserted = true;
        }
        next.push(span);
      } else {
        s = Math.min(s, span.start);
        e = Math.max(e, span.end);
      }
    }
    if (!inserted) {
      next.push({ start: s, end: e });
    }
    this.playedSpans = next;
  }

  private playedCoverage(startSec: number, endSec: number): number {
    let total = 0.0;
    for (const span of this.playedSpans) {
      const overlap = Math.min(span.end, endSec) - Math.max(span.start, startSec);
      if (overlap > 0) total += overlap;
    }
    return total;
  }
}
