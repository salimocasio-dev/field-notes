// repaso_layout.dart: the arithmetic of the picture games. Pictures are sized to the room that is left.

export const REPASO_GAP = 12;
export const WHERE_GAP = 12;
export const WHERE_ASPECT = 196 / 216;
export const WIDE_BREAKPOINT = 900;
export const WIDE_COLUMN = 760;
/** Three ¿Dónde? choices each need at least this much room in CSS px. */
export const WHERE_MIN_WIDTH = 150;

export interface PictureFit {
  readonly count: number;
  readonly width: number;
  readonly height: number;
  readonly gap: number;
  readonly aspect: number;
  readonly sideBySide?: boolean;
}

/**
 * The widest each of `count` pictures can be in the room. When height is tight, up to 48 px of
 * touchable width stays and the lesson scrolls.
 */
export function pictureChoiceWidth({ count, width, height, gap, aspect, sideBySide = false }: PictureFit): number {
  const gaps = (count - 1) * gap;
  const perWidth = sideBySide ? (width - gaps) / count : width;
  const perHeight = sideBySide ? height : (height - gaps) / count;
  const fitted = perHeight * aspect;
  return Math.max(0, Math.min(perWidth, Math.max(48, fitted)));
}

/** Three ¿Dónde? pictures when each would be at least 150 px wide, else two. */
export function whereChoiceCount(room: { readonly width: number; readonly height: number; readonly sideBySide?: boolean }): 2 | 3 {
  const fitted = pictureChoiceWidth({ count: 3, ...room, gap: WHERE_GAP, aspect: WHERE_ASPECT });
  return fitted >= WHERE_MIN_WIDTH ? 3 : 2;
}
