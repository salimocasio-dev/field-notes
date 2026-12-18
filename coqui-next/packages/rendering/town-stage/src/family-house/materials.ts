import * as THREE from 'three';
import {
  createContactShadowMaterial,
  createFloorWallAoMaterial,
  createSunPatchMaterial,
  type DisposableRegistry,
} from '../materials.ts';
import { clampSafeHue, resolveMaterialColor } from '../palette.ts';
import { createSafeCanvas2d, mulberry32 } from '../procedural-textures.ts';
import type { StageMaterialPreset, ThreeTownStagePaletteOverrides } from '../types.ts';
import {
  srgbTone,
  toCanvasTexture as toTexture,
} from './artwork-materials.ts';
import {
  getPbrSetEntry,
  getPbrVariant,
  type PbrTextureKey,
} from './pbr-loader.ts';

export {
  createCaribbeanSkyDomeMaterial,
  createFeatheredRadialCanvas,
  createFramedArtMaterial,
  createSignPlaqueMaterial,
  createThresholdMatMaterial,
  srgbTone,
  type FramedArtTheme,
} from './artwork-materials.ts';

const DIFFUSE_MEAN_LINEAR: Readonly<Record<PbrTextureKey, readonly [number, number, number]>> = {
  stucco: [0.5655, 0.5605, 0.5338],
  roof_terracotta: [0.4336, 0.2807, 0.1611],
  wood_dark: [0.1885, 0.0691, 0.0192],
  cobblestone: [0.2829, 0.2746, 0.2575],
  floor_terracotta: [0.4435, 0.2231, 0.0948],
  patio_stone: [0.3456, 0.2832, 0.209],
};

/** Computes the linear multiply tint so a PBR diffuse map matches the target sRGB albedo. */
export function albedoTone(
  key: PbrTextureKey,
  r255: number,
  g255: number,
  b255: number,
): THREE.Color {
  const mean = DIFFUSE_MEAN_LINEAR[key];
  const tone = srgbTone(r255, g255, b255);
  tone.r /= mean[0];
  tone.g /= mean[1];
  tone.b /= mean[2];
  return tone;
}

