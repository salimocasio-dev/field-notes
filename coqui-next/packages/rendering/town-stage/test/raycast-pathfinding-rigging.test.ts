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
  resetCharacterToIdle,
  runDisconnectedBarrierCheck,
  snapPointToWalkable,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from '../src/index.ts';
import { stepStageActorsSimulation, type ActorState } from '../src/stage-helpers.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeNamedClip(name: string, boneName: string, angleZ: number, duration = 1.0): THREE.AnimationClip {
  const half = angleZ / 2;
  const sinH = Math.sin(half);
  const cosH = Math.cos(half);
  const track = new THREE.QuaternionKeyframeTrack(
    `${boneName}.quaternion`,
    [0, duration * 0.5, duration],
    [0, 0, sinH, cosH, 0, 0, sinH * 0.5, Math.sqrt(1 - sinH * sinH * 0.25), 0, 0, sinH, cosH],
  );
  return new THREE.AnimationClip(name, duration, [track]);
}

function makeSkeletonBodyGltf(animations?: readonly THREE.AnimationClip[]): GLTF {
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

  const leftArm = new THREE.Bone();
  leftArm.name = 'LeftArm';
  leftArm.position.set(0.2, 0.2, 0);
  spine.add(leftArm);

  const leftForeArm = new THREE.Bone();
  leftForeArm.name = 'LeftForeArm';
  leftForeArm.position.set(0.18, -0.1, 0);
  leftArm.add(leftForeArm);

  const leftHand = new THREE.Bone();
  leftHand.name = 'LeftHand';
  leftHand.position.set(0.15, -0.1, 0);
  leftForeArm.add(leftHand);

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
  const defaultWalkClip = new THREE.AnimationClip('walk', 1.0, [walkTrack]);

  return {
    scene: root,
    scenes: [root],
    animations: animations ? [...animations] : [defaultWalkClip],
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

  it('shifts weight above the hips without sliding either foot or accumulating head rotations', () => {
    const reg = new DisposableRegistry();
    const rig = buildRiggedCharacter(makeSkeletonBodyGltf(), null, 'hair_short_messy', null, reg);
    const positions = () => ['LeftFoot', 'RightFoot'].map((name) =>
      rig.root.getObjectByName(name)?.getWorldPosition(new THREE.Vector3()).toArray());
    const feet = positions();
    const spine = rig.spineBone;
    if (!spine) throw new Error('Missing spine');
    const rest = spine.quaternion.clone();
    let maxAngle = 0;
    for (let frame = 1; frame <= 240; frame++) {
      updateCharacterAnimation(rig, 1 / 30, frame / 30, 'idle', 0.6, false);
      updateNpcHeadLook(rig, new THREE.Vector3(1, 0, 1), 1 / 30, false);
      expect(positions()).toEqual(feet);
      maxAngle = Math.max(maxAngle, rest.angleTo(spine.quaternion));
    }
    expect(maxAngle).toBeGreaterThan(0.1);
    expect(maxAngle).toBeLessThan(0.21);
    expect(rig.headLookYaw).toBeCloseTo(0.55);
    updateCharacterAnimation(rig, 1 / 30, 9, 'idle', 0, true);
    updateNpcHeadLook(rig, new THREE.Vector3(1, 0, 1), 1 / 30, true);
    expect(rig.headLookYaw).toBe(0);
    reg.disposeAll();
  });

  it('keeps speaker head-look continuous across idle, talk, and wave without snapping', () => {
    const reg = new DisposableRegistry();
    const playerRig = buildRiggedCharacter(makeSkeletonBodyGltf(), null, 'hair_short_messy', null, reg);
    const speakerRig = buildRiggedCharacter(makeSkeletonBodyGltf(), null, 'hair_short_messy', null, reg);
    const listenerRig = buildRiggedCharacter(makeSkeletonBodyGltf(), null, 'hair_short_messy', null, reg);
    const builtScene = buildSceneFromDescriptor(makeTestSceneDescriptor('family_house_front'), () => null, reg);

    const makeActor = (id: string, kind: 'player' | 'npc', rig: typeof playerRig, x: number, z: number): ActorState => {
      rig.root.position.set(x, 0, z);
      return {
        id,
        kind,
        rig,
        registry: reg,
        hitProxy: new THREE.Mesh(),
        rigSignature: 'test',
        position: { x, y: 0, z },
        yaw: 0,
        targetYaw: null,
        walkQueue: [],
        navWaypoints: [],
        navNodeRef: null,
        navOffMeshCrossing: null,
        activeWalkRequestId: null,
        footstepTimer: 0,
        poseKind: 'idle',
        phaseOffset: 0,
      };
    };

    const player = makeActor('player', 'player', playerRig, 1.2, 1.0);
    const speaker = makeActor('mama', 'npc', speakerRig, 0, 0);
    const listener = makeActor('abuela', 'npc', listenerRig, -1.2, 0.2);
    const actors = new Map<string, ActorState>([
      ['player', player],
      ['mama', speaker],
      ['abuela', listener],
    ]);

    const head = speakerRig.headBone;
    if (!head) throw new Error('Missing head bone');

    let t = 0;
    const step = (pose: 'idle' | 'talk' | 'wave' | 'walk', frames: number): number => {
      speaker.poseKind = pose;
      let maxJump = 0;
      let prev = head.quaternion.clone();
      for (let i = 0; i < frames; i++) {
        t += 1 / 30;
        stepStageActorsSimulation({
          actors,
          builtScene,
          navController: null,
          simDt: 1 / 30,
          elapsedSec: t,
          reduced: false,
          onFootstep: () => undefined,
        });
        if (i > 0 || pose !== 'idle') {
          maxJump = Math.max(maxJump, prev.angleTo(head.quaternion));
        }
        prev = head.quaternion.clone();
      }
      return maxJump;
    };

    step('idle', 45);
    expect(speakerRig.headLookYaw).toBeGreaterThan(0.45);
    const talkJump = step('talk', 30);
    expect(talkJump).toBeLessThan(0.12);
    expect(speakerRig.headLookYaw).toBeGreaterThan(0.45);
    expect(listenerRig.headLookYaw).toBeGreaterThan(0.45);
    const waveJump = step('wave', 15);
    expect(waveJump).toBeLessThan(0.12);
    const idleBackJump = step('idle', 15);
    expect(idleBackJump).toBeLessThan(0.12);

    // Walking eases head-look smoothly back toward straight ahead without snapping.
    const walkStartJump = step('walk', 30);
    expect(walkStartJump).toBeLessThan(0.15);
    expect(Math.abs(speakerRig.headLookYaw)).toBeLessThan(0.05);
    const walkStopJump = step('idle', 30);
    expect(walkStopJump).toBeLessThan(0.15);
    expect(speakerRig.headLookYaw).toBeGreaterThan(0.4);

    // A skinned rig with no animation clips never drifts its spine during talk or wave.
    const staticGltf = makeSkeletonBodyGltf();
    (staticGltf as { animations: THREE.AnimationClip[] }).animations = [];
    const staticRig = buildRiggedCharacter(staticGltf, null, 'hair_short_messy', null, reg);
    const staticSpine = staticRig.spineBone;
    if (!staticSpine) throw new Error('Missing static spine');
    const staticRest = staticSpine.quaternion.clone();
    for (let i = 0; i < 60; i++) {
      updateCharacterAnimation(staticRig, 1 / 30, i / 30, i < 30 ? 'talk' : 'wave', 0, false);
      updateNpcHeadLook(staticRig, new THREE.Vector3(1.2, 0, 1.0), 1 / 30, false);
    }
    expect(staticRest.angleTo(staticSpine.quaternion)).toBeLessThan(0.2);
    reg.disposeAll();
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

  it('uses the action before an exporter layer on starter rigs without walking on gestures', () => {
    const registry = new DisposableRegistry();
    const rigFor = (name: string) => buildRiggedCharacter(
      makeSkeletonBodyGltf([makeNamedClip(name, 'RightArm', 0.4)]),
      null, 'hair_short_messy', null, registry,
    );
    const starter = rigFor('Armature|walking_man|baselayer');
    expect(starter.walkAction?.getClip().name).toBe('Armature|walking_man|baselayer');
    expect(starter.idleAction?.getClip().name).toBe('idle_standing');
    expect(rigFor('Walking').walkAction?.getClip().name).toBe('Walking');
    expect(rigFor('Armature|Idle|Layer0').walkAction).toBeNull();
    expect(rigFor('Armature|Wave|Layer0').walkAction).toBeNull();
    expect(rigFor('Armature|Talk|baselayer').walkAction).toBeNull();
    registry.disposeAll();
  });

  it('selects authored Idle and Walk by normalized name regardless of order, preserves legacy single walk, handles missing walk/no clips, and keeps actor mixers & cached GLTF isolated', () => {
    const reg = new DisposableRegistry();

    const propGltf = {
      scene: new THREE.Group(),
      scenes: [],
      animations: [],
      cameras: [],
      asset: { version: '2.0' },
      userData: {},
    } as unknown as GLTF;
    propGltf.scene.add(new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.2, 0.1), new THREE.MeshStandardMaterial()));

    // 1. Multi-clip [Idle, Walk, Wave, Talk] & reversed [Walk, Idle] with normalized names
    const authoredIdle = makeNamedClip('  Idle  ', 'Spine', 0.04, 2.0);
    const authoredWalk = makeNamedClip('Armature|Walking', 'RightArm', 0.45, 1.0);
    const waveGesture = makeNamedClip('Wave', 'RightArm', 1.2, 1.0);
    const talkGesture = makeNamedClip('Talk', 'Head', 0.3, 1.0);

    const idleFirstGltf = makeSkeletonBodyGltf([authoredIdle, authoredWalk, waveGesture, talkGesture]);
    const walkFirstGltf = makeSkeletonBodyGltf([authoredWalk, waveGesture, authoredIdle]);

    const rigIdleFirst = buildRiggedCharacter(idleFirstGltf, null, 'hair_short_messy', null, reg);
    const rigWalkFirst = buildRiggedCharacter(walkFirstGltf, null, 'hair_short_messy', null, reg);

    expect(rigIdleFirst.idleAction?.getClip()).toBe(authoredIdle);
    expect(rigIdleFirst.walkAction?.getClip()).toBe(authoredWalk);
    expect(rigWalkFirst.idleAction?.getClip()).toBe(authoredIdle);
    expect(rigWalkFirst.walkAction?.getClip()).toBe(authoredWalk);
    expect(rigIdleFirst.idleAction?.getEffectiveWeight()).toBe(1);
    expect(rigIdleFirst.walkAction?.getEffectiveWeight()).toBe(0);

    // Crossfades, wave/talk overlays, hand props, head-look, and reducedMotion on authored-idle rig
    let t = 0;
    for (let i = 0; i < 14; i += 1) {
      t += 0.02;
      updateCharacterAnimation(rigIdleFirst, 0.02, t, 'walk', 0, false);
    }
    expect(rigIdleFirst.walkWeight).toBeGreaterThan(0.9);
    expect(rigIdleFirst.walkAction?.getEffectiveWeight()).toBeGreaterThan(0.9);
    expect(rigIdleFirst.idleAction?.getEffectiveWeight()).toBeLessThan(0.1);

    for (let i = 0; i < 16; i += 1) {
      t += 0.02;
      updateCharacterAnimation(rigIdleFirst, 0.02, t, 'idle', 0, false);
    }
    expect(rigIdleFirst.walkWeight).toBe(0);
    expect(rigIdleFirst.idleAction?.getEffectiveWeight()).toBe(1);

    updateCharacterAnimation(rigIdleFirst, 0.05, t + 0.05, 'wave', 0, false);
    expect(rigIdleFirst.waveBlend).toBeGreaterThan(0);
    updateCharacterAnimation(rigIdleFirst, 0.05, t + 0.1, 'talk', 0, false);
    expect(rigIdleFirst.talkBlend).toBeGreaterThan(0);
    updateNpcHeadLook(rigIdleFirst, new THREE.Vector3(1, 0, 1), 0.1, false);
    attachHandProp(rigIdleFirst, propGltf, 0.22);
    expect(rigIdleFirst.heldPropGroup).not.toBeNull();
    clearHandProp(rigIdleFirst);
    expect(rigIdleFirst.heldPropGroup).toBeNull();

    updateCharacterAnimation(rigIdleFirst, 0.05, t + 0.15, 'walk', 0, false);
    updateCharacterAnimation(rigIdleFirst, 0.05, t + 0.2, 'idle', 0, true);
    expect(rigIdleFirst.walkWeight).toBe(0);
    expect(rigIdleFirst.idleAction?.getEffectiveWeight()).toBe(1);

    // 2. Per-actor mixer independence & cached GLTF immutability
    const sharedSource = makeSkeletonBodyGltf([authoredIdle, authoredWalk, waveGesture]);
    const origClipRefs = [...sharedSource.animations];
    const origClipNames = sharedSource.animations.map((clip) => clip.name);
    const origRightArmQuat = sharedSource.scene.getObjectByName('RightArm')?.quaternion.clone();

    const actorA = buildRiggedCharacter(sharedSource, null, 'hair_short_messy', null, reg);
    const actorB = buildRiggedCharacter(sharedSource, null, 'hair_short_messy', null, reg);
    expect(actorA.mixer).not.toBe(actorB.mixer);
    expect(actorA.idleAction).not.toBe(actorB.idleAction);
    expect(actorA.walkAction).not.toBe(actorB.walkAction);

    for (let i = 0; i < 14; i += 1) {
      updateCharacterAnimation(actorA, 0.02, 0.02 * (i + 1), 'walk', 0, false);
      updateCharacterAnimation(actorB, 0.02, 0.02 * (i + 1), 'idle', 0.4, false);
    }
    expect(actorA.walkWeight).toBeGreaterThan(0.9);
    expect(actorB.walkWeight).toBe(0);
    expect(actorB.idleAction?.getEffectiveWeight()).toBe(1);
    expect(actorA.rightArmBone?.quaternion.equals(actorB.rightArmBone?.quaternion ?? new THREE.Quaternion())).toBe(
      false,
    );

    expect(sharedSource.animations).toEqual(origClipRefs);
    expect(sharedSource.animations.map((clip) => clip.name)).toEqual(origClipNames);
    if (origRightArmQuat) {
      expect(sharedSource.scene.getObjectByName('RightArm')?.quaternion.equals(origRightArmQuat)).toBe(true);
    }

    // 3. Legacy single walking clip fallback retains synthesized idle_standing (named walk & generic mixamo.com)
    const legacyNamedGltf = makeSkeletonBodyGltf([makeNamedClip('walk', 'RightArm', 0.4, 1.0)]);
    const legacyNamedRig = buildRiggedCharacter(legacyNamedGltf, null, 'hair_short_messy', null, reg);
    expect(legacyNamedRig.walkAction?.getClip().name).toBe('walk');
    expect(legacyNamedRig.idleAction?.getClip().name).toBe('idle_standing');

    const legacyMixamoClip = makeNamedClip('Armature|mixamo.com|Layer0', 'RightArm', 0.4, 1.0);
    const legacyMixamoGltf = makeSkeletonBodyGltf([legacyMixamoClip]);
    const legacyMixamoRig = buildRiggedCharacter(legacyMixamoGltf, null, 'hair_short_messy', null, reg);
    expect(legacyMixamoRig.walkAction?.getClip()).toBe(legacyMixamoClip);
    expect(legacyMixamoRig.idleAction?.getClip().name).toBe('idle_standing');

    // 4. Idle-only and gesture-with-idle rigs never treat Idle or unrelated gestures as walk, and keep idle weighted
    const idleOnlyClip = makeNamedClip('Idle', 'Spine', 0.05, 2.0);
    const idleOnlyRig = buildRiggedCharacter(makeSkeletonBodyGltf([idleOnlyClip]), null, 'hair_short_messy', null, reg);
    expect(idleOnlyRig.idleAction?.getClip()).toBe(idleOnlyClip);
    expect(idleOnlyRig.walkAction).toBeNull();

    const gestureBeforeIdleRig = buildRiggedCharacter(
      makeSkeletonBodyGltf([waveGesture, idleOnlyClip]),
      null,
      'hair_short_messy',
      null,
      reg,
    );
    expect(gestureBeforeIdleRig.idleAction?.getClip()).toBe(idleOnlyClip);
    expect(gestureBeforeIdleRig.walkAction).toBeNull();

    for (let i = 0; i < 12; i += 1) {
      updateCharacterAnimation(gestureBeforeIdleRig, 0.05, 0.05 * (i + 1), 'walk', 0, false);
    }
    expect(gestureBeforeIdleRig.walkWeight).toBe(0);
    expect(gestureBeforeIdleRig.idleAction?.getEffectiveWeight()).toBe(1);

    // 5. Unrelated gesture(s) without Idle or Walk never become walk or idle
    const gestureOnlyRig = buildRiggedCharacter(makeSkeletonBodyGltf([waveGesture]), null, 'hair_short_messy', null, reg);
    expect(gestureOnlyRig.idleAction).toBeNull();
    expect(gestureOnlyRig.walkAction).toBeNull();
    updateCharacterAnimation(gestureOnlyRig, 0.05, 0.1, 'walk', 0, false);
    expect(gestureOnlyRig.walkWeight).toBe(0);

    const multiGestureRig = buildRiggedCharacter(
      makeSkeletonBodyGltf([waveGesture, talkGesture]),
      null,
      'hair_short_messy',
      null,
      reg,
    );
    expect(multiGestureRig.idleAction).toBeNull();
    expect(multiGestureRig.walkAction).toBeNull();

    // 6. No clips at all
    const noClipsRig = buildRiggedCharacter(makeSkeletonBodyGltf([]), null, 'hair_short_messy', null, reg);
    expect(noClipsRig.idleAction).toBeNull();
    expect(noClipsRig.walkAction).toBeNull();
    updateCharacterAnimation(noClipsRig, 0.05, 0.05, 'idle', 0, false);
    updateCharacterAnimation(noClipsRig, 0.05, 0.1, 'walk', 0, false);
    updateCharacterAnimation(noClipsRig, 0.05, 0.15, 'wave', 0, false);
    updateCharacterAnimation(noClipsRig, 0.05, 0.2, 'talk', 0, false);
    updateNpcHeadLook(noClipsRig, new THREE.Vector3(1, 0, 1), 0.1, false);
    attachHandProp(noClipsRig, propGltf, 0.22);
    expect(noClipsRig.heldPropGroup).not.toBeNull();
    clearHandProp(noClipsRig);
    resetCharacterToIdle(noClipsRig);
    updateCharacterAnimation(noClipsRig, 0.05, 0.25, 'idle', 0, true);
    expect(noClipsRig.walkWeight).toBe(0);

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
