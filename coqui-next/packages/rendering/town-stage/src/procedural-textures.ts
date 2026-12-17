import { nocheColors } from '@coqui/ui';
import * as THREE from 'three';
import { blendToken } from './palette.ts';
import { MOBILE_STAGE_LIMITS, type StageMaterialPreset } from './types.ts';

export interface TextureTracker {
  trackTexture<T extends THREE.Texture>(tex: T): T;
}

export interface ProceduralMaterialMaps {
  readonly map: THREE.CanvasTexture;
  readonly bumpMap?: THREE.CanvasTexture;
  readonly bumpScale?: number;
  readonly useWhiteBaseColor: boolean;
}

export interface SafeCanvas2d {
  readonly canvas: HTMLCanvasElement;
  readonly ctx: CanvasRenderingContext2D;
}

/** Deterministic PRNG for repeatable procedural textures without frame-to-frame flicker. */
export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * Guarded 2D canvas creator capped at `MOBILE_STAGE_LIMITS.maxTextureEdge`.
 * Returns `null` in Node/SSR, jsdom, or minimal test mocks lacking full Canvas2D APIs.
 */
export function createSafeCanvas2d(width: number, height: number): SafeCanvas2d | null {
  if (
    typeof document === 'undefined' ||
    (typeof navigator !== 'undefined' && navigator.userAgent.includes('jsdom'))
  ) {
    return null;
  }
  const w = Math.max(1, Math.min(MOBILE_STAGE_LIMITS.maxTextureEdge, Math.round(width)));
  const h = Math.max(1, Math.min(MOBILE_STAGE_LIMITS.maxTextureEdge, Math.round(height)));
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (
    !ctx ||
    typeof ctx.beginPath !== 'function' ||
    typeof ctx.arc !== 'function' ||
    typeof ctx.strokeRect !== 'function' ||
    typeof ctx.createRadialGradient !== 'function'
  ) {
    return null;
  }
  return { canvas, ctx };
}

function toCanvasTexture(
  tracker: TextureTracker,
  canvas: HTMLCanvasElement,
  options: { readonly repeatX?: number; readonly repeatY?: number; readonly srgb?: boolean },
): THREE.CanvasTexture {
  const tex = new THREE.CanvasTexture(canvas);
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(options.repeatX ?? 1, options.repeatY ?? 1);
  tex.colorSpace = options.srgb !== false ? THREE.SRGBColorSpace : THREE.NoColorSpace;
  tex.anisotropy = 1;
  tex.needsUpdate = true;
  return tracker.trackTexture(tex);
}

function grayStyle(level01: number): string {
  const clamped = Math.max(0, Math.min(1, level01));
  return new THREE.Color().setScalar(clamped).getStyle();
}

function tokenStyle(hexToken: string): string {
  return new THREE.Color(hexToken).getStyle();
}

function fillRoundRect(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number,
): void {
  const r = Math.max(0, Math.min(radius, w * 0.5, h * 0.5));
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();
  ctx.fill();
}

const STUCCO_PRESETS = new Set<StageMaterialPreset>([
  'ochre_stucco',
  'patio_stucco',
  'interior_plaster',
  'bedroom_plaster',
  'white_plaster',
  'pastel_coral_wall',
  'pastel_mint_wall',
  'shop_mint_wall',
]);

const TILE_PRESETS = new Set<StageMaterialPreset>([
  'terracotta_tile',
  'porch_tile',
  'home_kitchen_tile',
  'patio_coral_pavers',
  'sidewalk_stone',
  'plaza_stone_pavers',
  'sandstone_path',
]);

const WOOD_PRESETS = new Set<StageMaterialPreset>([
  'mahogany',
  'mahogany_trim',
  'mahogany_shuttered',
  'cedar_rafters',
  'home_wood_floor',
  'butcher_block',
]);

const ORGANIC_PRESETS = new Set<StageMaterialPreset>([
  'park_meadow_grass',
  'beach_sand',
  'coastal_water',
  'shop_terrazzo',
  'asphalt_street',
]);

