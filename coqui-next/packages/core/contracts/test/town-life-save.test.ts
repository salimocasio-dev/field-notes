import { describe, expect, test } from 'vitest';
import {
  type FactDictionary,
  isTownLifeSymbol,
  parseTownLifeSave,
  TOWN_BELIEF_SOURCES,
  TOWN_LIFE_MAX_ACTORS,
  TOWN_LIFE_MAX_BELIEFS,
  TOWN_LIFE_MAX_DAY,
  TOWN_LIFE_MAX_JSON_BYTES,
  TOWN_LIFE_MAX_RECENT_RULES,
  TOWN_LIFE_MAX_SYMBOL_LENGTH,
  TOWN_LIFE_MAX_SYMBOLS,
  TOWN_LIFE_SAVE_VERSION,
  type TownActorLife,
  type TownLifeSaveV1,
  townLifeSaveFits,
  townLifeSaveToJson,
  validateTownLifeSave,
  validateTownLifeSaveAgainst,
} from '../src/index';

const canonical = {
  v: 1,
  s: ['mama', 'bread.location', 'colmado', 'greet_morning'],
  a: [[0, [[1, 2, 12, 0]], [[3, 12]]]],
};
const small: TownLifeSaveV1 = {
  version: 1,
  actors: [
    {
      actorId: 'mama',
      beliefs: [{ factId: 'bread.location', value: 'colmado', day: 12, source: 'witnessed' }],
      recentRules: [{ ruleId: 'greet_morning', day: 12 }],
    },
  ],
};
const json = (value: unknown) => JSON.stringify(value);
const reread = (value: unknown): Record<string, unknown> =>
  JSON.parse(json(value)) as Record<string, unknown>;
const mutate = (change: (copy: Record<string, unknown>) => void) => {
  const copy = reread(canonical);
  change(copy);
  return copy;
};
const actorWith = (over: Partial<TownActorLife>): TownLifeSaveV1 => ({
  version: 1,
  actors: [{ ...(small.actors[0] as TownActorLife), ...over }],
});

test('constants', () => {
  expect(TOWN_LIFE_SAVE_VERSION).toBe(1);
  expect(TOWN_LIFE_MAX_ACTORS).toBe(16);
  expect(TOWN_LIFE_MAX_BELIEFS).toBe(8);
  expect(TOWN_LIFE_MAX_RECENT_RULES).toBe(4);
  expect(TOWN_LIFE_MAX_SYMBOLS).toBe(48);
  expect(TOWN_LIFE_MAX_SYMBOL_LENGTH).toBe(24);
  expect(TOWN_LIFE_MAX_DAY).toBe(999_999);
  expect(TOWN_LIFE_MAX_JSON_BYTES).toBe(4770);
  expect(TOWN_BELIEF_SOURCES).toEqual(['witnessed', 'told']);
});

describe('isTownLifeSymbol', () => {
  test('accepts and refuses', () => {
    expect(isTownLifeSymbol('bread.location')).toBe(true);
    expect(isTownLifeSymbol('a:b-c_d')).toBe(true);
    expect(isTownLifeSymbol('x'.repeat(24))).toBe(true);
    for (const value of ['x'.repeat(25), '', 'a b', 'ñ', '_a', '.a', 'é', 5, null]) {
      expect(isTownLifeSymbol(value)).toBe(false);
    }
  });
});

