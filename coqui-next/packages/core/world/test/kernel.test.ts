import { buyItem, payExpense, tapObject, townItemProgressKey, travelTo, type TownEvent } from '@coqui/contracts';
import { beforeAll, expect, test, vi } from 'vitest';
import { restoreMulberry32 } from '../src/index';
import { FakeClock, loadSpanish, requireValue, testProgress, testWorld } from './support';

let pack: Awaited<ReturnType<typeof loadSpanish>>;
beforeAll(async () => { pack = await loadSpanish(); });

const water = 'item_water';
const shop = { family_house: [water] };

test('synchronous progress notifications wait for the transaction and reentrant public writes fail', async () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  let notify: (() => void) | undefined;
  vi.spyOn(progress.changes, 'subscribe').mockImplementation((listener) => {
    notify = listener;
    return () => { notify = undefined; };
  });
  const rng = restoreMulberry32(7, 0);
  const world = testWorld(pack, { clock, progress, rng });
  const prompt = world.startListeningChallenge({ targetWordId: water });
  const before = world.state;
  const beforeSave = world.exportSave();
  const originalAnswer = progress.answer.bind(progress);
  vi.spyOn(progress, 'answer').mockImplementation((...args) => {
    const answer = originalAnswer(...args);
    requireValue(notify)();
    requireValue(notify)();
    expect(world.state).toBe(before);
    expect(world.state.activePrompt).toBe(prompt);
    expect(() => world.dispatch({ type: 'walkAway' })).toThrow(/reentrant/i);
    expect(() => world.exportSave()).toThrow(/reentrant/i);
    expect(() => { world.loadSave(beforeSave); }).toThrow(/reentrant/i);
    expect(() => world.familyHouse).toThrow(/reentrant/i);
    expect(() => world.captureCheckpoint()).toThrow(/reentrant/i);
    return answer;
  });

  const changes = vi.fn();
  world.changes.subscribe(changes);
  expect(world.dispatch({ type: 'submitListeningPick', itemId: water })).toMatchObject({ correct: true });
  expect(world.state.activePrompt).toBeNull();
  await Promise.resolve();
  expect(changes).toHaveBeenCalledTimes(1);
  requireValue(notify)();
  await Promise.resolve();
  expect(changes).toHaveBeenCalledTimes(1);
});

test('a thrown command clears the transaction boundary', () => {
  const world = testWorld(pack);
  expect(() => world.startListeningChallenge({ targetWordId: water, optionItemIds: [] })).toThrow(RangeError);
  expect(world.dispatch({ type: 'setQuietMode', enabled: true })).toMatchObject({ reason: 'quiet_mode_on' });
  expect(world.state.quietMode).toBe(true);
});

test('blank expense IDs use the same no-op through either route and preserve the clock', async () => {
  const clock = new FakeClock();
  const world = testWorld(pack, { clock, initialMoney: 10, rng: restoreMulberry32(7, 0) });
  const events: TownEvent[] = [];
  world.events.subscribe((event) => { events.push(event); });
  const before = world.captureCheckpoint();
  clock.now += 86_400_000;
  const direct = world.payExpense({ expenseId: '  ', amount: 1 });
  expect(direct).toEqual({ type: 'townNoOpEvent', reason: 'blank_expense_id' });
  expect(world.dispatch(payExpense('  ', 1))).toEqual(direct);
  expect(world.captureCheckpoint().world).toEqual(before.world);
  await Promise.resolve();
  expect(events).toEqual([direct]);
});

test.each([-1, 0.5, Infinity, NaN, Number.MAX_SAFE_INTEGER + 1])('rejects the raw configured price %s before any effects', (price) => {
  const clock = new FakeClock();
  const world = testWorld(pack, {
    clock, rng: restoreMulberry32(7, 0), initialMoney: 10,
    economyConfig: { itemPrices: { [water]: price }, shopCatalogByBuilding: shop },
  });
  const before = world.captureCheckpoint();
  clock.now += 86_400_000;
  expect(world.dispatch(buyItem(water))).toMatchObject({ reason: 'invalid_price' });
  expect(world.captureCheckpoint()).toEqual({ ...before, nowMs: clock.now });
});

test('buys a zero-price item and rejects unsafe totals, funds and inventory before writes', () => {
  const free = testWorld(pack, {
    initialMoney: 5, economyConfig: { itemPrices: { [water]: 0 }, shopCatalogByBuilding: shop },
  });
  expect(free.dispatch(buyItem(water, Number.MAX_SAFE_INTEGER))).toMatchObject({
    type: 'townInventoryChangedEvent', money: 5,
  });
  const save = free.exportSave();
  expect(free.dispatch(buyItem(water))).toMatchObject({ reason: 'invalid_inventory' });
  expect(free.exportSave()).toEqual(save);

  const costly = testWorld(pack, {
    initialMoney: Number.MAX_SAFE_INTEGER, economyConfig: { defaultItemPrice: 2, shopCatalogByBuilding: shop },
  });
  expect(costly.dispatch(buyItem(water, Number.MAX_SAFE_INTEGER))).toMatchObject({ reason: 'invalid_total_cost' });
  const unsafe = testWorld(pack, { initialMoney: 1.5, economyConfig: { shopCatalogByBuilding: shop } });
  expect(unsafe.dispatch(buyItem(water))).toMatchObject({ reason: 'invalid_balance' });
});

