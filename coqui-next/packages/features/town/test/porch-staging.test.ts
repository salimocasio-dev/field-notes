// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY, type TownStageSnapshot } from '@coqui/contracts';
import {
  AVATAR_RADIUS,
  createTownStageFactory,
  getTownScene,
  pointBlocked,
  type ThreeTownStageController,
  type ThreeTownStageRendererFactory,
  layoutPointToWorldUnclamped as unclampedWorld,
  resolveTargetApproach,
  sceneStandSpotAt,
  worldPointToLayout,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  familyHouseStandPoint,
  FRONT_PORCH_STAND_SPOT_KEYS,
  FRONT_WINDOW_SPOT_KEY,
} from '../src/family-house-targets.ts';
import { buildTownStageSnapshot, PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import { createTownTestEnv, loadActiveSpanishTownPack } from './fixtures.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1890: where Mamá and Abuela stand on the porch, and where the learner stands to hand
 * them a drink. The four porch columns are between the street camera and the porch, and the
 * camera follows the learner from side to side. A drink handed over with one person each side of
 * a column passes behind it: that is what happened from Mamá's old table place and from Abuela's
 * old place by the door. Here each place and each hand-over is looked at on the real scene and
 * through the real stage camera, on a phone and on a desktop.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;

/** Where the learner stands (scene metres) to reach whoever is at `at`, from the stage's stand spots. */
function familyHouseStandApproach(
  roomId: string,
  at: { readonly x: number; readonly z: number },
): { readonly x: number; readonly z: number } | null {
  const scene = getTownScene(roomId);
  if (scene === null) return null;
  const spot = sceneStandSpotAt(scene, worldPointToLayout(scene.floorSpace, at));
  return spot?.reach == null ? null : unclampedWorld(scene.floorSpace, spot.reach);
}
const PORCH_FLOOR_Y = 0.16;
const COLUMN_XS = [-3.44, -0.92, 0.92, 3.44] as const;
const COLUMN_Z = 0.04;
/** The porch railing between the columns (none across the middle bay, where the steps are). */
const RAILING = { minZ: -0.1, maxZ: 0.26, innerX: 0.92 } as const;
/** The floor the front door sweeps as it opens into the house. */
const DOOR_SWING = { minX: -0.66, maxX: 0.66, minZ: -2.0, maxZ: -1.0 } as const;

const VIEWPORTS = [
  { width: 393, height: 852 },
  { width: 1280, height: 800 },
] as const;

/** The column shafts and plinths as the stage builds them (`family-house/front.ts`). */
const COLUMN_BOXES: readonly THREE.Box3[] = COLUMN_XS.flatMap((x) => [
  new THREE.Box3(
    new THREE.Vector3(x - 0.09, PORCH_FLOOR_Y, COLUMN_Z - 0.09),
    new THREE.Vector3(x + 0.09, 3.3, COLUMN_Z + 0.09),
  ),
  new THREE.Box3(
    new THREE.Vector3(x - 0.14, PORCH_FLOOR_Y, COLUMN_Z - 0.14),
    new THREE.Vector3(x + 0.14, PORCH_FLOOR_Y + 0.24, COLUMN_Z + 0.14),
  ),
]);

interface FloorPoint {
  readonly x: number;
  readonly z: number;
}

const renderNothing: ThreeTownStageRendererFactory = (canvas) => ({
  domElement: canvas,
  shadowMap: { enabled: false },
  toneMapping: THREE.NoToneMapping,
  toneMappingExposure: 1,
  info: { render: { calls: 0, triangles: 0 }, memory: { geometries: 0, textures: 0 } },
  setPixelRatio() {},
  getPixelRatio: () => 1,
  setSize() {},
  getContext: () => ({ isContextLost: () => false }),
  render() {},
  dispose() {},
});

function porch() {
  const scene = getTownScene(FRONT);
  if (scene === null) throw new Error('no scene');
  return scene;
}

function standWorld(key: string): FloorPoint {
  const layout = familyHouseStandPoint(FRONT, key);
  if (layout === null) throw new Error(`${key} has no standing place`);
  return unclampedWorld(porch().floorSpace, layout);
}

/** The bay of the porch a point is in: 0 the window's, 1 the middle one, 2 the table's. */
function bayOf(point: FloorPoint): number {
  return COLUMN_XS.filter((x) => x < point.x).length - 1;
}

/** Where the real stage camera is with the learner standing at `learner`. */
async function cameraFor(
  base: TownStageSnapshot,
  learner: FloorPoint,
  viewport: (typeof VIEWPORTS)[number],
): Promise<THREE.Vector3> {
  const snapshot: TownStageSnapshot = {
    ...base,
    reducedMotion: true,
    actors: base.actors.map((actor) =>
      actor.id === PLAYER_ACTOR_ID
        ? { ...actor, position: worldPointToLayout(porch().floorSpace, learner) }
        : actor,
    ),
  };
  const stage = (await createTownStageFactory({
    createRenderer: renderNothing,
    sceneResolver: (id) => getTownScene(id),
  }).create(document.createElement('div'), {
    initial: snapshot,
    viewport: { ...viewport, devicePixelRatio: 1 },
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => id,
  })) as ThreeTownStageController;
  await new Promise((done) => setTimeout(done, 30));
  const at = stage.getCameraState().position;
  stage.dispose();
  return new THREE.Vector3(at.x, at.y, at.z);
}

function behindAColumn(camera: THREE.Vector3, point: THREE.Vector3): boolean {
  const reach = camera.distanceTo(point);
  const ray = new THREE.Ray(camera, point.clone().sub(camera).normalize());
  return COLUMN_BOXES.some((box) => {
    const hit = ray.intersectBox(box, new THREE.Vector3());
    return hit !== null && hit.distanceTo(camera) < reach;
  });
}

/** How many of nine points on a standing person (three heights, middle and shoulders) are hidden. */
function personBehindAColumn(camera: THREE.Vector3, person: FloorPoint): number {
  let hidden = 0;
  for (const height of [0.45, 0.9, 1.35]) {
    for (const side of [-0.17, 0, 0.17]) {
      if (behindAColumn(camera, new THREE.Vector3(person.x + side, PORCH_FLOOR_Y + height, person.z))) {
        hidden += 1;
      }
    }
  }
  return hidden;
}

/** How many points of the way a glass takes from one person's hand to the other's are hidden. */
function handOverBehindAColumn(camera: THREE.Vector3, from: FloorPoint, to: FloorPoint): number {
  let hidden = 0;
  for (const along of [0.2, 0.35, 0.5, 0.65, 0.8]) {
    for (const height of [0.8, 1.0, 1.2]) {
      const point = new THREE.Vector3(
        from.x + (to.x - from.x) * along,
        PORCH_FLOOR_Y + height,
        from.z + (to.z - from.z) * along,
      );
      if (behindAColumn(camera, point)) hidden += 1;
    }
  }
  return hidden;
}

async function porchSnapshot(
  step: FamilyHouseStep,
  fields: Readonly<Record<string, unknown>>,
): Promise<TownStageSnapshot> {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
  return buildTownStageSnapshot({
    pack,
    state: env.townEngine.state,
    worldFlags: env.townEngine.exportSave().worldFlags,
    playerAt: null,
    reducedMotion: true,
    familyHouse: env.townEngine.familyHouse,
  });
}

describe('Each porch place is on free floor, clear of what stands on the porch', () => {
  const onThePorch = FRONT_PORCH_STAND_SPOT_KEYS.filter((key) => key !== FRONT_WINDOW_SPOT_KEY);

  it('has the five places the story uses', () => {
    expect([...FRONT_PORCH_STAND_SPOT_KEYS].sort()).toEqual([
      'abuela_door_a2',
      'abuela_window_a1',
      'mama_door_m1',
      'mama_table_m2',
      'mama_window_mw',
    ]);
  });

  for (const key of onThePorch) {
    it(`${key}: off the columns, the railing, the door's swing and the learner's own places`, () => {
      const scene = porch();
      const at = standWorld(key);
      expect(pointBlocked(at.x, at.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS)).toBe(false);
      // A body's width clear of every column, and not straight behind one from the street.
      for (const x of COLUMN_XS) {
        expect(Math.hypot(at.x - x, at.z - COLUMN_Z), `${key} and the column at ${String(x)}`).toBeGreaterThan(
          0.4,
        );
        expect(Math.abs(at.x - x), `${key} behind the column at ${String(x)}`).toBeGreaterThan(0.4);
      }
      // Behind the railing by a body's width (the middle bay has none: the steps are there).
      if (Math.abs(at.x) > RAILING.innerX) {
        expect(at.z).toBeLessThanOrEqual(RAILING.minZ - AVATAR_RADIUS);
      }
      expect(at.z).toBeLessThan(RAILING.minZ);
      // Out of the door's swing.
      const inSwingX = at.x > DOOR_SWING.minX - AVATAR_RADIUS && at.x < DOOR_SWING.maxX + AVATAR_RADIUS;
      const inSwingZ = at.z > DOOR_SWING.minZ - AVATAR_RADIUS && at.z < DOOR_SWING.maxZ + AVATAR_RADIUS;
      expect(inSwingX && inSwingZ, `${key} in the door's swing`).toBe(false);
      // Not where the learner is sent for a door or a thing of the porch.
      const sentTo = [
        ...scene.doorways.map((door) => door.walkTo),
        ...scene.props.flatMap((prop) => (prop.walkTo !== null ? [prop.walkTo] : [])),
      ];
      for (const point of sentTo) {
        expect(Math.hypot(point.x - at.x, point.z - at.z)).toBeGreaterThanOrEqual(0.6);
      }
    });
  }

  it('the places are the ones the issue asks for, or measured ones where those do not hold', () => {
    const near = (key: string, x: number, z: number): void => {
      const at = standWorld(key);
      expect(at.x, `${key} x`).toBeCloseTo(x, 2);
      expect(at.z, `${key} z`).toBeCloseTo(z, 2);
    };
    near('mama_door_m1', 0.48, -0.68);
    near('mama_window_mw', -0.48, -0.68);
    near('abuela_window_a1', -2.11, -2.3);
    // Measured on the porch as it is now built: see the test above and the hand-over tests below.
    near('mama_table_m2', 2.97, -0.52);
    near('abuela_door_a2', -1.72, -0.38);
  });

  it('a place with a hand-over point has it beside the person, in the same bay, on free floor', () => {
    const scene = porch();
    for (const key of ['abuela_door_a2', 'mama_table_m2']) {
      const person = standWorld(key);
      const from = familyHouseStandApproach(FRONT, person);
      if (from === null) throw new Error(`${key} has no hand-over point`);
      expect(pointBlocked(from.x, from.z, scene.walkBounds, scene.obstacles), `${key} from`).toBe(false);
      expect(bayOf(from), `${key}: learner and person in one bay`).toBe(bayOf(person));
      const gap = Math.hypot(from.x - person.x, from.z - person.z);
      // An arm's reach apart, never inside one another, and no nearer than a stage that makes
      // room between two people at a hand-over leaves them be (two bodies and 0.1 m): nearer, it
      // would move the learner off this point.
      expect(gap).toBeGreaterThanOrEqual(2 * AVATAR_RADIUS + 0.1);
      expect(gap).toBeLessThanOrEqual(0.75);
      // Beside one another as the street sees them, more than a body's width apart and more
      // beside than behind: neither stands in front of the other.
      expect(Math.abs(from.x - person.x)).toBeGreaterThan(0.4);
      expect(Math.abs(from.x - person.x)).toBeGreaterThan(Math.abs(from.z - person.z));
      // The learner comes from the table side and stops on the near side of the person.
      expect(Math.abs(from.x - 1.78)).toBeLessThan(Math.abs(person.x - 1.78));
    }
    // The other places are reached the plain way: a step short, from where the learner is.
    expect(familyHouseStandApproach(FRONT, standWorld('mama_door_m1'))).toBeNull();
    expect(familyHouseStandApproach(FRONT, standWorld('mama_window_mw'))).toBeNull();
    expect(familyHouseStandApproach(FAMILY_HOUSE_ROOMS.living, standWorld('abuela_door_a2'))).toBeNull();
    expect(familyHouseStandApproach(FRONT, { x: 0, z: 1 })).toBeNull();
  });
});

/** Each step that hands a drink to someone on the porch, and where the learner comes from. */
const HAND_OVERS = [
  { step: 'q3GiveAbuela1', to: 'abuela', place: 'abuela_door_a2', comingFrom: { x: 1.78, z: -0.5 } },
  { step: 'q3GiveAbuela2', to: 'abuela', place: 'abuela_door_a2', comingFrom: { x: 1.78, z: -0.5 } },
  { step: 'q4GiveAbuela', to: 'abuela', place: 'abuela_door_a2', comingFrom: { x: 1.56, z: -0.5 } },
  { step: 'q4GiveMamaJuice', to: 'mama', place: 'mama_table_m2', comingFrom: { x: 1.56, z: -0.5 } },
  { step: 'q4GiveMamaWater', to: 'mama', place: 'mama_table_m2', comingFrom: { x: 1.78, z: -0.5 } },
] as const satisfies readonly {
  readonly step: FamilyHouseStep;
  readonly to: string;
  readonly place: string;
  readonly comingFrom: FloorPoint;
}[];

describe('A drink is handed over in the open, never behind a column', () => {
  for (const handOver of HAND_OVERS) {
    it(`${handOver.step}: the learner, ${handOver.to} and the glass between them are in view`, async () => {
      const scene = porch();
      const base = await porchSnapshot(handOver.step, { abuelaAt: 'porch' });
      // The room has the person on the place this test names.
      const view = base.actors.find((actor) => actor.id === handOver.to);
      if (view === undefined) throw new Error(`${handOver.to} is not on the porch`);
      const person = unclampedWorld(scene.floorSpace, view.position);
      const authored = standWorld(handOver.place);
      expect(Math.hypot(person.x - authored.x, person.z - authored.z)).toBeLessThan(0.02);

      // Where the room walks the learner to for a tap on them, coming from the table.
      const approach = resolveTargetApproach(
        scene,
        base,
        { kind: 'actor', id: handOver.to },
        worldPointToLayout(scene.floorSpace, handOver.comingFrom),
      );
      if (approach === null) throw new Error('the room knows no way to them');
      const learner = unclampedWorld(scene.floorSpace, approach.point);
      const from = familyHouseStandApproach(FRONT, person);
      expect(from).not.toBeNull();
      expect(Math.hypot(learner.x - (from?.x ?? 0), learner.z - (from?.z ?? 0))).toBeLessThan(0.02);
      // They face the person they hand it to.
      const face = unclampedWorld(scene.floorSpace, approach.face);
      expect(Math.hypot(face.x - person.x, face.z - person.z)).toBeLessThan(0.02);

      for (const viewport of VIEWPORTS) {
        const label = `${String(viewport.width)}x${String(viewport.height)}`;
        const camera = await cameraFor(base, learner, viewport);
        expect(personBehindAColumn(camera, learner), `${label}: the learner`).toBe(0);
        expect(personBehindAColumn(camera, person), `${label}: ${handOver.to}`).toBe(0);
        expect(handOverBehindAColumn(camera, learner, person), `${label}: the glass`).toBe(0);
        // And on the way there, from where they picked the drink up, the person is in view.
        const onTheWay = await cameraFor(base, handOver.comingFrom, viewport);
        expect(personBehindAColumn(onTheWay, person), `${label}: ${handOver.to} from the table`).toBe(0);
      }
    }, 60_000);
  }

  it('from the places they stood before, the glass passed behind a column', async () => {
    const base = await porchSnapshot('q4GiveMamaWater', { abuelaAt: 'porch' });
    // Mamá's old table place, with the learner a step short of her on the way from the table.
    const oldMama = { x: 0.48, z: -0.4 };
    const oldLearner = { x: 1.33, z: -0.41 };
    // Abuela's old place by the door, the same way.
    const oldAbuela = { x: -1.45, z: -0.95 };
    const oldLearnerForAbuela = { x: -0.61, z: -0.83 };
    let hidden = 0;
    let hiddenForAbuela = 0;
    for (const viewport of VIEWPORTS) {
      hidden += handOverBehindAColumn(await cameraFor(base, oldLearner, viewport), oldLearner, oldMama);
      const camera = await cameraFor(base, oldLearnerForAbuela, viewport);
      hiddenForAbuela +=
        handOverBehindAColumn(camera, oldLearnerForAbuela, oldAbuela) +
        personBehindAColumn(camera, oldLearnerForAbuela);
    }
    expect(hidden).toBeGreaterThan(0);
    expect(hiddenForAbuela).toBeGreaterThan(0);
  }, 60_000);
});