function buildStuccoMaps(
  preset: StageMaterialPreset,
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  const bump = createSafeCanvas2d(128, 128);
  if (!diff || !bump) return null;

  const seed = preset === 'ochre_stucco' ? 101 : preset === 'patio_stucco' ? 107 : 113;
  const rng = mulberry32(seed);
  const bumpRng = mulberry32(seed + 17);

  diff.ctx.fillStyle = grayStyle(0.95);
  diff.ctx.fillRect(0, 0, 128, 128);
  bump.ctx.fillStyle = grayStyle(0.5);
  bump.ctx.fillRect(0, 0, 128, 128);

  const highlight = grayStyle(1.0);
  const shadow = grayStyle(0.72);
  for (let i = 0; i < 140; i += 1) {
    const isLight = rng() > 0.48;
    diff.ctx.globalAlpha = isLight ? 0.14 : 0.09;
    diff.ctx.fillStyle = isLight ? highlight : shadow;
    diff.ctx.beginPath();
    diff.ctx.arc(rng() * 128, rng() * 128, 3 + rng() * 8, 0, Math.PI * 2);
    diff.ctx.fill();

    bump.ctx.globalAlpha = 0.22;
    bump.ctx.fillStyle = grayStyle(0.42 + bumpRng() * 0.16);
    bump.ctx.beginPath();
    bump.ctx.arc(bumpRng() * 128, bumpRng() * 128, 3 + bumpRng() * 7, 0, Math.PI * 2);
    bump.ctx.fill();
  }
  diff.ctx.globalAlpha = 1;
  bump.ctx.globalAlpha = 1;

  const repeatX = preset === 'patio_stucco' ? 3 : 2.2;
  const repeatY = 1.5;
  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX, repeatY }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX, repeatY, srgb: false }),
    bumpScale: 0.018,
    useWhiteBaseColor: false,
  };
}

function buildTileGridMaps(
  preset: StageMaterialPreset,
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  const bump = createSafeCanvas2d(128, 128);
  if (!diff || !bump) return null;

  const rng = mulberry32(preset === 'terracotta_tile' ? 606 : preset === 'porch_tile' ? 619 : 909);

  diff.ctx.fillStyle = grayStyle(0.74);
  diff.ctx.fillRect(0, 0, 128, 128);
  bump.ctx.fillStyle = grayStyle(0.28);
  bump.ctx.fillRect(0, 0, 128, 128);

  for (let gx = 0; gx < 4; gx += 1) {
    for (let gy = 0; gy < 4; gy += 1) {
      const x = gx * 32 + 2;
      const y = gy * 32 + 2;
      const size = 28;
      const tone = 0.89 + rng() * 0.1;
      diff.ctx.fillStyle = grayStyle(tone);
      diff.ctx.fillRect(x, y, size, size);

      diff.ctx.globalAlpha = 0.18;
      diff.ctx.fillStyle = grayStyle(1.0);
      diff.ctx.fillRect(x, y, size, 2);
      diff.ctx.fillRect(x, y, 2, size);
      diff.ctx.fillStyle = grayStyle(0.6);
      diff.ctx.fillRect(x, y + size - 2, size, 2);
      diff.ctx.fillRect(x + size - 2, y, 2, size);
      diff.ctx.globalAlpha = 1;

      bump.ctx.fillStyle = grayStyle(0.84 + rng() * 0.08);
      bump.ctx.fillRect(x, y, size, size);
    }
  }

  const repeatX = preset === 'sidewalk_stone' ? 8 : preset === 'porch_tile' ? 3.5 : 4;
  const repeatY = preset === 'sidewalk_stone' ? 1.2 : preset === 'porch_tile' ? 1.5 : 3.5;
  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX, repeatY }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX, repeatY, srgb: false }),
    bumpScale: 0.024,
    useWhiteBaseColor: false,
  };
}

/**
 * Joint layout of Old San Juan adoquines running-bond setts (512px grid):
 * [rowTop, rowHeight, verticalJointXs].
 */
const ADOQUIN_ROWS: ReadonlyArray<readonly [number, number, readonly number[]]> = [
  [8, 54, [59, 121, 179, 241, 318, 390, 452, 504]],
  [62, 42, [20, 61, 94, 166, 222, 276, 334, 374, 465]],
  [104, 53, [54, 113, 176, 225, 273, 340, 386, 452, 511]],
  [157, 53, [8, 76, 154, 222, 270, 329, 398, 456]],
  [210, 53, [23, 102, 174, 225, 276, 330, 395, 477]],
  [263, 48, [39, 90, 146, 194, 238, 292, 335, 384, 439, 485]],
  [311, 51, [27, 79, 129, 190, 237, 308, 356, 410, 472]],
  [362, 52, [21, 81, 134, 192, 251, 312, 377, 424, 471]],
  [414, 55, [16, 77, 133, 198, 250, 298, 370, 432, 481]],
  [469, 51, [41, 109, 156, 203, 245, 309, 377, 449, 497]],
];

function buildAdoquinesMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(512, 512);
  const bump = createSafeCanvas2d(512, 512);
  if (!diff || !bump) return null;

  const rng = mulberry32(707);
  const mortarColor = blendToken(nocheColors.sepiaRule, nocheColors.dayRule, 0.45);
  const settTones = [
    blendToken(nocheColors.bar, nocheColors.lessonBorder, 0.2).getStyle(),
    blendToken(nocheColors.bar, nocheColors.lessonBorder, 0.45).getStyle(),
    blendToken(nocheColors.bar, nocheColors.dayRule, 0.16).getStyle(),
    blendToken(nocheColors.lessonBorder, nocheColors.sepiaRule, 0.18).getStyle(),
    blendToken(nocheColors.bar, nocheColors.text, 0.12).getStyle(),
  ];
  const sandLight = tokenStyle(nocheColors.sepiaLit);
  const sandDark = tokenStyle(nocheColors.sepiaText);
  const crownGlow = tokenStyle(nocheColors.text);
  const arrisShade = tokenStyle(nocheColors.ground);

  diff.ctx.fillStyle = mortarColor.getStyle();
  diff.ctx.fillRect(0, 0, 512, 512);
  bump.ctx.fillStyle = grayStyle(0.24);
  bump.ctx.fillRect(0, 0, 512, 512);

  for (let i = 0; i < 2000; i += 1) {
    const isLight = rng() > 0.5;
    diff.ctx.globalAlpha = isLight ? 0.34 : 0.26;
    diff.ctx.fillStyle = isLight ? sandLight : sandDark;
    diff.ctx.fillRect(rng() * 512, rng() * 512, 2, 2);
  }
  diff.ctx.globalAlpha = 1;

  for (const [top, height, joints] of ADOQUIN_ROWS) {
    for (let j = 0; j < joints.length; j += 1) {
      const x0 = joints[j] ?? 0;
      const nextJoint = joints[j + 1];
      const firstJoint = joints[0] ?? 0;
      const x1 = nextJoint !== undefined ? nextJoint : firstJoint + 512;
      const tone = settTones[Math.floor(rng() * settTones.length)] ?? settTones[0] ?? mortarColor.getStyle();
      const glint = 0.09 + rng() * 0.05;
      for (const shift of [0, -512]) {
        const x = x0 + 3 + shift;
        const y = (top + 3) % 512;
        const w = Math.max(8, x1 - x0 - 6);
        const h = Math.max(8, height - 6);
        diff.ctx.fillStyle = tone;
        fillRoundRect(diff.ctx, x, y, w, h, 7);

        diff.ctx.globalAlpha = glint;
        diff.ctx.fillStyle = crownGlow;
        diff.ctx.fillRect(x + 4, y + 3, Math.max(2, w - 8), 4);

        diff.ctx.globalAlpha = 0.24;
        diff.ctx.fillStyle = arrisShade;
        diff.ctx.fillRect(x + 4, y + h - 6, Math.max(2, w - 8), 4);
        diff.ctx.globalAlpha = 1;

        bump.ctx.fillStyle = grayStyle(0.8);
        fillRoundRect(bump.ctx, x, y, w, h, 7);
      }
    }
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 7, repeatY: 3 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX: 7, repeatY: 3, srgb: false }),
    bumpScale: 0.04,
    useWhiteBaseColor: true,
  };
}

