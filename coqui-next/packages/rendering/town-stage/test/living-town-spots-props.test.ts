// @vitest-environment jsdom
import {
  validateSpotResourceCatalog,
  type TownActionEvent,
} from '@coqui/contracts';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  ACTIVE_TOWN_SCENE_IDS,
  AMBIENT_VERBS,
  getTownScene,
  sceneSmartSpot,
  sceneSmartSpotCatalog,
  sceneSmartSpotIds,
  TOWN_SCENES,
  validateSceneSpatialLayout,
  worldPointToLayout,
  type StageSceneDescriptor,
  type TownSceneDescriptor,
} from '../src/index.ts';
import { activeNavObstacles, navObstacleSignature } from '../src/nav-obstacles.ts';
import { DEFAULT_APPEARANCE, makeTestSceneDescriptor, makeTestSnapshot } from './helpers.ts';
import { makeLivingHarness, type LivingHarness } from './living-town-harness.ts';
import { makeActionRequest, makeRichRigGltf } from './town-action-fixtures.ts';

const PILOT: Readonly<Record<string, readonly string[]>> = {
  family_house_front: ['porch_plant_tend', 'porch_converse'],
  family_house_living: ['living_radio_listen', 'living_sofa_converse'],
  family_house_kitchen: ['kitchen_stove_cook', 'kitchen_counter_wipe'],
  colmado_interior: ['colmado_shelf_browse', 'colmado_counter_converse'],
  plaza_square: ['plaza_cart_tend', 'plaza_planter_tend', 'plaza_bench_converse'],
};

function scene(id: string): TownSceneDescriptor {
  const found = getTownScene(id);
  if (!found) throw new Error(`no scene ${id}`);
  return found;
}

