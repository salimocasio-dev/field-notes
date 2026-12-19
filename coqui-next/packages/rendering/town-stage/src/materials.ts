import { nocheColors } from '@coqui/ui';
import * as THREE from 'three';
import { disposeGeometryBoundsTree } from './bvh-raycast.ts';
import { blendToken, resolveContactShadowColor, resolveMaterialColor } from './palette.ts';
import {
  createProceduralMaterialMaps,
  createSafeCanvas2d,
  mulberry32,
} from './procedural-textures.ts';
import {
  getUserData,
  isInstancedMesh,
  isMesh,
  isSkinnedMesh,
  type StageMaterialPreset,
  type ThreeTownStagePaletteOverrides,
} from './types.ts';

function closeBitmapIfOwned(tex: THREE.Texture, closed: Set<ImageBitmap>): void {
  if (typeof ImageBitmap === 'undefined') return;
  const sourceData: unknown = tex.source.data;
  if (sourceData instanceof ImageBitmap && !closed.has(sourceData)) {
    closed.add(sourceData);
    sourceData.close();
    return;
  }
  const img: unknown = tex.image;
  if (img instanceof ImageBitmap && !closed.has(img)) {
    closed.add(img);
    img.close();
  }
}

function isThreeTexture(value: unknown): value is THREE.Texture {
  return value instanceof THREE.Texture;
}

export function collectAllMaterialTextures(mat: THREE.Material, out: Set<THREE.Texture>): void {
  for (const value of Object.values(mat as unknown as Record<string, unknown>)) {
    if (isThreeTexture(value)) {
      out.add(value);
    }
  }
}

function collectMaterialTextures(mat: THREE.Material, out: Set<THREE.Texture>): void {
  const all = new Set<THREE.Texture>();
  collectAllMaterialTextures(mat, all);
  for (const tex of all) {
    const ud = getUserData(tex);
    if (ud['isSharedGlbAsset'] === true || ud['isSharedPbrAsset'] === true) continue;
    out.add(tex);
  }
}

export function releaseObjectTreeGpuResources(
  root: THREE.Object3D,
  visited: Set<object> = new Set(),
): void {
  const matTextures = new Set<THREE.Texture>();
  root.traverse((obj) => {
    if (isInstancedMesh(obj) && !visited.has(obj)) {
      visited.add(obj);
      obj.dispose();
    }
    if (isSkinnedMesh(obj) && !visited.has(obj.skeleton)) {
      visited.add(obj.skeleton);
      obj.skeleton.dispose();
    }
    if (isMesh(obj)) {
      if (!visited.has(obj.geometry)) {
        visited.add(obj.geometry);
        obj.geometry.dispose();
      }
      const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
      for (const mat of mats) {
        matTextures.clear();
        collectAllMaterialTextures(mat, matTextures);
        for (const tex of matTextures) {
          if (!visited.has(tex)) {
            visited.add(tex);
            tex.dispose();
          }
        }
        if (!visited.has(mat)) {
          visited.add(mat);
          mat.dispose();
        }
      }
    }
  });
}

/**
 * Room- and actor-scoped GPU resource tracker. Disposes every tracked geometry,
 * material, texture, skeleton, and instanced mesh while preserving shared GLB/PBR assets.
 */
export class DisposableRegistry {
  private readonly lights = new Set<THREE.Light>();
  private readonly textures = new Set<THREE.Texture>();
  private readonly materials = new Set<THREE.Material>();
  private readonly geometries = new Set<THREE.BufferGeometry>();
  private readonly skeletons = new Set<THREE.Skeleton>();
  private readonly instancedMeshes = new Set<THREE.InstancedMesh>();
  private readonly presetCache = new Map<StageMaterialPreset, THREE.Material>();

  trackLight<T extends THREE.Light>(light: T): T {
    this.lights.add(light);
    return light;
  }

