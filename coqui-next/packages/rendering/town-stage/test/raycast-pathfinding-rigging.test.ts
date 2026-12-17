// @vitest-environment jsdom
import fs from 'node:fs';
import path from 'node:path';
import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  attachHandProp,
  auditRoomLayout,
  buildFallbackCharacter,
  buildRiggedCharacter,
  buildSceneFromDescriptor,
  clearHandProp,
  createTownStageFactory,
  DisposableRegistry,
  findPath,
  HITBOX_LAYER,
  runDisconnectedBarrierCheck,
  snapPointToWalkable,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeSkeletonBodyGltf(): GLTF {
  const root = new THREE.Group();
  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.55, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.25, 0);
  hips.add(spine);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.3, 0);
  spine.add(head);

  const rightArm = new THREE.Bone();
  rightArm.name = 'RightArm';
  rightArm.position.set(-0.2, 0.2, 0);
  spine.add(rightArm);

  const rightForeArm = new THREE.Bone();
  rightForeArm.name = 'RightForeArm';
  rightForeArm.position.set(-0.18, -0.1, 0);
  rightArm.add(rightForeArm);

  const rightHand = new THREE.Bone();
  rightHand.name = 'RightHand';
  rightHand.position.set(-0.15, -0.1, 0);
  rightForeArm.add(rightHand);

  const leftFoot = new THREE.Bone();
  leftFoot.name = 'LeftFoot';
  leftFoot.position.set(0.1, -0.55, 0);
  hips.add(leftFoot);

  const rightFoot = new THREE.Bone();
  rightFoot.name = 'RightFoot';
  rightFoot.position.set(-0.1, -0.55, 0);
  hips.add(rightFoot);

  const geo = new THREE.BoxGeometry(0.3, 1.1, 0.2);
  geo.translate(0, 0.55, 0);
  const mat = new THREE.MeshStandardMaterial();
  const mesh = new THREE.Mesh(geo, mat);
  root.add(hips, mesh);

  const walkTrack = new THREE.QuaternionKeyframeTrack(
    'RightArm.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0.2, 0, 0, 0.98, 0, 0, 0, 1],
  );
  const walkClip = new THREE.AnimationClip('walk', 1.0, [walkTrack]);

  return {
    scene: root,
    scenes: [root],
    animations: [walkClip],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

describe('Raycast picking, A* pathfinding, rigging, and zero-React check', () => {
  it('picks interactables with zero drift using projected hitbox centers and falls back to floor TownPoint', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    stage.setCorner('sw');
    stage.setZoomStep(1); // overview so all targets are clearly inside viewport and unobstructed

    const targets = [
      { kind: 'actor' as const, id: 'player' },
      { kind: 'item' as const, id: 'sofa' },
      { kind: 'doorway' as const, id: 'door_to_kitchen' },
    ];

    for (const target of targets) {
      const proj = stage.projectTargetToScreen(target);
      expect(proj).not.toBeNull();
      expect(proj?.visible).toBe(true);
      if (proj) {
        const picked = stage.pickTargetAtScreenPos(proj.x, proj.y);
        expect(picked).toEqual(target);
      }
    }

    // Floor point fallback when clicking open floor area
    const openFloorProj = stage.projectTargetToScreen({
      kind: 'point',
      point: { x: 60, y: 330 },
    });
    expect(openFloorProj).not.toBeNull();
    if (openFloorProj) {
      const pickedFloor = stage.pickTargetAtScreenPos(openFloorProj.x, openFloorProj.y);
      expect(pickedFloor?.kind).toBe('point');
    }

    stage.dispose();
  });

  it('verifies A* pathfinding, barrier checks, walkable snapping, and layout auditing', () => {
    expect(runDisconnectedBarrierCheck()).toBe(true);

    const bounds = { minX: -3, maxX: 3, minZ: -3, maxZ: 3 };
    const obstacles = [{ id: 'center', minX: -0.5, maxX: 0.5, minZ: -0.5, maxZ: 0.5 }];
    const path = findPath({ x: 0, y: 0, z: 1.5 }, { x: 0, y: 0, z: -1.5 }, bounds, obstacles);
    expect(path.reachable).toBe(true);
    expect(path.points.length).toBeGreaterThan(1);

    const snapped = snapPointToWalkable({ x: 0, y: 0, z: 0 }, bounds, obstacles);
    expect(snapped).not.toBeNull();

    const audit = auditRoomLayout('test_room', { x: 0, y: 0, z: 1.5 }, bounds, obstacles, [
      { id: 'far', walkTo: { x: 0, y: 0, z: -1.5 } },
    ]);
    expect(audit.ok).toBe(true);
  });

  it('animates fallback and rigged characters across idle, walk, talk, wave, head-look, and hand props', () => {
    const reg = new DisposableRegistry();
    const fallback = buildFallbackCharacter(DEFAULT_APPEARANCE, reg);
    updateCharacterAnimation(fallback, 0.05, 0.25, 'walk', 0, false);
    updateCharacterAnimation(fallback, 0.05, 0.3, 'wave', 0, false);
    updateCharacterAnimation(fallback, 0.05, 0.35, 'talk', 0, false);
    updateNpcHeadLook(fallback, new THREE.Vector3(1.5, 0, 1.5), 0.1, false);
    expect(fallback.headLookYaw).not.toBe(0);

    const propGltf = {
      scene: new THREE.Group(),
      scenes: [],
      animations: [],
      cameras: [],
      asset: { version: '2.0' },
      userData: {},
    } as unknown as GLTF;
    propGltf.scene.add(new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.2, 0.1), new THREE.MeshStandardMaterial()));
    attachHandProp(fallback, propGltf, 0.22);
    expect(fallback.heldPropGroup).not.toBeNull();
    clearHandProp(fallback);
    expect(fallback.heldPropGroup).toBeNull();

    const bodyGltf = makeSkeletonBodyGltf();
    const rigged = buildRiggedCharacter(bodyGltf, null, 'hair_short_messy', null, reg);
    updateCharacterAnimation(rigged, 0.05, 0.4, 'idle', 0, false);
    updateCharacterAnimation(rigged, 0.05, 0.45, 'wave', 0, false);
    updateCharacterAnimation(rigged, 0.05, 0.5, 'talk', 0, false);
    updateNpcHeadLook(rigged, new THREE.Vector3(1, 0, 1), 0.1, false);

    reg.disposeAll();
  });

  it('builds custom sculpt geometry (SphereGeometry for patio_ball_big) and non-black doorway highlight emissive', () => {
    const base = makeTestSceneDescriptor('patio_sculpt_room');
    const descriptor = {
      ...base,
      props: [
        {
          id: 'patio_ball_big',
          touchAreaId: null,
          itemId: 'patio_ball_big',
          modelId: null,
          displayKind: 'custom_sculpt' as const,
          position: { x: 0, y: 0, z: 0 },
          rotationY: 0,
          bounds3d: { minX: -0.3, minY: 0, minZ: -0.3, maxX: 0.3, maxY: 0.6, maxZ: 0.3 },
          hitBox: { minX: -0.35, minY: 0, minZ: -0.35, maxX: 0.35, maxY: 0.7, maxZ: 0.35 },
          walkTo: null,
          faceTarget: { x: 0, y: 0.3, z: 0 },
          interactive: true,
        },
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);
    const ball = built.propsById.get('patio_ball_big');
    expect(ball).toBeDefined();
    let foundSphere = false;
    ball?.group.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.geometry instanceof THREE.SphereGeometry) {
        foundSphere = true;
      }
    });
    expect(foundSphere).toBe(true);

    const door = built.doorwaysById.get('door_to_kitchen');
    expect(door?.highlightMaterial).not.toBeNull();
    const emissiveSum =
      (door?.highlightMaterial?.emissive.r ?? 0) +
      (door?.highlightMaterial?.emissive.g ?? 0) +
      (door?.highlightMaterial?.emissive.b ?? 0);
    expect(emissiveSum).toBeGreaterThan(0.05);

    reg.disposeAll();
  });

  it('skips solid placeholder visual geometry when a model-less prop overlaps an NPC anchor while keeping its Layer-1 hitbox', () => {
    const base = makeTestSceneDescriptor('living_portrait_overlap');
    const descriptor = {
      ...base,
      npcs: [
        {
          id: 'mama',
          npcId: 'mama',
          bodyModelId: 'body_woman_casual',
          hairModelId: 'hair_bun',
          hairTokenId: 'hair_black',
          position: { x: -2.0, y: 0, z: 0.0 },
          rotationY: 0,
          walkTo: { x: -2.0, y: 0, z: 0.8 },
          spotId: 'mama_spot',
          interactive: true,
        },
      ],
      props: [
        {
          id: 'living_portrait_mom',
          touchAreaId: 'living_portrait_mom',
          itemId: 'living_portrait_mom',
          modelId: null,
          displayKind: 'architecture' as const,
          position: { x: -2.0, y: 0, z: 0.0 },
          rotationY: 0,
          bounds3d: { minX: -2.35, minY: 0, minZ: -0.35, maxX: -1.65, maxY: 1.56, maxZ: 0.35 },
          hitBox: { minX: -2.35, minY: 0, minZ: -0.35, maxX: -1.65, maxY: 1.56, maxZ: 0.35 },
          walkTo: { x: -2.0, y: 0, z: 0.8 },
          faceTarget: { x: -2.0, y: 1.1, z: 0.0 },
          interactive: true,
        },
        ...base.props,
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    const overlapProp = built.propsById.get('living_portrait_mom');
    expect(overlapProp).toBeDefined();
    expect(overlapProp?.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    let nonHitMeshes = 0;
    overlapProp?.group.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj !== overlapProp.hitProxy) {
        nonHitMeshes += 1;
      }
    });
    expect(nonHitMeshes).toBe(0);

    const regularProp = built.propsById.get('sofa');
    expect(regularProp).toBeDefined();
    let regularVisualMeshes = 0;
    regularProp?.group.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj !== regularProp.hitProxy) {
        regularVisualMeshes += 1;
      }
    });
    expect(regularVisualMeshes).toBeGreaterThan(0);

    reg.disposeAll();
  });

  it('keeps wide architectural facades (front_house_facade) visible when overlapping an NPC while hiding character-sized markers', () => {
    const base = makeTestSceneDescriptor('family_house_front_test');
    const descriptor = {
      ...base,
      shell: {
        ...base.shell,
        hasNorthWall: false,
      },
      npcs: [
        {
          id: 'abuela',
          npcId: 'abuela',
          bodyModelId: 'body_abuela',
          hairModelId: null,
          hairTokenId: 'hair_silver',
          position: { x: 0.0, y: 0, z: -2.0 },
          rotationY: 0,
          walkTo: { x: 0.0, y: 0, z: -1.1 },
          spotId: 'abuela_window',
          interactive: true,
        },
      ],
      props: [
        {
          id: 'front_house_facade',
          touchAreaId: null,
          itemId: 'front_house_facade',
          modelId: null,
          displayKind: 'architecture' as const,
          position: { x: 0, y: 0.16, z: -2.01 },
          rotationY: 0,
          bounds3d: { minX: -3.6, minY: 0.16, minZ: -2.18, maxX: 3.6, maxY: 3.68, maxZ: -1.84 },
          hitBox: { minX: -3.6, minY: 0.16, minZ: -2.18, maxX: 3.6, maxY: 3.68, maxZ: -1.84 },
          walkTo: null,
          faceTarget: { x: 0, y: 1.5, z: -2.01 },
          interactive: false,
        },
        {
          id: 'patio_friend_marker',
          touchAreaId: 'patio_friend_marker',
          itemId: 'patio_friend_marker',
          modelId: null,
          displayKind: 'custom_sculpt' as const,
          position: { x: 0.0, y: 0, z: -2.0 },
          rotationY: 0,
          bounds3d: { minX: -0.27, minY: 0, minZ: -2.27, maxX: 0.27, maxY: 1.5, maxZ: -1.73 },
          hitBox: { minX: -0.27, minY: 0, minZ: -2.27, maxX: 0.27, maxY: 1.5, maxZ: -1.73 },
          walkTo: { x: 0.0, y: 0, z: -1.1 },
          faceTarget: { x: 0.0, y: 1.0, z: -2.0 },
          interactive: true,
        },
      ],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    const facade = built.propsById.get('front_house_facade');
    expect(facade).toBeDefined();
    let facadeVisualMeshes = 0;
    facade?.group.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj !== facade.hitProxy) {
        facadeVisualMeshes += 1;
      }
    });
    expect(facadeVisualMeshes).toBeGreaterThan(0);

    const marker = built.propsById.get('patio_friend_marker');
    expect(marker).toBeDefined();
    expect(marker?.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    let markerVisualMeshes = 0;
    marker?.group.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj !== marker.hitProxy) {
        markerVisualMeshes += 1;
      }
    });
    expect(markerVisualMeshes).toBe(0);

    reg.disposeAll();
  });

  it('contains zero React or React Three Fiber imports in src/**', () => {
    const srcDir = path.resolve(import.meta.dirname, '../src');
    const files = fs.readdirSync(srcDir).filter((f) => f.endsWith('.ts'));
    expect(files.length).toBeGreaterThan(5);
    for (const file of files) {
      const content = fs.readFileSync(path.join(srcDir, file), 'utf8');
      expect(content).not.toMatch(/from\s+['"](?:react|react-dom|@react-three|react-three-fiber)/);
      expect(content).not.toMatch(/require\(['"](?:react|react-dom|@react-three|react-three-fiber)/);
    }
  });
});
