// @vitest-environment jsdom
import type { TownActionEvent, TownActionRequest, TownStageEvent } from '@coqui/contracts';
import { TOWN_STAGE_ACTION_SUPPORT } from '@coqui/town-stage';
import { FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, waitFor } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import {
  familyHouseHeldHiddenStageIds,
  familyHouseHeldKeeping,
  familyHouseHeldSourceStageIds,
  familyHouseHeldStaysInHand,
  heldEmptyGlassSource,
} from '../src/family-house-targets.ts';
import {
  houseActionForStage,
  planFamilyHouseActions,
  PLAYER_HAND_HOLD_KEY,
  stageKeepsGlassInHand,
  type HouseActionStateView,
} from '../src/house-actions.ts';
import { describeHouseModes, innerHouse } from './house-modes.ts';
import { flush, mountHouse, WatchedStageFactory } from './watched-stage.tsx';

/**
 * Issue #1890, the empty glass of Quest 7 ("pick up the glass", "put it on the table").
 *
 * Every stage keeps a full glass in the learner's hand by itself. The empty glass is another
 * matter, and there are two kinds of stage:
 *
 * - One that carries the porch's glasses keeps the empty one in the hand too, once grabbed:
 *   standing, walking, until it is put down. It plays the put-down by its own name, `place`. On it
 *   the pick-up ends after the grab. (A pick-up that held on, as on the other kind, was cut short
 *   by the first walk, and the glass was in nobody's hand and on no chair while the learner
 *   walked.)
 * - One that does not holds it only while an action uses it: the moment the pick-up was over the
 *   empty glass left the hand. So the pick-up holds on, and after a walk the stage is asked to
 *   hold it again. It has no action called `place`: the put-down is the reach it does know.
 *
 * Each test plays on the real stage (its scene, hands and action runner), with no remount, and
 * looks at every moment the stage or the room did something. What is asked of that stage follows
 * from what it says it can play, so the tests hold on either kind. A test of what only one kind
 * does runs on that kind, and is skipped on the other.
 *
 * The house has a second empty glass, Papi's in the living room (Quest 11), with the same name in
 * the hand. The last tests are about telling the two apart.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const LIVING = FAMILY_HOUSE_ROOMS.living;
const GLASS = 'ta_fh_front_drinking_glass';
/** Papi's empty glass, on the sofa of the living room. */
const LIVING_GLASS = 'living_empty_glass';
const TABLE = 'ta_fh_front_table';
const PLAYER = { kind: 'actor', id: 'player' } as const;
/** Whether the stage these tests play on carries the porch's glasses by itself. */
const STAGE_CARRIES = stageKeepsGlassInHand(TOWN_STAGE_ACTION_SUPPORT);
/** What such a stage is asked for a put-down, and what the other kind is asked. */
const PUT_DOWN = TOWN_STAGE_ACTION_SUPPORT.actions.includes('place') ? 'place' : 'pickUp';
/** How the pick-up is asked for, and what the stage says once the glass is in the hand to stay. */
const PICK_UP_MODE = STAGE_CARRIES ? 'oneShot' : 'sustained';
const IN_HAND_TO_STAY = STAGE_CARRIES ? 'ended finished' : 'holding';
/** A spot on the porch floor the learner can walk to, a few steps from the table. */
const FLOOR_AT = { x: 120, y: 300 } as const;
/** Enough frames for any one action, or a walk across the porch, to be over. */
const A_WHILE = 600;

function kinds(events: readonly TownActionEvent[]): string[] {
  return events.map((event) =>
    event.type === 'ended'
      ? `ended ${event.outcome}${event.reason === null ? '' : ` ${event.reason}`}`
      : event.type === 'contact'
        ? `contact ${event.effect}`
        : event.type,
  );
}

/** Plays frames, the room keeping up, until `done` or a good while has passed. */
async function playUntil(factory: WatchedStageFactory, done: () => boolean): Promise<void> {
  for (let i = 0; i < A_WHILE && !done(); i += 1) {
    act(() => {
      factory.frames(1);
    });
    await flush();
  }
}

async function play(factory: WatchedStageFactory, frames: number): Promise<void> {
  for (let i = 0; i < frames; i += 1) {
    act(() => {
      factory.frames(1);
    });
    await flush();
  }
}

