// @vitest-environment jsdom
import { describe, expect, it, vi } from 'vitest';
import * as THREE from 'three';
import {
  acquirePbrTextures,
  ALL_FAMILY_HOUSE_ROOM_KEYS,
  buildProceduralPropVisual,
  buildSceneFromDescriptor,
  DisposableRegistry,
  disposePbrTextures,
  ThreeTownStage,
  worldPointToLayout,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
} from '../src/index.ts';
import {
  buildFamilyHouseScene,
  resolveFamilyHouseRoomKey,
} from '../src/family-house/index.ts';
import { buildFamilyHouseBedroom } from '../src/family-house/bedroom.ts';
import { createFamilyHouseMaterials, srgbTone } from '../src/family-house/materials.ts';
import { getPbrSetEntry } from '../src/family-house/pbr-loader.ts';
import { getUserData, isInstancedMesh, isMesh } from '../src/types.ts';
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
    expect(leftPivot?.rotation.y).toBeCloseTo(-0.03);
    expect(rightPivot?.rotation.y).toBeCloseTo(0.03);
    const lights: THREE.PointLight[] = [];
    const portals: THREE.Mesh[] = [];
    built.group.traverse((node) => {
      if (node instanceof THREE.PointLight && node.color.getHex() === 0xffd289) lights.push(node);
      if (isMesh(node) && node.material instanceof THREE.MeshBasicMaterial &&
          node.material.color.getHex() === 0xffd996) portals.push(node);
    });
    expect(lights[0]?.position.toArray()).toEqual([-2.11, 2.32, -2.42]);
    expect(portals[0]?.position.z).toBeCloseTo(-0.14);

    built.setShuttersOpen?.(true);
    built.update?.(0.016, 0.016, true);
    expect(leftPivot?.rotation.y).toBeCloseTo(-1.88, 2);
    expect(rightPivot?.rotation.y).toBeCloseTo(1.88, 2);

    built.setShuttersOpen?.(false);
    built.update?.(0.016, 0.032, true);
    expect(Math.abs(leftPivot?.rotation.y ?? 99)).toBeLessThan(0.1);
    expect(Math.abs(rightPivot?.rotation.y ?? 99)).toBeLessThan(0.1);

    expect(buildFamilyHouseScene(makeTestSceneDescriptor('town_park'), () => null, reg, undefined, undefined, {
      createDoorwayProxy: () => new THREE.Mesh(),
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
          reducedMotion: true,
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

  it('enables hit proxies on non-interactive front props when bound via alias/linked anchor and restores them on removal', async () => {
    const baseFront = makeRichFamilyHouseDescriptor('family_house_front');
    const prodProps: StageScenePropPlacement[] = baseFront.props.map((p) =>
      p.id === 'front_bistro_table' ||
      p.id === 'decor_porch_plant' ||
      p.id === 'decor_street_planter_l' ||
      p.id === 'decor_street_planter_r'
        ? { ...p, itemId: null, touchAreaId: null, interactive: false }
        : p,
    );
    const desc: StageSceneDescriptor = {
      ...baseFront,
      props: prodProps,
      interactionAnchors: {
        ...(baseFront.interactionAnchors ?? {}),
        porch_side_table: {
          id: 'porch_side_table',
          roomId: 'family_house_front',
          kind: 'prop',
          linkedPlacementId: 'front_bistro_table',
          touchAreaId: null,
          itemId: null,
          approach: { x: 1.8, y: 0.16, z: -0.5 },
          facing: { x: 2.27, y: 0.56, z: -0.9 },
          contact: { x: 2.27, y: 0.56, z: -0.9 },
        },
        plant_big_planter: {
          id: 'plant_big_planter',
          roomId: 'family_house_front',
          kind: 'prop',
          linkedPlacementId: 'decor_porch_plant',
          touchAreaId: null,
          itemId: null,
          approach: { x: -2.4, y: 0.16, z: -0.58 },
          facing: { x: -3.05, y: 0.61, z: -0.58 },
          contact: { x: -3.05, y: 0.61, z: -0.58 },
        },
      },
    };

    const mount = document.createElement('div');
    const mock = createMockRendererHandle();
    const events: string[] = [];
    const stage = new ThreeTownStage(
      mount,
      {
        initial: makeTestSnapshot({
          sceneId: 'family_house_front',
          reducedMotion: true,
          items: [
            { id: 'porch_side_table', state: 'normal', position: null },
            { id: 'plant_big_planter', state: 'normal', position: null },
            { id: 'plant_small_pot_1', state: 'normal', position: null },
            { id: 'plant_small_pot_2', state: 'normal', position: null },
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
    stage.subscribe((ev) => {
      if (ev.type === 'completed' || ev.type === 'rejected') {
        events.push(`${ev.type}:${ev.requestId}:${'reason' in ev ? ev.reason : ''}`);
      }
    });
    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly builtScene: ReturnType<typeof buildSceneFromDescriptor> | null;
    };
    const bindings: ReadonlyArray<readonly [string, string]> = [
      ['porch_side_table', 'front_bistro_table'],
      ['plant_big_planter', 'decor_porch_plant'],
      ['plant_small_pot_1', 'decor_street_planter_l'],
      ['plant_small_pot_2', 'decor_street_planter_r'],
    ];

    for (const [aliasId, propId] of bindings) {
      const prop = internals.builtScene?.propsById.get(propId);
      expect(prop, propId).toBeDefined();
      if (!prop) continue;
      expect(prop.resolvedTargetId).toBe(aliasId);
      expect(getUserData(prop.hitProxy)['hitDisabled']).toBe(false);
      expect(getUserData(prop.hitProxy)['stageTarget']).toEqual({ kind: 'item', id: aliasId });
      const proj = stage.projectTargetToScreen({ kind: 'item', id: aliasId });
      expect(proj).not.toBeNull();
    }
    for (const [aliasId] of bindings) {
      stage.send({
        type: 'focusCamera',
        requestId: `focus-${aliasId}`,
        target: { kind: 'item', id: aliasId },
      });
    }
    expect(events.some((e) => e.endsWith(':unknownTarget'))).toBe(false);
    expect(events).toContain('completed:focus-plant_small_pot_2:');
    expect(stage.getCameraState().target.x).toBeGreaterThan(1.0);

    // Remove scripted items -> unseen-prop cleanup restores hitDisabled = true & default target ID
    stage.apply(makeTestSnapshot({ sceneId: 'family_house_front', items: [] }));
    await flushMicrotasks();

    for (const [, propId] of bindings) {
      const prop = internals.builtScene?.propsById.get(propId);
      expect(prop).toBeDefined();
      if (!prop) continue;
      expect(getUserData(prop.hitProxy)['hitDisabled']).toBe(true);
    }
    stage.dispose();
  });

  it('keeps living_empty_glass and porch_umbrella as independent procedural props alongside their support furniture', async () => {
    const baseLiving = makeRichFamilyHouseDescriptor('family_house_living');
    const livingDesc: StageSceneDescriptor = {
      ...baseLiving,
      props: [
        {
          id: 'living_sofa_prop',
          touchAreaId: 'ta_fh_living_sofa',
          itemId: 'item_sofa',
          modelId: 'prop_sofa',
          displayKind: 'glb',
          position: { x: -1.3, y: 0, z: -2.18 },
          rotationY: 0,
          bounds3d: { minX: -2.42, minY: 0, minZ: -2.72, maxX: -0.18, maxY: 1.16, maxZ: -1.64 },
          hitBox: { minX: -2.42, minY: 0, minZ: -2.72, maxX: -0.18, maxY: 1.16, maxZ: -1.64 },
          walkTo: { x: -1.3, y: 0, z: -1.16 },
          faceTarget: { x: -1.3, y: 0.55, z: -2.18 },
          interactive: true,
        },
      ],
      interactionAnchors: {
        living_empty_glass: {
          id: 'living_empty_glass',
          roomId: 'family_house_living',
          kind: 'prop',
          linkedPlacementId: 'living_sofa_prop',
          touchAreaId: null,
          itemId: 'item_drinking_glass',
          approach: { x: -2.55, y: 0, z: -1.25 },
          facing: { x: -2.05, y: 0.56, z: -2.12 },
          contact: { x: -2.05, y: 0.48, z: -2.12 },
        },
      },
    };

    const baseFront = makeRichFamilyHouseDescriptor('family_house_front');
    const frontDesc: StageSceneDescriptor = {
      ...baseFront,
      props: [
        ...baseFront.props,
        {
          id: 'front_chair_1',
          touchAreaId: 'ta_fh_front_chair',
          itemId: 'item_chair',
          modelId: 'prop_bistro_chair',
          displayKind: 'glb',
          position: { x: 1.46, y: 0.16, z: -1.3 },
          rotationY: 1.57,
          bounds3d: { minX: 1.2, minY: 0.16, minZ: -1.55, maxX: 1.72, maxY: 0.98, maxZ: -1.05 },
          hitBox: { minX: 1.2, minY: 0.16, minZ: -1.55, maxX: 1.72, maxY: 0.98, maxZ: -1.05 },
          walkTo: { x: 1.46, y: 0.16, z: -0.5 },
          faceTarget: { x: 1.46, y: 0.61, z: -1.3 },
          interactive: true,
        },
      ],
      interactionAnchors: {
        ...(baseFront.interactionAnchors ?? {}),
        porch_umbrella: {
          id: 'porch_umbrella',
          roomId: 'family_house_front',
          kind: 'prop',
          linkedPlacementId: 'front_chair_1',
          touchAreaId: null,
          itemId: null,
          approach: { x: 1.98, y: 0.16, z: -0.48 },
          facing: { x: 1.46, y: 0.6, z: -1.3 },
          contact: { x: 1.46, y: 0.6, z: -1.3 },
        },
      },
    };

    const mount = document.createElement('div');
    const mock = createMockRendererHandle();
    const descriptors = new Map<string, StageSceneDescriptor>([
      ['family_house_living', livingDesc],
      ['family_house_front', frontDesc],
    ]);
    const events: string[] = [];
    const stage = new ThreeTownStage(
      mount,
      {
        initial: makeTestSnapshot({
          sceneId: 'family_house_living',
          items: [
            { id: 'ta_fh_living_sofa', state: 'normal', position: null },
            { id: 'living_empty_glass', state: 'highlighted', position: null },
          ],
        }),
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
    let resolveFrontReady: (() => void) | null = null;
    const frontReadyPromise = new Promise<void>((resolve) => {
      resolveFrontReady = resolve;
    });
    stage.subscribe((ev) => {
      if (ev.type === 'completed' || ev.type === 'rejected') {
        events.push(`${ev.type}:${ev.requestId}:${'reason' in ev ? ev.reason : ''}`);
      } else if (ev.type === 'ready' && ev.sceneId === 'family_house_front') {
        resolveFrontReady?.();
      }
    });
    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly builtScene: ReturnType<typeof buildSceneFromDescriptor> | null;
      readonly dynamicItems: ReadonlyMap<
        string,
        { readonly group: THREE.Group; readonly hitProxy: THREE.Mesh }
      >;
    };
    const sofa = internals.builtScene?.propsById.get('living_sofa_prop');
    const glass = internals.dynamicItems.get('living_empty_glass');
    expect(sofa).toBeDefined();
    expect(glass).toBeDefined();
    if (!sofa || !glass) throw new Error('Expected sofa and living_empty_glass');
    expect(sofa.resolvedTargetId).toBe('ta_fh_living_sofa');
    expect(getUserData(sofa.hitProxy)['hitDisabled']).toBe(false);
    expect(glass.group.position.x).toBeCloseTo(-2.05, 2);
    expect(glass.group.position.y).toBeCloseTo(0.48, 2);
    expect(glass.group.position.z).toBeCloseTo(-2.12, 2);
    expect(getUserData(glass.hitProxy)['hitDisabled']).toBe(false);
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'ta_fh_living_sofa' })).not.toBeNull();
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' })).not.toBeNull();
    stage.send({
      type: 'focusCamera',
      requestId: 'focus-glass',
      target: { kind: 'item', id: 'living_empty_glass' },
    });
    expect(events).toContain('completed:focus-glass:');

    // Remove living_empty_glass from snapshot -> linked sofa prop must NOT satisfy lookup
    stage.apply(
      makeTestSnapshot({
        sceneId: 'family_house_living',
        items: [{ id: 'ta_fh_living_sofa', state: 'normal', position: null }],
      }),
    );
    await flushMicrotasks();
    expect(internals.dynamicItems.get('living_empty_glass')).toBeUndefined();
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' })).toBeNull();
    stage.send({
      type: 'focusCamera',
      requestId: 'focus-glass-removed',
      target: { kind: 'item', id: 'living_empty_glass' },
    });
    expect(events).toContain('rejected:focus-glass-removed:unknownTarget');

    stage.apply(
      makeTestSnapshot({
        sceneId: 'family_house_front',
        items: [
          { id: 'porch_umbrella', state: 'highlighted', position: null },
          { id: 'ta_fh_front_chair', state: 'normal', position: null },
        ],
      }),
    );
    await frontReadyPromise;
    await flushMicrotasks();

    const chair = internals.builtScene?.propsById.get('front_chair_1');
    const umbrella = internals.dynamicItems.get('porch_umbrella');
    expect(chair).toBeDefined();
    expect(umbrella).toBeDefined();
    if (!chair || !umbrella) throw new Error('Expected chair and porch_umbrella');
    expect(chair.resolvedTargetId).toBe('ta_fh_front_chair');
    expect(getUserData(chair.hitProxy)['hitDisabled']).toBe(false);
    expect(umbrella.group.position.x).toBeCloseTo(1.46, 2);
    expect(umbrella.group.position.y).toBeCloseTo(0.6, 2);
    expect(umbrella.group.position.z).toBeCloseTo(-1.3, 2);
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'ta_fh_front_chair' })).not.toBeNull();
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'porch_umbrella' })).not.toBeNull();
    stage.send({
      type: 'focusCamera',
      requestId: 'focus-umbrella',
      target: { kind: 'item', id: 'porch_umbrella' },
    });
    expect(events).toContain('completed:focus-umbrella:');

    // Remove porch_umbrella from snapshot -> linked chair prop must NOT satisfy lookup
    stage.apply(
      makeTestSnapshot({
        sceneId: 'family_house_front',
        items: [{ id: 'ta_fh_front_chair', state: 'normal', position: null }],
      }),
    );
    await flushMicrotasks();
    expect(internals.dynamicItems.get('porch_umbrella')).toBeUndefined();
    expect(stage.projectTargetToScreen({ kind: 'item', id: 'porch_umbrella' })).toBeNull();
    stage.send({
      type: 'focusCamera',
      requestId: 'focus-umbrella-removed',
      target: { kind: 'item', id: 'porch_umbrella' },
    });
    expect(events).toContain('rejected:focus-umbrella-removed:unknownTarget');
    stage.dispose();
  });

  it('disposes every InstancedMesh across all 6 Family House rooms and keeps south doorway floor mats visible under south wall occlusion', async () => {
    for (const roomKey of ALL_FAMILY_HOUSE_ROOM_KEYS) {
      const reg = new DisposableRegistry();
      const desc = makeRichFamilyHouseDescriptor(`family_house_${roomKey}`);
      const built = buildSceneFromDescriptor(desc, () => null, reg, undefined, {
        texturesBaseUrl: null,
        shadowsEnabled: false,
      });
      const instancedMeshes: THREE.InstancedMesh[] = [];
      built.group.traverse((obj) => {
        if (isInstancedMesh(obj)) {
          instancedMeshes.push(obj);
        }
      });
      if (roomKey === 'front' || roomKey === 'patio') {
        expect(instancedMeshes.length, `${roomKey} InstancedMesh count`).toBeGreaterThan(0);
      }
      const disposeSpies = instancedMeshes.map((mesh) => vi.spyOn(mesh, 'dispose'));
      reg.disposeAll();
      for (const spy of disposeSpies) {
        expect(spy).toHaveBeenCalledTimes(1);
      }
    }

    for (const interiorKey of ['living', 'kitchen', 'bedroom', 'bathroom'] as const) {
      const mount = document.createElement('div');
      const mock = createMockRendererHandle();
      const base = makeRichFamilyHouseDescriptor(`family_house_${interiorKey}`);
      const southZ = base.shell.halfD - 0.15;
      const southDoorId = interiorKey === 'living' ? 'door_to_front' : 'door_to_living';
      const desc: StageSceneDescriptor = {
        ...base,
        spawn: { x: 0, y: 0, z: base.shell.halfD - 1.15 },
        doorways: [
          {
            id: southDoorId,
            targetKind: 'room',
            targetRoomId: interiorKey === 'living' ? 'family_house_front' : 'family_house_living',
            direction: 'south',
            labelKey: interiorKey === 'living' ? 'sign_family_front' : 'sign_family_living',
            position: { x: 0, y: 0, z: southZ },
            rotationY: 0,
            walkTo: { x: 0, y: 0, z: southZ - 0.77 },
            arrival: { x: 0, y: 0, z: southZ - 1.07 },
            hitBox: {
              minX: -0.725,
              minY: 0,
              minZ: southZ - 0.655,
              maxX: 0.725,
              maxY: 0.35,
              maxZ: southZ + 0.295,
            },
            isFrontThreshold: true,
          },
        ],
      };

      const spawnPt = worldPointToLayout(desc.floorSpace, desc.spawn);
      const stage = new ThreeTownStage(
        mount,
        {
          initial: makeTestSnapshot({
            sceneId: desc.id,
            reducedMotion: true,
            camera: { mode: 'follow', actorId: 'player' },
            actors: [
              {
                id: 'player',
                kind: 'player',
                position: spawnPt,
                heading: 0,
                animation: 'idle',
                appearance: {
                  sex: 'female',
                  bodyId: 'body_kid_overalls_walking',
                  skinToneId: 'skin_warm',
                  hairId: 'hair_curly_afro',
                  hairColorId: 'hair_dark_brown',
                  primaryColorId: 'shirt_teal',
                  accentColorId: 'accent_gold',
                  gearIds: [],
                },
              },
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

      expect(stage.getOcclusionState().hiddenWalls).toContain('south');
      const internals = stage as unknown as {
        readonly builtScene: ReturnType<typeof buildSceneFromDescriptor> | null;
        readonly camera?: THREE.PerspectiveCamera | null;
      };
      const southDoor = internals.builtScene?.doorwaysById.get(southDoorId);
      expect(southDoor?.visualGroup.visible).toBe(false);
      const doormatGroup = internals.builtScene?.group.getObjectByName(
        `doorway_doormat_${southDoorId}`,
      );
      expect(doormatGroup, `${interiorKey} doormat group`).toBeDefined();
      expect(doormatGroup?.visible).toBe(true);
      let matMeshes = 0;
      doormatGroup?.traverse((obj) => {
        if (obj instanceof THREE.Mesh && obj.visible) matMeshes += 1;
      });
      expect(matMeshes).toBeGreaterThan(0);

      // Center-tap on the south floor doormat with follow camera at spawn hits doorway (not floor)
      if (!doormatGroup || !internals.camera) {
        throw new Error(`Expected doormatGroup and camera in ${interiorKey}`);
      }
      doormatGroup.updateMatrixWorld(true);
      internals.camera.updateMatrixWorld(true);
      const matBox = new THREE.Box3().setFromObject(doormatGroup);
      const matCenter = new THREE.Vector3();
      matBox.getCenter(matCenter);
      const projected = new THREE.Vector3(matCenter.x, matBox.max.y, matCenter.z).project(
        internals.camera,
      );
      const screenX = (projected.x * 0.5 + 0.5) * DEFAULT_VIEWPORT.width;
      const screenY = (-projected.y * 0.5 + 0.5) * DEFAULT_VIEWPORT.height;
      expect(stage.pickTargetAtScreenPos(screenX, screenY)).toEqual({
        kind: 'doorway',
        id: southDoorId,
      });
      stage.dispose();
    }
  });

  it('ref-counts two PBR leases with mocked TextureLoader and disposes all textures after final release', async () => {
    const createdTextures: THREE.Texture[] = [];
    vi.stubGlobal('navigator', { userAgent: 'Mozilla/5.0 Chrome/120' });
    const loadSpy = vi
      .spyOn(THREE.TextureLoader.prototype, 'load')
      .mockImplementation((url, onLoad, _onProgress, onError) => {
        const tex = new THREE.Texture<HTMLImageElement>();
        createdTextures.push(tex);
        queueMicrotask(() => {
          if (url.includes('cobblestone_nor.webp')) {
            onError?.(new Error('mock map failure'));
          } else {
            onLoad?.(tex);
          }
        });
        return tex;
      });

    try {
      const baseUrl = './mock-pbr-lifecycle';
      const releaseA = await acquirePbrTextures(baseUrl);
      const releaseB = await acquirePbrTextures(baseUrl);
      expect(loadSpy).toHaveBeenCalledTimes(18);
      expect(createdTextures).toHaveLength(18);

      const disposeSpies = createdTextures.map((tex) => vi.spyOn(tex, 'dispose'));
      expect(getPbrSetEntry('stucco', baseUrl)?.ready).toBe(true);
      expect(getPbrSetEntry('cobblestone', baseUrl)?.ready).toBe(false);

      releaseA();
      for (const spy of disposeSpies) {
        expect(spy).not.toHaveBeenCalled();
      }
      expect(getPbrSetEntry('stucco', baseUrl)).not.toBeNull();

      releaseB();
      for (const spy of disposeSpies) {
        expect(spy).toHaveBeenCalledTimes(1);
      }

      // Cache was evicted on final release: a fresh acquire reloads cleanly
      const releaseC = await acquirePbrTextures(baseUrl);
      expect(loadSpy).toHaveBeenCalledTimes(36);
      releaseC();
    } finally {
      disposePbrTextures('./mock-pbr-lifecycle');
      loadSpy.mockRestore();
      vi.unstubAllGlobals();
    }
  });

  it('builds a carved west-wall mahogany dresser and non-shadow-casting warm lamp glow in family_house_bedroom', () => {
    const reg = new DisposableRegistry();
    const root = new THREE.Group();
    const mats = createFamilyHouseMaterials(reg, {
      texturesBaseUrl: null,
    });
    const descriptor = makeTestSceneDescriptor('family_house_bedroom');
    const built = buildFamilyHouseBedroom(root, descriptor, mats, reg, true);

    const westWall = built.cutawayWalls.find((wall) => wall.side === 'west')?.object;
    const dresser = westWall?.getObjectByName('bedroom_dresser_mesh');
    expect(dresser).toBeDefined();
    if (!dresser) {
      throw new Error('Expected bedroom_dresser_mesh on west cutaway wall');
    }
    dresser.updateMatrixWorld(true);
    const dresserBox = new THREE.Box3().setFromObject(dresser);
    expect(dresserBox.min.x).toBeGreaterThanOrEqual(-3.8);
    expect(dresserBox.max.x).toBeLessThanOrEqual(-3.25);
    expect(dresserBox.min.y).toBeCloseTo(0, 2);
    expect(dresserBox.max.y).toBeCloseTo(0.86, 2);
    expect(dresserBox.min.z).toBeCloseTo(0.16, 2);
    expect(dresserBox.max.z).toBeCloseTo(1.28, 2);

    const lampLight = root.getObjectByName('bedroom_lamp_glow_light');
    expect(lampLight).toBeInstanceOf(THREE.PointLight);
    if (lampLight instanceof THREE.PointLight) {
      expect(lampLight.castShadow).toBe(false);
      expect(lampLight.intensity).toBeGreaterThan(0);
      expect(lampLight.position.x).toBeCloseTo(0.02, 2);
      expect(lampLight.position.y).toBeCloseTo(0.98, 2);
      expect(lampLight.position.z).toBeCloseTo(-2.62, 2);
    }

    const haloObj = root.getObjectByName('bedroom_lamp_glow_halo');
    expect(haloObj && isMesh(haloObj)).toBe(true);
    if (haloObj && isMesh(haloObj)) {
      expect(haloObj.castShadow).toBe(false);
      expect(haloObj.receiveShadow).toBe(false);
      expect(getUserData(haloObj)['hitDisabled']).toBe(true);
      const haloMat = haloObj.material;
      if (haloMat instanceof THREE.MeshBasicMaterial) {
        expect(haloMat.depthWrite).toBe(false);
        expect(haloMat.blending).toBe(THREE.AdditiveBlending);
      } else {
        throw new Error('Expected MeshBasicMaterial on bedroom_lamp_glow_halo');
      }
    }

    const trackedObjects: Array<{ addEventListener: (e: 'dispose', cb: () => void) => void }> = [];
    const trackedGeos = new Set<THREE.BufferGeometry>();
    const trackedMats = new Set<THREE.Material>();
    const trackedTexs = new Set<THREE.Texture>();
    root.traverse((obj) => {
      if (isMesh(obj)) {
        trackedGeos.add(obj.geometry);
        if (obj.material instanceof THREE.Material) {
          trackedMats.add(obj.material);
          if (obj.material instanceof THREE.MeshBasicMaterial || obj.material instanceof THREE.MeshStandardMaterial) {
            const map = obj.material.map;
            if (map instanceof THREE.Texture) {
              trackedTexs.add(map);
            }
          }
        }
      }
    });
    const disposeCount = { count: 0 };
    for (const geo of trackedGeos) {
      geo.addEventListener('dispose', () => {
        disposeCount.count += 1;
      });
      trackedObjects.push(geo);
    }
    for (const mat of trackedMats) {
      mat.addEventListener('dispose', () => {
        disposeCount.count += 1;
      });
      trackedObjects.push(mat);
    }
    for (const tex of trackedTexs) {
      tex.addEventListener('dispose', () => {
        disposeCount.count += 1;
      });
      trackedObjects.push(tex);
    }

    reg.disposeAll();
    expect(disposeCount.count).toBe(trackedObjects.length);
  });
});
