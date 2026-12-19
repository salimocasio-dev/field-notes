import { expect, test, vi } from 'vitest';
import {
  LEGACY_PALABRAS_KEY,
  SHARED_PROGRESS_KEY,
  SPANISH,
  languageProgressKey,
  makeAddedWord,
  makeStoryResult,
  parseSkillRecord,
  supportsAddedWords,
  supportsCallProgress,
  supportsFlush,
  supportsLanguageProgress,
  supportsLevelProgress,
  supportsSkillPlacement,
  supportsStreakDay,
  supportsTownProgress,
  supportsWordKeyMerge,
} from '@coqui/contracts';
import {
  PalabrasStore,
  ProgressStores,
  StudyCalendar,
  recordStreakDayIfMet,
  type TownStreakState,
} from '../src/index';
import { increment, own } from '../src/stored-json';
import { DAY, FakeClock, Keys, fixtureLanguage } from './fakes';

test('answers and saves a partial skill record with no success streak', () => {
  const clock = new FakeClock();
  const key = PalabrasStore.storageKey;
  const keys = new Keys({
    [key]: '{"palabras":{"pan":{"w":"pan","ear":{"n":2,"bien":1,"fallos":1,"aciertos":[]}}}}',
  });
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  const rawEar = (source: PalabrasStore) => own(own(source.raw['palabras'], 'pan'), 'ear');
  expect(rawEar(store)).not.toHaveProperty('seguidas');

  const result = store.answer('pan', 'ear', { ok: true });
  const expected = { n: 3, bien: 2, fallos: 0, seguidas: 1, aciertos: [clock.now] };
  expect(result).toMatchObject(expected);
  expect(rawEar(store)).toMatchObject(expected);
  expect(parseSkillRecord(rawEar(store))).toEqual(result);

  const reloaded = new PalabrasStore(keys, clock, { utcOffset: 0 });
  expect(rawEar(reloaded)).toMatchObject(expected);
  expect(parseSkillRecord(rawEar(reloaded))).toEqual(result);
});

test.each([
  [Number.NaN, 1],
  [Number.POSITIVE_INFINITY, 1],
  [Number.NEGATIVE_INFINITY, 1],
  ['invalid', 1],
  [5, 6],
  [' 2.5 ', 3.5],
  [true, 2],
] as const)('increments %s to %s', (previous, expected) => {
  const record = { n: previous };
  increment(record, 'n');
  expect(record.n).toBe(expected);
});

test('a slow correct answer fills missing counts and advances an absent step', () => {
  const clock = new FakeClock();
  const keys = new Keys({
    [PalabrasStore.storageKey]: '{"palabras":{"pan":{"w":"pan","ear":{"seguidas":1,"aciertos":[]}}}}',
  });
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  expect(store.answer('pan', 'ear', { ok: true, ms: 2001 })).toMatchObject({
    n: 1,
    bien: 1,
    paso: 2,
    seguidas: 0,
    gap: 0,
    due: clock.now,
  });
});

test('an omitted step advances like the default first step on the second success', () => {
  const clock = new FakeClock();
  const ear = { etapa: 2, seguidas: 1, aciertos: [] };
  const palabras = {
    pan: { w: 'pan', ear },
    sol: { w: 'sol', ear: { ...ear, paso: 1 } },
  };
  const keys = new Keys({ [PalabrasStore.storageKey]: JSON.stringify({ palabras }) });
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  const promoted = store.answer('pan', 'ear', { ok: true });
  expect(promoted).toEqual(store.answer('sol', 'ear', { ok: true }));
  expect(promoted).toMatchObject({ paso: 2, seguidas: 0 });
});

