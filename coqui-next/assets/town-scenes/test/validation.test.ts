import { makeTownRoomDoorway, parseTownRoomLayout } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  ACTIVE_TOWN_SCENE_IDS,
  convertTownRoom,
  EXTENDED_MODEL_CATALOG,
  FAMILY_HOUSE_ROOM_IDS,
  getTownScene,
  HELD_PROP_MAX_TRIANGLES,
  MOBILE_SCENE_GUARDRAILS,
  MODEL_CATALOG,
  PLAYER_MAX_BODY_HAIR_TRIANGLES,
  runDisconnectedBarrierCheck,
  STARTER_MODEL_CATALOG,
  TOWN_SCENES,
  type TownSceneDescriptor,
  validateSceneAssetBudget,
  validateSceneSpatialLayout,
  validateTownScene,
  type Vec3,
  vec3,
  type WorldBox3,
} from '../src/index.ts';
import { readRepoJson } from './repo.ts';

interface ProvenanceModel {
  readonly id: string;
  readonly triangles: number;
  readonly textures: readonly (readonly [number, number])[];
}

interface ProvenanceManifest {
  readonly models: readonly ProvenanceModel[];
  readonly extendedModels: readonly ProvenanceModel[];
}

interface AssetPipelineProfile {
  readonly models: Readonly<Record<string, { readonly input: 'spike' | 'original' }>>;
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
  it('matches the exact 73 spike starter and 29 extended IDs and preserves mobile limits', async () => {
    const provenance = await readRepoJson<ProvenanceManifest>(
      'coqui-next/assets/manifests/model-provenance.json',
    );
    const starterAssets = await readRepoJson<StarterAssetsManifest>(
      'coqui-next/assets/manifests/starter-assets.json',
    );
    const profile = await readRepoJson<AssetPipelineProfile>(
      'coqui-next/tools/asset-pipeline/profile.json',
    );
    const spikeIds = Object.entries(profile.models)
      .filter(([, model]) => model.input === 'spike')
      .map(([id]) => id);

    expect(provenance.models).toHaveLength(75);
    expect(starterAssets.modelCount).toBe(provenance.models.length);
    expect(spikeIds).toHaveLength(73);
    expect(Object.keys(STARTER_MODEL_CATALOG).sort()).toEqual(spikeIds.sort());
    expect(provenance.extendedModels).toHaveLength(29);
    expect(Object.keys(EXTENDED_MODEL_CATALOG).sort()).toEqual(
      provenance.extendedModels.map(({ id }) => id).sort(),
    );
    expect(Object.keys(MODEL_CATALOG)).toHaveLength(102);

    const provenanceById = new Map(provenance.models.map((model) => [model.id, model]));
    for (const [id, entry] of Object.entries(STARTER_MODEL_CATALOG)) {
      const model = provenanceById.get(id);
      if (model === undefined) throw new Error(`Missing starter provenance for ${id}`);
      expect(entry.triangles).toBe(model.triangles);
      const maxEdge = Math.max(...model.textures.flat());
      expect(entry.maxTextureEdge).toBe(maxEdge);
    }
    for (const entry of Object.values(MODEL_CATALOG)) {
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

  it('validates park_path and park_grounds with M18 reciprocal directional doorway overlays', async () => {
    const rawParkPath = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/park_path.json'),
    );
    const rawParkGrounds = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/park_grounds.json'),
    );

    const overlaidParkPath = {
      ...rawParkPath,
      doorways: [
        ...rawParkPath.doorways,
        makeTownRoomDoorway({
          id: 'door_to_park_grounds',
          targetKind: 'room',
          targetRoomId: 'park_grounds',
          x: 184,
          y: 260,
          w: 32,
          h: 52,
          direction: 'east',
          labelKey: 'sign_park_grounds',
        }),
      ],
    };
    const overlaidParkGrounds = {
      ...rawParkGrounds,
      doorways: [
        ...rawParkGrounds.doorways,
        makeTownRoomDoorway({
          id: 'door_to_park_path',
          targetKind: 'room',
          targetRoomId: 'park_path',
          x: 0,
          y: 260,
          w: 32,
          h: 52,
          direction: 'west',
          labelKey: 'sign_town_park',
        }),
      ],
    };

    const parkPathScene = convertTownRoom(overlaidParkPath);
    const parkGroundsScene = convertTownRoom(overlaidParkGrounds);

    for (const scene of [parkPathScene, parkGroundsScene]) {
      const spatial = validateSceneSpatialLayout(scene);
      const full = validateTownScene(scene);
      expect(spatial.issues, `spatial issues in ${scene.id}`).toEqual([]);
      expect(spatial.ok).toBe(true);
      expect(full.issues, `validation issues in ${scene.id}`).toEqual([]);
      expect(full.ok).toBe(true);

      const exitDoor = scene.doorways.find((d) => d.id === 'exit_to_town_map');
      expect(exitDoor).toMatchObject({
        id: 'exit_to_town_map',
        position: vec3(0, 0, 2.6),
        walkTo: vec3(0, 0, 2.34),
        arrival: vec3(0, 0, 2.2),
        isFrontThreshold: true,
      });
    }

    const toGroundsDoor = parkPathScene.doorways.find((d) => d.id === 'door_to_park_grounds');
    expect(toGroundsDoor).toMatchObject({
      id: 'door_to_park_grounds',
      position: vec3(3, 0, -0.35),
      rotationY: -Math.PI * 0.5,
      walkTo: vec3(2.58, 0, -0.35),
    });
    expect(toGroundsDoor?.arrival.x).toBeCloseTo(2.38, 6);
    expect(toGroundsDoor?.arrival.y).toBe(0);
    expect(toGroundsDoor?.arrival.z).toBe(-0.35);
    expect(toGroundsDoor?.isFrontThreshold).toBeUndefined();

    const toPathDoor = parkGroundsScene.doorways.find((d) => d.id === 'door_to_park_path');
    expect(toPathDoor).toMatchObject({
      id: 'door_to_park_path',
      position: vec3(-3, 0, -0.35),
      rotationY: Math.PI * 0.5,
      walkTo: vec3(-2.58, 0, -0.35),
    });
    expect(toPathDoor?.arrival.x).toBeCloseTo(-2.38, 6);
    expect(toPathDoor?.arrival.y).toBe(0);
    expect(toPathDoor?.arrival.z).toBe(-0.35);
    expect(toPathDoor?.isFrontThreshold).toBeUndefined();
  });

  it('keeps exit_to_town_map centered and validates opposite/additional park directional doorways', async () => {
    const rawParkPath = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/park_path.json'),
    );
    const rawParkGrounds = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/park_grounds.json'),
    );

    const parkPathScene = convertTownRoom({
      ...rawParkPath,
      doorways: [
        ...rawParkPath.doorways,
        makeTownRoomDoorway({
          id: 'door_west_trail',
          targetKind: 'room',
          targetRoomId: 'park_grounds',
          x: 0,
          y: 260,
          w: 32,
          h: 52,
          direction: 'west',
        }),
        makeTownRoomDoorway({
          id: 'door_south_gate',
          targetKind: 'townMap',
          x: 150,
          y: 340,
          w: 32,
          h: 40,
          direction: 'south',
        }),
      ],
    });
    const parkGroundsScene = convertTownRoom({
      ...rawParkGrounds,
      doorways: [
        ...rawParkGrounds.doorways,
        makeTownRoomDoorway({
          id: 'door_east_trail',
          targetKind: 'room',
          targetRoomId: 'park_path',
          x: 184,
          y: 260,
          w: 32,
          h: 52,
          direction: 'east',
        }),
      ],
    });

    for (const scene of [parkPathScene, parkGroundsScene]) {
      const spatial = validateSceneSpatialLayout(scene);
      expect(spatial.issues, `spatial issues in ${scene.id}`).toEqual([]);
      expect(spatial.ok).toBe(true);
      expect(scene.doorways.find((d) => d.id === 'exit_to_town_map')?.position).toEqual(
        vec3(0, 0, 2.6),
      );
    }
  });
});