/** Plain multiply tint with linear exposure lift. */
export function tintTone(
  r255: number,
  g255: number,
  b255: number,
  exposure: number,
): THREE.Color {
  return srgbTone(r255, g255, b255).multiplyScalar(exposure);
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



export interface PbrMaterialOptions {
  readonly texturesBaseUrl?: string | null | undefined;
  readonly overrides?: ThreeTownStagePaletteOverrides | undefined;
  readonly anisotropy?: number | undefined;
}

interface PbrSurfaceSpec {
  readonly key: PbrTextureKey;
  readonly repeatX: number;
  readonly repeatY: number;
  readonly rotation?: number;
  readonly tone: THREE.Color;
  readonly normalScale: number;
  readonly roughness: number;
  readonly metalness: number;
  readonly diffuse?: boolean;
  readonly map?: THREE.Texture;
}

function createPbrSurface(
  reg: DisposableRegistry,
  opts: PbrMaterialOptions,
  spec: PbrSurfaceSpec,
  fallback: () => THREE.MeshStandardMaterialParameters,
): THREE.MeshStandardMaterial {
  const anisotropy = Math.max(1, Math.min(4, opts.anisotropy ?? 1));
  const entry = getPbrSetEntry(spec.key, opts.texturesBaseUrl, anisotropy);
  const material = reg.trackMaterial(new THREE.MeshStandardMaterial());

  const applyPbr = (): void => {
    const maps = getPbrVariant(
      spec.key,
      opts.texturesBaseUrl,
      spec.repeatX,
      spec.repeatY,
      spec.rotation ?? 0,
      anisotropy,
    );
    if (!maps) return;
    material.map = spec.diffuse === false ? (spec.map ?? null) : maps.map;
    material.normalMap = maps.normalMap;
    material.roughnessMap = maps.roughnessMap;
    material.bumpMap = null;
    material.color.copy(spec.tone);
    material.normalScale.set(spec.normalScale, spec.normalScale);
    material.roughness = spec.roughness;
    material.metalness = spec.metalness;
    material.needsUpdate = true;
  };

  if (entry?.ready) {
    applyPbr();
    return material;
  }

  material.setValues(fallback());
  if (entry) {
    let alive = true;
    material.addEventListener('dispose', () => {
      alive = false;
    });
    void entry.done.then((ok) => {
      if (ok && alive) applyPbr();
    });
  }
  return material;
}

function createSpeckleCanvas(
  seed: number,
  baseTone: THREE.Color,
  isHeight: boolean,
): HTMLCanvasElement | null {
  const safe = createSafeCanvas2d(256, 256);
  if (!safe) return null;
  const { canvas, ctx } = safe;
  const rng = mulberry32(seed);
  ctx.fillStyle = baseTone.getStyle();
  ctx.fillRect(0, 0, 256, 256);
  const lightTone = srgbTone(255, 240, 220);
  const darkTone = srgbTone(96, 60, 32);
  for (let i = 0; i < 420; i += 1) {
    if (isHeight) {
      const g = Math.floor(110 + rng() * 38);
      ctx.fillStyle = srgbTone(g, g, g).getStyle();
      ctx.globalAlpha = 0.22;
    } else {
      const light = rng() > 0.5;
      ctx.fillStyle = (light ? lightTone : darkTone).getStyle();
      ctx.globalAlpha = light ? 0.14 : 0.1;
    }
    ctx.beginPath();
    ctx.arc(rng() * 256, rng() * 256, 5 + rng() * 16, 0, Math.PI * 2);
    ctx.fill();
  }
  ctx.globalAlpha = 1;
  return canvas;
}

export function createStuccoMaterial(
  reg: DisposableRegistry,
  tone: THREE.Color,
  repeatX = 2.5,
  repeatY = 1.5,
  opts: PbrMaterialOptions = {},
  presetForPbrColor?: StageMaterialPreset,
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  const mean = DIFFUSE_MEAN_LINEAR.stucco;
  const pbrTone = tone.clone();
  pbrTone.r /= mean[0];
  pbrTone.g /= mean[1];
  pbrTone.b /= mean[2];

  return createPbrSurface(
    reg,
    opts,
    {
      key: 'stucco',
      repeatX,
      repeatY,
      tone: pbrTone,
      normalScale: 0.65,
      roughness: 0.92,
      metalness: 0,
    },
    () => {
      // Neutral off-white speckle map multiplied by `tone` preserves exact material.color for tests.
      const neutralBase = srgbTone(248, 246, 242);
      const diffuseCanvas = createSpeckleCanvas(101, neutralBase, false);
      const bumpCanvas = createSpeckleCanvas(102, srgbTone(128, 128, 128), true);
      const fallbackColor = presetForPbrColor
        ? resolveMaterialColor(presetForPbrColor, opts.overrides)
        : tone;
      return {
        color: fallbackColor,
        ...(diffuseCanvas
          ? { map: toTexture(reg, diffuseCanvas, { repeatX, repeatY, anisotropy }) }
          : {}),
        ...(bumpCanvas
          ? {
              bumpMap: toTexture(reg, bumpCanvas, {
                repeatX,
                repeatY,
                srgb: false,
                anisotropy,
              }),
              bumpScale: 0.02,
            }
          : {}),
        roughness: 0.87,
        metalness: 0.02,
      };
    },
  );
}

export function createRoofTileMaterial(
  reg: DisposableRegistry,
  repeatX = 1,
  repeatY = 1,
  opts: PbrMaterialOptions = {},
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  return createPbrSurface(
    reg,
    opts,
    {
      key: 'roof_terracotta',
      repeatX,
      repeatY,
      tone: tintTone(232, 140, 96, 1.35),
      normalScale: 0.85,
      roughness: 0.82,
      metalness: 0,
    },
    () => {
      const diff = createSafeCanvas2d(256, 256);
      const bump = createSafeCanvas2d(256, 256);
      if (diff && bump) {
        const ridgeLow = srgbTone(148, 66, 36).getStyle();
        const ridgeHigh = srgbTone(205, 98, 62).getStyle();
        const ridgeShadow = srgbTone(40, 18, 10).getStyle();
        const bDark = srgbTone(48, 48, 48).getStyle();
        const bLight = srgbTone(234, 234, 234).getStyle();
        const bShadow = srgbTone(37, 37, 37).getStyle();
        for (let x = 0; x < 256; x += 32) {
          const g = diff.ctx.createLinearGradient(x, 0, x + 32, 0);
          g.addColorStop(0, ridgeLow);
          g.addColorStop(0.45, ridgeHigh);
          g.addColorStop(1, ridgeLow);
          diff.ctx.fillStyle = g;
          diff.ctx.fillRect(x, 0, 32, 256);

          const bg = bump.ctx.createLinearGradient(x, 0, x + 32, 0);
          bg.addColorStop(0, bDark);
          bg.addColorStop(0.5, bLight);
          bg.addColorStop(1, bShadow);
          bump.ctx.fillStyle = bg;
          bump.ctx.fillRect(x, 0, 32, 256);
        }
        diff.ctx.fillStyle = ridgeShadow;
        diff.ctx.globalAlpha = 0.34;
        bump.ctx.fillStyle = srgbTone(29, 29, 29).getStyle();
        for (let y = 0; y < 256; y += 32) {
          diff.ctx.fillRect(0, y, 256, 4);
          bump.ctx.fillRect(0, y, 256, 4);
        }
        diff.ctx.globalAlpha = 1;
        return {
          map: toTexture(reg, diff.canvas, { repeatX: 3, repeatY: 1.5, anisotropy }),
          bumpMap: toTexture(reg, bump.canvas, {
            repeatX: 3,
            repeatY: 1.5,
            srgb: false,
            anisotropy,
          }),
          bumpScale: 0.06,
          roughness: 0.78,
        };
      }
      return {
        color: resolveMaterialColor('terracotta_roof', opts.overrides),
        roughness: 0.78,
      };
    },
  );
}

export function createWoodMaterial(
  reg: DisposableRegistry,
  tone: THREE.Color,
  repeatX = 4 / 7,
  repeatY = 1,
  rotation = 0,
  opts: PbrMaterialOptions = {},
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  const mean = DIFFUSE_MEAN_LINEAR.wood_dark;
  const pbrTone = tone.clone();
  pbrTone.r /= mean[0];
  pbrTone.g /= mean[1];
  pbrTone.b /= mean[2];

  return createPbrSurface(
    reg,
    opts,
    {
      key: 'wood_dark',
      repeatX,
      repeatY,
      rotation,
      tone: pbrTone,
      normalScale: 0.75,
      roughness: 0.74,
      metalness: 0.02,
    },
    () => {
      const safe = createSafeCanvas2d(256, 256);
      if (safe) {
        const rng = mulberry32(303);
        safe.ctx.fillStyle = tone.getStyle();
        safe.ctx.fillRect(0, 0, 256, 256);
        const darkGrain = srgbTone(48, 22, 10).getStyle();
        const lightGrain = srgbTone(176, 108, 66).getStyle();
        for (let y = 0; y < 256; y += 3) {
          const isDark = rng() > 0.5;
          safe.ctx.fillStyle = isDark ? darkGrain : lightGrain;
          safe.ctx.globalAlpha = isDark ? 0.3 : 0.2;
          safe.ctx.fillRect(0, y, 256, 2);
        }
        safe.ctx.globalAlpha = 1;
        return {
          map: toTexture(reg, safe.canvas, { anisotropy }),
          roughness: 0.58,
          metalness: 0.04,
        };
      }
      return {
        color: tone,
        roughness: 0.58,
        metalness: 0.04,
      };
    },
  );
}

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

export function createCobbleMaterial(
  reg: DisposableRegistry,
  repeatX = 12,
  repeatY = 4,
  opts: PbrMaterialOptions = {},
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  const diff = createSafeCanvas2d(512, 512);
  const relief = createSafeCanvas2d(512, 512);
  let settTex: THREE.CanvasTexture | undefined;
  let reliefTex: THREE.CanvasTexture | undefined;

  if (diff && relief) {
    const rng = mulberry32(707);
    const tones = [
      srgbTone(87, 97, 112).getStyle(),
      srgbTone(93, 103, 119).getStyle(),
      srgbTone(98, 108, 124).getStyle(),
      srgbTone(102, 113, 129).getStyle(),
      srgbTone(108, 119, 136).getStyle(),
    ];
    diff.ctx.fillStyle = srgbTone(139, 131, 120).getStyle();
    diff.ctx.fillRect(0, 0, 512, 512);
    relief.ctx.fillStyle = srgbTone(58, 58, 58).getStyle();
    relief.ctx.fillRect(0, 0, 512, 512);
    const mortarLight = srgbTone(178, 166, 148).getStyle();
    const mortarDark = srgbTone(70, 62, 54).getStyle();
    for (let i = 0; i < 2400; i += 1) {
      const isLight = rng() > 0.5;
      diff.ctx.fillStyle = isLight ? mortarLight : mortarDark;
      diff.ctx.globalAlpha = isLight ? 0.35 : 0.3;
      diff.ctx.fillRect(rng() * 512, rng() * 512, 2, 2);
    }
    diff.ctx.globalAlpha = 1;
    const crownTone = srgbTone(190, 206, 228).getStyle();
    const arrisTone = srgbTone(14, 18, 28).getStyle();
    const reliefStone = srgbTone(200, 200, 200).getStyle();
    for (const [top, height, joints] of ADOQUIN_ROWS) {
      for (let j = 0; j < joints.length; j += 1) {
        const x0 = joints[j] ?? 0;
        const x1 = j + 1 < joints.length ? (joints[j + 1] ?? 512) : (joints[0] ?? 0) + 512;
        const tone = tones[Math.floor(rng() * tones.length)] ?? tones[0] ?? '';
        const glint = 0.09 + rng() * 0.04;
        for (const shift of [0, -512]) {
          const x = x0 + 3 + shift;
          const y = (top + 3) % 512;
          const w = x1 - x0 - 6;
          const h = height - 6;
          diff.ctx.fillStyle = tone;
          diff.ctx.globalAlpha = 1;
          fillRoundRect(diff.ctx, x, y, w, h, 7);
          diff.ctx.fillStyle = crownTone;
          diff.ctx.globalAlpha = glint;
          diff.ctx.fillRect(x + 4, y + 3, w - 8, 4);
          diff.ctx.fillStyle = arrisTone;
          diff.ctx.globalAlpha = 0.24;
          diff.ctx.fillRect(x + 4, y + h - 6, w - 8, 4);
          relief.ctx.fillStyle = reliefStone;
          fillRoundRect(relief.ctx, x, y, w, h, 7);
        }
      }
    }
    diff.ctx.globalAlpha = 1;
    settTex = toTexture(reg, diff.canvas, { repeatX, repeatY, anisotropy });
    reliefTex = toTexture(reg, relief.canvas, { repeatX, repeatY, srgb: false, anisotropy });
  }

  return createPbrSurface(
    reg,
    opts,
    {
      key: 'cobblestone',
      repeatX,
      repeatY,
      tone: srgbTone(255, 255, 255),
      normalScale: 0.72,
      roughness: 1,
      metalness: 0.04,
      diffuse: false,
      ...(settTex ? { map: settTex } : {}),
    },
    () => ({
      color: settTex ? srgbTone(255, 255, 255) : resolveMaterialColor('adoquines_street', opts.overrides),
      ...(settTex ? { map: settTex } : {}),
      ...(reliefTex ? { bumpMap: reliefTex, bumpScale: 0.045 } : {}),
      roughness: 0.58,
      metalness: 0.04,
    }),
  );
}

function createTileGridCanvas(
  seed: number,
  grout: THREE.Color,
  tiles: readonly THREE.Color[],
): HTMLCanvasElement | null {
  const safe = createSafeCanvas2d(256, 256);
  if (!safe) return null;
  const rng = mulberry32(seed);
  safe.ctx.fillStyle = grout.getStyle();
  safe.ctx.fillRect(0, 0, 256, 256);
  for (let gx = 0; gx < 4; gx += 1) {
    for (let gy = 0; gy < 4; gy += 1) {
      const tile = tiles[Math.floor(rng() * tiles.length)] ?? tiles[0] ?? grout;
      safe.ctx.fillStyle = tile.getStyle();
      safe.ctx.fillRect(gx * 64 + 3, gy * 64 + 3, 58, 58);
    }
  }
  return safe.canvas;
}

export function createTerracottaFloorMaterial(
  reg: DisposableRegistry,
  repeatX = 3,
  repeatY = 2.6,
  opts: PbrMaterialOptions = {},
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  return createPbrSurface(
    reg,
    opts,
    {
      key: 'floor_terracotta',
      repeatX,
      repeatY,
      tone: tintTone(232, 184, 138, 1.4),
      normalScale: 0.65,
      roughness: 0.72,
      metalness: 0,
    },
    () => {
      const grid = createTileGridCanvas(606, srgbTone(217, 181, 140), [
        srgbTone(214, 140, 92),
        srgbTone(223, 157, 111),
        srgbTone(201, 126, 80),
      ]);
      return {
        color: grid ? srgbTone(255, 255, 255) : resolveMaterialColor('terracotta_tile', opts.overrides),
        ...(grid
          ? { map: toTexture(reg, grid, { repeatX: 3.5, repeatY: 3, anisotropy }) }
          : {}),
        roughness: 0.62,
      };
    },
  );
}

export function createPatioFloorMaterial(
  reg: DisposableRegistry,
  repeatX = 3,
  repeatY = 2.5,
  tone = tintTone(239, 225, 200, 1.6),
  opts: PbrMaterialOptions = {},
): THREE.MeshStandardMaterial {
  const anisotropy = opts.anisotropy ?? 1;
  return createPbrSurface(
    reg,
    opts,
    {
      key: 'patio_stone',
      repeatX,
      repeatY,
      tone,
      normalScale: 0.6,
      roughness: 0.78,
      metalness: 0,
    },
    () => {
      const grid = createTileGridCanvas(909, srgbTone(168, 144, 111), [
        srgbTone(201, 184, 159),
        srgbTone(194, 177, 152),
        srgbTone(182, 165, 141),
      ]);
      return {
        color: grid ? srgbTone(255, 255, 255) : resolveMaterialColor('patio_coral_pavers', opts.overrides),
        ...(grid
          ? { map: toTexture(reg, grid, { repeatX: 4, repeatY: 3, anisotropy }) }
          : {}),
        roughness: 0.78,
      };
    },
  );
}



function createSunbeamMaterial(reg: DisposableRegistry): THREE.MeshBasicMaterial {
  const w = 32;
  const h = 64;
  const data = new Uint8Array(w * h * 4);
  const beamTone = srgbTone(255, 192, 82);
  const r = Math.round(beamTone.r * 255);
  const g = Math.round(beamTone.g * 255);
  const b = Math.round(beamTone.b * 255);

  for (let row = 0; row < h; row += 1) {
    const v = row / (h - 1);
    const vFade = v < 0.35 ? 0.28 + (v / 0.35) * 0.62 : 0.9 - ((v - 0.35) / 0.65) * 0.6;
    for (let col = 0; col < w; col += 1) {
      const u = col / (w - 1);
      const uFade = u < 0.2 ? u / 0.2 : u > 0.8 ? (1 - u) / 0.2 : 1;
      const alpha = Math.max(0, Math.min(1, vFade * uFade));
      const idx = (row * w + col) * 4;
      data[idx] = r;
      data[idx + 1] = g;
      data[idx + 2] = b;
      data[idx + 3] = Math.round(alpha * 255);
    }
  }
  const tex = new THREE.DataTexture(data, w, h, THREE.RGBAFormat);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.magFilter = THREE.LinearFilter;
  tex.minFilter = THREE.LinearFilter;
  tex.needsUpdate = true;
  reg.trackTexture(tex);

  return reg.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      opacity: 0.48,
      depthWrite: false,
      toneMapped: false,
      side: THREE.DoubleSide,
      fog: false,
    }),
  );
}

