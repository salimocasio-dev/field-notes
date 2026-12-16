// Ports of extension_contracts_test.dart, learning_capabilities_test.dart,
// min_app_test.dart, word_table_test.dart and town_recorded_clips_test.dart.
import { describe, expect, test } from 'vitest';
import {
  a1Done,
  addLearningMinutes,
  type AppInfo,
  appNumber,
  callDone,
  cefrLevel,
  type ClipPlayer,
  courseMinApp,
  type CourseCatalog,
  deleteKey,
  flushProgress,
  isFullyLearned,
  isMet,
  type KeyValueStore,
  markA1Done,
  markCallDone,
  markMet,
  minAppFor,
  minutesOn,
  needsSessionRecheck,
  parseStoryMeta,
  playAtRate,
  presumeSkillSpread,
  presumeSpread,
  progressLanguage,
  type RateOptions,
  recordedClipIds,
  recordLearningOutcome,
  recordStreakDay,
  resolveWord,
  SPANISH,
  stageMax,
  type StoryMeta,
  storyMetaToJson,
  streakFreezes,
  supportsMinApp,
  type TownEngine,
  type TownPack,
  UnsupportedCapabilityError,
  wordTableOf,
} from '../src/index';
import { plainStore } from './fakes';

describe('optional progress capabilities', () => {
  test('a plain store gets the fallbacks', () => {
    const minutes: number[] = [];
    const store = plainStore({ addMinutes: (value) => minutes.push(value) });
    expect(() => {
      flushProgress(store);
      markCallDone(store, 'c');
      markMet(store, 'w');
      markA1Done(store);
    }).not.toThrow();
    expect(callDone(store, 'c')).toBe(false);
    expect(isMet(store, 'w')).toBe(false);
    expect(needsSessionRecheck(store, 'w')).toBe(false);
    expect(isFullyLearned(store, 'w')).toBe(false);
    expect(progressLanguage(store)).toBe(SPANISH);
    expect(minutesOn(store, '2026-11-25')).toBe(0);
    expect(stageMax(store)).toBe(4);
    expect(streakFreezes(store)).toBeNull();
    addLearningMinutes(store, 3.5);
    recordStreakDay(store);
    expect(minutes).toEqual([3.5, 0]);
  });

  test('a flushable store is flushed once per call', () => {
    let flushes = 0;
    const store = { ...plainStore(), flush: () => (flushes += 1) };
    flushProgress(store);
    flushProgress(store);
    expect(flushes).toBe(2);
  });

  test('a streak-day store never goes through addMinutes', () => {
    const learning: number[] = [];
    let days = 0;
    const store = {
      ...plainStore(),
      addLearningMinutes: (value: number) => learning.push(value),
      recordStreakDay: () => (days += 1),
    };
    addLearningMinutes(store, 2.5);
    recordStreakDay(store);
    expect(learning).toEqual([2.5]);
    expect(days).toBe(1);
  });

  test('a language-aware store answers for itself', () => {
    const store = {
      ...plainStore(),
      language: { ...SPANISH, code: 'ar' },
      minutesOn: (day: string) => (day === '2026-11-25' ? 14.5 : 0),
      stageMax: 5,
      streakFreezes: 2,
    };
    expect(progressLanguage(store).code).toBe('ar');
    expect(minutesOn(store, '2026-11-25')).toBe(14.5);
    expect(minutesOn(store, '2026-11-24')).toBe(0);
    expect(stageMax(store)).toBe(5);
    expect(streakFreezes(store)).toBe(2);
  });

  test('skill placement delegates unchanged, and throws when unsupported', () => {
    const rng = { next: () => 0.5 };
    const words = ['a', 'b'];
    const calls: unknown[][] = [];
    const store = {
      ...plainStore(),
      presumeSkillSpread: (...args: unknown[]) => {
        calls.push(args);
        return ['a'];
      },
    };
    const options = { rng, minDays: 3, maxDays: 9 };
    expect(presumeSkillSpread(store, 'mouth', words, options)).toEqual(['a']);
    expect(calls).toEqual([['mouth', words, options]]);
    expect(() => presumeSkillSpread(plainStore(), 'read', ['a'], options)).toThrow(
      UnsupportedCapabilityError,
    );
  });

  test('presumeSpread keeps the Dart defaults, and falls back to presume', () => {
    const rng = { next: () => 0.5 };
    const spread: unknown[] = [];
    const town = {
      ...plainStore(),
      isMet: () => true,
      needsSessionRecheck: () => true,
      markMet: () => undefined,
      isFullyLearned: () => true,
      presumeSpread: (...args: unknown[]) => spread.push(args[3]),
    };
    presumeSpread(town, ['a'], [], [], { rng });
    presumeSpread(town, ['a'], [], [], { rng, minDays: 2, maxDays: 3 });
    expect(spread).toEqual([
      { rng, minDays: 14, maxDays: 21 },
      { rng, minDays: 2, maxDays: 3 },
    ]);
    expect(isMet(town, 'a')).toBe(true);

    const presumed: unknown[] = [];
    const plain = plainStore({ presume: (...args) => presumed.push(args) });
    presumeSpread(plain, ['a'], ['s'], [1], { rng });
    expect(presumed).toEqual([[['a'], ['s'], [1]]]);
  });
});