  trackTexture<T extends THREE.Texture>(tex: T): T {
    const ud = getUserData(tex);
    if (ud['isSharedPbrAsset'] !== true && ud['isSharedGlbAsset'] !== true) {
      this.textures.add(tex);
    }
    return tex;
  }

  trackMaterial<T extends THREE.Material>(mat: T): T {
    const ud = getUserData(mat);
    if (ud['isSharedGlbAsset'] !== true) {
      this.materials.add(mat);
      collectMaterialTextures(mat, this.textures);
    }
    return mat;
  }

  trackGeometry<T extends THREE.BufferGeometry>(geo: T): T {
    const ud = getUserData(geo);
    if (ud['isSharedGlbAsset'] !== true) {
      this.geometries.add(geo);
    }
    return geo;
  }

  getCachedPreset(preset: StageMaterialPreset): THREE.Material | undefined {
    return this.presetCache.get(preset);
  }

  setCachedPreset(preset: StageMaterialPreset, mat: THREE.Material): void {
    this.presetCache.set(preset, mat);
  }

  trackObjectTree(root: THREE.Object3D): void {
    root.traverse((obj) => {
      if (isInstancedMesh(obj)) {
        this.instancedMeshes.add(obj);
      }
      if (isSkinnedMesh(obj)) {
        this.skeletons.add(obj.skeleton);
      }
      if (isMesh(obj)) {
        const geoUd = getUserData(obj.geometry);
        if (geoUd['isSharedGlbAsset'] !== true) {
          this.geometries.add(obj.geometry);
        }
        const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
        for (const m of mats) {
          const matUd = getUserData(m);
          if (matUd['isSharedGlbAsset'] !== true && matUd['isSharedPbrAsset'] !== true) {
            this.materials.add(m);
            collectMaterialTextures(m, this.textures);
          }
        }
      }
    });
  }

  releaseGpuResources(visited: Set<object> = new Set()): void {
    for (const im of this.instancedMeshes) {
      if (!visited.has(im)) {
        visited.add(im);
        im.dispose();
      }
    }

    for (const skel of this.skeletons) {
      if (!visited.has(skel)) {
        visited.add(skel);
        skel.dispose();
      }
    }

    const matTextures = new Set<THREE.Texture>();
    for (const mat of this.materials) {
      matTextures.clear();
      collectAllMaterialTextures(mat, matTextures);
      for (const tex of matTextures) {
        if (!visited.has(tex)) {
          visited.add(tex);
          tex.dispose();
        }
      }
      if (!visited.has(mat)) {
        visited.add(mat);
        mat.dispose();
      }
    }

    for (const tex of this.textures) {
      if (!visited.has(tex)) {
        visited.add(tex);
        tex.dispose();
      }
    }

    for (const geo of this.geometries) {
      if (!visited.has(geo)) {
        visited.add(geo);
        geo.dispose();
      }
    }
  }

  disposeAll(): void {
    for (const light of this.lights) light.dispose();
    this.lights.clear();
    for (const im of this.instancedMeshes) {
      im.dispose();
    }
    this.instancedMeshes.clear();

    for (const skel of this.skeletons) {
      skel.dispose();
    }
    this.skeletons.clear();

    for (const mat of this.materials) {
      mat.dispose();
    }
    this.materials.clear();

    const closed = new Set<ImageBitmap>();
    for (const tex of this.textures) {
      const ud = getUserData(tex);
      if (ud['isSharedPbrAsset'] === true || ud['isSharedGlbAsset'] === true) continue;
      closeBitmapIfOwned(tex, closed);
      tex.dispose();
    }
    this.textures.clear();

    for (const geo of this.geometries) {
      disposeGeometryBoundsTree(geo);
      geo.dispose();
    }
    this.geometries.clear();

    this.presetCache.clear();
  }
}

interface PresetTuning {
  readonly roughness: number;
  readonly metalness: number;
  readonly transparent?: boolean;
  readonly opacity?: number;
  readonly emissiveIntensity?: number;
}

