import { describe, expect, test } from 'vitest';
import {
  TOWN_CALL_KEY_WORDS,
  TOWN_CALL_MAX_WORDS,
  TOWN_CALL_MIN_WORDS,
  callBriefToJson,
  isTownCallBrief,
  makeCallBrief,
  makeTownCallMeta,
  parseCallBrief,
  parseTownCallMeta,
  type TownCallMeta,
} from '../src/index';

const fixture: TownCallMeta = {
  callId: 'call_a1_1',
  stage: 'a1_1',
  keyWords: ['phrase_hello', 'item_mom', 'adv_well'],
  words: [
    'phrase_hello',
    'item_mom',
    'adv_well',
    'item_grandparent',
    'item_sister',
    'item_family',
    'item_house',
    'adv_here',
    'phrase_how_are_you',
    'phrase_see_you_tomorrow',
  ],
  catalogVersion: 'es-town-calls-1',
};

const townJson = {
  id: 'call_a1_1',
  title: '¿Quién está en casa?',
  minutos: 5,
  job: 'Tell Juan who is home and how you are.',
  opening: '¡Hola! Soy Juan. ¿Cómo estás?',
  town: fixture,
};

const townText =
  '{"id":"call_a1_1","title":"¿Quién está en casa?","minutos":5,"job":"Tell Juan who is home and how you are.",' +
  '"opening":"¡Hola! Soy Juan. ¿Cómo estás?","town":{"callId":"call_a1_1","stage":"a1_1",' +
  '"keyWords":["phrase_hello","item_mom","adv_well"],"words":["phrase_hello","item_mom","adv_well",' +
  '"item_grandparent","item_sister","item_family","item_house","adv_here","phrase_how_are_you",' +
  '"phrase_see_you_tomorrow"],"catalogVersion":"es-town-calls-1"}}';

const meta = (over: Partial<Record<keyof TownCallMeta, unknown>>): TownCallMeta =>
  ({ ...fixture, ...over }) as TownCallMeta;
const words = (n: number): string[] => Array.from({ length: n }, (_, i) => (i < 3 ? fixture.keyWords[i] ?? '' : `w${String(i)}`));

describe('Town call metadata', () => {
  test('constants', () => {
    expect([TOWN_CALL_KEY_WORDS, TOWN_CALL_MIN_WORDS, TOWN_CALL_MAX_WORDS]).toEqual([3, 6, 12]);
  });

  test('a legacy brief has no town', () => {
    const json = { minutos: 3, job: 'Saluda', opening: 'Hola' };
    const brief = parseCallBrief('casa', json);
    expect('town' in brief).toBe(false);
    expect(isTownCallBrief(brief)).toBe(false);
    expect(JSON.stringify(callBriefToJson(brief))).toBe('{"minutos":3,"job":"Saluda","opening":"Hola"}');
    expect('town' in parseCallBrief('casa', { ...json, town: null })).toBe(false);
  });

  test('a Town brief parses, freezes and round-trips', () => {
    const brief = parseCallBrief('family_house', townJson);
    expect(isTownCallBrief(brief)).toBe(true);
    expect(brief.town).toEqual(fixture);
    expect(Object.isFrozen(brief.town)).toBe(true);
    expect(Object.isFrozen(brief.town?.keyWords)).toBe(true);
    expect(Object.isFrozen(brief.town?.words)).toBe(true);
    const text = JSON.stringify(callBriefToJson(brief));
    expect(text).toBe(townText);
    expect(parseCallBrief('family_house', JSON.parse(text))).toEqual(brief);
  });

  test('makeCallBrief with town only adds the town key', () => {
    const base = { placeId: 'casa', minutes: 3, job: 'Saluda', opening: 'Hola' };
    const plain = makeCallBrief(base);
    const withTown = makeCallBrief({ ...base, town: fixture });
    const { town, ...rest } = withTown;
    expect(rest).toEqual(plain);
    expect(town).toEqual(fixture);
    expect('town' in makeCallBrief({ ...base, town: null })).toBe(false);
  });

  test('invalid metadata throws TypeError', () => {
    const bad: TownCallMeta[] = [
      meta({ keyWords: ['phrase_hello', 'item_mom'] }),
      meta({ keyWords: [...fixture.keyWords, 'item_house'] }),
      meta({ keyWords: ['phrase_hello', 'phrase_hello', 'item_mom'] }),
      meta({ keyWords: ['phrase_hello', 'item_mom', 'not_in_words'] }),
      meta({ words: words(5) }),
      meta({ words: words(13) }),
      meta({ words: [...words(6).slice(0, 5), 'w3'] }),
      meta({ callId: '  ' }),
      meta({ stage: '' }),
      meta({ catalogVersion: ' ' }),
      meta({ callId: 'a'.repeat(129) }),
      meta({ stage: 5 }),
    ];
    for (const value of bad) {
      expect(() => makeTownCallMeta(value)).toThrow(TypeError);
      expect(() => makeTownCallMeta(value)).toThrow(/^TownCallMeta\./);
    }
    expect(() => parseTownCallMeta({ ...fixture, words: [...fixture.words.slice(0, 9), 5] })).toThrow(TypeError);
    expect(() => parseTownCallMeta('x')).toThrow(TypeError);
    expect(() => parseCallBrief('x', { ...townJson, town: [] })).toThrow(TypeError);
    expect(() => parseCallBrief('x', { ...townJson, town: 'call_a1_1' })).toThrow(TypeError);
  });

  test('6 and 12 words are accepted', () => {
    expect(makeTownCallMeta(meta({ words: words(6) })).words).toHaveLength(6);
    expect(makeTownCallMeta(meta({ words: words(12) })).words).toHaveLength(12);
    expect(makeTownCallMeta(meta({ callId: 'a'.repeat(128) })).callId).toHaveLength(128);
  });
});
