// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  buildProceduralPropVisual,
  buildRiggedCharacter,
  buildSceneFromDescriptor,
  createTownStageFactory,
  DisposableRegistry,
  HITBOX_LAYER,
  OcclusionManager,
  resetCharacterToIdle,
  resolveMaterialColor,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
  updateCharacterAnimation,
} from '../src/index.ts';
import { reconcileDoorwaysState } from '../src/stage-helpers.ts';
import { isMesh } from '../src/types.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function colorDistance(a: THREE.Color, b: THREE.Color): number {
  return Math.hypot(a.r - b.r, a.g - b.g, a.b - b.b);
}

function assertDefined<T>(value: T | null | undefined, label: string): T {
  if (value === null || value === undefined) {
    throw new Error(`Expected ${label} to be defined`);
  }
  return value;
}

function collectVisualMeshes(root: THREE.Object3D, exclude?: THREE.Object3D): THREE.Mesh[] {
  const meshes: THREE.Mesh[] = [];
  root.traverse((obj) => {
    if (isMesh(obj) && obj !== exclude) {
      meshes.push(obj);
    }
  });
  return meshes;
}

function collectUniqueVertexColors(mesh: THREE.Mesh): THREE.Color[] {
  if (!mesh.geometry.hasAttribute('color')) return [];
  const attr = mesh.geometry.getAttribute('color');
  const seen = new Map<string, THREE.Color>();
  for (let i = 0; i < attr.count; i += 1) {
    const r = attr.getX(i);
    const g = attr.getY(i);
    const b = attr.getZ(i);
    const key = `${r.toFixed(3)},${g.toFixed(3)},${b.toFixed(3)}`;
    if (!seen.has(key)) {
      seen.set(key, new THREE.Color(r, g, b));
    }
  }
  return Array.from(seen.values());
}

function makePropPlacement(
  overrides: Partial<StageScenePropPlacement> & { readonly id: string },
): StageScenePropPlacement {
  const bounds3d = overrides.bounds3d ?? {
    minX: -0.4,
    minY: 0,
    minZ: -0.4,
    maxX: 0.4,
    maxY: 0.8,
    maxZ: 0.4,
  };
  return {
    touchAreaId: overrides.id,
    itemId: overrides.id,
    modelId: null,
    displayKind: 'architecture',
    position: {
      x: (bounds3d.minX + bounds3d.maxX) * 0.5,
      y: bounds3d.minY,
      z: (bounds3d.minZ + bounds3d.maxZ) * 0.5,
    },
    rotationY: 0,
    bounds3d,
    hitBox: bounds3d,
    walkTo: { x: 0, y: 0, z: 1 },
    faceTarget: {
      x: (bounds3d.minX + bounds3d.maxX) * 0.5,
      y: (bounds3d.minY + bounds3d.maxY) * 0.5,
      z: (bounds3d.minZ + bounds3d.maxZ) * 0.5,
    },
    interactive: true,
    ...overrides,
  };
}

function makeTPoseSkeletonGltf(): {
  readonly gltf: GLTF;
  readonly restLeftHandX: number;
  readonly restRightHandX: number;
} {
  const root = new THREE.Group();

  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.82, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.18, 0);
  hips.add(spine);

  const spine01 = new THREE.Bone();
  spine01.name = 'Spine01';
  spine01.position.set(0, 0.22, 0);
  spine.add(spine01);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.2, 0);
  spine01.add(head);

  // Extended outward horizontally along +X (Left) and -X (Right) near shoulder height (T-pose)
  const leftArm = new THREE.Bone();
  leftArm.name = 'LeftArm';
  leftArm.position.set(0.2, 0.14, 0);
  spine01.add(leftArm);

  const leftForeArm = new THREE.Bone();
  leftForeArm.name = 'LeftForeArm';
  leftForeArm.position.set(0.24, 0, 0);
  leftArm.add(leftForeArm);

  const leftHand = new THREE.Bone();
  leftHand.name = 'LeftHand';
  leftHand.position.set(0.22, 0, 0);
  leftForeArm.add(leftHand);

  const rightArm = new THREE.Bone();
  rightArm.name = 'RightArm';
  rightArm.position.set(-0.2, 0.14, 0);
  spine01.add(rightArm);

  const rightForeArm = new THREE.Bone();
  rightForeArm.name = 'RightForeArm';
  rightForeArm.position.set(-0.24, 0, 0);
  rightArm.add(rightForeArm);

  const rightHand = new THREE.Bone();
  rightHand.name = 'RightHand';
  rightHand.position.set(-0.22, 0, 0);
  rightForeArm.add(rightHand);

  const leftFoot = new THREE.Bone();
  leftFoot.name = 'LeftFoot';
  leftFoot.position.set(0.11, -0.82, 0);
  hips.add(leftFoot);

  const rightFoot = new THREE.Bone();
  rightFoot.name = 'RightFoot';
  rightFoot.position.set(-0.11, -0.82, 0);
  hips.add(rightFoot);

  const bodyGeo = new THREE.BoxGeometry(0.32, 1.56, 0.2);
  bodyGeo.translate(0, 0.78, 0);
  const bodyMesh = new THREE.Mesh(bodyGeo, new THREE.MeshStandardMaterial());
  root.add(hips, bodyMesh);

  root.updateMatrixWorld(true);
  const restL = new THREE.Vector3();
  const restR = new THREE.Vector3();
  leftHand.getWorldPosition(restL);
  rightHand.getWorldPosition(restR);

  // Walk clip intentionally animates Spine + RightArm only (omitting LeftArm/ForeArms)
  // to verify buildIdleClip actively holds relaxed poses on all arm/forearm bones.
  const walkSpineTrack = new THREE.QuaternionKeyframeTrack(
    'Spine.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0, 0.08, 0, 0.996, 0, 0, 0, 1],
  );
  const walkRightArmTrack = new THREE.QuaternionKeyframeTrack(
    'RightArm.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0.25, 0, 0, 0.968, 0, 0, 0, 1],
  );
  const walkClip = new THREE.AnimationClip('walk', 1.0, [walkSpineTrack, walkRightArmTrack]);

  return {
    gltf: {
      scene: root,
      scenes: [root],
      animations: [walkClip],
      cameras: [],
      asset: { version: '2.0' },
      userData: {},
    } as unknown as GLTF,
    restLeftHandX: restL.x,
    restRightHandX: restR.x,
  };
}