test('counts a missing miss counter and caps an absent stage on the third miss', () => {
  const clock = new FakeClock();
  const keys = new Keys({
    [PalabrasStore.storageKey]: '{"palabras":{"pan":{"w":"pan","ear":{"paso":3,"aciertos":[]}}}}',
  });
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  expect(store.answer('pan', 'ear', { ok: false })).toMatchObject({ n: 1, fallos: 1, paso: 2 });
  expect(store.answer('pan', 'ear', { ok: false })).toMatchObject({ n: 2, fallos: 2, paso: 1 });
  const result = store.answer('pan', 'ear', { ok: false });
  expect(result).toMatchObject({ n: 3, fallos: 0, etapa: 0, paso: 1, marca: 1 });
  expect(store.raw['palabras']).toMatchObject({ pan: { ear: { etapa: 0 } } });
});

test('presuming a partial ear skill sets the minimum placement step', () => {
  const clock = new FakeClock();
  const keys = new Keys({
    [PalabrasStore.storageKey]: '{"palabras":{"pan":{"w":"pan","ear":{"etapa":1,"aciertos":[]}}}}',
  });
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  store.presume(['pan'], [], []);
  expect(store.word('pan')?.ear).toMatchObject({ etapa: 3, paso: 2, gap: 1, presunta: 1 });
});

test('enforces intro, same-day and early spacing across independent skills', () => {
  const clock = new FakeClock();
  const keys = new Keys();
  const store = new PalabrasStore(keys, clock, { utcOffset: 0 });
  const start = clock.now;
  const calendar = new StudyCalendar(0);
  const first = store.heard('pan');
  expect(first.ear.due).toBe(calendar.nextMorning(start));
  expect(first.read).toBeNull();
  expect(keys.keys()).toEqual([]);
  expect(store.answer('pan', 'ear', { ok: false, intro: true }).due).toBe(start + 600_000);
  expect(store.answer('pan', 'ear', { ok: true, intro: true })).toMatchObject({
    n: 1,
    bien: 0,
    etapa: 1,
    due: start + 600_000,
    aciertos: [],
  });
  clock.now += 60_000;
  expect(store.answer('pan', 'ear', { ok: true })).toMatchObject({
    n: 2,
    bien: 1,
    gap: 1,
    due: clock.now + DAY,
    aciertos: [],
  });
  const saves = keys.writes.length;
  expect(store.answer('pan', 'ear', { ok: true }).n).toBe(2);
  expect(keys.writes).toHaveLength(saves);

  clock.now += DAY;
  expect(store.answer('pan', 'ear', { ok: true, ms: 2000 }).gap).toBe(2.5);
  clock.now += DAY;
  expect(store.answer('pan', 'ear', { ok: true }).gap).toBe(4);
  expect(store.openForSpeaking('pan')).toBe(true);
  const ear = store.word('pan')?.ear;
  expect(store.answer('pan', 'mouth', { ok: false })).toMatchObject({ bien: 0, fallos: 1, gap: 1 });
  expect(store.isFullyLearned('pan')).toBe(false);
  expect(store.answer('pan', 'mouth', { ok: true, ms: 2001 })).toMatchObject({ bien: 1, gap: 1 });
  expect(store.isFullyLearned('pan')).toBe(true);
  expect(store.word('pan')?.ear).toEqual(ear);
  expect(store.due('read')).toEqual([]);
  expect(store.word('pan')?.read).toBeNull();
  expect(store.answer('pan', 'read', { ok: true })).toMatchObject({ etapa: 3, bien: 1, gap: 2.5 });
});

test('unlock uses distinct civil dates, and mastery needs three successes spanning 14 elapsed days', () => {
  const clock = new FakeClock(Date.parse('2026-11-20T04:59:00Z'));
  const store = new PalabrasStore(new Keys(), clock, { utcOffset: -300 });
  const first = clock.now;
  expect(store.answer('pan', 'ear', { ok: true }).etapa).toBe(3);
  expect(store.openForSpeaking('pan')).toBe(false);
  clock.now += 60_000;
  expect(store.answer('pan', 'ear', { ok: true }).etapa).toBe(3);
  expect(store.openForSpeaking('pan')).toBe(true);
  clock.now = first + 14 * DAY - 1;
  expect(store.answer('pan', 'ear', { ok: true }).etapa).toBe(3);
  clock.now += DAY;
  expect(store.answer('pan', 'ear', { ok: true }).etapa).toBe(PalabrasStore.maxStage);
});

