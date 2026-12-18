/** The player's smallest side, in px (YouTube's rule for embeds). */
export const MIN_PLAYER_SIDE = 200;

/** The widest the portrait column grows, however wide its container is. */
export const MAX_PORTRAIT_COLUMN = 720;

/** The header above the player (back button row), in px. */
export const VIDEO_HEADER_HEIGHT = 56;

export interface PortraitBox {
  /** The width the screen is given, in px. */
  readonly width: number;
  /** The height the screen is given (insets already taken off), in px. */
  readonly height: number;
  /** How much of the foot the on-screen keyboard covers, in px. Absent: none. */
  readonly keyboard?: number | undefined;
}

export interface PortraitPlayerSize {
  /** Whether the header and player stay put while the page below scrolls. */
  readonly canPin: boolean;
  /** The content column: the box width, at most 720. */
  readonly columnWidth: number;
  /** The player frame, whole px. */
  readonly playerWidth: number;
  readonly playerHeight: number;
}

/**
 * The upright player size: the Flutter `VideoScreen` pin rule (`video_screen.dart` build). The
 * header and player pin when 80 px beyond the smallest player fit under the header (220 with the
 * keyboard up). A pinned player may not take more than 42% of the box, nor leave less than 120 px
 * for the page below, and then narrows to stay 16:9 and is centred.
 */
export function computePortraitPlayerSize(box: PortraitBox): PortraitPlayerSize {
  const keyboard = Math.max(0, box.keyboard ?? 0);
  const columnWidth = Math.min(box.width, MAX_PORTRAIT_COLUMN);
  const availableAfterHeader = box.height - VIDEO_HEADER_HEIGHT;
  const availableAboveKeyboard = availableAfterHeader - keyboard;
  const canPin =
    keyboard > 0
      ? availableAboveKeyboard >= MIN_PLAYER_SIDE + 220
      : availableAfterHeader >= MIN_PLAYER_SIDE + 80;
  const natural = Math.max(MIN_PLAYER_SIDE, (columnWidth * 9) / 16);
  const maxPinned = Math.max(
    MIN_PLAYER_SIDE,
    Math.min(availableAboveKeyboard - 120, box.height * 0.42),
  );
  const playerHeight = canPin ? Math.min(natural, maxPinned) : natural;
  const playerWidth =
    canPin && playerHeight < natural ? Math.min(columnWidth, (playerHeight * 16) / 9) : columnWidth;
  return {
    canPin,
    columnWidth,
    playerWidth: Math.round(playerWidth),
    playerHeight: Math.round(playerHeight),
  };
}
