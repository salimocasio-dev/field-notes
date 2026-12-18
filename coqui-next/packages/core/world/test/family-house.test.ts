import { slotForStep, townItemProgressKey, type TownSave } from '@coqui/contracts';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import {
  activeFamilyHouseDoorTarget, FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS as rooms, FAMILY_HOUSE_STEPS,
  familyHouseBeat, initialFamilyHouseState, reduceFamilyHouse, validateFamilyHouseGraph,
  type FamilyHouseInput, type FamilyHouseStep, type FamilyHouseView, type TownWorldEngine,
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

function resumeAt(
  step: FamilyHouseStep, scriptState: Readonly<Record<string, unknown>> = {},
  room = FAMILY_HOUSE_GRAPH[step].room, options: Parameters<typeof testWorld>[1] = {},
): TownWorldEngine {
  const world = testWorld(fixture.pack, { familyHouse: fixture.options, quietMode: true, ...options });
  const base = world.exportSave();
  world.loadSave({ ...base, currentRoomId: room, worldFlags: {
    ...base.worldFlags, 'quest.family_house': { scriptState: { step, ...scriptState } },
  } });
  return world;
}

describe('Family House prompt interruptions', () => {
  it.each(['q01_1_u1', 'q01_1_u2'])('takes the Q1 door tap during %s in the live session', (lineKey) => {
    const world = testWorld(fixture.pack, { familyHouse: fixture.options, quietMode: true });
    send(world, { kind: 'npc', id: 'mama' });
    while (current(world).playback?.lineKey !== lineKey) {
      send(world, { kind: 'played', ...requireValue(current(world).playback) });
    }
    const prompt = current(world);
    expect(prompt).toMatchObject({ step: 'q1TapDoor', doorTarget: 'door_to_living' });
    expect(world.dispatchFamilyHouse(prompt.cue, { kind: 'prop', id: 'ta_fh_front_house' })).toBe(false);
    expect(world.dispatchFamilyHouse(prompt.cue, { kind: 'timeout' })).toBe(false);
    expect(current(world).cue).toBe(prompt.cue);

    send(world, { kind: 'door', id: 'door_to_living' });
    expect(current(world)).toMatchObject({ step: 'q1TapWindow', doorTarget: null, playback: { lineKey: 'q01_1_u3' } });
    const oldPlayed: FamilyHouseInput = { kind: 'played', ...requireValue(prompt.playback) };
    expect(world.dispatchFamilyHouse(prompt.cue, oldPlayed)).toBe(false);
    expect(world.dispatchFamilyHouse(current(world).cue, oldPlayed)).toBe(false);
    send(world, { kind: 'prop', id: 'porch_shutters' });
    expect(current(world)).toMatchObject({ step: 'q1MeetAbuela', playback: { lineKey: 'q01_2_u2' } });
    send(world, { kind: 'npc', id: 'abuela' });
    expect(current(world).provenNeeds).toContain('talk');
    play(world);
    expect(current(world)).toMatchObject({ step: 'q1TapWindowAgain', playback: null });
  });

  it('leaves natural playback and the same-room door target available through both Q1 clips', () => {
    const world = resumeAt('q1TapDoor');
    for (const lineKey of ['q01_1_u1', 'q01_1_u2']) {
      const view = current(world);
      const playback = requireValue(view.playback);
      expect(view).toMatchObject({ doorTarget: 'door_to_living', playback: { lineKey } });
      expect(world.dispatchFamilyHouse(view.cue, { kind: 'played', lineKey, clipId: 'wrong' })).toBe(false);
      send(world, { kind: 'played', ...playback });
    }
    expect(current(world)).toMatchObject({ step: 'q1TapDoor', doorTarget: 'door_to_living', playback: null });
    tap(world, 'door', 'door_to_living');
    expect(current(world)).toMatchObject({ step: 'q1TapWindow', playback: null });
  });

  it('credits the door to Q1 when a quiet Q0 greeting is still playing', () => {
    const world = testWorld(fixture.pack, { familyHouse: fixture.options, quietMode: true });
    const doorKey = townItemProgressKey(requireValue(fixture.pack.items['item_door']));
    send(world, { kind: 'npc', id: 'mama' });
    expect(current(world).step).toBe('q0SayMami');
    send(world, { kind: 'door', id: 'door_to_living' });
    expect(current(world).step).toBe('q1TapWindow');
    expect(flag(world.exportSave())).toMatchObject({ taughtLedger: { [doorKey]: { quest: 1 } } });
  });

  it('carries teaching from settlement into the accepted tap and ignores a replay after settlement', () => {
    const graph = { ...FAMILY_HOUSE_GRAPH, q0SayMami: {
      ...FAMILY_HOUSE_GRAPH.q0SayMami,
      edges: [{ on: { kind: 'finish' }, from: 'resolve', next: 'q1TapDoor', met: ['item_mom'] }],
    } } as const;
    const context = { ...fixture.context, graph };
    const state = { ...initialFamilyHouseState(), phase: 'resolve', beats: ['q00_1_u1'] } as const;
    expect(reduceFamilyHouse(context, state, { kind: 'prop', id: 'ta_fh_front_house' })).toBeNull();
    expect(reduceFamilyHouse(context, state, { kind: 'door', id: 'door_to_living' })).toMatchObject({
      actionStep: 'q1TapDoor', met: ['item_mom', 'item_door', 'verb_knock'], state: { step: 'q1TapWindow' },
    });
  });

  it('keeps Q2 door taps in the same room and only targets the door in the matching phase', () => {
    const world = resumeAt('q2OpenDoor');
    for (const step of ['q2OpenDoor', 'q2CloseDoor']) {
      expect(current(world)).toMatchObject({ step, room: rooms.front, doorTarget: 'door_to_living' });
      expect(current(world).playback).not.toBeNull();
      send(world, { kind: 'door', id: 'door_to_living' });
    }
    expect(current(world)).toMatchObject({ step: 'q3PickWater1', room: rooms.front, doorTarget: null });

    const resolving = resumeAt('q15CheckAbre', { porchDoor: 'open' });
    expect(current(resolving)).toMatchObject({ doorTarget: null, playback: { lineKey: 'q15_1_u2' } });
  });

  it('uses the supplied graph for a door edge and checks that edge’s phase and conditions', () => {
    const state = { ...initialFamilyHouseState(), step: 'q1TapDoor', beats: ['q01_1_u1'] } as const;
    const graph = { ...FAMILY_HOUSE_GRAPH, q1TapDoor: {
      ...FAMILY_HOUSE_GRAPH.q1TapDoor,
      edges: [{ on: { kind: 'door', ids: ['door_to_living'] }, from: 'settle', when: { porchDoor: 'open' } }],
    } } as const;
    const context = { ...fixture.context, graph };
    expect(activeFamilyHouseDoorTarget(context, state)).toBeNull();
    expect(activeFamilyHouseDoorTarget(context, { ...state, phase: 'settle' })).toBeNull();
    expect(activeFamilyHouseDoorTarget(context, { ...state, phase: 'settle', fields: { porchDoor: 'open' } })).toBe('door_to_living');
  });

  it.each([
    ['q3PickWater1', 'porch_table_water', 'q3GiveAbuela1', 'item_water'],
    ['q4PickJuice', 'porch_table_juice', 'q4GiveAbuela', 'item_juice'],
  ] as const)('picks up the requested drink during %s and discards a wrong drink', (step, prop, next, held) => {
    const world = resumeAt(step);
    const prompt = current(world);
    const wrong = prop === 'porch_table_water' ? 'porch_table_juice' : 'porch_table_water';
    expect(prompt.playback).not.toBeNull();
    expect(world.dispatchFamilyHouse(prompt.cue, { kind: 'prop', id: wrong })).toBe(false);
    expect(current(world)).toEqual(prompt);
    send(world, { kind: 'prop', id: prop });
    expect(current(world)).toMatchObject({ step: next, heldItemId: held });
  });

  it('waters the planter and accepts a same-step glass pickup while its prompt is playing', () => {
    const garden = resumeAt('q5WaterBig', { heldItemId: 'item_water' });
    expect(current(garden).playback).not.toBeNull();
    send(garden, { kind: 'prop', id: 'plant_big_planter' });
    expect(current(garden)).toMatchObject({ step: 'q5TapSmall', heldItemId: null });
    expect(flag(garden.exportSave())).toMatchObject({ scriptState: { plantBig: 'watered' } });

    const living = resumeAt('q11NeedMessy');
    expect(current(living).playback).not.toBeNull();
    send(living, { kind: 'prop', id: 'living_empty_glass' });
    expect(current(living)).toMatchObject({ step: 'q11NeedMessy', heldItemId: 'item_drinking_glass', playback: null });
  });

  it.each([{ kind: 'choice', option: 'yes' }, { kind: 'npc', id: 'abuela' }] as const)(
    'accepts $kind during an elige intro, credits its slot, then accepts useHeld during the reply', (input) => {
      const slot = requireValue(slotForStep(fixture.context.houseTurns, 'q6JuiceOffer'));
      const world = resumeAt('q6JuiceOffer', { lap: 2, lapPlan: [slot.id] });
      expect(current(world)).toMatchObject({ choices: [], playback: { beat: 'q06_4_u1' } });
      send(world, input);
      expect(current(world)).toMatchObject({ step: 'q6DrinkJuice', heldCanDrink: true, heldItemId: 'item_juice' });
      expect(current(world).playback).not.toBeNull();
      expect(flag(world.exportSave())).toMatchObject({ scriptState: { lapServed: [slot.id], roundServed: [slot.id] } });
      send(world, { kind: 'useHeld' });
      expect(current(world)).toMatchObject({ step: 'q7PickGlass', heldItemId: null, playback: { beat: 'q06_5_u1' } });
    },
  );

  it('does not skip through a future turn or interrupt an active speech model', () => {
    const { pack, options } = fixture;
    const quiet = testWorld(pack, { familyHouse: options, quietMode: true });
    send(quiet, { kind: 'npc', id: 'mama' });
    const greeting = current(quiet);
    expect(quiet.dispatchFamilyHouse(greeting.cue, { kind: 'prop', id: 'porch_shutters' })).toBe(false);
    expect(current(quiet)).toEqual(greeting);

    const world = testWorld(pack, { familyHouse: { ...options, speechAvailable: true } });
    send(world, { kind: 'npc', id: 'mama' });
    for (const lineKey of ['q00_1_u1_boy', 'q00_1_u2']) {
      const prompt = current(world);
      expect(prompt.playback?.lineKey).toBe(lineKey);
      const invalid: FamilyHouseInput[] = [
        { kind: 'door', id: 'door_to_living' }, { kind: 'timeout' }, { kind: 'speechUnavailable' },
        speak(requireValue(pack.items['item_mom']).lemma),
      ];
      for (const input of invalid) expect(world.dispatchFamilyHouse(prompt.cue, input)).toBe(false);
      expect(current(world)).toEqual(prompt);
      send(world, { kind: 'played', ...requireValue(prompt.playback) });
    }
    expect(current(world)).toMatchObject({ step: 'q0SayMami', canSpeak: true });

    const slot = requireValue(slotForStep(options.houseTurns, 'q6JuiceOffer'));
    const context = { ...fixture.context, speechEnabled: true, canSpeak: () => true };
    const activeElige = { ...initialFamilyHouseState(), step: 'q6JuiceOffer', phase: 'turn', beats: ['q06_4_u1'],
      fields: { firstHouseVisitDone: true, lapPlan: [slot.id] } } as const;
    expect(reduceFamilyHouse(context, activeElige, { kind: 'npc', id: 'abuela' })).toBeNull();
  });

  it('keeps the prompt intact for a wrong travel door and advances through a valid cross-room target', () => {
    const world = resumeAt('q10GoFrontJuice', {}, rooms.kitchen);
    expect(current(world)).toMatchObject({ doorTarget: 'door_to_living', playback: { lineKey: 'q10_3_u1' } });
    send(world, { kind: 'door', id: 'door_to_living' });
    expect(current(world)).toMatchObject({ step: 'q10GoFrontJuice', room: rooms.living, doorTarget: 'door_to_front' });

    const living = resumeAt('q10GoFrontJuice', {}, rooms.living);
    const prompt = current(living);
    expect(living.dispatchFamilyHouse(prompt.cue, { kind: 'door', id: 'door_to_kitchen' })).toBe(false);
    expect(current(living)).toEqual(prompt);
    send(living, { kind: 'door', id: 'door_to_front' });
    expect(current(living)).toMatchObject({ step: 'q10GoFrontJuice', room: rooms.front, doorTarget: null, playback: null });
  });

  it('draws patio entropy once for a pending final hop and ignores a wrong ball during its prompt', () => {
    const rng = { next: vi.fn(() => 0.5) };
    const world = resumeAt('q12GoPatio', { heldItemId: 'item_water' }, rooms.front, { rng });
    rng.next.mockClear();
    send(world, { kind: 'door', id: 'door_to_living' });
    expect(rng.next).not.toHaveBeenCalled();
    const atLiving = resumeAt('q12GoPatio', { heldItemId: 'item_water' }, rooms.living, { rng });
    rng.next.mockClear();
    const prompt = current(atLiving);
    expect(prompt).toMatchObject({ doorTarget: 'door_to_patio', playback: { lineKey: 'q12_2_u1' } });
    expect(atLiving.dispatchFamilyHouse(prompt.cue, { kind: 'door', id: 'door_to_kitchen' })).toBe(false);
    expect(rng.next).not.toHaveBeenCalled();
    rng.next.mockReturnValueOnce(0.99).mockReturnValueOnce(0.25);
    send(atLiving, { kind: 'door', id: 'door_to_patio' });
    expect(rng.next).toHaveBeenCalledTimes(2);
    expect(current(atLiving)).toMatchObject({ step: 'q12MeetSofia', room: rooms.patio, doorTarget: null });
    expect(flag(atLiving.exportSave())).toMatchObject({ scriptState: { q12Draw: 'PP', patioBallsSwapped: true } });

    const resolved = resumeAt('q12GoPatio', { headlessPhase: 'resolve' }, rooms.living, { rng });
    rng.next.mockClear();
    expect(resolved.dispatchFamilyHouse(current(resolved).cue, { kind: 'door', id: 'door_to_patio' })).toBe(false);
    expect(rng.next).not.toHaveBeenCalled();

    const { context } = fixture;
    const ball = { ...initialFamilyHouseState(rooms.patio), step: 'q12Ball1', beats: ['q12_6_u2'], fields: { q12Draw: 'PP' } } as const;
    expect(reduceFamilyHouse(context, ball, { kind: 'prop', id: 'patio_ball_big' })).toBeNull();
    expect(reduceFamilyHouse(context, ball, { kind: 'prop', id: 'patio_ball_small' })).toMatchObject({
      state: { step: 'q12Ball2', beats: ['q12_6_u4', 'q12_7_u2'] }, check: { itemId: 'adj_small', passed: true },
    });
  });
});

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
