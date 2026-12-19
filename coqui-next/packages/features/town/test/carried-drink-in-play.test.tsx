// @vitest-environment jsdom
import type { TownActionEvent, TownActionRequest } from '@coqui/contracts';
import { act, fireEvent, screen, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { TOWN_WORDING } from '../src/index.ts';
import { flush, GLASSES, mountHouse, WatchedStageFactory } from './watched-stage.tsx';

/**
 * Second review of pull request #1872 (issue #1870): the water went missing in ordinary play, on
 * one stage that was never taken down. The room took every drink the save newly called held to be
 * in the learner's hand, and hid the table glass. Two ways that was not so:
 *
 * 1. The story gives the drink with no action at all: Abuela's line ends and the learner has the
 *    water (`q6AskWater` to `q6DrinkWater`).
 * 2. The pick-up is cut short before the hand closes on the glass: the learner taps the floor
 *    while reaching for it (`q4PickWaterMama`).
 *
 * And a third, found while fixing those: the pick-up is cut short after the grab. The stage then
 * puts the glass back on the table itself.
 *
 * Each test plays on the real stage, with no remount, and checks every moment the stage or the
 * room did something: the glass is in the hand or on the table, never neither.
 */

// Each test plays the house up to its step first: seconds of work when the whole suite runs at once.
vi.setConfig({ testTimeout: 60_000 });

const WATER = GLASSES.water.id;
const JUICE = GLASSES.juice.id;
const PLAYER = { kind: 'actor', id: 'player' } as const;
/** A spot on the porch floor the learner can walk to, a few steps from the table. */
const FLOOR_AT = { x: 120, y: 300 } as const;
/** A spot they cannot get to: the stage refuses the walk at once. */
const NOWHERE_AT = { x: 0.3, y: 0.7 } as const;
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

async function untilInHand(factory: WatchedStageFactory, glassId: string): Promise<void> {
  await waitFor(async () => {
    await flush();
    expect(factory.last(glassId)).toMatchObject({ inHand: true, onTable: false });
  });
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

/** Plays frames until the stage has said `wanted` of the action last asked for by this name. */
async function playUntilSaid(
  factory: WatchedStageFactory,
  action: string,
  wanted: string,
): Promise<void> {
  const said = (): string[] => kinds(factory.eventsOf(factory.request(action)));
  await playUntil(factory, () => said().includes(wanted));
  expect(said()).toContain(wanted);
}

/** A reach for the glass: the pick-up that grabs it off the table. */
function isReach(request: TownActionRequest): boolean {
  return request.target !== null && request.contacts.some((contact) => contact.effect === 'grab');
}

/** The glass was put in the hand without a reach: as the action's vessel, nothing to grab at. */
function quietRestores(factory: WatchedStageFactory, glassId: string) {
  return factory.requests.filter(
    (request) =>
      request.action === 'pickUp' &&
      request.vessel?.id === glassId &&
      request.target === null &&
      request.contacts.length === 0,
  );
}

describe('A drink the story gives with no action is put in the hand', () => {
  it('Abuela’s line ends, the water is in the hand, and Drink drinks it', async () => {
    const factory = new WatchedStageFactory([WATER, JUICE]);
    const m = await mountHouse(
      'q6NeedThirst',
      6,
      { abuelaHeldItemId: 'item_water', porchTableWater: 'hidden' },
      factory,
    );
    expect(m.held()).toBeNull();
    expect(factory.last(WATER)).toMatchObject({ inHand: false, onTable: true });

    // Tap Abuela and let her talk. Her last line gives the learner the water: no action is played.
    act(() => {
      factory.tap({ kind: 'actor', id: 'abuela' });
    });
    await waitFor(async () => {
      await flush();
      expect(m.step()).toBe('q6DrinkWater');
    });
    expect(m.held()).toBe('porch_water_glass_full');
    expect(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic })).toBeVisible();

    // The stage is asked, once and quietly, to show it in the hand. Until it does, the glass is
    // still on the table.
    await untilInHand(factory, WATER);
    expect(factory.stages).toHaveLength(1);
    expect(factory.requests).toHaveLength(1);
    expect(quietRestores(factory, WATER)).toHaveLength(1);
    expect(factory.stages[0]?.getHeldPropOwner(WATER)).toEqual(PLAYER);
    expect(factory.goneFromBoth(WATER)).toEqual([]);
    expect(m.sounds()).toBe(0);

    // Drink it: the sip is played with that glass, and the story moves on.
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    expect(m.step()).toBe('q6JuiceOffer');
    expect(m.held()).toBeNull();
    expect(factory.requests.at(-1)).toMatchObject({
      action: 'drink',
      actor: PLAYER,
      vessel: { kind: 'item', id: WATER },
    });
    await playUntilSaid(factory, 'drink', 'ended finished');
    expect(kinds(factory.eventsOf(factory.request('drink')))).toEqual([
      'accepted',
      'contact touch',
      'ended finished',
    ]);

    // Drunk, the glass is back on the table. It was never gone, and the juice never moved.
    expect(factory.last(WATER)).toMatchObject({ inHand: false, onTable: true });
    expect(factory.goneFromBoth(WATER)).toEqual([]);
    expect((factory.sightings[JUICE] ?? []).every((s) => s.onTable && !s.inHand)).toBe(true);
    expect(factory.stages).toHaveLength(1);
  });
});

