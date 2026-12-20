import type { TownTimeBlock } from '@coqui/contracts';
import { nocheColors } from '@coqui/ui';
import * as THREE from 'three';
import type {
  StageAtmospherePreset,
  StageMaterialPreset,
  StageVec3,
  ThreeTownStagePaletteOverrides,
} from './types.ts';

/**
 * Clamp any saturated color away from red hues (hue < 15 deg or >= 345 deg)
 * so every derived architectural, atmosphere, character, and beacon color obeys Noche.
 */
export function clampSafeHue(source: THREE.Color): THREE.Color {
  const out = source.clone();
  const hsl = { h: 0, s: 0, l: 0 };
  out.getHSL(hsl);
  const deg = ((hsl.h * 360) % 360 + 360) % 360;
  if (hsl.s >= 0.24 && hsl.l >= 0.1 && (deg < 15 || deg >= 345)) {
    const safeDeg = deg < 15 ? 18 : 340;
    out.setHSL(safeDeg / 360, hsl.s, hsl.l);
  }
  return out;
}

/** Blend two `nocheColors` hex tokens linearly in Three.js color space. */
export function blendToken(a: string, b: string, t: number): THREE.Color {
  const clamped = Math.max(0, Math.min(1, t));
  return clampSafeHue(new THREE.Color(a).lerp(new THREE.Color(b), clamped));
}

function blendColors(a: THREE.Color, b: THREE.Color, t: number): THREE.Color {
  const clamped = Math.max(0, Math.min(1, t));
  return clampSafeHue(a.clone().lerp(b, clamped));
}

const MATERIAL_COLOR_TABLE: Readonly<Record<StageMaterialPreset, () => THREE.Color>> = {
  terracotta_tile: () => blendToken(nocheColors.next, nocheColors.sepiaRule, 0.42),
  interior_plaster: () => blendToken(nocheColors.sepiaPage, nocheColors.dayPage, 0.35),
  bedroom_plaster: () => blendToken(nocheColors.sepiaLit, nocheColors.sepiaPage, 0.45),
  bath_mosaic_floor: () => blendToken(nocheColors.listening, nocheColors.dayRule, 0.48),
  bath_wet_wall: () => blendToken(nocheColors.dayPage, nocheColors.text, 0.55),
  mahogany: () => blendToken(nocheColors.sepiaLabel, nocheColors.sepiaText, 0.48),
  mahogany_trim: () => blendToken(nocheColors.sepiaText, nocheColors.sepiaLabel, 0.32),
  mahogany_shuttered: () => blendToken(nocheColors.sepiaLabel, nocheColors.sepiaText, 0.36),
  cream_trim: () => blendToken(nocheColors.dayPage, nocheColors.sepiaPage, 0.35),
  white_plaster: () => blendToken(nocheColors.dayPage, nocheColors.text, 0.45),
  plinth_stone: () => blendToken(nocheColors.lessonBorder, nocheColors.dayLabel, 0.35),
  cedar_rafters: () => blendToken(nocheColors.sepiaLabel, nocheColors.next, 0.28),
  wrought_iron: () => blendToken(nocheColors.dayText, nocheColors.lessonGround, 0.5),
  brass: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.32),
  warm_amber_glass: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.45),
  window_glow: () => blendToken(nocheColors.next, nocheColors.dayPage, 0.55),
  linen_curtain: () => blendToken(nocheColors.sepiaPage, nocheColors.dayPage, 0.45),
  sheer_curtain: () => blendToken(nocheColors.text, nocheColors.dayPage, 0.5),
  caribbean_rug: () => blendToken(nocheColors.listening, nocheColors.sepiaRule, 0.35),
  bedroom_rug: () => blendToken(nocheColors.other, nocheColors.sepiaLit, 0.48),
  azulejo_backsplash: () => blendToken(nocheColors.listening, nocheColors.bar, 0.38),
  quartz_counter: () => blendToken(nocheColors.dayPage, nocheColors.dayRule, 0.25),
  butcher_block: () => blendToken(nocheColors.sepiaRule, nocheColors.next, 0.3),
  shower_glass: () => blendToken(nocheColors.listening, nocheColors.text, 0.65),
  adoquines_street: () => blendToken(nocheColors.bar, nocheColors.lessonBorder, 0.45),
  sidewalk_stone: () => blendToken(nocheColors.dayRule, nocheColors.label, 0.32),
  porch_tile: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.48),
  navy_zocalo: () => blendToken(nocheColors.chip, nocheColors.ground, 0.35),
  ochre_stucco: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.46),
  pastel_coral_wall: () => blendToken(nocheColors.next, nocheColors.other, 0.48),
  pastel_mint_wall: () => blendToken(nocheColors.right, nocheColors.dayPage, 0.56),
  terracotta_roof: () => blendToken(nocheColors.next, nocheColors.callHalo, 0.42),
  patio_coral_pavers: () => blendToken(nocheColors.sepiaRule, nocheColors.sepiaLit, 0.52),
  patio_stucco: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.52),
  home_wood_floor: () => blendToken(nocheColors.sepiaLabel, nocheColors.callHalo, 0.35),
  home_kitchen_tile: () => blendToken(nocheColors.dayLit, nocheColors.sepiaRule, 0.32),
  shop_terrazzo: () => blendToken(nocheColors.dayLit, nocheColors.label, 0.28),
  shop_mint_wall: () => blendToken(nocheColors.right, nocheColors.text, 0.52),
  plaza_stone_pavers: () => blendToken(nocheColors.dayRule, nocheColors.sepiaRule, 0.4),
  park_meadow_grass: () => blendToken(nocheColors.right, nocheColors.sepiaLabel, 0.28),
  sandstone_path: () => blendToken(nocheColors.sepiaLit, nocheColors.sepiaRule, 0.45),
  beach_sand: () => blendToken(nocheColors.sepiaPage, nocheColors.sepiaLit, 0.5),
  coastal_water: () => blendToken(nocheColors.listening, nocheColors.right, 0.32),
  asphalt_street: () => blendToken(nocheColors.lessonGround, nocheColors.lessonLine, 0.42),
};