const PRESET_TUNING: Readonly<Record<StageMaterialPreset, PresetTuning>> = {
  terracotta_tile: { roughness: 0.78, metalness: 0.02 },
  interior_plaster: { roughness: 0.88, metalness: 0.0 },
  bedroom_plaster: { roughness: 0.88, metalness: 0.0 },
  bath_mosaic_floor: { roughness: 0.42, metalness: 0.05 },
  bath_wet_wall: { roughness: 0.36, metalness: 0.04 },
  mahogany: { roughness: 0.62, metalness: 0.04 },
  mahogany_trim: { roughness: 0.58, metalness: 0.04 },
  mahogany_shuttered: { roughness: 0.66, metalness: 0.03 },
  cream_trim: { roughness: 0.76, metalness: 0.02 },
  white_plaster: { roughness: 0.86, metalness: 0.0 },
  plinth_stone: { roughness: 0.88, metalness: 0.02 },
  cedar_rafters: { roughness: 0.7, metalness: 0.02 },
  wrought_iron: { roughness: 0.45, metalness: 0.68 },
  brass: { roughness: 0.28, metalness: 0.82 },
  warm_amber_glass: {
    roughness: 0.22,
    metalness: 0.1,
    transparent: true,
    opacity: 0.44,
    emissiveIntensity: 0.36,
  },
  window_glow: {
    roughness: 0.25,
    metalness: 0.05,
    emissiveIntensity: 0.55,
  },
  linen_curtain: { roughness: 0.92, metalness: 0.0 },
  sheer_curtain: { roughness: 0.9, metalness: 0.0, transparent: true, opacity: 0.76 },
  caribbean_rug: { roughness: 0.95, metalness: 0.0 },
  bedroom_rug: { roughness: 0.95, metalness: 0.0 },
  azulejo_backsplash: { roughness: 0.32, metalness: 0.06 },
  quartz_counter: { roughness: 0.28, metalness: 0.05 },
  butcher_block: { roughness: 0.64, metalness: 0.02 },
  shower_glass: { roughness: 0.12, metalness: 0.08, transparent: true, opacity: 0.42 },
  adoquines_street: { roughness: 0.72, metalness: 0.04 },
  sidewalk_stone: { roughness: 0.84, metalness: 0.02 },
  porch_tile: { roughness: 0.74, metalness: 0.03 },
  navy_zocalo: { roughness: 0.82, metalness: 0.02 },
  ochre_stucco: { roughness: 0.9, metalness: 0.0 },
  pastel_coral_wall: { roughness: 0.88, metalness: 0.0 },
  pastel_mint_wall: { roughness: 0.88, metalness: 0.0 },
  terracotta_roof: { roughness: 0.8, metalness: 0.02 },
  patio_coral_pavers: { roughness: 0.82, metalness: 0.02 },
  patio_stucco: { roughness: 0.88, metalness: 0.0 },
  home_wood_floor: { roughness: 0.62, metalness: 0.03 },
  home_kitchen_tile: { roughness: 0.56, metalness: 0.03 },
  shop_terrazzo: { roughness: 0.38, metalness: 0.05 },
  shop_mint_wall: { roughness: 0.88, metalness: 0.0 },
  plaza_stone_pavers: { roughness: 0.84, metalness: 0.02 },
  park_meadow_grass: { roughness: 0.96, metalness: 0.0 },
  sandstone_path: { roughness: 0.86, metalness: 0.01 },
  beach_sand: { roughness: 0.94, metalness: 0.0 },
  coastal_water: { roughness: 0.18, metalness: 0.12, transparent: true, opacity: 0.86 },
  asphalt_street: { roughness: 0.9, metalness: 0.02 },
};