describe('A pick-up cut short leaves the glass where the stage has it', () => {
  async function reachForTheWater() {
    const factory = new WatchedStageFactory([WATER, JUICE]);
    const m = await mountHouse('q4PickWaterMama', 4, {}, factory);
    act(() => {
      factory.tap({ kind: 'item', id: WATER });
    });
    await waitFor(async () => {
      await flush();
      expect(m.step()).toBe('q4GiveMamaWater');
    });
    // The story has the water held from the tap on. The stage has only begun to reach for it.
    expect(m.held()).toBe('porch_water_glass_full');
    expect(factory.requests).toHaveLength(1);
    expect(factory.requests[0]).toMatchObject({
      action: 'pickUp',
      actor: PLAYER,
      target: { kind: 'item', id: WATER },
      contacts: [{ effect: 'grab', prop: { kind: 'item', id: WATER } }],
    });
    const reach = (): string[] => kinds(factory.eventsOf(factory.request('pickUp', isReach)));
    expect(reach()).toEqual(['accepted']);
    expect(factory.last(WATER)).toMatchObject({ inHand: false, onTable: true });
    return { factory, m, reach };
  }

  /**
   * The learner taps the floor: the stage is told to walk them there, which ends what they were
   * doing. The walk itself is the stage's own, and takes the frames it takes.
   */
  async function tapTheFloor(
    factory: WatchedStageFactory,
    at: { readonly x: number; readonly y: number } = FLOOR_AT,
  ): Promise<void> {
    factory.realWalks = true;
    act(() => {
      factory.tap({ kind: 'point', point: at }, at);
    });
    factory.realWalks = false;
    await flush();
  }

  async function giveMamaTheWater(
    factory: WatchedStageFactory,
    m: Awaited<ReturnType<typeof mountHouse>>,
  ): Promise<void> {
    act(() => {
      factory.tap({ kind: 'actor', id: 'mama' });
    });
    await waitFor(async () => {
      await flush();
      expect(m.held()).toBeNull();
    });
    expect(m.step()).not.toBe('q4GiveMamaWater');
    expect(factory.requests.at(-1)).toMatchObject({
      action: 'handOff',
      actor: PLAYER,
      partner: { kind: 'actor', id: 'mama' },
      vessel: { kind: 'item', id: WATER },
    });
    await playUntilSaid(factory, 'handOff', 'ended finished');
    expect(kinds(factory.eventsOf(factory.request('handOff')))).toEqual([
      'accepted',
      'contact handOff',
      'ended finished',
    ]);
    expect(factory.goneFromBoth(WATER)).toEqual([]);
    expect((factory.sightings[JUICE] ?? []).every((s) => s.onTable && !s.inHand)).toBe(true);
    expect(factory.stages).toHaveLength(1);
  }

  it('before the grab: the glass stays on the table, then is put in the hand, and can be given', async () => {
    const { factory, m, reach } = await reachForTheWater();

    await tapTheFloor(factory);
    // The reach ended with no grab. The story still has the water held.
    expect(reach()).toEqual(['accepted', 'ended interrupted superseded']);
    expect(m.step()).toBe('q4GiveMamaWater');
    expect(m.held()).toBe('porch_water_glass_full');
    // The glass is on the table, where the stage draws it: the room does not hide it.
    expect(factory.last(WATER)).toMatchObject({ inHand: false, onTable: true });
    expect(factory.stages[0]?.getHeldPropOwner(WATER)).toBeNull();
    // Nothing is asked of the stage while the learner walks: that would stop them.
    expect(factory.requests).toHaveLength(1);
    act(() => {
      factory.frames(5);
    });
    await flush();
    expect(factory.requests).toHaveLength(1);
    expect(factory.last(WATER)).toMatchObject({ inHand: false, onTable: true });

    // Once they have got there, the stage is asked quietly to show it in the hand.
    await playUntil(factory, () => quietRestores(factory, WATER).length > 0);
    await untilInHand(factory, WATER);
    expect(quietRestores(factory, WATER)).toHaveLength(1);
    expect(factory.requests).toHaveLength(2);
    expect(factory.stages[0]?.getHeldPropOwner(WATER)).toEqual(PLAYER);
    expect(factory.goneFromBoth(WATER)).toEqual([]);
    expect(m.step()).toBe('q4GiveMamaWater');

    await giveMamaTheWater(factory, m);
  });

  it('after the grab: the walk waits for the pick-up to end, and the glass stays in the hand', async () => {
    const { factory, m, reach } = await reachForTheWater();
    await playUntil(factory, () => reach().includes('contact grab'));
    expect(reach()).toEqual(['accepted', 'contact grab']);
    expect(factory.last(WATER)).toMatchObject({ inHand: true, onTable: false });
    const grabbedAt = (factory.sightings[WATER] ?? []).findIndex((s) => s.inHand);

    // A walk now would end the pick-up and the stage would put the glass back on the table. So
    // the tap waits the few frames the pick-up has left, and the learner walks with it in hand.
    factory.realWalks = true;
    act(() => {
      factory.tap({ kind: 'point', point: FLOOR_AT }, FLOOR_AT);
    });
    await flush();
    expect(reach()).toEqual(['accepted', 'contact grab']);
    expect(factory.stages[0]?.getHeldPropOwner(WATER)).toEqual(PLAYER);

    await playUntil(factory, () => reach().includes('ended finished'));
    expect(reach()).toEqual(['accepted', 'contact grab', 'ended finished']);
    act(() => {
      factory.frames(240);
    });
    await flush();
    factory.realWalks = false;
    expect(m.held()).toBe('porch_water_glass_full');

    // In the hand at every moment since the grab: never back on the table, never asked for again.
    const carried = (factory.sightings[WATER] ?? []).slice(grabbedAt);
    expect(carried.length).toBeGreaterThan(240);
    expect(carried.filter((s) => !s.inHand || s.onTable)).toEqual([]);
    expect(factory.requests).toHaveLength(1);
    expect(quietRestores(factory, WATER)).toEqual([]);
    expect(factory.goneFromBoth(WATER)).toEqual([]);

    await giveMamaTheWater(factory, m);
  });

  it('a walk the stage refuses holds nothing up: the glass is put in the hand at once', async () => {
    const { factory, m, reach } = await reachForTheWater();

    await tapTheFloor(factory, NOWHERE_AT);
    expect(reach()).toEqual(['accepted', 'ended interrupted superseded']);
    await untilInHand(factory, WATER);
    expect(quietRestores(factory, WATER)).toHaveLength(1);
    expect(factory.requests).toHaveLength(2);
    expect(factory.goneFromBoth(WATER)).toEqual([]);

    await giveMamaTheWater(factory, m);
  });

  it('given to Mamá before the stage is asked: the hand-over itself takes the glass', async () => {
    const { factory, m, reach } = await reachForTheWater();

    await tapTheFloor(factory);
    expect(reach()).toEqual(['accepted', 'ended interrupted superseded']);
    expect(factory.requests).toHaveLength(1);

    // Still walking, the learner taps Mamá. The water goes from the table to her by their hand.
    await giveMamaTheWater(factory, m);
    expect(quietRestores(factory, WATER)).toEqual([]);
  });

  it('left alone, the pick-up puts the glass in the hand by itself: nothing more is asked', async () => {
    const { factory, m, reach } = await reachForTheWater();
    await playUntil(factory, () => reach().includes('ended finished'));
    expect(reach()).toEqual(['accepted', 'contact grab', 'ended finished']);
    await untilInHand(factory, WATER);
    expect(factory.requests).toHaveLength(1);
    expect(quietRestores(factory, WATER)).toEqual([]);
    expect(factory.goneFromBoth(WATER)).toEqual([]);

    await giveMamaTheWater(factory, m);
  });
});