export interface FamilyHouseMaterials {
  readonly ochreStucco: THREE.MeshStandardMaterial;
  readonly patioStucco: THREE.MeshStandardMaterial;
  readonly whitePlaster: THREE.MeshStandardMaterial;
  readonly porchTile: THREE.MeshStandardMaterial;
  readonly sidewalkStone: THREE.MeshStandardMaterial;
  readonly interiorPlaster: THREE.MeshStandardMaterial;
  readonly bedroomPlaster: THREE.MeshStandardMaterial;
  readonly navyZocalo: THREE.MeshStandardMaterial;
  readonly creamTrim: THREE.MeshStandardMaterial;
  readonly mahogany: THREE.MeshStandardMaterial;
  readonly mahoganyTrim: THREE.MeshStandardMaterial;
  readonly mahoganyShuttered: THREE.MeshStandardMaterial;
  readonly cedarRafters: THREE.MeshStandardMaterial;
  readonly brass: THREE.MeshStandardMaterial;
  readonly wroughtIron: THREE.MeshStandardMaterial;
  readonly warmAmberGlass: THREE.MeshStandardMaterial;
  readonly linenCurtain: THREE.MeshStandardMaterial;
  readonly sheerCurtain: THREE.MeshStandardMaterial;
  readonly sunbeamMat: THREE.MeshBasicMaterial;
  readonly sunPatch: THREE.MeshBasicMaterial;
  readonly terracottaRoof: THREE.MeshStandardMaterial;
  readonly terracottaTile: THREE.MeshStandardMaterial;
  readonly adoquinesStreet: THREE.MeshStandardMaterial;
  readonly azulejoBacksplash: THREE.MeshStandardMaterial;
  readonly butcherBlock: THREE.MeshStandardMaterial;
  readonly quartzCounter: THREE.MeshStandardMaterial;
  readonly caribbeanRug: THREE.MeshStandardMaterial;
  readonly bedroomRug: THREE.MeshStandardMaterial;
  readonly bathMosaicFloor: THREE.MeshStandardMaterial;
  readonly bathWetWall: THREE.MeshStandardMaterial;
  readonly bathTealStripe: THREE.MeshStandardMaterial;
  readonly patioCoralPavers: THREE.MeshStandardMaterial;
  readonly showerGlass: THREE.MeshPhysicalMaterial;
  readonly plinthStone: THREE.MeshStandardMaterial;
  readonly windowGlow: THREE.MeshStandardMaterial;
  readonly pastelCoralWall: THREE.MeshStandardMaterial;
  readonly pastelMintWall: THREE.MeshStandardMaterial;
  readonly pastelYellow: THREE.MeshStandardMaterial;
  readonly foliageGreen: THREE.MeshStandardMaterial;
  readonly terracottaPot: THREE.MeshStandardMaterial;
  readonly soilDark: THREE.MeshStandardMaterial;
  readonly contactShadow: THREE.MeshBasicMaterial;
  readonly floorWallAo: THREE.MeshBasicMaterial;
  readonly doorFieldWood: THREE.MeshStandardMaterial;
  readonly doorFrameWood: THREE.MeshStandardMaterial;
}

