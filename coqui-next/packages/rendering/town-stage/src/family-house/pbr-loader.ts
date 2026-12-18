import * as THREE from 'three';
import { getUserData } from '../types.ts';

export const ALL_PBR_TEXTURE_KEYS = [
  'stucco',
  'roof_terracotta',
  'wood_dark',
  'cobblestone',
  'floor_terracotta',
  'patio_stone',
] as const;

export type PbrTextureKey = (typeof ALL_PBR_TEXTURE_KEYS)[number];

export interface PbrTextureUrlSet {
  readonly diff: string;
  readonly nor: string;
  readonly rough: string;
  readonly sourceId: string;
}

export interface PbrTextureTriplet {
  readonly map: THREE.Texture;
  readonly normalMap: THREE.Texture;
  readonly roughnessMap: THREE.Texture;
}

export interface PbrSetEntry {
  readonly key: PbrTextureKey;
  readonly baseUrl: string;
  readonly base: PbrTextureTriplet;
  readonly variants: Map<string, PbrTextureTriplet>;
  done: Promise<boolean>;
  ready: boolean;
  disposed: boolean;
}

export const DEFAULT_PBR_TEXTURES_BASE_URL = './textures/pbr';

const SOURCE_IDS: Readonly<Record<PbrTextureKey, string>> = {
  stucco: 'white_stucco_02',
  roof_terracotta: 'roof_tiles',
  wood_dark: 'wood_shutter',
  cobblestone: 'cobblestone_floor_08',
  floor_terracotta: 'patio_tiles',
  patio_stone: 'floor_tiles_02',
};

export function resolvePbrBaseUrl(baseUrl?: string | null): string | null {
  if (baseUrl === undefined) return DEFAULT_PBR_TEXTURES_BASE_URL;
  if (baseUrl === null) return null;
  const trimmed = baseUrl.trim();
  if (trimmed.length === 0) return null;
  return trimmed.replace(/\/+$/, '');
}

export function buildPbrTextureUrlSet(
  key: PbrTextureKey,
  baseUrl?: string | null,
): PbrTextureUrlSet | null {
  const clean = resolvePbrBaseUrl(baseUrl);
  if (clean === null) return null;
  return {
    diff: `${clean}/${key}_diff.webp`,
    nor: `${clean}/${key}_nor.webp`,
    rough: `${clean}/${key}_rough.webp`,
    sourceId: SOURCE_IDS[key],
  };
}

