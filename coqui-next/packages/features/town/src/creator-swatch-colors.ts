import { resolveGarmentColor, resolveHairColor, resolveSkinToneColor } from '@coqui/town-stage';
import {
  ACCENT_COLOR_SWATCHES,
  DEFAULT_APPEARANCE,
  HAIR_COLOR_SWATCHES,
  PRIMARY_COLOR_SWATCHES,
  SKIN_TONE_SWATCHES,
  toStageAppearance,
  type CreatorSwatchOption,
} from './creator-catalog.ts';

/** What a row of colour swatches picks. */
export type CreatorSwatchKind = 'skin' | 'hair' | 'top' | 'bottom';

export interface CreatorSwatchPaint {
  /** The swatch's colour, as CSS. */
  readonly color: string;
  /** Whether the swatch is a dark colour: its tick is drawn light on it, and dark otherwise. */
  readonly tone: 'dark' | 'light';
}

/** Below this relative luminance a light tick reads better than a dark one. */
const DARK_SWATCH_LUMINANCE = 0.179;

/**
 * The colour a swatch circle is filled with: the very colour the stage gives the character for
 * that pick, from the stage's own palette (which blends Noche tokens). The circles used to have
 * colours of their own in the stylesheet and had drifted from the character: the swatch called
 * auburn was pink while the hair it gave was a golden brown, and the top called indigo was a
 * brighter blue than the top it gave. One source, so a swatch can never again show a colour the
 * character does not get.
 */
export function creatorSwatchPaint(kind: CreatorSwatchKind, id: string): CreatorSwatchPaint {
  const stage = toStageAppearance({
    ...DEFAULT_APPEARANCE,
    ...(kind === 'skin' ? { skinToneId: id } : {}),
    ...(kind === 'hair' ? { hairColorId: id } : {}),
  });
  const color =
    kind === 'skin'
      ? resolveSkinToneColor(stage.skinToneId)
      : kind === 'hair'
        ? resolveHairColor(stage.hairColorId)
        : resolveGarmentColor(id);
  // The stage's colours are linear, so this is relative luminance as contrast is worked out.
  const luminance = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
  return {
    color: `#${color.getHexString()}`,
    tone: luminance < DARK_SWATCH_LUMINANCE ? 'dark' : 'light',
  };
}

/** Every swatch the creator shows, with the row it belongs to. */
export const CREATOR_SWATCH_ROWS: readonly {
  readonly kind: CreatorSwatchKind;
  readonly options: readonly CreatorSwatchOption[];
}[] = [
  { kind: 'skin', options: SKIN_TONE_SWATCHES },
  { kind: 'hair', options: HAIR_COLOR_SWATCHES },
  { kind: 'top', options: PRIMARY_COLOR_SWATCHES },
  { kind: 'bottom', options: ACCENT_COLOR_SWATCHES },
];
