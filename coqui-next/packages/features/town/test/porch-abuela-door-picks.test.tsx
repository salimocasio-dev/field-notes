// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownEngine,
  type TownStageSnapshot,
  type TownStageTarget,
} from '@coqui/contracts';
import type { FakeTownStage } from '@coqui/testing';
import {
  AVATAR_RADIUS,
  getTownScene,
  layoutPointToWorld,
  pointBlocked,
  worldPointToLayout,
} from '@coqui/town-scenes';
import {
  createTownStageFactory,
  type ThreeTownStageController,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  familyHouseStandPoint,
  guideActorItemId,
  guideActorNpcId,
} from '../src/family-house-targets.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import { PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

/**
 * Issue #1854, Quest 6. Abuela is out on the porch holding the water, and the step moves on only
 * for a tap on HER. She used to stand right beside the door frame (x -0.7, z -1.2): from the
 * street she was partly behind the left porch column and against the door's own hit box, so a
 * finger on her missed or went to the door, and nothing marked her as the one to tap.
 *
 * These tests mount the real room screen at that step, take the snapshot the screen gave the
 * stage, and put it through the real town-stage camera and pick path on a phone (393x852) and on a
 * desktop (1280x800), with the learner standing in each place the quests before leave them. Abuela
 * and the door must each be picked by a tap on them, no porch column may stand between the camera
 * and Abuela, and the tap the stage picks must move the quest on.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const DOOR_ID = 'door_to_living';
const OLD_ABUELA_SPOT = { x: -0.7, z: -1.2 };

const VIEWPORTS = [
  { width: 393, height: 852 },
  { width: 1280, height: 800 },
] as const;

/** Where the learner can be standing when Quest 6 asks for Abuela. */
const LEARNER_PLACES: Readonly<Record<string, { readonly x: number; readonly z: number }>> = {
  'the street, where the room is entered': { x: 0, z: 2.68 },
  'the left street planter (Quest 5 ends at a small plant)': { x: -2.65, z: 0.72 },
  'the right street planter': { x: 2.65, z: 0.72 },
  'the porch table (the water and the juice)': { x: 1.78, z: -0.5 },
  'the big plant': { x: -2.4, z: -0.58 },
  'the door': { x: 0, z: -1.16 },
};

/**
 * The four porch columns as the stage builds them (`family-house/front.ts`): a 0.18 m square
 * shaft from the porch floor to the beam, on a 0.28 m plinth, at z 0.04.
 */
const PORCH_FLOOR_Y = 0.16;
const COLUMN_BOXES: readonly THREE.Box3[] = [-3.44, -0.92, 0.92, 3.44].flatMap((x) => [
  new THREE.Box3(
    new THREE.Vector3(x - 0.09, PORCH_FLOOR_Y, 0.04 - 0.09),
    new THREE.Vector3(x + 0.09, 3.3, 0.04 + 0.09),
  ),
  new THREE.Box3(
    new THREE.Vector3(x - 0.14, PORCH_FLOOR_Y, 0.04 - 0.14),
    new THREE.Vector3(x + 0.14, PORCH_FLOOR_Y + 0.24, 0.04 + 0.14),
  ),
]);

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

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

/** The room screen at Quest 6, "Abuela is thirsty": she is on the porch holding the water. */
async function mountQuestSix() {
  const pack = await loadActiveSpanishTownPack();
  const save = makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FRONT,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber: 6,
        scriptState: {
          scriptVersion: 4,
          step: 'q6NeedThirst',
          headlessPhase: 'task',
          headlessBeats: [],
          abuelaAt: 'porch',
          abuelaHeldItemId: 'item_water',
          porchTableWater: 'hidden',
        },
      },
    },
  });
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await act(async () => {
    await Promise.resolve();
  });
  const stage: FakeTownStage | undefined = env.host.townStageFactory.creations[0]?.stage;
  if (stage === undefined) throw new Error('the room mounted no stage');
  return { stage, engine, step: () => scriptOf(engine)['step'] };
}

interface Rig {
  readonly stage: ThreeTownStageController;
  centre(target: TownStageTarget): { readonly x: number; readonly y: number };
  pick(at: { readonly x: number; readonly y: number }): TownStageTarget | null;
}

/** The real stage (camera, hit boxes, pick path) showing `snapshot`, drawing nothing. */
async function realStage(snapshot: TownStageSnapshot, width: number, height: number): Promise<Rig> {
  const stage = (await createTownStageFactory({
    createRenderer: renderNothing,
    sceneResolver: (id) => getTownScene(id),
  }).create(document.createElement('div'), {
    // Reduced motion: everyone is put where the snapshot says at once, with no walk to wait for.
    initial: { ...snapshot, reducedMotion: true },
    viewport: { width, height, devicePixelRatio: 1 },
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => id,
  })) as ThreeTownStageController;
  await new Promise((resolve) => setTimeout(resolve, 50));
  return {
    stage,
    centre: (target) => {
      const at = stage.projectTargetToScreen(target);
      if (at === null) throw new Error(`the stage does not draw ${JSON.stringify(target)}`);
      expect(at.visible, `${JSON.stringify(target)} is on screen`).toBe(true);
      expect(at.x).toBeGreaterThan(8);
      expect(at.x).toBeLessThan(width - 8);
      return { x: at.x, y: at.y };
    },
    pick: (at) => stage.pickTargetAtScreenPos(at.x, at.y),
  };
}

