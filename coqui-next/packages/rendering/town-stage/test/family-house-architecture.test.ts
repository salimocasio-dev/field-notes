// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import * as THREE from 'three';
import {
  acquirePbrTextures,
  ALL_FAMILY_HOUSE_ROOM_KEYS,
  buildProceduralPropVisual,
  buildSceneFromDescriptor,
  DisposableRegistry,
  disposePbrTextures,
  ThreeTownStage,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
} from '../src/index.ts';
import { buildFamilyHouseScene, resolveFamilyHouseRoomKey } from '../src/family-house/index.ts';
import { getPbrSetEntry } from '../src/family-house/pbr-loader.ts';
import { srgbTone } from '../src/family-house/materials.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeRichFamilyHouseDescriptor(id: string): StageSceneDescriptor {
  const roomKey = resolveFamilyHouseRoomKey(id) ?? 'front';
  const base = makeTestSceneDescriptor(id);
  const isFront = roomKey === 'front';
  const isPatio = roomKey === 'patio';
  const halfW = isFront ? 4.5 : roomKey === 'living' ? 4.2 : roomKey === 'kitchen' ? 4.0 : roomKey === 'bedroom' ? 3.8 : 3.6;
  const halfD = isFront ? 4.2 : roomKey === 'living' ? 3.6 : roomKey === 'kitchen' ? 3.5 : roomKey === 'bedroom' ? 3.3 : 3.2;

  const frontProps: StageScenePropPlacement[] = isFront
    ? [
        {
          id: 'front_house_facade',
          touchAreaId: 'ta_fh_front_house',
          itemId: 'item_house',
          modelId: null,
          displayKind: 'architecture',
          position: { x: 0, y: 0.16, z: -2.0 },
          rotationY: 0,
          bounds3d: { minX: -3.6, minY: 0.16, minZ: -2.14, maxX: 3.6, maxY: 3.68, maxZ: -1.86 },
          hitBox: { minX: -3.6, minY: 0.16, minZ: -2.2, maxX: 3.6, maxY: 3.68, maxZ: -1.8 },
          walkTo: { x: 0, y: 0.16, z: -1.35 },
          faceTarget: { x: 0, y: 1.6, z: -2.0 },
          interactive: true,
        },
        {
          id: 'front_window',
          touchAreaId: 'ta_fh_front_window',
          itemId: 'item_window',
          modelId: null,
          displayKind: 'architecture',
          position: { x: -2.11, y: 1.72, z: -2.0 },
          rotationY: 0,
          bounds3d: { minX: -2.84, minY: 1.2, minZ: -2.16, maxX: -1.38, maxY: 2.6, maxZ: -1.84 },
          hitBox: { minX: -2.84, minY: 1.2, minZ: -2.2, maxX: -1.38, maxY: 2.6, maxZ: -1.8 },
          walkTo: { x: -2.11, y: 0.16, z: -1.2 },
          faceTarget: { x: -2.11, y: 1.72, z: -2.0 },
          interactive: true,
        },
        {
          id: 'front_bistro_table',
          touchAreaId: null,
          itemId: 'front_bistro_table',
          modelId: 'prop_bistro_table',
          displayKind: 'glb',
          position: { x: 2.27, y: 0.16, z: -0.9 },
          rotationY: 0,
          bounds3d: { minX: 1.78, minY: 0.16, minZ: -1.39, maxX: 2.76, maxY: 0.93, maxZ: -0.41 },
          hitBox: { minX: 1.75, minY: 0.16, minZ: -1.42, maxX: 2.79, maxY: 0.96, maxZ: -0.38 },
          walkTo: { x: 1.8, y: 0.16, z: -0.5 },
          faceTarget: { x: 2.27, y: 0.56, z: -0.9 },
          interactive: true,
        },
        {
          id: 'decor_porch_plant',
          touchAreaId: null,
          itemId: 'item_plant',
          modelId: 'prop_houseplant',
          displayKind: 'glb',
          position: { x: -3.05, y: 0.16, z: -0.58 },
          rotationY: 0,
          bounds3d: { minX: -3.38, minY: 0.16, minZ: -0.9, maxX: -2.72, maxY: 0.91, maxZ: -0.26 },
          hitBox: { minX: -3.38, minY: 0.16, minZ: -0.9, maxX: -2.72, maxY: 0.91, maxZ: -0.26 },
          walkTo: null,
          faceTarget: { x: -3.05, y: 0.8, z: -0.58 },
          interactive: true,
        },
        {
          id: 'decor_street_planter_l',
          touchAreaId: null,
          itemId: 'decor_street_planter_l',
          modelId: 'prop_houseplant',
          displayKind: 'glb',
          position: { x: -3.36, y: 0, z: 0.72 },
          rotationY: 0,
          bounds3d: { minX: -3.72, minY: 0, minZ: 0.4, maxX: -3.0, maxY: 0.72, maxZ: 1.04 },
          hitBox: { minX: -3.72, minY: 0, minZ: 0.4, maxX: -3.0, maxY: 0.72, maxZ: 1.04 },
          walkTo: null,
          faceTarget: { x: -3.36, y: 0.4, z: 0.72 },
          interactive: true,
        },
        {
          id: 'decor_street_planter_r',
          touchAreaId: null,
          itemId: 'decor_street_planter_r',
          modelId: 'prop_houseplant',
          displayKind: 'glb',
          position: { x: 3.36, y: 0, z: 0.72 },
          rotationY: 0,
          bounds3d: { minX: 3.0, minY: 0, minZ: 0.4, maxX: 3.72, maxY: 0.72, maxZ: 1.04 },
          hitBox: { minX: 3.0, minY: 0, minZ: 0.4, maxX: 3.72, maxY: 0.72, maxZ: 1.04 },
          walkTo: null,
          faceTarget: { x: 3.36, y: 0.4, z: 0.72 },
          interactive: true,
        },
      ]
    : [];

  return {
    ...base,
    id,
    shell: {
      ...base.shell,
      kind: isFront || isPatio ? 'outdoor' : 'home',
      halfW,
      halfD,
      wallHeight: isPatio ? 2.75 : 3.05,
      hasNorthWall: true,
      hasWestWall: !isFront,
      hasEastWall: !isFront,
      atmosphere: isFront
        ? 'old_san_juan_golden_hour'
        : isPatio
          ? 'courtyard_sunlight'
          : roomKey === 'bathroom'
            ? 'cool_bath_interior'
            : 'warm_interior_day',
    },
    props: frontProps,
    doorways: isFront
      ? [
          {
            id: 'door_to_living',
            targetKind: 'room',
            targetRoomId: 'family_house_living',
            direction: 'north',
            labelKey: 'sign_family_living',
            position: { x: 0, y: 0.16, z: -2.0 },
            rotationY: 0,
            walkTo: { x: 0, y: 0.16, z: -1.45 },
            arrival: { x: 0, y: 0.16, z: -1.45 },
            hitBox: { minX: -0.7, minY: 0.16, minZ: -2.2, maxX: 0.7, maxY: 2.44, maxZ: -1.8 },
          },
        ]
      : [
          {
            id: 'door_to_living',
            targetKind: 'room',
            targetRoomId: 'family_house_living',
            direction: 'south',
            labelKey: 'sign_family_living',
            position: { x: 0, y: 0, z: halfD - 0.15 },
            rotationY: 0,
            walkTo: { x: 0, y: 0, z: halfD - 0.7 },
            arrival: { x: 0, y: 0, z: halfD - 0.7 },
            hitBox: { minX: -0.7, minY: 0, minZ: halfD - 0.3, maxX: 0.7, maxY: 2.2, maxZ: halfD + 0.1 },
          },
        ],
    interactionAnchors: isFront
      ? {
          porch_shutters: {
            id: 'porch_shutters',
            roomId: id,
            kind: 'prop',
            linkedPlacementId: 'front_window',
            touchAreaId: 'ta_fh_front_window',
            itemId: 'item_window',
            approach: { x: -2.11, y: 0.16, z: -1.1 },
            facing: { x: -2.11, y: 1.72, z: -2.0 },
            contact: { x: -2.11, y: 1.72, z: -2.0 },
          },
        }
      : {},
  };
}

