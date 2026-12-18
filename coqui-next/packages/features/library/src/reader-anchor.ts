import type { ReaderDocument } from "./reader-model.ts";
import type { ReaderPage } from "./reader-pagination.ts";

/**
 * Where the learner is, independent of the layout. It is the single source of truth: the shown page
 * is always derived from it, and the saved place is always written from it.
 *
 * - `heading`: a page that shows a chapter heading: only the heading, or the heading above the first lines.
 * - `text`: the first body slice of the page the learner navigated to, or the start of the sentence
 *   being read.
 */
export type ReaderAnchor =
  | { readonly kind: "heading"; readonly chapterIndex: number }
  | {
      readonly kind: "text";
      readonly chapterIndex: number;
      readonly paragraphIndex: number;
      readonly charOffset: number;
    };

export interface ReaderPosition {
  readonly anchor: ReaderAnchor;
  readonly pageIndex: number;
  /** The sentence being read, or still lit after reading stopped. It outranks the anchor on reflow. */
  readonly litSentenceId: string | null;
}

export interface PositionChange {
  readonly position: ReaderPosition;
  /** The anchor moved, so the place must be saved. A pure reflow leaves it false. */
  readonly anchorChanged: boolean;
}

export function anchorsEqual(a: ReaderAnchor, b: ReaderAnchor): boolean {
  if (a.kind === "heading") return b.kind === "heading" && a.chapterIndex === b.chapterIndex;
  return (
    b.kind === "text" &&
    a.chapterIndex === b.chapterIndex &&
    a.paragraphIndex === b.paragraphIndex &&
    a.charOffset === b.charOffset
  );
}

/** What is saved for an anchor: its chapter, and the paragraph and offset (the chapter start for a heading). */
export function savedFieldsOf(anchor: ReaderAnchor): {
  readonly chapterIndex: number;
  readonly paragraphIndex: number;
  readonly charOffset: number;
} {
  return anchor.kind === "heading"
    ? { chapterIndex: anchor.chapterIndex, paragraphIndex: 0, charOffset: 0 }
    : {
        chapterIndex: anchor.chapterIndex,
        paragraphIndex: anchor.paragraphIndex,
        charOffset: anchor.charOffset,
      };
}

function clampPage(pages: readonly ReaderPage[], index: number): number {
  return Math.max(0, Math.min(index, Math.max(0, pages.length - 1)));
}

/** The first page of a chapter: its heading page. */
export function firstPageOfChapter(pages: readonly ReaderPage[], chapterIndex: number): number {
  const found = pages.find((page) => page.chapterIndex === chapterIndex);
  return found === undefined ? 0 : found.pageIndex;
}

/** The anchor of a page the learner navigated to. */
export function anchorForPage(pages: readonly ReaderPage[], pageIndex: number): ReaderAnchor {
  const page = pages[clampPage(pages, pageIndex)];
  if (page === undefined) return { kind: "text", chapterIndex: 0, paragraphIndex: 0, charOffset: 0 };
  const first = page.slices[0];
  // A page that shows the chapter heading (alone, or above the first lines) is the heading page.
  if (first === undefined || page.isChapterStart) {
    return { kind: "heading", chapterIndex: page.chapterIndex };
  }
  return {
    kind: "text",
    chapterIndex: first.chapterIndex,
    paragraphIndex: first.paragraphIndex,
    charOffset: first.charStart,
  };
}

/** The page of the current layout that holds the anchor. */
export function pageForReaderAnchor(pages: readonly ReaderPage[], anchor: ReaderAnchor): number {
  if (pages.length === 0) return 0;
  if (anchor.kind === "heading") return firstPageOfChapter(pages, anchor.chapterIndex);
  let lastOfChapter = -1;
  for (const page of pages) {
    if (page.chapterIndex !== anchor.chapterIndex) continue;
    lastOfChapter = page.pageIndex;
    for (const slice of page.slices) {
      const after =
        slice.paragraphIndex > anchor.paragraphIndex ||
        (slice.paragraphIndex === anchor.paragraphIndex && slice.charEnd > anchor.charOffset);
      // The first slice that ends after the anchor holds it (or, in a gap between slices, follows it).
      if (after) return page.pageIndex;
    }
  }
  return lastOfChapter >= 0 ? lastOfChapter : 0;
}