describe('the compact codec', () => {
  test('writes the exact compact JSON', () => {
    expect(json(townLifeSaveToJson(small))).toBe(json(canonical));
  });

  test('round-trips byte for byte', () => {
    const parsed = parseTownLifeSave(canonical);
    expect(parsed).toEqual(small);
    expect(parsed === undefined ? '' : json(townLifeSaveToJson(parsed))).toBe(json(canonical));
  });

  test('symbols are listed once, in first-use order', () => {
    const life: TownLifeSaveV1 = {
      version: 1,
      actors: [
        {
          actorId: 'a',
          beliefs: [
            { factId: 'f', value: 'v', day: 1, source: 'told' },
            { factId: 'f', value: 'w', day: 2, source: 'witnessed' },
          ],
          recentRules: [{ ruleId: 'r', day: 3 }],
        },
        { actorId: 'b', beliefs: [], recentRules: [{ ruleId: 'a', day: 0 }] },
      ],
    };
    expect(json(townLifeSaveToJson(life))).toBe(
      '{"v":1,"s":["a","f","v","w","r","b"],"a":[[0,[[1,2,1,1],[1,3,2,0]],[[4,3]]],[5,[],[[0,0]]]]}',
    );
  });

  test('null and undefined read as absent; zero actors read as undefined', () => {
    expect(parseTownLifeSave(null)).toBeUndefined();
    expect(parseTownLifeSave(undefined)).toBeUndefined();
    expect(parseTownLifeSave({ v: 1, s: [], a: [] })).toBeUndefined();
  });

  test('unknown extra keys are ignored and not written back', () => {
    const parsed = parseTownLifeSave({ ...canonical, extra: 1 });
    expect(parsed === undefined ? '' : json(townLifeSaveToJson(parsed))).toBe(json(canonical));
  });

  test.each<[string, (copy: Record<string, unknown>) => void]>([
    ['v 2', (c) => void (c['v'] = 2)],
    ['no v', (c) => {
      delete c['v'];
    }],
    ['s not a list', (c) => void (c['s'] = 'x')],
    ['a not a list', (c) => void (c['a'] = {})],
    ['symbol index out of range', (c) => void (c['a'] = [[9, [], [[3, 1]]]])],
    ['negative index', (c) => void (c['a'] = [[-1, [], [[3, 1]]]])],
    ['non-integer index', (c) => void (c['a'] = [[0.5, [], [[3, 1]]]])],
    ['string index', (c) => void (c['a'] = [['0', [], [[3, 1]]]])],
    ['25-char symbol', (c) => void (c['s'] = ['x'.repeat(25)])],
    ['symbol with a space', (c) => void (c['s'] = ['a b'])],
    ['non-ASCII symbol', (c) => void (c['s'] = ['ñu'])],
    ['non-string symbol', (c) => void (c['s'] = [1])],
    ['repeated symbol', (c) => void (c['s'] = ['mama', 'mama'])],
    ['day -1', (c) => void (c['a'] = [[0, [[1, 2, -1, 0]], []]])],
    ['day 1_000_000', (c) => void (c['a'] = [[0, [[1, 2, 1_000_000, 0]], []]])],
    ['day 1.5', (c) => void (c['a'] = [[0, [[1, 2, 1.5, 0]], []]])],
    ['day not a number', (c) => void (c['a'] = [[0, [[1, 2, '1', 0]], []]])],
    ['src 2', (c) => void (c['a'] = [[0, [[1, 2, 1, 2]], []]])],
    ['duplicate actor', (c) => void (c['a'] = [[0, [[1, 2, 1, 0]], []], [0, [], [[3, 1]]]])],
    ['duplicate belief', (c) => void (c['a'] = [[0, [[1, 2, 1, 0], [1, 2, 2, 1]], []]])],
    ['duplicate rule', (c) => void (c['a'] = [[0, [], [[3, 1], [3, 2]]]])],
    ['empty actor', (c) => void (c['a'] = [[0, [], []]])],
    ['actor tuple of 2', (c) => void (c['a'] = [[0, []]])],
    ['belief tuple of 3', (c) => void (c['a'] = [[0, [[1, 2, 3]], []]])],
    ['rule tuple of 3', (c) => void (c['a'] = [[0, [], [[3, 1, 1]]]])],
    ['beliefs not a list', (c) => void (c['a'] = [[0, 5, []]])],
  ])('rejects %s', (_name, change) => {
    expect(() => parseTownLifeSave(mutate(change))).toThrow(TypeError);
  });

  test('rejects more than 48 symbols', () => {
    const s = Array.from({ length: 49 }, (_, i) => `s${String(i)}`);
    expect(() => parseTownLifeSave({ v: 1, s, a: [] })).toThrow(TypeError);
  });

  test('rejects 17 actors, 9 beliefs and 5 rules', () => {
    const symbols = ['a0', 'f', 'v', 'r'];
    const s17 = Array.from({ length: 17 }, (_, i) => `a${String(i)}`).concat(['f', 'v']);
    const many = Array.from({ length: 17 }, (_, i) => [i, [[17, 18, 1, 0]], []]);
    expect(() => parseTownLifeSave({ v: 1, s: s17, a: many })).toThrow(TypeError);
    const nine = Array.from({ length: 9 }, (_, i) => [1, i + 4, 1, 0]);
    const s9 = [...symbols, ...Array.from({ length: 9 }, (_, i) => `w${String(i)}`)];
    expect(() => parseTownLifeSave({ v: 1, s: s9, a: [[0, nine, []]] })).toThrow(TypeError);
    const five = Array.from({ length: 5 }, (_, i) => [i + 3, 1]);
    const s5 = ['a0', 'f', 'v', ...Array.from({ length: 5 }, (_, i) => `r${String(i)}`)];
    expect(() => parseTownLifeSave({ v: 1, s: s5, a: [[0, [], five]] })).toThrow(TypeError);
  });

  test('the encoder throws RangeError on the same bounds', () => {
    const belief = (i: number) => ({
      factId: 'f',
      value: `v${String(i)}`,
      day: 1,
      source: 'told' as const,
    });
    const cases: TownLifeSaveV1[] = [
      { version: 2 as unknown as 1, actors: [] },
      {
        version: 1,
        actors: Array.from({ length: 17 }, (_, i) => ({
          actorId: `a${String(i)}`,
          beliefs: [belief(0)],
          recentRules: [],
        })),
      },
      actorWith({ beliefs: Array.from({ length: 9 }, (_, i) => belief(i)) }),
      actorWith({
        recentRules: Array.from({ length: 5 }, (_, i) => ({ ruleId: `r${String(i)}`, day: 1 })),
      }),
      actorWith({ beliefs: [{ factId: 'f', value: 'v', day: -1, source: 'told' }] }),
      actorWith({ beliefs: [{ factId: 'f', value: 'v', day: 1_000_000, source: 'told' }] }),
      actorWith({ beliefs: [{ factId: 'f', value: 'v', day: 1.5, source: 'told' }] }),
      actorWith({ beliefs: [{ factId: 'f', value: 'v', day: 1, source: 'heard' as 'told' }] }),
      actorWith({ beliefs: [{ factId: 'f g', value: 'v', day: 1, source: 'told' }] }),
      actorWith({ beliefs: [belief(0), belief(0)] }),
      actorWith({ recentRules: [{ ruleId: 'r', day: 1 }, { ruleId: 'r', day: 2 }] }),
      actorWith({ beliefs: [], recentRules: [] }),
      { version: 1, actors: [...small.actors, ...small.actors] },
      actorWith({ actorId: 'x'.repeat(25) }),
    ];
    for (const life of cases) {
      expect(townLifeSaveFits(life)).toBe(false);
      expect(validateTownLifeSave(life).length).toBeGreaterThan(0);
      expect(() => townLifeSaveToJson(life)).toThrow(RangeError);
    }
  });

  test('more than 48 distinct strings is a problem', () => {
    const actors: TownActorLife[] = Array.from({ length: 16 }, (_, i) => ({
      actorId: `a${String(i)}`,
      beliefs: Array.from({ length: 2 }, (_, j) => ({
        factId: `f${String(i)}_${String(j)}`,
        value: 'v',
        day: 1,
        source: 'told' as const,
      })),
      recentRules: [],
    }));
    expect(validateTownLifeSave({ version: 1, actors })).toEqual([
      'more than 48 distinct strings',
    ]);
  });

  test('the worst case fits TOWN_LIFE_MAX_JSON_BYTES', () => {
    const name = (i: number) => `${'s'.repeat(21)}${String(i).padStart(3, '0')}`;
    expect(name(47)).toHaveLength(24);
    let next = 0;
    const take = () => name(next++ % 48);
    const actors: TownActorLife[] = Array.from({ length: 16 }, (_, i) => ({
      actorId: name(i),
      beliefs: Array.from({ length: 8 }, (_, j) => ({
        factId: name(16 + ((i + j) % 16)),
        value: name(32 + ((i * 3 + j) % 16)),
        day: TOWN_LIFE_MAX_DAY,
        source: 'told' as const,
      })),
      recentRules: Array.from({ length: 4 }, () => ({ ruleId: take(), day: TOWN_LIFE_MAX_DAY })),
    }));
    const life: TownLifeSaveV1 = { version: 1, actors };
    expect(validateTownLifeSave(life)).toEqual([]);
    const encoded = townLifeSaveToJson(life);
    expect((encoded['s'] as string[]).length).toBe(48);
    expect(json(encoded).length).toBeLessThanOrEqual(TOWN_LIFE_MAX_JSON_BYTES);
    expect(parseTownLifeSave(reread(encoded))).toEqual(life);
  });
});