export function createMaterialForPreset(
  preset: StageMaterialPreset,
  registry: DisposableRegistry,
  overrides?: ThreeTownStagePaletteOverrides,
): THREE.MeshStandardMaterial {
  const existing = registry.getCachedPreset(preset);
  if (existing instanceof THREE.MeshStandardMaterial) {
    return existing;
  }
  const presetColor = resolveMaterialColor(preset, overrides);
  const maps = createProceduralMaterialMaps(preset, registry);
  const color = maps?.useWhiteBaseColor && !overrides?.[preset] ? new THREE.Color() : presetColor;
  const tuning = PRESET_TUNING[preset];
  const mat = new THREE.MeshStandardMaterial({
    color,
    roughness: tuning.roughness,
    metalness: tuning.metalness,
    ...(maps ? { map: maps.map } : {}),
    ...(maps?.bumpMap ? { bumpMap: maps.bumpMap, bumpScale: maps.bumpScale ?? 0.02 } : {}),
    ...(tuning.transparent ? { transparent: true, opacity: tuning.opacity ?? 0.8 } : {}),
    ...(tuning.emissiveIntensity !== undefined
      ? { emissive: presetColor.clone(), emissiveIntensity: tuning.emissiveIntensity }
      : {}),
  });
  registry.trackMaterial(mat);
  registry.setCachedPreset(preset, mat);
  return mat;
}

export function createContactShadowMaterial(
  registry: DisposableRegistry,
  opacity = 0.48,
  polygonOffsetFactor = -1,
): THREE.MeshBasicMaterial {
  const size = 64;
  const data = new Uint8Array(size * size * 4);
  const shadowColor = resolveContactShadowColor();
  const r = Math.round(shadowColor.r * 255);
  const g = Math.round(shadowColor.g * 255);
  const b = Math.round(shadowColor.b * 255);
  const half = (size - 1) * 0.5;

  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      const dx = (x - half) / half;
      const dy = (y - half) / half;
      const dist = Math.min(1, Math.hypot(dx, dy));
      let falloff: number;
      if (dist <= 0.48) {
        falloff = 1.0 - (dist / 0.48) * (1.0 - 0.54);
      } else if (dist <= 0.82) {
        falloff = 0.54 - ((dist - 0.48) / 0.34) * (0.54 - 0.14);
      } else {
        falloff = 0.14 * (1.0 - (dist - 0.82) / 0.18);
      }
      const idx = (y * size + x) * 4;
      data[idx] = r;
      data[idx + 1] = g;
      data[idx + 2] = b;
      data[idx + 3] = Math.round(Math.max(0, Math.min(1, falloff)) * opacity * 255);
    }
  }

  const tex = new THREE.DataTexture(data, size, size, THREE.RGBAFormat);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.magFilter = THREE.LinearFilter;
  tex.minFilter = THREE.LinearFilter;
  tex.anisotropy = 1;
  tex.needsUpdate = true;
  registry.trackTexture(tex);

  return registry.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      depthWrite: false,
      polygonOffset: true,
      polygonOffsetFactor,
    }),
  );
}

export function createFloorWallAoMaterial(registry: DisposableRegistry): THREE.MeshBasicMaterial {
  const width = 16;
  const height = 64;
  const data = new Uint8Array(width * height * 4);
  const shadowColor = resolveContactShadowColor();
  const r = Math.round(shadowColor.r * 255);
  const g = Math.round(shadowColor.g * 255);
  const b = Math.round(shadowColor.b * 255);

  // Row height-1 maps to v=1 (wall edge on PlaneGeometry rotated -PI/2); row 0 maps to v=0 (room).
  for (let row = 0; row < height; row += 1) {
    const t = (height - 1 - row) / (height - 1);
    const alpha =
      t <= 0.36
        ? 0.36 - (t / 0.36) * (0.36 - 0.14)
        : 0.14 * (1 - (t - 0.36) / 0.64);
    const alphaByte = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
    for (let col = 0; col < width; col += 1) {
      const idx = (row * width + col) * 4;
      data[idx] = r;
      data[idx + 1] = g;
      data[idx + 2] = b;
      data[idx + 3] = alphaByte;
    }
  }

  const tex = new THREE.DataTexture(data, width, height, THREE.RGBAFormat);
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.ClampToEdgeWrapping;
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.magFilter = THREE.LinearFilter;
  tex.minFilter = THREE.LinearFilter;
  tex.anisotropy = 1;
  tex.needsUpdate = true;
  registry.trackTexture(tex);

  return registry.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      depthWrite: false,
      polygonOffset: true,
      polygonOffsetFactor: -1,
    }),
  );
}