/** The reach that grabs the glass off the chair. */
function isReach(request: TownActionRequest): boolean {
  return (
    request.target?.kind === 'item' &&
    request.target.id === GLASS &&
    request.contacts.some((contact) => contact.effect === 'grab')
  );
}

/** The glass put back in the hand with no reach: bound to the learner as the action's vessel. */
function isQuietHold(request: TownActionRequest): boolean {
  return (
    request.action === 'pickUp' &&
    request.vessel?.id === GLASS &&
    request.target === null &&
    request.contacts.length === 0
  );
}

/** The put-down: the glass in the hand, let go of on the table. */
function isPutDown(request: TownActionRequest): boolean {
  return request.vessel?.id === GLASS && request.contacts.some((contact) => contact.effect === 'release');
}

async function pickUpTheGlass() {
  const factory = new WatchedStageFactory([GLASS]);
  const m = await mountHouse('q7PickGlass', 7, {}, factory);
  expect(m.held()).toBeNull();
  // It is on the chair, where Quest 6 left it.
  expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });
  act(() => {
    factory.tap({ kind: 'item', id: GLASS });
  });
  await waitFor(async () => {
    await flush();
    expect(m.step()).toBe('q7PutGlass');
  });
  expect(m.held()).toBe('item_drinking_glass');
  const reach = (): string[] => kinds(factory.eventsOf(factory.request('pickUp', isReach)));
  return { factory, m, reach };
}

async function putItOnTheTable(
  factory: WatchedStageFactory,
  m: Awaited<ReturnType<typeof mountHouse>>,
): Promise<void> {
  act(() => {
    factory.tap({ kind: 'item', id: TABLE });
  });
  await waitFor(async () => {
    await flush();
    expect(m.held()).toBeNull();
  });
  expect(m.step()).not.toBe('q7PutGlass');
  // The stage is asked for the put-down by its own name where it has one, and for the reach it
  // does know where it has not; either way with the glass let go of on the table.
  const putDown = factory.requests.findLast(isPutDown);
  expect(putDown).toMatchObject({
    action: PUT_DOWN,
    mode: 'oneShot',
    actor: PLAYER,
    target: { kind: 'item', id: TABLE },
    vessel: { kind: 'item', id: GLASS },
    contacts: [{ effect: 'release', prop: { kind: 'item', id: GLASS } }],
  });
  const said = (): string[] => kinds(factory.eventsOf(putDown));
  // It is in the hand as the put-down begins.
  expect(said()).toEqual(['accepted']);
  expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
  await playUntil(factory, () => said().includes('ended finished'));
  expect(said()).toEqual(['accepted', 'contact release', 'ended finished']);
  // Set down: on the table, in nobody's hand, and it stays there.
  await play(factory, 30);
  expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });
  expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toBeNull();
  expect(factory.stages).toHaveLength(1);
}