describe('validateTownLifeSaveAgainst', () => {
  const dictionary: FactDictionary = {
    version: 1,
    locale: 'es',
    facts: [
      { id: 'bread.location', exclusive: true, values: ['colmado', 'panaderia'], ttlDays: null, priors: [] },
      { id: 'guest.seen', exclusive: false, values: ['tio', 'prima'], ttlDays: null, priors: [] },
    ],
  };
  const believing = (...beliefs: [string, string][]): TownLifeSaveV1 =>
    actorWith({
      beliefs: beliefs.map(([factId, value]) => ({ factId, value, day: 1, source: 'told' })),
    });

  test('accepts known facts and values', () => {
    expect(validateTownLifeSaveAgainst(small, dictionary)).toEqual([]);
  });

  test('rejects an unknown fact and an unknown value', () => {
    expect(validateTownLifeSaveAgainst(believing(['nope', 'x']), dictionary)).toEqual([
      'actor "mama" believes unknown fact "nope"',
    ]);
    expect(validateTownLifeSaveAgainst(believing(['bread.location', 'x']), dictionary)).toEqual([
      'actor "mama" believes unknown value "x" for fact "bread.location"',
    ]);
  });

  test('two values of an exclusive fact are refused; of a set fact accepted', () => {
    expect(
      validateTownLifeSaveAgainst(
        believing(['bread.location', 'colmado'], ['bread.location', 'panaderia']),
        dictionary,
      ),
    ).toEqual(['actor "mama" holds two values of exclusive fact "bread.location"']);
    expect(
      validateTownLifeSaveAgainst(
        believing(['guest.seen', 'tio'], ['guest.seen', 'prima']),
        dictionary,
      ),
    ).toEqual([]);
  });
});