function buildWoodMaps(
  preset: StageMaterialPreset,
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  const bump = createSafeCanvas2d(128, 128);
  if (!diff || !bump) return null;

  const rng = mulberry32(preset === 'butcher_block' ? 505 : preset === 'mahogany_shuttered' ? 311 : 303);
  diff.ctx.fillStyle = grayStyle(0.94);
  diff.ctx.fillRect(0, 0, 128, 128);
  bump.ctx.fillStyle = grayStyle(0.56);
  bump.ctx.fillRect(0, 0, 128, 128);

  if (preset === 'mahogany_shuttered') {
    for (let y = 0; y < 128; y += 8) {
      diff.ctx.fillStyle = grayStyle(0.98);
      diff.ctx.fillRect(0, y, 128, 2);
      diff.ctx.fillStyle = grayStyle(0.88);
      diff.ctx.fillRect(0, y + 2, 128, 4);
      diff.ctx.fillStyle = grayStyle(0.62);
      diff.ctx.fillRect(0, y + 6, 128, 2);

      bump.ctx.fillStyle = grayStyle(0.86);
      bump.ctx.fillRect(0, y, 128, 5);
      bump.ctx.fillStyle = grayStyle(0.24);
      bump.ctx.fillRect(0, y + 5, 128, 3);
    }
  } else if (preset === 'butcher_block') {
    for (let row = 0; row < 16; row += 1) {
      const y = row * 8;
      const offset = (row % 2) * 16;
      for (let x = -16; x < 128; x += 32) {
        diff.ctx.fillStyle = grayStyle(0.86 + rng() * 0.13);
        diff.ctx.fillRect(x + offset + 1, y + 1, 30, 6);
        bump.ctx.fillStyle = grayStyle(0.76 + rng() * 0.1);
        bump.ctx.fillRect(x + offset + 1, y + 1, 30, 6);
      }
      diff.ctx.fillStyle = grayStyle(0.72);
      diff.ctx.fillRect(0, y, 128, 1);
      bump.ctx.fillStyle = grayStyle(0.32);
      bump.ctx.fillRect(0, y, 128, 1);
    }
  } else {
    for (let y = 0; y < 128; y += 2) {
      const isHighlight = rng() > 0.52;
      diff.ctx.globalAlpha = isHighlight ? 0.12 : 0.16;
      diff.ctx.fillStyle = isHighlight ? grayStyle(1.0) : grayStyle(0.58);
      diff.ctx.fillRect(0, y, 128, 1);
      bump.ctx.globalAlpha = 0.2;
      bump.ctx.fillStyle = isHighlight ? grayStyle(0.68) : grayStyle(0.42);
      bump.ctx.fillRect(0, y, 128, 1);
    }
    diff.ctx.globalAlpha = 1;
    bump.ctx.globalAlpha = 1;
    if (preset === 'home_wood_floor') {
      for (let y = 0; y < 128; y += 16) {
        diff.ctx.fillStyle = grayStyle(0.66);
        diff.ctx.fillRect(0, y, 128, 1);
        bump.ctx.fillStyle = grayStyle(0.24);
        bump.ctx.fillRect(0, y, 128, 1);
      }
    }
  }

  const repeatX = preset === 'butcher_block' ? 2 : preset === 'home_wood_floor' ? 3 : 1.5;
  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX, repeatY: 1 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX, repeatY: 1, srgb: false }),
    bumpScale: 0.018,
    useWhiteBaseColor: false,
  };
}

function buildBathMosaicMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(512, 512);
  if (!diff) return null;

  const rng = mulberry32(808);
  const grout = blendToken(nocheColors.sepiaRule, nocheColors.dayRule, 0.45);
  const creams = [
    blendToken(nocheColors.sepiaPage, nocheColors.dayLit, 0.35).getStyle(),
    blendToken(nocheColors.sepiaPage, nocheColors.dayPage, 0.45).getStyle(),
    blendToken(nocheColors.sepiaLit, nocheColors.dayPage, 0.55).getStyle(),
  ];
  const turquoises = [
    blendToken(nocheColors.right, nocheColors.listening, 0.42).getStyle(),
    blendToken(nocheColors.listening, nocheColors.right, 0.52).getStyle(),
  ];
  const aquas = [
    blendToken(nocheColors.listening, nocheColors.dayPage, 0.45).getStyle(),
    blendToken(nocheColors.right, nocheColors.dayPage, 0.58).getStyle(),
  ];
  const pick = (list: readonly string[]): string =>
    list[Math.floor(rng() * list.length)] ?? list[0] ?? grout.getStyle();

  diff.ctx.fillStyle = grout.getStyle();
  diff.ctx.fillRect(0, 0, 512, 512);

  for (let gx = 0; gx < 32; gx += 1) {
    for (let gy = 0; gy < 32; gy += 1) {
      const lx = gx % 16;
      const ly = gy % 16;
      const floret = Math.abs(lx - 8) + Math.abs(ly - 8);
      const corner = Math.min(lx, 16 - lx) + Math.min(ly, 16 - ly);
      let tone = pick(creams);
      if (floret <= 1) tone = pick(turquoises);
      else if (floret === 3 || floret === 4) tone = pick(aquas);
      else if (corner <= 2) tone = pick(turquoises);
      diff.ctx.fillStyle = tone;
      diff.ctx.fillRect(gx * 16 + 1, gy * 16 + 1, 14, 14);
    }
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 6, repeatY: 5.5 }),
    useWhiteBaseColor: true,
  };
}

function buildBathWetWallMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(256, 256);
  const bump = createSafeCanvas2d(256, 256);
  if (!diff || !bump) return null;

  const grout = blendToken(nocheColors.dayRule, nocheColors.dayPage, 0.3);
  const subwayTile = blendToken(nocheColors.dayPage, nocheColors.text, 0.4).getStyle();
  const accentBand = blendToken(nocheColors.listening, nocheColors.right, 0.45).getStyle();

  diff.ctx.fillStyle = grout.getStyle();
  diff.ctx.fillRect(0, 0, 256, 256);
  bump.ctx.fillStyle = grayStyle(0.3);
  bump.ctx.fillRect(0, 0, 256, 256);

  for (let y = 0; y < 256; y += 32) {
    const off = ((y / 32) % 2) * 32;
    for (let x = -32; x < 256; x += 64) {
      diff.ctx.fillStyle = y < 48 ? accentBand : subwayTile;
      diff.ctx.fillRect(x + off + 2, y + 2, 60, 28);
      bump.ctx.fillStyle = grayStyle(0.85);
      bump.ctx.fillRect(x + off + 2, y + 2, 60, 28);
    }
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 3, repeatY: 1.5 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX: 3, repeatY: 1.5, srgb: false }),
    bumpScale: 0.018,
    useWhiteBaseColor: true,
  };
}

function buildAzulejoMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(256, 256);
  const bump = createSafeCanvas2d(256, 256);
  if (!diff || !bump) return null;

  const creamField = blendToken(nocheColors.sepiaPage, nocheColors.dayPage, 0.5).getStyle();
  const grout = blendToken(nocheColors.sepiaRule, nocheColors.dayRule, 0.35).getStyle();
  const cobalt = blendToken(nocheColors.chip, nocheColors.bar, 0.45).getStyle();
  const gold = blendToken(nocheColors.next, nocheColors.sepiaLit, 0.18).getStyle();
  const tileSz = 64;

  diff.ctx.fillStyle = creamField;
  diff.ctx.fillRect(0, 0, 256, 256);
  bump.ctx.fillStyle = grayStyle(0.84);
  bump.ctx.fillRect(0, 0, 256, 256);

  for (let gx = 0; gx < 4; gx += 1) {
    for (let gy = 0; gy < 4; gy += 1) {
      const cx = gx * tileSz + tileSz * 0.5;
      const cy = gy * tileSz + tileSz * 0.5;
      diff.ctx.strokeStyle = grout;
      diff.ctx.lineWidth = 2;
      diff.ctx.strokeRect(gx * tileSz, gy * tileSz, tileSz, tileSz);

      bump.ctx.strokeStyle = grayStyle(0.24);
      bump.ctx.lineWidth = 3;
      bump.ctx.strokeRect(gx * tileSz, gy * tileSz, tileSz, tileSz);

      diff.ctx.fillStyle = cobalt;
      diff.ctx.beginPath();
      diff.ctx.moveTo(cx, cy - 22);
      diff.ctx.lineTo(cx + 22, cy);
      diff.ctx.lineTo(cx, cy + 22);
      diff.ctx.lineTo(cx - 22, cy);
      diff.ctx.closePath();
      diff.ctx.fill();

      diff.ctx.fillStyle = gold;
      diff.ctx.beginPath();
      diff.ctx.arc(cx, cy, 7, 0, Math.PI * 2);
      diff.ctx.fill();

      diff.ctx.fillStyle = creamField;
      diff.ctx.beginPath();
      diff.ctx.arc(cx, cy, 3, 0, Math.PI * 2);
      diff.ctx.fill();
    }
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 3.5, repeatY: 1 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX: 3.5, repeatY: 1, srgb: false }),
    bumpScale: 0.02,
    useWhiteBaseColor: true,
  };
}