/** Whether `pageIndex` of the layout contains the anchor. */
export function pageContainsAnchor(
  pages: readonly ReaderPage[],
  pageIndex: number,
  anchor: ReaderAnchor,
): boolean {
  const page = pages[pageIndex];
  if (page === undefined) return false;
  if (page.chapterIndex !== anchor.chapterIndex) return false;
  if (anchor.kind === "heading") return pageIndex === firstPageOfChapter(pages, anchor.chapterIndex);
  return page.slices.some(
    (slice) =>
      slice.paragraphIndex === anchor.paragraphIndex &&
      anchor.charOffset >= slice.charStart &&
      anchor.charOffset < slice.charEnd,
  );
}

/** Where a sentence starts in the current layout: the anchor at its start and the page that shows it. */
export function sentenceLocation(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
  sentenceId: string,
): { readonly anchor: ReaderAnchor; readonly page: number } | null {
  for (const page of pages) {
    const chapter = doc.chapters[page.chapterIndex];
    if (chapter === undefined) continue;
    for (const slice of page.slices) {
      const paragraph = chapter.paragraphs[slice.paragraphIndex];
      if (paragraph === undefined) continue;
      for (const range of paragraph.sentenceRanges) {
        if (range.sentence.id !== sentenceId) continue;
        if (range.end <= slice.charStart || range.start >= slice.charEnd) continue;
        return {
          anchor: {
            kind: "text",
            chapterIndex: slice.chapterIndex,
            paragraphIndex: slice.paragraphIndex,
            charOffset: Math.max(slice.charStart, range.start),
          },
          page: page.pageIndex,
        };
      }
    }
  }
  return null;
}

/**
 * The anchor a saved place stands for. The saved kind is used as it is; a place saved before the
 * kind existed (kind missing) is text, as it always was. Nothing is inferred from the page number.
 */
export function anchorFromSavedPlace(place: {
  readonly chapterIndex: number;
  readonly paragraphIndex: number;
  readonly charOffset: number;
  readonly anchorKind?: "heading" | "text" | null | undefined;
}): ReaderAnchor {
  if (place.anchorKind === "heading") return { kind: "heading", chapterIndex: place.chapterIndex };
  return {
    kind: "text",
    chapterIndex: place.chapterIndex,
    paragraphIndex: place.paragraphIndex,
    charOffset: place.charOffset,
  };
}

/**
 * The text of the slices of a page the learner is looking at, for crediting words as seen. Before the
 * measured layout is ready the pages are an estimate nobody saw, so nothing is credited from them.
 */
export function shownSliceTexts(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
  pageIndex: number,
  layoutReady: boolean,
): string[] {
  if (!layoutReady) return [];
  const page = pages[pageIndex];
  const chapter = page === undefined ? undefined : doc.chapters[page.chapterIndex];
  if (page === undefined || chapter === undefined) return [];
  const out: string[] = [];
  for (const slice of page.slices) {
    const paragraph = chapter.paragraphs[slice.paragraphIndex];
    if (paragraph !== undefined) out.push(paragraph.text.slice(slice.charStart, slice.charEnd));
  }
  return out;
}

/**
 * Whether the page layout can be trusted. It is valid only when the stage has a size, the measurer
 * works, and a measured layout was built for it; or where nothing can be measured at all (no layout
 * engine), where the estimate is the layout. A zero stage or a failed measurement is "not yet valid".
 */
