import { describe, expect, it, vi } from "vitest";
import {
  BUBBLE_MAX_WIDTH,
  BUBBLE_MIN_INSET,
  BUBBLE_PAGE_EDGE_INSET,
  BUBBLE_POINTER_GAP,
  placeBubble,
} from "../src/reader-bubble-placement.ts";
import { layoutIsValid } from "../src/reader-anchor.ts";
import {
  areReaderFontsReady,
  readerFontSpecs,
  waitForReaderFonts,
} from "../src/ui/reader-dom-measurer.ts";

describe("reader-bubble-placement (LTR & RTL logical coordinates)", () => {
  it("places above or below using logical start and mirrors left in RTL", () => {
    const container = { width: 400, height: 600 };
    const bubble = { width: 200, height: 80 };
    // Word near the right edge in RTL (inline-start edge).
    const anchor = { left: 320, top: 200, width: 60, height: 24 };

    const rtl = placeBubble({ anchor, bubble, container, isRtl: true });
    expect(rtl.side).toBe("above");
    expect(rtl.maxWidth).toBe(BUBBLE_MAX_WIDTH);
    // wordStart = 400 - 380 = 20, wordCenterFromStart = 400 - 350 = 50 -> centered = -50 < 24 -> wordStart - 4 = 16
    expect(rtl.start).toBe(16);
    expect(rtl.left).toBe(container.width - rtl.start - bubble.width);
    expect(rtl.pointerOffset).toBe(50 - rtl.start);

    const ltr = placeBubble({ anchor, bubble, container, isRtl: false });
    expect(ltr.side).toBe("above");
    expect(ltr.start).toBe(ltr.left);
  });

  it("prefers inline-start side in RTL and inline-end side in LTR when neither above nor below fits", () => {
    const container = { width: 600, height: 140 };
    const bubble = { width: 150, height: 90 };
    // Centered word: plenty of space on both left and right, none above or below.
    const anchor = { left: 260, top: 55, width: 80, height: 30 };

    const rtl = placeBubble({ anchor, bubble, container, isRtl: true });
    expect(rtl.side).toBe("beside-start");
    // RTL start side is to the right of the word (left >= anchor.left + anchor.width + gap)
    expect(rtl.left).toBe(anchor.left + anchor.width + BUBBLE_POINTER_GAP);
    expect(rtl.pointerOffset).toBe(Math.max(16, 70 - rtl.top));

    const ltr = placeBubble({ anchor, bubble, container, isRtl: false });
    expect(ltr.side).toBe("beside-end");
    expect(ltr.left).toBe(anchor.left + anchor.width + BUBBLE_POINTER_GAP);
  });

  it("falls back to beside-end in RTL when only the left side has room and narrows maxWidth on small screens", () => {
    const container = { width: 300, height: 120 };
    const bubble = { width: 280, height: 90 };
    // Word hugging the right edge in RTL: spaceStart is tiny, spaceEnd (left side) is > 140.
    const anchor = { left: 240, top: 45, width: 40, height: 24 };

    const rtl = placeBubble({ anchor, bubble, container, isRtl: true });
    expect(rtl.side).toBe("beside-end");
    expect(rtl.maxWidth).toBe(container.width - 60 - BUBBLE_MIN_INSET - BUBBLE_POINTER_GAP);

    // Narrow screen clamps maxWidth to container.width - 2 * BUBBLE_MIN_INSET.
    const narrow = placeBubble({
      anchor: { left: 20, top: 200, width: 40, height: 24 },
      bubble: { width: 320, height: 60 },
      container: { width: 240, height: 600 },
      isRtl: true,
    });
    expect(narrow.maxWidth).toBe(240 - 2 * BUBBLE_MIN_INSET);
  });

  it("supports excludeBeside to pick the alternate beside side when preferred side clips", () => {
    const container = { width: 500, height: 216 };
    const anchor = { left: 295, top: 95, width: 45, height: 24 };
    const bubble = { width: 200, height: 120 };

    const preferred = placeBubble({ anchor, bubble, container, isRtl: true });
    expect(preferred.side).toBe("beside-start");
    expect(preferred.maxWidth).toBe(136);

    const alternate = placeBubble({
      anchor,
      bubble,
      container,
      isRtl: true,
      excludeBeside: "beside-start",
    });
    expect(alternate.side).toBe("beside-end");
    expect(alternate.maxWidth).toBe(271);
  });

  it("clamps oversized fallback-below bubbles within vertical page insets on 300x216 stage without clipping", () => {
    const container = { width: 300, height: 216 };
    const anchor = { left: 130, top: 95, width: 40, height: 24 };
    const bubbleHeight = container.height - 2 * BUBBLE_PAGE_EDGE_INSET;
    const placed = placeBubble({
      anchor,
      bubble: { width: 220, height: bubbleHeight },
      container,
    });
    expect(placed.side).toBe("below");
    expect(placed.top).toBeGreaterThanOrEqual(BUBBLE_PAGE_EDGE_INSET);
    expect(placed.top + bubbleHeight).toBeLessThanOrEqual(container.height - BUBBLE_PAGE_EDGE_INSET);

    // Even if a caller passes an oversized bubble exceeding container.height - 2 * inset, top + height <= container.height.
    const oversized = placeBubble({
      anchor,
      bubble: { width: 220, height: 200 },
      container,
    });
    expect(oversized.side).toBe("below");
    expect(oversized.top).toBeGreaterThanOrEqual(0);
    expect(oversized.top + 200).toBeLessThanOrEqual(container.height);
  });
});

describe("reader font readiness & layoutIsValid", () => {
  it("requires fontsReady on non-layoutless environments and provides font specs per script", async () => {
    expect(
      layoutIsValid({
        layoutless: false,
        stageWidth: 393,
        stageHeight: 560,
        measurerWorks: true,
        builtMeasured: true,
        fontsReady: false,
      }),
    ).toBe(false);
    expect(
      layoutIsValid({
        layoutless: false,
        stageWidth: 393,
        stageHeight: 560,
        measurerWorks: true,
        builtMeasured: true,
        fontsReady: true,
      }),
    ).toBe(true);

    expect(readerFontSpecs("literata", "Latn")).toEqual([
      '400 19px "Literata"',
      '600 26px "Literata"',
    ]);
    expect(readerFontSpecs("atkinson", "Latn")).toEqual([
      '400 19px "Atkinson Hyperlegible Next"',
      '600 26px "Literata"',
    ]);
    expect(readerFontSpecs("lexend", "Latn")).toEqual([
      '400 19px "Lexend"',
      '600 26px "Literata"',
    ]);
    expect(readerFontSpecs("literata", "Arab")).toEqual([
      '500 21px "Noto Sans Arabic"',
      '700 28px "Noto Sans Arabic"',
    ]);

    expect(areReaderFontsReady("literata", "Latn")).toBe(true);
    await expect(waitForReaderFonts("literata", "Latn")).resolves.toBe("loaded");

    const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
    try {
      Object.defineProperty(document, "fonts", {
        configurable: true,
        value: {
          status: "loaded" as FontFaceSetLoadStatus,
          ready: Promise.resolve(),
          check: () => {
            throw new Error("invalid font spec");
          },
          load: () => Promise.resolve([]),
        },
      });
      expect(areReaderFontsReady("literata", "Latn")).toBe(false);
      await expect(waitForReaderFonts("literata", "Latn")).resolves.toBe("failed");
    } finally {
      if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
      else Reflect.deleteProperty(document, "fonts");
      vi.restoreAllMocks();
    }
  });
});
