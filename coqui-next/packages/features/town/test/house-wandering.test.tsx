// @vitest-environment jsdom
import type { TownEngine } from '@coqui/contracts';
import type { FakeTownStage } from '@coqui/testing';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { resolveRoomLabel } from '../src/labels.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1890: the learner walks into the house and between its six rooms while a quest is on,
 * by the doors in the scene and by the house map. Nothing says "opens later". The quest waits
 * where it is, the door back toward it is the one lit, and it goes on when the learner is back.
 *
 * The room screen is mounted the way the live app runs it: the engine has no house of its own,
 * and the runner plays the story.
 */

const ROOMS = FAMILY_HOUSE_ROOMS;

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

async function mountHouse(step: FamilyHouseStep, fields: Readonly<Record<string, unknown>> = {}) {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await flush();
  /** The stage that is up now (each room has its own). */
  const stage = (): FakeTownStage => {
    const up = env.host.townStageFactory.creations.at(-1)?.stage;
    if (up === undefined) throw new Error('the room mounted no stage');
    return up;
  };
  const label = (roomId: string): string => resolveRoomLabel(pack, roomId, 'family_house');
  return {
    pack,
    env,
    engine,
    stage,
    label,
    room: () => engine.state.currentRoomId,
    step: () => String(scriptOf(engine)['step']),
    quest: () => Number(scriptOf(engine)['quest']),
    /** A tap on a door in the scene. */
    tapDoor: async (doorId: string): Promise<void> => {
      act(() => {
        stage().emitTap({ kind: 'doorway', id: doorId }, { x: 0.5, y: 0.5 });
      });
      await flush();
    },
    /** A room picked on the house map. */
    pickOnMap: async (roomId: string): Promise<void> => {
      fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
      const map = screen.getByRole('dialog', { name: TOWN_WORDING.housePlanTitle });
      // No room of the house is marked closed.
      expect(within(map).queryByRole('button', { name: /, opens later$/ })).toBeNull();
      fireEvent.click(
        within(map).getByRole('button', {
          name: TOWN_WORDING.housePlanRoomSemantic(label(roomId), { isCurrent: false }),
        }),
      );
      await flush();
    },
    /** The doors the stage is told to light in the room that is up. */
    litDoors: (): string[] =>
      stage()
        .snapshot.doorways.filter((door) => door.highlighted)
        .map((door) => door.id),
  };
}

function notices(): string[] {
  return Array.from(document.querySelectorAll('.town-locked-notice')).map(
    (node) => node.textContent,
  );
}