export function resolveMaterialColor(
  preset: StageMaterialPreset,
  overrides?: ThreeTownStagePaletteOverrides,
): THREE.Color {
  const override = overrides?.[preset];
  if (override) {
    return clampSafeHue(override);
  }
  return MATERIAL_COLOR_TABLE[preset]();
}

export interface StageAtmosphereLighting {
  readonly hemiSky: THREE.Color;
  readonly hemiGround: THREE.Color;
  readonly hemiIntensity: number;
  readonly keyColor: THREE.Color;
  readonly keyIntensity: number;
  readonly keyPosition: StageVec3;
  readonly keyTarget: StageVec3;
  readonly fillColor: THREE.Color;
  readonly fillIntensity: number;
  readonly fillPosition: StageVec3;
  readonly backdropTop: THREE.Color;
  readonly backdropBottom: THREE.Color;
  readonly fogColor: THREE.Color;
  readonly isExterior: boolean;
}

const ATMOSPHERE_EXTERIOR: Readonly<Record<StageAtmospherePreset, boolean>> = {
  old_san_juan_day: true,
  old_san_juan_golden_hour: true,
  coqui_pueblo_golden_hour: true,
  warm_interior_day: false,
  cool_bath_interior: false,
  courtyard_sunlight: true,
  tropical_park_day: true,
  coastal_breeze_day: true,
  commercial_interior_day: false,
};

