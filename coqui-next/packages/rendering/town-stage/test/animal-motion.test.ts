// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY, type TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  buildSceneFromDescriptor,
  createAnimalPlayback,
  createTownStageFactory,
  DisposableRegistry,
  hasSkinnedMesh,
  isAnimatedAnimalGltf,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeSkinnedAnimalGltf(options: {
  readonly rootBoneName: string;
  readonly childBoneName: string;
  readonly animations: readonly THREE.AnimationClip[];
  readonly height?: number;
}): GLTF {
  const height = options.height ?? 0.96;
  const root = new THREE.Group();
  const rootBone = new THREE.Bone();
  rootBone.name = options.rootBoneName;
  rootBone.position.set(0, 0, 0);

  const childBone = new THREE.Bone();
  childBone.name = options.childBoneName;
  childBone.position.set(0, height * 0.45, 0);
  rootBone.add(childBone);

  const geo = new THREE.BoxGeometry(0.42, height, 0.54);
  const posAttr = geo.getAttribute('position');
  const vCount = posAttr.count;
  const skinIndices = new Uint16Array(vCount * 4);
  const skinWeights = new Float32Array(vCount * 4);
  for (let i = 0; i < vCount; i += 1) {
    skinIndices[i * 4] = i % 2;
    skinWeights[i * 4] = 1;
  }
  geo.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skinIndices, 4));
  geo.setAttribute('skinWeight', new THREE.Float32BufferAttribute(skinWeights, 4));

  const mat = new THREE.MeshStandardMaterial();
  const mesh = new THREE.SkinnedMesh(geo, mat);
  mesh.name = `${options.rootBoneName}_mesh`;
  const skeleton = new THREE.Skeleton([rootBone, childBone]);
  mesh.bind(skeleton);
  root.add(rootBone, mesh);

  return {
    scene: root,
    scenes: [root],
    animations: [...options.animations],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

function makeUnriggedAnimalGltf(): GLTF {
  const root = new THREE.Group();
  const geo = new THREE.BoxGeometry(0.4, 0.4, 0.5);
  const mat = new THREE.MeshStandardMaterial();
  root.add(new THREE.Mesh(geo, mat));
  return {
    scene: root,
    scenes: [root],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

function makeQuatClip(name: string, boneName: string, duration: number, angleX: number): THREE.AnimationClip {
  const q0 = new THREE.Quaternion();
  const qMid = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), angleX);
  const track = new THREE.QuaternionKeyframeTrack(
    `${boneName}.quaternion`,
    [0, duration * 0.5, duration],
    [
      q0.x,
      q0.y,
      q0.z,
      q0.w,
      qMid.x,
      qMid.y,
      qMid.z,
      qMid.w,
      q0.x,
      q0.y,
      q0.z,
      q0.w,
    ],
  );
  return new THREE.AnimationClip(name, duration, [track]);
}

function makeRootTravelClip(
  name: string,
  rootBoneName: string,
  duration: number,
  travelZ: number,
): THREE.AnimationClip {
  const track = new THREE.VectorKeyframeTrack(
    `${rootBoneName}.position`,
    [0, duration],
    [0, 0, 0, 0, 0, travelZ],
  );
  return new THREE.AnimationClip(name, duration, [track]);
}

function makeCatGltf(includeRootMotion = true): GLTF {
  const clips: THREE.AnimationClip[] = [
    makeQuatClip('idle', 'pelvis', 5.6, 0.05),
    makeQuatClip('stand_up', 'pelvis', 1.4, 0.35),
    makeQuatClip('stand', 'pelvis', 3.7, 0.08),
    makeQuatClip('sit_down', 'pelvis', 1.6, -0.35),
    makeQuatClip('walk', 'pelvis', 1.0, 0.25),
    makeQuatClip('tail_flick', 'pelvis', 3.55, 0.15),
    makeQuatClip('meow', 'pelvis', 2.55, 0.12),
    makeQuatClip('sit_stand', 'pelvis', 12.3, 0.3),
  ];
  if (includeRootMotion) {
    clips.push(makeRootTravelClip('walk_forward', 'root', 4.0, 1.88));
    clips.push(makeRootTravelClip('trot_forward', 'root', 2.8, 2.24));
  }
  return makeSkinnedAnimalGltf({
    rootBoneName: 'root',
    childBoneName: 'pelvis',
    animations: clips,
    height: 0.96,
  });
}

function makeDogGltf(): GLTF {
  return makeSkinnedAnimalGltf({
    rootBoneName: 'Pelvis',
    childBoneName: 'Head',
    animations: [
      makeQuatClip('idle', 'Pelvis', 4.4, 0.04),
      makeQuatClip('walk', 'Pelvis', 1.06, 0.22),
      makeQuatClip('wag', 'Pelvis', 1.97, 0.16),
      makeQuatClip('sniff', 'Head', 3.12, 0.32),
    ],
    height: 0.82,
  });
}

function makeCoquiGltf(): GLTF {
  const hopPosTrack = new THREE.VectorKeyframeTrack(
    'Frog.position',
    [0, 0.825, 1.65],
    [0, 0.001, -0.055, 0, 0.191, -0.019, 0, 0.001, -0.055],
  );
  return makeSkinnedAnimalGltf({
    rootBoneName: 'Root',
    childBoneName: 'Frog',
    animations: [
      makeQuatClip('idle', 'Frog', 3.6, 0.04),
      makeQuatClip('call', 'Frog', 2.25, 0.14),
      new THREE.AnimationClip('hop', 1.65, [hopPosTrack]),
      makeQuatClip('listen', 'Frog', 3.9, 0.08),
    ],
    height: 0.48,
  });
}

function makeAnimalPropSpec(
  overrides: Partial<StageScenePropPlacement> & { readonly id: string; readonly modelId: string },
): StageScenePropPlacement {
  const pos = overrides.position ?? { x: 0.45, y: 0, z: 0.72 };
  const h = overrides.targetHeight ?? 0.36;
  return {
    touchAreaId: null,
    itemId: overrides.itemId ?? 'item_cat',
    displayKind: 'glb',
    position: pos,
    rotationY: 0,
    targetHeight: h,
    bounds3d: {
      minX: pos.x - 0.27,
      minY: pos.y,
      minZ: pos.z - 0.27,
      maxX: pos.x + 0.27,
      maxY: pos.y + h,
      maxZ: pos.z + 0.27,
    },
    hitBox: {
      minX: pos.x - 0.27,
      minY: pos.y,
      minZ: pos.z - 0.27,
      maxX: pos.x + 0.27,
      maxY: pos.y + h,
      maxZ: pos.z + 0.27,
    },
    walkTo: null,
    faceTarget: { x: pos.x, y: pos.y + h * 0.5, z: pos.z },
    interactive: false,
    ...overrides,
  };
}

describe('Workshop animal motion, cloning, navigation, and lifecycle (#1734)', () => {
  it('demonstrates cat seated idle -> stand_up -> walk -> stand -> sit_down -> idle and queues posture changes during weight transfer', () => {
    const catGltf = makeCatGltf();
    const playback = createAnimalPlayback(catGltf.scene.clone(true), catGltf.animations, 'idle');

    expect(playback.currentClipName).toBe('idle');

    // Request upright walk from seated idle -> must play stand_up first without cutting short
    playback.moveTo('walk');
    expect(playback.currentClipName).toBe('stand_up');
    expect(playback.queuedDestination).toBe('walk');

    // Mid-transfer queue: requesting stand_up / stand / idle while stand_up is running queues without cutting stand_up
    playback.update(0.6);
    expect(playback.currentClipName).toBe('stand_up');
    playback.moveTo('idle');
    expect(playback.currentClipName).toBe('stand_up');
    expect(playback.queuedDestination).toBe('idle');

    // Replace queued destination back to walk before stand_up finishes -> most recent request wins
    playback.moveTo('walk');
    expect(playback.currentClipName).toBe('stand_up');
    expect(playback.queuedDestination).toBe('walk');

    // Finish stand_up (1.4s total) -> arrives at walk
    playback.update(0.9);
    expect(playback.currentClipName).toBe('walk');
    expect(playback.queuedDestination).toBeUndefined();

    // Switch to stand while upright -> immediate upright transition
    playback.moveTo('stand');
    expect(playback.currentClipName).toBe('stand');

    // Return to seated idle -> bridges through sit_down, then arrives at idle
    playback.moveTo('idle');
    expect(playback.currentClipName).toBe('sit_down');
    expect(playback.queuedDestination).toBe('idle');

    // Queueing walk while sit_down is still transferring weight waits until sit_down completes
    playback.update(0.5);
    expect(playback.currentClipName).toBe('sit_down');
    playback.moveTo('walk');
    expect(playback.currentClipName).toBe('sit_down');
    expect(playback.queuedDestination).toBe('walk');

    // Finish sit_down (1.6s total) -> automatically bridges through stand_up -> walk
    playback.update(1.2);
    expect(playback.currentClipName).toBe('stand_up');
    playback.update(1.5);
    expect(playback.currentClipName).toBe('walk');

    // Finally sit down cleanly and rest on idle
    playback.moveTo('idle');
    expect(playback.currentClipName).toBe('sit_down');
    playback.update(1.7);
    expect(playback.currentClipName).toBe('idle');

    playback.dispose();
  });

  it('extracts root motion exactly once without snap-back on transition to stand', () => {
    const catGltf = makeCatGltf(true);
    const baseScene = makeTestSceneDescriptor('root_motion_test', {
      props: [
        makeAnimalPropSpec({
          id: 'cat_root',
          itemId: 'item_cat',
          modelId: 'ani_cat',
          position: { x: 0, y: 0, z: 0 },
        }),
      ],
    });

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(
      baseScene,
      (id) => (id === 'ani_cat' ? catGltf : null),
      reg,
    );
    const cat = built.animals[0];
    expect(cat).toBeDefined();
    if (!cat) return;

    // Directly exercise root-motion clip on the cloned scene
    cat.playback.play('walk_forward');
    let totalDz = 0;
    for (let i = 0; i < 8; i += 1) {
      const res = cat.playback.update(0.5);
      totalDz += res.rootDeltaLocalZ;
      const rootBone = cat.playback.scene.getObjectByName('root');
      expect(rootBone?.position.z).toBeCloseTo(0, 5);
    }
    expect(totalDz).toBeCloseTo(1.88, 3);

    // Fading from walk_forward into stand keeps root bone pinned at rest Z (zero snap-back)
    cat.playback.play('stand', { fade: 0.16 });
    const fadeRes = cat.playback.update(0.08);
    expect(fadeRes.rootDeltaLocalZ).toBe(0);
    const rootBoneAfter = cat.playback.scene.getObjectByName('root');
    expect(rootBoneAfter?.position.z).toBeCloseTo(0, 5);

    cat.dispose();
    reg.disposeAll();
  });

  it('gives multiple instances independent skeletons, mixers, and frustumCulled=false without mutating shared GLTF', () => {
    const sharedCat = makeCatGltf();
    const originalBones = new Set<THREE.Object3D>();
    sharedCat.scene.traverse((obj) => originalBones.add(obj));
    let originalSkeleton: THREE.Skeleton | null = null;
    sharedCat.scene.traverse((obj) => {
      if (obj instanceof THREE.SkinnedMesh) {
        originalSkeleton = obj.skeleton;
      }
    });

    const desc = makeTestSceneDescriptor('multi_cat', {
      props: [
        makeAnimalPropSpec({ id: 'cat_a', itemId: 'item_cat_a', modelId: 'ani_cat', position: { x: -1.0, y: 0, z: 0.8 } }),
        makeAnimalPropSpec({ id: 'cat_b', itemId: 'item_cat_b', modelId: 'ani_cat', position: { x: 1.0, y: 0, z: 0.8 } }),
      ],
    });

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(
      desc,
      (id) => (id === 'ani_cat' ? sharedCat : null),
      reg,
    );

    expect(built.animals).toHaveLength(2);
    const a = built.animals[0];
    const b = built.animals[1];
    expect(a).toBeDefined();
    expect(b).toBeDefined();
    if (!a || !b) return;

    expect(a.playback.mixer).not.toBe(b.playback.mixer);
    expect(a.playback.scene).not.toBe(b.playback.scene);
    expect(a.playback.scene).not.toBe(sharedCat.scene);

    const skeletons: THREE.Skeleton[] = [];
    for (const animal of built.animals) {
      animal.playback.scene.traverse((obj) => {
        expect(originalBones.has(obj)).toBe(false);
        if (obj instanceof THREE.SkinnedMesh) {
          expect(obj.frustumCulled).toBe(false);
          skeletons.push(obj.skeleton);
        }
      });
    }
    expect(skeletons).toHaveLength(2);
    expect(skeletons[0]).not.toBe(skeletons[1]);
    expect(skeletons[0]).not.toBe(originalSkeleton);

    // Advance only instance A and verify instance B and shared GLTF remain untouched
    a.update(1.5, false);
    expect(a.getStateSnapshot().clipName).toBe('stand_up');
    expect(b.getStateSnapshot().clipName).toBe('idle');
    const sharedRootBone = sharedCat.scene.getObjectByName('root');
    expect(sharedRootBone?.position.toArray()).toEqual([0, 0, 0]);

    for (const animal of built.animals) {
      animal.dispose();
    }
    reg.disposeAll();
  });

  it('keeps unrigged baseline animal assets static and unchanged while recognizing animated skinned ones', async () => {
    const staticCat = makeUnriggedAnimalGltf();
    const staticDog = makeUnriggedAnimalGltf();
    const staticCoqui = makeUnriggedAnimalGltf();

    expect(hasSkinnedMesh(staticCat.scene)).toBe(false);
    expect(isAnimatedAnimalGltf('ani_cat', staticCat)).toBe(false);
    expect(isAnimatedAnimalGltf('ani_dog', staticDog)).toBe(false);
    expect(isAnimatedAnimalGltf('ani_coqui', staticCoqui)).toBe(false);

    const animatedCat = makeCatGltf();
    expect(hasSkinnedMesh(animatedCat.scene)).toBe(true);
    expect(isAnimatedAnimalGltf('ani_cat', animatedCat)).toBe(true);

    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) =>
        makeTestSceneDescriptor(id, {
          props: [
            makeAnimalPropSpec({ id: 'decor_cat', itemId: 'item_cat', modelId: 'ani_cat', position: { x: 0.5, y: 0, z: 0.8 } }),
            makeAnimalPropSpec({ id: 'decor_dog', itemId: 'item_dog', modelId: 'ani_dog', position: { x: -1.0, y: 0, z: 1.2 }, targetHeight: 0.56 }),
            makeAnimalPropSpec({ id: 'decor_coqui', itemId: 'item_coqui', modelId: 'ani_coqui', position: { x: -1.5, y: 0.9, z: 0.1 }, targetHeight: 0.19, surfaceGroup: 'balustrade' }),
          ],
        }),
      loadGltf: (url) => {
        if (url.includes('ani_cat')) return Promise.resolve(staticCat);
        if (url.includes('ani_dog')) return Promise.resolve(staticDog);
        return Promise.resolve(staticCoqui);
      },
    });

    const stage = await factory.create(document.createElement('div'), {
      initial: makeTestSnapshot({ reducedMotion: false }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    expect(stage.getAnimalStates()).toEqual([]);
    stage.stepFrameForTest(16);
    stage.stepFrameForTest(2000);
    expect(stage.getAnimalStates()).toEqual([]);
    stage.dispose();
  });

  it('exercises cat, dog, and support-anchored coqui ambient behaviors in ThreeTownStage with elevation & navigation bounds', async () => {
    const catGltf = makeCatGltf();
    const dogGltf = makeDogGltf();
    const coquiGltf = makeCoquiGltf();

    const makeRoom = (id: string): StageSceneDescriptor =>
      makeTestSceneDescriptor(id, {
        elevationZones: [
          {
            id: 'porch_deck',
            minX: -3.1,
            maxX: 3.1,
            minZ: -2.6,
            maxZ: 0.1,
            y: 0.18,
            rampSouthToY: 0,
            rampMinZ: 0.1,
            rampMaxZ: 0.7,
          },
        ],
        obstacles: [
          // Animal's own static placement obstacle must be ignored by that animal
          { id: 'cat_spot', minX: 0.16, maxX: 0.74, minZ: 0.44, maxZ: 1.0 },
          { id: 'dog_spot', minX: -1.75, maxX: -1.15, minZ: 1.15, maxZ: 1.75 },
          // Nearby furniture obstacle that animals MUST never enter
          { id: 'center_pillar', minX: -0.5, maxX: 0.1, minZ: 0.4, maxZ: 1.1 },
        ],
        props: [
          makeAnimalPropSpec({
            id: 'decor_living_cat',
            itemId: 'item_cat',
            modelId: 'ani_cat',
            position: { x: 0.45, y: 0.02, z: 0.72 },
            rotationY: Math.PI,
            targetHeight: 0.36,
            bounds3d: { minX: 0.18, minY: 0.02, minZ: 0.45, maxX: 0.72, maxY: 0.38, maxZ: 0.99 },
            hitBox: { minX: 0.18, minY: 0.02, minZ: 0.45, maxX: 0.72, maxY: 0.38, maxZ: 0.99 },
            interactive: true,
          }),
          makeAnimalPropSpec({
            id: 'decor_front_dog',
            itemId: 'item_dog',
            modelId: 'ani_dog',
            position: { x: -1.45, y: 0, z: 1.45 },
            rotationY: 0.4,
            targetHeight: 0.56,
            bounds3d: { minX: -1.76, minY: 0, minZ: 1.14, maxX: -1.14, maxY: 0.56, maxZ: 1.76 },
            hitBox: { minX: -1.76, minY: 0, minZ: 1.14, maxX: -1.14, maxY: 0.56, maxZ: 1.76 },
          }),
          makeAnimalPropSpec({
            id: 'decor_front_coqui',
            itemId: 'item_coqui',
            modelId: 'ani_coqui',
            position: { x: -1.55, y: 1.02, z: 0.06 },
            rotationY: 0.45,
            targetHeight: 0.19,
            surfaceGroup: 'balustrade_left',
            bounds3d: { minX: -1.67, minY: 1.02, minZ: -0.06, maxX: -1.43, maxY: 1.21, maxZ: 0.18 },
            hitBox: { minX: -1.67, minY: 1.02, minZ: -0.06, maxX: -1.43, maxY: 1.21, maxZ: 0.18 },
          }),
        ],
      });

    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: makeRoom,
      loadGltf: (url) => {
        if (url.includes('ani_cat')) return Promise.resolve(catGltf);
        if (url.includes('ani_dog')) return Promise.resolve(dogGltf);
        return Promise.resolve(coquiGltf);
      },
    });

    const mount = document.createElement('div');
    const snapshot: TownStageSnapshot = makeTestSnapshot({
      sceneId: 'house_room',
      actors: [
        {
          id: 'player',
          kind: 'player',
          position: { x: 108, y: 310 },
          heading: 0,
          animation: 'idle',
          appearance: makeTestSnapshot().actors[0]?.appearance ?? null,
        },
      ],
      items: [{ id: 'item_cat', position: null, state: 'normal' }],
      doorways: [],
      camera: { mode: 'overview' },
      reducedMotion: false,
    });

    const stage = await factory.create(mount, {
      initial: snapshot,
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    const catSeenClips = new Set<string>();
    const dogSeenClips = new Set<string>();
    const coquiSeenClips = new Set<string>();
    let catMoved = false;
    let catSawRampFloorY = false;

    for (let ms = 100; ms <= 18_000; ms += 100) {
      stage.stepFrameForTest(ms);
      const states = stage.getAnimalStates();
      const cat = states.find((s) => s.id === 'decor_living_cat');
      const dog = states.find((s) => s.id === 'decor_front_dog');
      const coqui = states.find((s) => s.id === 'decor_front_coqui');
      expect(cat).toBeDefined();
      expect(dog).toBeDefined();
      expect(coqui).toBeDefined();
      if (!cat || !dog || !coqui) continue;

      catSeenClips.add(cat.clipName);
      dogSeenClips.add(dog.clipName);
      coquiSeenClips.add(coqui.clipName);

      // Cat bounds & obstacle avoidance & floor preservation
      const catDist = Math.hypot(cat.localOffset.x, cat.localOffset.z);
      expect(catDist).toBeLessThanOrEqual(0.75);
      if (catDist > 0.1) catMoved = true;
      if (cat.worldPosition.y > 0.025) catSawRampFloorY = true;
      // Never penetrate center_pillar obstacle
      expect(
        cat.worldPosition.x >= -0.5 - 0.15 &&
          cat.worldPosition.x <= 0.1 + 0.15 &&
          cat.worldPosition.z >= 0.4 - 0.15 &&
          cat.worldPosition.z <= 1.1 + 0.15,
      ).toBe(false);

      // Dog stays inside bounded area
      expect(Math.hypot(dog.localOffset.x, dog.localOffset.z)).toBeLessThanOrEqual(0.75);

      // Coqui NEVER leaves its support
      expect(coqui.supportAnchored).toBe(true);
      expect(coqui.canTravel).toBe(false);
      expect(coqui.localOffset).toEqual({ x: 0, y: 0, z: 0 });
      expect(coqui.worldPosition).toEqual({ x: -1.55, y: 1.02, z: 0.06 });
    }

    expect(catMoved).toBe(true);
    expect(catSawRampFloorY).toBe(true);
    expect(catSeenClips.has('idle')).toBe(true);
    expect(catSeenClips.has('stand_up')).toBe(true);
    expect(catSeenClips.has('walk')).toBe(true);
    expect(catSeenClips.has('stand')).toBe(true);
    expect(catSeenClips.has('sit_down')).toBe(true);

    expect(dogSeenClips.has('idle')).toBe(true);
    expect(dogSeenClips.has('wag')).toBe(true);
    expect(dogSeenClips.has('walk')).toBe(true);
    expect(dogSeenClips.has('sniff')).toBe(true);

    expect(coquiSeenClips.has('idle')).toBe(true);
    expect(coquiSeenClips.has('call')).toBe(true);
    expect(coquiSeenClips.has('hop')).toBe(true);

    // Pause / resume (setActive) and interactive target tracking while displaced
    stage.setActive(false);
    const frozenStates = stage.getAnimalStates();
    stage.setActive(true);
    stage.stepFrameForTest(18_050);

    // Reduced motion resets all animals cleanly to rest at authored placement
    stage.apply({ ...snapshot, reducedMotion: true });
    const reducedStates = stage.getAnimalStates();
    for (const s of reducedStates) {
      expect(s.clipName).toBe('idle');
      expect(s.localOffset).toEqual({ x: 0, y: 0, z: 0 });
    }

    // Resume from reduced motion
    stage.apply({ ...snapshot, reducedMotion: false });
    stage.stepFrameForTest(18_150);
    stage.stepFrameForTest(18_250);
    expect(frozenStates.length).toBe(3);

    // Room switch and disposal leak check
    stage.apply({ ...snapshot, sceneId: 'other_room' });
    await flushMicrotasks();
    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);
  });

  it('prevents sliding in place when a floor animal is completely boxed in by obstacles', async () => {
    const dogGltf = makeDogGltf();
    const boxedDesc = makeTestSceneDescriptor('boxed_room', {
      obstacles: [
        { id: 'box_n', minX: -1.5, maxX: 1.5, minZ: -1.0, maxZ: -0.2 },
        { id: 'box_s', minX: -1.5, maxX: 1.5, minZ: 0.2, maxZ: 1.0 },
        { id: 'box_w', minX: -1.5, maxX: -0.2, minZ: -1.0, maxZ: 1.0 },
        { id: 'box_e', minX: 0.2, maxX: 1.5, minZ: -1.0, maxZ: 1.0 },
      ],
      props: [
        makeAnimalPropSpec({
          id: 'boxed_dog',
          itemId: 'item_dog',
          modelId: 'ani_dog',
          position: { x: 0, y: 0, z: 0 },
          targetHeight: 0.56,
        }),
      ],
    });

    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => boxedDesc,
      loadGltf: () => Promise.resolve(dogGltf),
    });
    const stage = await factory.create(document.createElement('div'), {
      initial: makeTestSnapshot({ actors: [], items: [], doorways: [], camera: { mode: 'overview' } }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    const clips = new Set<string>();
    for (let ms = 100; ms <= 8000; ms += 100) {
      stage.stepFrameForTest(ms);
      const dog = stage.getAnimalStates()[0];
      expect(dog).toBeDefined();
      if (!dog) continue;
      clips.add(dog.clipName);
      expect(dog.canTravel).toBe(false);
      expect(dog.localOffset).toEqual({ x: 0, y: 0, z: 0 });
    }
    expect(clips.has('walk')).toBe(false);
    expect(clips.has('wag')).toBe(true);
    expect(clips.has('sniff')).toBe(true);
    stage.dispose();
  });

  it('tracks live interactive hitProxy and screen projection while an animal moves', async () => {
    const dogGltf = makeDogGltf();
    const desc = makeTestSceneDescriptor('interactive_dog_room', {
      obstacles: [],
      props: [
        makeAnimalPropSpec({
          id: 'interactive_dog',
          touchAreaId: 'ta_dog',
          itemId: 'item_dog',
          modelId: 'ani_dog',
          position: { x: 0, y: 0, z: 0 },
          rotationY: 0,
          targetHeight: 0.56,
          interactive: true,
        }),
      ],
    });

    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => desc,
      loadGltf: () => Promise.resolve(dogGltf),
    });
    const stage = await factory.create(document.createElement('div'), {
      initial: makeTestSnapshot({
        actors: [],
        items: [{ id: 'item_dog', position: null, state: 'normal' }],
        doorways: [],
        camera: { mode: 'overview' },
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    const initialProj = stage.projectTargetToScreen({ kind: 'item', id: 'item_dog' });
    expect(initialProj?.visible).toBe(true);

    for (let ms = 100; ms <= 4500; ms += 100) {
      stage.stepFrameForTest(ms);
    }

    const dogState = stage.getAnimalStates()[0];
    expect(dogState).toBeDefined();
    expect(Math.hypot(dogState?.localOffset.x ?? 0, dogState?.localOffset.z ?? 0)).toBeGreaterThan(0.15);

    const movedProj = stage.projectTargetToScreen({ kind: 'item', id: 'item_dog' });
    expect(movedProj?.visible).toBe(true);
    if (initialProj && movedProj) {
      expect(Math.hypot(movedProj.x - initialProj.x, movedProj.y - initialProj.y)).toBeGreaterThan(5);
      const picked = stage.pickTargetAtScreenPos(movedProj.x, movedProj.y);
      expect(picked).toEqual({ kind: 'item', id: 'item_dog' });
    }
    stage.dispose();
  });
});