describe('The empty glass of Quest 7 on the real stage', () => {
  it('picked up, it stays in the hand; put down, it goes from the hand to the table', async () => {
    const { factory, m, reach } = await pickUpTheGlass();
    // On a stage that carries the glass the pick-up ends after the grab. On one that keeps it in
    // the hand only while an action does, the pick-up holds on.
    expect(factory.requests).toHaveLength(1);
    expect(factory.requests[0]).toMatchObject({
      action: 'pickUp',
      mode: PICK_UP_MODE,
      actor: PLAYER,
      target: { kind: 'item', id: GLASS },
      contacts: [{ effect: 'grab', prop: { kind: 'item', id: GLASS } }],
    });
    expect(reach()).toEqual(['accepted']);
    expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });

    await playUntil(factory, () => reach().includes(IN_HAND_TO_STAY));
    expect(reach()).toEqual(['accepted', 'contact grab', IN_HAND_TO_STAY]);
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toEqual(PLAYER);

    // Left alone it is still there seconds later: nothing takes it away, nothing more is asked.
    await play(factory, 240);
    expect(reach()).toEqual(['accepted', 'contact grab', IN_HAND_TO_STAY]);
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toEqual(PLAYER);
    expect(factory.requests).toHaveLength(1);
    expect(m.step()).toBe('q7PutGlass');

    await putItOnTheTable(factory, m);
    // From the chair to the hand to the table: at no moment was it nowhere.
    expect(factory.goneFromBoth(GLASS)).toEqual([]);
    expect(factory.requests).toHaveLength(2);
  }, 60_000);

  it.runIf(STAGE_CARRIES)(
    'on a stage that carries it, the glass is in the hand through a walk, every moment of it, and is let go of only on the table',
    async () => {
      const { factory, m, reach } = await pickUpTheGlass();
      await playUntil(factory, () => reach().includes('ended finished'));
      expect(reach()).toEqual(['accepted', 'contact grab', 'ended finished']);
      const stage = factory.stages[0];
      if (stage === undefined) throw new Error('no stage is up');
      const glass = (): typeof factory.sightings[string] => factory.sightings[GLASS] ?? [];
      const grabbedAt = glass().findIndex((s) => s.inHand);
      expect(grabbedAt).toBeGreaterThan(-1);
      expect(glass()[grabbedAt]?.when).toMatch(/^contact /);

      // The learner taps the floor: the stage walks them there, glass in hand.
      const heard: TownStageEvent[] = [];
      stage.subscribe((event) => heard.push(event));
      const framesBefore = glass().filter((s) => s.when === 'frame').length;
      factory.realWalks = true;
      act(() => {
        factory.tap({ kind: 'point', point: FLOOR_AT }, FLOOR_AT);
      });
      factory.realWalks = false;
      await flush();
      // The pick-up was over: the walk cut nothing short, and took nothing from the hand.
      expect(reach()).toEqual(['accepted', 'contact grab', 'ended finished']);
      expect(m.held()).toBe('item_drinking_glass');
      expect(m.step()).toBe('q7PutGlass');
      expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
      expect(stage.getHeldPropOwner(GLASS)).toEqual(PLAYER);

      // They walk all the way there, over many frames, and stand a while.
      await playUntil(factory, () => heard.some((event) => event.type === 'completed'));
      expect(heard.filter((event) => event.type === 'completed')).toHaveLength(1);
      expect(heard.filter((event) => event.type === 'rejected')).toEqual([]);
      const walked = glass().filter((s) => s.when === 'frame').length - framesBefore;
      expect(walked).toBeGreaterThan(20);
      await play(factory, 120);
      expect(stage.getHeldPropOwner(GLASS)).toEqual(PLAYER);
      // Nothing was asked of the stage to keep it there: no hold, nothing to put it back.
      expect(factory.requests).toHaveLength(1);

      // From the grab on, at every moment the stage or the room did something (each frame of the
      // walk among them), the glass was in the learner's hand and nowhere else.
      const carried = glass().slice(grabbedAt);
      expect(carried.length).toBeGreaterThan(walked + 120);
      expect(carried.filter((s) => !s.inHand || s.onTable)).toEqual([]);

      await putItOnTheTable(factory, m);
      expect(factory.requests).toHaveLength(2);
      // It left the hand when the put-down let go of it on the table, and not again after.
      const sinceGrab = glass().slice(grabbedAt);
      const letGo = sinceGrab.findIndex(
        (s) => s.when === `contact ${factory.requests[1]?.actionId ?? ''}`,
      );
      expect(letGo).toBeGreaterThan(-1);
      expect(sinceGrab[letGo]).toMatchObject({ inHand: false, onTable: true });
      expect(sinceGrab.slice(letGo).filter((s) => s.inHand)).toEqual([]);
      // Until then no frame the stage played had it out of the hand. (To put it down the stage
      // needs it drawn: the room shows it and asks in one go, with no frame between. That one
      // moment, and no other, has it out of the hand, and the next has it back.)
      const untilLetGo = sinceGrab.slice(0, letGo);
      expect(untilLetGo.filter((s) => !s.inHand && s.when === 'frame')).toEqual([]);
      const shownToPutDown = untilLetGo.flatMap((s, index) => (s.inHand ? [] : [index]));
      expect(shownToPutDown).toHaveLength(1);
      const shownAt = shownToPutDown[0] ?? -1;
      expect(untilLetGo[shownAt]).toMatchObject({ when: 'snapshot', onTable: true });
      expect(untilLetGo[shownAt + 1]).toMatchObject({ inHand: true, onTable: false });
      expect(untilLetGo[shownAt + 1]?.when).toBe(`accepted ${factory.requests[1]?.actionId ?? ''}`);
      // And it was never nowhere.
      expect(factory.goneFromBoth(GLASS)).toEqual([]);
    },
    60_000,
  );

  it.runIf(STAGE_CARRIES)(
    'on a stage that carries it, a pick-up cut short after the grab puts the glass back on the chair, drawn there, and it is in the hand again when the learner stands',
    async () => {
      const { factory, m, reach } = await pickUpTheGlass();
      await playUntil(factory, () => reach().includes('contact grab'));
      expect(reach()).toEqual(['accepted', 'contact grab']);
      expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });

      // The learner walks off before the pick-up is over. The stage keeps the glass in the hand
      // only once it is: cut short, it puts the glass back where it was.
      factory.realWalks = true;
      act(() => {
        factory.tap({ kind: 'point', point: FLOOR_AT }, FLOOR_AT);
      });
      factory.realWalks = false;
      await flush();
      expect(reach()).toEqual(['accepted', 'contact grab', 'ended interrupted superseded']);
      expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toBeNull();
      expect(m.held()).toBe('item_drinking_glass');
      // The room draws it there: it is not hidden as a thing in the hand is.
      expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });

      // Nothing is asked of the stage while they walk: that would stop them.
      await play(factory, 5);
      expect(factory.requests).toHaveLength(1);
      expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });

      // Once they stand, the stage is asked, with no reach, to put it in the hand, and keeps it.
      await playUntil(factory, () => factory.requests.some(isQuietHold));
      const again = factory.requests.filter(isQuietHold);
      expect(again).toHaveLength(1);
      expect(again[0]).toMatchObject({ mode: 'oneShot', actor: PLAYER });
      await playUntil(factory, () => kinds(factory.eventsOf(again[0])).includes('ended finished'));
      expect(kinds(factory.eventsOf(again[0]))).toEqual(['accepted', 'ended finished']);
      await play(factory, 120);
      expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
      expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toEqual(PLAYER);
      expect(factory.requests).toHaveLength(2);
      expect(factory.goneFromBoth(GLASS)).toEqual([]);

      await putItOnTheTable(factory, m);
      expect(factory.requests).toHaveLength(3);
      expect(factory.goneFromBoth(GLASS)).toEqual([]);
    },
    60_000,
  );

  it.runIf(!STAGE_CARRIES)('on a stage that holds it only by an action, a walk ends the hold: the glass is not back on the chair, and is in the hand again when the learner stands', async () => {
    const { factory, m, reach } = await pickUpTheGlass();
    await playUntil(factory, () => reach().includes('holding'));
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    const before = factory.sightings[GLASS]?.length ?? 0;

    // The learner taps the floor: the stage walks them there, which ends what their hands did.
    factory.realWalks = true;
    act(() => {
      factory.tap({ kind: 'point', point: FLOOR_AT }, FLOOR_AT);
    });
    factory.realWalks = false;
    await flush();
    expect(reach()).toEqual(['accepted', 'contact grab', 'holding', 'ended interrupted superseded']);
    expect(m.held()).toBe('item_drinking_glass');
    expect(m.step()).toBe('q7PutGlass');
    // It is with the learner: the room does not draw it back on the chair it was taken from.
    expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: false });
    expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toBeNull();

    // Nothing is asked of the stage while they walk: that would stop them.
    await play(factory, 5);
    expect(factory.requests).toHaveLength(1);

    // Once they stand, the stage is asked, with no reach, to hold it again.
    await playUntil(factory, () => factory.requests.some(isQuietHold));
    await waitFor(async () => {
      await flush();
      expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    });
    const holds = factory.requests.filter(isQuietHold);
    expect(holds).toHaveLength(1);
    expect(holds[0]).toMatchObject({ mode: 'sustained', actor: PLAYER });
    expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toEqual(PLAYER);
    await play(factory, 120);
    expect(kinds(factory.eventsOf(holds[0]))).toEqual(['accepted', 'holding']);
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    expect(factory.requests).toHaveLength(2);

    // After the grab, no frame the stage played had the glass back on the chair. (To hold it
    // again the stage needs it drawn: the room shows it and asks in one go, with no frame between.)
    const since = (factory.sightings[GLASS] ?? []).slice(before);
    expect(since.filter((s) => s.onTable && s.when === 'frame')).toEqual([]);
    const shownToHold = since.findIndex((s) => s.onTable && s.when === 'snapshot');
    expect(shownToHold).toBeGreaterThan(-1);
    expect(since[shownToHold + 1]).toMatchObject({ inHand: true, onTable: false });
    expect(since.filter((s) => s.onTable && s.when === 'snapshot')).toHaveLength(1);
    // It was undrawn only while the learner walked (the stage holds it for no walker).
    const undrawn = since.filter((s) => !s.inHand && !s.onTable);
    expect(undrawn.length).toBeGreaterThan(0);
    expect(undrawn.every((s) => s.when === 'snapshot' || s.when === 'frame')).toBe(true);

    await putItOnTheTable(factory, m);
    expect(factory.requests).toHaveLength(3);
  }, 60_000);

  it('a reach cut short before the grab leaves the glass on the chair, then puts it in the hand', async () => {
    const { factory, m, reach } = await pickUpTheGlass();
    expect(reach()).toEqual(['accepted']);

    factory.realWalks = true;
    act(() => {
      factory.tap({ kind: 'point', point: FLOOR_AT }, FLOOR_AT);
    });
    factory.realWalks = false;
    await flush();
    expect(reach()).toEqual(['accepted', 'ended interrupted superseded']);
    // No hand closed on it: it is still on the chair, and the room keeps it drawn there.
    expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });
    expect(m.held()).toBe('item_drinking_glass');

    await playUntil(factory, () => factory.requests.some(isQuietHold));
    await waitFor(async () => {
      await flush();
      expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    });
    expect(factory.requests.filter(isQuietHold)).toHaveLength(1);
    expect(factory.goneFromBoth(GLASS)).toEqual([]);

    // The table is tapped at once, while the glass is still being put in the hand: whether the
    // stage lets that finish or cuts it short for the put-down, the glass is never nowhere.
    await putItOnTheTable(factory, m);
    expect(factory.goneFromBoth(GLASS)).toEqual([]);
  }, 60_000);
});