test('an unaffordable purchase breaks consecutive bed taps', () => {
  const world = testWorld(pack, {
    initialMoney: 1, economyConfig: { itemPrices: { [water]: 3 }, shopCatalogByBuilding: shop },
  });
  const bed = tapObject('ta_fh_bedroom_bed');
  world.dispatch(travelTo('family_house', 'family_house_bedroom'));
  expect(world.dispatch(bed)).toMatchObject({ type: 'townObjectReactedEvent' });
  expect(world.dispatch(buyItem(water))).toMatchObject({ reason: 'insufficient_funds' });
  expect(world.dispatch(bed)).toMatchObject({ type: 'townObjectReactedEvent' });
  expect(world.state).toMatchObject({ townDay: 1, money: 1 });
  expect(world.dispatch(bed)).toMatchObject({ type: 'townDayAdvancedEvent', townDay: 2 });
});

test('an otherwise unaffordable purchase can pass out before a charge', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const world = testWorld(pack, {
    clock, progress, initialMoney: 1, rng: restoreMulberry32(7, 0),
    economyConfig: { itemPrices: { [water]: 3 }, shopCatalogByBuilding: shop },
  });
  const key = townItemProgressKey(requireValue(pack.items['item_juice']));
  progress.markMet(key);
  progress.answer(key, 'ear', { ok: false, intro: true });
  world.completeStop({ countsAsNeed: false });
  expect(world.state.timeBlock).toBe('midday');
  expect(world.dispatch(buyItem(water))).toMatchObject({ reason: 'insufficient_funds' });

  clock.now += 6 * 86_400_000;
  expect(world.dispatch(buyItem(water))).toEqual({
    type: 'townDayAdvancedEvent', townDay: 2, timeBlock: 'morning', passedOut: true,
  });
  expect(world.state).toMatchObject({ townDay: 2, timeBlock: 'morning', money: 1 });
  expect(world.stopsCompletedInTownDay).toBe(0);
  expect(world.captureCheckpoint().world.purchasedConsumables).toEqual({});
  expect(world.syncClock()).toBeNull();
});

test('invalid stops preserve the snapshot and return the proper direct and dispatched events', () => {
  const world = testWorld(pack, { initialMoney: Number.MAX_SAFE_INTEGER, rng: restoreMulberry32(7, 0) });
  const unchanged = { type: 'townDayAdvancedEvent', townDay: 1, timeBlock: 'morning', passedOut: false };
  const before = world.captureCheckpoint();
  for (const rewardMoney of [-1, 0.5, Infinity, Number.MAX_SAFE_INTEGER + 1, 1]) {
    expect(world.completeStop({ rewardMoney })).toEqual(unchanged);
    expect(world.dispatch({ type: 'completeStop', rewardMoney })).toMatchObject({ reason: 'invalid_stop_reward' });
  }
  expect(world.completeStop({ stopId: '  ' })).toEqual(unchanged);
  expect(world.dispatch({ type: 'completeStop', stopId: '  ' })).toMatchObject({ reason: 'blank_stop_id' });
  expect(world.captureCheckpoint()).toEqual(before);

  const save = world.exportSave();
  world.loadSave({ ...save, worldFlags: { ...save.worldFlags, 'world.stopsCompletedInTownDay': Number.MAX_SAFE_INTEGER } });
  expect(world.completeStop()).toEqual(unchanged);
  expect(world.dispatch({ type: 'completeStop' })).toMatchObject({ reason: 'invalid_stop_count' });
  expect(world.stopsCompletedInTownDay).toBe(Number.MAX_SAFE_INTEGER);
});

test('pass-out leaves the stop ID available, anonymous stops can repeat, and load starts a new stop session', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const world = testWorld(pack, { clock, progress, initialMoney: 20 });
  const key = townItemProgressKey(requireValue(pack.items['item_juice']));
  progress.markMet(key);
  progress.answer(key, 'ear', { ok: false, intro: true });
  clock.now += 6 * 86_400_000;
  const input = { stopId: 'shift', rewardMoney: 2, countsAsNeed: false };

  expect(world.completeStop(input)).toMatchObject({ passedOut: true });
  expect(world.state.money).toBe(20);
  const dispatch = { type: 'completeStop', ...input } as const;
  expect(world.dispatch(dispatch)).toMatchObject({ passedOut: false });
  expect(world.state.money).toBe(22);
  expect(world.dispatch(dispatch)).toMatchObject({ reason: 'duplicate_stop_id' });
  world.completeStop({ countsAsNeed: false });
  world.completeStop({ countsAsNeed: false });
  expect(world.stopsCompletedInTownDay).toBe(3);

  world.loadSave(world.exportSave());
  expect(world.dispatch(dispatch)).toMatchObject({ type: 'townDayAdvancedEvent' });
  expect(world.state.money).toBe(24);
});
