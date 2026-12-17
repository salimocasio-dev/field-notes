/** Font families by role. Each is bundled in `fonts/`; nothing loads from a CDN. */
export const nocheFont = {
  atkinson: "Atkinson Hyperlegible Next",
  bricolage: "Bricolage Grotesque",
  bricolageDisplay: "Bricolage Grotesque Display",
  literata: "Literata",
  lexend: "Lexend",
  notoSansArabic: "Noto Sans Arabic",
  /** A script with no bundled font: the platform font. */
  system: "system-ui",
} as const;

export type NocheFontFamily = (typeof nocheFont)[keyof typeof nocheFont];

export interface NocheTypeStyle {
  readonly family: NocheFontFamily;
  readonly weight: number;
  /** CSS px. */
  readonly size: number;
  /** Line height in CSS px. */
  readonly line: number;
  /** Letter spacing in CSS px. */
  readonly tracking: number;
  /** The label styles are written in normal case and shown in capitals. */
  readonly uppercase: boolean;
  /** Tried after `family`, before the generic stack. */
  readonly fallback: readonly NocheFontFamily[];
}

interface StyleExtras {
  readonly tracking?: number;
  readonly uppercase?: boolean;
  readonly fallback?: readonly NocheFontFamily[];
}

function style(family: NocheFontFamily, weight: number, size: number, line: number, extras: StyleExtras = {}): NocheTypeStyle {
  return {
    family,
    weight,
    size,
    line,
    tracking: extras.tracking ?? 0,
    uppercase: extras.uppercase ?? false,
    fallback: extras.fallback ?? [],
  };
}

const { atkinson, bricolage, bricolageDisplay, literata, lexend, notoSansArabic } = nocheFont;
const label = { tracking: 0.72, uppercase: true } as const;
const arabicFallback = { fallback: [notoSansArabic] } as const;

/** The 30 Noche text styles of the Flutter `NocheType`, same names. None sets a colour. */
export const nocheType = {
  pageTitle: style(bricolage, 700, 24, 24),
  sheetTitle: style(bricolage, 700, 20, 24),
  bigNumber: style(bricolageDisplay, 800, 64, 64),
  statNumber: style(bricolageDisplay, 800, 56, 48),
  label: style(atkinson, 600, 12, 12, label),
  labelStrong: style(atkinson, 700, 12, 12, label),
  tabLabel: style(atkinson, 600, 12, 12),
  tabLabelOn: style(atkinson, 700, 12, 12),
  button: style(atkinson, 600, 14, 14),
  buttonStrong: style(atkinson, 700, 14, 14),
  primary: style(atkinson, 700, 18, 18, arabicFallback),
  primarySmall: style(atkinson, 700, 17, 17, arabicFallback),
  body: style(atkinson, 500, 14, 20),
  bodySmall: style(atkinson, 500, 13, 16),
  bodyLarge: style(atkinson, 500, 16, 24),
  row: style(atkinson, 600, 18, 24),
  cardTitle: style(atkinson, 700, 22, 24),
  rowTitle: style(atkinson, 700, 16, 20),
  placeTitle: style(atkinson, 800, 32, 40),
  lessonLine: style(atkinson, 600, 28, 36),
  lessonPrompt: style(atkinson, 500, 18, 24),
  transcript: style(atkinson, 500, 17, 24),
  transcriptNow: style(atkinson, 700, 24, 32),
  bookTitle: style(literata, 600, 26, 32),
  bookBody: style(literata, 400, 19, 31),
  bookBodyAtkinson: style(atkinson, 400, 19, 31),
  bookBodyLexend: style(lexend, 400, 19, 31),
  dropCap: style(literata, 600, 60, 52),
  cover: style(literata, 600, 13, 16),
  coverSmall: style(literata, 600, 10, 12),
} as const;

export type NocheTypeName = keyof typeof nocheType;

/**
 * Styles Flutter makes with `copyWith` at the place of use: the mic word (`buttonStrong` at 16 / 24),
 * the switch row's two lines, and the large segmented option (`button` and `buttonStrong` at 16).
 * They are not `NocheType` entries, so they live apart from `nocheType`.
 */
export const nocheDerivedType = {
  micWord: style(atkinson, 700, 16, 24),
  switchLabel: style(atkinson, 600, 15, 20),
  switchSubtitle: style(atkinson, 500, 12, 16),
  segmentLarge: style(atkinson, 600, 16, 16),
  segmentLargeStrong: style(atkinson, 700, 16, 16),
} as const;

export type NocheDerivedTypeName = keyof typeof nocheDerivedType;

/**
 * The style for a course in `script` (an ISO 15924 code). `Latn` is unchanged. `Arab` is Noto Sans
 * Arabic, size + 2, line height about 1.7 rounded to 4, weight 500 or 700, no tracking. Any other
 * script has no bundled font and gets the platform font; `onUnbundled` hears about it.
 */
export function forScript(base: NocheTypeStyle, script: string, onUnbundled?: (script: string) => void): NocheTypeStyle {
  if (script === "Latn") return base;
  if (script === "Arab") {
    const size = base.size + 2;
    const line = Math.round((size * 1.7) / 4) * 4;
    return {
      family: nocheFont.notoSansArabic,
      weight: base.weight >= 600 ? 700 : 500,
      size,
      line,
      tracking: 0,
      uppercase: false,
      fallback: [],
    };
  }
  onUnbundled?.(script);
  return { ...base, family: nocheFont.system, fallback: [], uppercase: false };
}

/** `pageTitle` becomes `page-title`. */
export function kebab(name: string): string {
  return name.replace(/[A-Z]/g, (letter) => "-" + letter.toLowerCase());
}

/** The class that sets the style, from the generated `tokens.css`. */
export function typeClass(name: NocheTypeName | NocheDerivedTypeName): string {
  return "noche-type-" + kebab(name);
}

/** The CSS font-family value for a style. */
export function fontStack(base: NocheTypeStyle): string {
  const serif = base.family === nocheFont.literata;
  const generic = base.family === nocheFont.system ? ["sans-serif"] : serif ? ["Georgia", "serif"] : ["system-ui", "sans-serif"];
  const names = [base.family, ...base.fallback, ...generic];
  return names.map((name) => (/^[a-z-]+$/.test(name) ? name : `"${name}"`)).join(", ");
}