function buildRugMaps(
  preset: 'caribbean_rug' | 'bedroom_rug',
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(256, 256);
  if (!diff) return null;

  const isCaribbean = preset === 'caribbean_rug';
  const ground = isCaribbean
    ? blendToken(nocheColors.next, nocheColors.sepiaLabel, 0.48).getStyle()
    : blendToken(nocheColors.bar, nocheColors.chip, 0.45).getStyle();
  const outerBorder = isCaribbean
    ? blendToken(nocheColors.sepiaPage, nocheColors.sepiaLit, 0.35).getStyle()
    : blendToken(nocheColors.sepiaLit, nocheColors.sepiaPage, 0.45).getStyle();
  const innerBorder = isCaribbean
    ? blendToken(nocheColors.chip, nocheColors.bar, 0.2).getStyle()
    : blendToken(nocheColors.next, nocheColors.sepiaRule, 0.28).getStyle();
  const diamondOuter = isCaribbean
    ? blendToken(nocheColors.next, nocheColors.sepiaLit, 0.18).getStyle()
    : blendToken(nocheColors.listening, nocheColors.sepiaLit, 0.45).getStyle();
  const threadHighlight = tokenStyle(nocheColors.text);

  diff.ctx.fillStyle = ground;
  diff.ctx.fillRect(0, 0, 256, 256);

  diff.ctx.strokeStyle = outerBorder;
  diff.ctx.lineWidth = 10;
  diff.ctx.strokeRect(14, 14, 228, 228);

  diff.ctx.strokeStyle = innerBorder;
  diff.ctx.lineWidth = 6;
  diff.ctx.strokeRect(26, 26, 204, 204);

  const drawDiamond = (radius: number, fillStyle: string): void => {
    diff.ctx.fillStyle = fillStyle;
    diff.ctx.beginPath();
    diff.ctx.moveTo(128, 128 - radius);
    diff.ctx.lineTo(128 + radius, 128);
    diff.ctx.lineTo(128, 128 + radius);
    diff.ctx.lineTo(128 - radius, 128);
    diff.ctx.closePath();
    diff.ctx.fill();
  };

  drawDiamond(78, diamondOuter);
  drawDiamond(54, innerBorder);
  drawDiamond(30, outerBorder);

  diff.ctx.globalAlpha = 0.08;
  diff.ctx.fillStyle = threadHighlight;
  for (let y = 0; y < 256; y += 4) {
    diff.ctx.fillRect(0, y, 256, 1);
  }
  diff.ctx.globalAlpha = 1;

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 1, repeatY: 1 }),
    useWhiteBaseColor: true,
  };
}

function buildTerracottaRoofMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  const bump = createSafeCanvas2d(128, 128);
  if (!diff || !bump) return null;

  for (let x = 0; x < 128; x += 16) {
    const dg = diff.ctx.createLinearGradient(x, 0, x + 16, 0);
    dg.addColorStop(0, grayStyle(0.72));
    dg.addColorStop(0.45, grayStyle(1.0));
    dg.addColorStop(1, grayStyle(0.68));
    diff.ctx.fillStyle = dg;
    diff.ctx.fillRect(x, 0, 16, 128);

    const bg = bump.ctx.createLinearGradient(x, 0, x + 16, 0);
    bg.addColorStop(0, grayStyle(0.2));
    bg.addColorStop(0.5, grayStyle(0.92));
    bg.addColorStop(1, grayStyle(0.16));
    bump.ctx.fillStyle = bg;
    bump.ctx.fillRect(x, 0, 16, 128);
  }

  for (let y = 0; y < 128; y += 16) {
    diff.ctx.globalAlpha = 0.3;
    diff.ctx.fillStyle = grayStyle(0.45);
    diff.ctx.fillRect(0, y, 128, 2);
    diff.ctx.globalAlpha = 1;

    bump.ctx.fillStyle = grayStyle(0.14);
    bump.ctx.fillRect(0, y, 128, 2);
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 3, repeatY: 1.5 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX: 3, repeatY: 1.5, srgb: false }),
    bumpScale: 0.042,
    useWhiteBaseColor: false,
  };
}

function buildCurtainMaps(tracker: TextureTracker): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  if (!diff) return null;

  diff.ctx.fillStyle = grayStyle(0.96);
  diff.ctx.fillRect(0, 0, 128, 128);
  for (let x = 0; x < 128; x += 8) {
    diff.ctx.globalAlpha = 0.22;
    diff.ctx.fillStyle = x % 16 === 0 ? grayStyle(0.76) : grayStyle(1.0);
    diff.ctx.fillRect(x, 0, 4, 128);
  }
  diff.ctx.globalAlpha = 1;

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 2, repeatY: 1 }),
    useWhiteBaseColor: false,
  };
}