describe('level progress', () => {
  const level = (result: Record<string, unknown> | null): [string, boolean] => {
    const store = plainStore({ levelResult: result });
    return [cefrLevel(store), a1Done(store)];
  };

  test.each([null, {}])('%j is A1 and not done', (result) => {
    expect(level(result)).toEqual(['A1', false]);
  });

  test.each(['A1', 'A2', 'B1', 'B2', 'C1', 'C2'])('reads %s', (cefr) => {
    expect(level({ cefr })).toEqual([cefr, cefr !== 'A1']);
  });

  test.each<[string, string, boolean]>([
    [' a1 ', 'A1', false],
    ['a2', 'A2', true],
    [' b1\t', 'B1', true],
    [' c2 ', 'C2', true],
  ])('normalises %j', (cefr, expected, done) => {
    expect(level({ cefr })).toEqual([expected, done]);
  });

  test.each(['', '   ', 'Z9', 'A0', 123, true, null])('%j is not a level', (cefr) => {
    expect(level({ cefr })).toEqual(['A1', false]);
  });

  test.each([true, 1, 1795104000000, 'yes'])('a1Done %j lifts to at least A2', (value) => {
    expect(level({ a1Done: value })).toEqual(['A2', true]);
    expect(level({ cefr: 'A1', a1Done: value })).toEqual(['A2', true]);
    expect(level({ cefr: 'Z9', a1Done: value })).toEqual(['A2', true]);
    expect(level({ cefr: 'B1', a1Done: value })).toEqual(['B1', true]);
  });

  test.each([null, false, 0, Number.NaN, ''])('a1Done %j does nothing', (value) => {
    expect(level({ a1Done: value })).toEqual(['A1', false]);
    expect(level({ cefr: 'A2', a1Done: value })).toEqual(['A2', true]);
  });

  test('a level-aware store wins over levelResult', () => {
    let marked = 0;
    const store = {
      ...plainStore({ levelResult: { cefr: 'C1', a1Done: true } }),
      cefrLevel: 'A1',
      a1Done: false,
      markA1Done: () => (marked += 1),
    };
    expect([cefrLevel(store), a1Done(store)]).toEqual(['A1', false]);
    markA1Done(store);
    expect(marked).toBe(1);
  });
});

describe('players, stores, engines and packs', () => {
  test('playAtRate falls back to play', async () => {
    const plays: unknown[][] = [];
    const player = {
      play: (...args: unknown[]) => {
        plays.push(args);
        return Promise.resolve(false);
      },
    } as unknown as ClipPlayer;
    expect(await playAtRate(player, 'clip_1', { rate: 0.75, limitMs: 800 })).toBe(false);
    expect(plays).toEqual([['clip_1', 800]]);

    const rates: [string, RateOptions | undefined][] = [];
    const speed = {
      ...player,
      playAtRate: (clipId: string, options?: RateOptions) => {
        rates.push([clipId, options]);
        return Promise.resolve(true);
      },
    };
    expect(await playAtRate(speed, 'c1')).toBe(true);
    expect(rates).toEqual([['c1', { rate: 1, limitMs: null }]]);
  });

  test('delete needs the capability', async () => {
    const data = new Map([['k', 'v']]);
    const store: KeyValueStore = {
      read: (key) => data.get(key) ?? null,
      write: (key, value) => {
        data.set(key, value);
        return Promise.resolve();
      },
    };
    await expect(deleteKey(store, 'k')).rejects.toThrow(UnsupportedCapabilityError);
    expect(store.read('k')).toBe('v');
    const deletable = {
      ...store,
      delete: (key: string) => {
        data.delete(key);
        return Promise.resolve();
      },
    };
    await deleteKey(deletable, 'k');
    expect(store.read('k')).toBeNull();
  });

  test('a learning outcome is recorded only by an engine that can', () => {
    const outcome = { outcomeId: 'o1', occurredAtMs: 1234, wordId: 'w1', skill: 'read', ok: true };
    const calls: unknown[] = [];
    for (const answer of [true, false]) {
      const engine = {
        recordLearningOutcome: (given: unknown) => {
          calls.push(given);
          return answer;
        },
      } as unknown as TownEngine;
      expect(recordLearningOutcome(engine, { ...outcome, skill: 'read' })).toBe(answer);
    }
    expect(calls).toEqual([outcome, outcome]);
    expect(recordLearningOutcome({} as TownEngine, { ...outcome, skill: 'ear' })).toBe(false);
  });

  test('recordedClipIds is null only when the pack does not say', () => {
    expect(recordedClipIds({} as TownPack)).toBeNull();
    const recorded = { recordedClipIds: new Set(['a', 'b']) } as unknown as TownPack;
    expect(recordedClipIds(recorded)).toEqual(new Set(['a', 'b']));
    const none = { recordedClipIds: new Set<string>() } as unknown as TownPack;
    expect(recordedClipIds(none)).toEqual(new Set());
  });
});