describe('Smart Spots (LT06)', () => {
  it('every registered room still validates spatially', () => {
    for (const id of ACTIVE_TOWN_SCENE_IDS) {
      const result = validateSceneSpatialLayout(scene(id));
      expect(result.issues.map((i) => `${i.code} ${i.targetId ?? ''}`), id).toEqual([]);
    }
  });

  it('publishes the pilot spots as a coordinate-free catalog that the contract accepts', () => {
    const verbs = new Set<string>();
    for (const [roomId, ids] of Object.entries(PILOT)) {
      const room = scene(roomId);
      expect(sceneSmartSpotIds(room)).toEqual(expect.arrayContaining([...ids]));
      const catalog = sceneSmartSpotCatalog(room);
      expect(validateSpotResourceCatalog(catalog)).toEqual([]);
      expect(catalog.roomId).toBe(room.id);
      expect(JSON.stringify(catalog)).not.toMatch(/position|layoutPoint|facing|"x"|"z"/);
      for (const resource of catalog.resources) for (const v of resource.verbs) verbs.add(v);
      for (const id of ids) {
        const view = sceneSmartSpot(room, id);
        expect(view, id).not.toBeNull();
      }
    }
    expect([...verbs].sort()).toEqual([...AMBIENT_VERBS].sort());
    expect(AMBIENT_VERBS).toHaveLength(7);
  });

  it('rejects a room whose smart spot stands inside a static obstacle', () => {
    const room = scene('family_house_kitchen');
    const first = Object.values(room.smartSpots ?? {})[0];
    const obstacle = room.obstacles.find((o) => o.dynamicActorId === undefined);
    if (!first || !obstacle) throw new Error('fixture');
    const broken: TownSceneDescriptor = {
      ...room,
      smartSpots: {
        ...room.smartSpots,
        [first.id]: {
          ...first,
          position: { x: (obstacle.minX + obstacle.maxX) / 2, y: first.position.y, z: (obstacle.minZ + obstacle.maxZ) / 2 },
        },
      },
    };
    const codes = validateSceneSpatialLayout(broken).issues.map((i) => i.code);
    expect(codes).toContain('E_SMART_SPOT_BLOCKED');
  });

  const VERB_CASES: readonly (readonly [string, string, string])[] = [
    ['family_house_kitchen', 'kitchen_stove_cook', 'cook'],
    ['family_house_kitchen', 'kitchen_counter_wipe', 'wipeCounter'],
    ['family_house_living', 'living_radio_listen', 'listenRadio'],
    ['family_house_living', 'living_sofa_converse', 'converse'],
    ['colmado_interior', 'colmado_shelf_browse', 'browseShelf'],
    ['plaza_square', 'plaza_cart_tend', 'tendCart'],
    ['plaza_square', 'plaza_planter_tend', 'tendPlant'],
  ];

  async function harnessAt(roomId: string, spotId: string, rigged = false): Promise<LivingHarness> {
    const room = scene(roomId);
    const spot = sceneSmartSpot(room, spotId);
    if (!spot) throw new Error(`no spot ${spotId}`);
    return makeLivingHarness({
      snapshot: {
        sceneId: roomId,
        roomId,
        buildingId: room.buildingId,
        actors: [
          {
            id: 'player',
            kind: 'player',
            position: worldPointToLayout(room.floorSpace, room.spawn),
            heading: 0,
            animation: 'idle',
            appearance: DEFAULT_APPEARANCE,
          },
        ],
        items: [],
        doorways: [],
      },
      descriptor: (id) => getTownScene(id),
      ...(rigged
        ? { config: { loadGltf: () => Promise.resolve(makeRichRigGltf({ heightScale: 1.4 })) } }
        : {}),
    });
  }

  it('moves the real arm chain of a rigged actor for cook and wipeCounter', async () => {
    for (const [roomId, spotId, verb] of VERB_CASES.slice(0, 2)) {
      const h = await harnessAt(roomId, spotId, true);
      await new Promise((r) => setTimeout(r, 0));
      h.step(16, 5);
      const events: TownActionEvent[] = [];
      h.stage.subscribeActions((e) => { events.push(e); });
      h.stage.startAction(
        makeActionRequest({
          actionId: 'rig',
          action: verb,
          mode: 'sustained',
          roomId,
          actor: { kind: 'actor', id: 'player' },
          target: { kind: 'spot', id: spotId },
        }),
      );
      h.step(80, 15);
      const bone = (h.internals.actors.get('player')?.rig as unknown as { rightHandBone: THREE.Bone | null }).rightHandBone;
      expect(bone, verb).not.toBeNull();
      const seen = new Set<string>();
      const wp = new THREE.Vector3();
      for (let i = 0; i < 30; i += 1) {
        h.step(80);
        bone?.getWorldPosition(wp);
        seen.add(`${wp.x.toFixed(3)},${wp.y.toFixed(3)},${wp.z.toFixed(3)}`);
      }
      expect(seen.size, verb).toBeGreaterThan(3);
      expect(events.some((e) => e.type === 'holding')).toBe(true);
      h.stage.dispose();
    }
  });

  for (const [roomId, spotId, verb] of VERB_CASES) {
    it(`${verb}: walks to ${spotId} by symbol, runs oneShot to finished and loops while sustained`, async () => {
      const h = await harnessAt(roomId, spotId);
      const events: TownActionEvent[] = [];
      h.stage.subscribeActions((e) => { events.push(e); });
      h.step(16, 5);
      h.stage.send({ type: 'walkTo', requestId: 'w1', actorId: 'player', to: { x: 0, y: 0 }, spotId });
      let n = 0;
      while (h.repliesFor('w1').length === 0 && n < 3000) { h.step(16); n += 1; }
      expect(h.repliesFor('w1')).toEqual([{ type: 'completed', requestId: 'w1' }]);

      const req = (actionId: string, mode: 'oneShot' | 'sustained') =>
        makeActionRequest({
          actionId,
          action: verb,
          mode,
          roomId,
          actor: { kind: 'actor', id: 'player' },
          target: { kind: 'spot', id: spotId },
        });
      h.stage.startAction(req('one', 'oneShot'));
      h.step(80, 60);
      expect(events.some((e) => e.type === 'ended' && e.actionId === 'one' && e.outcome === 'finished')).toBe(true);

      h.stage.startAction(req('hold', 'sustained'));
      h.step(80, 20);
      expect(events.some((e) => e.type === 'holding' && e.actionId === 'hold')).toBe(true);
      const rig = h.internals.actors.get('player')?.rig as unknown as {
        readonly rightHandBone: THREE.Bone | null;
        readonly headBone: THREE.Bone | null;
        readonly fallbackLimbs?: { readonly rightArmPivot: THREE.Object3D; readonly torso: THREE.Object3D };
      };
      const samples = new Set<string>();
      const wp = new THREE.Vector3();
      const wq = new THREE.Quaternion();
      for (let i = 0; i < 40; i += 1) {
        h.step(80);
        const hand = rig.rightHandBone?.getWorldPosition(wp);
        const head = rig.headBone?.getWorldQuaternion(wq);
        const limbs = rig.fallbackLimbs;
        samples.add(
          (limbs ? `${limbs.rightArmPivot.rotation.x.toFixed(4)},${limbs.torso.rotation.x.toFixed(4)}` : '') +
          `|${hand ? `${hand.x.toFixed(3)},${hand.y.toFixed(3)},${hand.z.toFixed(3)}` : 'none'}|` +
          (head ? `${head.x.toFixed(3)},${head.y.toFixed(3)},${head.z.toFixed(3)}` : 'none'),
        );
      }
      expect(samples.size).toBeGreaterThan(3);
      expect(events.some((e) => e.type === 'ended' && e.actionId === 'hold')).toBe(false);
      h.stage.releaseAction('hold');
      h.step(80, 40);
      expect(events.some((e) => e.type === 'ended' && e.actionId === 'hold')).toBe(true);
      h.stage.dispose();
    });
  }
});

