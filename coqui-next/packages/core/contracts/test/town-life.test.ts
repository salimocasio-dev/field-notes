import { describe, expect, test } from 'vitest';
import {
  type FactDictionary,
  type StoryLine,
  type Storylet,
  STORYLET_KINDS,
  TOWN_LIFE_CATALOG_VERSION,
  TOWN_LIFE_MAX_CAPTION_CHARS,
  TOWN_LIFE_MAX_CHAIN_LINES,
  TOWN_LIFE_MAX_CHAIN_MS,
  type TownLifeCatalog,
  validateFactDictionary,
  validateTownLifeCatalog,
} from '../src/index';

const dictionary: FactDictionary = {
  version: TOWN_LIFE_CATALOG_VERSION,
  locale: 'es',
  facts: [
    {
      id: 'bread.location',
      exclusive: true,
      values: ['colmado', 'panaderia'],
      ttlDays: null,
      priors: [{ actorIds: ['clerk'], value: 'colmado' }],
    },
    { id: 'guest.seen', exclusive: false, values: ['tio', 'prima'], ttlDays: 3, priors: [] },
  ],
};

const line = (id: string, over: Partial<StoryLine> = {}): StoryLine => ({
  id,
  speakerId: 'abuela',
  clipId: `clip_${id}`,
  caption: 'Hola',
  durationMs: 1000,
  ...over,
});

const infoGap: Storylet = {
  id: 'colmado_abuela',
  kind: 'infoGap',
  roomIds: ['kitchen'],
  actorIds: ['abuela', 'clerk'],
  requires: [],
  bucket: 'a',
  saliency: 50,
  graded: true,
  lines: [
    line('l1', {
      utterance: { act: 'ask', factId: 'bread.location' },
      onReply: 'l2',
      caption: '¿Dónde está el pan?',
    }),
    line('l2', {
      speakerId: 'player',
      utterance: { act: 'tell', factId: 'bread.location', value: 'colmado' },
      onReply: 'l3',
    }),
    line('l3', { caption: 'Gracias.' }),
  ],
};
function banter0(): Storylet {
  return {
    id: 'x',
    kind: 'banter',
    roomIds: ['kitchen'],
    actorIds: ['abuela'],
    requires: [],
    bucket: 'a',
    saliency: 10,
    graded: false,
    lines: [],
  };
}
// A clerk telling is allowed by the prior.
const clerkTells: Storylet = {
  ...banter0(),
  id: 'clerk_tells',
  actorIds: ['abuela', 'clerk'],
  lines: [
    line('c1', {
      speakerId: 'clerk',
      utterance: { act: 'tell', factId: 'bread.location', value: 'colmado' },
    }),
  ],
};
const banter: Storylet = {
  id: 'banter_1',
  kind: 'banter',
  roomIds: ['kitchen', 'patio'],
  actorIds: ['abuela'],
  requires: [],
  bucket: 'b',
  saliency: 0,
  graded: false,
  lines: [line('b1')],
};

const catalogOf = (...storylets: Storylet[]): TownLifeCatalog => ({
  version: TOWN_LIFE_CATALOG_VERSION,
  locale: 'es',
  storylets,
});
const check = (storylet: Storylet) =>
  validateTownLifeCatalog(catalogOf(storylet), dictionary).map((problem) =>
    problem.replace(`storylet "${storylet.id}": `, ''),
  );

test('constants', () => {
  expect(TOWN_LIFE_MAX_CAPTION_CHARS).toBe(52);
  expect(TOWN_LIFE_MAX_CHAIN_LINES).toBe(3);
  expect(TOWN_LIFE_MAX_CHAIN_MS).toBe(8000);
  expect(STORYLET_KINDS).toEqual(['banter', 'infoGap']);
});

