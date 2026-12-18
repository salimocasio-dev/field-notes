import { describe, expect, it } from "vitest";
import { popoverAnchor, popoverPlacementFor } from "../src/caption/placement.ts";

const area = { width: 390, height: 220 };
const popover = { width: 160, height: 60 };
const box = (left: number, top: number, width = 40, height = 48) => ({ left, top, right: left + width, bottom: top + height });

describe("popoverAnchor", () => {
  it("clears every first-row button while pointing at the tapped second-row word", () => {
    const first = [box(80, 100, 80), box(160, 100, 60), box(220, 100, 90)];
    const anchor = popoverAnchor(box(230, 148), box(70, 100, 250, 96));
    const place = popoverPlacementFor({ anchor, popover, area });
    for (const word of first) expect(place.y + popover.height).toBeLessThanOrEqual(word.top);
    expect(place.x + place.tailX).toBe(250);
    expect(place.y + popover.height).toBe(92);
  });

  it("flips below the last row when the first row is near the top", () => {
    const anchor = popoverAnchor(box(100, 20), box(70, 20, 250, 96));
    const place = popoverPlacementFor({ anchor, popover, area });
    expect(place.above).toBe(false);
    expect(place.y).toBe(124);
  });

  it("keeps the same bounds for a single row or a standalone word", () => {
    const word = box(130, 120);
    expect(popoverAnchor(word, box(70, 120, 250))).toEqual(word);
    expect(popoverAnchor(word)).toEqual(word);
  });

  it("includes the whole word when it straddles a scroll edge", () => {
    const caption = box(70, 100, 250, 96);
    expect(popoverAnchor(box(120, 80), caption)).toEqual(box(120, 80, 40, 116));
    expect(popoverAnchor(box(120, 160), caption)).toEqual(box(120, 100, 40, 108));
  });
});

// The cases of the Flutter townPopoverPlacementFor tests.
describe("popoverPlacementFor", () => {
  it("sits above, centred on the anchor", () => {
    const place = popoverPlacementFor({ anchor: box(170, 144), popover, area });
    expect(place).toEqual({ x: 110, y: 76, above: true, tailX: 80 });
  });

  it("keeps 12 px from the start edge", () => {
    const place = popoverPlacementFor({ anchor: box(0, 144), popover, area });
    expect(place.x).toBe(12);
    expect(place.above).toBe(true);
    expect(place.tailX).toBe(16);
  });

  it("keeps 12 px from the end edge", () => {
    const place = popoverPlacementFor({ anchor: box(350, 144), popover, area });
    expect(place.x).toBe(390 - 12 - 160);
    expect(place.tailX).toBeLessThanOrEqual(144);
  });

  it("flips below when there is no room above", () => {
    const place = popoverPlacementFor({ anchor: box(170, 20), popover, area });
    expect(place.above).toBe(false);
    expect(place.y).toBe(20 + 48 + 8);
  });

  it("when neither side fits it takes the side with more room, staying whole", () => {
    const high = popoverPlacementFor({ anchor: box(170, 40, 40, 100), popover: { width: 160, height: 100 }, area: { width: 390, height: 220 } });
    expect(high.y).toBeGreaterThanOrEqual(12);
    expect(high.y + 100).toBeLessThanOrEqual(220 - 12);
    const low = popoverPlacementFor({ anchor: box(170, 80, 40, 100), popover: { width: 160, height: 100 }, area });
    expect(low.y).toBeGreaterThanOrEqual(12);
    expect(low.y + 100).toBeLessThanOrEqual(208);
    expect(high.above).toBe(false);
    expect(low.above).toBe(true);
  });

  it("a popover taller than the area starts at the margin", () => {
    const place = popoverPlacementFor({ anchor: box(170, 100), popover: { width: 160, height: 400 }, area });
    expect(place.y).toBe(12);
  });

  it("clamps the tail 16 px from the popover's edges", () => {
    const left = popoverPlacementFor({ anchor: box(0, 144, 10), popover, area });
    expect(left.tailX).toBe(16);
    const right = popoverPlacementFor({ anchor: box(380, 144, 10), popover, area });
    expect(right.tailX).toBe(144);
  });

  it("a popover wider than the area starts at the margin", () => {
    const place = popoverPlacementFor({ anchor: box(170, 144), popover: { width: 500, height: 60 }, area });
    expect(place.x).toBe(12);
  });
});