export const PBR_TEXTURE_SETS: Readonly<Record<PbrTextureKey, PbrTextureUrlSet>> = {
  stucco: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/stucco_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/stucco_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/stucco_rough.webp`,
    sourceId: SOURCE_IDS.stucco,
  },
  roof_terracotta: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/roof_terracotta_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/roof_terracotta_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/roof_terracotta_rough.webp`,
    sourceId: SOURCE_IDS.roof_terracotta,
  },
  wood_dark: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/wood_dark_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/wood_dark_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/wood_dark_rough.webp`,
    sourceId: SOURCE_IDS.wood_dark,
  },
  cobblestone: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/cobblestone_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/cobblestone_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/cobblestone_rough.webp`,
    sourceId: SOURCE_IDS.cobblestone,
  },
  floor_terracotta: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/floor_terracotta_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/floor_terracotta_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/floor_terracotta_rough.webp`,
    sourceId: SOURCE_IDS.floor_terracotta,
  },
  patio_stone: {
    diff: `${DEFAULT_PBR_TEXTURES_BASE_URL}/patio_stone_diff.webp`,
    nor: `${DEFAULT_PBR_TEXTURES_BASE_URL}/patio_stone_nor.webp`,
    rough: `${DEFAULT_PBR_TEXTURES_BASE_URL}/patio_stone_rough.webp`,
    sourceId: SOURCE_IDS.patio_stone,
  },
};

const setsByBase = new Map<string, Map<PbrTextureKey, PbrSetEntry>>();
const preloadByBase = new Map<string, Promise<void>>();
const leasesByBase = new Map<string, number>();

function canLoadDomImages(): boolean {
  if (typeof window === 'undefined' || typeof document === 'undefined') return false;
  if (typeof navigator !== 'undefined' && navigator.userAgent.includes('jsdom')) return false;
  return typeof Image !== 'undefined';
}

function clampAnisotropy(anisotropy: number): number {
  if (!Number.isFinite(anisotropy)) return 1;
  return Math.max(1, Math.min(4, Math.round(anisotropy)));
}

function configurePbrTexture(
  tex: THREE.Texture,
  colorSpace: THREE.ColorSpace,
  anisotropy: number,
): THREE.Texture {
  tex.colorSpace = colorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.anisotropy = clampAnisotropy(anisotropy);
  const ud = getUserData(tex);
  ud['isSharedPbrAsset'] = true;
  ud['isSharedGlbAsset'] = true;
  return tex;
}

function getBaseCache(cleanBaseUrl: string): Map<PbrTextureKey, PbrSetEntry> {
  let cache = setsByBase.get(cleanBaseUrl);
  if (!cache) {
    cache = new Map();
    setsByBase.set(cleanBaseUrl, cache);
  }
  return cache;
}

export function getPbrSetEntry(
  key: PbrTextureKey,
  baseUrl?: string | null,
  anisotropy = 1,
): PbrSetEntry | null {
  const clean = resolvePbrBaseUrl(baseUrl);
  if (clean === null) return null;

  const cache = getBaseCache(clean);
  const cached = cache.get(key);
  if (cached) return cached;

  if (!canLoadDomImages()) {
    return null;
  }

  const urls = buildPbrTextureUrlSet(key, clean);
  if (!urls) return null;

  const loads: Promise<boolean>[] = [];
  const createDeferred = (): {
    readonly promise: Promise<boolean>;
    readonly resolve: (ok: boolean) => void;
  } => {
    let settle: (ok: boolean) => void = () => undefined;
    const promise = new Promise<boolean>((resolve) => {
      settle = resolve;
    });
    return { promise, resolve: settle };
  };

  const loadMap = (url: string, colorSpace: THREE.ColorSpace): THREE.Texture => {
    const deferred = createDeferred();
    loads.push(deferred.promise);
    try {
      const loaded = new THREE.TextureLoader().load(
        url,
        () => {
          deferred.resolve(true);
        },
        undefined,
        () => {
          deferred.resolve(false);
        },
      );
      return configurePbrTexture(loaded, colorSpace, anisotropy);
    } catch {
      deferred.resolve(false);
      return configurePbrTexture(new THREE.Texture(), colorSpace, anisotropy);
    }
  };

  const base: PbrTextureTriplet = {
    map: loadMap(urls.diff, THREE.SRGBColorSpace),
    normalMap: loadMap(urls.nor, THREE.NoColorSpace),
    roughnessMap: loadMap(urls.rough, THREE.NoColorSpace),
  };

  const entry: PbrSetEntry = {
    key,
    baseUrl: clean,
    base,
    variants: new Map(),
    done: Promise.resolve(false),
    ready: false,
    disposed: false,
  };

  entry.done = Promise.all(loads)
    .then((results) => {
      const ok = !entry.disposed && results.every(Boolean);
      if (ok) {
        entry.ready = true;
        for (const variant of entry.variants.values()) {
          variant.map.needsUpdate = true;
          variant.normalMap.needsUpdate = true;
          variant.roughnessMap.needsUpdate = true;
        }
      }
      return ok;
    })
    .catch(() => false);

  cache.set(key, entry);
  return entry;
}

export function getPbrVariant(
  key: PbrTextureKey,
  baseUrl: string | null | undefined,
  repeatX: number,
  repeatY: number,
  rotation = 0,
  anisotropy = 1,
): PbrTextureTriplet | null {
  const entry = getPbrSetEntry(key, baseUrl, anisotropy);
  if (!entry) return null;

  const cacheKey = `${key}:${String(repeatX)}:${String(repeatY)}:${String(rotation)}`;
  const cached = entry.variants.get(cacheKey);
  if (cached) return cached;

  const clone = (source: THREE.Texture): THREE.Texture => {
    const tex = source.clone();
    tex.repeat.set(repeatX, repeatY);
    tex.rotation = rotation;
    tex.anisotropy = clampAnisotropy(anisotropy);
    const ud = getUserData(tex);
    ud['isSharedPbrAsset'] = true;
    ud['isSharedGlbAsset'] = true;
    return tex;
  };

  const variant: PbrTextureTriplet = {
    map: clone(entry.base.map),
    normalMap: clone(entry.base.normalMap),
    roughnessMap: clone(entry.base.roughnessMap),
  };
  entry.variants.set(cacheKey, variant);
  return variant;
}

function disposeBaseInternal(cleanBaseUrl: string): void {
  const cache = setsByBase.get(cleanBaseUrl);
  if (!cache) {
    preloadByBase.delete(cleanBaseUrl);
    return;
  }

  const closed = new Set<ImageBitmap>();
  for (const entry of cache.values()) {
    entry.disposed = true;
    for (const triplet of [entry.base, ...entry.variants.values()]) {
      for (const tex of [triplet.map, triplet.normalMap, triplet.roughnessMap]) {
        tex.dispose();
        const image: unknown = tex.source.data;
        if (
          typeof ImageBitmap !== 'undefined' &&
          image instanceof ImageBitmap &&
          !closed.has(image)
        ) {
          image.close();
          closed.add(image);
        }
      }
    }
    entry.variants.clear();
  }
  cache.clear();
  setsByBase.delete(cleanBaseUrl);
  preloadByBase.delete(cleanBaseUrl);
}

export function preloadPbrTextures(
  baseUrl?: string | null,
  anisotropy = 1,
): Promise<void> {
  const clean = resolvePbrBaseUrl(baseUrl);
  if (clean === null || !canLoadDomImages()) {
    return Promise.resolve();
  }

  let pending = preloadByBase.get(clean);
  if (!pending) {
    pending = Promise.all(
      ALL_PBR_TEXTURE_KEYS.map((key) => {
        const entry = getPbrSetEntry(key, clean, anisotropy);
        return entry ? entry.done : Promise.resolve(false);
      }),
    ).then(() => undefined);
    preloadByBase.set(clean, pending);
  }
  return pending;
}

export async function acquirePbrTextures(
  baseUrl?: string | null,
  anisotropy = 1,
): Promise<() => void> {
  const clean = resolvePbrBaseUrl(baseUrl);
  if (clean === null || !canLoadDomImages()) {
    return () => {};
  }

  leasesByBase.set(clean, (leasesByBase.get(clean) ?? 0) + 1);
  let released = false;
  const release = (): void => {
    if (released) return;
    released = true;
    const next = Math.max(0, (leasesByBase.get(clean) ?? 0) - 1);
    if (next === 0) {
      leasesByBase.delete(clean);
      disposeBaseInternal(clean);
    } else {
      leasesByBase.set(clean, next);
    }
  };

  await preloadPbrTextures(clean, anisotropy);
  return release;
}

export function disposePbrTextures(baseUrl?: string | null): void {
  if (baseUrl !== undefined) {
    const clean = resolvePbrBaseUrl(baseUrl);
    if (clean === null) return;
    if ((leasesByBase.get(clean) ?? 0) === 0) {
      disposeBaseInternal(clean);
    }
    return;
  }

  for (const clean of Array.from(setsByBase.keys())) {
    if ((leasesByBase.get(clean) ?? 0) === 0) {
      disposeBaseInternal(clean);
    }
  }
}
