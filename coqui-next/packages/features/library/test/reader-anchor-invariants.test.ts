import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { SPANISH } from "@coqui/contracts";
import {
  type PositionChange,
  type ReaderPosition,
  anchorForPage,
  anchorFromSavedPlace,
  anchorsEqual,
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
  | { readonly t: "reopen"; readonly width: number; readonly height: number; readonly estimateWidth: number };

const sentenceArb = fc.record({ words: fc.integer({ min: 1, max: 40 }), clip: fc.boolean() });
const paragraphArb = fc.array(sentenceArb, { minLength: 1, maxLength: 3 });
const bookArb: fc.Arbitrary<BookSpec> = fc.record({
  header: fc.integer({ min: 0, max: 220 }),
  chapters: fc.array(fc.array(paragraphArb, { minLength: 0, maxLength: 4 }), { minLength: 1, maxLength: 4 }),
});
const opArb: fc.Arbitrary<Op> = fc.oneof(
  { weight: 4, arbitrary: fc.record({ t: fc.constant("resize" as const), width: fc.integer({ min: 120, max: 1300 }), height: fc.integer({ min: 100, max: 900 }) }) },
  { weight: 3, arbitrary: fc.constant({ t: "next" as const }) },
  { weight: 2, arbitrary: fc.constant({ t: "prev" as const }) },
  { weight: 1, arbitrary: fc.record({ t: fc.constant("chapter" as const), at: fc.integer({ min: 0, max: 5 }) }) },
  { weight: 2, arbitrary: fc.constant({ t: "play" as const }) },
  { weight: 3, arbitrary: fc.constant({ t: "advance" as const }) },
  { weight: 1, arbitrary: fc.constant({ t: "stop" as const }) },
  { weight: 1, arbitrary: fc.constant({ t: "userStop" as const }) },
  { weight: 2, arbitrary: fc.record({ t: fc.constant("reopen" as const), width: fc.integer({ min: 120, max: 1300 }), height: fc.integer({ min: 100, max: 900 }), estimateWidth: fc.integer({ min: 120, max: 1300 }) }) },
);

describe("reading anchor invariants", () => {
  it("holds after every step of random books and random navigation, resizing and playback", () => {
    let runs = 0;
    let steps = 0;
    let headingOnlyPages = 0;
    fc.assert(
      fc.property(bookArb, fc.array(opArb, { minLength: 12, maxLength: 40 }), (spec, ops) => {
        runs += 1;
        const doc = buildDoc(spec);
        const measurer = measurerWith(spec.header);
        const settings = new ReaderSettings();
        const layout = (width: number, height: number): ReaderPage[] =>
          paginateDocument({ doc, contentWidth: Math.max(40, width - 56), contentHeight: height, settings, language: SPANISH, measurer });
        let pages = layout(393, 560);
        let position: ReaderPosition = turnPosition(pages, { anchor: anchorForPage(pages, 0), pageIndex: 0, litSentenceId: null }, 0).position;
        const savedOf = (anchor: ReaderPosition["anchor"]): ReturnType<typeof savedFieldsOf> & { kind: string } => ({
          ...savedFieldsOf(anchor),
          kind: anchor.kind,
        });
        let saved = savedOf(position.anchor);
        const words = (texts: readonly string[]): string[] => texts.flatMap((t) => t.split(/\s+/u).filter((w) => w.length > 0));
        const credited = new Set<string>();
        const shown = new Set<string>();
        const showPage = (): void => {
          const page = pages[position.pageIndex];
          const chapter = page === undefined ? undefined : doc.chapters[page.chapterIndex];
          if (page === undefined || chapter === undefined) return;
          // What the learner could see: the slices of the page shown after the layout was ready.
          for (const slice of page.slices) {
            const text = chapter.paragraphs[slice.paragraphIndex]?.text.slice(slice.charStart, slice.charEnd) ?? "";
            for (const w of words([text])) shown.add(w);
          }
          for (const w of words(shownSliceTexts(doc, pages, position.pageIndex, true))) credited.add(w);
        };

        const adopt = (change: PositionChange): void => {
          position = change.position;
          if (change.anchorChanged) saved = savedOf(position.anchor);
        };
        const check = (label: string, before: ReaderPosition | null, reflowed: boolean): void => {
          steps += 1;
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
          // (e) with a lit sentence, the shown page contains it
          // no word is credited unless it lay on a page shown after the layout was ready
          for (const w of credited) expect(shown.has(w), `credit: ${label}`).toBe(true);
          if (position.litSentenceId !== null) {
            expect(sentenceLocation(doc, pages, position.litSentenceId)?.page, `e: ${label}`).toBe(position.pageIndex);
          }
        };
        headingOnlyPages += pages.filter((p) => p.slices.length === 0).length;
        showPage();
        check("start", null, false);

        for (const op of ops) {
          const before = position;
          const label = JSON.stringify(op);
          switch (op.t) {
            case "resize": {
              pages = layout(op.width, op.height);
              headingOnlyPages += pages.filter((p) => p.slices.length === 0).length;
              adopt(reflowPosition(doc, pages, position));
              check(label, before, true);
              break;
            }
            case "next":
            case "prev": {
              const target = position.pageIndex + (op.t === "next" ? 1 : -1);
              if (target >= 0 && target < pages.length) adopt(turnPosition(pages, position, target));
              check(label, before, false);
              break;
            }
            case "chapter": {
              const chapter = op.at % doc.chapters.length;
              adopt(turnPosition(pages, position, firstPageOfChapter(pages, chapter)));
              check(label, before, false);
              break;
            }
            case "play": {
              const recorded = recordedReaderSentences(doc, pages);
              const first = recorded.find((r) => r.lastPage >= position.pageIndex) ?? recorded[0];
              if (first !== undefined) adopt(playClipPosition(doc, pages, position, first.sentence.id));
              check(label, before, false);
              break;
            }
            case "advance": {
              const recorded = recordedReaderSentences(doc, pages);
              const at = recorded.findIndex((r) => r.sentence.id === position.litSentenceId);
              const next = at >= 0 ? recorded[at + 1] : undefined;
              if (next !== undefined) adopt(playClipPosition(doc, pages, position, next.sentence.id));
              check(label, before, false);
              break;
            }
            case "stop": {
              check(label, before, false);
              break;
            }
            case "userStop": {
              position = { ...position, litSentenceId: null };
              check(label, before, false);
              break;
            }
            case "reopen": {
              // The estimate layout comes first, at another width: it must credit and save nothing.
              const estimate = paginateDocument({ doc, contentWidth: Math.max(40, op.estimateWidth - 56), contentHeight: op.height, settings, language: SPANISH });
              const creditedBefore = credited.size;
              for (let i = 0; i < estimate.length; i += 1) {
                for (const w of words(shownSliceTexts(doc, estimate, i, false))) credited.add(w);
              }
              expect(credited.size, `estimate credit: ${label}`).toBe(creditedBefore);
              const savedBefore = saved;
              pages = layout(op.width, op.height);
              headingOnlyPages += pages.filter((p) => p.slices.length === 0).length;
              const savedPlace = { page: 0, chapterIndex: saved.chapterIndex, paragraphIndex: saved.paragraphIndex, charOffset: saved.charOffset, anchorKind: saved.kind === "heading" ? ("heading" as const) : ("text" as const) };
              position = openPosition(doc, pages, savedPlace);
              // the restored anchor is the saved anchor, kind included
              expect(anchorsEqual(position.anchor, before.anchor), `restore: ${label}`).toBe(true);
              expect(anchorsEqual(position.anchor, anchorFromSavedPlace(savedPlace)), `restore: ${label}`).toBe(true);
              expect(saved, `reopen saved: ${label}`).toEqual(savedBefore);
              showPage();
              check(label, null, false);
              break;
            }
          }
          if (op.t !== "reopen") showPage();
        }
      }),
      { numRuns: 2000, seed: 1785, endOnFailure: false },
    );
    expect(runs).toBeGreaterThanOrEqual(2000);
    // The generator really reaches heading-only pages and many steps.
    expect(headingOnlyPages).toBeGreaterThan(500);
    expect(steps).toBeGreaterThan(20_000);
    process.stdout.write(`anchor invariants: ${String(runs)} runs, ${String(steps)} steps, ${String(headingOnlyPages)} heading-only page layouts\n`);
  }, 30_000);
});
