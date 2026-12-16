// Port of town_house_turns_test.dart. Its equality, toString and immutability cases have
// no counterpart: these values are plain readonly records.
import { describe, expect, test } from 'vitest';
import {
  HOUSE_TURN_SHAPES,
  HOUSE_TURNS_SCHEMA_VERSION,
  houseTurns,
  parseHouseTurnRedirect,
  parseHouseTurns,
  parseHouseTurnShape,
  slotById,
  slotForStep,
  type TownPack,
} from '../src/index';

type Fields = Record<string, unknown>;

interface Canonical {
  schemaVersion?: unknown;
  extra?: unknown;
  slots?: unknown;
}

function canonical(): { json: Canonical; slots: Fields[]; option: Fields; redirect: Fields } {
  const option: Fields = {
    id: 'yes',
    coreItemId: 'item_x',
    bonusItemIds: ['item_y', 'item_z'],
    phrases: ['phrase one', 'phrase two'],
  };
  const redirect: Fields = { phrases: ['phrase four'], replayLineKey: 'line_3' };
  const slots: Fields[] = [
    {
      id: 'slot_a',
      stepName: 'step_one',
      shape: 'elige',
      modelLineKeys: { yes: 'line_1', no: 'line_2' },
      options: [
        option,
        { id: 'no', coreItemId: 'item_w', bonusItemIds: ['item_v'], phrases: ['phrase three'] },
      ],
      redirects: [redirect],
      passPhrases: ['phrase five', 'phrase six'],
    },
    {
      id: 'slot_b',
      stepName: 'step_two',
      shape: 'plain',
      options: [{ id: 'plain', coreItemId: 'item_q' }],
    },
  ];
  return { json: { schemaVersion: 1, slots }, slots, option, redirect };
}

describe('parsing', () => {
  test('reads the canonical shape unchanged', () => {
    const { json, slots } = canonical();
    const turns = parseHouseTurns(json);
    expect(turns.schemaVersion).toBe(1);
    expect(turns.slots[0]).toEqual(slots[0]);
  });

  test('absent optional fields become empty', () => {
    expect(parseHouseTurns(canonical().json).slots[1]).toEqual({
      id: 'slot_b',
      stepName: 'step_two',
      shape: 'plain',
      modelLineKeys: {},
      options: [{ id: 'plain', coreItemId: 'item_q', bonusItemIds: [], phrases: [] }],
      redirects: [],
      passPhrases: [],
    });
    expect(parseHouseTurnRedirect({ replayLineKey: 'line_9' }).phrases).toEqual([]);
  });

  test('schemaVersion range', () => {
    const at = (schemaVersion: unknown): number =>
      parseHouseTurns({ ...canonical().json, schemaVersion }).schemaVersion;
    expect(at(Number.MAX_SAFE_INTEGER)).toBe(Number.MAX_SAFE_INTEGER);
    expect(at(1.0)).toBe(1);
    expect(at(7)).toBe(7);
    expect(HOUSE_TURNS_SCHEMA_VERSION).toBe(1);
    for (const bad of [9007199254740992, 1e300, 0, -1, 1.5, '1', Number.NaN, undefined]) {
      expect(() => at(bad)).toThrow(TypeError);
    }
  });

  test('unknown keys are ignored and an empty slot list is fine', () => {
    const { json, slots } = canonical();
    json.extra = 'ignored';
    Object.assign(slots[0] ?? {}, { extra: 3 });
    expect(parseHouseTurns(json).slots).toHaveLength(2);
    expect(parseHouseTurns({ schemaVersion: 1, slots: [] }).slots).toEqual([]);
  });

  test('slotById and slotForStep', () => {
    const turns = parseHouseTurns(canonical().json);
    expect(slotById(turns, 'slot_b')).toBe(turns.slots[1]);
    expect(slotById(turns, 'nope')).toBeNull();
    expect(slotForStep(turns, 'step_one')).toBe(turns.slots[0]);
    expect(slotForStep(turns, 'nope')).toBeNull();
  });

  test('shapes', () => {
    for (const shape of HOUSE_TURN_SHAPES) expect(parseHouseTurnShape(shape)).toBe(shape);
    for (const bad of ['Plain', 'other', '', null, 3]) {
      expect(() => parseHouseTurnShape(bad)).toThrow(TypeError);
    }
  });
});