describe('Obstacle hygiene (LT06)', () => {
  const BOX = { id: 'mama_box', minX: 1.4, maxX: 2.6, minZ: 0.9, maxZ: 2.1, dynamicActorId: 'mama' } as const;
  function room(id: string): StageSceneDescriptor {
    return makeTestSceneDescriptor(id, {
      obstacles: [{ id: 'obs_center_table', minX: -0.45, maxX: 0.45, minZ: -1.65, maxZ: -0.95 }, BOX],
      npcs: [
        {
          id: 'npc_mama',
          npcId: 'mama',
          bodyModelId: 'body_adult_f',
          hairModelId: null,
          hairTokenId: 'hair_dark_brown',
          position: { x: 2, y: 0, z: 1.5 },
          rotationY: 0,
          walkTo: { x: 2, y: 0, z: 0.6 },
          spotId: 'spot_mama',
          obstacleId: 'mama_box',
          interactive: true,
        },
      ],
      spots: { spot_mama: { id: 'spot_mama', position: { x: 2, y: 0, z: 1.5 }, layoutPoint: { x: 151, y: 318 } } },
    });
  }
  const snapshot = () =>
    makeTestSnapshot({
      sceneId: 'obst_room',
      actors: [
        makeTestSnapshot().actors[0] as never,
        { id: 'mama', kind: 'npc', position: { x: 151, y: 318 }, heading: 0, animation: 'idle', appearance: null, spotId: 'spot_mama' },
      ],
    });

  it('counts a dynamic box only while its npc stands still in it', () => {
    const d = room('obst_room');
    const still = new Map([['mama', { position: { x: 2, z: 1.5 }, activeWalkRequestId: null, walkQueue: [] }]]);
    const walking = new Map([['mama', { position: { x: 2, z: 1.5 }, activeWalkRequestId: 'r', walkQueue: [] }]]);
    const away = new Map([['mama', { position: { x: -2, z: -2 }, activeWalkRequestId: null, walkQueue: [] }]]);
    expect(activeNavObstacles(d, still).map((o) => o.id)).toContain('mama_box');
    expect(activeNavObstacles(d, walking).map((o) => o.id)).not.toContain('mama_box');
    expect(activeNavObstacles(d, away).map((o) => o.id)).not.toContain('mama_box');
    expect(activeNavObstacles(d, new Map()).map((o) => o.id)).not.toContain('mama_box');
    expect(activeNavObstacles(d, still, 'mama').map((o) => o.id)).not.toContain('mama_box');
    expect(navObstacleSignature(d, still)).toBe('mama_box');
    expect(navObstacleSignature(d, away)).toBe('');
  });

  it('removes the box while the npc walks away, restores it when the npc stands, and lets it walk out of its own box', async () => {
    const h = await makeLivingHarness({
      snapshot: snapshot(),
      descriptor: (id) => room(id),
    });
    h.step(16, 5);
    const nav = (): { isPointWalkable(p: { x: number; y: number; z: number }): boolean } =>
      h.internals.navController as never;
    const mama = h.internals.actors.get('mama');
    if (!mama) throw new Error('no mama');
    expect(nav().isPointWalkable({ x: 2, y: 0, z: 1.5 })).toBe(false);
    h.stage.send({ type: 'walkTo', requestId: 'm1', actorId: 'mama', to: { x: 60, y: 236 } });
    let n = 0;
    while (h.repliesFor('m1').length === 0 && n < 3000) { h.step(16); n += 1; }
    expect(h.repliesFor('m1')).toEqual([{ type: 'completed', requestId: 'm1' }]);
    h.step(16, 3);
    expect(nav().isPointWalkable({ x: 2, y: 0, z: 1.5 })).toBe(true);
    h.stage.dispose();
  });

  it('catches an untagged npc box and a tag that no npc anchor claims', () => {
    const tagged = room('obst_room');
    expect(validateSceneSpatialLayout(tagged as unknown as TownSceneDescriptor).issues.filter((i) => i.code === 'E_DYNAMIC_OBSTACLE_UNLINKED')).toEqual([]);
    const untagged = {
      ...tagged,
      obstacles: tagged.obstacles.map((o) => (o.id === 'mama_box' ? { id: o.id, minX: o.minX, maxX: o.maxX, minZ: o.minZ, maxZ: o.maxZ } : o)),
    } as unknown as TownSceneDescriptor;
    expect(validateSceneSpatialLayout(untagged).issues.map((i) => i.code)).toContain('E_DYNAMIC_OBSTACLE_UNLINKED');
    const orphan = {
      ...tagged,
      obstacles: tagged.obstacles.map((o) => (o.id === 'obs_center_table' ? { ...o, dynamicActorId: 'ghost' } : o)),
    } as unknown as TownSceneDescriptor;
    expect(validateSceneSpatialLayout(orphan).issues.map((i) => i.code)).toContain('E_DYNAMIC_OBSTACLE_UNLINKED');
  });

  it('keeps each registered room tag set consistent with its npc anchors', () => {
    for (const s of Object.values(TOWN_SCENES)) {
      for (const npc of s.npcs) {
        const box = s.obstacles.find((o) => o.id === npc.obstacleId);
        if (box) expect(box.dynamicActorId, `${s.id}:${npc.npcId}`).toBe(npc.npcId);
      }
    }
  });
});