test('presumed spread scales early practice and recheck completes without inflating a schedule', () => {
  const clock = new FakeClock();
  const store = new PalabrasStore(new Keys(), clock, { utcOffset: 0 });
  const rng = { next: vi.fn(() => 0.5) };
  expect(() => store.presumeSkillSpread('ear', ['pan'], { rng, minDays: 2, maxDays: 3 })).toThrow(
    TypeError,
  );
  expect(() => {
    store.presumeSpread(['pan'], [], [], { rng, minDays: 0 });
  }).toThrow(RangeError);
  expect(rng.next).not.toHaveBeenCalled();
  store.presumeSpread(['pan'], [], [], { rng, minDays: 2, maxDays: 2 });
  expect(store.isMet('pan')).toBe(true);
  expect(store.openForSpeaking('pan')).toBe(true);
  clock.now += DAY;
  expect(store.answer('pan', 'ear', { ok: true }).gap).toBe(3.5);
  store.markMet('sol');
  expect(store.needsSessionRecheck('sol')).toBe(true);
  const first = store.answer('sol', 'ear', { ok: false });
  expect(store.needsSessionRecheck('sol')).toBe(true);
  expect(store.answer('sol', 'ear', { ok: true })).toMatchObject({
    etapa: 2,
    gap: 1,
    n: 2,
    bien: 1,
    fallos: 0,
    due: first.due,
    aciertos: [clock.now],
  });
  expect(store.needsSessionRecheck('sol')).toBe(false);
  store.markMet('sol');
  expect(store.needsSessionRecheck('sol')).toBe(false);
});

test('legacy replay keeps UTC activity, the old intro miss and uncapped same-day answers', () => {
  const clock = new FakeClock(Date.parse('2026-03-08T02:00:00Z'));
  const store = new PalabrasStore(new Keys(), clock, {
    utcOffset: 0,
    palabrasJsIntroMiss: true,
    palabrasJsLevel: true,
    palabrasJsScheduler: true,
  });
  expect(store.levelResult).toBeNull();
  const miss = store.answer('pan', 'ear', { ok: false, intro: true });
  // Old local 04:00 + 24h falls at 05:00 after spring forward.
  expect(miss.due).toBe(Date.parse('2026-03-08T09:00:00Z'));
  expect(store.answer('pan', 'ear', { ok: true }).gap).toBe(2.5);
  expect(store.openForSpeaking('pan')).toBe(true);
  expect(store.answer('pan', 'ear', { ok: true }).gap).toBe(6.25);
  store.addMinutes(1);
  expect(store.raw['dias']).toEqual({ '2026-03-08': 1 });
  clock.now += DAY;
  expect(store.streak).toBe(0);
});

test('story progress distinguishes intros and returns, and completion-only records leave words alone', () => {
  const clock = new FakeClock();
  const store = new PalabrasStore(new Keys(), clock, { utcOffset: 0 });
  store.heard('pan');
  clock.now = new StudyCalendar(0).nextMorning(clock.now);
  store.storyFinished(
    makeStoryResult({
      id: '__proto__',
      focusWords: ['sol'],
      backAgain: ['pan'],
      lost: 1,
      log: [
        { word: 'sol', asked: null, got: null, ok: false, ms: null },
        { word: 'pan', asked: null, got: null, ok: true, ms: 1 },
        { word: null, asked: null, got: null, ok: true, ms: null },
      ],
    }),
  );
  expect(store.word('sol')?.ear).toMatchObject({ etapa: 1, due: clock.now + 600_000 });
  expect(store.word('pan')?.ear).toMatchObject({ etapa: 3, gap: 2.5 });
  expect(store.story('__proto__')).toMatchObject({ n: 1, perdido: 1 });
  expect(store.played('__proto__')).toBe(true);
  expect(store.played('constructor')).toBe(false);
  expect(store.streak).toBe(1);
  const words = [...store.words];
  store.markRead('__proto__');
  store.markCallDone('constructor');
  store.listened('toString');
  expect(store.hasRead('__proto__')).toBe(true);
  expect(store.callDone('constructor')).toBe(true);
  expect(store.raw['oidos']).toEqual({ toString: 1 });
  expect([...store.words]).toEqual(words);
});