function buildOrganicMaps(
  preset: StageMaterialPreset,
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  const diff = createSafeCanvas2d(128, 128);
  const bump = createSafeCanvas2d(128, 128);
  if (!diff || !bump) return null;

  const rng = mulberry32(
    preset === 'park_meadow_grass'
      ? 401
      : preset === 'beach_sand'
        ? 409
        : preset === 'coastal_water'
          ? 419
          : preset === 'shop_terrazzo'
            ? 431
            : 439,
  );
  diff.ctx.fillStyle = grayStyle(0.95);
  diff.ctx.fillRect(0, 0, 128, 128);
  bump.ctx.fillStyle = grayStyle(0.5);
  bump.ctx.fillRect(0, 0, 128, 128);

  if (preset === 'coastal_water') {
    for (let y = 0; y < 128; y += 8) {
      const waveX = rng() * 32;
      diff.ctx.globalAlpha = 0.14;
      diff.ctx.fillStyle = grayStyle(1.0);
      fillRoundRect(diff.ctx, waveX, y, 60, 2, 1);
      fillRoundRect(diff.ctx, (waveX + 70) % 128, y + 3, 45, 2, 1);
    }
    diff.ctx.globalAlpha = 1;
  } else {
    const count = preset === 'shop_terrazzo' ? 140 : 180;
    for (let i = 0; i < count; i += 1) {
      const isLight = rng() > 0.45;
      diff.ctx.globalAlpha = preset === 'shop_terrazzo' ? 0.24 : 0.14;
      diff.ctx.fillStyle = isLight ? grayStyle(1.0) : grayStyle(0.68);
      const r = preset === 'shop_terrazzo' ? 1.2 + rng() * 2.2 : 1 + rng() * 2;
      diff.ctx.beginPath();
      diff.ctx.arc(rng() * 128, rng() * 128, r, 0, Math.PI * 2);
      diff.ctx.fill();

      bump.ctx.globalAlpha = 0.2;
      bump.ctx.fillStyle = grayStyle(0.4 + rng() * 0.2);
      bump.ctx.beginPath();
      bump.ctx.arc(rng() * 128, rng() * 128, r, 0, Math.PI * 2);
      bump.ctx.fill();
    }
    diff.ctx.globalAlpha = 1;
    bump.ctx.globalAlpha = 1;
  }

  return {
    map: toCanvasTexture(tracker, diff.canvas, { repeatX: 3, repeatY: 3 }),
    bumpMap: toCanvasTexture(tracker, bump.canvas, { repeatX: 3, repeatY: 3, srgb: false }),
    bumpScale: 0.014,
    useWhiteBaseColor: false,
  };
}

/**
 * Create procedural diffuse + bump maps for architectural and prop material presets.
 * Returns `null` in non-browser/jsdom/minimal canvas environments or for flat trims/glass.
 */
export function createProceduralMaterialMaps(
  preset: StageMaterialPreset,
  tracker: TextureTracker,
): ProceduralMaterialMaps | null {
  if (STUCCO_PRESETS.has(preset)) {
    return buildStuccoMaps(preset, tracker);
  }
  if (TILE_PRESETS.has(preset)) {
    return buildTileGridMaps(preset, tracker);
  }
  if (preset === 'adoquines_street') {
    return buildAdoquinesMaps(tracker);
  }
  if (WOOD_PRESETS.has(preset)) {
    return buildWoodMaps(preset, tracker);
  }
  if (preset === 'bath_mosaic_floor') {
    return buildBathMosaicMaps(tracker);
  }
  if (preset === 'bath_wet_wall') {
    return buildBathWetWallMaps(tracker);
  }
  if (preset === 'azulejo_backsplash') {
    return buildAzulejoMaps(tracker);
  }
  if (preset === 'caribbean_rug' || preset === 'bedroom_rug') {
    return buildRugMaps(preset, tracker);
  }
  if (preset === 'terracotta_roof') {
    return buildTerracottaRoofMaps(tracker);
  }
  if (preset === 'linen_curtain' || preset === 'sheer_curtain') {
    return buildCurtainMaps(tracker);
  }
  if (ORGANIC_PRESETS.has(preset)) {
    return buildOrganicMaps(preset, tracker);
  }
  return null;
}
