/**
 * `reader_word_bubble.dart` placement: above the word when it fits, else below, else beside it
 * (only when neither fits and the side has room). All numbers are Flutter's.
 */
export const BUBBLE_MIN_INSET = 16;
export const BUBBLE_PAGE_EDGE_INSET = 24;
export const BUBBLE_POINTER_GAP = 8;
export const BUBBLE_POINTER_SIZE = 12;
export const BUBBLE_SIDE_MIN_SPACE = 140;
export const BUBBLE_MAX_WIDTH = 320;

export interface PlacementRect {
  readonly left: number;
  readonly top: number;
  readonly width: number;
  readonly height: number;
}

export interface PlacementSize {
  readonly width: number;
  readonly height: number;
}

export type BubbleSide = "above" | "below" | "beside-start" | "beside-end";

export interface BubblePlacement {
  readonly side: BubbleSide;
  readonly left: number;
  readonly top: number;
  readonly maxWidth: number;
  /** Where the pointer's centre sits: along the bubble's x for above/below, along its y for beside. */
  readonly pointerOffset: number;
}

function clamp(value: number, low: number, high: number): number {
  if (high < low) return low;
  return Math.min(Math.max(value, low), high);
}

export function placeBubble(input: {
  readonly anchor: PlacementRect;
  readonly bubble: PlacementSize;
  readonly container: PlacementSize;
}): BubblePlacement {
  const { anchor, bubble, container } = input;
  const maxWidth = Math.max(0, Math.min(BUBBLE_MAX_WIDTH, container.width - 2 * BUBBLE_MIN_INSET));
  const width = Math.min(bubble.width, maxWidth);
  const reach = bubble.height + BUBBLE_POINTER_GAP;
  const anchorCenterX = anchor.left + anchor.width / 2;
  const spaceAbove = anchor.top - BUBBLE_PAGE_EDGE_INSET;
  const spaceBelow = container.height - (anchor.top + anchor.height) - BUBBLE_PAGE_EDGE_INSET;

  const alongX = (): number =>
    clamp(anchorCenterX - width / 2, BUBBLE_MIN_INSET, container.width - BUBBLE_MIN_INSET - width);

  if (spaceAbove >= reach) {
    const left = alongX();
    return {
      side: "above",
      left,
      top: anchor.top - BUBBLE_POINTER_GAP - bubble.height,
      maxWidth,
      pointerOffset: clamp(anchorCenterX - left, 16, width - 28),
    };
  }
  if (spaceBelow >= reach) {
    const left = alongX();
    return {
      side: "below",
      left,
      top: anchor.top + anchor.height + BUBBLE_POINTER_GAP,
      maxWidth,
      pointerOffset: clamp(anchorCenterX - left, 16, width - 28),
    };
  }
  const spaceEnd = container.width - (anchor.left + anchor.width) - BUBBLE_MIN_INSET;
  const spaceStart = anchor.left - BUBBLE_MIN_INSET;
  const anchorCenterY = anchor.top + anchor.height / 2;
  const top = clamp(
    anchorCenterY - bubble.height / 2,
    BUBBLE_PAGE_EDGE_INSET,
    container.height - BUBBLE_PAGE_EDGE_INSET - bubble.height,
  );
  if (spaceEnd >= BUBBLE_SIDE_MIN_SPACE || spaceEnd >= spaceStart) {
    if (spaceEnd >= BUBBLE_SIDE_MIN_SPACE) {
      return {
        side: "beside-end",
        left: anchor.left + anchor.width + BUBBLE_POINTER_GAP,
        top,
        maxWidth: Math.max(0, Math.min(BUBBLE_MAX_WIDTH, spaceEnd - BUBBLE_POINTER_GAP)),
        pointerOffset: clamp(anchorCenterY - top, 16, bubble.height - 28),
      };
    }
  }
  if (spaceStart >= BUBBLE_SIDE_MIN_SPACE) {
    const sideWidth = Math.min(width, spaceStart - BUBBLE_POINTER_GAP);
    return {
      side: "beside-start",
      left: anchor.left - BUBBLE_POINTER_GAP - sideWidth,
      top,
      maxWidth: Math.max(0, Math.min(BUBBLE_MAX_WIDTH, spaceStart - BUBBLE_POINTER_GAP)),
      pointerOffset: clamp(anchorCenterY - top, 16, bubble.height - 28),
    };
  }
  // Neither fits and there is no room at the sides: sit below, held inside the page.
  const left = alongX();
  return {
    side: "below",
    left,
    top: clamp(
      anchor.top + anchor.height + BUBBLE_POINTER_GAP,
      BUBBLE_PAGE_EDGE_INSET,
      container.height - BUBBLE_PAGE_EDGE_INSET - bubble.height,
    ),
    maxWidth,
    pointerOffset: clamp(anchorCenterX - left, 16, width - 28),
  };
}
