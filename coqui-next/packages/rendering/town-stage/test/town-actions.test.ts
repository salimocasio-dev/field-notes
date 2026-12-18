// @vitest-environment jsdom
import {
  createTownActionLedger,
  supportsTownStageActions,
  TOWN_ACTION_CONTRACT_VERSION,
  type TownActionEvent,
  type TownActionRequest,
  type TownStageSnapshot,
} from '@coqui/contracts';
import { buildFamilyHouseLivingScene } from '@coqui/town-scenes';
import type { ActorState } from '../src/stage-helpers.ts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  bindActionClipToRig,
  buildRiggedCharacter,
  DisposableRegistry,
  type StageSceneDescriptor,
  ThreeTownStage,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function deepFreeze<T>(obj: T): T {
  if (obj && typeof obj === 'object' && !Object.isFrozen(obj)) {
    Object.freeze(obj);
    for (const val of Object.values(obj as Record<string, unknown>)) {
      deepFreeze(val);
    }
  }
  return obj;
}

function makeRichRigGltf(options: {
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

function makePropGltf(size: readonly [number, number, number] = [0.14, 0.22, 0.14]): GLTF {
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

function makeHouseDescriptors(): Map<string, StageSceneDescriptor> {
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

function makeHouseSnapshot(overrides: Partial<TownStageSnapshot> = {}): TownStageSnapshot {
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

function makeActionRequest(overrides: Partial<TownActionRequest> = {}): TownActionRequest {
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

function countVisibleGlassInstances(stage: ThreeTownStage): number {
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

describe('TownStageActions & house action runner (#1735)', () => {
  it('implements TownStageActions and plays all 9 house actions against real targets for child & adult rigs without duplicating furniture', async () => {
    const descriptors = makeHouseDescriptors();
    const childGltf = makeRichRigGltf({ heightScale: 0.95 });
    const adultGltf = makeRichRigGltf({ heightScale: 1.4 });
    const glbs = new Map<string, GLTF>([
      ['body_kid_overalls_walking', childGltf],
      ['body_adult_f', adultGltf],
    ]);
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: deepFreeze(makeHouseSnapshot()),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: (url) => {
          const key = url.replace(/^\//, '').replace(/\.glb$/, '');
          const gltf = glbs.get(key);
          return gltf ? Promise.resolve(gltf) : Promise.reject(new Error(`missing ${key}`));
        },
        createRenderer: mock.createRenderer,
      },
    );

    expect(supportsTownStageActions(stage)).toBe(true);
    const ledger = createTownActionLedger();
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => {
      events.push(ev);
      if (ev.type === 'rejected' && ev.reason === 'duplicateAction') return;
      const admission = ledger.admit(ev);
      expect(admission).toEqual({ admitted: true });
    });

    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly builtScene: { readonly props: readonly unknown[] } | null;
      readonly actors: ReadonlyMap<string, { readonly position: { x: number; y: number; z: number } }>;
    };
    const initialPropCount = internals.builtScene?.props.length ?? 0;

    let clockMs = 1000;
    const stepBy = (dtMs: number, steps = 1): void => {
      for (let i = 0; i < steps; i += 1) {
        clockMs += dtMs;
        stage.stepFrameForTest(clockMs);
      }
    };

    const runOneShot = (req: TownActionRequest): void => {
      expect(ledger.open(deepFreeze(req))).toBe('opened');
      stage.startAction(req);
      stepBy(80, 20);
      expect(ledger.status(req.actionId)).toBe('ended');
    };

    // 1. pickup glass (child)
    runOneShot(
      makeActionRequest({
        actionId: 'a_pickup',
        action: 'pickup',
        target: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'c_grab', effect: 'grab', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'player' });

    // 2. handOff glass from child player to adult mama
    runOneShot(
      makeActionRequest({
        actionId: 'a_handoff',
        action: 'handOff',
        partner: { kind: 'actor', id: 'mama' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'c_give', effect: 'handOff', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'mama' });

    // 3. drink (adult mama) and release back onto living_table
    runOneShot(
      makeActionRequest({
        actionId: 'a_drink',
        action: 'drinkWater',
        actor: { kind: 'actor', id: 'mama' },
        target: { kind: 'item', id: 'living_table' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'c_rel', effect: 'release', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    expect(stage.getHeldPropOwner('living_empty_glass')).toBeNull();

    // 4. eatGuineo
    runOneShot(
      makeActionRequest({
        actionId: 'a_eat',
        action: 'eatGuineo',
        target: { kind: 'item', id: 'kitchen_guineo' },
        contacts: [
          { id: 'c_g', effect: 'grab', prop: { kind: 'item', id: 'kitchen_guineo' } },
          { id: 'c_r', effect: 'release', prop: { kind: 'item', id: 'kitchen_guineo' } },
        ],
      }),
    );

    // 5. water plant
    runOneShot(
      makeActionRequest({
        actionId: 'a_water',
        action: 'waterPlant',
        target: { kind: 'spot', id: 'plant_big_planter' },
        contacts: [{ id: 'c_pour', effect: 'touch', prop: null }],
      }),
    );

    // 6. washHands at bathroom_sink
    runOneShot(
      makeActionRequest({
        actionId: 'a_wash',
        action: 'washHands',
        target: { kind: 'spot', id: 'bathroom_sink' },
        contacts: [{ id: 'c_scrub', effect: 'touch', prop: null }],
      }),
    );

    // 7. sit (sustained) fitted to child & adult size on sofa/chair
    const sitChildReq = makeActionRequest({
      actionId: 'a_sit_child',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(sitChildReq)).toBe('opened');
    stage.startAction(sitChildReq);
    stepBy(80, 12);
    expect(ledger.status('a_sit_child')).toBe('holding');
    const childHipsDiag = stage.getRigDiagnostics()?.player;
    if (!childHipsDiag) throw new Error('Expected child rig diagnostics');
    // Seated child hips rest near sofa contact Y (~0.45)
    expect(childHipsDiag.hipsY).toBeGreaterThan(0.35);
    expect(childHipsDiag.hipsY).toBeLessThan(0.68);

    // 8. stand supersedes sit and returns to floor
    const standReq = makeActionRequest({
      actionId: 'a_stand',
      action: 'stand',
      mode: 'oneShot',
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(standReq)).toBe('opened');
    stage.startAction(standReq);
    expect(events.some((e) => e.type === 'ended' && e.actionId === 'a_sit_child' && e.outcome === 'interrupted' && e.reason === 'superseded')).toBe(true);
    stepBy(80, 10);
    expect(ledger.status('a_stand')).toBe('ended');
    expect(internals.actors.get('player')?.position.y).toBeCloseTo(0, 2);

    // Adult sit on living_chair fits adult hips to chair contact Y (~0.44)
    const sitAdultReq = makeActionRequest({
      actionId: 'a_sit_adult',
      action: 'sitDown',
      mode: 'sustained',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'spot', id: 'living_chair' },
    });
    expect(ledger.open(sitAdultReq)).toBe('opened');
    stage.startAction(sitAdultReq);
    stepBy(80, 10);
    expect(ledger.status('a_sit_adult')).toBe('holding');
    const adultHipsDiag = stage.getRigDiagnostics()?.npcs[0];
    if (!adultHipsDiag) throw new Error('Expected adult rig diagnostics');
    expect(adultHipsDiag.hipsY).toBeGreaterThan(0.35);
    expect(adultHipsDiag.hipsY).toBeLessThan(0.70);
    stage.releaseAction('a_sit_adult');
    expect(ledger.status('a_sit_adult')).toBe('ended');

    // 9. bedtime (sustained) on bedroom_bed
    const bedReq = makeActionRequest({
      actionId: 'a_bed',
      action: 'bedtime',
      mode: 'sustained',
      target: { kind: 'spot', id: 'bedroom_bed' },
    });
    expect(ledger.open(bedReq)).toBe('opened');
    stage.startAction(bedReq);
    stepBy(80, 14);
    expect(ledger.status('a_bed')).toBe('holding');
    expect(internals.actors.get('player')?.position.y).toBeGreaterThan(0.5);
    stage.releaseAction('a_bed');
    expect(ledger.status('a_bed')).toBe('ended');
    expect(internals.actors.get('player')?.position.y).toBeCloseTo(0, 2);

    // Zero duplicated room furniture
    expect(internals.builtScene?.props.length).toBe(initialPropCount);
    stage.dispose();
  });

  it('binds authored clips preserving body, grip/finger, hair, and facial/morph tracks without mutating source clips', async () => {
    const reg = new DisposableRegistry();
    const rigGltf = makeRichRigGltf();
    const rig = buildRiggedCharacter(rigGltf, null, 'hair_short_messy', null, reg);

    const bodyTrack = new THREE.QuaternionKeyframeTrack('mixamorig:Spine.quaternion', [0, 0.4, 0.8], [0, 0, 0, 1, 0.1, 0, 0, 0.99, 0, 0, 0, 1]);
    const gripTrack = new THREE.QuaternionKeyframeTrack('mixamorigRightHandThumb1.quaternion', [0, 0.4, 0.8], [0, 0, 0, 1, 0.25, 0, 0, 0.96, 0, 0, 0, 1]);
    const hairTrack = new THREE.QuaternionKeyframeTrack('HairStrand1.quaternion', [0, 0.4, 0.8], [0, 0, 0, 1, 0, 0.15, 0, 0.98, 0, 0, 0, 1]);
    const jawTrack = new THREE.QuaternionKeyframeTrack('Jaw.quaternion', [0, 0.4, 0.8], [0, 0, 0, 1, 0.12, 0, 0, 0.99, 0, 0, 0, 1]);
    const morphTrack = new THREE.NumberKeyframeTrack('FaceMesh.morphTargetInfluences[0]', [0, 0.4, 0.8], [0, 0.85, 0.1]);

    const sourceClip = new THREE.AnimationClip('Armature|drinkWater|baselayer', 0.8, [
      bodyTrack,
      gripTrack,
      hairTrack,
      jawTrack,
      morphTrack,
    ]);
    sourceClip.userData = { contactBeats: [0.6, 0.25] };
    const snapTrackNames = sourceClip.tracks.map((t) => t.name);
    const snapMorphVals = Array.from(morphTrack.values);

    const bound = bindActionClipToRig(sourceClip, rig.root);
    if (!bound) throw new Error('Expected bound clip');
    expect(bound.preservedTracks).toEqual({
      body: 1,
      grip: 1,
      hair: 1,
      facial: 2,
      total: 5,
    });
    expect(bound.contactBeatsSec).toEqual([0.25, 0.6]);
    expect(sourceClip.tracks.map((t) => t.name)).toEqual(snapTrackNames);
    expect(Array.from(morphTrack.values)).toEqual(snapMorphVals);
    reg.disposeAll();

    // Play through ThreeTownStage via actionClipResolver and check beats + morph playback
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: () => Promise.resolve(rigGltf),
        createRenderer: mock.createRenderer,
        actionClipResolver: (action) => (action === 'drinkWater' ? sourceClip : null),
      },
    );
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => events.push(ev));
    await stage.initialize();
    await flushMicrotasks();

    stage.startAction(
      makeActionRequest({
        actionId: 'clip_drink',
        action: 'drinkWater',
        contacts: [
          { id: 'beat_1', effect: 'touch', prop: null },
          { id: 'beat_2', effect: 'touch', prop: null },
        ],
      }),
    );

    stage.stepFrameForTest(1200);
    expect(events.filter((e) => e.type === 'contact')).toHaveLength(0);
    for (let ms = 1260; ms <= 1500; ms += 60) {
      stage.stepFrameForTest(ms);
    }
    expect(events.filter((e) => e.type === 'contact').map((e) => (e as { contactId: string }).contactId)).toEqual(['beat_1']);

    const internals = stage as unknown as {
      readonly actors: ReadonlyMap<string, { readonly rig: { readonly root: THREE.Group } }>;
    };
    const face = internals.actors.get('player')?.rig.root.getObjectByName('FaceMesh') as THREE.Mesh | undefined;
    expect(face?.morphTargetInfluences?.[0]).toBeGreaterThan(0.1);

    for (let ms = 1560; ms <= 1860; ms += 60) {
      stage.stepFrameForTest(ms);
    }
    expect(events.filter((e) => e.type === 'contact').map((e) => (e as { contactId: string }).contactId)).toEqual([
      'beat_1',
      'beat_2',
    ]);
    for (let ms = 1920; ms <= 2160; ms += 60) {
      stage.stepFrameForTest(ms);
    }
    expect(events.at(-1)).toEqual({ type: 'ended', actionId: 'clip_drink', outcome: 'finished', reason: null });
    expect(sourceClip.tracks.map((t) => t.name)).toEqual(snapTrackNames);
    stage.dispose();
  });

  it('enforces exactly one visible glass across pickup, walk, snapshot updates, handoff, sip, and release', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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

    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => events.push(ev));
    await stage.initialize();
    await flushMicrotasks();

    // Before pickup: 1 visible glass on sofa
    expect(countVisibleGlassInstances(stage)).toBe(1);

    // Pickup
    stage.startAction(
      makeActionRequest({
        actionId: 'g_pick',
        action: 'pickup',
        target: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'grab', effect: 'grab', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    expect(countVisibleGlassInstances(stage)).toBe(1);
    let ms = 1000;
    for (let i = 0; i < 12; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
      expect(countVisibleGlassInstances(stage)).toBe(1);
    }
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'player' });

    // Snapshot update while carrying must NEVER spawn a second glass
    stage.apply(makeHouseSnapshot({ timeBlock: 'afternoon' }));
    expect(countVisibleGlassInstances(stage)).toBe(1);

    // Walk while carrying glass keeps single glass in hand
    stage.send({ type: 'walkTo', requestId: 'carry_walk', actorId: 'player', to: { x: 105, y: 265 } });
    for (let i = 0; i < 6; i += 1) {
      ms += 50;
      stage.stepFrameForTest(ms);
      expect(countVisibleGlassInstances(stage)).toBe(1);
    }

    // HandOff from player -> mama
    stage.startAction(
      makeActionRequest({
        actionId: 'g_give',
        action: 'handOff',
        partner: { kind: 'actor', id: 'mama' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'give', effect: 'handOff', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    expect(countVisibleGlassInstances(stage)).toBe(1);
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'player' });

    for (let i = 0; i < 14; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
      expect(countVisibleGlassInstances(stage)).toBe(1);
    }
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'mama' });

    // Sip and release
    stage.startAction(
      makeActionRequest({
        actionId: 'g_drink',
        action: 'drink',
        actor: { kind: 'actor', id: 'mama' },
        target: { kind: 'item', id: 'living_table' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'put', effect: 'release', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    for (let i = 0; i < 16; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
      expect(countVisibleGlassInstances(stage)).toBe(1);
    }
    expect(stage.getHeldPropOwner('living_empty_glass')).toBeNull();
    expect(countVisibleGlassInstances(stage)).toBe(1);
    stage.dispose();
  });

  it('handles interruptions, early release, pause, propBusy, missing assets, reduced motion, room exit, and dispose', async () => {
    const descriptors = makeHouseDescriptors();
    const apronGltf = makePropGltf([0.3, 0.4, 0.1]);
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: (url) =>
          url === '/gear_apron.glb' ? Promise.resolve(apronGltf) : Promise.reject(new Error('missing')),
        createRenderer: mock.createRenderer,
      },
    );
    const ledger = createTownActionLedger();
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => {
      events.push(ev);
      if (!(ev.type === 'rejected' && ev.reason === 'duplicateAction')) {
        expect(ledger.admit(ev).admitted).toBe(true);
      }
    });

    await stage.initialize();
    await flushMicrotasks();

    // Preload apron gear via glbLoader
    const glbLoader = (stage as unknown as { readonly glbLoader: { preload(ids: string[]): Promise<void> } }).glbLoader;
    await glbLoader.preload(['gear_apron']);

    // Rejection checks: wrongRoom, unsupportedAction, unknownActor, unknownTarget, duplicateAction
    const sendAction = (req: TownActionRequest): void => {
      expect(ledger.open(deepFreeze(req))).toBe('opened');
      stage.startAction(req);
    };

    sendAction(makeActionRequest({ actionId: 'bad_room', roomId: 'kitchen' }));
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'bad_room', reason: 'wrongRoom' });
    stage.startAction(makeActionRequest({ actionId: 'bad_room', roomId: 'living' }));
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'bad_room', reason: 'duplicateAction' });

    sendAction(makeActionRequest({ actionId: 'bad_act', action: 'flyAway' }));
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'bad_act', reason: 'unsupportedAction' });

    sendAction(makeActionRequest({ actionId: 'bad_spot', action: 'sit', target: { kind: 'spot', id: 'nope' } }));
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'bad_spot', reason: 'unknownTarget' });

    // Unknown/ended cancelAction & releaseAction + releaseAction on oneShot are no-ops
    const beforeNoOpCount = events.length;
    stage.cancelAction('never_existed');
    stage.releaseAction('never_existed');
    stage.cancelAction('bad_room');
    expect(events.length).toBe(beforeNoOpCount);

    // Seat change (sit on sofa -> hold across frames & snapshot -> sit on chair supersedes first)
    const seat1 = makeActionRequest({
      actionId: 'seat_1',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    sendAction(seat1);
    let ms = 900;
    for (let i = 0; i < 10; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(ledger.status('seat_1')).toBe('holding');
    stage.apply(makeHouseSnapshot({ timeBlock: 'afternoon' }));
    ms += 80;
    stage.stepFrameForTest(ms);
    expect(ledger.status('seat_1')).toBe('holding');
    sendAction(
      makeActionRequest({
        actionId: 'seat_2',
        action: 'sit',
        mode: 'sustained',
        target: { kind: 'spot', id: 'living_chair' },
      }),
    );
    expect(events.some((e) => e.type === 'ended' && e.actionId === 'seat_1' && e.outcome === 'interrupted' && e.reason === 'superseded')).toBe(true);
    stage.cancelAction('seat_2');
    expect(ledger.status('seat_2')).toBe('ended');

    // Early release before holding: finishes right after holding
    const earlyReq = makeActionRequest({
      actionId: 'early_sit',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'living_chair' },
    });
    sendAction(earlyReq);
    stage.releaseAction('early_sit');
    expect(ledger.status('early_sit')).toBe('running');
    for (let i = 0; i < 10; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(ledger.status('early_sit')).toBe('ended');
    const holdIdx = events.findIndex((e) => e.type === 'holding' && e.actionId === 'early_sit');
    const endIdx = events.findIndex((e) => e.type === 'ended' && e.actionId === 'early_sit');
    expect(holdIdx).toBeGreaterThan(-1);
    expect(endIdx).toBe(holdIdx + 1);

    // Pause stops timer & contacts; resume completes; releaseAction on oneShot is no-op
    const pauseReq = makeActionRequest({
      actionId: 'paused_drink',
      action: 'drink',
      vessel: { kind: 'item', id: 'living_empty_glass' },
      gear: [{ kind: 'gear', id: 'gear_apron' }, { kind: 'gear', id: 'missing_towel' }],
      contacts: [{ id: 'c1', effect: 'release', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    sendAction(pauseReq);
    stage.releaseAction('paused_drink');
    const acceptedPause = events.find((e) => e.type === 'accepted' && e.actionId === 'paused_drink') as Extract<
      TownActionEvent,
      { type: 'accepted' }
    >;
    expect(acceptedPause.degraded).toEqual(['gearAssetMissing']);

    // propBusy check for disjoint actor (mama) while player drinks living_empty_glass
    const busyReq = makeActionRequest({
      actionId: 'mama_busy',
      action: 'pickup',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'g', effect: 'grab', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    sendAction(busyReq);
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'mama_busy', reason: 'propBusy' });

    // Pause
    stage.setActive(false);
    ms += 500;
    stage.stepFrameForTest(ms);
    ms += 500;
    stage.stepFrameForTest(ms);
    expect(ledger.status('paused_drink')).toBe('running');
    expect(ledger.firedContacts('paused_drink')).toEqual([]);

    // Resume
    stage.setActive(true);
    for (let i = 0; i < 14; i += 1) {
      ms += 100;
      stage.stepFrameForTest(ms);
    }
    expect(ledger.status('paused_drink')).toBe('ended');

    // Command interruptions: walkTo, turnTo, playAnimation
    const startSitForCmd = (id: string): void => {
      sendAction(
        makeActionRequest({
          actionId: id,
          action: 'sit',
          mode: 'sustained',
          target: { kind: 'spot', id: 'living_chair' },
        }),
      );
    };
    startSitForCmd('cmd_walk');
    stage.send({ type: 'walkTo', requestId: 'walk_int', actorId: 'player', to: { x: 100, y: 270 } });
    expect(events.at(-1)).toEqual({ type: 'ended', actionId: 'cmd_walk', outcome: 'interrupted', reason: 'superseded' });

    startSitForCmd('cmd_turn');
    stage.send({ type: 'turnTo', requestId: 'turn_int', actorId: 'player', target: { kind: 'actor', id: 'mama' } });
    expect(events.at(-1)).toEqual({ type: 'ended', actionId: 'cmd_turn', outcome: 'interrupted', reason: 'superseded' });

    startSitForCmd('cmd_anim');
    stage.send({ type: 'playAnimation', requestId: 'anim_int', actorId: 'player', animation: 'wave' });
    expect(events.at(-1)).toEqual({ type: 'ended', actionId: 'cmd_anim', outcome: 'interrupted', reason: 'superseded' });

    // Participant removed (item hidden AND actor removed)
    const remReq = makeActionRequest({
      actionId: 'rem_glass',
      action: 'drink',
      vessel: { kind: 'item', id: 'living_empty_glass' },
    });
    sendAction(remReq);
    stage.apply(
      makeHouseSnapshot({
        items: makeHouseSnapshot().items.map((it) =>
          it.id === 'living_empty_glass' ? { ...it, state: 'hidden' } : it,
        ),
      }),
    );
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'rem_glass',
      outcome: 'interrupted',
      reason: 'participantRemoved',
    });

    sendAction(
      makeActionRequest({
        actionId: 'rem_actor',
        action: 'sit',
        mode: 'sustained',
        actor: { kind: 'actor', id: 'mama' },
        target: { kind: 'spot', id: 'living_chair' },
      }),
    );
    stage.apply(
      makeHouseSnapshot({
        actors: makeHouseSnapshot().actors.filter((a) => a.id !== 'mama'),
      }),
    );
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'rem_actor',
      outcome: 'interrupted',
      reason: 'participantRemoved',
    });

    // Mid-action reduced motion settles immediately, and initial reducedMotion settles on start
    stage.apply(makeHouseSnapshot());
    const rmReq = makeActionRequest({
      actionId: 'rm_act',
      action: 'pickup',
      target: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'g1', effect: 'grab', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    sendAction(rmReq);
    stage.apply(makeHouseSnapshot({ reducedMotion: true }));
    expect(ledger.status('rm_act')).toBe('ended');
    expect(ledger.firedContacts('rm_act')).toEqual(['g1']);

    const initialRmReq = makeActionRequest({
      actionId: 'rm_init',
      action: 'drink',
      vessel: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'r1', effect: 'release', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    sendAction(initialRmReq);
    expect(
      events.some(
        (e) =>
          e.type === 'accepted' &&
          e.actionId === 'rm_init' &&
          e.presentation === 'settled' &&
          e.degraded.includes('reducedMotion'),
      ),
    ).toBe(true);
    expect(ledger.status('rm_init')).toBe('ended');

    // Room exit + re-entry
    stage.apply(makeHouseSnapshot({ reducedMotion: false }));
    const exitSitReq = makeActionRequest({
      actionId: 'exit_sit',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'living_chair' },
    });
    sendAction(exitSitReq);
    stage.apply(makeHouseSnapshot({ sceneId: 'family_house_kitchen', roomId: 'kitchen', items: [] }));
    await flushMicrotasks();
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'exit_sit',
      outcome: 'interrupted',
      reason: 'sceneChanged',
    });
    stage.apply(makeHouseSnapshot());
    await flushMicrotasks();
    expect(countVisibleGlassInstances(stage)).toBe(1);

    // contextLost interrupts active action
    sendAction(
      makeActionRequest({
        actionId: 'ctx_lost_sit',
        action: 'sit',
        mode: 'sustained',
        target: { kind: 'spot', id: 'living_chair' },
      }),
    );
    const canvas = (stage as unknown as { readonly canvas: HTMLCanvasElement | null }).canvas;
    canvas?.dispatchEvent(new Event('webglcontextlost', { cancelable: true }));
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'ctx_lost_sit',
      outcome: 'interrupted',
      reason: 'contextLost',
    });
    canvas?.dispatchEvent(new Event('webglcontextrestored'));

    // dispose() ends active actions before returning and rejects later starts
    const dispSit = makeActionRequest({
      actionId: 'disp_sit',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'living_chair' },
    });
    sendAction(dispSit);
    stage.dispose();
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'disp_sit',
      outcome: 'disposed',
      reason: null,
    });
    sendAction(makeActionRequest({ actionId: 'after_disp' }));
    expect(events.at(-1)).toEqual({ type: 'rejected', actionId: 'after_disp', reason: 'disposed' });
  });

  it('reports propAssetMissing when a GLB prop model fails to load without rejecting, and handles cancelled-approach picking beside multiple props', async () => {
    const base = makeHouseDescriptors().get('family_house_living');
    if (!base) throw new Error('Expected family_house_living descriptor');
    const glbPropDesc: StageSceneDescriptor = {
      ...base,
      props: [
        ...base.props,
        {
          id: 'missing_glb_cup',
          touchAreaId: 'missing_glb_cup',
          itemId: 'missing_glb_cup',
          modelId: 'prop_missing_cup',
          displayKind: 'glb',
          position: { x: -0.6, y: 0.46, z: -0.95 },
          rotationY: 0,
          bounds3d: { minX: -0.7, minY: 0.46, minZ: -1.05, maxX: -0.5, maxY: 0.68, maxZ: -0.85 },
          hitBox: { minX: -0.75, minY: 0.46, minZ: -1.1, maxX: -0.45, maxY: 0.72, maxZ: -0.8 },
          walkTo: { x: -0.6, y: 0, z: -0.3 },
          faceTarget: { x: -0.6, y: 0.56, z: -0.95 },
          interactive: true,
        },
      ],
    };
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot({
          items: [
            ...makeHouseSnapshot().items,
            { id: 'missing_glb_cup', position: null, state: 'normal' },
          ],
        }),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: () => glbPropDesc,
        loadGltf: () => Promise.reject(new Error('404')),
        createRenderer: mock.createRenderer,
      },
    );
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => events.push(ev));
    await stage.initialize();
    await flushMicrotasks();

    stage.startAction(
      makeActionRequest({
        actionId: 'missing_prop_drink',
        action: 'drink',
        vessel: { kind: 'item', id: 'missing_glb_cup' },
      }),
    );
    expect(events[0]).toEqual({
      type: 'accepted',
      actionId: 'missing_prop_drink',
      presentation: 'animated',
      degraded: ['propAssetMissing'],
    });

    // Cancelled approach beside props (walkTo superseded by another walkTo) keeps closer props pickable
    stage.setCorner('se', true);
    stage.setZoomStep(1, true);
    stage.send({ type: 'walkTo', requestId: 'approach_1', actorId: 'player', to: { x: 145, y: 245 } });
    stage.stepFrameForTest(1000);
    stage.stepFrameForTest(1050);
    stage.send({ type: 'walkTo', requestId: 'approach_2', actorId: 'player', to: { x: 155, y: 255 } });
    let ms = 1100;
    for (let i = 0; i < 16; i += 1) {
      ms += 50;
      stage.stepFrameForTest(ms);
    }

    const plantProj = stage.projectTargetToScreen({ kind: 'item', id: 'plant_big_planter' });
    if (plantProj?.visible) {
      expect(stage.pickTargetAtScreenPos(plantProj.x, plantProj.y)).toEqual({
        kind: 'item',
        id: 'plant_big_planter',
      });
    }
    const playerProj = stage.projectTargetToScreen({ kind: 'actor', id: 'player' });
    if (!playerProj) throw new Error('Expected player screen projection');
    // This line of sight overlaps Mama. The closer player must not hide her.
    expect(stage.pickTargetAtScreenPos(playerProj.x, playerProj.y)).toEqual({
      kind: 'actor',
      id: 'mama',
    });
    stage.dispose();
  });

  it('reports clipMissing when actionClipResolver returns missing or requireAuthoredActionClips is true', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: () => '/missing.glb',
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: () => Promise.reject(new Error('offline')),
        createRenderer: mock.createRenderer,
        requireAuthoredActionClips: true,
        actionClipResolver: () => 'missing',
      },
    );
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => events.push(ev));
    await stage.initialize();
    await flushMicrotasks();

    stage.startAction(
      makeActionRequest({
        actionId: 'missing_clip_req',
        action: 'drink',
        contacts: [{ id: 'c1', effect: 'touch', prop: null }],
      }),
    );
    expect(events[0]).toEqual({
      type: 'accepted',
      actionId: 'missing_clip_req',
      presentation: 'settled',
      degraded: ['clipMissing'],
    });
    expect(events[1]).toMatchObject({ type: 'contact', contactId: 'c1' });
    expect(events[2]).toEqual({ type: 'ended', actionId: 'missing_clip_req', outcome: 'finished', reason: null });
    stage.dispose();
  });

  it('picks living_empty_glass cleanly over sofa, returns sofa when glass clears, and lets closer props beside player win', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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
    stage.setCorner('se', true);
    stage.setZoomStep(1, true);

    const glassProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' });
    const sofaProj = stage.projectTargetToScreen({ kind: 'item', id: 'ta_fh_living_sofa' });
    if (!glassProj || !sofaProj) throw new Error('Expected glass and sofa projections');
    expect(glassProj.visible).toBe(true);
    expect(sofaProj.visible).toBe(true);
    expect(stage.pickTargetAtScreenPos(glassProj.x, glassProj.y)).toEqual({
      kind: 'item',
      id: 'living_empty_glass',
    });
    expect(stage.pickTargetAtScreenPos(sofaProj.x, sofaProj.y)).toEqual({
      kind: 'item',
      id: 'ta_fh_living_sofa',
    });

    // Hiding glass returns taps at glass position to the sofa underneath
    stage.apply(
      makeHouseSnapshot({
        items: makeHouseSnapshot().items.map((it) =>
          it.id === 'living_empty_glass' ? { ...it, state: 'hidden' } : it,
        ),
      }),
    );
    expect(stage.pickTargetAtScreenPos(glassProj.x, glassProj.y)).toEqual({
      kind: 'item',
      id: 'ta_fh_living_sofa',
    });

    // Room exit + re-entry restores glass picking
    stage.apply(makeHouseSnapshot({ sceneId: 'family_house_kitchen', roomId: 'kitchen', items: [] }));
    await flushMicrotasks();
    stage.apply(makeHouseSnapshot());
    await flushMicrotasks();
    stage.setCorner('se', true);
    stage.setZoomStep(1, true);
    const restoredGlassProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' });
    if (!restoredGlassProj) throw new Error('Expected restored glass projection');
    expect(stage.pickTargetAtScreenPos(restoredGlassProj.x, restoredGlassProj.y)).toEqual({
      kind: 'item',
      id: 'living_empty_glass',
    });

    // Walk player right beside living_table (camera-closer side of table -> table is closer or overlapping)
    stage.send({ type: 'walkTo', requestId: 'walk_table', actorId: 'player', to: { x: 64, y: 270 } });
    let ms = 2000;
    for (let i = 0; i < 20; i += 1) {
      ms += 50;
      stage.stepFrameForTest(ms);
    }

    // Closer visible props beside player win while intentional player, NPC, and open-floor taps work
    const tableProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_table' });
    const chairProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_chair' });
    const npcProj = stage.projectTargetToScreen({ kind: 'actor', id: 'mama' });
    const playerProj = stage.projectTargetToScreen({ kind: 'actor', id: 'player' });

    if (tableProj?.visible) {
      expect(stage.pickTargetAtScreenPos(tableProj.x, tableProj.y)).toEqual({
        kind: 'item',
        id: 'living_table',
      });
    }
    if (chairProj?.visible) {
      expect(stage.pickTargetAtScreenPos(chairProj.x, chairProj.y)).toEqual({
        kind: 'item',
        id: 'living_chair',
      });
    }
    if (!npcProj || !playerProj) throw new Error('Expected npc and player projections');
    expect(stage.pickTargetAtScreenPos(npcProj.x, npcProj.y)).toEqual({ kind: 'actor', id: 'mama' });
    expect(stage.pickTargetAtScreenPos(playerProj.x, playerProj.y)).toEqual({ kind: 'actor', id: 'player' });

    const floorProj = stage.projectTargetToScreen({ kind: 'point', point: { x: 140, y: 340 } });
    if (!floorProj) throw new Error('Expected floor projection');
    expect(stage.pickTargetAtScreenPos(floorProj.x, floorProj.y)?.kind).toBe('point');

    stage.dispose();
  });

  it('keeps seated partner/actor in seated posture across handOff and drink until stand or walkTo', async () => {
    const descriptors = makeHouseDescriptors();
    const childGltf = makeRichRigGltf({ heightScale: 0.95 });
    const adultGltf = makeRichRigGltf({ heightScale: 1.4 });
    const glbs = new Map<string, GLTF>([
      ['body_kid_overalls_walking', childGltf],
      ['body_adult_f', adultGltf],
    ]);
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: deepFreeze(makeHouseSnapshot()),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: (url) => {
          const key = url.replace(/^\//, '').replace(/\.glb$/, '');
          const gltf = glbs.get(key);
          return gltf ? Promise.resolve(gltf) : Promise.reject(new Error(`missing ${key}`));
        },
        createRenderer: mock.createRenderer,
      },
    );

    const ledger = createTownActionLedger();
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => {
      events.push(ev);
      expect(ledger.admit(ev).admitted).toBe(true);
    });

    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly actors: ReadonlyMap<
        string,
        {
          readonly position: { x: number; y: number; z: number };
          readonly rig: { readonly root: THREE.Group; readonly idleRestQuats: ReadonlyMap<THREE.Bone, THREE.Quaternion> };
        }
      >;
    };

    let clockMs = 1000;
    const stepBy = (dtMs: number, steps = 1): void => {
      for (let i = 0; i < steps; i += 1) {
        clockMs += dtMs;
        stage.stepFrameForTest(clockMs);
      }
    };

    // 1. mama sits on living sofa (contact x = -1.3, z = -2.18)
    const mamaSitReq = makeActionRequest({
      actionId: 'mama_sit',
      action: 'sit',
      mode: 'sustained',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(mamaSitReq)).toBe('opened');
    stage.startAction(mamaSitReq);
    stepBy(80, 12);
    expect(ledger.status('mama_sit')).toBe('holding');

    const mamaActor = internals.actors.get('mama');
    if (!mamaActor) throw new Error('Expected mama actor');
    const seatedPos = { ...mamaActor.position };
    expect(seatedPos.x).toBeCloseTo(-1.3, 2);
    expect(seatedPos.z).toBeCloseTo(-2.18, 2);

    const leftUpLeg = mamaActor.rig.root.getObjectByName('LeftUpLeg') as THREE.Bone | undefined;
    if (!leftUpLeg) throw new Error('Expected LeftUpLeg bone');
    const idleQuat = mamaActor.rig.idleRestQuats.get(leftUpLeg)?.clone();
    if (!idleQuat) throw new Error('Expected idle rest quat for LeftUpLeg');
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);

    // 2. player hands glass to seated mama: mama MUST stay on sofa throughout and after handOff
    const handOffReq = makeActionRequest({
      actionId: 'give_to_seated_mama',
      action: 'handOff',
      partner: { kind: 'actor', id: 'mama' },
      vessel: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'c_give', effect: 'handOff', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    expect(ledger.open(handOffReq)).toBe('opened');
    stage.startAction(handOffReq);
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    stepBy(80, 5);
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);

    stepBy(80, 12);
    expect(ledger.status('give_to_seated_mama')).toBe('ended');
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'mama' });
    // After handOff finishes, mama remains seated (even across snapshot & frame steps)
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);
    stage.apply(makeHouseSnapshot({ timeBlock: 'afternoon' }));
    stepBy(80, 3);
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);

    // 3. seated mama drinks while staying seated through and after sip
    const drinkReq = makeActionRequest({
      actionId: 'seated_mama_drink',
      action: 'drinkWater',
      actor: { kind: 'actor', id: 'mama' },
      vessel: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'c_sip', effect: 'touch', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    expect(ledger.open(drinkReq)).toBe('opened');
    stage.startAction(drinkReq);
    stepBy(80, 6);
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);
    stepBy(80, 12);
    expect(ledger.status('seated_mama_drink')).toBe('ended');
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    expect(mamaActor.position.z).toBeCloseTo(seatedPos.z, 3);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeGreaterThan(0.5);

    // 4. stand rises mama smoothly from seat to floor and restores standing idle
    const standReq = makeActionRequest({
      actionId: 'mama_stand',
      action: 'stand',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(standReq)).toBe('opened');
    stage.startAction(standReq);
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);
    stepBy(80, 12);
    expect(ledger.status('mama_stand')).toBe('ended');
    expect(mamaActor.position.y).toBeCloseTo(0, 2);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeLessThan(0.1);

    // 5. walkTo on an idle-seated actor also clears seated state and stands up cleanly
    const mamaSitAgain = makeActionRequest({
      actionId: 'mama_sit_again',
      action: 'sit',
      mode: 'sustained',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(mamaSitAgain)).toBe('opened');
    stage.startAction(mamaSitAgain);
    stepBy(80, 12);
    expect(ledger.status('mama_sit_again')).toBe('holding');

    const pokeReq = makeActionRequest({
      actionId: 'mama_drink_2',
      action: 'drink',
      actor: { kind: 'actor', id: 'mama' },
    });
    expect(ledger.open(pokeReq)).toBe('opened');
    stage.startAction(pokeReq);
    stepBy(80, 20);
    expect(ledger.status('mama_drink_2')).toBe('ended');
    expect(mamaActor.position.x).toBeCloseTo(seatedPos.x, 3);

    stage.send({ type: 'walkTo', requestId: 'walk_from_seat', actorId: 'mama', to: { x: 100, y: 270 } });
    expect(mamaActor.position.y).toBeCloseTo(0, 2);
    expect(leftUpLeg.quaternion.angleTo(idleQuat)).toBeLessThan(0.1);
    stage.dispose();
  });

  it('transitions directly from Seat A (living_sofa) to Seat B (living_chair) without snapping to floor', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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

    const ledger = createTownActionLedger();
    stage.subscribeActions((ev) => {
      expect(ledger.admit(ev).admitted).toBe(true);
    });
    await stage.initialize();
    await flushMicrotasks();

    const internals = stage as unknown as {
      readonly actors: ReadonlyMap<string, { readonly position: { x: number; y: number; z: number } }>;
    };

    let ms = 1000;
    const stepBy = (dtMs: number, steps = 1): void => {
      for (let i = 0; i < steps; i += 1) {
        ms += dtMs;
        stage.stepFrameForTest(ms);
      }
    };

    // Sit on sofa (x = -1.3, z = -2.18)
    const seatA = makeActionRequest({
      actionId: 'seat_sofa',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'ta_fh_living_sofa' },
    });
    expect(ledger.open(seatA)).toBe('opened');
    stage.startAction(seatA);
    stepBy(80, 12);
    expect(ledger.status('seat_sofa')).toBe('holding');
    const player = internals.actors.get('player');
    if (!player) throw new Error('Expected player');
    expect(player.position.x).toBeCloseTo(-1.3, 2);
    expect(player.position.z).toBeCloseTo(-2.18, 2);

    // Switch directly to living_chair (x = 1.5, z = -1.4)
    const seatB = makeActionRequest({
      actionId: 'seat_chair',
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'living_chair' },
    });
    expect(ledger.open(seatB)).toBe('opened');
    stage.startAction(seatB);
    // At t = 0 right after superseding seat_sofa, player starts at Seat A (NOT snapshot floor spot!)
    expect(player.position.x).toBeCloseTo(-1.3, 2);
    expect(player.position.z).toBeCloseTo(-2.18, 2);

    stepBy(80, 12);
    expect(ledger.status('seat_chair')).toBe('holding');
    expect(player.position.x).toBeCloseTo(1.5, 2);
    expect(player.position.z).toBeCloseTo(-1.4, 2);
    stage.dispose();
  });

  it('preloads configured standalone actionAssetIds GLBs during scene load and plays animated without clipMissing', async () => {
    const descriptors = makeHouseDescriptors();
    const rigGltf = makeRichRigGltf();
    const drinkClip = new THREE.AnimationClip('drinkWater', 0.6, [
      new THREE.QuaternionKeyframeTrack('RightArm.quaternion', [0, 0.3, 0.6], [0, 0, 0, 1, 0.3, 0, 0, 0.95, 0, 0, 0, 1]),
    ]);
    const actionGltf: GLTF = {
      scene: new THREE.Group(),
      scenes: [],
      animations: [drinkClip],
      cameras: [],
      asset: { version: '2.0' },
      userData: {},
    } as unknown as GLTF;
    const requestedUrls: string[] = [];
    const mock = createMockRendererHandle();

    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
        viewport: DEFAULT_VIEWPORT,
        quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
        assets: (id) => `/${id}.glb`,
      },
      {
        texturesBaseUrl: null,
        sceneResolver: (id) => descriptors.get(id) ?? null,
        loadGltf: (url) => {
          requestedUrls.push(url);
          if (url === '/anim_sip_standalone.glb') return Promise.resolve(actionGltf);
          return Promise.resolve(rigGltf);
        },
        createRenderer: mock.createRenderer,
        requireAuthoredActionClips: true,
        actionAssetIds: {
          drinkWater: 'anim_sip_standalone',
        },
      },
    );

    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => events.push(ev));
    await stage.initialize();
    await flushMicrotasks();

    expect(requestedUrls).toContain('/anim_sip_standalone.glb');

    stage.startAction(
      makeActionRequest({
        actionId: 'preloaded_sip',
        action: 'drinkWater',
      }),
    );
    expect(events[0]).toEqual({
      type: 'accepted',
      actionId: 'preloaded_sip',
      presentation: 'animated',
      degraded: [],
    });
    expect(stage.getActionStateForTest('preloaded_sip')?.usedClip).toBe(true);
    stage.dispose();
  });

  it('positions a released built scene prop at destinationPos', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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

    const internals = stage as unknown as {
      readonly builtScene: {
        readonly propsById: ReadonlyMap<
          string,
          { readonly group: THREE.Group; readonly spec: { readonly position: { x: number; y: number; z: number } } }
        >;
      } | null;
    };
    const bananaProp = internals.builtScene?.propsById.get('kitchen_banana');
    if (!bananaProp) throw new Error('Expected kitchen_banana built prop');

    // Grab built prop kitchen_guineo
    stage.startAction(
      makeActionRequest({
        actionId: 'grab_banana',
        action: 'pickup',
        target: { kind: 'item', id: 'kitchen_guineo' },
        contacts: [{ id: 'c_grab', effect: 'grab', prop: { kind: 'item', id: 'kitchen_guineo' } }],
      }),
    );
    let ms = 1000;
    for (let i = 0; i < 15; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(stage.getHeldPropOwner('kitchen_guineo')).toEqual({ kind: 'actor', id: 'player' });

    // Release onto living_table (contactPos: { x: -1.3, y: 0.46, z: -0.95 })
    stage.startAction(
      makeActionRequest({
        actionId: 'place_banana',
        action: 'pickup',
        target: { kind: 'item', id: 'living_table' },
        vessel: { kind: 'item', id: 'kitchen_guineo' },
        contacts: [{ id: 'c_rel', effect: 'release', prop: { kind: 'item', id: 'kitchen_guineo' } }],
      }),
    );
    for (let i = 0; i < 15; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }

    expect(stage.getHeldPropOwner('kitchen_guineo')).toBeNull();
    expect(bananaProp.group.visible).toBe(true);
    expect(bananaProp.spec.position.x + bananaProp.group.position.x).toBeCloseTo(-1.3, 2);
    expect(bananaProp.spec.position.y + bananaProp.group.position.y).toBeCloseTo(0.46, 2);
    expect(bananaProp.spec.position.z + bananaProp.group.position.z).toBeCloseTo(-0.95, 2);
    stage.dispose();
  });

  it('clears held prop ownership and restores world visibility when owning actor leaves snapshot', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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

    // Finished handOff to mama
    stage.startAction(
      makeActionRequest({
        actionId: 'hand_to_mama',
        action: 'handOff',
        partner: { kind: 'actor', id: 'mama' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'c_give', effect: 'handOff', prop: { kind: 'item', id: 'living_empty_glass' } }],
      }),
    );
    let ms = 1000;
    for (let i = 0; i < 16; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'mama' });

    // Remove mama from snapshot
    stage.apply(
      makeHouseSnapshot({
        actors: makeHouseSnapshot().actors.filter((a) => a.id !== 'mama'),
      }),
    );

    expect(stage.getHeldPropOwner('living_empty_glass')).toBeNull();
    expect(countVisibleGlassInstances(stage)).toBe(1);
    const internals = stage as unknown as {
      readonly dynamicItems: ReadonlyMap<string, { readonly group: THREE.Group }>;
    };
    expect(internals.dynamicItems.get('living_empty_glass')?.group.visible).toBe(true);
    stage.dispose();
  });

  it('rejects unknown animal actor before unknown item target, ignores hidden target-only items, and restores held props on contextLost', async () => {
    const descriptors = makeHouseDescriptors();
    const mock = createMockRendererHandle();
    const stage = new ThreeTownStage(
      document.createElement('div'),
      {
        initial: makeHouseSnapshot(),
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

    const ledger = createTownActionLedger();
    const events: TownActionEvent[] = [];
    stage.subscribeActions((ev) => {
      events.push(ev);
      expect(ledger.admit(ev).admitted).toBe(true);
    });
    await stage.initialize();
    await flushMicrotasks();

    // Unknown animal actor + unknown item target must reject with unknownActor
    const unknownAnimalAndTarget = makeActionRequest({
      actionId: 'bad_animal_and_target',
      actor: { kind: 'animal', id: 'missing_coqui' },
      target: { kind: 'item', id: 'missing_item' },
    });
    expect(ledger.open(unknownAnimalAndTarget)).toBe('opened');
    stage.startAction(unknownAnimalAndTarget);
    expect(events.at(-1)).toEqual({
      type: 'rejected',
      actionId: 'bad_animal_and_target',
      reason: 'unknownActor',
    });

    // Hidden target-only item does NOT interrupt an active action
    const targetOnlyReq = makeActionRequest({
      actionId: 'target_only_hidden_ok',
      action: 'waterPlant',
      target: { kind: 'item', id: 'plant_big_planter' },
      contacts: [{ id: 'c_pour', effect: 'touch', prop: null }],
    });
    expect(ledger.open(targetOnlyReq)).toBe('opened');
    stage.startAction(targetOnlyReq);
    stage.apply(
      makeHouseSnapshot({
        items: makeHouseSnapshot().items.map((it) =>
          it.id === 'plant_big_planter' ? { ...it, state: 'hidden' } : it,
        ),
      }),
    );
    expect(ledger.status('target_only_hidden_ok')).toBe('running');
    let ms = 1000;
    for (let i = 0; i < 20; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(ledger.status('target_only_hidden_ok')).toBe('ended');
    expect(events.at(-1)).toEqual({
      type: 'ended',
      actionId: 'target_only_hidden_ok',
      outcome: 'finished',
      reason: null,
    });

    // contextLost restores held world prop visibility
    stage.apply(makeHouseSnapshot());
    const grabGlass = makeActionRequest({
      actionId: 'grab_before_ctx_lost',
      action: 'pickup',
      target: { kind: 'item', id: 'living_empty_glass' },
      contacts: [{ id: 'c_grab', effect: 'grab', prop: { kind: 'item', id: 'living_empty_glass' } }],
    });
    expect(ledger.open(grabGlass)).toBe('opened');
    stage.startAction(grabGlass);
    for (let i = 0; i < 15; i += 1) {
      ms += 80;
      stage.stepFrameForTest(ms);
    }
    expect(stage.getHeldPropOwner('living_empty_glass')).toEqual({ kind: 'actor', id: 'player' });

    const internals = stage as unknown as {
      readonly canvas: HTMLCanvasElement | null;
      readonly dynamicItems: ReadonlyMap<string, { readonly group: THREE.Group; readonly hitProxy: THREE.Mesh }>;
    };
    internals.canvas?.dispatchEvent(new Event('webglcontextlost', { cancelable: true }));
    expect(stage.getHeldPropOwner('living_empty_glass')).toBeNull();
    expect(internals.dynamicItems.get('living_empty_glass')?.group.visible).toBe(true);
    expect(internals.dynamicItems.get('living_empty_glass')?.hitProxy.userData['hitDisabled']).toBe(false);
    internals.canvas?.dispatchEvent(new Event('webglcontextrestored'));
    stage.dispose();
  });
});

describe.each([0.95, 1.4])('seated contact on a rig scaled by %f', (heightScale) => {
  it.each(['living_sofa', 'living_papa_sofa_seat', 'living_chair_seat'])('fits the authored %s', async (id) => {
    const room = buildFamilyHouseLivingScene();
    const anchor = room.interactionAnchors?.[id];
    if (!anchor) throw new Error(id);
    const stage = new ThreeTownStage(document.createElement('div'), {
      initial: makeTestSnapshot({
        sceneId: room.id, roomId: room.id, reducedMotion: true, items: [], doorways: [],
        actors: [{
          kind: 'player', id: 'player', heading: 0, animation: 'idle', position: { x: 110, y: 240 },
          appearance: { ...DEFAULT_APPEARANCE, hairId: 'none' },
        }],
      }),
      viewport: DEFAULT_VIEWPORT, assets: (key) => key,
      quality: { maxPixelRatio: 1, shadows: false, floatEnvironmentMaps: false },
    }, {
      sceneResolver: () => room, createRenderer: createMockRendererHandle().createRenderer,
      loadGltf: (key) => key === DEFAULT_APPEARANCE.bodyId
        ? Promise.resolve(makeRichRigGltf({ heightScale })) : Promise.reject(new Error(key)),
    });
    try {
      await stage.initialize();
      await flushMicrotasks();
      const actor = (stage as unknown as { actors: Map<string, ActorState> }).actors.get('player');
      if (!actor?.rig.hipsBone || actor.rig.isFallback) throw new Error('No walking model');
      stage.startAction(makeActionRequest({
        action: 'sit', mode: 'sustained', roomId: room.id, target: { kind: 'spot', id },
      }));
      const hip = actor.rig.hipsBone.getWorldPosition(new THREE.Vector3());
      expect(actor.rig.root.position.y).toBeGreaterThanOrEqual(0);
      expect(hip.x).toBeCloseTo(anchor.contact.x);
      if (id === 'living_chair_seat') {
        expect(hip.z).toBeCloseTo(anchor.contact.z);
        expect(hip.y - anchor.contact.y).toBeGreaterThan(0.08);
        expect(hip.y - anchor.contact.y).toBeLessThan(0.22);
      } else {
        expect(hip.y).toBeGreaterThan(0.64);
        expect(hip.y).toBeLessThan(0.8);
        expect(hip.z).toBeLessThan(-1.64);
        for (const bone of ['LeftLeg', 'RightLeg', 'LeftFoot', 'RightFoot']) {
          const joint = actor.rig.root.getObjectByName(bone)?.getWorldPosition(new THREE.Vector3());
          expect(joint?.z).toBeGreaterThan(-1.64);
        }
      }
    } finally {
      stage.dispose();
    }
  });
});
