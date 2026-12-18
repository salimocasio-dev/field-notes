import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { SPANISH } from "@coqui/contracts";
import {
  type PageCounter,
  type PositionChange,
  type ReaderPosition,
  anchorForPage,
  anchorFromSavedPlace,
  anchorsEqual,
  counterFor,
  layoutIsValid,
  firstPageOfChapter,
  openPosition,
  pageContainsAnchor,
  playClipPosition,
  reflowPosition,
  savedFieldsOf,
  shownSliceTexts,
  sentenceLocation,
  turnPosition,
} from "../src/reader-anchor.ts";
import type { MeasureOptions, PageMeasurer } from "../src/reader-measured-pack.ts";
import { ReaderDocument, ReaderSettings } from "../src/reader-model.ts";
import { type ReaderPage, paginateDocument } from "../src/reader-pagination.ts";
import { ReaderParagraph, type ReaderSentence } from "../src/reading.ts";
import { recordedReaderSentences } from "../src/reading-audio.ts";

const CHAR_W = 7;

function measurerWith(header: number): PageMeasurer {
  return {
    textHeight(text: string, o: MeasureOptions): number {
      const width = Math.max(1, o.width - (o.indent ? o.textSize * 1.4 : 0));
      let lines = 1;
      let used = 0;
      for (const word of text.split(/\s+/u).filter((w) => w.length > 0)) {
        const w = word.length * CHAR_W;
        const gap = used === 0 ? 0 : CHAR_W;
        if (used + gap + w > width && used > 0) {
          lines += 1;
          used = w;
        } else {
          used += gap + w;
        }
      }
      return lines * o.lineHeight;
    },
    dropCapWidth: () => 30,
    chapterHeaderHeight: () => header,
  };
}

interface BookSpec {
  readonly header: number;
  /** Per chapter: paragraphs, each a list of sentences (word counts and whether it has a clip). */
  readonly chapters: readonly (readonly (readonly { readonly words: number; readonly clip: boolean }[])[])[];
}

function buildDoc(spec: BookSpec): ReaderDocument {
  let n = 0;
  const chapters = spec.chapters.map((paragraphs, ci) => ({
    label: String(ci + 1),
    title: `Capitulo ${String(ci + 1)}`,
    paragraphs: paragraphs.map((sentences) => {
      const made: ReaderSentence[] = sentences.map((s) => {
        n += 1;
        const text = `${Array.from({ length: s.words }, (_, i) => (i % 3 === 0 ? "mamá" : i % 3 === 1 ? "casa" : "y")).join(" ")}.`;
        return { id: `s${String(n)}`, text, clipId: s.clip ? `s${String(n)}` : null };
      });
      return new ReaderParagraph(made);
    }),
  }));
  return new ReaderDocument("anchor-doc", "Libro", chapters, true);
}

type Op =
  | { readonly t: "resize"; readonly width: number; readonly height: number }
  | { readonly t: "next" }
  | { readonly t: "prev" }
  | { readonly t: "chapter"; readonly at: number }
  | { readonly t: "play" }
  | { readonly t: "advance" }
  | { readonly t: "stop" }
  | { readonly t: "userStop" }
  | { readonly t: "finish" }
  | { readonly t: "collapse"; readonly axis: "width" | "height" | "both" }
  | { readonly t: "breakMeasurer" }
  | { readonly t: "fixMeasurer" }
  | { readonly t: "reopen"; readonly width: number; readonly height: number };

const sentenceArb = fc.record({ words: fc.integer({ min: 1, max: 40 }), clip: fc.boolean() });
const paragraphArb = fc.array(sentenceArb, { minLength: 1, maxLength: 3 });
const bookArb: fc.Arbitrary<BookSpec> = fc.record({
  header: fc.integer({ min: 0, max: 220 }),
  chapters: fc.array(fc.array(paragraphArb, { minLength: 0, maxLength: 4 }), { minLength: 1, maxLength: 4 }),
});
const sizeArb = fc.record({ width: fc.integer({ min: 120, max: 1300 }), height: fc.integer({ min: 100, max: 900 }) });
const opArb: fc.Arbitrary<Op> = fc.oneof(
  { weight: 4, arbitrary: sizeArb.map((s) => ({ t: "resize" as const, ...s })) },
  { weight: 3, arbitrary: fc.constant({ t: "next" as const }) },
  { weight: 2, arbitrary: fc.constant({ t: "prev" as const }) },
  { weight: 1, arbitrary: fc.record({ t: fc.constant("chapter" as const), at: fc.integer({ min: 0, max: 5 }) }) },
  { weight: 2, arbitrary: fc.constant({ t: "play" as const }) },
  { weight: 3, arbitrary: fc.constant({ t: "advance" as const }) },
  { weight: 1, arbitrary: fc.constant({ t: "stop" as const }) },
  { weight: 1, arbitrary: fc.constant({ t: "userStop" as const }) },
  { weight: 2, arbitrary: fc.constant({ t: "finish" as const }) },
  { weight: 2, arbitrary: fc.constantFrom("width" as const, "height" as const, "both" as const).map((axis) => ({ t: "collapse" as const, axis })) },
  { weight: 1, arbitrary: fc.constant({ t: "breakMeasurer" as const }) },
  { weight: 1, arbitrary: fc.constant({ t: "fixMeasurer" as const }) },
  { weight: 2, arbitrary: fc.record({ t: fc.constant("reopen" as const), width: fc.oneof(fc.integer({ min: 120, max: 1300 }), fc.constant(0)), height: fc.oneof(fc.integer({ min: 100, max: 900 }), fc.constant(0)) }) },
);