describe('validateFactDictionary', () => {
  const fact = dictionary.facts[0];
  if (fact === undefined) throw new Error('fixture');
  const withFact = (over: Partial<typeof fact>): FactDictionary => ({
    ...dictionary,
    facts: [{ ...fact, ...over }],
  });

  test('a valid dictionary', () => {
    expect(validateFactDictionary(dictionary)).toEqual([]);
  });

  test('version, locale, ids', () => {
    expect(validateFactDictionary({ ...dictionary, version: 3 as unknown as 1 })).toEqual([
      'unsupported version 3',
    ]);
    expect(validateFactDictionary({ ...dictionary, locale: '' })).toEqual(['empty locale']);
    expect(validateFactDictionary(withFact({ id: '' }))).toEqual(['fact with an empty id']);
    expect(validateFactDictionary({ ...dictionary, facts: [fact, fact] })).toEqual([
      'duplicate fact id "bread.location"',
    ]);
  });

  test('authoring ids must be storable save symbols', () => {
    const msg = (what: string, value: string) =>
      `${what} "${value}" is not a save symbol (ASCII [A-Za-z0-9_.:-], at most 24 chars)`;
    expect(validateFactDictionary(withFact({ values: ['panadería'], priors: [] }))).toEqual([
      msg('fact value', 'panadería'),
    ]);
    expect(validateFactDictionary(withFact({ id: 'x'.repeat(25) }))).toEqual([
      msg('fact id', 'x'.repeat(25)),
    ]);
    expect(validateFactDictionary(withFact({ id: 'x'.repeat(24) }))).toEqual([]);
    expect(
      validateFactDictionary(withFact({ priors: [{ actorIds: ['abu ela'], value: 'colmado' }] })),
    ).toEqual([msg('actor id', 'abu ela')]);
  });

  test('values and ttl', () => {
    expect(validateFactDictionary(withFact({ values: [], priors: [] }))).toEqual([
      'fact "bread.location" has no values',
    ]);
    expect(validateFactDictionary(withFact({ values: ['colmado', ''] }))).toEqual([
      'fact "bread.location" has an empty value',
    ]);
    expect(validateFactDictionary(withFact({ values: ['colmado', 'colmado'] }))).toEqual([
      'fact "bread.location" repeats value "colmado"',
    ]);
    for (const ttlDays of [0, 1.5, -1]) {
      expect(validateFactDictionary(withFact({ ttlDays }))).toEqual([
        'fact "bread.location" ttlDays must be null or a safe integer >= 1',
      ]);
    }
    expect(validateFactDictionary(withFact({ ttlDays: 1 }))).toEqual([]);
  });

  test('priors', () => {
    expect(validateFactDictionary(withFact({ priors: [{ actorIds: [], value: 'colmado' }] }))).toEqual([
      'fact "bread.location" has a prior with no actorIds',
    ]);
    expect(
      validateFactDictionary(withFact({ priors: [{ actorIds: ['a', ''], value: 'colmado' }] })),
    ).toEqual(['fact "bread.location" has a prior with an empty actorId']);
    expect(
      validateFactDictionary(withFact({ priors: [{ actorIds: ['a', 'a'], value: 'colmado' }] })),
    ).toEqual(['fact "bread.location" has a prior that repeats actorId "a"']);
    expect(
      validateFactDictionary(withFact({ priors: [{ actorIds: ['a'], value: 'nope' }] })),
    ).toEqual(['fact "bread.location" has a prior with unknown value "nope"']);
    const clash = [
      { actorIds: ['a'], value: 'colmado' },
      { actorIds: ['a'], value: 'panaderia' },
    ];
    expect(validateFactDictionary(withFact({ priors: clash }))).toEqual([
      'fact "bread.location" is exclusive but gives "a" two values',
    ]);
    expect(validateFactDictionary(withFact({ exclusive: false, priors: clash }))).toEqual([]);
  });
});

