// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownEngine,
  type TownStageSnapshot,
  type TownStageTarget,
} from '@coqui/contracts';
import type { FakeTownStage } from '@coqui/testing';
import {
  createTownStageFactory,
  getTownScene,
  type ThreeTownStageController,
  type ThreeTownStageRendererFactory,
  layoutPointToWorldUnclamped as unclampedWorld,
  sceneStandSpotAt,
  worldPointToLayout,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, waitFor } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  familyHouseStandPoint,
  windowTapTarget,
} from '../src/family-house-targets.ts';
import { TownEntryScreen } from '../src/index.ts';
import { PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { seedHouseSave } from './house-bot.ts';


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

/**
 * Quest 1 and Quest 8 each bring someone to the window (Abuela, then Papi) and ask the learner to
 * greet them: the step moves on only for a tap on the PERSON. They stand inside the house, in the
 * window alcove, seen through the open shutters (issue #1890), so the person and the window are
 * drawn in the same place and a finger there is answered by the stage with either one. The room
 * reads it as the one the step asks for (`windowTapTarget`).
 *
 * These tests play up to the greeting on the real room screen, take the snapshot the screen gave
 * the stage (the learner standing where the step before left them: at the window in Quest 1, at
 * the door in Quest 8), and put it through the real town-stage camera and pick path at two phone
 * sizes. A finger on the person or on the window must reach the person, and a finger on Mamá
 * must reach Mamá.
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

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

async function mountHouse(step: FamilyHouseStep) {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step });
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
  return unclampedWorld(scene.floorSpace, player.position);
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
      const m = await mountHouse(scenario.before);
      act(() => {
        m.stage.emitTap(scenario.lead, { x: 0.5, y: 0.5 });
      });
      await waitFor(() => {
        expect(m.step()).toBe(scenario.greeting);
      });
      await waitFor(() => {
        expect(m.stage.snapshot.actors.some((actor) => actor.id === scenario.person)).toBe(true);
      });

      // The learner is where the step before left them, and the person is in the window alcove:
      // inside the house, where the scene itself puts whoever looks out of the window.
      const snapshot = m.stage.snapshot;
      const scene = getTownScene(FRONT);
      if (scene === null) throw new Error('no scene');
      const stood = scenario.stoodAt();
      const player = playerWorld(snapshot);
      expect(Math.hypot(player.x - stood.x, player.z - stood.z)).toBeLessThan(0.05);
      const personView = snapshot.actors.find((actor) => actor.id === scenario.person);
      if (personView === undefined) throw new Error('the person is not on the porch');
      const person = unclampedWorld(scene.floorSpace, personView.position);
      const alcove = scene.npcs.find((npc) => npc.npcId === 'abuela')?.position;
      if (alcove === undefined) throw new Error('the scene has no window alcove');
      expect(Math.hypot(person.x - alcove.x, person.z - alcove.z)).toBeLessThan(0.02);
      expect(person.z, `${scenario.person} is behind the house wall`).toBeLessThan(scene.walkBounds.minZ);
      expect(Math.hypot(person.x - player.x, person.z - player.z)).toBeGreaterThanOrEqual(0.6);
      expect(snapshot.items.some((item) => item.id === WINDOW_ID && item.state !== 'hidden')).toBe(true);

      /** What the room makes of what the stage picked. */
      const read = (target: TownStageTarget | null): TownStageTarget | null =>
        target === null ? null : (windowTapTarget(snapshot, target) ?? target);

      let picked: TownStageTarget | null = null;
      for (const viewport of VIEWPORTS) {
        const label = `${String(viewport.width)}x${String(viewport.height)}`;
        const rig = await realStage(snapshot, viewport.width, viewport.height);
        const personAt = rig.centre({ kind: 'actor', id: scenario.person });
        const windowAt = rig.centre({ kind: 'item', id: WINDOW_ID });
        const mamaAt = rig.centre({ kind: 'actor', id: 'mama' });
        for (const screen of [...fingerOn(personAt, 5, 14), ...fingerOn(windowAt, 10, 8)]) {
          // The stage answers with the person or with the window they stand in.
          const raw = rig.pick(screen);
          expect(
            [`actor:${scenario.person}`, `item:${WINDOW_ID}`],
            `${label}: what the stage picks at the window`,
          ).toContain(raw === null || raw.kind === 'point' ? 'nothing' : `${raw.kind}:${raw.id}`);
          // The greeting asks for the person: that is who the tap reaches.
          expect(read(raw), `${label}: a tap on ${scenario.person} in the window`).toEqual({
            kind: 'actor',
            id: scenario.person,
          });
        }
        for (const screen of fingerOn(mamaAt, 5, 14)) {
          expect(rig.pick(screen), `${label}: a tap on Mamá`).toEqual({ kind: 'actor', id: 'mama' });
        }
        picked = read(rig.pick(personAt));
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
    }, 60_000);
  }

  it('the window place is the alcove inside the house, reached from the porch in front of the window', () => {
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const at = (key: string): { readonly x: number; readonly z: number } => {
      const layout = familyHouseStandPoint(FRONT, key);
      if (layout === null) throw new Error(`${key} has no standing place`);
      return unclampedWorld(scene.floorSpace, layout);
    };
    const person = at('abuela_window_a1');
    expect(person.x).toBeCloseTo(-2.11, 2);
    expect(person.z).toBeCloseTo(-2.3, 2);
    // Inside the house wall: the porch floor ends in front of it.
    expect(person.z).toBeLessThan(scene.walkBounds.minZ);
    // The learner greets them from where the scene sends them for the window.
    const windowStand = scene.props.find((prop) => prop.touchAreaId === WINDOW_ID)?.walkTo;
    if (windowStand == null) throw new Error('the window has no place to stand');
    const from = familyHouseStandApproach(FRONT, person);
    expect(from).not.toBeNull();
    expect(Math.hypot((from?.x ?? 0) - windowStand.x, (from?.z ?? 0) - windowStand.z)).toBeLessThan(0.02);
    expect(from?.x).toBeCloseTo(-2.11, 2);
    expect(from?.z).toBeCloseTo(-1.12, 2);
    // Abuela's place out on the porch keeps clear of every place of Mamá's.
    const abuelaAtDoor = at('abuela_door_a2');
    for (const other of [at('mama_window_mw'), at('mama_door_m1'), at('mama_table_m2')]) {
      expect(
        Math.hypot(abuelaAtDoor.x - other.x, abuelaAtDoor.z - other.z),
      ).toBeGreaterThanOrEqual(0.6);
    }
  });

  it('while the step asks for the window, a finger on the person standing in it reaches the window', async () => {
    // Quest 7, "close the window": Abuela is in it, and the step moves on for the window.
    const m = await mountHouse('q7CloseWindow');
    const snapshot = m.stage.snapshot;
    expect(snapshot.actors.some((actor) => actor.id === 'abuela')).toBe(true);
    expect(snapshot.items.find((item) => item.id === WINDOW_ID)?.state).toBe('highlighted');
    for (const viewport of VIEWPORTS) {
      const rig = await realStage(snapshot, viewport.width, viewport.height);
      const taps = [
        ...fingerOn(rig.centre({ kind: 'actor', id: 'abuela' }), 5, 14),
        ...fingerOn(rig.centre({ kind: 'item', id: WINDOW_ID }), 10, 8),
      ];
      for (const screen of taps) {
        const raw = rig.pick(screen);
        if (raw === null) throw new Error('nothing was picked at the window');
        expect(windowTapTarget(snapshot, raw) ?? raw).toEqual({ kind: 'item', id: WINDOW_ID });
      }
      rig.stage.dispose();
    }
    // In the room itself: the tap the stage gives for Abuela closes the window.
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'abuela' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).not.toBe('q7CloseWindow');
    });
  }, 60_000);

  it('leaves every other tap as the stage gave it', async () => {
    const m = await mountHouse('q1MeetAbuela');
    const snapshot = m.stage.snapshot;
    expect(windowTapTarget(snapshot, { kind: 'actor', id: 'mama' })).toBeNull();
    expect(windowTapTarget(snapshot, { kind: 'doorway', id: 'door_to_living' })).toBeNull();
    expect(windowTapTarget(snapshot, { kind: 'item', id: 'ta_fh_front_table' })).toBeNull();
    // The person the step asks for is already the person.
    expect(windowTapTarget(snapshot, { kind: 'actor', id: 'abuela' })).toBeNull();
    // In another room nothing is read as the porch window.
    expect(
      windowTapTarget({ ...snapshot, roomId: FAMILY_HOUSE_ROOMS.living }, { kind: 'item', id: WINDOW_ID }),
    ).toBeNull();
  });
});