type Parts = ReturnType<typeof canonical>;

function slotOf(parts: Parts, index: number): Fields {
  return parts.slots[index] ?? {};
}

describe('malformed input', () => {
  test.each([null, 'text', [], 4])('a root of %j is refused', (root) => {
    expect(() => parseHouseTurns(root)).toThrow(TypeError);
  });

  const cases: [string, (parts: Parts) => void][] = [
    ['missing schemaVersion', (p) => delete p.json.schemaVersion],
    ['missing slots', (p) => delete p.json.slots],
    ['slots not a list', (p) => (p.json.slots = { a: 1 })],
    ['slot not an object', (p) => (p.json.slots = ['text'])],
    ['missing slot id', (p) => delete slotOf(p, 0)['id']],
    ['empty slot id', (p) => (slotOf(p, 0)['id'] = '')],
    ['numeric slot id', (p) => (slotOf(p, 0)['id'] = 4)],
    ['missing stepName', (p) => delete slotOf(p, 0)['stepName']],
    ['empty stepName', (p) => (slotOf(p, 0)['stepName'] = '')],
    ['missing shape', (p) => delete slotOf(p, 0)['shape']],
    ['unknown shape', (p) => (slotOf(p, 0)['shape'] = 'other')],
    ['a model line key that is not text', (p) => (slotOf(p, 0)['modelLineKeys'] = { yes: 5 })],
    ['modelLineKeys not an object', (p) => (slotOf(p, 0)['modelLineKeys'] = ['a'])],
    ['null modelLineKeys', (p) => (slotOf(p, 0)['modelLineKeys'] = null)],
    ['options not a list', (p) => (slotOf(p, 0)['options'] = 'text')],
    ['null options', (p) => (slotOf(p, 0)['options'] = null)],
    ['option not an object', (p) => (slotOf(p, 0)['options'] = [1])],
    ['option id not allowed', (p) => (p.option['id'] = 'maybe')],
    ['option id missing', (p) => delete p.option['id']],
    ['missing coreItemId', (p) => delete p.option['coreItemId']],
    ['empty coreItemId', (p) => (p.option['coreItemId'] = '')],
    ['a phrase that is not text', (p) => (p.option['phrases'] = ['a', 2])],
    ['null phrases', (p) => (p.option['phrases'] = null)],
    ['bonusItemIds not a list', (p) => (p.option['bonusItemIds'] = 'a')],
    ['null bonusItemIds', (p) => (p.option['bonusItemIds'] = null)],
    ['redirects not a list', (p) => (slotOf(p, 0)['redirects'] = 3)],
    ['null redirects', (p) => (slotOf(p, 0)['redirects'] = null)],
    ['redirect without replayLineKey', (p) => delete p.redirect['replayLineKey']],
    ['redirect phrases not text', (p) => (p.redirect['phrases'] = [1])],
    ['null redirect phrases', (p) => (p.redirect['phrases'] = null)],
    ['passPhrases not a list', (p) => (slotOf(p, 0)['passPhrases'] = 'a')],
    ['a pass phrase that is not text', (p) => (slotOf(p, 0)['passPhrases'] = [1])],
    ['null passPhrases', (p) => (slotOf(p, 0)['passPhrases'] = null)],
    ['duplicate slot id', (p) => (slotOf(p, 1)['id'] = 'slot_a')],
    ['duplicate stepName', (p) => (slotOf(p, 1)['stepName'] = 'step_one')],
    ['duplicate option id', (p) => (p.option['id'] = 'no')],
  ];

  test.each(cases)('%s', (_, mutate) => {
    const parts = canonical();
    mutate(parts);
    expect(() => parseHouseTurns(parts.json)).toThrow(TypeError);
  });
});

test('houseTurns is null unless the pack has them', () => {
  const turns = parseHouseTurns(canonical().json);
  expect(houseTurns({} as TownPack)).toBeNull();
  expect(houseTurns({ houseTurns: null } as unknown as TownPack)).toBeNull();
  expect(houseTurns({ houseTurns: turns } as unknown as TownPack)).toBe(turns);
});
