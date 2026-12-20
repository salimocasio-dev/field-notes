import { describe, expect, test } from 'vitest';
import {
  parseTownOwnershipSave,
  TOWN_OWNERSHIP_MAX_TOKENS,
  TOWN_OWNERSHIP_SAVE_VERSION,
  type TownOwnershipSaveV1,
  type TownTokenOwnership,
  townOwnershipSaveToJson,
  validateTownOwnershipSave,
} from '../src/index';

const canonical = {
  v: 1,
  t: [
    ['bread_1', 'bread', 'player'],
    ['cup_2', 'cup', 'actor', 'abuela'],
    ['key_1', 'key', 'room', 'family_house_kitchen'],
  ],
};
const save: TownOwnershipSaveV1 = {
  version: 1,
  tokens: [
    { tokenId: 'bread_1', itemId: 'bread', owner: { kind: 'player' } },
    { tokenId: 'cup_2', itemId: 'cup', owner: { kind: 'actor', id: 'abuela' } },
    { tokenId: 'key_1', itemId: 'key', owner: { kind: 'room', id: 'family_house_kitchen' } },
  ],
};
const tokens = (...list: TownTokenOwnership[]): TownOwnershipSaveV1 => ({ version: 1, tokens: list });
const token = (over: Partial<TownTokenOwnership>): TownTokenOwnership => ({
  tokenId: 't',
  itemId: 'i',
  owner: { kind: 'player' },
  ...over,
});

test('constants', () => {
  expect(TOWN_OWNERSHIP_SAVE_VERSION).toBe(1);
  expect(TOWN_OWNERSHIP_MAX_TOKENS).toBe(64);
});

test('exact JSON and round trip', () => {
  expect(JSON.stringify(townOwnershipSaveToJson(save))).toBe(JSON.stringify(canonical));
  expect(parseTownOwnershipSave(canonical)).toEqual(save);
  expect(parseTownOwnershipSave(JSON.parse(JSON.stringify(canonical)))).toEqual(save);
});

test('absent and empty read as undefined', () => {
  expect(parseTownOwnershipSave(null)).toBeUndefined();
  expect(parseTownOwnershipSave(undefined)).toBeUndefined();
  expect(parseTownOwnershipSave({ v: 1, t: [] })).toBeUndefined();
});

describe('problems', () => {
  test('a valid save has none', () => {
    expect(validateTownOwnershipSave(save)).toEqual([]);
    expect(validateTownOwnershipSave(tokens())).toEqual([]);
  });

  test('version', () => {
    expect(validateTownOwnershipSave({ version: 2 as unknown as 1, tokens: [] })).toEqual([
      'unsupported version 2',
    ]);
  });

  test('64 tokens fit, 65 do not', () => {
    const many = (n: number) =>
      tokens(...Array.from({ length: n }, (_, i) => token({ tokenId: `t${String(i)}` })));
    expect(validateTownOwnershipSave(many(64))).toEqual([]);
    expect(validateTownOwnershipSave(many(65))).toEqual(['more than 64 tokens']);
    expect(() => townOwnershipSaveToJson(many(65))).toThrow(RangeError);
  });

  test('ids and owners', () => {
    expect(validateTownOwnershipSave(tokens(token({ tokenId: '' })))).toEqual([
      'token with an empty tokenId',
    ]);
    expect(validateTownOwnershipSave(tokens(token({}), token({})))).toEqual([
      'duplicate tokenId "t"',
    ]);
    expect(validateTownOwnershipSave(tokens(token({ itemId: '' })))).toEqual([
      'token "t" has an empty itemId',
    ]);
    expect(
      validateTownOwnershipSave(tokens(token({ owner: { kind: 'box' } as never }))),
    ).toEqual(['token "t" has unknown owner kind "box"']);
    expect(validateTownOwnershipSave(tokens(token({ owner: { kind: 'actor', id: '' } })))).toEqual([
      'token "t" has an empty actor owner id',
    ]);
    expect(validateTownOwnershipSave(tokens(token({ owner: { kind: 'room', id: '' } })))).toEqual([
      'token "t" has an empty room owner id',
    ]);
    expect(
      validateTownOwnershipSave(tokens(token({ owner: { kind: 'player', id: 'x' } as never }))),
    ).toEqual(['token "t" has a player owner with an id']);
  });

  test('the encoder throws RangeError', () => {
    for (const bad of [
      tokens(token({ tokenId: '' })),
      tokens(token({}), token({})),
      tokens(token({ owner: { kind: 'player', id: 'x' } as never })),
    ]) {
      expect(() => townOwnershipSaveToJson(bad)).toThrow(RangeError);
    }
  });

  test.each<[string, unknown]>([
    ['not an object', 5],
    ['v 2', { v: 2, t: [] }],
    ['t missing', { v: 1 }],
    ['row not a list', { v: 1, t: ['x'] }],
    ['non-string ids', { v: 1, t: [[1, 'i', 'player']] }],
    ['player with id', { v: 1, t: [['t', 'i', 'player', 'x']] }],
    ['actor without id', { v: 1, t: [['t', 'i', 'actor']] }],
    ['unknown kind', { v: 1, t: [['t', 'i', 'box', 'x']] }],
    ['empty tokenId', { v: 1, t: [['', 'i', 'player']] }],
    ['empty owner id', { v: 1, t: [['t', 'i', 'room', '']] }],
    ['duplicate tokenId', { v: 1, t: [['t', 'i', 'player'], ['t', 'j', 'player']] }],
    [
      '65 tokens',
      { v: 1, t: Array.from({ length: 65 }, (_, i) => [`t${String(i)}`, 'i', 'player']) },
    ],
  ])('parse rejects %s', (_name, json) => {
    expect(() => parseTownOwnershipSave(json)).toThrow(TypeError);
  });
});
