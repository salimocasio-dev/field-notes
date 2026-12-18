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
import { FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, waitFor } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import { familyHouseStandPoint } from '../src/family-house-targets.ts';
import { TownEntryScreen } from '../src/index.ts';
import { PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

/**
 * Quest 1 and Quest 8 each bring someone to the window (Abuela, then Papi) and ask the learner to
 * greet them: the step moves on only for a tap on the PERSON. The pack's own point for that spot is
 * inside the house wall, behind the shutters, so a finger on the person landed on the window.
 *
 * These tests play up to the greeting on the real room screen, take the snapshot the screen gave
 * the stage (the learner standing where the step before left them: at the window in Quest 1, at
 * the door in Quest 8), and put it through the real town-stage camera and pick path at two phone
 * sizes. The person, the window and Mamá must each be picked by a tap on them.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const WINDOW_ID = 'ta_fh_front_window';

const VIEWPORTS = [
  { width: 393, height: 852 },
  { width: 393, height: 992 },
] as const;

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

function houseSave(step: FamilyHouseStep, questNumber: number) {
  return makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FAMILY_HOUSE_GRAPH[step].room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber,
        scriptState: { scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [] },
      },
    },
  });
}

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

async function mountHouse(step: FamilyHouseStep, questNumber: number) {
  const pack = await loadActiveSpanishTownPack();
  const save = houseSave(step, questNumber);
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
  /** Where the stage itself draws the middle of a person or thing. */
  centre(target: TownStageTarget): { readonly x: number; readonly y: number };
  pick(screen: { readonly x: number; readonly y: number }): TownStageTarget | null;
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
    pick: (screen) => stage.pickTargetAtScreenPos(screen.x, screen.y),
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

function playerWorld(snapshot: TownStageSnapshot): { readonly x: number; readonly z: number } {
  const scene = getTownScene(FRONT);
  const player = snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID);
  if (scene === null || player === undefined) throw new Error('no player on the porch');
  return layoutPointToWorld(scene.floorSpace, player.position);
}

const CASES = [
  {
    name: 'Quest 1: Abuela, with the learner at the window',
    quest: 1,
    before: 'q1TapWindow',
    lead: { kind: 'item', id: WINDOW_ID },
    greeting: 'q1MeetAbuela',
    person: 'abuela',
    stoodAt: (): { readonly x: number; readonly z: number } => {
      const walkTo = getTownScene(FRONT)?.props.find((prop) => prop.touchAreaId === WINDOW_ID)?.walkTo;
      if (walkTo == null) throw new Error('the window has no place to stand');
      return walkTo;
    },
  },
  {
    name: 'Quest 8: Papi, with the learner at the door',
    quest: 8,
    before: 'q8CheckPuerta',
    lead: { kind: 'doorway', id: 'door_to_living' },
    greeting: 'q8GreetPapi',
    person: 'papa',
    stoodAt: (): { readonly x: number; readonly z: number } => {
      const walkTo = getTownScene(FRONT)?.doorways.find((door) => door.id === 'door_to_living')?.walkTo;
      if (walkTo === undefined) throw new Error('the door has no place to stand');
      return walkTo;
    },
  },
] as const satisfies readonly {
  readonly name: string;
  readonly quest: number;
  readonly before: FamilyHouseStep;
  readonly lead: TownStageTarget;
  readonly greeting: FamilyHouseStep;
  readonly person: string;
  readonly stoodAt: () => { readonly x: number; readonly z: number };
}[];

