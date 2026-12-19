// @vitest-environment jsdom
import type { TownActionEvent, TownActionRequest } from '@coqui/contracts';
import { act, waitFor } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { houseActionForStage, PLAYER_HAND_HOLD_KEY } from '../src/house-actions.ts';
import { flush, mountHouse, WatchedStageFactory } from './watched-stage.tsx';

/**
 * Issue #1890, the empty glass of Quest 7 ("pick up the glass", "put it on the table").
 *
 * The stage keeps a full glass in the learner's hand by itself. Anything else it holds only while
 * an action uses it: the moment the pick-up was over the empty glass left the hand (it vanished,
 * the room having hidden it as "held"). And the stage has no action called `place`, so the
 * put-down was turned down and the glass jumped to the table with nothing played.
 *
 * Each test plays on the real stage (its scene, hands and action runner), with no remount, and
 * looks at every moment the stage or the room did something.
 */

const GLASS = 'ta_fh_front_drinking_glass';
const TABLE = 'ta_fh_front_table';
const PLAYER = { kind: 'actor', id: 'player' } as const;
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
  // The stage is asked for a reach it knows, with the glass let go of on the table.
  const putDown = factory.requests.findLast(isPutDown);
  expect(putDown).toMatchObject({
    action: 'pickUp',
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
    // The pick-up holds: the stage keeps this glass in the hand only while an action does.
    expect(factory.requests).toHaveLength(1);
    expect(factory.requests[0]).toMatchObject({
      action: 'pickUp',
      mode: 'sustained',
      actor: PLAYER,
      target: { kind: 'item', id: GLASS },
      contacts: [{ effect: 'grab', prop: { kind: 'item', id: GLASS } }],
    });
    expect(reach()).toEqual(['accepted']);
    expect(factory.last(GLASS)).toMatchObject({ inHand: false, onTable: true });

    await playUntil(factory, () => reach().includes('holding'));
    expect(reach()).toEqual(['accepted', 'contact grab', 'holding']);
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    expect(factory.stages[0]?.getHeldPropOwner(GLASS)).toEqual(PLAYER);

    // Left alone it is still there seconds later: nothing ends the hold, nothing more is asked.
    await play(factory, 240);
    expect(reach()).toEqual(['accepted', 'contact grab', 'holding']);
    expect(factory.last(GLASS)).toMatchObject({ inHand: true, onTable: false });
    expect(factory.requests).toHaveLength(1);
    expect(m.step()).toBe('q7PutGlass');

    await putItOnTheTable(factory, m);
    // From the chair to the hand to the table: at no moment was it nowhere.
    expect(factory.goneFromBoth(GLASS)).toEqual([]);
    expect(factory.requests).toHaveLength(2);
  }, 60_000);

  it('a walk ends the hold: the glass is not back on the chair, and is in the hand again when the learner stands', async () => {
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

    await putItOnTheTable(factory, m);
    expect(factory.goneFromBoth(GLASS)).toEqual([]);
  }, 60_000);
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