function boxCenter(box: WorldBox3): Vec3 {
  return {
    x: (box.minX + box.maxX) * 0.5,
    y: (box.minY + box.maxY) * 0.5,
    z: (box.minZ + box.maxZ) * 0.5,
  };
}

function boxesOverlap3d(a: WorldBox3, b: WorldBox3, margin = 0): boolean {
  return (
    a.minX <= b.maxX + margin &&
    a.maxX >= b.minX - margin &&
    a.minY <= b.maxY + margin &&
    a.maxY >= b.minY - margin &&
    a.minZ <= b.maxZ + margin &&
    a.maxZ >= b.minZ - margin
  );
}

function intersectRayAabb(origin: Vec3, dir: Vec3, box: WorldBox3): number | null {
  let tMin = 0;
  let tMax = Number.POSITIVE_INFINITY;

  const axes: ReadonlyArray<readonly [number, number, number, number]> = [
    [origin.x, dir.x, box.minX, box.maxX],
    [origin.y, dir.y, box.minY, box.maxY],
    [origin.z, dir.z, box.minZ, box.maxZ],
  ];

  for (const [orig, d, minB, maxB] of axes) {
    if (Math.abs(d) < 1e-12) {
      if (orig < minB || orig > maxB) return null;
      continue;
    }
    const inv = 1 / d;
    let t0 = (minB - orig) * inv;
    let t1 = (maxB - orig) * inv;
    if (t0 > t1) {
      const tmp = t0;
      t0 = t1;
      t1 = tmp;
    }
    tMin = Math.max(tMin, t0);
    tMax = Math.min(tMax, t1);
    if (tMax < tMin) return null;
  }

  return tMax >= 0 ? tMin : null;
}