test('due uses most overdue then JS key order, ignores a missing read and respects explicit at', () => {
  const clock = new FakeClock();
  const store = new PalabrasStore(new Keys(), clock, { utcOffset: 0 });
  for (const word of ['a', '10', '2']) store.answer(word, 'ear', { ok: false, intro: true });
  clock.now -= 1;
  store.answer('__proto__', 'ear', { ok: false, intro: true });
  clock.now += 600_001;
  expect(store.due('ear', 0)).toEqual(['__proto__', '2', '10', 'a']);
  expect(store.due('ear', clock.now - 1)).toEqual(['__proto__']);
  expect(store.due('read')).toEqual([]);
  expect(store.word('constructor')).toBeNull();
});

test('legacy Spanish copy is byte-identical and seeds shared data without overwriting progress', async () => {
  const clock = new FakeClock();
  const es = languageProgressKey('es');
  const old = ' { "palabras": {"pan":{"w":"pan"}}, "dias":{"2026-11-20":2}, "minutos":21 } ';
  const keys = new Keys({ [LEGACY_PALABRAS_KEY]: old });
  const stores = new ProgressStores(keys, clock, { utcOffset: 0 });
  await stores.flush();
  expect(keys.read(es)).toBe(old);
  expect(keys.read(LEGACY_PALABRAS_KEY)).toBe(old);
  expect(stores.minutes).toBe(21);
  expect(stores.streak).toBe(1);
  expect(stores.languagesWithProgress).toEqual(['es']);
  const writes = [...keys.writes];
  const again = new ProgressStores(keys, clock, { utcOffset: 0 });
  expect(again.minutes).toBe(21);
  expect(keys.writes).toEqual(writes);

  const esExisting = '{"palabras":{"suelo":{"w":"suelo"}},"minutos":31}';
  const partial = new Keys({ [LEGACY_PALABRAS_KEY]: old, [es]: esExisting });
  partial.failWriteOnceOn = SHARED_PROGRESS_KEY;
  const first = new ProgressStores(partial, clock);
  expect(partial.read(SHARED_PROGRESS_KEY)).toBeNull();
  await first.flush();
  const recovered = new ProgressStores(partial, clock);
  expect(recovered.minutes).toBe(31);
  expect(partial.read(es)).toBe(esExisting);
  expect(partial.read(LEGACY_PALABRAS_KEY)).toBe(old);
  expect(partial.read(SHARED_PROGRESS_KEY)).toContain('"minutos":31');
  await partial.write(SHARED_PROGRESS_KEY, '{"minutos":44,"idioma":"fr"}');
  const existingShared = new ProgressStores(partial, clock);
  expect(existingShared.minutes).toBe(44);
  expect(existingShared.currentLanguageCode).toBe('fr');
});

