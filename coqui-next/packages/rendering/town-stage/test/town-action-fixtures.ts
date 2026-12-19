import { TOWN_ACTION_CONTRACT_VERSION, type TownActionRequest, type TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import type { StageSceneDescriptor, ThreeTownStage } from '../src/index.ts';
import { DEFAULT_APPEARANCE, makeTestSceneDescriptor, makeTestSnapshot } from './helpers.ts';

export function deepFreeze<T>(obj: T): T {
  if (obj && typeof obj === 'object' && !Object.isFrozen(obj)) {
    Object.freeze(obj);
    for (const val of Object.values(obj as Record<string, unknown>)) {
      deepFreeze(val);
    }
  }
  return obj;
}

export function makeRichRigGltf(options: {
  readonly heightScale?: number;
  readonly animations?: readonly THREE.AnimationClip[];
} = {}): GLTF {
  const s = options.heightScale ?? 1.0;
  const root = new THREE.Group();

  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.56 * s, 0);

  const leftUpLeg = new THREE.Bone();
  leftUpLeg.name = 'LeftUpLeg';
  leftUpLeg.position.set(0.09 * s, -0.04 * s, 0);
  const leftLeg = new THREE.Bone();
  leftLeg.name = 'LeftLeg';
  leftLeg.position.set(0, -0.26 * s, 0);
  const leftFoot = new THREE.Bone();
  leftFoot.name = 'LeftFoot';
  leftFoot.position.set(0, -0.26 * s, 0);
  leftLeg.add(leftFoot);
  leftUpLeg.add(leftLeg);
  hips.add(leftUpLeg);

  const rightUpLeg = new THREE.Bone();
  rightUpLeg.name = 'RightUpLeg';
  rightUpLeg.position.set(-0.09 * s, -0.04 * s, 0);
  const rightLeg = new THREE.Bone();
  rightLeg.name = 'RightLeg';
  rightLeg.position.set(0, -0.26 * s, 0);
  const rightFoot = new THREE.Bone();
  rightFoot.name = 'RightFoot';
  rightFoot.position.set(0, -0.26 * s, 0);
  rightLeg.add(rightFoot);
  rightUpLeg.add(rightLeg);
  hips.add(rightUpLeg);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.24 * s, 0);
  hips.add(spine);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.28 * s, 0);
  spine.add(head);

  const jaw = new THREE.Bone();
  jaw.name = 'Jaw';
  jaw.position.set(0, 0.04 * s, 0.06 * s);
  head.add(jaw);

  const hairStrand = new THREE.Bone();
  hairStrand.name = 'HairStrand1';
  hairStrand.position.set(0, 0.16 * s, -0.08 * s);
  head.add(hairStrand);

  const leftArm = new THREE.Bone();
  leftArm.name = 'LeftArm';
  leftArm.position.set(0.18 * s, 0.18 * s, 0);
  const leftForeArm = new THREE.Bone();
  leftForeArm.name = 'LeftForeArm';
  leftForeArm.position.set(0.18 * s, -0.08 * s, 0);
  const leftHand = new THREE.Bone();
  leftHand.name = 'LeftHand';
  leftHand.position.set(0.16 * s, -0.08 * s, 0);
  leftForeArm.add(leftHand);
  leftArm.add(leftForeArm);
  spine.add(leftArm);

  const rightArm = new THREE.Bone();
  rightArm.name = 'RightArm';
  rightArm.position.set(-0.18 * s, 0.18 * s, 0);
  const rightForeArm = new THREE.Bone();
  rightForeArm.name = 'RightForeArm';
  rightForeArm.position.set(-0.18 * s, -0.08 * s, 0);
  const rightHand = new THREE.Bone();
  rightHand.name = 'RightHand';
  rightHand.position.set(-0.16 * s, -0.08 * s, 0);
  const rightThumb = new THREE.Bone();
  rightThumb.name = 'RightHandThumb1';
  rightThumb.position.set(-0.04 * s, 0, 0.03 * s);
  rightHand.add(rightThumb);
  rightForeArm.add(rightHand);
  rightArm.add(rightForeArm);
  spine.add(rightArm);

  const bodyGeo = new THREE.BoxGeometry(0.32 * s, 1.2 * s, 0.22 * s);
  bodyGeo.translate(0, 0.6 * s, 0);
  const bodyMesh = new THREE.Mesh(bodyGeo, new THREE.MeshStandardMaterial());
  bodyMesh.name = 'BodyMesh';

  const faceGeo = new THREE.BoxGeometry(0.16 * s, 0.16 * s, 0.16 * s);
  const posAttr = faceGeo.attributes['position'] as THREE.BufferAttribute;
  faceGeo.morphAttributes['position'] = [posAttr.clone()];
  const faceMesh = new THREE.Mesh(faceGeo, new THREE.MeshStandardMaterial());
  faceMesh.name = 'FaceMesh';
  faceMesh.morphTargetInfluences = [0];
  faceMesh.position.set(0, 1.05 * s, 0);

  root.add(hips, bodyMesh, faceMesh);

  const walkTrack = new THREE.QuaternionKeyframeTrack('RightArm.quaternion', [0, 0.5, 1], [0, 0, 0, 1, 0.15, 0, 0, 0.98, 0, 0, 0, 1]);
  const defaultWalk = new THREE.AnimationClip('walk', 1, [walkTrack]);

  return {
    scene: root,
    scenes: [root],
    animations: options.animations ? [...options.animations] : [defaultWalk],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

export function makePropGltf(size: readonly [number, number, number] = [0.14, 0.22, 0.14]): GLTF {
  const group = new THREE.Group();
  const mesh = new THREE.Mesh(
    new THREE.BoxGeometry(size[0], size[1], size[2]),
    new THREE.MeshStandardMaterial({ color: 0x33aaee }),
  );
  mesh.name = 'PropMesh';
  group.add(mesh);
  return {
    scene: group,
    scenes: [group],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

export function makeHouseDescriptors(): Map<string, StageSceneDescriptor> {
  const baseLiving = makeTestSceneDescriptor('family_house_living', {
    buildingId: 'family_house',
    npcs: [
      {
        id: 'npc_mama',
        npcId: 'mama',
        bodyModelId: 'body_adult_f',
        hairModelId: null,
        hairTokenId: 'hair_dark_brown',
        position: { x: 0.6, y: 0, z: -0.6 },
        rotationY: 0,
        walkTo: { x: 0.6, y: 0, z: -0.2 },
        spotId: 'spot_mama',
        interactive: true,
      },
    ],
    spots: {
      spot_mama: { id: 'spot_mama', position: { x: 0.6, y: 0, z: -0.6 }, layoutPoint: { x: 120, y: 250 } },
      plant_big_planter: { id: 'plant_big_planter', position: { x: 2.2, y: 0, z: -1.8 }, layoutPoint: { x: 165, y: 225 } },
    },
    props: [
      {
        id: 'living_sofa_prop',
        touchAreaId: 'ta_fh_living_sofa',
        itemId: 'item_sofa',
        modelId: null,
        displayKind: 'architecture',
        position: { x: -1.3, y: 0, z: -2.18 },
        rotationY: 0,
        bounds3d: { minX: -2.42, minY: 0, minZ: -2.72, maxX: -0.18, maxY: 1.05, maxZ: -1.64 },
        hitBox: { minX: -2.42, minY: 0, minZ: -2.72, maxX: -0.18, maxY: 1.05, maxZ: -1.64 },
        walkTo: { x: -1.3, y: 0, z: -1.16 },
        faceTarget: { x: -1.3, y: 0.45, z: -2.18 },
        interactive: true,
      },
      {
        id: 'living_chair_prop',
        touchAreaId: 'living_chair',
        itemId: 'living_chair',
        modelId: null,
        displayKind: 'architecture',
        position: { x: 1.5, y: 0, z: -1.4 },
        rotationY: -0.4,
        bounds3d: { minX: 1.15, minY: 0, minZ: -1.75, maxX: 1.85, maxY: 0.9, maxZ: -1.05 },
        hitBox: { minX: 1.15, minY: 0, minZ: -1.75, maxX: 1.85, maxY: 0.9, maxZ: -1.05 },
        walkTo: { x: 1.5, y: 0, z: -0.6 },
        faceTarget: { x: 1.5, y: 0.45, z: -1.4 },
        interactive: true,
      },
      {
        id: 'living_coffee_table_prop',
        touchAreaId: 'living_table',
        itemId: 'living_table',
        modelId: null,
        displayKind: 'architecture',
        position: { x: -1.3, y: 0, z: -0.95 },
        rotationY: 0,
        bounds3d: { minX: -1.75, minY: 0, minZ: -1.25, maxX: -0.85, maxY: 0.46, maxZ: -0.65 },
        hitBox: { minX: -1.75, minY: 0, minZ: -1.25, maxX: -0.85, maxY: 0.46, maxZ: -0.65 },
        walkTo: { x: -1.3, y: 0, z: -0.25 },
        faceTarget: { x: -1.3, y: 0.46, z: -0.95 },
        interactive: true,
      },
      {
        id: 'decor_porch_plant',
        touchAreaId: 'plant_big_planter',
        itemId: 'plant_big_planter',
        modelId: null,
        displayKind: 'architecture',
        position: { x: 2.2, y: 0, z: -1.8 },
        rotationY: 0,
        bounds3d: { minX: 1.9, minY: 0, minZ: -2.1, maxX: 2.5, maxY: 0.95, maxZ: -1.5 },
        hitBox: { minX: 1.9, minY: 0, minZ: -2.1, maxX: 2.5, maxY: 0.95, maxZ: -1.5 },
        walkTo: { x: 2.2, y: 0, z: -1.1 },
        faceTarget: { x: 2.2, y: 0.95, z: -1.8 },
        interactive: true,
      },
      {
        id: 'kitchen_banana',
        touchAreaId: 'kitchen_guineo',
        itemId: 'kitchen_guineo',
        modelId: null,
        displayKind: 'custom_sculpt',
        position: { x: 0.2, y: 0.72, z: -1.6 },
        rotationY: 0,
        bounds3d: { minX: 0.05, minY: 0.72, minZ: -1.75, maxX: 0.35, maxY: 0.88, maxZ: -1.45 },
        hitBox: { minX: 0.0, minY: 0.7, minZ: -1.8, maxX: 0.4, maxY: 0.95, maxZ: -1.4 },
        walkTo: { x: 0.2, y: 0, z: -0.9 },
        faceTarget: { x: 0.2, y: 0.8, z: -1.6 },
        interactive: true,
      },
      {
        id: 'bath_vanity_sink',
        touchAreaId: 'bathroom_sink',
        itemId: 'bathroom_sink',
        modelId: null,
        displayKind: 'architecture',
        position: { x: -2.6, y: 0, z: 0.8 },
        rotationY: Math.PI * 0.5,
        bounds3d: { minX: -3.0, minY: 0, minZ: 0.4, maxX: -2.2, maxY: 0.82, maxZ: 1.2 },
        hitBox: { minX: -3.0, minY: 0, minZ: 0.4, maxX: -2.2, maxY: 0.82, maxZ: 1.2 },
        walkTo: { x: -1.8, y: 0, z: 0.8 },
        faceTarget: { x: -2.6, y: 0.82, z: 0.8 },
        interactive: true,
      },
      {
        id: 'bedroom_bed_prop',
        touchAreaId: 'bedroom_bed',
        itemId: 'bedroom_bed',
        modelId: null,
        displayKind: 'architecture',
        position: { x: 2.1, y: 0, z: 1.2 },
        rotationY: 0,
        bounds3d: { minX: 1.4, minY: 0, minZ: 0.3, maxX: 2.8, maxY: 0.62, maxZ: 2.1 },
        hitBox: { minX: 1.4, minY: 0, minZ: 0.3, maxX: 2.8, maxY: 0.62, maxZ: 2.1 },
        walkTo: { x: 1.1, y: 0, z: 1.2 },
        faceTarget: { x: 2.1, y: 0.56, z: 1.2 },
        interactive: true,
      },
    ],
    interactionAnchors: {
      living_empty_glass: {
        id: 'living_empty_glass',
        roomId: 'living',
        kind: 'prop',
        linkedPlacementId: 'living_sofa_prop',
        touchAreaId: null,
        itemId: 'item_drinking_glass',
        approach: { x: -2.05, y: 0, z: -1.25 },
        facing: { x: -2.05, y: 0.56, z: -2.12 },
        contact: { x: -2.05, y: 0.48, z: -2.12 },
      },
      ta_fh_living_sofa: {
        id: 'ta_fh_living_sofa',
        roomId: 'living',
        kind: 'seat',
        linkedPlacementId: 'living_sofa_prop',
        touchAreaId: 'ta_fh_living_sofa',
        itemId: 'item_sofa',
        approach: { x: -1.3, y: 0, z: -1.16 },
        facing: { x: -1.3, y: 0.45, z: -0.2 },
        contact: { x: -1.3, y: 0.45, z: -2.18 },
      },
      living_chair: {
        id: 'living_chair',
        roomId: 'living',
        kind: 'seat',
        linkedPlacementId: 'living_chair_prop',
        touchAreaId: 'living_chair',
        itemId: 'living_chair',
        approach: { x: 1.5, y: 0, z: -0.6 },
        facing: { x: 1.2, y: 0.44, z: -0.4 },
        contact: { x: 1.5, y: 0.44, z: -1.4 },
      },
      bathroom_sink: {
        id: 'bathroom_sink',
        roomId: 'living',
        kind: 'prop',
        linkedPlacementId: 'bath_vanity_sink',
        touchAreaId: 'bathroom_sink',
        itemId: 'bathroom_sink',
        approach: { x: -1.8, y: 0, z: 0.8 },
        facing: { x: -2.6, y: 0.82, z: 0.8 },
        contact: { x: -2.6, y: 0.82, z: 0.8 },
      },
      bedroom_bed: {
        id: 'bedroom_bed',
        roomId: 'living',
        kind: 'seat',
        linkedPlacementId: 'bedroom_bed_prop',
        touchAreaId: 'bedroom_bed',
        itemId: 'bedroom_bed',
        approach: { x: 1.1, y: 0, z: 1.2 },
        facing: { x: 2.1, y: 0.56, z: 2.1 },
        contact: { x: 2.1, y: 0.56, z: 1.2 },
      },
    },
  });

  const baseKitchen = makeTestSceneDescriptor('family_house_kitchen', {
    buildingId: 'family_house',
  });
  return new Map([
    ['family_house_living', baseLiving],
    ['family_house_kitchen', baseKitchen],
  ]);
}

export function makeHouseSnapshot(overrides: Partial<TownStageSnapshot> = {}): TownStageSnapshot {
  return makeTestSnapshot({
    sceneId: 'family_house_living',
    roomId: 'living',
    actors: [
      {
        id: 'player',
        kind: 'player',
        position: { x: 80, y: 280 },
        heading: 0,
        animation: 'idle',
        appearance: DEFAULT_APPEARANCE,
      },
      {
        id: 'mama',
        kind: 'npc',
        position: { x: 120, y: 250 },
        heading: 0,
        animation: 'idle',
        appearance: null,
      },
    ],
    items: [
      { id: 'ta_fh_living_sofa', position: null, state: 'normal' },
      { id: 'living_chair', position: null, state: 'normal' },
      { id: 'living_table', position: null, state: 'normal' },
      { id: 'living_empty_glass', position: null, state: 'normal' },
      { id: 'plant_big_planter', position: null, state: 'normal' },
      { id: 'kitchen_guineo', position: null, state: 'normal' },
      { id: 'bathroom_sink', position: null, state: 'normal' },
      { id: 'bedroom_bed', position: null, state: 'normal' },
    ],
    ...overrides,
  });
}

export function makeActionRequest(overrides: Partial<TownActionRequest> = {}): TownActionRequest {
  return {
    version: TOWN_ACTION_CONTRACT_VERSION,
    actionId: 'act_1',
    action: 'drink',
    mode: 'oneShot',
    roomId: 'living',
    actor: { kind: 'actor', id: 'player' },
    target: null,
    vessel: null,
    gear: [],
    partner: null,
    contacts: [],
    ...overrides,
  };
}

export function countVisibleGlassInstances(stage: ThreeTownStage): number {
  const internals = stage as unknown as {
    readonly dynamicItems: ReadonlyMap<string, { readonly group: THREE.Group }>;
    readonly actors: ReadonlyMap<string, { readonly rig: { readonly heldPropGroup: THREE.Group | null } }>;
  };
  let count = 0;
  const dyn = internals.dynamicItems.get('living_empty_glass');
  if (dyn && dyn.group.visible) count += 1;
  for (const actor of internals.actors.values()) {
    if (actor.rig.heldPropGroup && actor.rig.heldPropGroup.visible) {
      count += 1;
    }
  }
  return count;
}