describe('Free entry to the house and wandering between its rooms', () => {
  const PORCH_STEPS = [
    ['Quest 0', 'q0SayMami', {}],
    ['Quest 1', 'q1TapWindow', {}],
    ['Quest 3', 'q3PickWater1', { abuelaAt: 'porch' }],
    ['Quest 4', 'q4PickJuice', { abuelaAt: 'porch' }],
  ] as const;

  for (const [quest, step, fields] of PORCH_STEPS) {
    it(`${quest} (${step}): in by the front door, to the kitchen and the patio, and back`, async () => {
      const m = await mountHouse(step, fields);
      expect(m.room()).toBe(ROOMS.front);
      const quests = m.quest();

      // In by the front door, tapped in the scene.
      await m.tapDoor('door_to_living');
      expect(m.room()).toBe(ROOMS.living);
      expect(m.stage().snapshot.roomId).toBe(ROOMS.living);
      expect(notices()).toEqual([]);
      // The quest is alive and waits on the porch: the door back to it is the one lit.
      expect(m.step()).toBe(step);
      expect(m.litDoors()).toEqual(['door_to_front']);

      // On to the kitchen by its door.
      await m.tapDoor('door_to_kitchen');
      expect(m.room()).toBe(ROOMS.kitchen);
      expect(notices()).toEqual([]);
      expect(m.step()).toBe(step);
      expect(m.litDoors()).toEqual(['door_to_living']);

      // On to the patio by the house map, two rooms away.
      await m.pickOnMap(ROOMS.patio);
      expect(m.room()).toBe(ROOMS.patio);
      expect(notices()).toEqual([]);
      expect(m.step()).toBe(step);
      expect(m.litDoors()).toEqual(['door_to_living']);

      // The list of the room names the way back, marked as the one to take.
      fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsOpenButton }));
      const guided = Array.from(screen.getByRole('dialog').querySelectorAll('[data-guided="true"]'));
      expect(guided).toHaveLength(1);
      fireEvent.keyDown(document.body, { key: 'Escape' });
      await flush();

      // Nothing pulls the learner back: they are still on the patio after the room settles.
      await flush();
      expect(m.room()).toBe(ROOMS.patio);

      // Back to the porch, where the quest goes on from the step it was at.
      await m.pickOnMap(ROOMS.front);
      expect(m.room()).toBe(ROOMS.front);
      expect(m.step()).toBe(step);
      expect(m.quest()).toBe(quests);
      expect(notices()).toEqual([]);
    }, 60_000);
  }

  it('Quest 3 goes on to its end after a walk through the house', async () => {
    const m = await mountHouse('q3PickWater1', { abuelaAt: 'porch' });
    await m.tapDoor('door_to_living');
    await m.pickOnMap(ROOMS.bedroom);
    expect(m.room()).toBe(ROOMS.bedroom);
    await m.pickOnMap(ROOMS.front);
    expect(m.room()).toBe(ROOMS.front);
    expect(m.step()).toBe('q3PickWater1');

    // The water, then Abuela, twice: the quest plays as if the learner had never left.
    const tap = async (target: { kind: 'item' | 'actor'; id: string }, until: string): Promise<void> => {
      await waitFor(async () => {
        act(() => {
          m.stage().emitTap(target, { x: 0.5, y: 0.5 });
        });
        await flush();
        expect(m.step()).toBe(until);
      });
    };
    await tap({ kind: 'item', id: 'ta_fh_front_water' }, 'q3GiveAbuela1');
    await tap({ kind: 'actor', id: 'abuela' }, 'q3PickWater2');
    await tap({ kind: 'item', id: 'ta_fh_front_water' }, 'q3GiveAbuela2');
    await waitFor(async () => {
      act(() => {
        m.stage().emitTap({ kind: 'actor', id: 'abuela' }, { x: 0.5, y: 0.5 });
      });
      await flush();
      expect(m.quest()).toBe(4);
    });
  }, 60_000);

  for (const [step, fields] of [
    ['q1TapDoor', {}],
    ['q2OpenDoor', {}],
    ['q2CloseDoor', { abuelaAt: 'porch', porchDoor: 'open' }],
  ] as const) {
    it(`${step}: a tap on the door is still the step, not a way in`, async () => {
      const m = await mountHouse(step, fields);
      expect(m.litDoors()).toEqual(['door_to_living']);
      await m.tapDoor('door_to_living');
      await waitFor(async () => {
        await flush();
        expect(m.step()).not.toBe(step);
      });
      expect(m.room()).toBe(ROOMS.front);
      expect(notices()).toEqual([]);
    }, 60_000);
  }

  it('a room picked on the map never stands in for the knock the step asks for', async () => {
    const m = await mountHouse('q1TapDoor');
    await m.pickOnMap(ROOMS.kitchen);
    expect(m.room()).toBe(ROOMS.kitchen);
    expect(m.step()).toBe('q1TapDoor');
    await m.pickOnMap(ROOMS.front);
    expect(m.step()).toBe('q1TapDoor');
    await m.tapDoor('door_to_living');
    await waitFor(async () => {
      await flush();
      expect(m.step()).toBe('q1TapWindow');
    });
    expect(m.room()).toBe(ROOMS.front);
  }, 60_000);

  it('walking off to another room in the middle of a line stops the voice, and the line is said again on the way back', async () => {
    const m = await mountHouse('q3PickWater1', { abuelaAt: 'porch' });
    const player = m.env.host.clipPlayer;
    // Every recording goes on until it is ended here: a line is still being said when they leave.
    player.outcomes.shift = () => 'pending';
    const heard = (): string[] =>
      player.calls.flatMap((call) =>
        call.kind === 'play' ? [`play ${call.clipId}`] : call.kind === 'stop' ? ['stop'] : [],
      );
    const tap = async (target: { kind: 'item' | 'actor'; id: string }): Promise<void> => {
      act(() => {
        m.stage().emitTap(target, { x: 0.5, y: 0.5 });
      });
      await flush();
    };

    // The water, then Abuela: she thanks the learner, and her recording starts.
    await tap({ kind: 'item', id: 'ta_fh_front_water' });
    expect(m.step()).toBe('q3GiveAbuela1');
    // Their own tap in the same room cut nobody off.
    expect(heard()).toEqual([]);
    await tap({ kind: 'actor', id: 'abuela' });
    const step = m.step();
    const said = heard();
    expect(said).toHaveLength(1);
    const line = said[0] ?? '';
    expect(line).toMatch(/^play /);

    // Mid-line, the learner picks the kitchen on the house map. The voice stops there: nobody is
    // heard talking from the porch while they stand in the kitchen.
    await m.pickOnMap(ROOMS.kitchen);
    expect(m.room()).toBe(ROOMS.kitchen);
    expect(heard()).toEqual([line, 'stop']);
    // The line was not heard out, so the story did not move on, and nothing else is said here.
    expect(m.step()).toBe(step);
    await m.pickOnMap(ROOMS.patio);
    await flush();
    expect(heard()).toEqual([line, 'stop']);
    expect(m.step()).toBe(step);

    // Back on the porch the same line is said again, from its start.
    await m.pickOnMap(ROOMS.front);
    expect(m.room()).toBe(ROOMS.front);
    expect(heard()).toEqual([line, 'stop', line]);
    expect(m.step()).toBe(step);

    // Heard out this time, it is over: it is not said a third time, and nothing is stopped.
    const again = player.calls.findLast((call) => call.kind === 'play');
    act(() => {
      if (again !== undefined && 'finish' in again) again.finish(true);
    });
    await flush();
    expect(heard().filter((entry) => entry === line)).toHaveLength(2);
    expect(heard().filter((entry) => entry === 'stop')).toHaveLength(1);
    expect(m.room()).toBe(ROOMS.front);
  }, 60_000);
});