export function createSunPatchMaterial(registry: DisposableRegistry): THREE.MeshBasicMaterial {
  const sunTint = blendToken(nocheColors.next, nocheColors.dayPage, 0.55);
  const safe = createSafeCanvas2d(256, 256);

  let tex: THREE.Texture;
  if (safe) {
    const { canvas, ctx } = safe;
    const panes: ReadonlyArray<readonly [number, number]> = [
      [24, 24],
      [134, 24],
      [24, 134],
      [134, 134],
    ];
    ctx.fillStyle = sunTint.getStyle();
    for (const [px, py] of panes) {
      for (const [pad, alpha] of [
        [-8, 0.16],
        [-3, 0.3],
        [2, 0.56],
        [8, 0.85],
      ] as const) {
        ctx.globalAlpha = alpha;
        ctx.fillRect(px + pad, py + pad, 98 - pad * 2, 98 - pad * 2);
      }
    }
    ctx.globalAlpha = 1;
    const canvasTex = new THREE.CanvasTexture(canvas);
    canvasTex.colorSpace = THREE.SRGBColorSpace;
    canvasTex.anisotropy = 1;
    canvasTex.needsUpdate = true;
    tex = canvasTex;
  } else {
    const size = 64;
    const data = new Uint8Array(size * size * 4);
    const r = Math.round(sunTint.r * 255);
    const g = Math.round(sunTint.g * 255);
    const b = Math.round(sunTint.b * 255);
    for (let y = 0; y < size; y += 1) {
      for (let x = 0; x < size; x += 1) {
        const u = x / (size - 1);
        const v = y / (size - 1);
        const inLeft = u >= 0.1 && u <= 0.46;
        const inRight = u >= 0.54 && u <= 0.9;
        const inTop = v >= 0.1 && v <= 0.46;
        const inBot = v >= 0.54 && v <= 0.9;
        const inside = (inLeft || inRight) && (inTop || inBot);
        const idx = (y * size + x) * 4;
        data[idx] = r;
        data[idx + 1] = g;
        data[idx + 2] = b;
        data[idx + 3] = inside ? 210 : 0;
      }
    }
    const dataTex = new THREE.DataTexture(data, size, size, THREE.RGBAFormat);
    dataTex.colorSpace = THREE.SRGBColorSpace;
    dataTex.magFilter = THREE.LinearFilter;
    dataTex.minFilter = THREE.LinearFilter;
    dataTex.anisotropy = 1;
    dataTex.needsUpdate = true;
    tex = dataTex;
  }

  registry.trackTexture(tex);
  return registry.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      opacity: 0.48,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
      polygonOffset: true,
      polygonOffsetFactor: -2,
      side: THREE.DoubleSide,
    }),
  );
}

/**
 * Generates an offscreen radial alpha stamp using ImageData so feathered glows and
 * cumulus clouds blend smoothly without hard ring edges or CSS color strings.
 */
function createFeatheredRadialCanvas(
  color: THREE.Color,
  maxAlpha: number,
  size = 64,
): HTMLCanvasElement | null {
  if (typeof document === 'undefined') return null;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx || typeof ctx.createImageData !== 'function' || typeof ctx.putImageData !== 'function') {
    return null;
  }
  const img = ctx.createImageData(size, size);
  const r = Math.round(color.r * 255);
  const g = Math.round(color.g * 255);
  const b = Math.round(color.b * 255);
  const half = (size - 1) * 0.5;

  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      const dx = (x - half) / half;
      const dy = (y - half) / half;
      const dist = Math.hypot(dx, dy);
      const alpha = dist < 1 ? Math.round(Math.pow(1 - dist, 2.2) * maxAlpha * 255) : 0;
      const idx = (y * size + x) * 4;
      img.data[idx] = r;
      img.data[idx + 1] = g;
      img.data[idx + 2] = b;
      img.data[idx + 3] = alpha;
    }
  }
  ctx.putImageData(img, 0, 0);
  return canvas;
}