export function resolveAtmosphereLighting(
  atmosphere: StageAtmospherePreset,
  timeBlock: TownTimeBlock,
): StageAtmosphereLighting {
  const isExterior = ATMOSPHERE_EXTERIOR[atmosphere];

  const baseSky =
    atmosphere === 'old_san_juan_golden_hour' || atmosphere === 'coqui_pueblo_golden_hour'
      ? blendToken(nocheColors.listening, nocheColors.next, 0.24)
      : atmosphere === 'cool_bath_interior'
        ? blendToken(nocheColors.listening, nocheColors.text, 0.42)
        : isExterior
          ? blendToken(nocheColors.listening, nocheColors.bar, 0.22)
          : blendToken(nocheColors.label, nocheColors.sepiaPage, 0.38);

  const baseGround = isExterior
    ? blendToken(nocheColors.sepiaLabel, nocheColors.callHalo, 0.42)
    : blendToken(nocheColors.sepiaLabel, nocheColors.sepiaText, 0.45);

  const baseKey =
    atmosphere === 'old_san_juan_golden_hour' || atmosphere === 'coqui_pueblo_golden_hour'
      ? blendToken(nocheColors.next, nocheColors.dayPage, 0.42)
      : atmosphere === 'cool_bath_interior'
        ? blendToken(nocheColors.text, nocheColors.listening, 0.24)
        : blendToken(nocheColors.sepiaPage, nocheColors.next, 0.22);

  const baseFill = isExterior
    ? blendToken(nocheColors.listening, nocheColors.text, 0.28)
    : blendToken(nocheColors.text, nocheColors.label, 0.3);

  const baseBackdropTop = isExterior
    ? blendToken(nocheColors.bar, nocheColors.listening, 0.42)
    : blendToken(nocheColors.ground, nocheColors.panel, 0.45);

  const baseBackdropBottom = isExterior
    ? blendToken(nocheColors.sepiaLit, nocheColors.listening, 0.28)
    : blendToken(nocheColors.panel, nocheColors.lessonGround, 0.4);

  const nightTint = new THREE.Color(nocheColors.ground);
  const duskTint = blendToken(nocheColors.otherSoft, nocheColors.next, 0.35);
  const dawnTint = blendToken(nocheColors.sepiaLit, nocheColors.listening, 0.3);

  let hemiSky = baseSky;
  let hemiGround = baseGround;
  let hemiIntensity = isExterior ? 0.64 : 1.02;
  let keyColor = baseKey;
  let keyIntensity = isExterior ? 2.75 : 1.92;
  const keyPosition: StageVec3 = isExterior
    ? { x: 10.8, y: 6.8, z: 9.0 }
    : { x: 5.5, y: 8.8, z: 6.5 };
  const keyTarget: StageVec3 = isExterior
    ? { x: 0, y: 0.4, z: 1.0 }
    : { x: 0, y: 0.5, z: 0 };
  let fillColor = baseFill;
  let fillIntensity = isExterior ? 0.28 : 0.46;
  const fillPosition: StageVec3 = isExterior
    ? { x: -6.0, y: 6.5, z: 3.5 }
    : { x: -5.0, y: 5.5, z: 4.5 };
  let backdropTop = baseBackdropTop;
  let backdropBottom = baseBackdropBottom;

  switch (timeBlock) {
    case 'morning':
      hemiSky = blendColors(baseSky, dawnTint, 0.25);
      keyColor = blendColors(baseKey, new THREE.Color(nocheColors.sepiaPage), 0.2);
      break;
    case 'midday':
      hemiIntensity = isExterior ? 0.76 : 1.08;
      keyIntensity = isExterior ? 2.9 : 2.05;
      keyColor = blendColors(baseKey, new THREE.Color(nocheColors.dayPage), 0.28);
      break;
    case 'afternoon':
      keyColor = blendColors(baseKey, new THREE.Color(nocheColors.next), 0.18);
      if (isExterior) {
        backdropBottom = blendColors(baseBackdropBottom, new THREE.Color(nocheColors.sepiaLit), 0.25);
      }
      break;
    case 'evening':
      hemiSky = blendColors(baseSky, duskTint, 0.45);
      keyColor = blendColors(baseKey, new THREE.Color(nocheColors.next), 0.42);
      keyIntensity = isExterior ? 2.05 : 1.6;
      hemiIntensity = isExterior ? 0.54 : 0.82;
      backdropTop = blendColors(baseBackdropTop, nightTint, 0.48);
      backdropBottom = blendColors(baseBackdropBottom, duskTint, 0.45);
      break;
    case 'night':
      hemiSky = blendColors(baseSky, nightTint, 0.68);
      hemiGround = blendColors(baseGround, nightTint, 0.55);
      hemiIntensity = isExterior ? 0.42 : 0.68;
      keyColor = blendColors(new THREE.Color(nocheColors.listening), new THREE.Color(nocheColors.next), 0.25);
      keyIntensity = isExterior ? 1.25 : 1.35;
      fillColor = blendToken(nocheColors.chip, nocheColors.listening, 0.35);
      fillIntensity = 0.35;
      backdropTop = nightTint.clone();
      backdropBottom = new THREE.Color(nocheColors.panel);
      break;
  }

  const fogColor = backdropBottom.clone();

  return {
    hemiSky: clampSafeHue(hemiSky),
    hemiGround: clampSafeHue(hemiGround),
    hemiIntensity,
    keyColor: clampSafeHue(keyColor),
    keyIntensity,
    keyPosition,
    keyTarget,
    fillColor: clampSafeHue(fillColor),
    fillIntensity,
    fillPosition,
    backdropTop: clampSafeHue(backdropTop),
    backdropBottom: clampSafeHue(backdropBottom),
    fogColor: clampSafeHue(fogColor),
    isExterior,
  };
}

export interface StageBeaconColors {
  readonly diamond: THREE.Color;
  readonly diamondEmissive: THREE.Color;
  readonly innerHalo: THREE.Color;
  readonly outerHalo: THREE.Color;
  readonly pulseRing: THREE.Color;
}

export function resolveBeaconColors(): StageBeaconColors {
  return {
    diamond: blendToken(nocheColors.next, nocheColors.dayPage, 0.28),
    diamondEmissive: new THREE.Color(nocheColors.next),
    innerHalo: new THREE.Color(nocheColors.next),
    outerHalo: blendToken(nocheColors.next, nocheColors.sepiaPage, 0.45),
    pulseRing: clampSafeHue(new THREE.Color(nocheColors.listening)),
  };
}