/** The middle of a target and a finger's wobble around it. */
function fingerOn(centre: { readonly x: number; readonly y: number }, dx: number, dy: number) {
  return [
    centre,
    { x: centre.x - dx, y: centre.y },
    { x: centre.x + dx, y: centre.y },
    { x: centre.x, y: centre.y - dy },
    { x: centre.x, y: centre.y + dy },
  ];
}

/** The snapshot with the learner and (optionally) Abuela put somewhere else on the porch. */
function staged(
  base: TownStageSnapshot,
  learner: { readonly x: number; readonly z: number },
  abuela?: { readonly x: number; readonly z: number },
): TownStageSnapshot {
  const scene = getTownScene(FRONT);
  if (scene === null) throw new Error('no scene');
  return {
    ...base,
    actors: base.actors.map((actor) => {
      if (actor.id === PLAYER_ACTOR_ID) {
        return { ...actor, position: worldPointToLayout(scene.floorSpace, learner) };
      }
      if (actor.id === 'abuela' && abuela !== undefined) {
        return { ...actor, position: worldPointToLayout(scene.floorSpace, abuela) };
      }
      return actor;
    }),
  };
}

/**
 * How many of nine points on a standing person (three heights, at the middle and at each
 * shoulder) have a porch column between them and the camera.
 */
function pointsBehindAColumn(
  rig: Rig,
  person: { readonly x: number; readonly z: number },
): number {
  const camera = rig.stage.getCameraState().position;
  const from = new THREE.Vector3(camera.x, camera.y, camera.z);
  let hidden = 0;
  for (const height of [0.45, 0.9, 1.35]) {
    for (const side of [-0.17, 0, 0.17]) {
      const to = new THREE.Vector3(person.x + side, PORCH_FLOOR_Y + height, person.z);
      const reach = from.distanceTo(to);
      const ray = new THREE.Ray(from, to.clone().sub(from).normalize());
      const blocked = COLUMN_BOXES.some((box) => {
        const hit = ray.intersectBox(box, new THREE.Vector3());
        return hit !== null && hit.distanceTo(from) < reach;
      });
      if (blocked) hidden += 1;
    }
  }
  return hidden;
}