describe('3D visual fidelity regressions (#1679)', () => {
  it('makes shell-backed front_house_facade and front_window hit-only (0 visual meshes, pickable) while standalone/unwalled facade renders warm ochre in 1 draw call', async () => {
    const base = makeTestSceneDescriptor('family_house_front');
    const facadeProp = makePropPlacement({
      id: 'front_house_facade',
      touchAreaId: 'ta_fh_front_house',
      itemId: 'item_house',
      displayKind: 'architecture',
      position: { x: 0, y: 1.92, z: -2.0 },
      bounds3d: { minX: -3.6, minY: 0.16, minZ: -2.18, maxX: 3.6, maxY: 3.68, maxZ: -1.84 },
      hitBox: { minX: -3.6, minY: 0.16, minZ: -2.18, maxX: 3.6, maxY: 3.68, maxZ: -1.84 },
      interactive: true,
    });
    const frontWindowProp = makePropPlacement({
      id: 'front_window',
      touchAreaId: 'ta_fh_front_window',
      itemId: 'item_window',
      displayKind: 'architecture',
      position: { x: -2.11, y: 1.86, z: -1.78 },
      bounds3d: { minX: -2.75, minY: 1.2, minZ: -2.04, maxX: -1.47, maxY: 2.52, maxZ: -1.52 },
      hitBox: { minX: -2.75, minY: 1.2, minZ: -2.04, maxX: -1.47, maxY: 2.52, maxZ: -1.52 },
      interactive: true,
    });

    const walledDescriptor: StageSceneDescriptor = {
      ...base,
      shell: {
        ...base.shell,
        kind: 'outdoor',
        outdoorKind: 'plaza',
        halfW: 3.6,
        halfD: 3.15,
        wallHeight: 3.67,
        wallMaterial: 'ochre_stucco',
        wallBaseMaterial: 'navy_zocalo',
        trimMaterial: 'white_plaster',
        atmosphere: 'old_san_juan_golden_hour',
        hasNorthWall: true,
        hasWestWall: false,
        hasEastWall: false,
        windows: [
          {
            id: 'front_window_alcove',
            wall: 'north',
            position: { x: -2.11, y: 1.86, z: -1.85 },
            width: 1.28,
            height: 1.32,
            hasShutters: true,
            touchAreaId: 'ta_fh_front_window',
          },
        ],
      },
      doorways: [
        {
          id: 'door_to_living',
          targetKind: 'room',
          targetRoomId: 'family_house_living',
          direction: 'north',
          labelKey: null,
          position: { x: 0, y: 0.16, z: -2.0 },
          rotationY: 0,
          walkTo: { x: 0, y: 0.16, z: -1.16 },
          arrival: { x: 0, y: 0.16, z: -1.16 },
          hitBox: { minX: -0.63, minY: 0.16, minZ: -2.14, maxX: 0.63, maxY: 2.44, maxZ: -1.42 },
        },
      ],
      props: [facadeProp, frontWindowProp],
      camera: {
        position: { x: 0, y: 6.2, z: 8.2 },
        target: { x: 0, y: 0.7, z: -0.4 },
        fov: 45,
        supportsCornerTurn: false,
      },
    };

    const reg = new DisposableRegistry();
    const builtWalled = buildSceneFromDescriptor(walledDescriptor, () => null, reg);
    const facadeEntry = assertDefined(builtWalled.propsById.get('front_house_facade'), 'front_house_facade');
    const windowEntry = assertDefined(builtWalled.propsById.get('front_window'), 'front_window');
    expect(collectVisualMeshes(facadeEntry.group, facadeEntry.hitProxy)).toHaveLength(0);
    expect(collectVisualMeshes(windowEntry.group, windowEntry.hitProxy)).toHaveLength(0);
    expect(facadeEntry.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    expect(windowEntry.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);

    // Room shell wall_north renders warm ochre_stucco + navy_zocalo + window unobstructed
    const northWall = assertDefined(
      builtWalled.cutawayWalls.find((w) => w.side === 'north'),
      'wall_north',
    );
    const northWallMeshes = collectVisualMeshes(northWall.object);
    expect(northWallMeshes.length).toBeGreaterThanOrEqual(3);
    const expectedOchre = resolveMaterialColor('ochre_stucco');
    const expectedNavy = resolveMaterialColor('navy_zocalo');
    const wallColors = northWallMeshes.map((m) => (m.material as THREE.MeshStandardMaterial).color);
    expect(wallColors.some((c) => colorDistance(c, expectedOchre) < 0.02)).toBe(true);
    expect(wallColors.some((c) => colorDistance(c, expectedNavy) < 0.02)).toBe(true);

    // door_to_living and abuela's porch window spot are not occluded by any front_house_facade mesh
    const camPos = new THREE.Vector3(0, 6.2, 8.2);
    const ray = new THREE.Raycaster();
    for (const targetPt of [
      new THREE.Vector3(0, 1.1, -2.0), // door_to_living center
      new THREE.Vector3(-2.11, 1.5, -2.3), // abuela spot
    ]) {
      const dir = targetPt.clone().sub(camPos).normalize();
      ray.set(camPos, dir);
      expect(ray.intersectObjects([facadeEntry.group, windowEntry.group], true)).toHaveLength(0);
    }

    // Layer-1 picking still finds ta_fh_front_house and ta_fh_front_window
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => walledDescriptor,
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'family_house_front',
        reducedMotion: true,
        items: [
          { id: 'item_house', position: null, state: 'normal' },
          { id: 'item_window', position: null, state: 'normal' },
        ],
        doorways: [{ id: 'door_to_living', open: false, highlighted: false }],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();
    const winProj = stage.projectTargetToScreen({ kind: 'item', id: 'item_window' });
    expect(winProj).not.toBeNull();
    if (winProj) {
      expect(stage.pickTargetAtScreenPos(winProj.x, winProj.y)).toEqual({
        kind: 'item',
        id: 'item_window',
      });
    }
    const houseProj = stage.projectTargetToScreen({ kind: 'item', id: 'item_house' });
    expect(houseProj).not.toBeNull();
    if (houseProj) {
      const picked = stage.pickTargetAtScreenPos(houseProj.x, houseProj.y);
      expect(picked).not.toBeNull();
    }
    stage.dispose();

    // Unwalled scene (hasNorthWall: false) + standalone buildProceduralPropVisual still render warm ochre facade
    const unwalledDescriptor: StageSceneDescriptor = {
      ...walledDescriptor,
      shell: {
        ...walledDescriptor.shell,
        hasNorthWall: false,
        windows: [],
      },
      props: [facadeProp],
    };
    const builtUnwalled = buildSceneFromDescriptor(unwalledDescriptor, () => null, reg);
    const unwalledFacade = assertDefined(builtUnwalled.propsById.get('front_house_facade'), 'unwalled facade');
    const unwalledMeshes = collectVisualMeshes(unwalledFacade.group, unwalledFacade.hitProxy);
    expect(unwalledMeshes).toHaveLength(1);
    const standaloneGroup = buildProceduralPropVisual(facadeProp, false, reg, undefined, walledDescriptor.shell);
    const standaloneMeshes = collectVisualMeshes(standaloneGroup);
    expect(standaloneMeshes).toHaveLength(1);
    const facadeMesh = assertDefined(standaloneMeshes[0], 'standalone facade mesh');
    const colors = collectUniqueVertexColors(facadeMesh);
    expect(colors.length).toBeGreaterThanOrEqual(3);
    const darkMahogany = resolveMaterialColor('mahogany');
    expect(colors.some((c) => colorDistance(c, expectedOchre) < 0.02)).toBe(true);
    expect(colors.every((c) => colorDistance(c, darkMahogany) < 0.05)).toBe(false);

    for (const color of colors) {
      const hsl = { h: 0, s: 0, l: 0 };
      color.getHSL(hsl);
      const deg = ((hsl.h * 360) % 360 + 360) % 360;
      if (hsl.s >= 0.24 && hsl.l >= 0.1) {
        expect(deg).toBeGreaterThanOrEqual(15);
        expect(deg).toBeLessThan(345);
      }
    }

    reg.disposeAll();
  });

  it('builds distinct multi-tone sculpted geometry (1 draw call each) for doorstep architecture and beach shoreline targets', () => {
    const reg = new DisposableRegistry();
    const darkMahogany = resolveMaterialColor('mahogany');
    const creamTrim = resolveMaterialColor('cream_trim');

    const specs: StageScenePropPlacement[] = [
      makePropPlacement({
        id: 'ta_doorstep_balcony',
        itemId: 'item_balcony',
        bounds3d: { minX: -0.65, minY: 2.12, minZ: -2.74, maxX: 2.55, maxY: 2.75, maxZ: -2.24 },
      }),
      makePropPlacement({
        id: 'ta_doorstep_carport',
        itemId: 'item_carport',
        bounds3d: { minX: -3.05, minY: 0.4, minZ: -2.48, maxX: -1.35, maxY: 2.14, maxZ: -1.52 },
      }),
      makePropPlacement({
        id: 'ta_doorstep_stairs',
        itemId: 'item_stairs',
        bounds3d: { minX: 0.48, minY: 0, minZ: -2.28, maxX: 1.62, maxY: 0.38, maxZ: -1.8 },
      }),
      makePropPlacement({
        id: 'ta_beach_shore_beach',
        itemId: 'item_beach',
        displayKind: 'easel',
        bounds3d: { minX: -2.4, minY: 0, minZ: -1.2, maxX: -1.6, maxY: 1.1, maxZ: -0.4 },
      }),
      makePropPlacement({
        id: 'ta_beach_shore_sea',
        itemId: 'item_sea',
        displayKind: 'easel',
        bounds3d: { minX: -1.2, minY: 0, minZ: -1.2, maxX: -0.4, maxY: 0.9, maxZ: -0.4 },
      }),
      makePropPlacement({
        id: 'ta_beach_shore_sand',
        itemId: 'item_sand',
        displayKind: 'easel',
        bounds3d: { minX: 0.0, minY: 0, minZ: -1.2, maxX: 0.8, maxY: 0.7, maxZ: -0.4 },
      }),
      makePropPlacement({
        id: 'ta_beach_shore_wave',
        itemId: 'item_wave',
        displayKind: 'easel',
        bounds3d: { minX: 1.2, minY: 0, minZ: -1.2, maxX: 2.0, maxY: 1.0, maxZ: -0.4 },
      }),
      makePropPlacement({
        id: 'ta_beach_shore_small_boat',
        itemId: 'item_small_boat',
        displayKind: 'easel',
        bounds3d: { minX: -2.4, minY: 0, minZ: 0.2, maxX: -1.4, maxY: 1.1, maxZ: 1.0 },
      }),
    ];

    for (const spec of specs) {
      const group = buildProceduralPropVisual(spec, false, reg);
      const meshes = collectVisualMeshes(group);
      expect(meshes).toHaveLength(1);
      const mesh = assertDefined(meshes[0], `${spec.id} mesh`);
      const colors = collectUniqueVertexColors(mesh);
      expect(colors.length).toBeGreaterThanOrEqual(2);
      // Never dark mahogany boxes or blank cream easels
      expect(colors.every((c) => colorDistance(c, darkMahogany) < 0.05)).toBe(false);
      expect(colors.every((c) => colorDistance(c, creamTrim) < 0.05)).toBe(false);
      // Multi-part sculpt has substantially more geometry than a single 12-tri box
      const pos = mesh.geometry.getAttribute('position');
      expect(pos.count).toBeGreaterThan(72);

      if (spec.id === 'ta_doorstep_carport') {
        const bbox = new THREE.Box3().setFromObject(mesh);
        // Columns ground to y=0 even when bounds3d.minY=0.4
        expect(bbox.min.y).toBeCloseTo(0, 2);
      }
    }

    reg.disposeAll();
  });

  it('builds readable multi-tone sculpts for named detail props, easels, counters, and default interior_plaster fallback', () => {
    const reg = new DisposableRegistry();
    const darkMahogany = resolveMaterialColor('mahogany');
    const creamTrim = resolveMaterialColor('cream_trim');

    const namedIds = [
      'bathroom_sink',
      'dresser_drawer',
      'living_television',
      'patio_niche_sun',
      'bedroom_room_space',
      'table_plate',
      'table_salt',
      'kitchen_beans',
      'bath_comb',
      'living_guitar',
      'wall_calendar',
      'park_ice_cream',
      'sky_cloud',
      'breeze_wind',
      'sea_fish',
      'cup_water',
      'item_park',
      'item_man',
      'kitchen_counter',
      'generic_easel_sign',
      'generic_unknown_prop',
    ];

    for (const id of namedIds) {
      const spec = makePropPlacement({
        id,
        displayKind: id === 'generic_easel_sign' ? 'easel' : 'architecture',
        bounds3d: { minX: -0.35, minY: 0, minZ: -0.35, maxX: 0.35, maxY: 0.75, maxZ: 0.35 },
      });
      const group = buildProceduralPropVisual(spec, false, reg);
      const meshes = collectVisualMeshes(group);
      expect(meshes).toHaveLength(1);
      const mesh = assertDefined(meshes[0], `${id} mesh`);
      const colors = collectUniqueVertexColors(mesh);
      expect(colors.length).toBeGreaterThanOrEqual(id === 'sky_cloud' ? 1 : 2);
      expect(colors.every((c) => colorDistance(c, darkMahogany) < 0.03)).toBe(false);
      expect(colors.every((c) => colorDistance(c, creamTrim) < 0.03)).toBe(false);
      if (id === 'kitchen_counter' || id === 'generic_unknown_prop') {
        expect(colors.some((c) => colorDistance(c, darkMahogany) < 0.03)).toBe(false);
      }
    }

    const glassSpec = makePropPlacement({
      id: 'item_drinking_glass',
      bounds3d: { minX: -0.1, minY: 0, minZ: -0.1, maxX: 0.1, maxY: 0.25, maxZ: 0.1 },
    });
    const glassGroup = buildProceduralPropVisual(glassSpec, false, reg);
    const glassMeshes = collectVisualMeshes(glassGroup);
    expect(glassMeshes.map((mesh) => mesh.name)).toEqual(['tumbler', 'glass-rim']);
    const glassMesh = assertDefined(glassMeshes[0], 'drinking glass mesh');
    const glassMat = glassMesh.material as THREE.MeshStandardMaterial;
    expect(glassMat.transparent).toBe(true);

    reg.disposeAll();
  });

  it('deduplicates shell windows and binds wall-mounted props to cutaway walls while keeping Layer-1 picking active', async () => {
    const base = makeTestSceneDescriptor('home_living');
    const descriptor: StageSceneDescriptor = {
      ...base,
      shell: {
        ...base.shell,
        windows: [
          {
            id: 'home_living_window',
            wall: 'north',
            position: { x: 0, y: 1.65, z: -3.0 },
            width: 1.04,
            height: 1.12,
            touchAreaId: 'ta_living_window',
          },
        ],
      },
      props: [
        makePropPlacement({
          id: 'ta_living_window',
          touchAreaId: 'ta_living_window',
          itemId: 'item_window',
          surfaceGroup: 'home_living_north_wall',
          position: { x: 0, y: 1.65, z: -3.0 },
          bounds3d: { minX: -0.52, minY: 1.12, minZ: -3.12, maxX: 0.52, maxY: 2.24, maxZ: -2.92 },
          hitBox: { minX: -0.52, minY: 1.12, minZ: -3.12, maxX: 0.52, maxY: 2.24, maxZ: -2.92 },
        }),
        makePropPlacement({
          id: 'living_portrait_brother',
          touchAreaId: 'ta_fh_living_brother',
          itemId: 'item_brother',
          surfaceGroup: 'living_north_wall',
          position: { x: -1.4, y: 1.9, z: -2.95 },
          bounds3d: { minX: -1.65, minY: 1.65, minZ: -3.01, maxX: -1.15, maxY: 2.15, maxZ: -2.89 },
          hitBox: { minX: -1.65, minY: 1.65, minZ: -3.01, maxX: -1.15, maxY: 2.15, maxZ: -2.89 },
        }),
        makePropPlacement({
          id: 'living_television',
          touchAreaId: 'ta_fh_living_television',
          itemId: 'item_television',
          surfaceGroup: 'living_north_wall',
          position: { x: 1.6, y: 1.65, z: -2.95 },
          bounds3d: { minX: 1.29, minY: 1.3, minZ: -3.03, maxX: 1.91, maxY: 2.0, maxZ: -2.87 },
          hitBox: { minX: 1.29, minY: 1.3, minZ: -3.03, maxX: 1.91, maxY: 2.0, maxZ: -2.87 },
        }),
        makePropPlacement({
          id: 'patio_niche_sun',
          touchAreaId: 'ta_fh_patio_sun',
          itemId: 'item_sun',
          surfaceGroup: 'patio_north_wall',
          position: { x: -2.3, y: 1.65, z: -2.95 },
          bounds3d: { minX: -2.58, minY: 1.25, minZ: -3.03, maxX: -2.02, maxY: 2.05, maxZ: -2.87 },
          hitBox: { minX: -2.58, minY: 1.25, minZ: -3.03, maxX: -2.02, maxY: 2.05, maxZ: -2.87 },
        }),
        makePropPlacement({
          id: 'ta_doorstep_balcony',
          touchAreaId: 'ta_doorstep_balcony',
          itemId: 'item_balcony',
          surfaceGroup: 'doorstep_upper_facade',
          position: { x: 0.95, y: 2.42, z: -2.74 },
          bounds3d: { minX: -0.65, minY: 2.12, minZ: -2.99, maxX: 2.55, maxY: 2.75, maxZ: -2.49 },
          hitBox: { minX: -0.65, minY: 2.12, minZ: -2.99, maxX: 2.55, maxY: 2.75, maxZ: -2.49 },
        }),
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    // 1. Shell window prop produces zero duplicate visual meshes while keeping Layer-1 hitProxy
    const winProp = assertDefined(built.propsById.get('ta_living_window'), 'ta_living_window');
    expect(collectVisualMeshes(winProp.group, winProp.hitProxy)).toHaveLength(0);
    expect(winProp.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);

    // 2. Non-window north-wall props are bound into built.wallAttachedVisuals
    const attachedIds = ['living_portrait_brother', 'living_television', 'patio_niche_sun', 'ta_doorstep_balcony'];
    const attachedVisuals = attachedIds.map((id) => {
      const prop = assertDefined(built.propsById.get(id), id);
      const visuals = collectVisualMeshes(prop.group, prop.hitProxy);
      expect(visuals).toHaveLength(1);
      const attachment = assertDefined(
        built.wallAttachedVisuals.find(
          (v) => v.side === 'north' && prop.group.children.includes(v.object),
        ),
        `${id} wallAttachment`,
      );
      return { id, prop, visualObject: attachment.object };
    });

    const occ = new OcclusionManager();
    occ.configureRoom(
      { x: 0, y: 0, z: 0 },
      built.cutawayWalls,
      built.occludableProps,
      [...built.doorwayWallVisuals, ...built.wallAttachedVisuals],
    );
    const cam = new THREE.PerspectiveCamera(44, 1.33, 0.1, 100);

    cam.position.set(6, 5, 6); // SE: north wall visible
    occ.update(cam, { x: 0, y: 0, z: 1.5 });
    for (const item of attachedVisuals) {
      expect(item.visualObject.visible).toBe(true);
    }

    cam.position.set(-6, 5, -6); // NW: north wall cut away
    occ.update(cam, { x: 0, y: 0, z: 1.5 });
    for (const item of attachedVisuals) {
      expect(item.visualObject.visible).toBe(false);
    }

    cam.position.set(6, 5, -6); // NE: north wall cut away
    occ.update(cam, { x: 0, y: 0, z: 1.5 });
    for (const item of attachedVisuals) {
      expect(item.visualObject.visible).toBe(false);
    }

    occ.dispose();
    reg.disposeAll();

    // 3. Full stage integration check: Layer-1 picking remains intact when north wall cuts away
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => descriptor,
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'home_living',
        reducedMotion: true,
        items: [
          { id: 'ta_living_window', position: null, state: 'normal' },
          { id: 'living_television', position: null, state: 'normal' },
        ],
        doorways: [],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    stage.setZoomStep(1);
    stage.setCorner('nw');
    expect(stage.getOcclusionState().hiddenWalls).toContain('north');
    const winProj = stage.projectTargetToScreen({ kind: 'item', id: 'ta_living_window' });
    expect(winProj).not.toBeNull();
    if (winProj) {
      expect(stage.pickTargetAtScreenPos(winProj.x, winProj.y)).toEqual({
        kind: 'item',
        id: 'ta_living_window',
      });
    }
    const tvProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_television' });
    expect(tvProj).not.toBeNull();
    if (tvProj) {
      expect(stage.pickTargetAtScreenPos(tvProj.x, tvProj.y)).toEqual({
        kind: 'item',
        id: 'living_television',
      });
    }

    stage.dispose();
  });

  it('renders low-profile outdoor thresholds for unwalled exits while keeping walled outdoor doors full-height', async () => {
    const base = makeTestSceneDescriptor('park_path');
    const descriptor: StageSceneDescriptor = {
      ...base,
      shell: {
        ...base.shell,
        kind: 'outdoor',
        outdoorKind: 'park',
        atmosphere: 'tropical_park_day',
        hasNorthWall: true,
        hasWestWall: false,
        hasEastWall: false,
      },
      props: [],
      doorways: [
        {
          id: 'door_to_living',
          targetKind: 'room',
          targetRoomId: 'home_living',
          direction: 'north',
          labelKey: null,
          position: { x: 0, y: 0, z: -2.9 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: -2.1 },
          arrival: { x: 0, y: 0, z: -2.1 },
          hitBox: { minX: -0.6, minY: 0, minZ: -3.05, maxX: 0.6, maxY: 2.1, maxZ: -2.75 },
        },
        {
          id: 'park_south_exit',
          targetKind: 'townMap',
          targetRoomId: null,
          direction: 'exit',
          labelKey: null,
          position: { x: 0, y: 0, z: 2.9 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.1 },
          arrival: { x: 0, y: 0, z: 2.1 },
          hitBox: { minX: -0.8, minY: 0, minZ: 2.75, maxX: 0.8, maxY: 0.35, maxZ: 3.05 },
          isFrontThreshold: true,
        },
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    const northDoor = assertDefined(built.doorwaysById.get('door_to_living'), 'door_to_living');
    const southExit = assertDefined(built.doorwaysById.get('park_south_exit'), 'park_south_exit');
    expect(northDoor.isLowProfileThreshold).toBe(false);
    expect(southExit.isLowProfileThreshold).toBe(true);

    northDoor.visualGroup.updateMatrixWorld(true);
    southExit.visualGroup.updateMatrixWorld(true);
    const northBox = new THREE.Box3().setFromObject(northDoor.visualGroup);
    const southBox = new THREE.Box3().setFromObject(southExit.visualGroup);
    expect(northBox.max.y).toBeGreaterThanOrEqual(1.8);
    expect(southBox.max.y).toBeLessThanOrEqual(0.36);

    // Low-profile threshold does not rotate panelPivot sideways on open: true, but glows on highlighted: true
    reconcileDoorwaysState(
      built,
      makeTestSnapshot({
        sceneId: 'park_path',
        doorways: [
          { id: 'door_to_living', open: true, highlighted: false },
          { id: 'park_south_exit', open: true, highlighted: true },
        ],
      }),
    );
    expect(northDoor.panelPivot.rotation.y).toBeCloseTo(-Math.PI * 0.42, 4);
    expect(southExit.panelPivot.rotation.y).toBe(0);
    expect(southExit.highlightMaterial?.emissiveIntensity).toBeCloseTo(0.45, 3);

    // Occlusion hides north walled door on NW/NE while keeping unwalled south threshold visible at SE/SW
    const occ = new OcclusionManager();
    occ.configureRoom(
      { x: 0, y: 0, z: 0 },
      built.cutawayWalls,
      built.occludableProps,
      [...built.doorwayWallVisuals, ...built.wallAttachedVisuals],
    );
    const cam = new THREE.PerspectiveCamera(44, 1.33, 0.1, 100);

    cam.position.set(6, 5, 6); // SE
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(northDoor.visualGroup.visible).toBe(true);
    expect(southExit.visualGroup.visible).toBe(true);

    cam.position.set(-6, 5, 6); // SW
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(southExit.visualGroup.visible).toBe(true);

    cam.position.set(-6, 5, -6); // NW
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(northDoor.visualGroup.visible).toBe(false);

    occ.dispose();
    reg.disposeAll();

    // Stage picking check on south threshold
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => descriptor,
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'park_path',
        reducedMotion: true,
        items: [],
        doorways: [{ id: 'park_south_exit', open: false, highlighted: true }],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();
    stage.setZoomStep(1);
    stage.setCorner('se');
    const proj = stage.projectTargetToScreen({ kind: 'doorway', id: 'park_south_exit' });
    expect(proj).not.toBeNull();
    if (proj) {
      expect(stage.pickTargetAtScreenPos(proj.x, proj.y)).toEqual({
        kind: 'doorway',
        id: 'park_south_exit',
      });
    }
    stage.dispose();
  });

  it('keeps BOTH arms relaxed at sides during idle, crossfades walk->idle cleanly, and preserves grounding under reducedMotion', () => {
    const reg = new DisposableRegistry();
    const { gltf, restLeftHandX, restRightHandX } = makeTPoseSkeletonGltf();
    const char = buildRiggedCharacter(gltf, null, 'hair_short_messy', null, reg);

    const leftHandBone = assertDefined(char.leftHandBone, 'leftHandBone');
    const rightHandBone = assertDefined(char.rightHandBone, 'rightHandBone');
    const leftArmBone = assertDefined(char.leftArmBone, 'leftArmBone');
    const rightArmBone = assertDefined(char.rightArmBone, 'rightArmBone');
    const leftFootBone = assertDefined(char.leftFootBone, 'leftFootBone');
    const rightFootBone = assertDefined(char.rightFootBone, 'rightFootBone');

    const measureHands = (): {
      leftHand: THREE.Vector3;
      rightHand: THREE.Vector3;
      leftShoulder: THREE.Vector3;
      rightShoulder: THREE.Vector3;
      leftFoot: THREE.Vector3;
      rightFoot: THREE.Vector3;
    } => {
      char.root.updateMatrixWorld(true);
      const leftHand = new THREE.Vector3();
      const rightHand = new THREE.Vector3();
      const leftShoulder = new THREE.Vector3();
      const rightShoulder = new THREE.Vector3();
      const leftFoot = new THREE.Vector3();
      const rightFoot = new THREE.Vector3();
      leftHandBone.getWorldPosition(leftHand);
      rightHandBone.getWorldPosition(rightHand);
      leftArmBone.getWorldPosition(leftShoulder);
      rightArmBone.getWorldPosition(rightShoulder);
      leftFootBone.getWorldPosition(leftFoot);
      rightFootBone.getWorldPosition(rightFoot);
      return { leftHand, rightHand, leftShoulder, rightShoulder, leftFoot, rightFoot };
    };

    // 1. Initial grounded standing idle: both hands drop well below shoulders & tuck inward toward hips
    updateCharacterAnimation(char, 0.016, 0.016, 'idle', 0, false);
    const idlePose = measureHands();
    expect(idlePose.leftHand.y).toBeLessThan(idlePose.leftShoulder.y - 0.15);
    expect(idlePose.rightHand.y).toBeLessThan(idlePose.rightShoulder.y - 0.15);
    expect(Math.abs(idlePose.leftHand.x)).toBeLessThan(Math.abs(restLeftHandX) - 0.1);
    expect(Math.abs(idlePose.rightHand.x)).toBeLessThan(Math.abs(restRightHandX) - 0.1);

    // 2. Step walk animation -> walkWeight ramps smoothly toward 1
    let t = 0.016;
    for (let i = 0; i < 16; i += 1) {
      t += 0.02;
      updateCharacterAnimation(char, 0.02, t, 'walk', 0, false);
    }
    expect(char.walkWeight).toBeGreaterThan(0.9);

    // 3. Step back to idle -> walkWeight crossfades back to 0 and both hands return to sides
    for (let i = 0; i < 20; i += 1) {
      t += 0.02;
      updateCharacterAnimation(char, 0.02, t, 'idle', 0, false);
    }
    expect(char.walkWeight).toBe(0);
    const returnedIdle = measureHands();
    expect(returnedIdle.leftHand.y).toBeLessThan(returnedIdle.leftShoulder.y - 0.15);
    expect(returnedIdle.rightHand.y).toBeLessThan(returnedIdle.rightShoulder.y - 0.15);
    expect(Math.abs(returnedIdle.leftHand.x)).toBeLessThan(Math.abs(restLeftHandX) - 0.1);
    expect(Math.abs(returnedIdle.rightHand.x)).toBeLessThan(Math.abs(restRightHandX) - 0.1);

    // 4. reducedMotion: true -> resetCharacterToIdle holds relaxed arms & grounded feet
    updateCharacterAnimation(char, 0.02, t + 0.02, 'walk', 0, false);
    expect(char.walkWeight).toBeGreaterThan(0);
    resetCharacterToIdle(char);
    updateCharacterAnimation(char, 0.02, t + 0.04, 'idle', 0, true);
    expect(char.walkWeight).toBe(0);
    const reducedPose = measureHands();
    expect(reducedPose.leftHand.y).toBeLessThan(reducedPose.leftShoulder.y - 0.15);
    expect(reducedPose.rightHand.y).toBeLessThan(reducedPose.rightShoulder.y - 0.15);
    expect(Math.abs(reducedPose.leftFoot.y - reducedPose.rightFoot.y)).toBeLessThan(0.01);

    reg.disposeAll();
  });

  it('preserves perimeter display and shelf items across all 4 cutaway corners while hiding north wall and painting on NW/NE', () => {
    const base = makeTestSceneDescriptor('colmado_interior');
    const descriptor: StageSceneDescriptor = {
      ...base,
      shell: {
        ...base.shell,
        kind: 'home',
        halfW: 3.5,
        halfD: 3.0,
        hasNorthWall: true,
        hasWestWall: true,
        hasEastWall: true,
        windows: [
          {
            id: 'colmado_north_window',
            wall: 'north',
            position: { x: 0, y: 1.65, z: -3.0 },
            width: 1.0,
            height: 1.1,
            touchAreaId: 'ta_colmado_window',
          },
        ],
      },
      props: [
        makePropPlacement({
          id: 'ta_colmado_window',
          touchAreaId: 'ta_colmado_window',
          itemId: 'item_window',
          surfaceGroup: 'room_north_wall',
          position: { x: 0, y: 1.65, z: -3.0 },
          bounds3d: { minX: -0.5, minY: 1.1, minZ: -3.08, maxX: 0.5, maxY: 2.2, maxZ: -2.92 },
          hitBox: { minX: -0.5, minY: 1.1, minZ: -3.08, maxX: 0.5, maxY: 2.2, maxZ: -2.92 },
        }),
        makePropPlacement({
          id: 'shop_north_painting',
          touchAreaId: 'ta_shop_painting',
          itemId: 'item_painting',
          surfaceGroup: 'room_north_wall',
          position: { x: -1.6, y: 1.75, z: -2.95 },
          bounds3d: { minX: -1.9, minY: 1.45, minZ: -3.02, maxX: -1.3, maxY: 2.05, maxZ: -2.88 },
          hitBox: { minX: -1.9, minY: 1.45, minZ: -3.02, maxX: -1.3, maxY: 2.05, maxZ: -2.88 },
        }),
        makePropPlacement({
          id: 'diner_counter_plate',
          touchAreaId: 'ta_diner_plate',
          itemId: 'item_plate',
          surfaceGroup: 'generic_north',
          position: { x: -0.7, y: 0.72, z: -2.8 },
          bounds3d: { minX: -0.9, minY: 0.72, minZ: -2.92, maxX: -0.5, maxY: 0.84, maxZ: -2.68 },
          hitBox: { minX: -0.9, minY: 0.72, minZ: -2.92, maxX: -0.5, maxY: 0.84, maxZ: -2.68 },
        }),
        makePropPlacement({
          id: 'diner_southeast_cup',
          touchAreaId: 'ta_diner_cup',
          itemId: 'item_drinking_glass',
          surfaceGroup: 'generic_southEast',
          position: { x: 3.24, y: 0.72, z: 2.7 },
          bounds3d: { minX: 3.12, minY: 0.72, minZ: 2.55, maxX: 3.36, maxY: 0.96, maxZ: 2.84 },
          hitBox: { minX: 3.12, minY: 0.72, minZ: 2.55, maxX: 3.36, maxY: 0.96, maxZ: 2.84 },
        }),
        makePropPlacement({
          id: 'colmado_shelf_beans',
          touchAreaId: 'ta_colmado_beans',
          itemId: 'item_beans',
          surfaceGroup: 'colmado_north_shelves',
          position: { x: 1.28, y: 1.38, z: -2.8 },
          bounds3d: { minX: 1.1, minY: 1.38, minZ: -2.94, maxX: 1.45, maxY: 1.62, maxZ: -2.66 },
          hitBox: { minX: 1.1, minY: 1.38, minZ: -2.94, maxX: 1.45, maxY: 1.62, maxZ: -2.66 },
        }),
        makePropPlacement({
          id: 'colmado_top_shelf_sugar',
          touchAreaId: 'ta_colmado_sugar',
          itemId: 'item_sugar',
          surfaceGroup: 'colmado_north_shelves',
          position: { x: 1.74, y: 2.02, z: -2.8 },
          bounds3d: { minX: 1.6, minY: 2.02, minZ: -2.92, maxX: 1.88, maxY: 2.26, maxZ: -2.68 },
          hitBox: { minX: 1.6, minY: 2.02, minZ: -2.92, maxX: 1.88, maxY: 2.26, maxZ: -2.68 },
        }),
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    const northWall = assertDefined(
      built.cutawayWalls.find((w) => w.side === 'north'),
      'north cutaway wall',
    );
    const paintingProp = assertDefined(built.propsById.get('shop_north_painting'), 'shop_north_painting');
    const paintingAttachment = assertDefined(
      built.wallAttachedVisuals.find(
        (v) => v.side === 'north' && paintingProp.group.children.includes(v.object),
      ),
      'shop_north_painting wallAttachment',
    );

    const displayIds = [
      'diner_counter_plate',
      'diner_southeast_cup',
      'colmado_shelf_beans',
      'colmado_top_shelf_sugar',
    ];
    const displayEntries = displayIds.map((id) => {
      const prop = assertDefined(built.propsById.get(id), id);
      const meshes = collectVisualMeshes(prop.group, prop.hitProxy);
      expect(meshes.length).toBeGreaterThanOrEqual(1);
      expect(built.wallAttachedVisuals.some((v) => prop.group.children.includes(v.object))).toBe(false);
      return { id, prop, meshes };
    });

    const occ = new OcclusionManager();
    occ.configureRoom(
      { x: 0, y: 0, z: 0 },
      built.cutawayWalls,
      built.occludableProps,
      [...built.doorwayWallVisuals, ...built.wallAttachedVisuals],
    );
    const cam = new THREE.PerspectiveCamera(44, 1.33, 0.1, 100);

    const corners: ReadonlyArray<{
      readonly name: string;
      readonly pos: readonly [number, number, number];
      readonly expectNorthVisible: boolean;
    }> = [
      { name: 'se', pos: [6, 5, 6], expectNorthVisible: true },
      { name: 'sw', pos: [-6, 5, 6], expectNorthVisible: true },
      { name: 'nw', pos: [-6, 5, -6], expectNorthVisible: false },
      { name: 'ne', pos: [6, 5, -6], expectNorthVisible: false },
    ];

    for (const corner of corners) {
      cam.position.set(corner.pos[0], corner.pos[1], corner.pos[2]);
      occ.update(cam, { x: 0, y: 0, z: 1.5 });
      expect(northWall.object.visible, `${corner.name} north wall`).toBe(corner.expectNorthVisible);
      expect(paintingAttachment.object.visible, `${corner.name} painting`).toBe(corner.expectNorthVisible);
      for (const item of displayEntries) {
        for (const mesh of item.meshes) {
          expect(mesh.visible, `${corner.name} ${item.id} mesh`).toBe(true);
          expect(mesh.parent?.visible ?? true, `${corner.name} ${item.id} parent`).toBe(true);
        }
      }
    }

    occ.dispose();
    reg.disposeAll();
  });

  it('isolates beach_shade room prefixes from semantic sculpt matching while preserving facade and room_space sculpts', () => {
    const reg = new DisposableRegistry();
    const beachSand = resolveMaterialColor('beach_sand');
    const whitePlaster = resolveMaterialColor('white_plaster');
    const coastalWater = resolveMaterialColor('coastal_water');
    const cedarRafters = resolveMaterialColor('cedar_rafters');
    const ochreStucco = resolveMaterialColor('ochre_stucco');
    const navyZocalo = resolveMaterialColor('navy_zocalo');
    const bedroomRug = resolveMaterialColor('bedroom_rug');
    const windowGlow = resolveMaterialColor('window_glow');

    const beachSpec = makePropPlacement({
      id: 'ta_beach_shade_beach',
      touchAreaId: 'ta_beach_shade_beach',
      itemId: 'item_beach',
      displayKind: 'easel',
    });
    const cloudSpec = makePropPlacement({
      id: 'ta_beach_shade_cloud',
      touchAreaId: 'ta_beach_shade_cloud',
      itemId: 'item_cloud',
      displayKind: 'easel',
    });
    const windSpec = makePropPlacement({
      id: 'ta_beach_shade_wind',
      touchAreaId: 'ta_beach_shade_wind',
      itemId: 'item_wind',
      displayKind: 'easel',
    });
    const hatSpec = makePropPlacement({
      id: 'ta_beach_shade_hat',
      touchAreaId: 'ta_beach_shade_hat',
      itemId: 'item_hat',
      displayKind: 'easel',
    });

    const getMeshColors = (spec: StageScenePropPlacement): { readonly mesh: THREE.Mesh; readonly colors: THREE.Color[] } => {
      const group = buildProceduralPropVisual(spec, false, reg);
      const meshes = collectVisualMeshes(group);
      expect(meshes).toHaveLength(1);
      const mesh = assertDefined(meshes[0], `${spec.id} mesh`);
      return { mesh, colors: collectUniqueVertexColors(mesh) };
    };

    const beach = getMeshColors(beachSpec);
    expect(beach.colors.some((c) => colorDistance(c, beachSand) < 0.02)).toBe(true);

    const cloud = getMeshColors(cloudSpec);
    expect(cloud.colors.some((c) => colorDistance(c, beachSand) < 0.02)).toBe(false);
    expect(cloud.colors.every((c) => colorDistance(c, whitePlaster) < 0.02)).toBe(true);

    const wind = getMeshColors(windSpec);
    expect(wind.colors.some((c) => colorDistance(c, beachSand) < 0.02)).toBe(false);
    expect(wind.colors.some((c) => colorDistance(c, coastalWater) < 0.02)).toBe(true);
    expect(wind.colors.some((c) => colorDistance(c, whitePlaster) < 0.02)).toBe(true);

    const hat = getMeshColors(hatSpec);
    expect(hat.colors.some((c) => colorDistance(c, beachSand) < 0.02)).toBe(false);
    expect(hat.colors.some((c) => colorDistance(c, cedarRafters) < 0.02)).toBe(true);
    expect(hat.colors.some((c) => colorDistance(c, coastalWater) < 0.02)).toBe(true);
    expect(hat.colors.some((c) => colorDistance(c, ochreStucco) < 0.02)).toBe(true);
    expect(hat.colors.some((c) => colorDistance(c, windowGlow) < 0.02)).toBe(true);

    // Structural facade & room_space pads with generic itemIds still hit their specialized sculpts
    const facade = getMeshColors(
      makePropPlacement({
        id: 'front_house_facade',
        touchAreaId: 'ta_fh_front_house',
        itemId: 'item_house',
        displayKind: 'architecture',
        bounds3d: { minX: -1.5, minY: 0, minZ: -2.1, maxX: 1.5, maxY: 2.5, maxZ: -1.8 },
      }),
    );
    expect(facade.colors.some((c) => colorDistance(c, ochreStucco) < 0.02)).toBe(true);
    expect(facade.colors.some((c) => colorDistance(c, navyZocalo) < 0.02)).toBe(true);

    for (const [id, itemId] of [
      ['bedroom_room_space', 'item_bedroom'],
      ['bath_room_space', 'item_bathroom'],
    ] as const) {
      const pad = getMeshColors(
        makePropPlacement({
          id,
          touchAreaId: id,
          itemId,
          displayKind: 'architecture',
          bounds3d: { minX: -1, minY: 0, minZ: -1, maxX: 1, maxY: 0.4, maxZ: 1 },
        }),
      );
      expect(pad.colors.some((c) => colorDistance(c, bedroomRug) < 0.02)).toBe(true);
      const box = new THREE.Box3().setFromObject(pad.mesh);
      expect(box.max.y - box.min.y).toBeLessThanOrEqual(0.05);
    }

    reg.disposeAll();
  });

  it('makes room_space and area hit zones hit-only while keeping non-interactive support furniture visible (#1703)', async () => {
    const base = makeTestSceneDescriptor('family_house_kitchen');
    const descriptor: StageSceneDescriptor = {
      ...base,
      props: [
        makePropPlacement({
          id: 'bedroom_room_space',
          touchAreaId: 'ta_fh_bedroom_bedroom',
          itemId: 'item_bedroom',
          displayKind: 'architecture',
          bounds3d: { minX: -1.3, minY: 0, minZ: -0.75, maxX: 1.8, maxY: 0.14, maxZ: 1.45 },
          hitBox: { minX: -1.3, minY: 0, minZ: -0.75, maxX: 1.8, maxY: 0.14, maxZ: 1.45 },
        }),
        makePropPlacement({
          id: 'bath_room_space',
          touchAreaId: 'ta_fh_bathroom_bathroom',
          itemId: 'item_bathroom',
          displayKind: 'architecture',
          bounds3d: { minX: -2.6, minY: 0, minZ: -0.78, maxX: -1.5, maxY: 0.1, maxZ: -0.06 },
          hitBox: { minX: -2.6, minY: 0, minZ: -0.78, maxX: -1.5, maxY: 0.1, maxZ: -0.06 },
        }),
        makePropPlacement({
          id: 'kitchen_counter_area',
          touchAreaId: 'ta_fh_kitchen_kitchen',
          itemId: 'item_kitchen',
          displayKind: 'architecture',
          bounds3d: { minX: 0.11, minY: 0.88, minZ: -3.25, maxX: 0.79, maxY: 1.2, maxZ: -2.79 },
          hitBox: { minX: 0.11, minY: 0.88, minZ: -3.25, maxX: 0.79, maxY: 1.2, maxZ: -2.79 },
        }),
        makePropPlacement({
          id: 'kitchen_counter_main_support',
          touchAreaId: null,
          itemId: null,
          displayKind: 'architecture',
          bounds3d: { minX: -0.44, minY: 0, minZ: -3.46, maxX: 3.28, maxY: 0.88, maxZ: -2.58 },
          hitBox: { minX: -0.44, minY: 0, minZ: -3.46, maxX: 3.28, maxY: 0.88, maxZ: -2.58 },
          interactive: false,
        }),
        makePropPlacement({
          id: 'bath_vanity_cabinet',
          touchAreaId: null,
          itemId: null,
          displayKind: 'architecture',
          bounds3d: { minX: 0.03, minY: 0, minZ: -3.01, maxX: 1.67, maxY: 0.86, maxZ: -2.23 },
          hitBox: { minX: 0.03, minY: 0, minZ: -3.01, maxX: 1.67, maxY: 0.86, maxZ: -2.23 },
          interactive: false,
        }),
        makePropPlacement({
          id: 'living_side_table_support',
          touchAreaId: null,
          itemId: null,
          displayKind: 'architecture',
          bounds3d: { minX: -3.39, minY: 0, minZ: -2.69, maxX: -2.71, maxY: 0.58, maxZ: -2.01 },
          hitBox: { minX: -3.39, minY: 0, minZ: -2.69, maxX: -2.71, maxY: 0.58, maxZ: -2.01 },
          interactive: false,
        }),
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);
    for (const hitOnlyId of ['bedroom_room_space', 'bath_room_space', 'kitchen_counter_area']) {
      const entry = assertDefined(built.propsById.get(hitOnlyId), hitOnlyId);
      expect(collectVisualMeshes(entry.group, entry.hitProxy), hitOnlyId).toHaveLength(0);
      expect(entry.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    }

    const darkMahogany = resolveMaterialColor('mahogany');
    for (const supportId of [
      'kitchen_counter_main_support',
      'bath_vanity_cabinet',
      'living_side_table_support',
    ]) {
      const entry = assertDefined(built.propsById.get(supportId), supportId);
      const meshes = collectVisualMeshes(entry.group, entry.hitProxy);
      expect(meshes, supportId).toHaveLength(1);
      const mesh = assertDefined(meshes[0], `${supportId} mesh`);
      const colors = collectUniqueVertexColors(mesh);
      expect(colors.some((c) => colorDistance(c, darkMahogany) < 0.03)).toBe(false);
    }

    // Verify Layer-1 picking works for hit-only zones in stage
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => descriptor,
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        sceneId: 'family_house_kitchen',
        reducedMotion: true,
        actors: [
          {
            ...assertDefined(makeTestSnapshot().actors[0], 'player actor'),
            position: { x: 108, y: 340 },
          },
        ],
        items: [
          { id: 'item_bedroom', position: null, state: 'normal' },
          { id: 'item_bathroom', position: null, state: 'normal' },
          { id: 'item_kitchen', position: null, state: 'normal' },
        ],
        doorways: [],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();
    stage.setZoomStep(1);
    stage.setCorner('se');
    for (const itemId of ['item_bedroom', 'item_bathroom', 'item_kitchen']) {
      const proj = stage.projectTargetToScreen({ kind: 'item', id: itemId });
      expect(proj).not.toBeNull();
      if (proj) {
        expect(stage.pickTargetAtScreenPos(proj.x, proj.y)).toEqual({
          kind: 'item',
          id: itemId,
        });
      }
    }
    stage.dispose();
    reg.disposeAll();
  });

  it('distinguishes drinking glasses from shower glass partitions, renders plate/portraits/markers, and renders GLB-less category fallbacks (#1703)', () => {
    const reg = new DisposableRegistry();
    const darkMahogany = resolveMaterialColor('mahogany');
    const interiorPlaster = resolveMaterialColor('interior_plaster');

    // Drinking glasses have a distinct rim and the porch glass has visible water.
    for (const glassSpec of [
      makePropPlacement({
        id: 'front_drinking_glass',
        touchAreaId: 'ta_fh_front_drinking_glass',
        itemId: 'item_drinking_glass',
        bounds3d: { minX: 2.39, minY: 0.84, minZ: -1.19, maxX: 2.53, maxY: 1.04, maxZ: -1.05 },
      }),
      makePropPlacement({
        id: 'table_glass',
        touchAreaId: 'ta_table_glass',
        itemId: 'item_glass',
        bounds3d: { minX: -0.08, minY: 0.75, minZ: -0.08, maxX: 0.08, maxY: 0.95, maxZ: 0.08 },
      }),
    ]) {
      const g = buildProceduralPropVisual(glassSpec, false, reg);
      const meshes = collectVisualMeshes(g);
      expect(meshes.map((mesh) => mesh.name)).toEqual(glassSpec.id === 'front_drinking_glass'
        ? ['liquid', 'meniscus', 'tumbler', 'glass-rim'] : ['tumbler', 'glass-rim']);
      const mat = assertDefined(meshes[0], `${glassSpec.id} mesh`).material as THREE.MeshStandardMaterial;
      expect(mat.transparent).toBe(true);
    }

    // Tall shower glass partition -> 2 meshes (posts + glass pane)
    const showerGroup = buildProceduralPropVisual(
      makePropPlacement({
        id: 'bath_shower_glass',
        itemId: 'item_shower_glass',
        bounds3d: { minX: -1.5, minY: 0, minZ: -2.0, maxX: -0.5, maxY: 2.0, maxZ: -1.9 },
      }),
      false,
      reg,
    );
    expect(collectVisualMeshes(showerGroup)).toHaveLength(2);

    // Plate, portraits, painting, markers render specific sculpts (not generic interior_plaster box or mahogany)
    const plateGroup = buildProceduralPropVisual(
      makePropPlacement({
        id: 'living_dinner_plate',
        touchAreaId: 'ta_fh_living_dinner',
        itemId: 'item_dinner',
        bounds3d: { minX: -3.87, minY: 0.765, minZ: 0.63, maxX: -3.61, maxY: 0.945, maxZ: 0.89 },
      }),
      false,
      reg,
    );
    const plateMeshes = collectVisualMeshes(plateGroup);
    expect(plateMeshes).toHaveLength(1);
    const plateColors = collectUniqueVertexColors(assertDefined(plateMeshes[0], 'plate mesh'));
    expect(plateColors.some((c) => colorDistance(c, resolveMaterialColor('white_plaster')) < 0.02)).toBe(true);
    expect(plateColors.some((c) => colorDistance(c, interiorPlaster) < 0.02)).toBe(false);

    for (const [id, itemId] of [
      ['living_portrait_brother', 'item_brother'],
      ['living_portrait_sister', 'item_sister'],
      ['living_portrait_baby', 'item_baby'],
      ['living_portrait_family', 'item_family'],
      ['bedroom_night_painting', 'item_night'],
      ['patio_girl_marker', 'item_girl'],
      ['patio_boy_marker', 'item_boy'],
    ] as const) {
      const artGroup = buildProceduralPropVisual(
        makePropPlacement({
          id,
          itemId,
          displayKind: 'architecture',
          bounds3d: { minX: -0.25, minY: 1.5, minZ: -3.0, maxX: 0.25, maxY: 2.0, maxZ: -2.88 },
        }),
        false,
        reg,
      );
      const artMeshes = collectVisualMeshes(artGroup);
      expect(artMeshes, id).toHaveLength(1);
      const colors = collectUniqueVertexColors(assertDefined(artMeshes[0], `${id} mesh`));
      expect(colors.some((c) => colorDistance(c, resolveMaterialColor('coastal_water')) < 0.02), id).toBe(true);
      expect(colors.some((c) => colorDistance(c, darkMahogany) < 0.03), id).toBe(false);
    }

    // GLB-less category fallbacks: seating/beds, appliances, food/drinks, animals
    for (const [id, itemId] of [
      ['living_sofa_prop', 'item_sofa'],
      ['bedroom_bed_prop', 'item_bed'],
      ['front_chair_1', 'item_chair'],
      ['kitchen_fridge_prop', 'item_fridge'],
      ['decor_kitchen_stove', 'item_stove'],
      ['decor_front_dog', 'item_dog'],
      ['decor_front_coqui', 'item_coqui'],
      ['kitchen_bread', 'item_bread'],
      ['kitchen_apple', 'item_apple'],
    ] as const) {
      const fbGroup = buildProceduralPropVisual(
        makePropPlacement({
          id,
          itemId,
          displayKind: 'glb',
          bounds3d: { minX: -0.45, minY: 0, minZ: -0.45, maxX: 0.45, maxY: 0.9, maxZ: 0.45 },
        }),
        false,
        reg,
      );
      const fbMeshes = collectVisualMeshes(fbGroup);
      expect(fbMeshes, itemId).toHaveLength(1);
      const mesh = assertDefined(fbMeshes[0], `${itemId} mesh`);
      const colors = collectUniqueVertexColors(mesh);
      expect(colors.length, itemId).toBeGreaterThanOrEqual(2);
      expect(colors.every((c) => colorDistance(c, darkMahogany) < 0.03), itemId).toBe(false);
      if (itemId !== 'item_stove') {
        expect(colors.some((c) => colorDistance(c, darkMahogany) < 0.03), itemId).toBe(false);
      } else {
        expect(colors.some((c) => colorDistance(c, resolveMaterialColor('white_plaster')) < 0.02)).toBe(true);
      }
      expect(colors.every((c) => colorDistance(c, interiorPlaster) < 0.03), itemId).toBe(false);
    }

    reg.disposeAll();
  });

  it('keeps south doorways non-occluding on entry in family_house_front and interior rooms while preserving Layer-1 picking (#1703)', async () => {
    const reg = new DisposableRegistry();

    // 1. family_house_front: unwalled south exit renders low-profile threshold, zero raycast occlusion from entry camera
    const baseFront = makeTestSceneDescriptor('family_house_front');
    const frontDescriptor: StageSceneDescriptor = {
      ...baseFront,
      shell: {
        ...baseFront.shell,
        kind: 'outdoor',
        outdoorKind: 'plaza',
        halfW: 3.6,
        halfD: 3.15,
        hasNorthWall: true,
        hasWestWall: false,
        hasEastWall: false,
      },
      spawn: { x: 0, y: 0, z: 2.68 },
      camera: {
        position: { x: 0, y: 6.2, z: 8.2 },
        target: { x: 0, y: 0.7, z: -0.4 },
        fov: 45,
        supportsCornerTurn: false,
      },
      props: [],
      doorways: [
        {
          id: 'exit_to_town_map',
          targetKind: 'townMap',
          targetRoomId: null,
          direction: 'exit',
          labelKey: null,
          position: { x: 0, y: 0, z: 3.05 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.85 },
          arrival: { x: 0, y: 0, z: 2.68 },
          hitBox: { minX: -0.9, minY: 0, minZ: 2.75, maxX: 0.9, maxY: 0.35, maxZ: 3.25 },
          isFrontThreshold: true,
        },
      ],
    };

    const builtFront = buildSceneFromDescriptor(frontDescriptor, () => null, reg);
    const exitDoor = assertDefined(builtFront.doorwaysById.get('exit_to_town_map'), 'exit_to_town_map');
    expect(exitDoor.isLowProfileThreshold).toBe(true);
    exitDoor.visualGroup.updateMatrixWorld(true);
    const exitBox = new THREE.Box3().setFromObject(exitDoor.visualGroup);
    expect(exitBox.max.y).toBeLessThanOrEqual(0.36);
    const plateMesh = exitDoor.panelPivot.children[0];
    expect(plateMesh).toBeDefined();
    if (plateMesh) {
      const plateBox = new THREE.Box3().setFromObject(plateMesh);
      expect(plateBox.max.y).toBeLessThanOrEqual(0.06);
    }

    const camPos = new THREE.Vector3(0, 6.2, 8.2);
    const ray = new THREE.Raycaster();
    for (const playerPt of [
      new THREE.Vector3(0, 0.15, 2.68), // feet
      new THREE.Vector3(0, 0.95, 2.68), // torso
    ]) {
      const dir = playerPt.clone().sub(camPos).normalize();
      ray.set(camPos, dir);
      ray.far = playerPt.distanceTo(camPos);
      expect(ray.intersectObjects([exitDoor.visualGroup], true)).toHaveLength(0);
    }

    // 2. Interior rooms hide south doorway visualGroup on entry while Layer-1 doorway picking still succeeds
    for (const [roomId, doorwayId] of [
      ['family_house_living', 'door_to_front'],
      ['family_house_bedroom', 'door_to_living'],
      ['family_house_bathroom', 'door_to_living'],
      ['family_house_kitchen', 'door_to_living'],
      ['home_living', 'door_to_doorstep'],
    ] as const) {
      const base = makeTestSceneDescriptor(roomId);
      const interiorDescriptor: StageSceneDescriptor = {
        ...base,
        props: [],
        doorways: [
          {
            id: doorwayId,
            targetKind: 'room',
            targetRoomId: 'family_house_front',
            direction: 'south',
            labelKey: null,
            position: { x: 0, y: 0, z: 3.0 },
            rotationY: 0,
            walkTo: { x: 0, y: 0, z: 2.2 },
            arrival: { x: 0, y: 0, z: 2.0 },
            hitBox: { minX: -0.75, minY: 0, minZ: 2.7, maxX: 0.75, maxY: 0.45, maxZ: 3.3 },
            isFrontThreshold: true,
          },
        ],
      };

      const built = buildSceneFromDescriptor(interiorDescriptor, () => null, reg);
      const southDoor = assertDefined(built.doorwaysById.get(doorwayId), doorwayId);
      const occ = new OcclusionManager();
      occ.configureRoom(
        { x: 0, y: 0, z: 0 },
        built.cutawayWalls,
        built.occludableProps,
        [...built.doorwayWallVisuals, ...built.wallAttachedVisuals],
      );
      const entryCam = new THREE.PerspectiveCamera(45, 1.33, 0.1, 100);
      entryCam.position.set(0, 6.2, 8.2);
      occ.update(entryCam, { x: 0, y: 0, z: 2.0 });
      expect(southDoor.visualGroup.visible, `${roomId} south doorway visualGroup`).toBe(false);
      occ.dispose();

      const mock = createMockRendererHandle();
      const factory = createTownStageFactory({
        createRenderer: mock.createRenderer,
        sceneResolver: () => interiorDescriptor,
      });
      const mount = document.createElement('div');
      const stage = await factory.create(mount, {
        initial: makeTestSnapshot({
          sceneId: roomId,
          reducedMotion: true,
          items: [],
          doorways: [{ id: doorwayId, open: false, highlighted: false }],
        }),
        viewport: DEFAULT_VIEWPORT,
        quality: MOBILE_TOWN_STAGE_QUALITY,
        assets: (id) => id,
      });
      await flushMicrotasks();
      const proj = stage.projectTargetToScreen({ kind: 'doorway', id: doorwayId });
      expect(proj, `${roomId} ${doorwayId} projection`).not.toBeNull();
      if (proj) {
        expect(stage.pickTargetAtScreenPos(proj.x, proj.y)).toEqual({
          kind: 'doorway',
          id: doorwayId,
        });
      }
      stage.dispose();
    }

    reg.disposeAll();
  });
});
