import { describe, expect, it } from 'vitest';
import {
  familyHouseHighlightNpcIds,
  familyHouseHighlightStageIds,
  familyHouseStageIdsForProp,
  guideActorItemId,
  guideActorNpcId,
} from '../src/family-house-targets.ts';

const FRONT = 'family_house_front';
const PATIO = 'family_house_patio';

/**
 * The stage draws one guide beacon, at the LAST highlighted item of the snapshot
 * (`reconcileItemsState` in town-stage overwrites its guide position for each highlighted item).
 */
function beaconOf(items: readonly { readonly id: string; readonly state: string }[]): string | null {
  let beacon: string | null = null;
  for (const item of items) if (item.state === 'highlighted') beacon = item.id;
  return beacon;
}

/** Runs a glow set through the beacon rule in every order the snapshot could list the items. */
function beaconsFor(glow: ReadonlySet<string>): ReadonlySet<string | null> {
  const ids = [
    'ta_fh_front_house',
    'ta_fh_front_window',
    ...glow,
    'ta_fh_front_chair_2',
    'ta_fh_front_drinking_glass',
  ];
  const forward = ids.map((id) => ({ id, state: glow.has(id) ? 'highlighted' : 'normal' }));
  const backward = [...forward].reverse();
  return new Set([beaconOf(forward), beaconOf(backward)]);
}

function glow(
  room: string,
  step: Parameters<typeof familyHouseHighlightStageIds>[1],
  held: string | null,
  fields: Readonly<Record<string, unknown>> = {},
  phase = 'task',
) {
  return familyHouseHighlightStageIds(room, step, phase, held, fields);
}