function catalog(stories: Record<string, StoryMeta>, extra: object = {}): CourseCatalog {
  return { meta: (id: string) => stories[id] ?? null, ...extra } as unknown as CourseCatalog;
}

function meta(id: string, minApp: number | null): StoryMeta {
  return parseStoryMeta(id, { t: id, min: 3, ...(minApp === null ? {} : { minApp }) });
}

describe('minimum app number', () => {
  const stories = {
    plain: meta('plain', null),
    low: meta('low', 12),
    high: meta('high', 20),
  };

  test('story minApp is read and written only when present', () => {
    expect(storyMetaToJson(stories.plain)).toEqual({ t: 'plain', min: 3 });
    expect(storyMetaToJson(stories.low)).toEqual({ t: 'low', min: 3, minApp: 12 });
    expect(parseStoryMeta('s', { t: 'a', min: 3, minApp: null }).minApp).toBeNull();
    expect(parseStoryMeta('s', { t: 'a', min: 3, minApp: 17.0 }).minApp).toBe(17);
  });

  test('the higher of course and story applies', () => {
    for (const course of [catalog(stories), catalog(stories, { minApp: null })]) {
      expect(courseMinApp(course)).toBeNull();
      expect(minAppFor(course, 'plain')).toBeNull();
      expect(minAppFor(course, 'low')).toBe(12);
      expect(minAppFor(course, 'unknown')).toBeNull();
    }
    const course = catalog(stories, { minApp: 16 });
    expect(minAppFor(course, 'plain')).toBe(16);
    expect(minAppFor(course, 'low')).toBe(16);
    expect(minAppFor(course, 'high')).toBe(20);
    expect(minAppFor(course, 'unknown')).toBe(16);
  });

  const info = (build: string, extra: object = {}): AppInfo =>
    ({ build, ...extra }) as unknown as AppInfo;

  test.each<[string, number]>([
    ['16', 16],
    ['007', 7],
    ['  42  ', 42],
    ['16+2', 16],
    ['16-rc1', 16],
    ['16.3.1', 16],
    ['dev', 0],
    ['', 0],
    ['-5', 0],
    ['v16', 0],
  ])('build %j is app %i', (build, expected) => {
    expect(appNumber(info(build))).toBe(expected);
  });

  test('an explicit number wins, and unnumbered builds pass', () => {
    expect(appNumber(info('dev', { appNumber: 20 }))).toBe(20);
    expect(appNumber(info('16', { appNumber: -3 }))).toBe(0);
    expect(supportsMinApp(info('16'), null)).toBe(true);
    expect(supportsMinApp(info('16'), 16)).toBe(true);
    expect(supportsMinApp(info('16'), 17)).toBe(false);
    expect(supportsMinApp(info('dev'), 999)).toBe(true);
    expect(supportsMinApp(info('16', { appNumber: 0 }), 999)).toBe(true);
  });
});

describe('word table', () => {
  test('a plain catalog uses only the story words', () => {
    const course = catalog({});
    expect(wordTableOf(course)).toEqual({});
    expect(resolveWord(course, 'bebe', { bebe: 'bebé' })).toBe('bebé');
    for (const words of [{ bebe: '' }, { bebe: 3 }, { otro: 'x' }, null]) {
      expect(resolveWord(course, 'bebe', words)).toBe('bebe');
    }
    expect(resolveWord(course, '-', { '-': '-' })).toBe('-');
  });

  test('a table catalog answers for itself', () => {
    const calls: unknown[][] = [];
    const course = catalog(
      {},
      {
        wordTable: { tu: 'tú' },
        resolveWord: (...args: unknown[]) => {
          calls.push(args);
          return 'tú';
        },
      },
    );
    expect(wordTableOf(course)).toEqual({ tu: 'tú' });
    expect(resolveWord(course, 'tu', { tu: 'tu' })).toBe('tú');
    expect(calls).toEqual([['tu', { tu: 'tu' }]]);
  });
});
