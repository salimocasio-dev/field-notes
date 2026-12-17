import { townItemProgressKey, type TownSave } from '@coqui/contracts';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS as rooms, FAMILY_HOUSE_STEPS, familyHouseBeat, validateFamilyHouseGraph,
  type FamilyHouseInput, type FamilyHouseView, type TownWorldEngine,
} from '../src/index';
import { loadFamilyHouseFixture } from './family-house-fixture';
import { FakeClock, requireValue, testProgress, testWorld } from './support';

let fixture: Awaited<ReturnType<typeof loadFamilyHouseFixture>>;
beforeAll(async () => { fixture = await loadFamilyHouseFixture(); });

type Action = 'prop' | 'npc' | 'door';
const flag = (save: TownSave): unknown => save.worldFlags['quest.family_house'];

function current(world: TownWorldEngine): FamilyHouseView {
  const house = world.familyHouse;
  if (house === null) throw new Error('Expected family house');
  return house;
}

function send(world: TownWorldEngine, input: FamilyHouseInput): void {
  const view = current(world);
  expect(world.dispatchFamilyHouse(view.cue, input), `${view.step}: ${JSON.stringify(input)}`).toBe(true);
}

function play(world: TownWorldEngine): void {
  while (current(world).playback !== null) {
    const { lineKey, clipId } = requireValue(current(world).playback);
    send(world, { kind: 'played', lineKey, clipId });
  }
  expect(current(world).missingBeat).toBeNull();
}

function tap(world: TownWorldEngine, kind: Action, id: string): void {
  send(world, { kind, id });
  play(world);
}

function pick(world: TownWorldEngine, option: 'yes' | 'no'): void {
  send(world, { kind: 'choice', option });
  play(world);
}

function use(world: TownWorldEngine): void {
  send(world, { kind: 'useHeld' });
  play(world);
}

function speak(transcript: string): FamilyHouseInput {
  return { kind: 'speech', result: { alternatives: [transcript], error: null, confidence: 0.95, msToSound: 120 } };
}