describeHouseModes('Papi’s empty glass from the living room (Quest 11) is not the porch’s', () => {
  it('carried out to the porch, it leaves the porch’s own glass on its table, and nothing is asked of the stage for it', async () => {
    const factory = new WatchedStageFactory([GLASS]);
    const m = await mountHouse('q11NeedMessy', 11, {}, factory);
    expect(m.engine.state.currentRoomId).toBe(LIVING);
    act(() => {
      factory.tap({ kind: 'item', id: LIVING_GLASS });
    });
    await waitFor(async () => {
      await flush();
      expect(m.held()).toBe('item_drinking_glass');
    });
    // The same name in the hand as the porch's glass has in Quest 7.
    await play(factory, 200);
    expect(factory.requests).toHaveLength(1);
    expect(factory.requests[0]).toMatchObject({
      action: 'pickUp',
      target: { kind: 'item', id: LIVING_GLASS },
    });

    const before = factory.sightings[GLASS]?.length ?? 0;
    act(() => {
      factory.tap({ kind: 'doorway', id: 'door_to_front' });
    });
    await flush();
    if (innerHouse()) {
      // An engine with a house of its own keeps the learner in the room the task is in.
      expect(m.engine.state.currentRoomId).toBe(LIVING);
      return;
    }
    await waitFor(async () => {
      await flush();
      expect(m.engine.state.currentRoomId).toBe(FRONT);
    });
    await play(factory, 200);
    expect(m.held()).toBe('item_drinking_glass');
    expect(m.step()).toBe('q11NeedMessy');

    // The porch's glass is on the table, where Quest 7 left it: drawn there at every moment the
    // learner is on the porch, and in nobody's hand.
    const since = (factory.sightings[GLASS] ?? []).slice(before);
    const arrived = since.findIndex((s) => s.onTable);
    expect(arrived).toBeGreaterThan(-1);
    const onThePorch = since.slice(arrived);
    expect(onThePorch.length).toBeGreaterThan(200);
    expect(onThePorch.filter((s) => s.inHand || !s.onTable)).toEqual([]);
    expect(factory.stages.at(-1)?.getHeldPropOwner(GLASS)).toBeNull();
    // The stage is not asked to put the porch's glass in the hand for it.
    expect(factory.requests).toHaveLength(1);
  }, 60_000);
});