test('separate collections share notifications, language selection, and 35 civil minutes buckets', async () => {
  const clock = new FakeClock(Date.parse('2026-03-07T21:00:00Z'));
  const keys = new Keys();
  const left = new ProgressStores(keys, clock);
  const right = new ProgressStores(keys, clock);
  const leftEvents = vi.fn();
  const rightEvents = vi.fn();
  left.changes.subscribe(leftEvents);
  const unsubscribe = right.changes.subscribe(rightEvents);
  const es = left.forLanguage(SPANISH);
  const fr = right.forLanguage(fixtureLanguage('fr'));
  const change = vi.fn();
  fr.changes.subscribe(change);
  es.heard('pan');
  expect(left.hasProgress('es')).toBe(true);
  expect(right.hasProgress('es')).toBe(false);
  await left.flush();
  expect(leftEvents).toHaveBeenCalledTimes(1);
  expect(rightEvents).toHaveBeenCalledTimes(1);
  expect(change).toHaveBeenCalledTimes(1);
  expect(right.languagesWithProgress).toEqual(['es']);
  right.currentLanguageCode = 'fr';
  expect(left.currentLanguageCode).toBe('fr');
  unsubscribe();
  es.addLearningMinutes(1.5);
  expect(fr.minutes).toBe(1.5);
  expect(fr.streak).toBe(0);
  expect(fr.minutesOn('2026-03-07')).toBe(1.5);
  clock.now = Date.parse('2026-04-10T21:00:00Z');
  fr.addLearningMinutes(2);
  expect(left.minutesOn('2026-03-07')).toBe(1.5);
  clock.now += DAY;
  fr.addLearningMinutes(2);
  expect(left.minutesOn('2026-03-07')).toBe(0);
  expect(left.minutes).toBe(5.5);
  await Promise.resolve();
  expect(rightEvents).toHaveBeenCalledTimes(1);
  left.dispose();
  right.dispose();
});

test('shared delayed KV writes stay ordered and collection flush waits for them', async () => {
  class DelayedKeys extends Keys {
    override async write(key: string, value: string): Promise<void> {
      await Promise.resolve();
      await super.write(key, value);
    }
  }
  const keys = new DelayedKeys();
  const clock = new FakeClock();
  const first = new ProgressStores(keys, clock);
  const firstLanguage = first.forLanguage(SPANISH);
  firstLanguage.heard('pan', { save: true });
  firstLanguage.addLearningMinutes(2);
  const second = new ProgressStores(keys, clock);
  expect(second.minutes).toBe(2);
  second.forLanguage(fixtureLanguage('fr')).addLearningMinutes(3);
  second.currentLanguageCode = 'fr';
  await second.flush();
  expect(keys.read(SHARED_PROGRESS_KEY)).toContain('"minutos":5');
  expect(keys.read(SHARED_PROGRESS_KEY)).toContain('"idioma":"fr"');
  expect(keys.read(languageProgressKey('es'))).toContain('"pan"');
});

test('added-word migration folds earned aliases, keeps legacy goals and cleans synthetic reviews', () => {
  const clock = new FakeClock();
  const store = new PalabrasStore(new Keys(), clock, {
    utcOffset: 0,
    courseWords: ['  Claro  ', 'Pan'],
  });
  store.import(
    JSON.stringify({
      extra: ['  CLARO  ', 'quiero leer', 'pan', 'pan', 4],
      palabras: {
        PAN: {
          w: 'PAN',
          primera: 10,
          oida: 2,
          ear: { etapa: 2, n: 2, bien: 1, ultima: 40, aciertos: [40], marker: 'kept' },
        },
        pan: {
          w: 'pan',
          primera: 5,
          oida: 1,
          ear: { etapa: 3, n: 1, bien: 1, ultima: 20, aciertos: [20] },
        },
      },
    }),
  );
  expect(store.raw['extra']).toEqual(['quiero leer', 4]);
  expect(store.addedWords).toMatchObject([
    { word: 'Claro', source: 'migrated' },
    { word: 'Pan', source: 'migrated' },
  ]);
  expect(store.raw['palabras']).toMatchObject({
    pan: {
      primera: 5,
      oida: 3,
      ear: { etapa: 2, n: 3, bien: 2, aciertos: [20, 40], marker: 'kept' },
    },
  });
  expect(store.word('PAN')).toBeNull();
  expect(store.word('claro')?.ear.due).toBe(clock.now);
  expect(store.migrateLegacyExtra(['pan', 'claro'])).toEqual([]);
  expect(store.removeAddedWord('CLARO')).toBe(true);
  expect(store.word('claro')).toBeNull();
  expect(store.removeAddedWord('Pan')).toBe(true);
  expect(store.word('pan')?.ear.n).toBe(3);
  store.addAddedWord(makeAddedWord({ word: 'Luna', addedAt: clock.now, meaning: 'moon' }));
  expect(store.editAddedWord('luna', { clearMeaning: true, sentence: 'La luna.' })).toMatchObject({
    meaning: null,
    sentence: 'La luna.',
  });
});