describe('Family House glow ids', () => {
  it('maps a house prop to the touch areas, bound anchors and its own id', () => {
    const water = familyHouseStageIdsForProp(FRONT, 'porch_table_water');
    expect(water).toEqual(expect.arrayContaining(['porch_table_water', 'ta_fh_front_water', 'front_water']));
    const pot = familyHouseStageIdsForProp(FRONT, 'plant_small_pot_1');
    expect(pot).toEqual(expect.arrayContaining(['plant_small_pot_1', 'decor_street_planter_l']));
    expect(pot).not.toContain('decor_street_planter_r');
    expect(familyHouseStageIdsForProp(FRONT, 'porch_shutters')).toEqual(
      expect.arrayContaining(['porch_shutters', 'ta_fh_front_window']),
    );
  });

  it('Q4: asked for juice, the beacon is the juice and never the water', () => {
    const ids = glow(FRONT, 'q4PickJuice', null);
    expect(ids.has('ta_fh_front_juice')).toBe(true);
    expect(ids.has('ta_fh_front_water')).toBe(false);
    expect(ids.has('porch_table_water')).toBe(false);
    for (const beacon of beaconsFor(ids)) expect(beacon).toMatch(/juice/);
  });

  it('Q6: the right input is Abuela, so no item glows (the wrong juice is not a target)', () => {
    expect(glow(FRONT, 'q6NeedThirst', null).size).toBe(0);
    expect(glow(FRONT, 'q3GiveAbuela1', 'item_water').size).toBe(0);
    expect(glow(FRONT, 'q6DrinkWater', 'item_water').size).toBe(0);
  });

  it('Q14: asked for a chair, the beacon is a chair and never the table', () => {
    const ids = glow(FRONT, 'q14NeedTired', null);
    expect(ids.has('ta_fh_front_chair')).toBe(true);
    expect(ids.has('ta_fh_front_chair_2')).toBe(true);
    for (const table of ['porch_side_table', 'front_bistro_table', 'ta_fh_front_table']) {
      expect(ids.has(table)).toBe(false);
    }
    for (const beacon of beaconsFor(ids)) expect(beacon).toMatch(/chair/);
  });

  it('Q14: at the house check the house and the shutters glow, never the wrong props', () => {
    const ids = glow(FRONT, 'q14CheckCasa', null);
    expect(ids.has('ta_fh_front_house')).toBe(true);
    expect(ids.has('ta_fh_front_window')).toBe(true);
    expect(ids.has('ta_fh_front_chair')).toBe(false);
    expect(ids.has('ta_fh_front_water')).toBe(false);
  });

  it('Q12: only the ball the draw asks for glows, in each of the three rounds', () => {
    const BIG = ['patio_ball_big', 'ta_fh_patio_ball'];
    const SMALL = ['patio_ball_small'];
    const rounds: readonly (readonly [Parameters<typeof glow>[1], Record<string, readonly string[]>])[] = [
      ['q12Ball1', { GG: BIG, GP: BIG, PG: SMALL, PP: SMALL }],
      ['q12Ball2', { GG: BIG, PG: BIG, PP: SMALL, GP: SMALL }],
      ['q12Ball3', { GG: SMALL, PP: BIG, PG: [], GP: [] }],
    ];
    for (const [step, byDraw] of rounds) {
      for (const [draw, wanted] of Object.entries(byDraw)) {
        const ids = glow(PATIO, step, 'item_water', { q12Draw: draw });
        const other = wanted === BIG ? SMALL : BIG;
        for (const id of wanted) expect(ids.has(id), `${step} ${draw} lights ${id}`).toBe(true);
        for (const id of other) expect(ids.has(id), `${step} ${draw} must not light ${id}`).toBe(false);
        for (const beacon of beaconsFor(ids)) {
          if (wanted.length > 0) expect(wanted).toContain(beacon);
        }
      }
    }
  });

  it('honours requireHeld: the planter glows only while the water is held', () => {
    const holding = glow(FRONT, 'q5WaterBig', 'item_water');
    expect(holding.has('decor_porch_plant')).toBe(true);
    expect(holding.has('plant_big_planter')).toBe(true);
    expect(glow(FRONT, 'q5WaterBig', null).size).toBe(0);
    expect(glow(FRONT, 'q7PutGlass', 'item_drinking_glass').has('ta_fh_front_water')).toBe(true);
    expect(glow(FRONT, 'q7PutGlass', null).size).toBe(0);
  });

  it('honours the saved script fields (when) and the room', () => {
    // q13TakeEat: the banana and Abuela both work only while it is on offer.
    expect(glow('family_house_kitchen', 'q13TakeEat', null, { kitchenGuineo: 'offered' }).has('kitchen_guineo')).toBe(true);
    expect(glow('family_house_kitchen', 'q13TakeEat', null, { kitchenGuineo: 'on_table' }).size).toBe(0);
    // A room the step is not in lights nothing.
    expect(glow(PATIO, 'q5WaterBig', 'item_water').size).toBe(0);
  });

  it('lights nothing in a phase no prop edge accepts', () => {
    for (const phase of ['intro', 'resolve', 'settle', 'sleep']) {
      expect(glow(FRONT, 'q3PickWater1', null, {}, phase).size).toBe(0);
    }
  });

  it('never lights a hint-only edge (Q1: tapping the house only plays a hint, the door is the answer)', () => {
    const ids = glow(FRONT, 'q1TapDoor', null);
    expect(ids.has('ta_fh_front_house')).toBe(false);
    expect(ids.size).toBe(0);
  });

  it('lights the correct prop and not the wrong one while picking (Q3: water, not juice)', () => {
    const ids = glow(FRONT, 'q3PickWater1', null);
    expect(ids.has('ta_fh_front_water')).toBe(true);
    expect(ids.has('ta_fh_front_juice')).toBe(false);
  });
});

const LIVING = 'family_house_living';
const KITCHEN = 'family_house_kitchen';

function people(
  room: string,
  step: Parameters<typeof familyHouseHighlightNpcIds>[1],
  held: string | null = null,
  phase = 'task',
  fields: Readonly<Record<string, unknown>> = {},
): readonly string[] {
  return [...familyHouseHighlightNpcIds(room, step, phase, held, fields)].sort();
}

