import { describe, expect, it } from "vitest";
import { SPANISH } from "@coqui/contracts";
import { type PageMeasurer, type MeasureOptions } from "../src/reader-measured-pack.ts";
import { ReaderDocument, ReaderSettings } from "../src/reader-model.ts";
import { paginateDocument } from "../src/reader-pagination.ts";
import { ReadingStore } from "../src/reading.ts";
import { FakeKeyValueStore } from "@coqui/testing";

/** Every character is 10 wide and a line is the settings' line height: deterministic, no layout needed. */
const CHAR_W = 10;
function fakeMeasurer(): PageMeasurer {
  return {
    textHeight(text: string, o: MeasureOptions): number {
      const width = o.width - (o.indent ? o.textSize * 1.4 : 0);
      // Whole words per line, as a browser wraps them.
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
    dropCapWidth: () => 40,
  };
}

describe("measured pagination", () => {
  it("spreads 126 x mamá over several 393-wide pages and never lets a page overflow", async () => {
    const store = new ReadingStore(new FakeKeyValueStore(), null);
    const body = Array.from({ length: 126 }, () => "mamá").join(" ");
    const saved = await store.add({ now: 1, title: "Mamá", body, generated: false });
    const doc = ReaderDocument.fromPersonal(saved);
    const settings = new ReaderSettings();
    const measurer = fakeMeasurer();
    const contentWidth = 393 - 56;
    const contentHeight = 560;
    const pages = paginateDocument({ doc, contentWidth, contentHeight, settings, language: SPANISH, measurer });
    expect(pages.length).toBeGreaterThan(1);

    const chapter = doc.chapters[0];
    expect(chapter).toBeDefined();
    let covered = 0;
    for (const page of pages) {
      let height = 0;
      for (const slice of page.slices) {
        const text = chapter?.paragraphs[slice.paragraphIndex]?.text.slice(slice.charStart, slice.charEnd) ?? "";
        height += measurer.textHeight(text, {
          width: contentWidth,
          indent: slice.hasIndent,
          textSize: settings.bodyFontSize,
          lineHeight: settings.bodyLineHeight,
          face: settings.font,
        });
        covered += slice.charEnd - slice.charStart;
      }
      // The first page also carries the chapter header, which the page measures with the estimate.
      if (!page.isChapterStart) expect(height).toBeLessThanOrEqual(contentHeight);
      expect(page.slices.length).toBeGreaterThan(0);
    }
    // Every word is on some page: nothing is dropped between pages (only the spaces at the breaks).
    expect(covered).toBeGreaterThanOrEqual(body.length - pages.length);
  });

  it("splits by words when a paragraph overflows and keeps the reading place by offset", async () => {
    const store = new ReadingStore(new FakeKeyValueStore(), null);
    const body = Array.from({ length: 60 }, (_, i) => `palabra${String(i)}`).join(" ");
    const saved = await store.add({ now: 1, title: "Palabras", body, generated: false });
    const doc = ReaderDocument.fromPersonal(saved);
    const settings = new ReaderSettings();
    const small = paginateDocument({ doc, contentWidth: 300, contentHeight: 300, settings, language: SPANISH, measurer: fakeMeasurer() });
    const tall = paginateDocument({ doc, contentWidth: 300, contentHeight: 900, settings, language: SPANISH, measurer: fakeMeasurer() });
    expect(small.length).toBeGreaterThan(tall.length);
    for (const page of small) {
      for (const slice of page.slices) {
        const text = doc.chapters[0]?.paragraphs[slice.paragraphIndex]?.text ?? "";
        // A slice stops at the end of a word.
        expect(slice.charEnd === text.length || /\s/u.test(text.charAt(slice.charEnd))).toBe(true);
      }
    }
  });
});
