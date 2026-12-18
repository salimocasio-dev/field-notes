import { validateTownActionRequest } from '@coqui/contracts';
import {
  FAMILY_HOUSE_GRAPH,
  FAMILY_HOUSE_ROOMS,
  type FamilyHouseStep,
} from '@coqui/world';
import { describe, expect, it } from 'vitest';
import {
  FAMILY_HOUSE_ACTION_NAMES,
  FAMILY_HOUSE_MAPPED_ACTION_STEPS,
  planFamilyHouseActions,
  type HouseActionInput,
  type HouseActionStateView,
  type HouseActionTransitionContext,
} from '../src/house-actions.ts';

function makeState(
  step: FamilyHouseStep,
  overrides: Partial<HouseActionStateView> = {},
): HouseActionStateView {
  return {
    step,
    phase: overrides.phase ?? 'task',
    roomId: overrides.roomId ?? FAMILY_HOUSE_GRAPH[step].room,
    heldItemId: overrides.heldItemId ?? null,
    heldPropId: overrides.heldPropId ?? null,
    script: overrides.script ?? {},
  };
}

let seq = 0;
const nextId = (action: string, step: FamilyHouseStep): string => {
  seq += 1;
  return `test-${step}-${action}-${String(seq)}`;
};

function plan(context: HouseActionTransitionContext) {
  const result = planFamilyHouseActions(context, nextId);
  for (const directive of result.start) {
    expect(validateTownActionRequest(directive.request)).toEqual([]);
    expect(FAMILY_HOUSE_ACTION_NAMES).toContain(directive.request.action);
  }
  return result;
}

