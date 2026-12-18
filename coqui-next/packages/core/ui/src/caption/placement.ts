export interface Box {
  readonly left: number;
  readonly top: number;
  readonly right: number;
  readonly bottom: number;
}

export interface Size {
  readonly width: number;
  readonly height: number;
}

export interface PopoverPlacement {
  /** The popover's top-left corner, in viewport CSS px. Physical, never mirrored. */
  readonly x: number;
  readonly y: number;
  /** Above the anchor (else below). */
  readonly above: boolean;
  /** The tail's tip, from the popover's left edge. */
  readonly tailX: number;
}

export interface PlacementInput {
  readonly anchor: Box;
  readonly popover: Size;
  readonly area: Size;
  readonly gap?: number;
  readonly margin?: number;
}

const clamp = (value: number, low: number, high: number): number => Math.min(high, Math.max(low, value));

/** Point at the word's column, but clear every visible row of the caption, including when it scrolls. */
export function popoverAnchor(word: Box, caption?: Box): Box {
  if (!caption || caption.bottom <= caption.top) return word;
  return {
    left: word.left,
    right: word.right,
    top: Math.min(word.top, caption.top),
    bottom: Math.max(word.bottom, caption.bottom),
  };
}

/**
 * Where a popover goes by its anchor inside the area: centred on it, `margin` from the sides, `gap`
 * from the anchor. Above when it fits there, else below when it fits there. When neither side fits it
 * takes the side with more room (above on a tie) and is moved to stay `margin` from the top and
 * bottom: staying whole and tappable comes before not covering the anchor. A popover taller than the
 * area less both margins starts at the margin.
 *
 * Physical coordinates, never mirrored: the anchor is where the word really is on screen.
 */
export function popoverPlacementFor({ anchor, popover, area, gap = 8, margin = 12 }: PlacementInput): PopoverPlacement {
  const centre = (anchor.left + anchor.right) / 2;
  const maxX = area.width - margin - popover.width;
  const x = maxX < margin ? margin : clamp(centre - popover.width / 2, margin, maxX);
  const yAbove = anchor.top - gap - popover.height;
  const yBelow = anchor.bottom + gap;
  const maxY = area.height - margin - popover.height;
  let above: boolean;
  let y: number;
  if (yAbove >= margin) {
    above = true;
    y = yAbove;
  } else if (yBelow <= maxY) {
    above = false;
    y = yBelow;
  } else {
    const roomAbove = anchor.top - gap - margin;
    const roomBelow = area.height - margin - anchor.bottom - gap;
    above = roomAbove >= roomBelow;
    y = maxY < margin ? margin : clamp(above ? yAbove : yBelow, margin, maxY);
  }
  const tailX = popover.width < 32 ? popover.width / 2 : clamp(centre - x, 16, popover.width - 16);
  return { x, y, above, tailX };
}
