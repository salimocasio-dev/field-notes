// Browser-side asset resolution and decode accounting for the Family House proof (D2-D4).
// The proof never changes production code: it feeds the real stage its own `assets` resolver, its
// own `loadGltf` and a rewritten copy of each scene descriptor.
import * as THREE from 'three';
import { MeshoptDecoder } from 'three/examples/jsm/libs/meshopt_decoder.module.js';
import { GLTFLoader, type GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import type { TownSceneDescriptor } from '@coqui/town-stage';
import type { AssetMode } from './proof-cases.ts';

export interface HouseActor { readonly id: string; readonly role: string; readonly clips: readonly string[]; readonly triangles: number }
export interface HouseMotionRef { readonly id: string; readonly duration: number }
export interface HouseRoomPlacements { readonly id: string; readonly placements: Readonly<Record<string, number>> }
export interface HouseProfile {
  readonly actors: readonly HouseActor[];
  readonly motions: readonly HouseMotionRef[];
  readonly rooms: readonly HouseRoomPlacements[];
  readonly cues: Readonly<Record<string, readonly string[]>>;
}

export interface DecodeRecord {
  readonly model: string;
  readonly source: 'starter' | 'enhanced';
  ok: boolean;
  failed: string | null;
  meshopt: boolean;
  triangles: number;
  maxTextureEdge: number;
}

export interface AssetKit {
  readonly mode: AssetMode;
  readonly profile: HouseProfile | null;
  readonly records: Map<string, DecodeRecord>;
  /** Ids the stage asked for that this mode has no model for (it falls back to procedural/character art). */
  readonly missing: Set<string>;
  readonly requested: Set<string>;
  /** The model names behind those requests (the enhanced name for a dressed body), which is what must decode. */
  readonly requestedNames: Set<string>;
  readonly assets: (id: string) => string;
  readonly loadGltf: (url: string) => Promise<GLTF>;
  /** Concurrent `loadGltf` calls counted here, independently of the stage's own counter. */
  readonly loads: { inflight: number; peak: number };
  readonly rewriteScene: (scene: TownSceneDescriptor) => TownSceneDescriptor;
  readonly expectedModels: (roomId: string, bodyId: string | null, hairId: string | null) => readonly string[];
  readonly isMissingError: (detail: string) => boolean;
}

async function fetchJson<T>(path: string): Promise<T | null> {
  const response = await fetch(path);
  if (!response.ok || response.headers.get('X-QA-House-Build') === 'unavailable') return null;
  return await response.json() as T;
}

export async function loadHouseProfile(): Promise<{ profile: HouseProfile; models: ReadonlySet<string>; motion: ReadonlySet<string> } | null> {
  const profile = await fetchJson<HouseProfile>('/qa-house/house-profile.json');
  const index = await fetchJson<{ models: string[]; motion: string[] }>('/qa-house-index');
  if (!profile || !index) return null;
  return { profile, models: new Set(index.models), motion: new Set(index.motion) };
}

function measure(gltf: GLTF) {
  let triangles = 0;
  let maxTextureEdge = 0;
  const seen = new Set<THREE.Texture>();
  gltf.scene.traverse((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    const geometry = node.geometry as THREE.BufferGeometry;
    triangles += (geometry.index ? geometry.index.count : geometry.getAttribute('position').count) / 3;
    const materials = Array.isArray(node.material) ? node.material : [node.material];
    for (const material of materials as THREE.Material[]) {
      for (const value of Object.values(material)) {
        if (!(value instanceof THREE.Texture)) continue;
        const texture = value as unknown as THREE.Texture;
        if (seen.has(texture)) continue;
        seen.add(texture);
        const image = texture.image as { width?: number; height?: number } | null;
        maxTextureEdge = Math.max(maxTextureEdge, image?.width ?? 0, image?.height ?? 0);
      }
    }
  });
  const used = (gltf.parser.json as { extensionsUsed?: string[] }).extensionsUsed ?? [];
  return { triangles, maxTextureEdge, meshopt: used.includes('EXT_meshopt_compression') };
}

/**
 * Builds the resolver, loader and descriptor rewrite for one asset mode.
 * - procedural: no inventory, every model is missing, the stage draws its own fallback art.
 * - starter: GLBs served from COQUI_QA_MODELS (`/qa-model`); an id without a file is counted missing.
 * - enhanced: the private house build, resolved only through `house-profile.json` (D3).
 */
export function createAssetKit(
  mode: AssetMode, starter: ReadonlySet<string>, house: Awaited<ReturnType<typeof loadHouseProfile>>,
): AssetKit {
  if (mode === 'enhanced' && !house) throw new Error('enhanced mode needs COQUI_HOUSE_TEST_BUILD');
  const profile = mode === 'enhanced' ? house?.profile ?? null : null;
  const buildModels = house?.models ?? new Set<string>();
  const records = new Map<string, DecodeRecord>();
  const missing = new Set<string>();
  const requested = new Set<string>();
  const requestedNames = new Set<string>();
  const kidBodies = new Map((profile?.actors ?? []).filter((actor) => actor.role === 'kid')
    .map((actor) => [actor.id.replace(/^house_/, ''), actor.id]));
  const byRole = new Map((profile?.actors ?? []).filter((actor) => actor.role !== 'kid').map((actor) => [actor.role, actor.id]));
  const loader = new GLTFLoader();
  loader.setMeshoptDecoder(MeshoptDecoder);

  function enhancedName(id: string): string {
    const animal = byRole.get(id);
    if (animal) return animal;
    const body = /^(body_[a-z_]+?)_walking$/.exec(id)?.[1];
    return (body ? kidBodies.get(body) : undefined) ?? id;
  }

  function assets(id: string): string {
    requested.add(id);
    requestedNames.add(mode === 'enhanced' ? enhancedName(id) : id);
    if (mode === 'enhanced') {
      const name = enhancedName(id);
      if (buildModels.has(name)) return `/qa-house/models/${name}.glb`;
    } else if (mode === 'starter' && starter.has(id)) {
      return `/qa-model/${id}.glb`;
    }
    missing.add(id);
    throw new Error('no local model');
  }

  const loads = { inflight: 0, peak: 0 };
  async function loadGltf(url: string): Promise<GLTF> {
    loads.inflight += 1;
    loads.peak = Math.max(loads.peak, loads.inflight);
    try {
      return await decode(url);
    } finally {
      loads.inflight -= 1;
    }
  }

  async function decode(url: string): Promise<GLTF> {
    const model = /([a-z0-9_]+)\.glb$/.exec(url)?.[1] ?? url;
    const record: DecodeRecord = {
      model, source: url.startsWith('/qa-house/') ? 'enhanced' : 'starter', ok: false, failed: null,
      meshopt: false, triangles: 0, maxTextureEdge: 0,
    };
    records.set(url, record);
    try {
      await MeshoptDecoder.ready;
      const gltf = await loader.loadAsync(url);
      const measured = measure(gltf);
      // Every texture the file carries, drawn or not, counts toward the 512 px limit (not only those on a mesh's material slot).
      const textures = await gltf.parser.getDependencies('texture') as (THREE.Texture | null)[];
      for (const texture of textures) {
        const image = texture?.image as { width?: number; height?: number } | null | undefined;
        measured.maxTextureEdge = Math.max(measured.maxTextureEdge, image?.width ?? 0, image?.height ?? 0);
      }
      Object.assign(record, measured, { ok: true });
      return gltf;
    } catch (error) {
      record.failed = String(error);
      throw error;
    }
  }

  // Dressed family actors share body ids with other people (the porch Abuela and the kitchen Abuela
  // both ask for a cardigan body; Sofia asks for the player's default body), so the id alone cannot
  // pick the enhanced model. The harness rewrites its own copy of each descriptor by NPC role.
  function rewriteScene(scene: TownSceneDescriptor): TownSceneDescriptor {
    if (mode !== 'enhanced') return scene;
    return {
      ...scene,
      npcs: scene.npcs.map((npc) => {
        const dressed = byRole.get(npc.npcId);
        return dressed && buildModels.has(dressed) ? { ...npc, bodyModelId: dressed } : npc;
      }),
    };
  }

  function expectedModels(roomId: string, bodyId: string | null, hairId: string | null): readonly string[] {
    if (!profile) return [];
    const room = profile.rooms.find((entry) => entry.id === roomId);
    const player = bodyId ? [enhancedName(bodyId)] : [];
    return [...Object.keys(room?.placements ?? {}), ...player, ...hairId ? [hairId] : []];
  }

  const isMissingError = (detail: string) => [...missing].some((id) => detail.includes(`"${id}"`));
  return { mode, profile, records, missing, requested, requestedNames, assets, loadGltf, loads, rewriteScene, expectedModels, isMissingError };
}

export interface DecodeSummary {
  readonly mode: AssetMode;
  readonly expected: number;
  readonly decoded: number;
  readonly decodedModels: readonly string[];
  readonly missing: readonly string[];
  readonly failed: readonly string[];
  readonly notDecodedExpected: readonly string[];
  readonly notMeshopt: readonly string[];
  readonly maxTextureEdge: number;
  /** The largest texture of each decoded model (every texture the file carries). */
  readonly textureEdges: readonly { readonly model: string; readonly maxTextureEdge: number }[];
  readonly decodedTriangles: number;
  readonly requested: number;
  readonly requestedModels: readonly string[];
  readonly loaderPeak: number;
}

export function summarizeDecodes(kit: AssetKit, expected: readonly string[]): DecodeSummary {
  const records = [...kit.records.values()];
  const decodedNames = new Set(records.filter((record) => record.ok).map((record) => record.model));
  const failed = records.filter((record) => !record.ok && record.failed !== null).map((record) => record.model);
  const expectedUnique = [...new Set(expected)];
  return {
    mode: kit.mode, expected: expectedUnique.length, decoded: decodedNames.size,
    decodedModels: [...decodedNames].sort(), missing: [...kit.missing].sort(),
    failed: failed.sort(),
    notDecodedExpected: expectedUnique.filter((name) => !decodedNames.has(name)).sort(),
    notMeshopt: kit.mode === 'enhanced'
      ? records.filter((record) => record.ok && !record.meshopt).map((record) => record.model).sort() : [],
    maxTextureEdge: Math.max(0, ...records.map((record) => record.maxTextureEdge)),
    textureEdges: records.filter((record) => record.ok).map((record) => ({ model: record.model, maxTextureEdge: record.maxTextureEdge })),
    decodedTriangles: records.reduce((sum, record) => sum + record.triangles, 0),
    requested: kit.requested.size, requestedModels: [...kit.requestedNames].sort(), loaderPeak: kit.loads.peak,
  };
}