describe('Which empty glass is held, and how the stage has it in the hand', () => {
  const HELD = 'item_drinking_glass';
  const PORCH_GLASS_IDS = [HELD, GLASS, 'porch_chair_empty_glass'];

  it('the save says which glass was picked up, whatever room the learner is in', () => {
    // Quest 7: the story writes `held` for the porch's glass in the step that gives it.
    expect(heldEmptyGlassSource({ porchChairEmptyGlass: 'held' })).toBe('porch');
    expect(heldEmptyGlassSource({ porchChairEmptyGlass: 'held', livingEmptyGlass: 'on_sofa' })).toBe('porch');
    // Quest 11: the porch's is on its table by then, and Papi's is the one held.
    expect(heldEmptyGlassSource({ porchChairEmptyGlass: 'on_table', livingEmptyGlass: 'held' })).toBe('living');
    expect(heldEmptyGlassSource({ livingEmptyGlass: 'held' })).toBe('living');
    // The porch's glass is somewhere else than the hand: what is held is not it.
    expect(heldEmptyGlassSource({ porchChairEmptyGlass: 'on_table' })).toBe('living');
    expect(heldEmptyGlassSource({ porchChairEmptyGlass: 'off' })).toBe('living');
    // A save that says nothing of either has the porch's, as before there were two.
    expect(heldEmptyGlassSource({})).toBe('porch');
  });

  it('only the porch’s own glass, held on the porch, is the glass that leaves the porch', () => {
    const source = familyHouseHeldSourceStageIds(FRONT, HELD, 'porch');
    expect([...source]).toEqual(expect.arrayContaining(PORCH_GLASS_IDS));
    expect([...familyHouseHeldHiddenStageIds(FRONT, HELD, 'porch')]).toEqual(
      expect.arrayContaining(PORCH_GLASS_IDS),
    );
    // Papi's glass on the porch: nothing of the porch is its source, and nothing there is hidden,
    // not even by the name the two share (the porch's glass answers to it).
    expect(familyHouseHeldSourceStageIds(FRONT, HELD, 'living').size).toBe(0);
    expect(familyHouseHeldHiddenStageIds(FRONT, HELD, 'living').size).toBe(0);
    // In the living room neither glass has a porch source; the held name is hidden as ever.
    for (const from of ['porch', 'living'] as const) {
      expect(familyHouseHeldSourceStageIds(LIVING, HELD, from).size).toBe(0);
      expect([...familyHouseHeldHiddenStageIds(LIVING, HELD, from)]).toEqual([HELD]);
    }
  });

  it('a stage carries the empty glass when it has a put-down of its own', () => {
    expect(stageKeepsGlassInHand(null)).toBe(false);
    expect(stageKeepsGlassInHand({ actions: [] })).toBe(false);
    expect(stageKeepsGlassInHand({ actions: ['pickUp', 'handOff', 'sit'] })).toBe(false);
    expect(stageKeepsGlassInHand({ actions: ['pickUp', 'place'] })).toBe(true);
  });

  it('the empty glass stays in the hand by itself only on such a stage, and only once the action that put it there is over', () => {
    expect(familyHouseHeldKeeping(HELD)).toBe('held');
    expect(familyHouseHeldKeeping(HELD, false)).toBe('held');
    expect(familyHouseHeldKeeping(HELD, true)).toBe('keptOnceOver');
    expect(familyHouseHeldStaysInHand(HELD, false)).toBe(false);
    expect(familyHouseHeldStaysInHand(HELD, true)).toBe(true);
    // A full glass is kept by every stage, from the moment it is taken.
    for (const full of ['porch_water_glass_full', 'porch_juice_glass_full']) {
      expect(familyHouseHeldKeeping(full, false)).toBe('kept');
      expect(familyHouseHeldKeeping(full, true)).toBe('kept');
      expect(familyHouseHeldStaysInHand(full)).toBe(true);
    }
    for (const nothing of [null, undefined, 'some_other_thing']) {
      expect(familyHouseHeldKeeping(nothing, true)).toBe('held');
      expect(familyHouseHeldStaysInHand(nothing, true)).toBe(false);
    }
  });

  function state(
    step: FamilyHouseStep,
    heldItemId: string | null,
    script: Readonly<Record<string, unknown>> = {},
  ): HouseActionStateView {
    return {
      step,
      phase: 'task',
      roomId: FAMILY_HOUSE_GRAPH[step].room,
      heldItemId,
      heldPropId: heldItemId,
      script,
    };
  }
  const nextId = (action: string, step: FamilyHouseStep): string => `t-${step}-${action}`;
  const pickUp = {
    before: state('q7PickGlass', null, { porchChairEmptyGlass: 'on_chair' }),
    after: state('q7PutGlass', HELD, { porchChairEmptyGlass: 'held' }),
    input: { kind: 'prop', id: 'porch_chair_empty_glass' },
    availableActorIds: new Set(['player', 'abuela']),
    availableItemIds: new Set([GLASS, TABLE]),
  } as const;

  it('the pick-up of Quest 7 ends after the grab on a stage that carries the glass, and holds on any other', () => {
    const carried = planFamilyHouseActions(pickUp, nextId, { keepsGlassInHand: true });
    expect(carried.start).toHaveLength(1);
    expect(carried.start[0]).toMatchObject({
      sustainedKey: null,
      request: { action: 'pickUp', mode: 'oneShot', actor: PLAYER, target: { kind: 'item', id: GLASS } },
    });

    for (const held of [
      planFamilyHouseActions(pickUp, nextId, { keepsGlassInHand: false }),
      // Asked nothing of the stage, the planner takes it for one that does not carry.
      planFamilyHouseActions(pickUp, nextId),
    ]) {
      expect(held.start).toHaveLength(1);
      expect(held.start[0]).toMatchObject({
        sustainedKey: PLAYER_HAND_HOLD_KEY,
        request: { action: 'pickUp', mode: 'sustained', actor: PLAYER, target: { kind: 'item', id: GLASS } },
      });
    }
  });

  it('the put-down is the same on both: the hand’s hold let go of, and the glass placed on the table', () => {
    const putDown = {
      ...pickUp,
      before: state('q7PutGlass', HELD, { porchChairEmptyGlass: 'held' }),
      after: state('q7Goodbye', null, { porchChairEmptyGlass: 'on_table' }),
      input: { kind: 'prop', id: 'porch_side_table' },
    } as const;
    for (const keepsGlassInHand of [true, false]) {
      const plan = planFamilyHouseActions(putDown, nextId, { keepsGlassInHand });
      expect(plan.releaseSustainedKeys).toEqual([PLAYER_HAND_HOLD_KEY]);
      expect(plan.start).toHaveLength(1);
      expect(plan.start[0]?.request).toMatchObject({
        action: 'place',
        mode: 'oneShot',
        target: { kind: 'item', id: TABLE },
        vessel: { kind: 'item', id: GLASS },
      });
    }
  });
});