const SKIN_TONES: Readonly<Record<string, () => THREE.Color>> = {
  skin_light: () => blendToken(nocheColors.sepiaPage, nocheColors.sepiaLit, 0.4),
  skin_warm: () => blendToken(nocheColors.sepiaLit, nocheColors.next, 0.22),
  skin_tan: () => blendToken(nocheColors.sepiaRule, nocheColors.next, 0.26),
  skin_brown: () => blendToken(nocheColors.sepiaLabel, nocheColors.next, 0.08),
  skin_caramel: () => blendToken(nocheColors.sepiaLabel, nocheColors.next, 0.28),
  skin_deep: () => blendToken(nocheColors.sepiaText, nocheColors.callHalo, 0.42),
};

export function resolveSkinToneColor(skinToneId: string): THREE.Color {
  const resolver = SKIN_TONES[skinToneId];
  return resolver ? resolver() : blendToken(nocheColors.sepiaRule, nocheColors.next, 0.24);
}

const HAIR_COLORS: Readonly<Record<string, () => THREE.Color>> = {
  hair_black: () => blendToken(nocheColors.onAccent, nocheColors.dayText, 0.35),
  hair_dark_brown: () => blendToken(nocheColors.sepiaText, nocheColors.onAccent, 0.45),
  hair_espresso: () => blendToken(nocheColors.sepiaText, nocheColors.onAccent, 0.45),
  hair_brown: () => blendToken(nocheColors.sepiaLabel, nocheColors.sepiaText, 0.4),
  hair_chestnut: () => blendToken(nocheColors.sepiaLabel, nocheColors.sepiaText, 0.4),
  hair_auburn: () => blendToken(nocheColors.next, nocheColors.sepiaText, 0.52),
  hair_blonde: () => blendToken(nocheColors.next, nocheColors.sepiaPage, 0.42),
  hair_silver: () => blendToken(nocheColors.nightText, nocheColors.label, 0.35),
  hair_gray: () => blendToken(nocheColors.nightText, nocheColors.dayText, 0.3),
};

export function resolveHairColor(hairColorId: string): THREE.Color {
  const resolver = HAIR_COLORS[hairColorId];
  return resolver ? resolver() : blendToken(nocheColors.sepiaText, nocheColors.onAccent, 0.4);
}

const GARMENT_COLORS: Readonly<Record<string, () => THREE.Color>> = {
  // Creator top swatches (matching creator-catalog.ts PRIMARY_COLOR_SWATCHES)
  shirt_teal: () => blendToken(nocheColors.right, nocheColors.listening, 0.38),
  shirt_coral: () => clampSafeHue(new THREE.Color(nocheColors.other)),
  shirt_gold: () => blendToken(nocheColors.sepiaLit, nocheColors.next, 0.32),
  shirt_indigo: () => blendToken(nocheColors.listening, nocheColors.other, 0.25),
  shirt_sage: () => blendToken(nocheColors.right, nocheColors.sepiaLit, 0.42),
  // Additional stage / NPC top colours
  shirt_blue: () => blendToken(nocheColors.listening, nocheColors.bar, 0.4),
  shirt_navy: () => blendToken(nocheColors.chip, nocheColors.ground, 0.35),
  shirt_amber: () => blendToken(nocheColors.next, nocheColors.sepiaLit, 0.25),
  shirt_plum: () => blendToken(nocheColors.other, nocheColors.otherSoft, 0.35),
  shirt_cream: () => blendToken(nocheColors.sepiaPage, nocheColors.dayLit, 0.45),
  shirt_emerald: () => clampSafeHue(new THREE.Color(nocheColors.right)),
  // Creator bottom swatches (matching creator-catalog.ts ACCENT_COLOR_SWATCHES)
  accent_navy: () => clampSafeHue(new THREE.Color(nocheColors.chip)),
  accent_charcoal: () => blendToken(nocheColors.lessonBorder, nocheColors.dayLabel, 0.45),
  accent_khaki: () => clampSafeHue(new THREE.Color(nocheColors.sepiaRule)),
  accent_plum: () => blendToken(nocheColors.otherSoft, nocheColors.other, 0.35),
  accent_olive: () => blendToken(nocheColors.right, nocheColors.sepiaLabel, 0.58),
  // Additional stage / NPC accent colours
  accent_gold: () => clampSafeHue(new THREE.Color(nocheColors.next)),
  accent_sky: () => clampSafeHue(new THREE.Color(nocheColors.listening)),
};

export function resolveGarmentColor(colorId: string): THREE.Color {
  const resolver = GARMENT_COLORS[colorId];
  return resolver ? resolver() : blendToken(nocheColors.bar, nocheColors.listening, 0.35);
}

export function resolveContactShadowColor(): THREE.Color {
  return new THREE.Color(nocheColors.onAccent);
}
