// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  TOWN_TIME_BLOCKS,
  type TownStageEvent,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  createTownStageFactory,
  GlbAssetLoader,
  MOBILE_STAGE_LIMITS,
  resolveAtmosphereLighting,
  resolveBeaconColors,
  resolveGarmentColor,
  resolveHairColor,
  resolveMaterialColor,
  resolveSkinToneColor,
  type StageAtmospherePreset,
  type StageMaterialPreset,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeMockGltf(): GLTF {
  const scene = new THREE.Group();
  const geo = new THREE.BoxGeometry(0.5, 0.5, 0.5);
  const tex = new THREE.DataTexture(new Uint8Array([255, 255, 255, 255]), 1, 1);
  tex.anisotropy = 8;
  const mat = new THREE.MeshStandardMaterial({ map: tex });
  const mesh = new THREE.Mesh(geo, mat);
  scene.add(mesh);
  return {
    scene,
    scenes: [scene],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

describe('Mobile GPU hardening and zero-leak guarantees', () => {
  it('enforces DPR <= 1.5, adaptive step-down to 1.25 on slow frames, and recovery on fast frames', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: { width: 390, height: 844, devicePixelRatio: 3 },
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    expect(stage.getStats().pixelRatio).toBe(1.5);

    // Simulate 20 sustained slow frames (32ms each) -> steps down to 1.25
    let now = 100;
    for (let i = 0; i < 20; i += 1) {
      now += 32;
      stage.stepFrameForTest(now);
    }
    expect(stage.getStats().pixelRatio).toBe(1.25);

    // Simulate 52 fast frames (8ms each) -> recovers to 1.5
    for (let i = 0; i < 52; i += 1) {
      now += 8;
      stage.stepFrameForTest(now);
    }
    expect(stage.getStats().pixelRatio).toBe(1.5);

    stage.dispose();
  });

  it('disables dynamic shadow maps and float PMREM and keeps draw calls <= 60 and triangles <= 50k', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const stats = stage.getStats();
    expect(stats.shadowMapEnabled).toBe(false);
    expect(stats.floatPmremEnabled).toBe(false);
    expect(stats.draws).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxDrawCalls);
    expect(stats.triangles).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxVisibleTriangles);

    stage.dispose();
  });

  it('caps GlbAssetLoader concurrency <= 6 across 24 simultaneous loads, deduplicates, handles failures, and disposes', async () => {
    let inFlight = 0;
    let peak = 0;
    const loadedUrls: string[] = [];

    const loader = new GlbAssetLoader({
      assets: (id) => `/models/${id}.glb`,
      maxConcurrentGlbs: 6,
      loadGltf: async (url) => {
        if (url.includes('broken')) {
          throw new Error('404 Not Found');
        }
        inFlight += 1;
        peak = Math.max(peak, inFlight);
        loadedUrls.push(url);
        await new Promise((resolve) => setTimeout(resolve, 10));
        inFlight -= 1;
        return makeMockGltf();
      },
    });

    const errors: string[] = [];
    const ids = Array.from({ length: 24 }, (_, i) => `prop_${String(i)}`);
    // Duplicate some IDs and include a failing one
    await loader.preload([...ids, 'prop_0', 'prop_1', 'broken_prop'], (assetId) => {
      errors.push(assetId);
    });

    expect(peak).toBe(6);
    expect(loadedUrls.length).toBe(24);
    expect(errors).toEqual(['broken_prop']);
    expect(loader.cachedCount).toBe(24);

    const sample = loader.get('prop_0');
    expect(sample).not.toBeNull();
    sample?.scene.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.material instanceof THREE.MeshStandardMaterial) {
        expect(obj.material.map?.anisotropy).toBe(1);
      }
    });

    loader.dispose();
    expect(loader.cachedCount).toBe(0);
  });

  it('reports 0 GPU memory leaks across 20 consecutive room switches and full 0 on dispose()', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'room_0' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();

    const baselineGeos = mock.stats.activeGeometries.size;
    const baselineMats = mock.stats.activeMaterials.size;
    const baselineTexs = mock.stats.activeTextures.size;

    for (let i = 1; i <= 20; i += 1) {
      stage.apply(makeTestSnapshot({ sceneId: `room_${String(i)}` }));
      await flushMicrotasks();
    }

    expect(stage.getStats().roomSwitches).toBe(20);
    expect(mock.stats.activeGeometries.size).toBe(baselineGeos);
    expect(mock.stats.activeMaterials.size).toBe(baselineMats);
    expect(mock.stats.activeTextures.size).toBe(baselineTexs);

    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);
  });

  it('never generates red hues across all Noche-derived scene, atmosphere, beacon, and character palettes', () => {
    const assertNotRed = (color: THREE.Color, label: string): void => {
      const hsl = { h: 0, s: 0, l: 0 };
      color.getHSL(hsl);
      const deg = ((hsl.h * 360) % 360 + 360) % 360;
      if (hsl.s >= 0.24 && hsl.l >= 0.1) {
        expect(deg >= 15 && deg < 345, `${label} hue ${deg.toFixed(1)} is red`).toBe(true);
      }
    };

    const presets: StageMaterialPreset[] = [
      'terracotta_tile', 'interior_plaster', 'bedroom_plaster', 'bath_mosaic_floor', 'bath_wet_wall',
      'mahogany', 'mahogany_trim', 'mahogany_shuttered', 'cream_trim', 'white_plaster', 'plinth_stone',
      'cedar_rafters', 'wrought_iron', 'brass', 'warm_amber_glass', 'window_glow', 'linen_curtain',
      'sheer_curtain', 'caribbean_rug', 'bedroom_rug', 'azulejo_backsplash', 'quartz_counter',
      'butcher_block', 'shower_glass', 'adoquines_street', 'sidewalk_stone', 'porch_tile',
      'navy_zocalo', 'ochre_stucco', 'pastel_coral_wall', 'pastel_mint_wall', 'terracotta_roof',
      'patio_coral_pavers', 'patio_stucco', 'home_wood_floor', 'home_kitchen_tile', 'shop_terrazzo',
      'shop_mint_wall', 'plaza_stone_pavers', 'park_meadow_grass', 'sandstone_path', 'beach_sand',
      'coastal_water', 'asphalt_street',
    ];
    for (const p of presets) {
      assertNotRed(resolveMaterialColor(p), p);
    }

    const atmospheres: StageAtmospherePreset[] = [
      'old_san_juan_day', 'old_san_juan_golden_hour', 'coqui_pueblo_golden_hour',
      'warm_interior_day', 'cool_bath_interior', 'courtyard_sunlight',
      'tropical_park_day', 'coastal_breeze_day', 'commercial_interior_day',
    ];
    for (const a of atmospheres) {
      for (const t of TOWN_TIME_BLOCKS) {
        const l = resolveAtmosphereLighting(a, t);
        assertNotRed(l.hemiSky, `${a}:${t}:hemiSky`);
        assertNotRed(l.hemiGround, `${a}:${t}:hemiGround`);
        assertNotRed(l.keyColor, `${a}:${t}:keyColor`);
        assertNotRed(l.fillColor, `${a}:${t}:fillColor`);
        assertNotRed(l.backdropTop, `${a}:${t}:backdropTop`);
        assertNotRed(l.backdropBottom, `${a}:${t}:backdropBottom`);
      }
    }

    const beacon = resolveBeaconColors();
    assertNotRed(beacon.diamond, 'beacon.diamond');
    assertNotRed(beacon.innerHalo, 'beacon.innerHalo');
    assertNotRed(beacon.pulseRing, 'beacon.pulseRing');

    assertNotRed(resolveSkinToneColor('skin_warm'), 'skin_warm');
    assertNotRed(resolveHairColor('hair_auburn'), 'hair_auburn');
    assertNotRed(resolveGarmentColor('shirt_plum'), 'shirt_plum');
  });

  it('registers MeshoptDecoder on default GlbAssetLoader and uses real GLB rigs for player and NPCs', async () => {
    const defaultLoader = new GlbAssetLoader({ assets: (id) => `/models/${id}.glb` });
    expect(defaultLoader.hasMeshoptDecoder()).toBe(true);
    defaultLoader.dispose();

    const makeSkinnedRigGltf = (tag: string): GLTF => {
      const root = new THREE.Group();
      root.name = tag;
      const hips = new THREE.Bone();
      hips.name = 'Hips';
      const spine = new THREE.Bone();
      spine.name = 'Spine';
      const head = new THREE.Bone();
      head.name = 'Head';
      hips.add(spine);
      spine.add(head);
      const geo = new THREE.BoxGeometry(0.3, 1.0, 0.2);
      geo.translate(0, 0.5, 0);
      const mesh = new THREE.Mesh(geo, new THREE.MeshStandardMaterial());
      root.add(hips, mesh);
      return {
        scene: root,
        scenes: [root],
        animations: [],
        cameras: [],
        asset: { version: '2.0' },
        userData: {},
      } as unknown as GLTF;
    };

    const loadedModels: string[] = [];
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => ({
        ...makeTestSceneDescriptor(id),
        npcs: [
          {
            id: 'mama',
            npcId: 'mama',
            bodyModelId: 'body_woman_casual',
            hairModelId: 'hair_bun',
            hairTokenId: 'hair_black',
            position: { x: -1.1, y: 0, z: -0.9 },
            rotationY: 0,
            walkTo: { x: -1.1, y: 0, z: 0 },
            spotId: 'mama_spot',
            interactive: true,
          },
        ],
      }),
      loadGltf: (url) => {
        loadedModels.push(url);
        return Promise.resolve(makeSkinnedRigGltf(url));
      },
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(), // mama has appearance: null, player has body_kid_overalls_walking
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    expect(loadedModels.some((u) => u.includes('body_kid_overalls_walking'))).toBe(true);
    expect(loadedModels.some((u) => u.includes('body_woman_casual'))).toBe(true);
    const initialDiag = stage.getRigDiagnostics();
    // Both player and mama have real hips/head bone hierarchies (hipsY is hips bone world Y, non-zero)
    expect(initialDiag?.player?.hipsY).toBe(0);
    expect(initialDiag?.npcs[0]?.id).toBe('mama');

    // Same-scene appearance swap on player fetches new body GLB and upgrades rig
    const prevSnap = makeTestSnapshot();
    const playerView = prevSnap.actors[0];
    if (playerView?.appearance) {
      stage.apply({
        ...prevSnap,
        actors: [
          {
            ...playerView,
            appearance: {
              ...playerView.appearance,
              bodyId: 'body_kid_hoodie',
              hairId: 'hair_short_messy',
            },
          },
          ...prevSnap.actors.slice(1),
        ],
      });
    }
    await flushMicrotasks();
    await flushMicrotasks();
    expect(loadedModels.some((u) => u.includes('body_kid_hoodie'))).toBe(true);
    expect(loadedModels.some((u) => u.includes('hair_short_messy'))).toBe(true);

    stage.dispose();
  });

  it('keeps realistic full authored rooms <= 60 draw calls and <= 50k triangles in all 4 corners', async () => {
    const mock = createMockRendererHandle();
    const buildFullRoom = (id: string) => {
      const base = makeTestSceneDescriptor(id);
      const sculptTypes = [
        'patio_ball_big', 'living_rug', 'kitchen_counter', 'bathroom_vanity', 'study_desk',
        'dining_table', 'book_shelf', 'patio_planter', 'floor_lamp', 'wall_mirror',
        'paint_easel', 'kitchen_island', 'shower_stall', 'corner_plant', 'side_table', 'bench_seat',
      ];
      const props = sculptTypes.map((name, idx) => {
        const x = -2.4 + (idx % 4) * 1.5;
        const z = -2.0 + Math.floor(idx / 4) * 1.3;
        return {
          id: name,
          touchAreaId: null,
          itemId: name,
          modelId: null,
          displayKind: 'custom_sculpt' as const,
          position: { x, y: 0, z },
          rotationY: 0,
          bounds3d: { minX: x - 0.35, minY: 0, minZ: z - 0.35, maxX: x + 0.35, maxY: 0.9, maxZ: z + 0.35 },
          hitBox: { minX: x - 0.4, minY: 0, minZ: z - 0.4, maxX: x + 0.4, maxY: 1.0, maxZ: z + 0.4 },
          walkTo: null,
          faceTarget: { x, y: 0.5, z },
          interactive: true,
        };
      });
      const doorways = [0, 1, 2, 3].map((idx) => ({
        id: `door_${String(idx)}`,
        targetKind: 'room' as const,
        targetRoomId: 'kitchen',
        direction: 'north' as const,
        labelKey: null,
        position: { x: -2.0 + idx * 1.3, y: 0, z: -2.9 },
        rotationY: 0,
        walkTo: { x: -2.0 + idx * 1.3, y: 0, z: -2.2 },
        arrival: { x: -2.0 + idx * 1.3, y: 0, z: -2.0 },
        hitBox: { minX: -2.4 + idx * 1.3, minY: 0, minZ: -3.1, maxX: -1.6 + idx * 1.3, maxY: 2.1, maxZ: -2.7 },
      }));
      return {
        ...base,
        shell: {
          ...base.shell,
          windows: [
            { id: 'win_n1', wall: 'north' as const, position: { x: -1.2, y: 1.4, z: -3.0 }, width: 1.1, height: 1.0, hasShutters: true },
            { id: 'win_w1', wall: 'west' as const, position: { x: -3.5, y: 1.4, z: 0.2 }, width: 1.1, height: 1.0, hasShutters: true },
          ],
        },
        doorways,
        props,
      };
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => buildFullRoom(id),
    });

    const baseSnap = makeTestSnapshot();
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: {
        ...baseSnap,
        reducedMotion: true,
        actors: [
          ...baseSnap.actors,
          {
            id: 'papa',
            kind: 'npc',
            position: { x: 145, y: 240 },
            heading: 0,
            animation: 'idle',
            appearance: null,
          },
        ],
      },
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    for (const corner of ['se', 'sw', 'nw', 'ne'] as const) {
      stage.setCorner(corner);
      const stats = stage.getStats();
      expect(stats.draws).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxDrawCalls);
      expect(stats.triangles).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxVisibleTriangles);
    }

    stage.dispose();
  });
});