test('own keys and extensions survive load, persistence, imports and exact renames', () => {
  const store = new PalabrasStore(new Keys(), new FakeClock());
  store.import(
    '{"__proto__":{"test":1},"palabras":{"pan":{"w":"pan","__proto__":{"custom":3}}},"ajustes":{"constructor":7}}',
  );
  expect(store.setting('constructor')).toBe(7);
  store.setSetting('__proto__', { kept: 2 });
  expect(store.setting('__proto__')).toEqual({ kept: 2 });
  expect(store.mergeWordKey('pan', '__proto__')).toBe(true);
  expect(store.word('__proto__')?.w).toBe('__proto__');
  expect(store.export()).toContain('"__proto__":{"custom":3}');
  expect(store.export()).toContain('"__proto__":{"test":1}');
  expect(store.word('toString')).toBeNull();
  const valid = store.export();
  expect(() => {
    store.import('{"palabras":{"bad":{}}}');
  }).toThrow(SyntaxError);
  expect(store.export()).toBe(valid);
});

test('progress capabilities and check files preserve a zero score and a higher CEFR level', () => {
  const clock = new FakeClock();
  const store = new PalabrasStore(new Keys(), clock);
  for (const supports of [
    supportsAddedWords,
    supportsCallProgress,
    supportsFlush,
    supportsLanguageProgress,
    supportsLevelProgress,
    supportsSkillPlacement,
    supportsStreakDay,
    supportsTownProgress,
    supportsWordKeyMerge,
  ])
    expect(supports(store)).toBe(true);
  store.import(
    '{"checks":{"skills":{"reading":{"skill":"reading","points":0,"level":"belowA1","completedAtMs":0}}}}',
  );
  expect(store.hasProgress).toBe(true);
  expect(store.skillCheckResult('reading')?.points).toBe(0);
  store.presume([], [], [], 'B1');
  store.markA1Done();
  store.presume([], [], [], 'A1');
  expect(store.cefrLevel).toBe('B1');
  expect(store.a1Done).toBe(true);
});

test.each(['need', 'new word', 'saved word'] as const)(
  'Town counts %s work only with all needs cleared',
  (activity) => {
    // UTC day and study day intentionally differ.
    const clock = new FakeClock(Date.parse('2026-11-21T01:00:00Z'));
    const store = new PalabrasStore(new Keys(), clock, { utcOffset: -300 });
    const record = vi.spyOn(store, 'recordStreakDay');
    const state: TownStreakState = {
      lastRealDayUtc: '2026-11-21',
      streakRecordedDayUtc: null,
      needsClearedToday: activity === 'need' ? 1 : 0,
      newWordsMetToday: activity === 'new word' ? 1 : 0,
      savedWordCompletedToday: activity === 'saved word',
      hasAnyNeed: true,
    };
    store.addLearningMinutes(7);
    recordStreakDayIfMet(state, store);
    expect(state.streakRecordedDayUtc).toBeNull();
    expect(store.streak).toBe(0);
    const cleared = { ...state, hasAnyNeed: false };
    record.mockImplementationOnce(() => {
      expect(cleared.streakRecordedDayUtc).toBe(state.lastRealDayUtc);
      PalabrasStore.prototype.recordStreakDay.call(store);
    });
    recordStreakDayIfMet(cleared, store);
    recordStreakDayIfMet(cleared, store);
    expect(record).toHaveBeenCalledTimes(1);
    expect(store.streak).toBe(1);
    expect(store.raw['dias']).toEqual({ '2026-11-20': 1 });
    expect(store.minutes).toBe(7);
  },
);
