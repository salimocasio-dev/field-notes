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

/** The ends of the words after `start`: every place a slice may stop. */
export function wordEnds(text: string, start: number): number[] {
  const ends: number[] = [];
  for (let i = start + 1; i < text.length; i += 1) {
    if (/\s/u.test(text.charAt(i)) && !/\s/u.test(text.charAt(i - 1))) ends.push(i);
  }
  if (text.length > start) ends.push(text.length);
  return ends;
}

function largestFitting(ends: readonly number[], fits: (end: number) => boolean): number {
  let low = 0;
  let high = ends.length - 1;
  let best = -1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    const end = ends[mid];
    if (end !== undefined && fits(end)) {
      best = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return best;
}

export interface PackSliceInput {
  readonly text: string;
  readonly start: number;
  readonly measurer: PageMeasurer;
  readonly available: number;
  readonly width: number;
  readonly hasIndent: boolean;
  readonly textSize: number;
  readonly lineHeight: number;
  readonly face: ReaderFont;
  /** A drop cap sets the first glyph (`firstEnd` characters) beside the first two lines. */
  readonly dropCap: { readonly firstEnd: number; readonly size: number; readonly lineHeight: number } | null;
  /** Take at least one word even when it does not fit (a page must always move on). */
  readonly force: boolean;
}

/**
 * The most text, by whole words, that fits `available` height: a binary search over measured heights.
 * Returns null when not even the first word fits and `force` is false.
 */
export function packSlice(input: PackSliceInput): PackedSlice | null {
  const { text, start, measurer, width, textSize, lineHeight, face } = input;
  const ends = wordEnds(text, start);
  if (ends.length === 0) return null;
  const base = { textSize, lineHeight, face };

  let besideLimit = start;
  let capBox = 0;
  let narrow = width;
  if (input.dropCap !== null) {
    const glyph = text.slice(start, input.dropCap.firstEnd);
    const capWidth =
      measurer.dropCapWidth(glyph, {
        ...base,
        width,
        indent: false,
        capSize: input.dropCap.size,
      }) + 4;
    narrow = Math.max(40, width - capWidth);
    capBox = 4 + input.dropCap.lineHeight;
    const capEnd = input.dropCap.firstEnd;
    const afterCap = ends.filter((end) => end > capEnd);
    const idx = largestFitting(afterCap, (end) =>
      measurer.textHeight(text.slice(capEnd, end), {
        ...base,
        width: narrow,
        indent: false,
      }) <= 2 * lineHeight,
    );
    besideLimit = idx >= 0 ? (afterCap[idx] ?? capEnd) : capEnd;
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

  const candidates = input.dropCap === null ? ends : ends.filter((end) => end > (input.dropCap?.firstEnd ?? 0));
  const usable = candidates.length > 0 ? candidates : ends;
  const idx = largestFitting(usable, (end) => heightFor(end).height <= input.available);
  if (idx < 0) {
    if (!input.force) return null;
    const first = usable[0] ?? text.length;
    const measured = heightFor(first);
    return { end: first, height: measured.height, besideEnd: measured.besideEnd };
  }
  const end = usable[idx] ?? text.length;
  const measured = heightFor(end);
  return { end, height: measured.height, besideEnd: measured.besideEnd };
}