describe('Quest 6: Abuela on the porch can be seen and tapped, and so can the door', () => {
  it('stands on walkable floor, clear of the door, the column and everyone else', async () => {
    const m = await mountQuestSix();
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const view = m.stage.snapshot.actors.find((actor) => actor.id === 'abuela');
    if (view === undefined) throw new Error('Abuela is not on the porch');
    const abuela = layoutPointToWorld(scene.floorSpace, view.position);
    const authored = familyHouseStandPoint(FRONT, 'abuela_door_a2');
    if (authored === null) throw new Error('abuela_door_a2 has no standing place');
    const authoredWorld = layoutPointToWorld(scene.floorSpace, authored);
    expect(Math.hypot(abuela.x - authoredWorld.x, abuela.z - authoredWorld.z)).toBeLessThan(0.02);

    expect(
      pointBlocked(abuela.x, abuela.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS),
      'Abuela stands on the walkable floor',
    ).toBe(false);

    // Clear of the door: outside its hit box with room to spare, and not where the learner
    // stands to knock or go in.
    const door = scene.doorways.find((candidate) => candidate.id === DOOR_ID);
    if (door === undefined) throw new Error('the porch has no door to the living room');
    const doorLeftEdge = Math.min(door.hitBox.minX, door.position.x + door.hitBox.minX);
    expect(abuela.x).toBeLessThan(doorLeftEdge - 0.5);
    expect(Math.hypot(abuela.x - door.walkTo.x, abuela.z - door.walkTo.z)).toBeGreaterThanOrEqual(0.6);

    // Clear of the left column in the picture: not straight behind it from the street.
    expect(Math.abs(abuela.x - -0.92)).toBeGreaterThan(0.4);

    // Clear of Mamá, wherever the quests put her while Abuela is out.
    for (const actor of m.stage.snapshot.actors) {
      if (actor.id === 'abuela' || actor.id === PLAYER_ACTOR_ID) continue;
      const other = layoutPointToWorld(scene.floorSpace, actor.position);
      expect(
        Math.hypot(abuela.x - other.x, abuela.z - other.z),
        `Abuela and ${actor.id}`,
      ).toBeGreaterThanOrEqual(0.6);
    }
  });

  it('is marked as the one to tap, by a guide that is not a thing of the room', async () => {
    const m = await mountQuestSix();
    const items = m.stage.snapshot.items;
    const guideId = guideActorItemId('abuela');
    const guide = items.find((item) => item.id === guideId);
    expect(guide).toEqual({ id: guideId, position: null, state: 'highlighted' });
    // The one guide the stage draws is at the last highlighted item: the person.
    expect(items.filter((item) => item.state === 'highlighted').at(-1)?.id).toBe(guideId);
    expect(items.at(-1)?.id).toBe(guideId);
    // Only Abuela: Mamá is on the porch too, and is not the answer.
    expect(items.filter((item) => guideActorNpcId(item.id) !== null).map((item) => item.id)).toEqual([
      guideId,
    ]);

    // The list of what is in the room has Abuela once, as a person, and no row for the guide.
    fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsOpenButton }));
    const sheet = screen.getByRole('dialog');
    const rows = within(sheet)
      .getAllByRole('button', { name: /^(Talk to|Tap|Go to)/ })
      .map((row) => row.getAttribute('aria-label') ?? '');
    expect(rows.filter((name) => /Abuela/i.test(name))).toHaveLength(1);
    expect(rows.some((name) => /guide/i.test(name))).toBe(false);
    expect(new Set(rows).size, 'no two rows share a name').toBe(rows.length);
  });

  it(
    'a finger on Abuela picks Abuela and a finger on the door picks the door, on a phone and on a desktop',
    async () => {
      const m = await mountQuestSix();
      const scene = getTownScene(FRONT);
      if (scene === null) throw new Error('no scene');
      const base = m.stage.snapshot;
      const view = base.actors.find((actor) => actor.id === 'abuela');
      if (view === undefined) throw new Error('Abuela is not on the porch');
      const abuela = layoutPointToWorld(scene.floorSpace, view.position);

      let hiddenAtOldSpot = 0;
      for (const [place, learner] of Object.entries(LEARNER_PLACES)) {
        for (const viewport of VIEWPORTS) {
          const label = `${String(viewport.width)}x${String(viewport.height)}, learner at ${place}`;
          const rig = await realStage(staged(base, learner), viewport.width, viewport.height);

          const abuelaAt = rig.centre({ kind: 'actor', id: 'abuela' });
          for (const at of fingerOn(abuelaAt, 5, 14)) {
            expect(rig.pick(at), `${label}: a tap on Abuela`).toEqual({ kind: 'actor', id: 'abuela' });
          }
          expect(pointsBehindAColumn(rig, abuela), `${label}: Abuela behind a porch column`).toBe(0);

          const doorAt = rig.centre({ kind: 'doorway', id: DOOR_ID });
          // Standing at the door, the learner's own head is just under the door's middle.
          const doorTaps =
            place === 'the door'
              ? [doorAt, { x: doorAt.x - 8, y: doorAt.y - 10 }, { x: doorAt.x + 8, y: doorAt.y - 10 }]
              : fingerOn(doorAt, 8, 10);
          for (const at of doorTaps) {
            expect(rig.pick(at), `${label}: a tap on the door`).toEqual({ kind: 'doorway', id: DOOR_ID });
          }
          rig.stage.dispose();

          // Where she used to stand, the same camera has the column over part of her.
          const before = await realStage(
            staged(base, learner, OLD_ABUELA_SPOT),
            viewport.width,
            viewport.height,
          );
          hiddenAtOldSpot += pointsBehindAColumn(before, OLD_ABUELA_SPOT);
          before.stage.dispose();
        }
      }
      expect(hiddenAtOldSpot, 'the old spot beside the door frame was behind the column').toBeGreaterThan(0);
    },
    60_000,
  );

  it('the tap the real stage picks on Abuela moves Quest 6 on to asking for water', async () => {
    const m = await mountQuestSix();
    expect(m.step()).toBe('q6NeedThirst');
    for (const viewport of VIEWPORTS) {
      const rig = await realStage(m.stage.snapshot, viewport.width, viewport.height);
      expect(rig.pick(rig.centre({ kind: 'actor', id: 'abuela' }))).toEqual({
        kind: 'actor',
        id: 'abuela',
      });
      rig.stage.dispose();
    }
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'abuela' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).toBe('q6AskWater');
    });
  });

  it('a tap that lands on the guide over Abuela counts as a tap on Abuela', async () => {
    const m = await mountQuestSix();
    act(() => {
      m.stage.emitTap({ kind: 'item', id: guideActorItemId('abuela') }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).toBe('q6AskWater');
    });
  });

  it('"Talk to Abuela" in the list does the same as the tap in the scene', async () => {
    const m = await mountQuestSix();
    fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsOpenButton }));
    const walksBefore = m.stage.commands.filter((command) => command.type === 'walkTo').length;
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: /Talk to Abuela/ }));
    await waitFor(() => {
      expect(m.step()).toBe('q6AskWater');
    });
    // Like a tap in the scene, the learner walks over to her first, then turns to her.
    const sent = m.stage.commands.slice();
    expect(sent.filter((command) => command.type === 'walkTo').length).toBe(walksBefore + 1);
    expect(
      sent.some(
        (command) =>
          command.type === 'turnTo' &&
          command.target.kind === 'actor' &&
          command.target.id === 'abuela',
      ),
    ).toBe(true);
  });
});
