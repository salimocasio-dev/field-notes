import type { TownStageAssetResolver } from '@coqui/contracts';
import * as THREE from 'three';
import { MeshoptDecoder } from 'three/examples/jsm/libs/meshopt_decoder.module.js';
import { GLTFLoader, type GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { disposeTextureSafely } from './materials.ts';
import { getUserData, isMesh, MOBILE_STAGE_LIMITS } from './types.ts';

export type GltfLoadFn = (url: string) => Promise<GLTF>;

export interface GlbLoaderOptions {
  readonly assets: TownStageAssetResolver;
  readonly maxConcurrentGlbs?: number | undefined;
  readonly loadGltf?: GltfLoadFn | undefined;
}

interface MeshoptDecoderContract {
  readonly supported?: boolean;
  readonly ready?: Promise<void>;
}

const typedMeshoptDecoder = MeshoptDecoder as unknown as MeshoptDecoderContract;

function clampAndTagGltfResources(gltf: GLTF): void {
  gltf.scene.traverse((obj) => {
    if (!isMesh(obj)) return;
    obj.castShadow = false;
    obj.receiveShadow = false;
    getUserData(obj.geometry)['isSharedGlbAsset'] = true;

    const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
    for (const mat of mats) {
      getUserData(mat)['isSharedGlbAsset'] = true;

      if (mat instanceof THREE.MeshStandardMaterial || mat instanceof THREE.MeshPhysicalMaterial) {
        const maps = [mat.map, mat.bumpMap, mat.roughnessMap, mat.normalMap, mat.emissiveMap];
        for (const tex of maps) {
          if (!tex) continue;
          getUserData(tex)['isSharedGlbAsset'] = true;
          tex.anisotropy = 1;
        }
      } else if (mat instanceof THREE.MeshBasicMaterial && mat.map) {
        getUserData(mat.map)['isSharedGlbAsset'] = true;
        mat.map.anisotropy = 1;
      }
    }
  });
}

function disposeGltf(gltf: GLTF, closedBitmaps: Set<ImageBitmap>): void {
  gltf.scene.traverse((obj) => {
    if (!isMesh(obj)) return;
    obj.geometry.dispose();
    const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
    for (const mat of mats) {
      if (mat instanceof THREE.MeshStandardMaterial || mat instanceof THREE.MeshPhysicalMaterial) {
        disposeTextureSafely(mat.map, closedBitmaps);
        disposeTextureSafely(mat.bumpMap, closedBitmaps);
        disposeTextureSafely(mat.roughnessMap, closedBitmaps);
        disposeTextureSafely(mat.normalMap, closedBitmaps);
        disposeTextureSafely(mat.emissiveMap, closedBitmaps);
      } else if (mat instanceof THREE.MeshBasicMaterial) {
        disposeTextureSafely(mat.map, closedBitmaps);
      }
      mat.dispose();
    }
  });
}

export class GlbAssetLoader {
  private readonly assets: TownStageAssetResolver;
  private readonly maxConcurrent: number;
  private readonly loader: GLTFLoader | null;
  private readonly loadFn: GltfLoadFn;
  private readonly cache = new Map<string, GLTF>();
  private readonly inFlight = new Map<string, Promise<GLTF | null>>();
  private readonly failedAssets = new Set<string>();
  private readonly queue: Array<() => void> = [];
  private activeCount = 0;
  private peakCount = 0;
  private disposed = false;

  constructor(options: GlbLoaderOptions) {
    this.assets = options.assets;
    const requested = options.maxConcurrentGlbs ?? MOBILE_STAGE_LIMITS.maxConcurrentGlbs;
    this.maxConcurrent = Math.max(
      1,
      Math.min(MOBILE_STAGE_LIMITS.maxConcurrentGlbs, Math.floor(requested)),
    );
    if (options.loadGltf) {
      this.loader = null;
      this.loadFn = options.loadGltf;
    } else {
      const loader = new GLTFLoader();
      (loader as unknown as { setMeshoptDecoder(decoder: unknown): void }).setMeshoptDecoder(
        typedMeshoptDecoder,
      );
      this.loader = loader;
      this.loadFn = async (url: string) => {
        if (typedMeshoptDecoder.ready) {
          await typedMeshoptDecoder.ready;
        }
        return loader.loadAsync(url);
      };
    }
  }

  get defaultLoader(): GLTFLoader | null {
    return this.loader;
  }

  hasMeshoptDecoder(): boolean {
    if (!this.loader) return false;
    const stored = (this.loader as unknown as { meshoptDecoder?: unknown }).meshoptDecoder;
    return stored !== null && stored !== undefined;
  }

  get activeConcurrentLoads(): number {
    return this.activeCount;
  }

  get peakConcurrentLoads(): number {
    return this.peakCount;
  }

  get cachedCount(): number {
    return this.cache.size;
  }

  get(assetId: string): GLTF | null {
    return this.cache.get(assetId) ?? null;
  }

  has(assetId: string): boolean {
    return this.cache.has(assetId);
  }

  hasFailed(assetId: string): boolean {
    return this.failedAssets.has(assetId);
  }

  private acquireSlot(): Promise<void> {
    if (this.activeCount < this.maxConcurrent) {
      this.activeCount += 1;
      if (this.activeCount > this.peakCount) {
        this.peakCount = this.activeCount;
      }
      return Promise.resolve();
    }
    return new Promise<void>((resolve) => {
      this.queue.push(() => {
        this.activeCount += 1;
        if (this.activeCount > this.peakCount) {
          this.peakCount = this.activeCount;
        }
        resolve();
      });
    });
  }

  private releaseSlot(): void {
    this.activeCount = Math.max(0, this.activeCount - 1);
    const next = this.queue.shift();
    if (next) {
      next();
    }
  }

  private isDisposed(): boolean {
    return this.disposed;
  }

  loadOne(
    assetId: string,
    onError?: (assetId: string, error: unknown) => void,
  ): Promise<GLTF | null> {
    if (this.isDisposed()) {
      return Promise.resolve(null);
    }
    if (this.failedAssets.has(assetId)) {
      return Promise.resolve(null);
    }
    const cached = this.cache.get(assetId);
    if (cached) {
      return Promise.resolve(cached);
    }
    const pending = this.inFlight.get(assetId);
    if (pending) {
      return pending;
    }

    const promise = (async (): Promise<GLTF | null> => {
      await this.acquireSlot();
      if (this.isDisposed()) {
        this.releaseSlot();
        return null;
      }
      try {
        const url = this.assets(assetId);
        const gltf = await this.loadFn(url);
        if (this.isDisposed()) {
          disposeGltf(gltf, new Set());
          return null;
        }
        clampAndTagGltfResources(gltf);
        this.cache.set(assetId, gltf);
        return gltf;
      } catch (error: unknown) {
        if (!this.isDisposed()) {
          this.failedAssets.add(assetId);
          onError?.(assetId, error);
        }
        return null;
      } finally {
        this.releaseSlot();
        this.inFlight.delete(assetId);
      }
    })();

    this.inFlight.set(assetId, promise);
    return promise;
  }

  async preload(
    assetIds: readonly string[],
    onError?: (assetId: string, error: unknown) => void,
  ): Promise<void> {
    if (this.disposed || assetIds.length === 0) return;
    const unique = Array.from(new Set(assetIds)).filter(
      (id) => !this.cache.has(id) && !this.failedAssets.has(id),
    );
    if (unique.length === 0) return;
    await Promise.all(unique.map((id) => this.loadOne(id, onError)));
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    while (this.queue.length > 0) {
      const wake = this.queue.shift();
      wake?.();
    }
    this.inFlight.clear();
    this.failedAssets.clear();
    const closed = new Set<ImageBitmap>();
    for (const gltf of this.cache.values()) {
      disposeGltf(gltf, closed);
    }
    this.cache.clear();
  }
}