interface RayCollider {
  readonly id: string;
  readonly box: WorldBox3;
}

interface RayHit {
  readonly id: string;
  readonly t: number;
}

function castRayOrderedHits(
  origin: Vec3,
  target: Vec3,
  colliders: readonly RayCollider[],
): RayHit[] {
  const dx = target.x - origin.x;
  const dy = target.y - origin.y;
  const dz = target.z - origin.z;
  const len = Math.hypot(dx, dy, dz);
  expect(len).toBeGreaterThan(1e-6);
  const dir: Vec3 = { x: dx / len, y: dy / len, z: dz / len };

  const hits: RayHit[] = [];
  for (const collider of colliders) {
    const t = intersectRayAabb(origin, dir, collider.box);
    if (t !== null && t > 0) {
      hits.push({ id: collider.id, t });
    }
  }
  hits.sort((a, b) => a.t - b.t);
  return hits;
}

function getPortraitCameraPositions(
  scene: TownSceneDescriptor,
  viewport: readonly [number, number],
): ReadonlyArray<{ readonly label: string; readonly position: Vec3 }> {
  const [width, height] = viewport;
  const aspect = Math.max(0.4, width / height);
  const isPortrait = aspect < 1;
  const portraitBoost = isPortrait ? Math.min(1.88, Math.max(1.0, 0.92 / aspect)) : 1.0;
  expect(portraitBoost).toBe(1.88);

  const dist = 9.4 * portraitBoost;
  const camHeight = 7.4 * portraitBoost;
  const roomCenterX = (scene.walkBounds.minX + scene.walkBounds.maxX) * 0.5;
  const roomCenterZ = (scene.walkBounds.minZ + scene.walkBounds.maxZ) * 0.5;
  const look: Vec3 = { x: roomCenterX, y: 0.85, z: roomCenterZ - 0.25 };

  const overviewYaws: ReadonlyArray<readonly [string, number]> = [
    ['authored_yaw_0', 0],
    ['se', Math.PI / 4],
    ['sw', -Math.PI / 4],
    ['nw', -(3 * Math.PI) / 4],
    ['ne', (3 * Math.PI) / 4],
  ];

  const cameras: Array<{ readonly label: string; readonly position: Vec3 }> = [
    { label: `${String(width)}x${String(height)}:scene.camera`, position: scene.camera.position },
  ];
  for (const [corner, yaw] of overviewYaws) {
    cameras.push({
      label: `${String(width)}x${String(height)}:overview_${corner}`,
      position: {
        x: look.x + dist * Math.sin(yaw),
        y: look.y + camHeight,
        z: look.z + dist * Math.cos(yaw),
      },
    });
  }
  return cameras;
}