describe('What the stage is asked for', () => {
  const request = {
    version: 1,
    actionId: 'a',
    action: 'place',
    mode: 'oneShot',
    roomId: 'family_house_front',
    actor: PLAYER,
    partner: null,
    target: { kind: 'item', id: TABLE },
    vessel: { kind: 'item', id: GLASS },
    contacts: [{ id: 'setDown', effect: 'release', prop: { kind: 'item', id: GLASS } }],
  } as unknown as TownActionRequest;

  it('a put-down is the stage’s own reach when it has no action called place', () => {
    const forStage = houseActionForStage(request, { actions: ['pickUp', 'handOff', 'sit'] });
    expect(forStage).toEqual({ ...request, action: 'pickUp' });
    expect(forStage.actionId).toBe(request.actionId);
  });

  it('is left as it is for a stage that knows place, and for every other action', () => {
    expect(houseActionForStage(request, { actions: ['pickUp', 'place'] })).toBe(request);
    expect(houseActionForStage(request, { actions: ['sit'] })).toBe(request);
    const sit = { ...request, action: 'sit' } as TownActionRequest;
    expect(houseActionForStage(sit, { actions: ['pickUp'] })).toBe(sit);
  });

  it('the hold of the hand has a key of its own, apart from the seats', () => {
    expect(PLAYER_HAND_HOLD_KEY).toBe('playerHand');
    expect(['player', 'mama', 'papa', 'abuela']).not.toContain(PLAYER_HAND_HOLD_KEY);
  });
});
