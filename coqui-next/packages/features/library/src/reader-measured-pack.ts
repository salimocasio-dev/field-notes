import type { ReaderFont } from "./reader-model.ts";

/** What a measurement needs to know to lay text out as the page does. */
export interface MeasureOptions {
  readonly width: number;
  /** The first line is indented (1.4 x the font size). */
  readonly indent: boolean;
  readonly textSize: number;
  readonly lineHeight: number;
  readonly face: ReaderFont;
}

/**
 * The page's own layout engine, asked questions. The reader gives it a hidden element with the page's
 * exact width, font, size, line height and indent (Flutter's `TextPainter`); tests give it a fake.
 */
export interface PageMeasurer {
  /** The height of `text` set as one paragraph block. */
  textHeight(text: string, options: MeasureOptions): number;
  /** The width of the drop cap glyph at `fontSize`. */
  dropCapWidth(glyph: string, options: MeasureOptions & { readonly capSize: number }): number;
  /** The height of a chapter's header (label, title and rule) at `width`, when it can be measured. */
  chapterHeaderHeight?(label: string | null, title: string, width: number): number;
}

export interface PackedSlice {
  /** Exclusive end of the slice, at the end of a word. */
  readonly end: number;
  readonly height: number;
  /** For a drop cap: where the text beside the cap ends. */
  readonly besideEnd: number | null;
}

/** The ends of the words after `start`: every place a slice may stop. Computed once per paragraph. */
export function wordEnds(text: string, start: number): number[] {
  const ends: number[] = [];
  for (let i = start + 1; i < text.length; i += 1) {
    if (/\s/u.test(text.charAt(i)) && !/\s/u.test(text.charAt(i - 1))) ends.push(i);
  }
  if (text.length > start) ends.push(text.length);
  return ends;
}

/** The first index in `ends` (ascending) whose value is at least `value`; `ends.length` if none. */
export function firstAtLeast(ends: readonly number[], value: number): number {
  let low = 0;
  let high = ends.length;
  while (low < high) {
    const mid = (low + high) >> 1;
    if ((ends[mid] ?? 0) >= value) high = mid;
    else low = mid + 1;
  }
  return low;
}

/**
 * The largest index in `[lo, hi]` for which `fits` holds (`fits` is monotonic: true, then false), or
 * -1. It starts at `guess`, gallops outward in doubling steps to bracket the answer, then bisects
 * inside the bracket, so a good guess costs O(log distance) measurements, never O(log n) of the
 * whole paragraph.
 */
export function gallopFit(
  lo: number,
  hi: number,
  guess: number,
  fits: (index: number) => boolean,
): number {
  if (hi < lo) return -1;
  const start = Math.min(hi, Math.max(lo, guess));
  let good: number;
  let bad = hi + 1;
  if (fits(start)) {
    good = start;
    let step = 1;
    while (good < hi) {
      const next = Math.min(hi, good + step);
      if (fits(next)) {
        good = next;
        step *= 2;
      } else {
        bad = next;
        break;
      }
    }
  } else {
    bad = start;
    let step = 1;
    for (;;) {
      if (bad <= lo) return -1;
      const next = Math.max(lo, bad - step);
      if (fits(next)) {
        good = next;
        break;
      }
      bad = next;
      step *= 2;
    }
  }
  while (bad - good > 1) {
    const mid = (good + bad) >> 1;
    if (fits(mid)) good = mid;
    else bad = mid;
  }
  return good;
}

export interface PackSliceInput {
  readonly text: string;
  /** Every word end of the whole paragraph, from `wordEnds(text, 0)`; shared by all its pages. */
  readonly ends: readonly number[];
  readonly start: number;
  readonly measurer: PageMeasurer;
  readonly available: number;
  readonly width: number;
  readonly hasIndent: boolean;
  readonly textSize: number;
  readonly lineHeight: number;
  readonly face: ReaderFont;
  /** How many characters the previous page held: the guess for this one. Null on the first page. */
  readonly hintChars: number | null;
  /** A drop cap sets the first glyph (`firstEnd` characters) beside the first two lines. */
  readonly dropCap: { readonly firstEnd: number; readonly size: number; readonly lineHeight: number } | null;
  /** Take at least one word even when it does not fit (a page must always move on). */
  readonly force: boolean;
}