describe('Gate B (#1674) family_house_bedroom & family_house_patio hitbox regressions', () => {
  const MEASURED_BED_WIDTH = 1.5;
  const MEASURED_BED_BOLSTER_Y = 0.94;
  const MEASURED_BED_MATTRESS_Y = 0.79;
  const MEASURED_BED_LENGTH = 2.25;
  const MEASURED_BED_BOLSTER_MIN_Z = -2.85;
  const MEASURED_BED_BOLSTER_MAX_Z = -2.35;
  const MEASURED_PILLOW_SIZE = [0.54, 0.29, 0.5] as const;

  it('keeps bedroom_pillow flush on bedroom_bed_prop and ensures raycast hits pillow, bed, and night painting cleanly from all portrait cameras', () => {
    const bedroom = getTownScene('family_house_bedroom');
    expect(bedroom).not.toBeNull();
    if (bedroom === null) throw new Error('Missing family_house_bedroom');

    expect(validateSceneSpatialLayout(bedroom).ok).toBe(true);

    const bed = bedroom.props.find((p) => p.id === 'bedroom_bed_prop');
    const pillow = bedroom.props.find((p) => p.id === 'bedroom_pillow');
    const night = bedroom.props.find((p) => p.id === 'bedroom_night_painting');
    expect(bed).toBeDefined();
    expect(pillow).toBeDefined();
    expect(night).toBeDefined();
    if (bed === undefined || pillow === undefined || night === undefined) {
      throw new Error('Missing bedroom_bed_prop, bedroom_pillow, or bedroom_night_painting');
    }

    expect(bed.touchAreaId).toBe('ta_fh_bedroom_bed');
    expect(pillow.touchAreaId).toBe('ta_fh_bedroom_pillow');
    expect(night.touchAreaId).toBe('ta_fh_bedroom_night');

    expect(bed.hitBox.maxY).toBe(MEASURED_BED_BOLSTER_Y);
    expect(bed.hitBox.maxY).toBeGreaterThan(MEASURED_BED_MATTRESS_Y);
    expect(bed.hitBox.maxX - bed.hitBox.minX).toBeCloseTo(MEASURED_BED_WIDTH, 6);
    expect(bed.hitBox.maxZ - bed.hitBox.minZ).toBeCloseTo(MEASURED_BED_LENGTH, 6);

    expect(pillow.hitBox.minY).toBe(bed.hitBox.maxY);
    expect(pillow.hitBox.maxX - pillow.hitBox.minX).toBeCloseTo(MEASURED_PILLOW_SIZE[0], 6);
    expect(pillow.hitBox.maxY - pillow.hitBox.minY).toBeCloseTo(MEASURED_PILLOW_SIZE[1], 6);
    expect(pillow.hitBox.maxZ - pillow.hitBox.minZ).toBeCloseTo(MEASURED_PILLOW_SIZE[2], 6);
    expect(pillow.hitBox.minZ).toBeGreaterThanOrEqual(MEASURED_BED_BOLSTER_MIN_Z);
    expect(pillow.hitBox.maxZ).toBeLessThanOrEqual(MEASURED_BED_BOLSTER_MAX_Z);

    expect(bed.bounds3d).toEqual(bed.hitBox);
    expect(pillow.bounds3d).toEqual(pillow.hitBox);

    const colliders: RayCollider[] = bedroom.props
      .filter((p): p is typeof p & { readonly touchAreaId: string } => p.interactive && p.touchAreaId !== null)
      .map((p) => ({ id: p.touchAreaId, box: p.hitBox }));

    expect(bedroom.camera.supportsCornerTurn).toBe(false);

    const pillowCenter = boxCenter(pillow.hitBox);
    const bedCenter = boxCenter(bed.hitBox);
    const nightCenter = boxCenter(night.hitBox);

    for (const viewport of [
      [360, 800],
      [390, 844],
    ] as const) {
      for (const cam of getPortraitCameraPositions(bedroom, viewport)) {
        const pillowHits = castRayOrderedHits(cam.position, pillowCenter, colliders);
        expect(pillowHits[0]?.id, `${cam.label} pillow ray first hit`).toBe('ta_fh_bedroom_pillow');
        const bedHitOnPillowRay = pillowHits.find((h) => h.id === 'ta_fh_bedroom_bed');
        if (bedHitOnPillowRay !== undefined && pillowHits[0] !== undefined) {
          expect(pillowHits[0].t, `${cam.label} pillow strictly before bed`).toBeLessThan(
            bedHitOnPillowRay.t,
          );
        }

        const bedHits = castRayOrderedHits(cam.position, bedCenter, colliders);
        expect(bedHits[0]?.id, `${cam.label} bed ray first hit`).toBe('ta_fh_bedroom_bed');

        const nightHits = castRayOrderedHits(cam.position, nightCenter, colliders);
        expect(nightHits[0]?.id, `${cam.label} night painting ray first hit`).toBe(
          'ta_fh_bedroom_night',
        );
      }
    }

    const tapCameras: Array<{ readonly label: string; readonly position: Vec3 }> = [
      { label: 'scene.camera', position: bedroom.camera.position },
    ];
    for (const viewport of [
      [360, 800],
      [390, 844],
    ] as const) {
      const authored = getPortraitCameraPositions(bedroom, viewport).find((cam) =>
        cam.label.endsWith(':overview_authored_yaw_0'),
      );
      expect(authored).toBeDefined();
      if (authored !== undefined) {
        tapCameras.push(authored);
      }
    }

    const bolsterXs = [-2.05, -1.85, -1.55, -1.25, -1.05] as const;
    const mattressXs = [-2.05, -1.55, -1.05] as const;
    const mattressZs = [-2.05, -1.55, -1.05] as const;

    for (const cam of tapCameras) {
      for (const x of bolsterXs) {
        const hits = castRayOrderedHits(
          cam.position,
          vec3(x, MEASURED_BED_BOLSTER_Y, -2.6),
          colliders,
        );
        expect(
          ['ta_fh_bedroom_bed', 'ta_fh_bedroom_pillow'],
          `${cam.label} bolster (${String(x)}, ${String(MEASURED_BED_BOLSTER_Y)}, -2.6) first hit`,
        ).toContain(hits[0]?.id);
      }

      for (const z of mattressZs) {
        for (const x of mattressXs) {
          const hits = castRayOrderedHits(
            cam.position,
            vec3(x, MEASURED_BED_MATTRESS_Y, z),
            colliders,
          );
          expect(
            hits[0]?.id,
            `${cam.label} mattress (${String(x)}, ${String(MEASURED_BED_MATTRESS_Y)}, ${String(z)}) first hit`,
          ).toBe('ta_fh_bedroom_bed');
        }
      }
    }
  });

  it('keeps patio_friend_marker distinct from hermana and hits each cleanly from all portrait cameras', () => {
    const patio = getTownScene('family_house_patio');
    expect(patio).not.toBeNull();
    if (patio === null) throw new Error('Missing family_house_patio');

    expect(validateSceneSpatialLayout(patio).ok).toBe(true);

    const friendMarker = patio.props.find((p) => p.id === 'patio_friend_marker');
    const hermana = patio.npcs.find((n) => n.id === 'hermana');
    expect(friendMarker).toBeDefined();
    expect(hermana).toBeDefined();
    if (friendMarker === undefined || hermana === undefined) {
      throw new Error('Missing patio_friend_marker or hermana');
    }

    expect(friendMarker.touchAreaId).toBe('ta_fh_patio_friend');
    expect(friendMarker.itemId).toBe('item_friend');

    const hermanaAnchorBox: WorldBox3 = {
      minX: hermana.position.x,
      minY: hermana.position.y,
      minZ: hermana.position.z,
      maxX: hermana.position.x,
      maxY: hermana.position.y,
      maxZ: hermana.position.z,
    };
    expect(boxesOverlap3d(friendMarker.bounds3d, hermanaAnchorBox, 0.2)).toBe(false);

    const hermanaActorBox: WorldBox3 = {
      minX: hermana.position.x - 0.31,
      minY: 0,
      minZ: hermana.position.z - 0.31,
      maxX: hermana.position.x + 0.31,
      maxY: 1.56,
      maxZ: hermana.position.z + 0.31,
    };
    expect(boxesOverlap3d(friendMarker.bounds3d, hermanaActorBox, 0.2)).toBe(false);

    const colliders: RayCollider[] = [
      ...patio.props
        .filter((p): p is typeof p & { readonly touchAreaId: string } => p.interactive && p.touchAreaId !== null)
        .map((p) => ({ id: p.touchAreaId, box: p.hitBox })),
      { id: 'npc:hermana', box: hermanaActorBox },
    ];

    const friendCenter = boxCenter(friendMarker.hitBox);
    const hermanaCenter: Vec3 = { x: hermana.position.x, y: 0.78, z: hermana.position.z };

    for (const viewport of [
      [360, 800],
      [390, 844],
    ] as const) {
      for (const cam of getPortraitCameraPositions(patio, viewport)) {
        const friendHits = castRayOrderedHits(cam.position, friendCenter, colliders);
        expect(friendHits[0]?.id, `${cam.label} friend ray first hit`).toBe('ta_fh_patio_friend');

        const hermanaHits = castRayOrderedHits(cam.position, hermanaCenter, colliders);
        expect(hermanaHits[0]?.id, `${cam.label} hermana ray first hit`).toBe('npc:hermana');
      }
    }
  });
});