describe('The person at the window can be tapped, and so can the window', () => {
  for (const scenario of CASES) {
    it(scenario.name, async () => {
      const m = await mountHouse(scenario.before, scenario.quest);
      act(() => {
        m.stage.emitTap(scenario.lead, { x: 0.5, y: 0.5 });
      });
      await waitFor(() => {
        expect(m.step()).toBe(scenario.greeting);
      });
      await waitFor(() => {
        expect(m.stage.snapshot.actors.some((actor) => actor.id === scenario.person)).toBe(true);
      });

      // The learner is where the step before left them, and the person is on the porch floor.
      const snapshot = m.stage.snapshot;
      const scene = getTownScene(FRONT);
      if (scene === null) throw new Error('no scene');
      const stood = scenario.stoodAt();
      const player = playerWorld(snapshot);
      expect(Math.hypot(player.x - stood.x, player.z - stood.z)).toBeLessThan(0.05);
      const personView = snapshot.actors.find((actor) => actor.id === scenario.person);
      if (personView === undefined) throw new Error('the person is not on the porch');
      const person = layoutPointToWorld(scene.floorSpace, personView.position);
      expect(
        pointBlocked(person.x, person.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS),
        `${scenario.person} stands on the walkable floor`,
      ).toBe(false);
      // Not on top of the learner, and not in front of the window's glass.
      expect(Math.hypot(person.x - player.x, person.z - player.z)).toBeGreaterThanOrEqual(0.6);
      expect(snapshot.items.some((item) => item.id === WINDOW_ID && item.state !== 'hidden')).toBe(true);

      let picked: TownStageTarget | null = null;
      for (const viewport of VIEWPORTS) {
        const label = `${String(viewport.width)}x${String(viewport.height)}`;
        const rig = await realStage(snapshot, viewport.width, viewport.height);
        const personAt = rig.centre({ kind: 'actor', id: scenario.person });
        const windowAt = rig.centre({ kind: 'item', id: WINDOW_ID });
        const mamaAt = rig.centre({ kind: 'actor', id: 'mama' });
        for (const screen of fingerOn(personAt, 5, 14)) {
          expect(rig.pick(screen), `${label}: a tap on ${scenario.person}`).toEqual({
            kind: 'actor',
            id: scenario.person,
          });
        }
        for (const screen of fingerOn(windowAt, 10, 8)) {
          expect(rig.pick(screen), `${label}: a tap on the window`).toEqual({
            kind: 'item',
            id: WINDOW_ID,
          });
        }
        for (const screen of fingerOn(mamaAt, 5, 14)) {
          expect(rig.pick(screen), `${label}: a tap on Mamá`).toEqual({ kind: 'actor', id: 'mama' });
        }
        picked = rig.pick(personAt);
        rig.stage.dispose();
      }

      // What the real stage picked is what the greeting needs: the script takes it and the
      // greeting starts (in this test the lines play at once, so it may already have ended).
      if (picked === null) throw new Error('nothing was picked');
      const waiting = (): string =>
        `${String(m.step())} ${String(scriptOf(m.engine)['headlessPhase'])}`;
      const before = waiting();
      expect(before.startsWith(`${scenario.greeting} `)).toBe(true);
      const tapped: TownStageTarget = picked;
      act(() => {
        m.stage.emitTap(tapped, { x: 0.5, y: 0.5 });
      });
      await waitFor(() => {
        expect(waiting()).not.toBe(before);
      });
    });
  }

  it('the window spot is a porch place of its own, apart from Mamá and from where the learner walks', () => {
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const at = (key: string): { readonly x: number; readonly z: number } => {
      const layout = familyHouseStandPoint(FRONT, key);
      if (layout === null) throw new Error(`${key} has no standing place`);
      return layoutPointToWorld(scene.floorSpace, layout);
    };
    const person = at('abuela_window_a1');
    const mama = at('mama_window_mw');
    const mamaAtDoor = at('mama_door_m1');
    const abuelaAtDoor = at('abuela_door_a2');
    // Outside the house wall (the pack's own point for this key is behind it).
    expect(person.z).toBeGreaterThan(scene.walkBounds.minZ);
    for (const other of [mama, mamaAtDoor]) {
      expect(Math.hypot(person.x - other.x, person.z - other.z)).toBeGreaterThanOrEqual(0.6);
    }
    // Abuela's two places (at the window, then out on the porch) are both hers: she is never at
    // both, so they may be close. Her place on the porch keeps clear of everyone else's.
    for (const other of [mama, mamaAtDoor, at('mama_table_m2')]) {
      expect(
        Math.hypot(abuelaAtDoor.x - other.x, abuelaAtDoor.z - other.z),
      ).toBeGreaterThanOrEqual(0.6);
    }
    // The pack's point for the key stays where it was: only the porch staging moved.
    expect(worldPointToLayout(scene.floorSpace, person)).not.toEqual({ x: 54, y: 206 });
  });
});
