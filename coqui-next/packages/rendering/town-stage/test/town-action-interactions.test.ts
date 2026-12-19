// @vitest-environment jsdom
import { createTownActionLedger, type TownActionEvent } from '@coqui/contracts';
import type { ActorState } from '../src/stage-helpers.ts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import { buildFamilyHouseLivingScene, ThreeTownStage } from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSnapshot,
} from './helpers.ts';

import {
  deepFreeze,
  makeRichRigGltf,
  makeHouseDescriptors,
  makeHouseSnapshot,
  makeActionRequest,
  countVisibleGlassInstances,
} from './town-action-fixtures.ts';

describe('Town action interactions and seated poses', () => {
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