export function layoutIsValid(input: {
  readonly layoutless: boolean;
  readonly stageWidth: number;
  readonly stageHeight: number;
  readonly measurerWorks: boolean;
  readonly builtMeasured: boolean;
  readonly fontsReady?: boolean;
}): boolean {
  if (input.layoutless) return true;
  return (
    (input.fontsReady ?? true) &&
    input.stageWidth > 0 &&
    input.stageHeight > 0 &&
    input.measurerWorks &&
    input.builtMeasured
  );
}

export interface PageCounter {
  readonly count: number;
  readonly index: number;
}

/** The counter shows the last valid "n / N" while the layout is not valid; never n > N. */
export function counterFor(
  valid: boolean,
  last: PageCounter,
  count: number,
  index: number,
): PageCounter {
  if (!valid) return last;
  return { count, index: Math.max(0, Math.min(index, Math.max(0, count - 1))) };
}

export interface SavedPlaceAnchor {
  readonly page: number;
  readonly chapterIndex?: number | null | undefined;
  readonly paragraphIndex?: number | null | undefined;
  readonly charOffset?: number | null | undefined;
  readonly anchorKind?: "heading" | "text" | null | undefined;
}

/**
 * Where a reader opens, once the measured layout exists. A saved anchor is used as it was saved
 * (kind included); a place with only a page number resolves that page against this layout; no saved
 * place opens at the first page. The estimate layout never decides any of it.
 */
export function openPosition(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
  saved: SavedPlaceAnchor | null,
): ReaderPosition {
  let anchor: ReaderAnchor;
  if (saved === null) {
    anchor = anchorForPage(pages, 0);
  } else if (
    saved.chapterIndex !== undefined &&
    saved.chapterIndex !== null &&
    saved.paragraphIndex !== undefined &&
    saved.paragraphIndex !== null &&
    saved.charOffset !== undefined &&
    saved.charOffset !== null
  ) {
    anchor = anchorFromSavedPlace({
      chapterIndex: saved.chapterIndex,
      paragraphIndex: saved.paragraphIndex,
      charOffset: saved.charOffset,
      anchorKind: saved.anchorKind,
    });
  } else {
    anchor = anchorForPage(pages, clampPage(pages, saved.page));
  }
  return reflowPosition(doc, pages, { anchor, pageIndex: 0, litSentenceId: null }).position;
}

/** The learner turns to a page: the anchor is that page's start, and no sentence is lit any more. */
export function turnPosition(
  pages: readonly ReaderPage[],
  position: ReaderPosition,
  pageIndex: number,
): PositionChange {
  const page = clampPage(pages, pageIndex);
  const anchor = anchorForPage(pages, page);
  return {
    position: { anchor, pageIndex: page, litSentenceId: null },
    anchorChanged: !anchorsEqual(position.anchor, anchor),
  };
}

/** Playback starts a clip: the anchor is the start of that sentence and its page is shown. */
export function playClipPosition(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
  position: ReaderPosition,
  sentenceId: string,
): PositionChange {
  const where = sentenceLocation(doc, pages, sentenceId);
  if (where === null) return { position, anchorChanged: false };
  return {
    position: { anchor: where.anchor, pageIndex: where.page, litSentenceId: sentenceId },
    anchorChanged: !anchorsEqual(position.anchor, where.anchor),
  };
}

/**
 * The layout changed. A lit sentence outranks the anchor (Flutter's active sentence after relayout):
 * the anchor becomes its location. Otherwise the anchor does not move; only the page that holds it
 * is looked up again.
 */
export function reflowPosition(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
  position: ReaderPosition,
): PositionChange {
  if (pages.length === 0) return { position, anchorChanged: false };
  if (position.litSentenceId !== null) {
    const where = sentenceLocation(doc, pages, position.litSentenceId);
    if (where !== null) {
      return {
        position: { ...position, anchor: where.anchor, pageIndex: where.page },
        anchorChanged: !anchorsEqual(position.anchor, where.anchor),
      };
    }
  }
  return {
    position: { ...position, pageIndex: pageForReaderAnchor(pages, position.anchor) },
    anchorChanged: false,
  };
}