// Issue #1854: when the right input is a PERSON, nothing on screen said who to tap.
describe('Family House person guides', () => {
  it('marks the person the step is waiting for', () => {
    expect(people(FRONT, 'q0SayMami')).toEqual(['mama']);
    expect(people(FRONT, 'q1MeetAbuela')).toEqual(['abuela']);
    expect(people(FRONT, 'q6NeedThirst')).toEqual(['abuela']);
    expect(people(FRONT, 'q7Goodbye')).toEqual(['abuela']);
    expect(people(FRONT, 'q8GreetPapi')).toEqual(['papa']);
    expect(people(PATIO, 'q12MeetSofia')).toEqual(['hermana']);
  });

  it('marks the person a drink is for only while the drink is in hand', () => {
    expect(people(FRONT, 'q3GiveAbuela1', 'item_water')).toEqual(['abuela']);
    expect(people(FRONT, 'q3GiveAbuela1', null)).toEqual([]);
    expect(people(FRONT, 'q3GiveAbuela1', 'item_juice')).toEqual([]);
    expect(people(FRONT, 'q4GiveMamaJuice', 'item_juice')).toEqual(['mama']);
    expect(people(FRONT, 'q4GiveMamaJuice', 'item_water')).toEqual([]);
    expect(people(LIVING, 'q10GivePapaGuineo', 'item_banana')).toEqual(['papa']);
    expect(people(LIVING, 'q10GivePapaGuineo', null)).toEqual([]);
  });

  it('follows the phase: Abuela is the answer to the juice offer only during the turn', () => {
    expect(people(FRONT, 'q6JuiceOffer', null, 'turn')).toEqual(['abuela']);
    expect(people(FRONT, 'q6JuiceOffer', null, 'intro')).toEqual([]);
    expect(people(FRONT, 'q6JuiceOffer', null, 'settle')).toEqual([]);
    // After the person has answered, the step waits for the line or the mic, not another tap.
    expect(people(FRONT, 'q0SayMami', null, 'intro')).toEqual([]);
    expect(people(FRONT, 'q0SayMami', null, 'turn')).toEqual([]);
  });

  it('marks nobody in another room, and nobody when the step wants a thing or a door', () => {
    expect(people(LIVING, 'q6NeedThirst')).toEqual([]);
    expect(people(FRONT, 'q10GivePapaGuineo', 'item_banana')).toEqual([]);
    expect(people(FRONT, 'q3PickWater1')).toEqual([]);
    expect(people(FRONT, 'q1TapDoor')).toEqual([]);
    expect(people(FRONT, 'q6DrinkWater', 'item_water')).toEqual([]);
  });

  it('marks the person beside the thing when either is right (Q9: the banana, or Abuela holding it)', () => {
    expect(people(KITCHEN, 'q9TakeGuineo')).toEqual(['abuela']);
    expect(glow(KITCHEN, 'q9TakeGuineo', null).size).toBeGreaterThan(0);
  });

  it('never marks a person only a hint names', () => {
    // Q6: the juice is a wrong answer with a hint of its own; Abuela alone is right.
    expect(people(FRONT, 'q6NeedThirst')).toEqual(['abuela']);
    expect(glow(FRONT, 'q6NeedThirst', null).size).toBe(0);
  });

  it('names the guide item after the person, and reads the person back from it', () => {
    expect(guideActorItemId('abuela')).toBe('guide:actor:abuela');
    expect(guideActorNpcId('guide:actor:abuela')).toBe('abuela');
    expect(guideActorNpcId('guide:actor:')).toBeNull();
    expect(guideActorNpcId('ta_fh_front_water')).toBeNull();
    expect(guideActorNpcId('porch_table_water')).toBeNull();
  });
});
