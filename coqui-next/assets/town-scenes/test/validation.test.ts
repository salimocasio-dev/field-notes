import { describe, expect, it } from 'vitest';
import {
  ACTIVE_TOWN_SCENE_IDS,
  FAMILY_HOUSE_ROOM_IDS,
  getTownScene,
  HELD_PROP_MAX_TRIANGLES,
  MOBILE_SCENE_GUARDRAILS,
  MODEL_CATALOG,
  PLAYER_MAX_BODY_HAIR_TRIANGLES,
  runDisconnectedBarrierCheck,
  STARTER_MODEL_CATALOG,
  TOWN_SCENES,
  validateSceneAssetBudget,
  validateSceneSpatialLayout,
  validateTownScene,
  vec3,
} from '../src/index.ts';
import { readRepoJson } from './repo.ts';

interface ProvenanceModel {
  readonly id: string;
  readonly triangles: number;
  readonly textures: readonly (readonly [number, number])[];
}

interface ProvenanceManifest {
  readonly models: readonly ProvenanceModel[];
}

interface StarterAssetsManifest {
  readonly modelCount: number;
  readonly mobile: {
    readonly maxDevicePixelRatio: number;
    readonly shadowMapEnabled: boolean;
    readonly floatPmremEnabled: boolean;
    readonly maxConcurrentGlbs: number;
    readonly maxVisibleTriangles: number;
    readonly maxTextureEdge: number;
  };
  readonly rooms: ReadonlyArray<{
    readonly id: string;
    readonly playerTriangles: number;
    readonly heldPropTriangles: number;
  }>;
}