describe('V4.1 Family House', () => {
  it('validates every executable step against actual room, turn and MP3 data', { timeout: 15_000 }, () => {
    const { context, questRules, options, pack } = fixture;
    expect(pack.layout.buildings.some(({ id }) => id === 'town_fort')).toBe(false);
    expect(pack.houseTurns?.slots).toHaveLength(14);
    expect(FAMILY_HOUSE_STEPS).toHaveLength(85);
    expect(questRules).toHaveLength(252);
    expect(questRules.every(({ clipId }) => clipId !== null && options.availableRecordings.has(clipId))).toBe(true);
    for (const gender of ['boy', 'girl'] as const) {
      const report = validateFamilyHouseGraph({ ...context, gender, speechEnabled: gender === 'boy' });
      expect(report).toMatchObject({
        ok: true, reachable: FAMILY_HOUSE_STEPS, issues: [], unreachableRequired: [], deadEnds: [],
      });
      expect(report.executableStateCount).toBeGreaterThan(FAMILY_HOUSE_STEPS.length);
    }
  });

  it('reports a missing gendered recording, a disconnected room and missing scripted target', () => {
    const { context } = fixture;
    const missing = familyHouseBeat(context, 'q00_1_u1');
    expect(missing).not.toBeNull();
    const availableRecordings = new Set(context.availableRecordings);
    availableRecordings.delete(requireValue(missing).clipId);
    const muted = validateFamilyHouseGraph({ ...context, availableRecordings });
    expect(muted.issues).toContainEqual({ code: 'missing-beat', step: 'q0SayMami', key: 'q00_1_u1' });
    expect(muted.deadEnds).toContain('q0SayMami');
    expect(muted.unreachableRequired).toContain('q15Done');

    const living = requireValue(context.pack.rooms[rooms.living]);
    const pack = { ...context.pack, rooms: {
      ...context.pack.rooms, [rooms.living]: { ...living, doorways: living.doorways.filter(({ id }) => id !== 'door_to_kitchen') },
    } };
    const disconnected = validateFamilyHouseGraph({ ...context, pack });
    expect(disconnected.deadEnds).toContain('q9EnterKitchen');
    expect(disconnected.unreachableRequired).toContain('q9CheckAbuela');

    const withoutTools = validateFamilyHouseGraph({ ...context, scriptedPropIds: { ...context.scriptedPropIds, [rooms.bathroom]: new Set() } });
    expect(withoutTools.issues).toContainEqual({ code: 'missing-target', step: 'q13WashHands', key: 'bathroom_sink' });
    expect(withoutTools.deadEnds).toContain('q13WashHands');
  });

  it('flags a reachable closed cycle with outgoing edges', () => {
    const { context } = fixture;
    const graph = {
      ...FAMILY_HOUSE_GRAPH,
      q1TapWindow: {
        ...FAMILY_HOUSE_GRAPH.q1TapWindow,
        edges: [{ on: { kind: 'prop', ids: ['porch_shutters'] }, next: 'q1TapDoor' }],
      },
    } as const;
    const report = validateFamilyHouseGraph({ ...context, graph });
    expect(report.deadEnds).toEqual(['q0SayMami', 'q1TapDoor', 'q1TapWindow']);
    expect(report.unreachableRequired).toContain('q15Done');
  });

  it('runs Q00–15 through held actions, room handoffs, branch/retry and one real sleep', { timeout: 15_000 }, () => {
    const { pack, options } = fixture;
    const progress = testProgress();
    let world = testWorld(pack, { progress, familyHouse: options, quietMode: true });
    expect(flag(world.exportSave())).toBeUndefined();
    const doorKey = townItemProgressKey(requireValue(pack.items['item_door']));
    const waterKey = townItemProgressKey(requireValue(pack.items['item_water']));
    const windowKey = townItemProgressKey(requireValue(pack.items['item_window']));
    const firstCue = current(world).cue;
    expect(world.dispatchFamilyHouse(firstCue, { kind: 'played', lineKey: 'q00_1_u1_boy', clipId: 'wrong' })).toBe(false);
    tap(world, 'npc', 'mama');
    expect(progress.isMet(townItemProgressKey(requireValue(pack.items['item_mom'])))).toBe(false);
    expect(world.dispatchFamilyHouse(firstCue, { kind: 'door', id: 'door_to_living' })).toBe(false);
    tap(world, 'prop', 'ta_fh_front_house');
    expect(current(world).step).toBe('q1TapDoor');
    expect(progress.isMet(doorKey)).toBe(false);
    tap(world, 'door', 'door_to_living');
    expect(progress.needsSessionRecheck(doorKey)).toBe(true);
    tap(world, 'prop', 'porch_shutters');
    tap(world, 'npc', 'abuela');
    tap(world, 'prop', 'porch_shutters');
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_living');
    expect(progress.isMet(waterKey)).toBe(false);
    tap(world, 'prop', 'porch_table_juice');
    expect(current(world).step).toBe('q3PickWater1');
    expect(progress.isMet(townItemProgressKey(requireValue(pack.items['item_juice'])))).toBe(false);
    tap(world, 'prop', 'porch_table_water');
    expect(progress.needsSessionRecheck(waterKey)).toBe(true);
    const before = current(world).cue;
    const saved = world.exportSave();
    world = testWorld(pack, { progress, familyHouse: options, initialSave: {
      ...saved, worldFlags: { ...saved.worldFlags, 'other.quest': { keep: true }, 'world.otherFlag': ['preserved'] },
    } });
    expect(world.dispatchFamilyHouse(before, { kind: 'npc', id: 'abuela' })).toBe(false);
    expect(current(world)).toMatchObject({ step: 'q3GiveAbuela1', heldItemId: 'item_water', heldCanDrink: false });
    expect(world.dispatchFamilyHouse(current(world).cue, { kind: 'useHeld' })).toBe(false);
    tap(world, 'npc', 'abuela');
    tap(world, 'prop', 'porch_table_water');
    tap(world, 'npc', 'abuela');
    tap(world, 'prop', 'porch_table_juice');
    tap(world, 'npc', 'abuela');
    tap(world, 'prop', 'porch_table_juice');
    tap(world, 'npc', 'mama');
    tap(world, 'prop', 'porch_table_water');
    tap(world, 'npc', 'mama');
    tap(world, 'prop', 'porch_table_water');
    tap(world, 'prop', 'plant_big_planter');
    tap(world, 'prop', 'plant_small_pot_1');
    tap(world, 'prop', 'porch_table_water');
    tap(world, 'prop', 'plant_small_pot_2');
    tap(world, 'npc', 'abuela');
    use(world);
    pick(world, 'no');
    expect(current(world).step).toBe('q6JuiceOffer');
    send(world, { kind: 'timeout' });
    play(world);
    tap(world, 'prop', 'porch_chair_empty_glass');
    tap(world, 'prop', 'porch_side_table');
    tap(world, 'npc', 'abuela');
    tap(world, 'prop', 'porch_shutters');
    expect(progress.needsSessionRecheck(windowKey)).toBe(false);
    tap(world, 'prop', 'porch_shutters');
    tap(world, 'prop', 'porch_shutters');
    tap(world, 'prop', 'porch_shutters');
    tap(world, 'prop', 'ta_fh_front_house');
    tap(world, 'door', 'door_to_living');
    tap(world, 'npc', 'papa');
    tap(world, 'door', 'door_to_living');
    expect(world.state.currentRoomId).toBe(rooms.front);
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_kitchen');
    tap(world, 'npc', 'abuela');
    pick(world, 'yes');
    tap(world, 'npc', 'abuela');
    use(world);
    pick(world, 'no');
    tap(world, 'prop', 'kitchen_guineo');
    tap(world, 'door', 'door_to_living');
    tap(world, 'npc', 'papa');
    tap(world, 'door', 'door_to_front');
    tap(world, 'prop', 'porch_table_juice');
    tap(world, 'door', 'door_to_living');
    tap(world, 'npc', 'papa');
    tap(world, 'prop', 'living_empty_glass');
    tap(world, 'prop', 'living_table');
    tap(world, 'prop', 'living_chair');
    tap(world, 'prop', 'living_chair');
    tap(world, 'prop', 'living_sofa');
    tap(world, 'door', 'door_to_front');
    tap(world, 'prop', 'porch_table_water');
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_patio');
    tap(world, 'npc', 'hermana');
    tap(world, 'prop', 'patio_flowers');
    pick(world, 'no');
    send(world, { kind: 'timeout' });
    play(world);
    tap(world, 'npc', 'hermana');
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_bathroom');
    tap(world, 'prop', 'bathroom_sink');
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_kitchen');
    tap(world, 'prop', 'kitchen_guineo');
    use(world);
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_front');
    tap(world, 'prop', 'porch_chair_kid');
    tap(world, 'prop', 'ta_fh_front_house');
    tap(world, 'door', 'door_to_living');
    tap(world, 'prop', 'porch_table_juice');
    tap(world, 'prop', 'porch_chair_kid');
    tap(world, 'prop', 'porch_chair_empty_glass');
    use(world);
    tap(world, 'npc', 'abuela');
    send(world, { kind: 'timeout' });
    play(world);
    tap(world, 'door', 'door_to_living');
    expect(world.state.currentRoomId).toBe(rooms.living);
    tap(world, 'prop', 'living_sofa');
    tap(world, 'door', 'door_to_bathroom');
    tap(world, 'prop', 'bathroom_sink');
    tap(world, 'door', 'door_to_living');
    tap(world, 'door', 'door_to_bedroom');
    send(world, { kind: 'prop', id: 'bedroom_bed' });
    const bedtime = world.exportSave();
    world = testWorld(pack, { progress, familyHouse: options, initialSave: bedtime });
    play(world);
    const sleepCue = current(world).cue;
    expect(world.commitFamilyHouseSleep(sleepCue)).toMatchObject({ type: 'townDayAdvancedEvent', townDay: bedtime.townDay + 1 });
    expect(world.commitFamilyHouseSleep(sleepCue)).toBeNull();
    expect(current(world)).toMatchObject({ step: 'q15Done', quest: 15 });
    expect([...current(world).provenNeeds].sort()).toEqual([
      'hungry', 'messy_self', 'messy_thing', 'talk', 'thirst_juice', 'thirst_water', 'tired',
    ]);
    expect(current(world).completedQuests).toHaveLength(16);
    expect(world.exportSave().worldFlags['other.quest']).toEqual({ keep: true });
    expect(world.exportSave().worldFlags['world.otherFlag']).toEqual(['preserved']);
    expect(progress.word(waterKey)?.mouth.n).toBe(0);
    expect(testWorld(pack, { progress, familyHouse: options, initialSave: world.exportSave() }).familyHouse?.step).toBe('q15Done');
  });

  it('records an assisted house check as a miss and restarts its teaching interval across saves', () => {
    const { pack, options } = fixture;
    const clock = new FakeClock();
    const progress = testProgress(clock);
    const key = townItemProgressKey(requireValue(pack.items['item_window']));
    progress.markMet(key);
    const base = testWorld(pack, { clock, progress }).exportSave();
    const world = testWorld(pack, { clock, progress, familyHouse: options, initialSave: {
      ...base, worldFlags: { ...base.worldFlags, 'quest.family_house': {
        questNumber: 7, scriptState: { scriptVersion: 4, step: 'q7CheckVentana' },
        taughtLedger: { [key]: { quest: 1, atMs: clock.now } },
      } },
    } });
    play(world);
    tap(world, 'door', 'door_to_living');
    expect(progress.word(key)?.ear.n).toBe(0);
    const resumed = testWorld(pack, { clock, progress, familyHouse: options, initialSave: world.exportSave() });
    tap(resumed, 'prop', 'porch_shutters');
    expect(current(resumed).step).toBe('q7CloseWindow');
    expect(progress.word(key)?.ear).toMatchObject({ n: 1, bien: 0, fallos: 1 });
    expect(progress.needsSessionRecheck(key)).toBe(true);
    expect(flag(resumed.exportSave())).toMatchObject({ taughtLedger: { [key]: { quest: 7, atMs: clock.now } } });
  });

  it('resumes a pending kitchen choice after a pass-out without trapping the player at the front door', () => {
    const { pack, options } = fixture;
    const clock = new FakeClock();
    const progress = testProgress(clock);
    const key = townItemProgressKey(requireValue(pack.items['item_juice']));
    progress.markMet(key);
    progress.answer(key, 'ear', { ok: false, intro: true });
    const base = testWorld(pack, { clock, progress }).exportSave();
    const world = testWorld(pack, { clock, progress, familyHouse: options, initialSave: {
      ...base, currentRoomId: rooms.kitchen,
      worldFlags: { ...base.worldFlags, 'quest.family_house': {
        questNumber: 9, scriptState: { scriptVersion: 4, step: 'q9HungryChoice' },
      } },
    } });
    play(world);
    expect(current(world).choices).toEqual(['yes', 'no']);
    const saved = world.exportSave();
    clock.now += 6 * 86_400_000;
    const resumed = testWorld(pack, { clock, progress, familyHouse: options, initialSave: saved });
    expect(resumed.state).toMatchObject({ townDay: saved.townDay + 1, slumpTier: 'passedOut' });
    pick(resumed, 'yes');
    expect(current(resumed)).toMatchObject({ room: rooms.kitchen, step: 'q9TakeGuineo' });
  });

  it('opens Q00 speech only after its model and gives zero SRS credit for the tutorial', () => {
    const { pack, options } = fixture;
    const progress = testProgress();
    const world = testWorld(pack, { progress, familyHouse: { ...options, speechAvailable: true } });
    const item = requireValue(pack.items['item_mom']);
    send(world, { kind: 'npc', id: 'mama' });
    expect(world.dispatchFamilyHouse(current(world).cue, speak(item.lemma))).toBe(false);
    play(world);
    expect(current(world).canSpeak).toBe(true);
    send(world, speak('unrelated'));
    play(world);
    expect(current(world).step).toBe('q0SayMami');
    send(world, speak(item.lemma));
    play(world);
    expect(current(world).step).toBe('q1TapDoor');
    expect(progress.word(townItemProgressKey(item))?.mouth.n ?? 0).toBe(0);
  });

  it('binds a restored live turn to its slot and invalidates capture when quiet mode begins', () => {
    const { pack, options } = fixture;
    const clock = new FakeClock();
    const progress = testProgress(clock);
    const item = requireValue(pack.items['phrase_hello']);
    const key = townItemProgressKey(item);
    progress.markMet(key);
    progress.answer(key, 'mouth', { ok: true });
    clock.now += 24 * 60 * 60 * 1000;
    expect(progress.needsSessionRecheck(key)).toBe(true);
    const base = testWorld(pack, { clock, progress }).exportSave();
    const saved: TownSave = {
      ...base,
      worldFlags: {
        ...base.worldFlags,
        'quest.family_house': {
          questNumber: 1, scriptState: {
            scriptVersion: 4, step: 'q1MeetAbuela', firstHouseVisitDone: true, lap: 2,
            lapRunning: true, lapPlan: ['S01'],
          },
        },
      },
    };
    const world = testWorld(pack, { clock, progress, familyHouse: { ...options, speechAvailable: true }, initialSave: saved });
    tap(world, 'npc', 'abuela');
    const live = current(world);
    expect(live.canSpeak).toBe(true);
    send(world, speak(item.lemma));
    play(world);
    expect(current(world).step).toBe('q1TapWindowAgain');
    expect(progress.word(key)?.mouth.n).toBe(2);
    expect(progress.needsSessionRecheck(key)).toBe(true);
    expect(world.dispatchFamilyHouse(live.cue, speak(item.lemma))).toBe(false);
    expect(progress.word(key)?.mouth.n).toBe(2);

    world.loadSave(saved);
    tap(world, 'npc', 'abuela');
    const aborted = current(world);
    world.setQuietMode(true);
    expect(world.dispatchFamilyHouse(aborted.cue, speak(item.lemma))).toBe(false);
    play(world);
    expect(current(world).step).toBe('q1TapWindowAgain');
    expect(progress.word(key)?.mouth.n).toBe(2);
  });
});