describe('Family House full colonial architecture & PBR pipeline', () => {
  it('builds all 6 bespoke rooms for both canonical and short room IDs', () => {
    const reg = new DisposableRegistry();
    for (const roomKey of ALL_FAMILY_HOUSE_ROOM_KEYS) {
      for (const roomId of [`family_house_${roomKey}`, roomKey]) {
        const desc = makeRichFamilyHouseDescriptor(roomId);
        const built = buildSceneFromDescriptor(desc, () => null, reg, undefined, {
          texturesBaseUrl: null,
          shadowsEnabled: false,
        });
        expect(built.group.children.length).toBeGreaterThan(0);

        const names: string[] = [];
        built.group.traverse((obj) => {
          if (obj.name) names.push(obj.name);
        });

        if (roomKey === 'front' || roomKey === 'patio') {
          expect(names).toContain('caribbean_sky_dome');
        }
        if (roomKey === 'front') {
          expect(names).toContain('front_left_shutter_pivot');
          expect(names).toContain('front_right_shutter_pivot');
          expect(names).toContain('front_porch_barrel_tiles');
        }
        if (roomKey === 'kitchen') {
          expect(names).toContain('kitchen_stove_steam');
        }
        if (roomKey === 'bathroom') {
          expect(names).toContain('bath_shower_glass_front_panel');
          expect(names).toContain('bath_shower_glass_side_panel');
          expect(names).toContain('bath_wall_mirror_group');
        }
        if (roomKey === 'patio') {
          expect(names).toContain('patio_festoon_lights');
          expect(built.cutawayWalls.map((w) => w.side)).toEqual(['north', 'west', 'east']);
        }
      }
    }
    reg.disposeAll();
  });

  it('animates hinged front shutters cleanly open and closed', () => {
    const reg = new DisposableRegistry();
    const desc = makeRichFamilyHouseDescriptor('family_house_front');
    const built = buildSceneFromDescriptor(desc, () => null, reg, undefined, {
      texturesBaseUrl: null,
    });
    const leftPivot = built.group.getObjectByName('front_left_shutter_pivot');
    const rightPivot = built.group.getObjectByName('front_right_shutter_pivot');
    expect(leftPivot).toBeDefined();
    expect(rightPivot).toBeDefined();

    built.setShuttersOpen?.(true);
    built.update?.(0.016, 0.016, true);
    expect(leftPivot?.rotation.y).toBeCloseTo(-1.88, 2);
    expect(rightPivot?.rotation.y).toBeCloseTo(1.88, 2);

    built.setShuttersOpen?.(false);
    built.update?.(0.016, 0.032, true);
    expect(Math.abs(leftPivot?.rotation.y ?? 99)).toBeLessThan(0.1);
    expect(Math.abs(rightPivot?.rotation.y ?? 99)).toBeLessThan(0.1);

    expect(buildFamilyHouseScene(makeTestSceneDescriptor('town_park'), () => null, reg, undefined, undefined, {
      createHitProxy: () => new THREE.Mesh(),
      buildFloorYFn: () => () => 0,
      configureInteractiveVisualGroup: () => undefined,
      resolveDoorwayWallSide: () => 'north',
      buildPropEntry: () => {
        throw new Error('unused');
      },
      shouldCastPropContactShadow: () => false,
    })).toBeNull();
    reg.disposeAll();
  });

  it('never spawns 0.45m white boxes for aliases or dynamic items and sculpts item_flower as a green plant', async () => {
    const reg = new DisposableRegistry();
    const flowerVisual = buildProceduralPropVisual(
      {
        id: 'item_flower_dyn',
        touchAreaId: 'ta_flower',
        itemId: 'item_flower',
        modelId: null,
        displayKind: 'custom_sculpt',
        position: { x: 0, y: 0, z: 0 },
        rotationY: 0,
        bounds3d: { minX: -0.21, minY: 0, minZ: -0.21, maxX: 0.21, maxY: 0.56, maxZ: 0.21 },
        hitBox: { minX: -0.25, minY: 0, minZ: -0.25, maxX: 0.25, maxY: 0.56, maxZ: 0.25 },
        walkTo: null,
        faceTarget: { x: 0, y: 0.28, z: 0 },
        interactive: true,
      },
      false,
      reg,
    );
    const flowerColor = new THREE.Color();
    let hasGreenVertex = false;
    flowerVisual.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.geometry instanceof THREE.BufferGeometry) {
        const col: unknown = obj.geometry.getAttribute('color');
        if (col instanceof THREE.BufferAttribute || col instanceof THREE.InterleavedBufferAttribute) {
          for (let i = 0; i < col.count; i += 1) {
            flowerColor.setRGB(col.getX(i), col.getY(i), col.getZ(i));
            if (flowerColor.g > flowerColor.r * 1.15 && flowerColor.g > flowerColor.b) {
              hasGreenVertex = true;
            }
          }
        }
      }
    });
    expect(hasGreenVertex).toBe(true);
    reg.disposeAll();

    const mount = document.createElement('div');
    const desc = makeRichFamilyHouseDescriptor('family_house_front');
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      mount,
      {
        initial: makeTestSnapshot({
          sceneId: 'family_house_front',
          items: [
            { id: 'porch_shutters', state: 'normal', position: { x: 80, y: 120 } },
            { id: 'porch_side_table', state: 'normal', position: { x: 140, y: 200 } },
            { id: 'plant_big_planter', state: 'normal', position: { x: 60, y: 210 } },
            { id: 'plant_small_pot_1', state: 'normal', position: { x: 50, y: 280 } },
            { id: 'plant_small_pot_2', state: 'normal', position: { x: 180, y: 280 } },
            { id: 'porch_umbrella', state: 'normal', position: { x: 110, y: 240 } },
            { id: 'living_empty_glass', state: 'normal', position: { x: 120, y: 240 } },
          ],
        }),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: () => '/missing.glb',
      },
      {
        texturesBaseUrl: null,
        sceneResolver: () => desc,
        loadGltf: () => Promise.reject(new Error('offline')),
        createRenderer: mock.createRenderer,
      },
    );
    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly builtScene: ReturnType<typeof buildSceneFromDescriptor> | null;
      readonly dynamicItems: ReadonlyMap<string, { readonly group: THREE.Group }>;
    };
    expect(internals.builtScene).not.toBeNull();
    // Static aliased props should never teleport from authored 0,0,0
    const bistroEntry = internals.builtScene?.propsById.get('front_bistro_table');
    expect(bistroEntry?.group.position.x).toBe(0);
    expect(bistroEntry?.group.position.z).toBe(0);
    // Genuine dynamic items exist cleanly without plain 0.45m white box fallback
    const glassGroup = internals.dynamicItems.get('living_empty_glass')?.group;
    expect(glassGroup).toBeDefined();
    let glassBoxFound = false;
    glassGroup?.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.geometry instanceof THREE.BoxGeometry) {
        const params = obj.geometry.parameters;
        if (Math.abs(params.width - 0.45) < 0.01 && Math.abs(params.height - 0.45) < 0.01) {
          glassBoxFound = true;
        }
      }
    });
    expect(glassBoxFound).toBe(false);
    stage.dispose();
  });

  it('handles PBR failure/offline fallback and leaks 0 GPU leases across 20 switches', async () => {
    const release = await acquirePbrTextures(null);
    expect(getPbrSetEntry('stucco', './textures/pbr')).toBeNull();
    release();
    disposePbrTextures();

    const mount = document.createElement('div');
    const mock = createMockRendererHandle();
    const descriptors = new Map<string, StageSceneDescriptor>(
      ALL_FAMILY_HOUSE_ROOM_KEYS.map((k) => [
        `family_house_${k}`,
        makeRichFamilyHouseDescriptor(`family_house_${k}`),
      ]),
    );

    const stage = new ThreeTownStage(
      mount,
      {
        initial: makeTestSnapshot({ sceneId: 'family_house_front' }),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: () => '/missing.glb',
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: () => Promise.reject(new Error('offline')),
        createRenderer: mock.createRenderer,
      },
    );
    await stage.initialize();
    await flushMicrotasks();

    for (let i = 0; i < 20; i += 1) {
      const key = ALL_FAMILY_HOUSE_ROOM_KEYS[i % ALL_FAMILY_HOUSE_ROOM_KEYS.length] ?? 'front';
      stage.apply(makeTestSnapshot({ sceneId: `family_house_${key}` }));
      await flushMicrotasks();
    }
    expect(stage.getStats().shadowMapEnabled).toBe(false);
    expect(stage.getStats().pixelRatio).toBeLessThanOrEqual(1.5);
    expect(stage.getStats().floatPmremEnabled).toBe(false);
    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);

    // Shadows enabled when quality.shadows === true
    const shadowMount = document.createElement('div');
    const shadowMock = createMockRendererHandle();
    const shadowStage = new ThreeTownStage(
      shadowMount,
      {
        initial: makeTestSnapshot({ sceneId: 'family_house_front' }),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 2, shadows: true, floatEnvironmentMaps: false },
        assets: () => '/missing.glb',
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: () => Promise.reject(new Error('offline')),
        createRenderer: shadowMock.createRenderer,
      },
    );
    await shadowStage.initialize();
    await flushMicrotasks();
    expect(shadowStage.getStats().shadowMapEnabled).toBe(true);
    expect(shadowStage.getStats().pixelRatio).toBeLessThanOrEqual(1.5);
    expect(srgbTone(226, 180, 88).r).toBeGreaterThan(0);
    shadowStage.dispose();
  });
});
