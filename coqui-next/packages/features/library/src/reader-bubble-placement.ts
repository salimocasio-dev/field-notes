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
  readonly start: number;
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
  readonly isRtl?: boolean;
  readonly excludeBeside?: "beside-start" | "beside-end";
}): BubblePlacement {
  const { anchor, bubble, container, excludeBeside } = input;
  const isRtl = input.isRtl === true;
  const maxWidth = Math.max(0, Math.min(BUBBLE_MAX_WIDTH, container.width - 2 * BUBBLE_MIN_INSET));
  const width = Math.min(bubble.width, maxWidth);
  const reach = bubble.height + BUBBLE_POINTER_GAP;

  const wordStart = isRtl ? container.width - (anchor.left + anchor.width) : anchor.left;
  const wordEnd = isRtl ? container.width - anchor.left : anchor.left + anchor.width;
  const wordCenterFromStart = isRtl
    ? container.width - (anchor.left + anchor.width / 2)
    : anchor.left + anchor.width / 2;

  const spaceAbove = anchor.top - BUBBLE_PAGE_EDGE_INSET;
  const spaceBelow = container.height - (anchor.top + anchor.height) - BUBBLE_PAGE_EDGE_INSET;

  const placeHorizontal = (): {
    readonly start: number;
    readonly left: number;
    readonly pointerOffset: number;
  } => {
    const maxStart = Math.max(BUBBLE_MIN_INSET, container.width - BUBBLE_MIN_INSET - width);
    const centered = wordCenterFromStart - width / 2;
    const rawStart =
      centered < BUBBLE_PAGE_EDGE_INSET
        ? wordStart - 4
        : centered + width > container.width - BUBBLE_PAGE_EDGE_INSET
          ? wordEnd + 4 - width
          : centered;
    const start = clamp(rawStart, BUBBLE_MIN_INSET, maxStart);
    const left = isRtl ? container.width - start - width : start;
    const pointerOffset = clamp(wordCenterFromStart - start, 16, Math.max(16, width - 28));
    return { start, left, pointerOffset };
  };

  if (spaceAbove >= reach) {
    const { start, left, pointerOffset } = placeHorizontal();
    return {
      side: "above",
      start,
      left,
      top: anchor.top - BUBBLE_POINTER_GAP - bubble.height,
      maxWidth,
      pointerOffset,
    };
  }
  if (spaceBelow >= reach) {
    const { start, left, pointerOffset } = placeHorizontal();
    return {
      side: "below",
      start,
      left,
      top: anchor.top + anchor.height + BUBBLE_POINTER_GAP,
      maxWidth,
      pointerOffset,
    };
  }

  const spaceStart = wordStart - BUBBLE_MIN_INSET;
  const spaceEnd = container.width - wordEnd - BUBBLE_MIN_INSET;
  const anchorCenterY = anchor.top + anchor.height / 2;
  const vInset = Math.max(
    0,
    Math.min(
      container.height > 2 * BUBBLE_PAGE_EDGE_INSET
        ? BUBBLE_PAGE_EDGE_INSET
        : Math.max(0, Math.floor((container.height - bubble.height) / 2)),
      Math.floor((container.height - bubble.height) / 2),
    ),
  );
  const clampVertical = (rawTop: number): number =>
    clamp(rawTop, vInset, Math.max(vInset, container.height - vInset - bubble.height));
  const top = clampVertical(anchorCenterY - bubble.height / 2);
  const pointerOffsetY = clamp(anchorCenterY - top, 16, Math.max(16, bubble.height - 28));

  const placeBesideStart = (): BubblePlacement => {
    const sideMaxWidth = Math.max(0, Math.min(BUBBLE_MAX_WIDTH, spaceStart - BUBBLE_POINTER_GAP));
    const sideWidth = Math.min(width, sideMaxWidth);
    const maxSideStart = Math.max(BUBBLE_MIN_INSET, container.width - BUBBLE_MIN_INSET - sideWidth);
    const start = clamp(wordStart - BUBBLE_POINTER_GAP - sideWidth, BUBBLE_MIN_INSET, maxSideStart);
    const left = isRtl ? container.width - start - sideWidth : start;
    return {
      side: "beside-start",
      start,
      left,
      top,
      maxWidth: sideMaxWidth,
      pointerOffset: pointerOffsetY,
    };
  };

  const placeBesideEnd = (): BubblePlacement => {
    const sideMaxWidth = Math.max(0, Math.min(BUBBLE_MAX_WIDTH, spaceEnd - BUBBLE_POINTER_GAP));
    const sideWidth = Math.min(width, sideMaxWidth);
    const maxSideStart = Math.max(BUBBLE_MIN_INSET, container.width - BUBBLE_MIN_INSET - sideWidth);
    const start = clamp(wordEnd + BUBBLE_POINTER_GAP, BUBBLE_MIN_INSET, maxSideStart);
    const left = isRtl ? container.width - start - sideWidth : start;
    return {
      side: "beside-end",
      start,
      left,
      top,
      maxWidth: sideMaxWidth,
      pointerOffset: pointerOffsetY,
    };
  };

  const canStart = excludeBeside !== "beside-start" && spaceStart >= BUBBLE_SIDE_MIN_SPACE;
  const canEnd = excludeBeside !== "beside-end" && spaceEnd >= BUBBLE_SIDE_MIN_SPACE;
  if (isRtl) {
    if (canStart) return placeBesideStart();
    if (canEnd) return placeBesideEnd();
  } else {
    if (canEnd) return placeBesideEnd();
    if (canStart) return placeBesideStart();
  }

  // Neither fits and there is no room at the sides: sit below, held inside the page.
  const { start, left, pointerOffset } = placeHorizontal();
  return {
    side: "below",
    start,
    left,
    top: clampVertical(anchor.top + anchor.height + BUBBLE_POINTER_GAP),
    maxWidth,
    pointerOffset,
  };
}