describe('Model catalog provenance & scene spatial/asset-budget validation', () => {
  it('matches all 75 starter models and mobile limits against model-provenance.json & starter-assets.json', async () => {
    const provenance = await readRepoJson<ProvenanceManifest>(
      'coqui-next/assets/manifests/model-provenance.json',
    );
    const starterAssets = await readRepoJson<StarterAssetsManifest>(
      'coqui-next/assets/manifests/starter-assets.json',
    );

    expect(Object.keys(STARTER_MODEL_CATALOG)).toHaveLength(starterAssets.modelCount);
    expect(provenance.models).toHaveLength(75);
    expect(Object.keys(MODEL_CATALOG)).toHaveLength(104);

    for (const model of provenance.models) {
      const entry = STARTER_MODEL_CATALOG[model.id];
      expect(entry).toBeDefined();
      if (entry === undefined) continue;
      expect(entry.triangles).toBe(model.triangles);
      const maxEdge = Math.max(...model.textures.flat());
      expect(entry.maxTextureEdge).toBe(maxEdge);
      expect(entry.maxTextureEdge).toBeLessThanOrEqual(starterAssets.mobile.maxTextureEdge);
    }

    const refRoom = starterAssets.rooms[0];
    expect(refRoom).toBeDefined();
    if (refRoom !== undefined) {
      expect(PLAYER_MAX_BODY_HAIR_TRIANGLES).toBe(refRoom.playerTriangles);
      expect(HELD_PROP_MAX_TRIANGLES).toBe(refRoom.heldPropTriangles);
    }

    expect(MOBILE_SCENE_GUARDRAILS.maxDevicePixelRatio).toBe(starterAssets.mobile.maxDevicePixelRatio);
    expect(MOBILE_SCENE_GUARDRAILS.shadowMapEnabled).toBe(starterAssets.mobile.shadowMapEnabled);
    expect(MOBILE_SCENE_GUARDRAILS.floatPmremEnabled).toBe(starterAssets.mobile.floatPmremEnabled);
    expect(MOBILE_SCENE_GUARDRAILS.maxConcurrentGlbs).toBe(starterAssets.mobile.maxConcurrentGlbs);
    expect(MOBILE_SCENE_GUARDRAILS.maxVisibleTriangles).toBe(starterAssets.mobile.maxVisibleTriangles);
    expect(MOBILE_SCENE_GUARDRAILS.maxTextureEdge).toBe(starterAssets.mobile.maxTextureEdge);
  });

  it('passes disconnected barrier self-check and validates all 23 active rooms with 0 issues', () => {
    expect(runDisconnectedBarrierCheck()).toBe(true);
    expect(ACTIVE_TOWN_SCENE_IDS).toHaveLength(23);

    for (const sceneId of ACTIVE_TOWN_SCENE_IDS) {
      const scene = TOWN_SCENES[sceneId];
      expect(scene).toBeDefined();
      if (scene === undefined) continue;

      const result = validateTownScene(scene);
      expect(result.spatial.issues, `spatial issues in ${sceneId}`).toEqual([]);
      expect(result.budget.issues, `budget issues in ${sceneId}`).toEqual([]);
      expect(result.ok, `scene ${sceneId} failed validation`).toBe(true);
      expect(result.budget.report.totalVisibleTriangles).toBeLessThanOrEqual(50_000);
      expect(result.budget.report.estimatedDrawCalls).toBeLessThanOrEqual(60);
    }

    for (const fhId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = getTownScene(fhId);
      expect(scene).not.toBeNull();
      if (scene === null) continue;
      const budget = validateSceneAssetBudget(scene);
      for (const usage of budget.report.models) {
        expect(usage.pack, `${fhId} model ${usage.modelId} must be starter`).toBe('starter');
      }
    }
  });

  it('rejects planted spatial & asset-budget fault injections', () => {
    const base = getTownScene('family_house_bedroom');
    expect(base).not.toBeNull();
    if (base === null) throw new Error('Missing family_house_bedroom');

    // 1. Floor obstacle overlap
    const overlapObs = validateSceneSpatialLayout({
      ...base,
      obstacles: [
        ...base.obstacles,
        { id: 'planted_overlap', minX: -2.0, maxX: -1.0, minZ: -2.0, maxZ: -1.0 },
      ],
    });
    expect(overlapObs.ok).toBe(false);
    expect(overlapObs.issues.some((i) => i.code === 'E_SPATIAL_OVERLAP')).toBe(true);

    // 2. Same-surface prop 3D overlap
    const firstSurfaceProp = base.props.find((p) => p.surfaceGroup === 'bedroom_nightstand');
    expect(firstSurfaceProp).toBeDefined();
    if (firstSurfaceProp !== undefined) {
      const surfaceOverlap = validateSceneSpatialLayout({
        ...base,
        props: [
          ...base.props,
          {
            ...firstSurfaceProp,
            id: 'planted_surface_collider',
            touchAreaId: 'ta_planted_collider',
          },
        ],
      });
      expect(surfaceOverlap.ok).toBe(false);
      expect(surfaceOverlap.issues.some((i) => i.code === 'E_SURFACE_OVERLAP')).toBe(true);
    }

    // 3. Blocked spawn
    const blockedSpawn = validateSceneSpatialLayout({
      ...base,
      spawn: vec3(-1.55, 0, -1.85),
    });
    expect(blockedSpawn.ok).toBe(false);
    expect(blockedSpawn.issues.some((i) => i.code === 'E_SPAWN_BLOCKED')).toBe(true);

    // 4. Unreachable doorway/prop walkTo
    const firstProp = base.props[0];
    expect(firstProp).toBeDefined();
    if (firstProp !== undefined) {
      const unreachable = validateSceneSpatialLayout({
        ...base,
        props: [
          {
            ...firstProp,
            walkTo: vec3(-1.55, 0, -1.85),
          },
          ...base.props.slice(1),
        ],
      });
      expect(unreachable.ok).toBe(false);
      expect(unreachable.issues.some((i) => i.code === 'E_UNREACHABLE_TARGET')).toBe(true);
    }

    // 5. >50,000 visible triangles
    const overTris = validateSceneAssetBudget({
      ...base,
      estimatedArchitectureTriangles: 48_000,
    });
    expect(overTris.ok).toBe(false);
    expect(overTris.issues.some((i) => i.code === 'E_TRIANGLE_BUDGET')).toBe(true);

    // 6. >60 draw calls
    const overDrawCalls = validateSceneAssetBudget({
      ...base,
      estimatedArchitectureDrawCalls: 55,
    });
    expect(overDrawCalls.ok).toBe(false);
    expect(overDrawCalls.issues.some((i) => i.code === 'E_DRAW_CALL_BUDGET')).toBe(true);

    // 7. Mobile guardrail violation
    const badGuardrails = validateSceneAssetBudget({
      ...base,
      guardrails: {
        ...base.guardrails,
        shadowMapEnabled: true,
        maxDevicePixelRatio: 2.0,
      },
    });
    expect(badGuardrails.ok).toBe(false);
    expect(badGuardrails.issues.some((i) => i.code === 'E_MOBILE_GUARDRAIL')).toBe(true);

    // 8. Unknown model ID
    const unknownModel = validateSceneAssetBudget({
      ...base,
      props: [
        ...base.props,
        {
          id: 'planted_unknown_prop',
          touchAreaId: null,
          itemId: null,
          modelId: 'prop_nonexistent_model',
          displayKind: 'glb',
          position: vec3(1.0, 0, 1.0),
          rotationY: 0,
          bounds3d: { minX: 0.8, minY: 0, minZ: 0.8, maxX: 1.2, maxY: 0.5, maxZ: 1.2 },
          hitBox: { minX: 0.8, minY: 0, minZ: 0.8, maxX: 1.2, maxY: 0.5, maxZ: 1.2 },
          walkTo: null,
          faceTarget: vec3(1.0, 0.25, 1.0),
          interactive: false,
        },
      ],
    });
    expect(unknownModel.ok).toBe(false);
    expect(unknownModel.issues.some((i) => i.code === 'E_UNKNOWN_MODEL')).toBe(true);
  });
});