export function createFamilyHouseMaterials(
  reg: DisposableRegistry,
  opts: PbrMaterialOptions = {},
): FamilyHouseMaterials {
  const anisotropy = opts.anisotropy ?? 1;
  const ochreStucco = createStuccoMaterial(
    reg,
    srgbTone(226, 180, 88),
    2.5,
    1.5,
    opts,
    'ochre_stucco',
  );
  const patioStucco = createStuccoMaterial(reg, srgbTone(220, 164, 90), 3, 1.5, opts, 'patio_stucco');
  const interiorPlaster = createStuccoMaterial(reg, srgbTone(242, 232, 213), 2, 1, opts);
  const bedroomPlaster = createStuccoMaterial(reg, srgbTone(231, 220, 200), 2, 1, opts);
  const whitePlaster = createStuccoMaterial(reg, srgbTone(247, 242, 232), 1, 1, opts);
  const pastelCoralWall = createStuccoMaterial(reg, srgbTone(214, 134, 96), 2, 2, opts);
  const pastelMintWall = createStuccoMaterial(reg, srgbTone(110, 181, 168), 2, 2, opts);
  const pastelYellow = createStuccoMaterial(reg, srgbTone(238, 212, 126), 2, 2, opts);

  const navyZocalo = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: resolveMaterialColor('navy_zocalo', opts.overrides),
      roughness: 0.78,
    }),
  );
  const creamTrim = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: opts.overrides?.cream_trim ? clampSafeHue(opts.overrides.cream_trim) : srgbTone(245, 235, 214),
      roughness: 0.6,
    }),
  );

  const mahogany = createWoodMaterial(reg, srgbTone(125, 78, 52), 4 / 7, 1, 0, opts);
  const mahoganyTrim = createWoodMaterial(reg, srgbTone(90, 53, 32), 2, 1, 0, opts);
  const mahoganyShuttered = createWoodMaterial(reg, srgbTone(107, 65, 42), 1, 1, Math.PI / 2, opts);
  const cedarRafters = createWoodMaterial(reg, srgbTone(107, 65, 42), 2 / 7, 1, 0, opts);
  const doorFieldWood = createWoodMaterial(reg, srgbTone(92, 55, 35), 1 / 7, 0.5, 0, opts);
  const doorFrameWood = createWoodMaterial(reg, srgbTone(114, 71, 48), 1 / 7, 0.5, 0, opts);

  const brass = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(216, 173, 77),
      roughness: 0.28,
      metalness: 0.85,
    }),
  );

  const terracottaRoof = createRoofTileMaterial(reg, 1, 1, opts);

  const azulejo = createSafeCanvas2d(256, 256);
  const azulejoBump = createSafeCanvas2d(256, 256);
  let azuMap: THREE.Texture | undefined;
  let azuBumpMap: THREE.Texture | undefined;
  if (azulejo && azulejoBump) {
    azulejo.ctx.fillStyle = srgbTone(246, 239, 225).getStyle();
    azulejo.ctx.fillRect(0, 0, 256, 256);
    azulejoBump.ctx.fillStyle = srgbTone(212, 212, 212).getStyle();
    azulejoBump.ctx.fillRect(0, 0, 256, 256);
    const tileSz = 64;
    const groutStyle = srgbTone(211, 201, 184).getStyle();
    const bumpGroutStyle = srgbTone(56, 56, 56).getStyle();
    const cobaltStyle = srgbTone(31, 83, 150).getStyle();
    const goldStyle = srgbTone(224, 162, 59).getStyle();
    const creamCenterStyle = srgbTone(246, 239, 225).getStyle();
    for (let gx = 0; gx < 4; gx += 1) {
      for (let gy = 0; gy < 4; gy += 1) {
        const cx = gx * tileSz + tileSz * 0.5;
        const cy = gy * tileSz + tileSz * 0.5;
        azulejo.ctx.strokeStyle = groutStyle;
        azulejo.ctx.lineWidth = 2;
        azulejo.ctx.strokeRect(gx * tileSz, gy * tileSz, tileSz, tileSz);
        azulejoBump.ctx.strokeStyle = bumpGroutStyle;
        azulejoBump.ctx.lineWidth = 3;
        azulejoBump.ctx.strokeRect(gx * tileSz, gy * tileSz, tileSz, tileSz);
        azulejo.ctx.fillStyle = cobaltStyle;
        azulejo.ctx.beginPath();
        azulejo.ctx.moveTo(cx, cy - 22);
        azulejo.ctx.lineTo(cx + 22, cy);
        azulejo.ctx.lineTo(cx, cy + 22);
        azulejo.ctx.lineTo(cx - 22, cy);
        azulejo.ctx.closePath();
        azulejo.ctx.fill();
        azulejo.ctx.fillStyle = goldStyle;
        azulejo.ctx.beginPath();
        azulejo.ctx.arc(cx, cy, 7, 0, Math.PI * 2);
        azulejo.ctx.fill();
        azulejo.ctx.fillStyle = creamCenterStyle;
        azulejo.ctx.beginPath();
        azulejo.ctx.arc(cx, cy, 3, 0, Math.PI * 2);
        azulejo.ctx.fill();
      }
    }
    azuMap = toTexture(reg, azulejo.canvas, { repeatX: 3.5, repeatY: 1, anisotropy });
    azuBumpMap = toTexture(reg, azulejoBump.canvas, {
      repeatX: 3.5,
      repeatY: 1,
      srgb: false,
      anisotropy,
    });
  }
  const azulejoBacksplash = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: azuMap ? srgbTone(255, 255, 255) : resolveMaterialColor('azulejo_backsplash', opts.overrides),
      ...(azuMap ? { map: azuMap } : {}),
      ...(azuBumpMap ? { bumpMap: azuBumpMap, bumpScale: 0.02 } : {}),
      roughness: 0.22,
      metalness: 0.05,
    }),
  );

  const bb = createSafeCanvas2d(256, 256);
  let bbMap: THREE.Texture | undefined;
  if (bb) {
    const rng5 = mulberry32(505);
    const toneA = srgbTone(179, 122, 69).getStyle();
    const toneB = srgbTone(207, 154, 100).getStyle();
    bb.ctx.fillStyle = srgbTone(196, 141, 87).getStyle();
    bb.ctx.fillRect(0, 0, 256, 256);
    for (let y = 0; y < 256; y += 16) {
      bb.ctx.fillStyle = rng5() > 0.5 ? toneA : toneB;
      bb.ctx.fillRect(0, y, 256, 14);
    }
    bbMap = toTexture(reg, bb.canvas, { repeatX: 2, repeatY: 1, anisotropy });
  }
  const butcherBlock = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: bbMap ? srgbTone(255, 255, 255) : srgbTone(196, 141, 87),
      ...(bbMap ? { map: bbMap } : {}),
      roughness: 0.52,
    }),
  );
  const quartzCounter = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(239, 232, 218),
      roughness: 0.28,
      metalness: 0.04,
    }),
  );

  const rug = createSafeCanvas2d(256, 256);
  let rugMap: THREE.Texture | undefined;
  if (rug) {
    rug.ctx.fillStyle = srgbTone(198, 104, 62).getStyle();
    rug.ctx.fillRect(0, 0, 256, 256);
    rug.ctx.strokeStyle = srgbTone(242, 217, 160).getStyle();
    rug.ctx.lineWidth = 10;
    rug.ctx.strokeRect(14, 14, 228, 228);
    rug.ctx.strokeStyle = srgbTone(32, 73, 112).getStyle();
    rug.ctx.lineWidth = 6;
    rug.ctx.strokeRect(26, 26, 204, 204);
    const drawDiamond = (r: number, tone: THREE.Color): void => {
      rug.ctx.fillStyle = tone.getStyle();
      rug.ctx.beginPath();
      rug.ctx.moveTo(128, 128 - r);
      rug.ctx.lineTo(128 + r, 128);
      rug.ctx.lineTo(128, 128 + r);
      rug.ctx.lineTo(128 - r, 128);
      rug.ctx.closePath();
      rug.ctx.fill();
    };
    drawDiamond(78, srgbTone(227, 165, 69));
    drawDiamond(54, srgbTone(32, 73, 112));
    drawDiamond(30, srgbTone(243, 229, 197));
    rug.ctx.fillStyle = srgbTone(255, 255, 255).getStyle();
    rug.ctx.globalAlpha = 0.06;
    for (let y = 0; y < 256; y += 4) {
      rug.ctx.fillRect(0, y, 256, 1);
    }
    rug.ctx.globalAlpha = 1;
    rugMap = toTexture(reg, rug.canvas, { anisotropy });
  }
  const caribbeanRug = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: rugMap ? srgbTone(255, 255, 255) : srgbTone(198, 104, 62),
      ...(rugMap ? { map: rugMap } : {}),
      roughness: 0.92,
    }),
  );

  const bedRug = createSafeCanvas2d(256, 256);
  let bedRugMap: THREE.Texture | undefined;
  if (bedRug) {
    bedRug.ctx.fillStyle = srgbTone(42, 88, 122).getStyle();
    bedRug.ctx.fillRect(0, 0, 256, 256);
    bedRug.ctx.strokeStyle = srgbTone(235, 215, 176).getStyle();
    bedRug.ctx.lineWidth = 10;
    bedRug.ctx.strokeRect(16, 16, 224, 224);
    bedRug.ctx.strokeStyle = srgbTone(217, 138, 78).getStyle();
    bedRug.ctx.lineWidth = 5;
    bedRug.ctx.strokeRect(32, 32, 192, 192);
    bedRugMap = toTexture(reg, bedRug.canvas, { anisotropy });
  }
  const bedroomRug = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: bedRugMap ? srgbTone(255, 255, 255) : srgbTone(42, 88, 122),
      ...(bedRugMap ? { map: bedRugMap } : {}),
      roughness: 0.94,
    }),
  );

  const terracottaTile = createTerracottaFloorMaterial(reg, 3, 2.6, opts);
  const porchTile = createTerracottaFloorMaterial(reg, 3, 1, opts);
  const adoquinesStreet = createCobbleMaterial(reg, 12, 4, opts);

  const bathFloor = createSafeCanvas2d(512, 512);
  let bathFloorMap: THREE.Texture | undefined;
  if (bathFloor) {
    const rng8 = mulberry32(808);
    bathFloor.ctx.fillStyle = srgbTone(169, 160, 142).getStyle();
    bathFloor.ctx.fillRect(0, 0, 512, 512);
    const creams = [
      srgbTone(243, 234, 214).getStyle(),
      srgbTone(239, 228, 204).getStyle(),
      srgbTone(246, 238, 220).getStyle(),
      srgbTone(235, 224, 200).getStyle(),
    ];
    const turquoises = [
      srgbTone(35, 135, 140).getStyle(),
      srgbTone(42, 154, 158).getStyle(),
      srgbTone(31, 123, 132).getStyle(),
    ];
    const aquas = [
      srgbTone(143, 202, 196).getStyle(),
      srgbTone(157, 210, 202).getStyle(),
      srgbTone(131, 192, 188).getStyle(),
    ];
    const pick = (list: readonly string[]): string =>
      list[Math.floor(rng8() * list.length)] ?? list[0] ?? '';
    for (let gx = 0; gx < 32; gx += 1) {
      for (let gy = 0; gy < 32; gy += 1) {
        const lx = gx % 16;
        const ly = gy % 16;
        const floret = Math.abs(lx - 8) + Math.abs(ly - 8);
        const corner = Math.min(lx, 16 - lx) + Math.min(ly, 16 - ly);
        let style = pick(creams);
        if (floret <= 1) style = pick(turquoises);
        else if (floret === 3 || floret === 4) style = pick(aquas);
        else if (corner <= 2) style = pick(turquoises);
        bathFloor.ctx.fillStyle = style;
        bathFloor.ctx.fillRect(gx * 16 + 1, gy * 16 + 1, 14, 14);
      }
    }
    bathFloorMap = toTexture(reg, bathFloor.canvas, { repeatX: 9, repeatY: 8, anisotropy });
  }
  const bathMosaicFloor = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: bathFloorMap ? srgbTone(255, 255, 255) : resolveMaterialColor('bath_mosaic_floor', opts.overrides),
      ...(bathFloorMap ? { map: bathFloorMap } : {}),
      roughness: 0.3,
      metalness: 0.02,
    }),
  );

  const wet = createSafeCanvas2d(256, 256);
  let wetMap: THREE.Texture | undefined;
  if (wet) {
    wet.ctx.fillStyle = srgbTone(241, 247, 248).getStyle();
    wet.ctx.fillRect(0, 0, 256, 256);
    const tealTile = srgbTone(42, 143, 150).getStyle();
    const whiteTile = srgbTone(244, 249, 250).getStyle();
    for (let y = 0; y < 256; y += 32) {
      const off = ((y / 32) % 2) * 32;
      wet.ctx.fillStyle = y < 48 ? tealTile : whiteTile;
      for (let x = -32; x < 256; x += 64) {
        wet.ctx.fillRect(x + off + 2, y + 2, 60, 28);
      }
    }
    wetMap = toTexture(reg, wet.canvas, { repeatX: 3, repeatY: 1.5, anisotropy });
  }
  const bathWetWall = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: wetMap ? srgbTone(255, 255, 255) : resolveMaterialColor('bath_wet_wall', opts.overrides),
      ...(wetMap ? { map: wetMap } : {}),
      roughness: 0.24,
    }),
  );
  const bathTealStripe = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(42, 144, 148),
      roughness: 0.3,
      metalness: 0.04,
    }),
  );

  const patioCoralPavers = createPatioFloorMaterial(
    reg,
    3,
    2.5,
    albedoTone('patio_stone', 151, 127, 97),
    opts,
  );
  const sidewalkStone = createPatioFloorMaterial(
    reg,
    9.6,
    0.7,
    tintTone(239, 225, 200, 1.6),
    opts,
  );

  const showerGlass = reg.trackMaterial(
    new THREE.MeshPhysicalMaterial({
      color: srgbTone(166, 226, 238),
      transparent: true,
      opacity: 0.24,
      roughness: 0.04,
      metalness: 0.1,
      clearcoat: 1,
      depthWrite: false,
    }),
  );
  const plinthStone = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(71, 77, 90),
      roughness: 0.85,
    }),
  );
  const windowGlow = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(255, 239, 199),
      emissive: srgbTone(255, 211, 122),
      emissiveIntensity: 0.45,
      roughness: 0.4,
    }),
  );
  const wroughtIron = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(41, 44, 53),
      roughness: 0.42,
      metalness: 0.78,
    }),
  );
  const warmAmberGlass = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(255, 210, 133),
      emissive: srgbTone(255, 170, 59),
      emissiveIntensity: 1.15,
      roughness: 0.22,
    }),
  );

  const curtain = createSafeCanvas2d(128, 128);
  let curtainMap: THREE.Texture | undefined;
  if (curtain) {
    curtain.ctx.fillStyle = srgbTone(248, 241, 228).getStyle();
    curtain.ctx.fillRect(0, 0, 128, 128);
    const foldDark = srgbTone(220, 206, 184).getStyle();
    const foldLight = srgbTone(255, 252, 245).getStyle();
    for (let x = 0; x < 128; x += 8) {
      const even = x % 16 === 0;
      curtain.ctx.fillStyle = even ? foldDark : foldLight;
      curtain.ctx.globalAlpha = even ? 0.28 : 0.2;
      curtain.ctx.fillRect(x, 0, 4, 128);
    }
    curtain.ctx.globalAlpha = 1;
    curtainMap = toTexture(reg, curtain.canvas, { repeatX: 2, repeatY: 1, anisotropy });
  }
  const linenCurtain = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: curtainMap ? srgbTone(255, 255, 255) : srgbTone(248, 241, 228),
      ...(curtainMap ? { map: curtainMap } : {}),
      transparent: true,
      opacity: 0.86,
      roughness: 0.9,
      side: THREE.DoubleSide,
    }),
  );
  const sheerCurtain = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(251, 246, 237),
      ...(curtainMap ? { map: curtainMap } : {}),
      transparent: true,
      opacity: 0.72,
      roughness: 0.92,
      side: THREE.DoubleSide,
    }),
  );

  const foliageGreen = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(59, 132, 100),
      roughness: 0.65,
    }),
  );
  const terracottaPot = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(196, 108, 68),
      roughness: 0.78,
    }),
  );
  const soilDark = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(64, 46, 34),
      roughness: 0.92,
    }),
  );

  return {
    ochreStucco,
    patioStucco,
    whitePlaster,
    porchTile,
    sidewalkStone,
    interiorPlaster,
    bedroomPlaster,
    navyZocalo,
    creamTrim,
    mahogany,
    mahoganyTrim,
    mahoganyShuttered,
    cedarRafters,
    brass,
    wroughtIron,
    warmAmberGlass,
    linenCurtain,
    sheerCurtain,
    sunbeamMat: createSunbeamMaterial(reg),
    sunPatch: createSunPatchMaterial(reg),
    terracottaRoof,
    terracottaTile,
    adoquinesStreet,
    azulejoBacksplash,
    butcherBlock,
    quartzCounter,
    caribbeanRug,
    bedroomRug,
    bathMosaicFloor,
    bathWetWall,
    bathTealStripe,
    patioCoralPavers,
    showerGlass,
    plinthStone,
    windowGlow,
    pastelCoralWall,
    pastelMintWall,
    pastelYellow,
    foliageGreen,
    terracottaPot,
    soilDark,
    contactShadow: createContactShadowMaterial(reg),
    floorWallAo: createFloorWallAoMaterial(reg),
    doorFieldWood,
    doorFrameWood,
  };
}