/** A line-metrics guess of how many characters fit `available` px at `width` px. */
function estimateChars(available: number, width: number, textSize: number, lineHeight: number): number {
  const lines = Math.max(1, Math.floor(available / Math.max(1, lineHeight)));
  const perLine = Math.max(4, Math.floor(width / Math.max(4, textSize * 0.5)));
  return lines * perLine;
}

/**
 * The most text, by whole words, that fits `available` height. Only candidate slices of this page
 * are measured, never the rest of the paragraph. Returns null when not even the first word fits
 * and `force` is false.
 */
export function packSlice(input: PackSliceInput): PackedSlice | null {
  const { text, start, measurer, width, textSize, lineHeight, face, ends } = input;
  const firstIdx = firstAtLeast(ends, start + 1);
  if (firstIdx >= ends.length) return null;
  const lastIdx = ends.length - 1;
  const base = { textSize, lineHeight, face };

  let besideLimit = start;
  let capBox = 0;
  let narrow = width;
  let minIdx = firstIdx;
  if (input.dropCap !== null) {
    const capEnd = input.dropCap.firstEnd;
    const glyph = text.slice(start, capEnd);
    const capWidth =
      measurer.dropCapWidth(glyph, {
        ...base,
        width,
        indent: false,
        capSize: input.dropCap.size,
      }) + 4;
    narrow = Math.max(40, width - capWidth);
    capBox = 4 + input.dropCap.lineHeight;
    const afterIdx = firstAtLeast(ends, capEnd + 1);
    minIdx = Math.max(firstIdx, afterIdx);
    // The text beside the cap is at most two lines: a small, guessed range.
    const twoLines = estimateChars(2 * lineHeight, narrow, textSize, lineHeight);
    const guess = firstAtLeast(ends, capEnd + twoLines);
    const idx = gallopFit(afterIdx, lastIdx, guess, (i) =>
      measurer.textHeight(text.slice(capEnd, ends[i] ?? text.length), {
        ...base,
        width: narrow,
        indent: false,
      }) <= 2 * lineHeight,
    );
    besideLimit = idx >= 0 ? (ends[idx] ?? capEnd) : capEnd;
  }

  const heightFor = (end: number): { readonly height: number; readonly besideEnd: number | null } => {
    if (input.dropCap === null) {
      return {
        height: measurer.textHeight(text.slice(start, end), { ...base, width, indent: input.hasIndent }),
        besideEnd: null,
      };
    }
    const firstEnd = input.dropCap.firstEnd;
    const beside = Math.max(firstEnd, Math.min(besideLimit, end));
    const besideHeight =
      beside > firstEnd
        ? measurer.textHeight(text.slice(firstEnd, beside), { ...base, width: narrow, indent: false })
        : 0;
    const rest =
      end > beside
        ? measurer.textHeight(text.slice(beside, end).trimStart(), { ...base, width, indent: false })
        : 0;
    return { height: Math.max(capBox, besideHeight) + rest, besideEnd: beside };
  };

  const guessChars = input.hintChars ?? estimateChars(input.available, width, textSize, lineHeight);
  const guess = firstAtLeast(ends, start + Math.max(1, guessChars));
  const idx = gallopFit(minIdx, lastIdx, guess, (i) => heightFor(ends[i] ?? text.length).height <= input.available);
  if (idx < 0) {
    if (!input.force) return null;
    const first = ends[minIdx] ?? text.length;
    const measured = heightFor(first);
    return { end: first, height: measured.height, besideEnd: measured.besideEnd };
  }
  const end = ends[idx] ?? text.length;
  const measured = heightFor(end);
  return { end, height: measured.height, besideEnd: measured.besideEnd };
}