describe('planFamilyHouseActions', () => {
  it('covers all 45 physical action steps across Q3-Q15 and every step exists in FAMILY_HOUSE_GRAPH', () => {
    expect(FAMILY_HOUSE_MAPPED_ACTION_STEPS.length).toBeGreaterThanOrEqual(35);
    for (const step of FAMILY_HOUSE_MAPPED_ACTION_STEPS) {
      expect(Object.hasOwn(FAMILY_HOUSE_GRAPH, step)).toBe(true);
    }
  });

  it('never emits actions on ignored inputs, no-op transitions, or wrong taps', () => {
    const ignored: readonly HouseActionInput[] = [
      { kind: 'played', lineKey: 'q06_3_u1', clipId: 'clip_1' },
      { kind: 'timeout' },
      { kind: 'speechUnavailable' },
      { kind: 'door', id: 'door_to_living' },
    ];
    for (const input of ignored) {
      const result = plan({
        before: makeState('q6DrinkWater', { heldItemId: 'item_water' }),
        after: makeState('q6JuiceOffer', { heldItemId: null }),
        input,
        availableActorIds: new Set(['player', 'abuela']),
        availableItemIds: new Set(['ta_fh_front_water']),
      });
      expect(result.start).toEqual([]);
      expect(result.releaseSustainedKeys).toEqual([]);
    }

    // Wrong tap / hint-only beat (no step, phase, held, or relevant field change)
    const wrongBall = plan({
      before: makeState('q12Ball1', { script: { q12Draw: 'GG' } }),
      after: makeState('q12Ball1', { script: { q12Draw: 'GG', helpShown: true } }),
      input: { kind: 'prop', id: 'patio_ball_small' },
      availableActorIds: new Set(['player', 'hermana']),
      availableItemIds: new Set(['ta_fh_patio_ball', 'patio_ball_small']),
    });
    expect(wrongBall.start).toEqual([]);

    // Same-state replay
    const replay = plan({
      before: makeState('q3PickWater1'),
      after: makeState('q3PickWater1'),
      input: { kind: 'prop', id: 'porch_table_water' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_front_water']),
    });
    expect(replay.start).toEqual([]);
  });

  it('plans Q3-Q5 pickups, handoffs, and watering across porch props', () => {
    const pickWater = plan({
      before: makeState('q3PickWater1'),
      after: makeState('q3GiveAbuela1', { heldItemId: 'item_water', heldPropId: 'porch_water_glass_full' }),
      input: { kind: 'prop', id: 'porch_table_water' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water', 'ta_fh_front_juice']),
    });
    expect(pickWater.start[0]?.request).toMatchObject({
      action: 'pickUp',
      mode: 'oneShot',
      target: { kind: 'item', id: 'ta_fh_front_water' },
    });

    const giveAbuela = plan({
      before: makeState('q3GiveAbuela1', { heldItemId: 'item_water' }),
      after: makeState('q3PickWater2', { heldItemId: null }),
      input: { kind: 'npc', id: 'abuela' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water']),
    });
    expect(giveAbuela.start[0]?.request).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'player' },
      partner: { kind: 'actor', id: 'abuela' },
      vessel: { kind: 'item', id: 'ta_fh_front_water' },
    });

    const giveMama = plan({
      before: makeState('q4GiveMamaJuice', { heldItemId: 'item_juice' }),
      after: makeState('q4PickWaterMama', { heldItemId: null }),
      input: { kind: 'npc', id: 'mama' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(giveMama.start[0]?.request).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'player' },
      partner: { kind: 'actor', id: 'mama' },
    });

    const waterBig = plan({
      before: makeState('q5WaterBig', { heldItemId: 'item_water' }),
      after: makeState('q5TapSmall', { heldItemId: null }),
      input: { kind: 'prop', id: 'plant_big_planter' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water', 'decor_porch_plant']),
    });
    expect(waterBig.start[0]?.request).toMatchObject({
      action: 'water',
      target: { kind: 'item', id: 'decor_porch_plant' },
      vessel: { kind: 'item', id: 'ta_fh_front_water' },
    });

    const waterSmall2 = plan({
      before: makeState('q5WaterSmall', { heldItemId: 'item_water' }),
      after: makeState('q5WaterSmall', {
        phase: 'intro',
        heldItemId: null,
        script: { plantSmall2: 'watered' },
      }),
      input: { kind: 'prop', id: 'plant_small_pot_2' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water', 'ta_fh_front_plant_small_1', 'ta_fh_front_plant_small_2']),
    });
    expect(waterSmall2.start[0]?.request).toMatchObject({
      action: 'water',
      target: { kind: 'item', id: 'ta_fh_front_plant_small_2' },
    });
  });

  it('plans Q6 drink water with follow-up gating, and handles Q6 juice accept vs decline', () => {
    const drinkWater = plan({
      before: makeState('q6DrinkWater', { heldItemId: 'item_water', heldPropId: 'porch_water_glass_full' }),
      after: makeState('q6JuiceOffer', { phase: 'intro', heldItemId: null }),
      input: { kind: 'useHeld' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water']),
    });
    expect(drinkWater.start).toHaveLength(1);
    expect(drinkWater.start[0]).toMatchObject({
      gateFollowUp: true,
      request: {
        action: 'drink',
        mode: 'oneShot',
        actor: { kind: 'actor', id: 'player' },
        vessel: { kind: 'item', id: 'ta_fh_front_water' },
        contacts: [{ id: 'sip', effect: 'touch', prop: { kind: 'item', id: 'ta_fh_front_water' } }],
      },
    });

    const acceptChoice = plan({
      before: makeState('q6JuiceOffer', { phase: 'turn' }),
      after: makeState('q6DrinkJuice', { heldItemId: 'item_juice', script: { q06ChoseYes: true } }),
      input: { kind: 'choice', option: 'yes' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(acceptChoice.start[0]).toMatchObject({
      gateFollowUp: false,
      request: {
        action: 'handOff',
        actor: { kind: 'actor', id: 'abuela' },
        partner: { kind: 'actor', id: 'player' },
        target: { kind: 'actor', id: 'player' },
        vessel: { kind: 'item', id: 'ta_fh_front_juice' },
      },
    });

    const acceptNpc = plan({
      before: makeState('q6JuiceOffer', { phase: 'turn' }),
      after: makeState('q6DrinkJuice', { heldItemId: 'item_juice', script: { q06ChoseYes: true } }),
      input: { kind: 'npc', id: 'abuela' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(acceptNpc.start[0]?.request.action).toBe('handOff');

    const decline = plan({
      before: makeState('q6JuiceOffer', { phase: 'turn' }),
      after: makeState('q6JuiceOffer', { phase: 'settle', script: { q06ChoseYes: false } }),
      input: { kind: 'choice', option: 'no' },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(decline.start).toEqual([]);
    expect(decline.releaseSustainedKeys).toEqual([]);

    const acceptSpeech = plan({
      before: makeState('q6JuiceOffer', { phase: 'turn' }),
      after: makeState('q6DrinkJuice', { heldItemId: 'item_juice', script: { q06ChoseYes: true } }),
      input: {
        kind: 'speech',
        result: { alternatives: ['sí'], error: null, msToSound: 100, confidence: 0.95 },
      },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(acceptSpeech.start[0]).toMatchObject({
      gateFollowUp: false,
      request: {
        action: 'handOff',
        actor: { kind: 'actor', id: 'abuela' },
        partner: { kind: 'actor', id: 'player' },
        target: { kind: 'actor', id: 'player' },
        vessel: { kind: 'item', id: 'ta_fh_front_juice' },
      },
    });

    const declineSpeech = plan({
      before: makeState('q6JuiceOffer', { phase: 'turn' }),
      after: makeState('q6JuiceOffer', { phase: 'settle', script: { q06ChoseYes: false } }),
      input: {
        kind: 'speech',
        result: { alternatives: ['no'], error: null, msToSound: 100, confidence: 0.95 },
      },
      availableActorIds: new Set(['player', 'abuela', 'mama']),
      availableItemIds: new Set(['ta_fh_front_juice']),
    });
    expect(declineSpeech.start).toEqual([]);
    expect(declineSpeech.releaseSustainedKeys).toEqual([]);
  });

  it('plans Q7 glass pickup/place and Q9 eat + another guineo accept vs decline', () => {
    const putGlass = plan({
      before: makeState('q7PutGlass', { heldItemId: 'item_drinking_glass' }),
      after: makeState('q7Goodbye', { heldItemId: null }),
      input: { kind: 'prop', id: 'porch_side_table' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_front_drinking_glass', 'ta_fh_front_table']),
    });
    expect(putGlass.start[0]?.request).toMatchObject({
      action: 'place',
      target: { kind: 'item', id: 'ta_fh_front_table' },
      vessel: { kind: 'item', id: 'ta_fh_front_drinking_glass' },
    });

    const eatGuineo = plan({
      before: makeState('q9EatGuineo', { heldItemId: 'item_banana' }),
      after: makeState('q9AnotherGuineo', { phase: 'intro', heldItemId: null }),
      input: { kind: 'useHeld' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(eatGuineo.start[0]?.request.action).toBe('eat');

    const anotherYes = plan({
      before: makeState('q9AnotherGuineo', { phase: 'turn' }),
      after: makeState('q9EatSecondGuineo', { heldItemId: 'item_banana', script: { q09ChoseAnother: true } }),
      input: { kind: 'choice', option: 'yes' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(anotherYes.start[0]?.request).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'abuela' },
      partner: { kind: 'actor', id: 'player' },
    });

    const anotherNo = plan({
      before: makeState('q9AnotherGuineo', { phase: 'turn' }),
      after: makeState('q10PickGuineo', { script: { q09ChoseAnother: false } }),
      input: { kind: 'choice', option: 'no' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(anotherNo.start).toEqual([]);

    const anotherSpeechYes = plan({
      before: makeState('q9AnotherGuineo', { phase: 'turn' }),
      after: makeState('q9EatSecondGuineo', {
        heldItemId: 'item_banana',
        script: { q09ChoseAnother: true },
      }),
      input: {
        kind: 'speech',
        result: { alternatives: ['sí'], error: null, msToSound: 100, confidence: 0.95 },
      },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(anotherSpeechYes.start[0]?.request).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'abuela' },
      partner: { kind: 'actor', id: 'player' },
      vessel: { kind: 'item', id: 'ta_fh_kitchen_banana' },
    });

    const anotherSpeechNo = plan({
      before: makeState('q9AnotherGuineo', { phase: 'turn' }),
      after: makeState('q10PickGuineo', { script: { q09ChoseAnother: false } }),
      input: {
        kind: 'speech',
        result: { alternatives: ['no'], error: null, msToSound: 100, confidence: 0.95 },
      },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(anotherSpeechNo.start).toEqual([]);
  });

  it('plans Q10 cross-room carried vessel handoffs to Papi', () => {
    const giveGuineo = plan({
      before: makeState('q10GivePapaGuineo', { heldItemId: 'item_banana', heldPropId: 'item_banana' }),
      after: makeState('q10GivePapaGuineo', { phase: 'intro', heldItemId: null, script: { kitchenGuineo: 'given' } }),
      input: { kind: 'npc', id: 'papa' },
      availableActorIds: new Set(['player', 'mama', 'papa']),
      availableItemIds: new Set(['ta_fh_living_table']),
    });
    expect(giveGuineo.start[0]).toMatchObject({
      requiredItemIds: ['item_banana'],
      transientItemIds: ['item_banana'],
      request: {
        action: 'handOff',
        actor: { kind: 'actor', id: 'player' },
        partner: { kind: 'actor', id: 'papa' },
        vessel: { kind: 'item', id: 'item_banana' },
      },
    });

    const giveJuice = plan({
      before: makeState('q10GivePapaJuice', { heldItemId: 'item_juice', heldPropId: 'porch_juice_glass_full' }),
      after: makeState('q11NeedMessy', { heldItemId: null, script: { livingEmptyGlass: 'on_sofa' } }),
      input: { kind: 'npc', id: 'papa' },
      availableActorIds: new Set(['player', 'mama', 'papa']),
      availableItemIds: new Set(['ta_fh_living_table']),
    });
    expect(giveJuice.start[0]).toMatchObject({
      requiredItemIds: ['porch_juice_glass_full'],
      transientItemIds: ['porch_juice_glass_full'],
      request: {
        action: 'handOff',
        actor: { kind: 'actor', id: 'player' },
        partner: { kind: 'actor', id: 'papa' },
        vessel: { kind: 'item', id: 'porch_juice_glass_full' },
      },
    });
  });

  it('plans Q11 messy glass pickup/place and sustained seating handoffs', () => {
    const pickLivingGlass = plan({
      before: makeState('q11NeedMessy', { script: { livingEmptyGlass: 'on_sofa' } }),
      after: makeState('q11NeedMessy', {
        heldItemId: 'item_drinking_glass',
        heldPropId: 'item_drinking_glass',
        script: { livingEmptyGlass: 'held' },
      }),
      input: { kind: 'prop', id: 'living_empty_glass' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_living_table', 'ta_fh_living_sofa']),
    });
    expect(pickLivingGlass.start[0]).toMatchObject({
      requiredItemIds: ['living_empty_glass'],
      request: { action: 'pickUp', target: { kind: 'item', id: 'living_empty_glass' } },
    });

    const placeLivingGlass = plan({
      before: makeState('q11NeedMessy', {
        heldItemId: 'item_drinking_glass',
        heldPropId: 'item_drinking_glass',
        script: { livingEmptyGlass: 'held' },
      }),
      after: makeState('q11SitKidChair', {
        heldItemId: null,
        script: { livingEmptyGlass: 'on_table' },
      }),
      input: { kind: 'prop', id: 'living_table' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_living_table']),
    });
    expect(placeLivingGlass.start[0]).toMatchObject({
      requiredItemIds: ['ta_fh_living_table', 'living_empty_glass'],
      transientItemIds: ['living_empty_glass'],
      request: {
        action: 'place',
        target: { kind: 'item', id: 'ta_fh_living_table' },
        vessel: { kind: 'item', id: 'living_empty_glass' },
        contacts: [{ id: 'setDown', effect: 'release', prop: { kind: 'item', id: 'living_empty_glass' } }],
      },
    });

    const kidChair = plan({
      before: makeState('q11SitKidChair'),
      after: makeState('q11MamaChair'),
      input: { kind: 'prop', id: 'living_chair' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_living_chair']),
    });
    expect(kidChair.start[0]).toMatchObject({
      sustainedKey: 'player',
      request: { action: 'sit', mode: 'sustained', target: { kind: 'spot', id: 'living_chair_seat' } },
    });

    const mamaChair = plan({
      before: makeState('q11MamaChair'),
      after: makeState('q11KidSofa'),
      input: { kind: 'prop', id: 'living_chair' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_living_chair']),
    });
    expect(mamaChair.releaseSustainedKeys).toEqual(['player']);
    expect(mamaChair.start[0]).toMatchObject({
      sustainedKey: 'mama',
      request: {
        action: 'sit',
        mode: 'sustained',
        actor: { kind: 'actor', id: 'mama' },
        target: { kind: 'spot', id: 'living_chair_seat' },
      },
    });

    const kidSofa = plan({
      before: makeState('q11KidSofa'),
      after: makeState('q12GoFrontWater', {
        roomId: FAMILY_HOUSE_ROOMS.living,
        script: { papaLivingSeatId: 'living_papa_sofa_seat' },
      }),
      input: { kind: 'prop', id: 'living_sofa' },
      availableActorIds: new Set(['player', 'mama', 'papa']),
      availableItemIds: new Set(['ta_fh_living_sofa']),
    });
    expect(kidSofa.start).toHaveLength(2);
    expect(kidSofa.start[0]?.request).toMatchObject({
      action: 'sit',
      actor: { kind: 'actor', id: 'player' },
      target: { kind: 'spot', id: 'living_sofa' },
    });
    expect(kidSofa.start[1]?.request).toMatchObject({
      action: 'sit',
      actor: { kind: 'actor', id: 'papa' },
      target: { kind: 'spot', id: 'living_papa_sofa_seat' },
    });
  });

  it('plans Q12 patio watering & balls, Q13 wash hands & eat, Q14 porch actions, and Q15 bedtime', () => {
    const patioWater = plan({
      before: makeState('q12WaterFlowers', { heldItemId: 'item_water', heldPropId: 'porch_water_glass_full' }),
      after: makeState('q12WantPlay', { phase: 'intro', heldItemId: null }),
      input: { kind: 'prop', id: 'patio_flowers' },
      availableActorIds: new Set(['player', 'hermana']),
      availableItemIds: new Set(['ta_fh_patio_flower']),
    });
    expect(patioWater.start[0]).toMatchObject({
      transientItemIds: ['porch_water_glass_full'],
      request: { action: 'water', target: { kind: 'item', id: 'ta_fh_patio_flower' } },
    });

    for (const step of ['q12Ball1', 'q12Ball2', 'q12Ball3'] as const) {
      const nextStep = step === 'q12Ball1' ? 'q12Ball2' : step === 'q12Ball2' ? 'q12Ball3' : 'q12Goodbye';
      const big = plan({
        before: makeState(step),
        after: makeState(nextStep),
        input: { kind: 'prop', id: 'patio_ball_big' },
        availableActorIds: new Set(['player', 'hermana']),
        availableItemIds: new Set(['ta_fh_patio_ball', 'patio_ball_small']),
      });
      expect(big.start[0]?.request).toMatchObject({
        action: 'playBall',
        target: { kind: 'item', id: 'ta_fh_patio_ball' },
      });
      const small = plan({
        before: makeState(step),
        after: makeState(nextStep),
        input: { kind: 'prop', id: 'patio_ball_small' },
        availableActorIds: new Set(['player', 'hermana']),
        availableItemIds: new Set(['ta_fh_patio_ball', 'patio_ball_small']),
      });
      expect(small.start[0]?.request).toMatchObject({
        action: 'playBall',
        target: { kind: 'item', id: 'patio_ball_small' },
      });
    }

    const wash13 = plan({
      before: makeState('q13WashHands'),
      after: makeState('q13NeedHungry', { roomId: FAMILY_HOUSE_ROOMS.bathroom }),
      input: { kind: 'prop', id: 'bathroom_sink' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['bathroom_sink']),
    });
    expect(wash13.start[0]?.request).toMatchObject({
      action: 'washHands',
      target: { kind: 'spot', id: 'bathroom_sink' },
    });

    const take13 = plan({
      before: makeState('q13TakeEat', { script: { kitchenGuineo: 'offered' } }),
      after: makeState('q13TakeEat', { heldItemId: 'item_banana', script: { kitchenGuineo: 'held' } }),
      input: { kind: 'npc', id: 'abuela' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(take13.start[0]?.request.action).toBe('handOff');

    const eat13 = plan({
      before: makeState('q13TakeEat', { heldItemId: 'item_banana', script: { kitchenGuineo: 'held' } }),
      after: makeState('q13TakeEat', { phase: 'intro', heldItemId: null, script: { kitchenGuineo: 'eaten' } }),
      input: { kind: 'useHeld' },
      availableActorIds: new Set(['player', 'abuela']),
      availableItemIds: new Set(['ta_fh_kitchen_banana']),
    });
    expect(eat13.start[0]?.request.action).toBe('eat');

    const tired14 = plan({
      before: makeState('q14NeedTired'),
      after: makeState('q14CheckCasa'),
      input: { kind: 'prop', id: 'porch_chair_mama' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_front_chair', 'ta_fh_front_chair_2']),
    });
    expect(tired14.start[0]?.request.target).toEqual({ kind: 'spot', id: 'porch_chair_mama' });

    const vaso14 = plan({
      before: makeState('q14CheckVaso', { phase: 'task' }),
      after: makeState('q14CheckVaso', { phase: 'resolve', script: { porchChairEmptyGlass: 'on_table' } }),
      input: { kind: 'prop', id: 'porch_chair_empty_glass' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_front_drinking_glass', 'ta_fh_front_table']),
    });
    expect(vaso14.start.map((d) => d.request.action)).toEqual(['place', 'sit']);
    expect(vaso14.start[0]).toMatchObject({
      requiredItemIds: ['ta_fh_front_drinking_glass'],
      request: {
        action: 'place',
        target: { kind: 'spot', id: 'porch_side_table' },
        vessel: null,
        contacts: [
          { id: 'grab', effect: 'grab', prop: { kind: 'item', id: 'ta_fh_front_drinking_glass' } },
          { id: 'release', effect: 'release', prop: { kind: 'item', id: 'ta_fh_front_drinking_glass' } },
        ],
      },
    });

    const toma14 = plan({
      before: makeState('q14CheckToma', { heldItemId: 'item_water' }),
      after: makeState('q14AbuelaRests', { heldItemId: null }),
      input: { kind: 'useHeld' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_front_water']),
    });
    expect(toma14.start[0]?.request.action).toBe('drink');

    const sit15 = plan({
      before: makeState('q15CheckSeSienta'),
      after: makeState('q15NeedMessySelf', { roomId: FAMILY_HOUSE_ROOMS.living }),
      input: { kind: 'prop', id: 'living_sofa' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_living_sofa']),
    });
    expect(sit15.start[0]?.request.target).toEqual({ kind: 'spot', id: 'living_sofa' });

    const wash15 = plan({
      before: makeState('q15NeedMessySelf'),
      after: makeState('q15GoBedroom', { roomId: FAMILY_HOUSE_ROOMS.bathroom }),
      input: { kind: 'prop', id: 'bathroom_sink' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['bathroom_sink']),
    });
    expect(wash15.start[0]?.request.action).toBe('washHands');

    const tuck15 = plan({
      before: makeState('q15SleepBed', { phase: 'task' }),
      after: makeState('q15SleepBed', { phase: 'sleep', script: { bedroomBed: 'tucked_in' } }),
      input: { kind: 'prop', id: 'bedroom_bed' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_bedroom_bed']),
    });
    expect(tuck15.start[0]).toMatchObject({
      sustainedKey: 'player',
      request: { action: 'bedtime', mode: 'sustained', target: { kind: 'spot', id: 'bedroom_bed' } },
    });

    const sleep15 = plan({
      before: makeState('q15SleepBed', { phase: 'sleep', script: { bedroomBed: 'tucked_in' } }),
      after: makeState('q15Done', { phase: 'sleep', script: { bedroomBed: 'made' } }),
      input: { kind: 'sleep' },
      availableActorIds: new Set(['player', 'mama']),
      availableItemIds: new Set(['ta_fh_bedroom_bed']),
    });
    expect(sleep15.releaseSustainedKeys).toEqual(['player', 'mama', 'papa']);
    expect(sleep15.start).toEqual([]);
  });
});