describe("reading anchor invariants", () => {
  it("holds after every step of random books and random navigation, resizing, collapsing, failing and reopening", () => {
    let runs = 0;
    let steps = 0;
    let invalidSteps = 0;
    let headingOnlyPages = 0;
    fc.assert(
      fc.property(bookArb, fc.array(opArb, { minLength: 12, maxLength: 40 }), (spec, ops) => {
        runs += 1;
        const doc = buildDoc(spec);
        const measurer = measurerWith(spec.header);
        const settings = new ReaderSettings();
        const measuredLayout = (width: number, height: number): ReaderPage[] =>
          paginateDocument({ doc, contentWidth: Math.max(40, width - 56), contentHeight: height, settings, language: SPANISH, measurer });
        const estimateLayout = (): ReaderPage[] =>
          paginateDocument({ doc, contentWidth: 337, contentHeight: 560, settings, language: SPANISH });

        const stage = { width: 393, height: 560 };
        let broken = false;
        let pages = measuredLayout(stage.width, stage.height);
        let valid = true as boolean;
        let position: ReaderPosition = turnPosition(pages, { anchor: anchorForPage(pages, 0), pageIndex: 0, litSentenceId: null }, 0).position;
        const savedOf = (anchor: ReaderPosition["anchor"]): ReturnType<typeof savedFieldsOf> & { kind: string } => ({
          ...savedFieldsOf(anchor),
          kind: anchor.kind,
        });
        let saved = savedOf(position.anchor);
        let counter: PageCounter = { count: pages.length, index: 0 };
        let completed = 0;
        let pendingOpen = false;
        const credited = new Set<string>();
        const shown = new Set<string>();
        let snapshot: { saved: typeof saved; credited: number; completed: number; counter: PageCounter } | null = null;

        const words = (texts: readonly string[]): string[] => texts.flatMap((t) => t.split(/\s+/u).filter((w) => w.length > 0));
        const showPage = (): void => {
          const page = pages[position.pageIndex];
          const chapter = page === undefined ? undefined : doc.chapters[page.chapterIndex];
          if (page === undefined || chapter === undefined) return;
          for (const slice of page.slices) {
            const text = chapter.paragraphs[slice.paragraphIndex]?.text.slice(slice.charStart, slice.charEnd) ?? "";
            for (const w of words([text])) shown.add(w);
          }
          for (const w of words(shownSliceTexts(doc, pages, position.pageIndex, valid))) credited.add(w);
        };
        const adopt = (change: PositionChange): void => {
          position = change.position;
          if (change.anchorChanged) saved = savedOf(position.anchor);
        };
        const savedPlace = (): { page: number; chapterIndex: number; paragraphIndex: number; charOffset: number; anchorKind: "heading" | "text" } => ({
          page: 0,
          chapterIndex: saved.chapterIndex,
          paragraphIndex: saved.paragraphIndex,
          charOffset: saved.charOffset,
          anchorKind: saved.kind === "heading" ? "heading" : "text",
        });

        /** The stage or the measurer changed: the layout is rebuilt, or declared not valid. */
        const recompute = (): ReaderPosition | null => {
          const before = position;
          const wasValid = valid;
          valid = layoutIsValid({
            layoutless: false,
            stageWidth: stage.width,
            stageHeight: stage.height,
            measurerWorks: !broken,
            builtMeasured: !broken,
          });
          if (!valid) {
            if (wasValid) {
              snapshot = { saved, credited: credited.size, completed, counter };
            }
            pages = estimateLayout();
            counter = counterFor(false, counter, pages.length, position.pageIndex);
            return null;
          }
          snapshot = null;
          pages = measuredLayout(stage.width, stage.height);
          if (pendingOpen) {
            pendingOpen = false;
            const opened = openPosition(doc, pages, savedPlace());
            // the restored anchor is the saved anchor, kind included
            expect(anchorsEqual(opened.anchor, anchorFromSavedPlace(savedPlace())), "restore").toBe(true);
            position = opened;
            return null;
          }
          adopt(reflowPosition(doc, pages, position));
          counter = counterFor(true, counter, pages.length, position.pageIndex);
          return before;
        };

        const check = (label: string, before: ReaderPosition | null, reflowed: boolean): void => {
          steps += 1;
          // a zero-size stage or a failing measurer is never a valid layout
          expect(valid, `validity: ${label}`).toBe(stage.width > 0 && stage.height > 0 && !broken);
          // the counter is never n > N
          expect(counter.index, `counter: ${label}`).toBeLessThan(Math.max(1, counter.count));
          if (!valid) {
            invalidSteps += 1;
            // while the layout is invalid nothing is saved, credited or completed, and the saved anchor is unchanged
            expect(snapshot, `snapshot: ${label}`).not.toBeNull();
            if (snapshot !== null) {
              expect(saved, `invalid saved: ${label}`).toEqual(snapshot.saved);
              expect(credited.size, `invalid credit: ${label}`).toBe(snapshot.credited);
              expect(completed, `invalid completion: ${label}`).toBe(snapshot.completed);
              expect(counter, `invalid counter: ${label}`).toEqual(snapshot.counter);
            }
            return;
          }
          counter = counterFor(true, counter, pages.length, position.pageIndex);
          // (a) the shown page contains the anchor
          expect(pageContainsAnchor(pages, position.pageIndex, position.anchor), `a: ${label}`).toBe(true);
          // (b) 1 <= n <= N
          expect(position.pageIndex, `b: ${label}`).toBeGreaterThanOrEqual(0);
          expect(position.pageIndex, `b: ${label}`).toBeLessThan(pages.length);
          // (c) the saved place equals the anchor
          expect(saved, `c: ${label}`).toEqual(savedOf(position.anchor));
          // (d) a reflow with no lit sentence leaves the anchor unchanged
          if (reflowed && before !== null && before.litSentenceId === null) {
            expect(anchorsEqual(before.anchor, position.anchor), `d: ${label}`).toBe(true);
          }
          // no word is credited unless it lay on a page shown while the layout was valid
          for (const w of credited) expect(shown.has(w), `credit: ${label}`).toBe(true);
          // (e) with a lit sentence, the shown page contains it
          if (position.litSentenceId !== null) {
            expect(sentenceLocation(doc, pages, position.litSentenceId)?.page, `e: ${label}`).toBe(position.pageIndex);
          }
        };
        headingOnlyPages += pages.filter((p) => p.slices.length === 0).length;
        showPage();
        check("start", null, false);

        for (const op of ops) {
          const label = JSON.stringify(op);
          let before: ReaderPosition | null = null;
          let reflowed = false;
          switch (op.t) {
            case "resize":
              stage.width = op.width;
              stage.height = op.height;
              before = recompute();
              reflowed = true;
              break;
            case "collapse":
              if (op.axis !== "height") stage.width = 0;
              if (op.axis !== "width") stage.height = 0;
              recompute();
              break;
            case "breakMeasurer":
              broken = true;
              recompute();
              break;
            case "fixMeasurer":
              broken = false;
              before = recompute();
              reflowed = true;
              break;
            case "reopen":
              // Save, unmount, mount again at this size (zero means hidden): the open waits for validity.
              stage.width = op.width;
              stage.height = op.height;
              pendingOpen = true;
              position = { ...position, litSentenceId: null };
              recompute();
              break;
            default:
              if (valid) {
                before = position;
                switch (op.t) {
                  case "next":
                  case "prev": {
                    const target = position.pageIndex + (op.t === "next" ? 1 : -1);
                    if (target >= 0 && target < pages.length) adopt(turnPosition(pages, position, target));
                    break;
                  }
                  case "chapter":
                    adopt(turnPosition(pages, position, firstPageOfChapter(pages, op.at % doc.chapters.length)));
                    break;
                  case "play": {
                    const recorded = recordedReaderSentences(doc, pages);
                    const first = recorded.find((r) => r.lastPage >= position.pageIndex) ?? recorded[0];
                    if (first !== undefined) adopt(playClipPosition(doc, pages, position, first.sentence.id));
                    break;
                  }
                  case "advance": {
                    const recorded = recordedReaderSentences(doc, pages);
                    const at = recorded.findIndex((r) => r.sentence.id === position.litSentenceId);
                    const next = at >= 0 ? recorded[at + 1] : undefined;
                    if (next !== undefined) adopt(playClipPosition(doc, pages, position, next.sentence.id));
                    break;
                  }
                  case "userStop":
                    position = { ...position, litSentenceId: null };
                    break;
                  case "finish":
                    if (position.pageIndex === pages.length - 1) completed += 1;
                    break;
                  default:
                    break;
                }
              }
              // Invalid: page turns, Fin and playback page writes do nothing.
              break;
          }
          if (valid) {
            counter = counterFor(true, counter, pages.length, position.pageIndex);
            showPage();
            headingOnlyPages += pages.filter((p) => p.slices.length === 0).length;
          }
          check(label, before, reflowed);
        }
      }),
      { numRuns: 2000, seed: 1785, endOnFailure: false },
    );
    expect(runs).toBeGreaterThanOrEqual(2000);
    expect(headingOnlyPages).toBeGreaterThan(500);
    expect(invalidSteps).toBeGreaterThan(5_000);
    expect(steps).toBeGreaterThan(20_000);
    process.stdout.write(`anchor invariants: ${String(runs)} runs, ${String(steps)} steps, ${String(invalidSteps)} invalid-layout steps, ${String(headingOnlyPages)} heading-only layouts\n`);
  }, 30_000);
});