describe('validateTownLifeCatalog', () => {
  test('the Colmado to Abuela infoGap, a clerk prior and a banter are valid', () => {
    expect(validateTownLifeCatalog(catalogOf(infoGap, clerkTells, banter), dictionary)).toEqual([]);
  });

  test('version, locale, ids', () => {
    expect(
      validateTownLifeCatalog({ ...catalogOf(), version: 2 as unknown as 1 }, dictionary),
    ).toEqual(['unsupported version 2']);
    expect(validateTownLifeCatalog({ ...catalogOf(), locale: 'fr' }, dictionary)).toEqual([
      'catalog locale "fr" does not match dictionary locale "es"',
    ]);
    expect(
      validateTownLifeCatalog(catalogOf(), { ...dictionary, locale: '' }),
    ).toEqual(['catalog locale "es" does not match dictionary locale ""']);
    expect(validateTownLifeCatalog(catalogOf(banter, banter), dictionary)).toEqual([
      'duplicate storylet id "banter_1"',
    ]);
    expect(validateTownLifeCatalog(catalogOf({ ...banter, id: '' }), dictionary)[0]).toBe(
      'storylet with an empty id',
    );
  });

  test('storylet and cast ids must be storable save symbols', () => {
    expect(check({ ...banter, id: 'has space' })).toEqual([
      'storylet id "has space" is not a save symbol (ASCII [A-Za-z0-9_.:-], at most 24 chars)',
    ]);
    const odd = { ...banter, actorIds: ['abuéla'], lines: [line('b1', { speakerId: 'abuéla' })] };
    expect(check(odd)).toEqual([
      'actor id "abuéla" is not a save symbol (ASCII [A-Za-z0-9_.:-], at most 24 chars)',
    ]);
  });

  test('kind, bucket, rooms, cast', () => {
    expect(check({ ...banter, kind: 'chat' as 'banter' })).toEqual(['unknown kind "chat"']);
    expect(check({ ...banter, bucket: 'c' as 'a' })).toEqual(['unknown bucket "c"']);
    expect(check({ ...banter, roomIds: [] })).toEqual(['roomIds is empty']);
    expect(check({ ...banter, roomIds: ['a', 'a'] })).toEqual(['roomIds repeats "a"']);
    expect(check({ ...banter, roomIds: ['a', ''] })).toEqual(['roomIds has an empty entry']);
    expect(check({ ...banter, actorIds: [] })).toEqual([
      'actorIds is empty',
      'line "b1" speaker "abuela" is not in the cast',
    ]);
    expect(check({ ...banter, actorIds: ['abuela', 'abuela'] })).toEqual([
      'actorIds repeats "abuela"',
    ]);
    expect(check({ ...banter, actorIds: ['abuela', 'player'] })).toEqual([
      'actorIds contains "player"',
    ]);
  });

  test.each([-1, 101, 1.5])('saliency %s', (saliency) => {
    expect(check({ ...banter, saliency })).toEqual(['saliency must be a safe integer in [0, 100]']);
  });

  test('banter is never graded', () => {
    expect(check({ ...banter, graded: true })).toEqual(['banter must not be graded']);
  });

  test('requires', () => {
    const need = { actorId: 'abuela', factId: 'bread.location', value: 'colmado' };
    expect(check({ ...banter, requires: [need] })).toEqual([]);
    expect(check({ ...banter, requires: [{ ...need, actorId: 'tio' }] })).toEqual([
      'requires actor "tio" who is not in the cast',
    ]);
    expect(check({ ...banter, requires: [{ ...need, factId: 'x' }] })).toEqual([
      'unknown fact "x"',
    ]);
    expect(check({ ...banter, requires: [{ ...need, value: 'v' }] })).toEqual([
      'unknown value "v" for fact "bread.location"',
    ]);
  });

  test('line count and ids', () => {
    expect(check({ ...banter, lines: [] })).toEqual(['needs 1 to 3 lines, has 0']);
    const four = [
      line('a', { onReply: 'b' }),
      line('b', { onReply: 'c' }),
      line('c', { onReply: 'd' }),
      line('d'),
    ];
    expect(check({ ...banter, lines: four })).toEqual(['needs 1 to 3 lines, has 4']);
    expect(check({ ...banter, lines: [line('')] })).toEqual(['line with an empty id']);
    expect(check({ ...banter, lines: [line('a', { onReply: 'a' }), line('a')] })).toEqual(
      expect.arrayContaining(['duplicate line id "a"']),
    );
  });

  test('speakers', () => {
    expect(check({ ...banter, lines: [line('b1', { speakerId: 'tio' })] })).toEqual([
      'line "b1" speaker "tio" is not in the cast',
    ]);
    expect(check({ ...banter, lines: [line('b1', { speakerId: 'player' })] })).toEqual([
      'line "b1" is a player line in banter',
    ]);
  });

  test('clip, caption, duration', () => {
    expect(check({ ...banter, lines: [line('b1', { clipId: '' })] })).toEqual([
      'line "b1" has an empty clipId',
    ]);
    const caption = (text: string) => check({ ...banter, lines: [line('b1', { caption: text })] });
    expect(caption('x'.repeat(52))).toEqual([]);
    expect(caption('x'.repeat(53))).toEqual(['line "b1" caption must be 1 to 52 chars']);
    expect(caption('')).toEqual(['line "b1" caption must be 1 to 52 chars']);
    for (const durationMs of [0, -5, 1.5]) {
      expect(check({ ...banter, lines: [line('b1', { durationMs })] })).toEqual([
        'line "b1" durationMs must be a safe integer > 0',
      ]);
    }
  });

  test('total duration is capped at 8000 ms', () => {
    const chain = (ms: number): Storylet => ({
      ...banter,
      lines: [
        line('a', { onReply: 'b', durationMs: ms }),
        line('b', { durationMs: 4000 }),
      ],
    });
    expect(check(chain(4000))).toEqual([]);
    expect(check(chain(4001))).toEqual(['lines last 8001 ms, more than 8000 ms']);
  });

  test('utterances name a known fact and value', () => {
    const say = (utterance: StoryLine['utterance']) =>
      check({
        ...banter,
        requires: [{ actorId: 'abuela', factId: 'guest.seen', value: 'tio' }],
        lines: [line('b1', { ...(utterance === undefined ? {} : { utterance }) })],
      });
    expect(say({ act: 'ask', factId: 'nope' })).toEqual(['line "b1" has unknown fact "nope"']);
    expect(say({ act: 'tell', factId: 'nope', value: 'x' })).toEqual([
      'line "b1" has unknown fact "nope"',
      'line "b1" discloses "nope=x" that "abuela" may not know',
    ]);
    expect(say({ act: 'tell', factId: 'guest.seen', value: 'x' })).toEqual([
      'line "b1" has unknown value "x" for fact "guest.seen"',
      'line "b1" discloses "guest.seen=x" that "abuela" may not know',
    ]);
    expect(say({ act: 'tell', factId: 'guest.seen', value: 'tio' })).toEqual([]);
  });

  test('onReply chains', () => {
    const lines = (...ls: StoryLine[]) => check({ ...banter, lines: ls });
    expect(lines(line('a', { onReply: 'zzz' }))).toEqual([
      'line "a" replies to missing line "zzz"',
    ]);
    expect(lines(line('a', { onReply: 'b' }), line('b', { onReply: 'a' }))).toEqual([
      'line "b" replies to the opening line',
    ]);
    expect(lines(line('a', { onReply: 'a' }))).toEqual(['line "a" replies to the opening line']);
    expect(lines(line('a', { onReply: 'b' }), line('b'), line('c', { onReply: 'b' }))).toEqual([
      'line "b" is reached twice',
      'line "c" is not reachable from the first line',
    ]);
    expect(lines(line('a'), line('b'))).toEqual(['line "b" is not reachable from the first line']);
    expect(
      lines(line('a', { onReply: 'b' }), line('b', { onReply: 'c' }), line('c', { onReply: 'b' })),
    ).toEqual(['line "b" is reached twice']);
  });

  test('infoGap needs a player line with an utterance', () => {
    const gap = (lines: StoryLine[]): Storylet => ({ ...infoGap, lines });
    expect(check(gap([line('a')]))).toEqual(['infoGap has no player line']);
    expect(
      check(gap([line('a', { onReply: 'b' }), line('b', { speakerId: 'player' })])),
    ).toEqual(['player line "b" has no utterance']);
  });

  test('leak rule: an NPC may only tell what it may know', () => {
    const tell = (speakerId: string, value: string, requires: Storylet['requires'] = []) =>
      check({
        ...banter,
        actorIds: ['abuela', 'clerk'],
        requires,
        lines: [line('t1', { speakerId, utterance: { act: 'tell', factId: 'bread.location', value } })],
      });
    expect(tell('clerk', 'colmado')).toEqual([]);
    expect(tell('abuela', 'colmado')).toEqual([
      'line "t1" discloses "bread.location=colmado" that "abuela" may not know',
    ]);
    expect(tell('clerk', 'panaderia')).toEqual([
      'line "t1" discloses "bread.location=panaderia" that "clerk" may not know',
    ]);
    expect(
      tell('abuela', 'colmado', [{ actorId: 'abuela', factId: 'bread.location', value: 'colmado' }]),
    ).toEqual([]);
  });

  test('every problem is prefixed with its storylet', () => {
    expect(validateTownLifeCatalog(catalogOf({ ...banter, saliency: 500 }), dictionary)).toEqual([
      'storylet "banter_1": saliency must be a safe integer in [0, 100]',
    ]);
  });
});