export function createBackdropTexture(
  topColor: THREE.Color,
  bottomColor: THREE.Color,
  registry: DisposableRegistry,
  isExterior = false,
): THREE.CanvasTexture | null {
  if (
    typeof document === 'undefined' ||
    (typeof navigator !== 'undefined' && navigator.userAgent.includes('jsdom'))
  ) {
    return null;
  }
  const canvas = document.createElement('canvas');
  canvas.width = 4;
  canvas.height = 128;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx) {
    return null;
  }

  const hasFull2d =
    typeof ctx.createRadialGradient === 'function' && typeof ctx.arc === 'function';

  if (
    hasFull2d &&
    typeof ctx.createImageData === 'function' &&
    typeof ctx.putImageData === 'function' &&
    typeof ctx.drawImage === 'function'
  ) {
    if (isExterior) {
      canvas.width = 512;
      canvas.height = 256;
      const midSky = topColor.clone().lerp(bottomColor, 0.45);
      const haze = blendToken(nocheColors.sepiaLit, nocheColors.next, 0.22);
      const grad = ctx.createLinearGradient(0, 0, 0, 256);
      grad.addColorStop(0, topColor.getStyle());
      grad.addColorStop(0.48, midSky.getStyle());
      grad.addColorStop(0.76, haze.getStyle());
      grad.addColorStop(1, bottomColor.getStyle());
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, 512, 256);

      const underStamp = createFeatheredRadialCanvas(new THREE.Color(nocheColors.sepiaLit), 0.16, 64);
      const crownStamp = createFeatheredRadialCanvas(new THREE.Color(nocheColors.dayPage), 0.26, 64);
      if (underStamp && crownStamp) {
        const rng = mulberry32(911);
        for (let c = 0; c < 6; c += 1) {
          const cx = 42 + (c / 6) * 440 + rng() * 24;
          const cy = 44 + rng() * 48;
          const scale = 0.7 + rng() * 0.45;
          for (let p = 0; p < 5; p += 1) {
            const px = cx + (p - 2) * 15 * scale;
            const crown = Math.sin(((p + 0.5) / 5) * Math.PI);
            const py = cy - crown * 8 * scale;
            const ry = (10 + crown * 6 + rng() * 3) * scale;
            const rx = 2.4 * ry;
            ctx.drawImage(underStamp, px - rx, py + 4 * scale - ry, rx * 2, ry * 2);
            ctx.drawImage(crownStamp, px - rx, py - ry, rx * 2, ry * 2);
          }
        }
      }
    } else {
      canvas.width = 256;
      canvas.height = 256;
      const grad = ctx.createLinearGradient(0, 0, 0, 256);
      grad.addColorStop(0, topColor.getStyle());
      grad.addColorStop(1, bottomColor.getStyle());
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, 256, 256);

      const glowColor = blendToken(nocheColors.bar, nocheColors.listening, 0.22);
      const glowStamp = createFeatheredRadialCanvas(glowColor, 0.22, 128);
      if (glowStamp) {
        ctx.drawImage(glowStamp, 0, 0, 256, 256);
      }
    }
  } else {
    const grad = ctx.createLinearGradient(0, 0, 0, 128);
    grad.addColorStop(0, topColor.getStyle());
    grad.addColorStop(1, bottomColor.getStyle());
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 4, 128);
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 1;
  tex.needsUpdate = true;
  return registry.trackTexture(tex);
}

export function disposeTextureSafely(
  tex: THREE.Texture | null | undefined,
  closedBitmaps: Set<ImageBitmap>,
): void {
  if (!tex) return;
  closeBitmapIfOwned(tex, closedBitmaps);
  tex.dispose();
}
