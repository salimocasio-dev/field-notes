// Port of repaso_serving_test.dart, and the "due today" rule with an injected local day.
import { describe, expect, test } from 'vitest';
import {
  RepasoServing,
  SPANISH,
  makeAddedWord,
  makeLanguage,
  repasoServing,
  type ProgressStore,
  type RepasoWord,
} from '../src/index';
import { must, plainCourse } from './fakes';
import {
  UTC_DAY,
  data as makeData,
  learner,
  pair,
  pairLine,
  played,
  sentence,
  serving,
  word,
} from './repaso-support';

// puerta: a pair of pictures and its own sentence; mesa: no pair, one ¿Qué oyes? sentence of
// story s1; sol and luna: two met words that are in no sentence of it (the two wrong tiles);
// sin: nothing a game can use.
const data = makeData(
  [
    sentence('a', 's1', 'Abuela pone la mesa.', { forbidden: ['mesa'] }),
    sentence('b', 's2', 'Mira la puerta.', { forbidden: ['puerta'] }),
  ],
  [
    word('puerta', { sentences: [1], pairLines: [pairLine('p', 'Esta es la puerta.')] }),
    word('mesa', { sentences: [0] }),
    word('sol'),
    word('luna'),
    word('sin'),
  ],
);

function met(...words: string[]): ProgressStore {
  return learner({ met: words, stories: { s1: played() } });
}
const all = ['puerta', 'mesa', 'sol', 'luna', 'sin'];

describe('which words Repaso can serve', () => {
  test('a word with a picture pair is served by the pair\'s own sentence, whatever stories he has finished', () => {
    const s = serving(data, learner({ met: all }), { pairs: ['puerta'] });
    expect(s.canServe('puerta')).toBe(true);
    expect(s.cualLines(must(data.word('puerta'))).map((line) => line.clip)).toEqual(['p']);
    expect(s.gamesFor('puerta')).toEqual(['cual']);
  });

  test('a word with no pair has no ¿Cuál? lines', () => {
    const s = serving(data, met(...all));
    expect(s.cualLines(must(data.word('puerta')))).toEqual([]);
    expect(s.hasPair(must(data.word('puerta')))).toBe(false);
  });

  test('a ¿Cuál? line of another story needs that story finished', () => {
    const d = makeData([], [
      word('puerta', {
        pairLines: [pairLine('own', 'a'), pairLine('s1line', 'b', 's1'), pairLine('s2line', 'c', 's2')],
      }),
    ]);
    const s = serving(d, learner({ met: ['puerta'], stories: { s1: played() } }), {
      pairs: ['puerta'],
    });
    expect(s.cualLines(must(d.word('puerta'))).map((line) => line.clip)).toEqual(['own', 's1line']);
  });

  test('a word with no pair is served by ¿Qué oyes? only from a finished story, with two fair wrong tiles', () => {
    expect(serving(data, met(...all)).canServe('mesa')).toBe(true);
    expect(serving(data, learner({ met: all, stories: {} })).canServe('mesa')).toBe(false);
    expect(serving(data, met('mesa', 'sol')).canServe('mesa')).toBe(false);
    expect(serving(data, met(...all)).canServe('sin')).toBe(false);
    expect(serving(data, met(...all)).canServe('nada')).toBe(false);
  });

  test('the wrong tiles are met words that are in no word of the sentence', () => {
    const s = serving(data, met(...all));
    const tiles = s.wrongTileChoices(must(data.word('mesa')), must(data.sentences[0]));
    expect(tiles.map((t) => t.word)).toEqual(['puerta', 'sol', 'luna', 'sin']);

    const withSol = makeData(
      [sentence('a', 's1', 'El sol sale.', { forbidden: ['sol'] })],
      [word('mesa', { sentences: [0] }), word('sol'), word('luna')],
    );
    const t = serving(withSol, met('mesa', 'sol', 'luna')).wrongTileChoices(
      must(withSol.word('mesa')),
      must(withSol.sentences[0]),
    );
    expect(t.map((x) => x.word)).toEqual(['luna']);
  });

  test('a tile is not offered when the target, the sentence or a forbidden word keeps it apart', () => {
    const d = makeData(
      [sentence('a', 's1', 'Abuela pone la mesa.', { forbidden: ['mesa', 'sol'] })],
      [
        word('mesa', { sentences: [0], apart: ['luna'] }),
        word('sol', { apart: ['estrella'] }),
        word('luna'),
        word('estrella'),
        word('nube', { apart: ['mesa'] }),
        word('cielo'),
        word('gran cielo'),
      ],
    );
    const s = serving(d, met('mesa', 'sol', 'luna', 'estrella', 'nube', 'cielo', 'gran cielo'));
    const target = must(d.word('mesa'));
    const sentenceOf = must(d.sentences[0]);
    expect(s.wrongTileChoices(target, sentenceOf).map((w) => w.word)).toEqual(['cielo', 'gran cielo']);
    expect(s.wrongTileChoices(target, sentenceOf, { singleWords: true }).map((w) => w.word)).toEqual([
      'cielo',
    ]);
  });

  test('a sentence not for hearing is no ¿Qué oyes?', () => {
    const d = makeData([sentence('a', 's1', 'Abuela pone la mesa.', { hear: false })], [
      word('mesa', { sentences: [0] }),
      word('sol'),
      word('luna'),
    ]);
    const s = serving(d, met('mesa', 'sol', 'luna'));
    expect(s.hearSentences(must(d.word('mesa')))).toEqual([]);
    expect(s.canServe('mesa')).toBe(false);
  });

  test('words are looked up by exact text or by their folded key', () => {
    const d = makeData([], [word('Puerta', { pairLines: [pairLine('p', 'x')] })]);
    const s = serving(d, learner({ met: ['Puerta'] }), { pairs: ['Puerta'] });
    expect(s.courseWord('Puerta')?.word).toBe('Puerta');
    expect(s.courseWord('  puerta ')?.word).toBe('Puerta');
    expect(s.isCourseWord('puerta')).toBe(true);
    expect(s.isCourseWord('mesa')).toBe(false);
    expect(s.canServe('puerta')).toBe(true);
  });

  test('the words he has met are in the data\'s order, and an added word counts as met', () => {
    const added = makeAddedWord({ word: 'luna', addedAt: 1 });
    const s = serving(data, learner({ met: ['sol', 'mesa'], added: [added] }));
    expect(s.met.map((w) => w.word)).toEqual(['mesa', 'sol', 'luna']);
  });
});

describe('¿Qué significa?', () => {
  function meaning(
    words: RepasoWord[],
    metWords: string[],
    extra: { readonly added?: ReturnType<typeof makeAddedWord>[] } = {},
  ) {
    const d = makeData([], words);
    return {
      d,
      s: serving(d, learner({ met: metWords, ...(extra.added ? { added: extra.added } : {}) })),
    };
  }

  test('wrong choices: met words in data order with another meaning, not apart', () => {
    const target = word('color', { meaning: 'what color?' });
    const { s } = meaning(
      [
        word('agua', { meaning: 'water' }),
        target,
        word('frio', { meaning: 'cold' }),
        word('calor', { meaning: 'hot' }),
        word('empty', { meaning: '  ' }),
        word('same', { meaning: ' WHAT color? ' }),
        word('apart', { meaning: 'x', apart: ['color'] }),
        word('mapart', { meaning: 'y', meaningApart: ['color'] }),
      ],
      ['color', 'agua', 'calor', 'empty', 'same', 'apart', 'mapart'],
    );
    expect(s.meaningWrongChoices(target).map((w) => w.word)).toEqual(['agua', 'calor']);
    expect(s.meaningWrongChoices(word('nada')).length).toBe(0);
    expect(s.meaningWrongChoices(word('blank', { meaning: ' ' }))).toEqual([]);
  });

  test('canServeMeaning needs a solo clip, a non-cognate meaning and a mutually fair pair', () => {
    const base = { solo: 'clip', meaning: 'house' };
    const pool = [word('agua', { meaning: 'water' }), word('fuego', { meaning: 'fire' })];
    const ok = (target: RepasoWord, others: RepasoWord[] = pool) => {
      const { s } = meaning([target, ...others], [target.word, ...others.map((o) => o.word)]);
      return s.canServeMeaning(target);
    };
    expect(ok(word('casa', base))).toBe(true);
    expect(ok(word('casa', { ...base, solo: null }))).toBe(false);
    expect(ok(word('casa', { ...base, solo: '  ' }))).toBe(false);
    expect(ok(word('casa', { ...base, meaning: null }))).toBe(false);
    expect(ok(word('casa', { ...base, meaning: ' ' }))).toBe(false);
    expect(ok(word('Casa', { ...base, meaning: ' casa ' }))).toBe(false);
    expect(ok(word('casa', base), [must(pool[0])])).toBe(false);
    // two choices that are not a fair pair (same meaning), then a third that makes one
    const same = [word('a', { meaning: 'water' }), word('b', { meaning: 'water' })];
    expect(ok(word('casa', base), same)).toBe(false);
    expect(ok(word('casa', base), [...same, word('c', { meaning: 'fire' })])).toBe(true);
    // choices that are apart from each other
    const apart = [word('a', { meaning: 'x', apart: ['b'] }), word('b', { meaning: 'y' })];
    expect(ok(word('casa', base), apart)).toBe(false);
  });

  test('a word with no pair and no finished hearing sentence is servable when canServeMeaning is true', () => {
    const target = word('casa', { solo: 'clip', meaning: 'house', scoring: 'none' });
    const { s } = meaning(
      [target, word('agua', { meaning: 'water' }), word('fuego', { meaning: 'fire' })],
      ['casa', 'agua', 'fuego'],
    );
    expect(s.servable(target)).toBe(true);
    expect(s.gamesFor('casa')).toEqual(['meaning']);
  });

  test('an added course word may use every course word as a wrong choice when met words do not make a pair', () => {
    const target = word('casa', { solo: 'clip', meaning: 'house' });
    const added = makeAddedWord({ word: 'casa', addedAt: 1 });
    const words = [target, word('agua', { meaning: 'water' }), word('fuego', { meaning: 'fire' })];
    const withAdded = meaning(words, ['casa'], { added: [added] });
    expect(withAdded.s.canServeMeaning(target)).toBe(false);
    expect(withAdded.s.servable(target)).toBe(true);
    expect(withAdded.s.gamesFor('casa')).toEqual(['meaning']);
    // not added: the same words do not serve it
    const notAdded = meaning(words, ['casa']);
    expect(notAdded.s.servable(target)).toBe(false);
  });

  test('meaningWrongChoicesForAdded prefers met words and falls back to all course words', () => {
    const added = makeAddedWord({ word: 'perro', meaning: 'dog', addedAt: 1 });
    const words = [
      word('agua', { meaning: 'water' }),
      word('fuego', { meaning: 'fire' }),
      word('gato', { meaning: 'dog' }),
      word('perro', { meaning: 'dog' }),
      word('nube', { meaning: 'cloud' }),
    ];
    const d = makeData([], words);
    const mutual = serving(d, learner({ met: ['agua', 'fuego'], added: [added] }));
    expect(mutual.meaningWrongChoicesForAdded(added).map((w) => w.word)).toEqual(['agua', 'fuego']);
    const lonely = serving(d, learner({ met: ['agua'], added: [added] }));
    expect(lonely.meaningWrongChoicesForAdded(added).map((w) => w.word)).toEqual([
      'agua',
      'fuego',
      'nube',
    ]);
    const noMeaning = makeAddedWord({ word: 'x', addedAt: 1 });
    expect(lonely.meaningWrongChoicesForAdded(noMeaning)).toEqual([]);
  });
});

describe('the games a word has', () => {
  const rich = makeData(
    [
      sentence('a', 's1', 'Abuela pone la mesa.', { build: true, forbidden: ['mesa'] }),
      sentence('b', 's2', 'Mira la mesa.', { hear: true, build: true, forbidden: ['mesa'] }),
    ],
    [
      word('mesa', {
        solo: 'clip',
        meaning: 'table',
        sentences: [0, 1],
        pairLines: [pairLine('p', 'x')],
        say: [
          { clip: 'd1', story: 's1', text: 'La mesa', forms: [], before: 'q', picture: null },
          { clip: 'd2', story: 's2', text: 'La mesa', forms: [], before: 'q', picture: null },
        ],
      }),
      word('sol', { meaning: 'sun' }),
      word('luna', { meaning: 'moon' }),
      word('nube', { meaning: 'cloud' }),
    ],
  );

  test('every game is there once its story is finished, in the Dart order', () => {
    const s = serving(rich, learner({ met: ['mesa', 'sol', 'luna', 'nube'], stories: { s1: played() } }), {
      pairs: ['mesa'],
    });
    expect(s.gamesFor('mesa')).toEqual(['cual', 'meaning', 'hear', 'match', 'say', 'build']);
    expect(s.canServeGame('mesa', 'build')).toBe(true);
    expect(s.canServeGame('sol', 'build')).toBe(false);
  });

  test('without a finished story only ¿Cuál? and ¿Qué significa? remain', () => {
    const s = serving(rich, learner({ met: ['mesa', 'sol', 'luna', 'nube'], stories: {} }), {
      pairs: ['mesa'],
    });
    expect(s.gamesFor('mesa')).toEqual(['cual', 'meaning']);
  });

  test('a story finished only for the Dilo line of that story gives Dilo', () => {
    const s = serving(rich, learner({ met: ['mesa'], stories: { s2: played() } }));
    expect(s.gamesFor('mesa')).toEqual(['match', 'say', 'build']);
  });

  test('a word the data does not know has none', () => {
    expect(serving(rich, learner()).gamesFor('zzz')).toEqual([]);
  });

  test('a learner-added word: meaning when it differs, hear, match, say, build when its sentence has two words', () => {
    const d = makeData([], []);
    const plain = makeAddedWord({ word: 'perro', addedAt: 1 });
    const full = makeAddedWord({ word: 'gato', meaning: 'cat', sentence: 'el gato duerme', addedAt: 2 });
    const same = makeAddedWord({ word: 'Taco', meaning: 'taco', sentence: 'taco', addedAt: 3 });
    const s = serving(d, learner({ added: [plain, full, same] }));
    expect(s.gamesFor('perro')).toEqual(['hear', 'match', 'say']);
    expect(s.gamesFor('gato')).toEqual(['meaning', 'hear', 'match', 'say', 'build']);
    expect(s.gamesFor('taco')).toEqual(['hear', 'match', 'say']);
    expect(s.canServe('perro')).toBe(true);
    expect(s.isAddedWord('PERRO')).toBe(true);
    expect(s.addedWord('perro')?.word).toBe('perro');
    expect(s.isAddedWord('gatos')).toBe(false);
    expect(s.canServe('nada')).toBe(false);
  });

  test('added words are de-duplicated by key, the first entry wins', () => {
    const first = makeAddedWord({ word: 'Perro', addedAt: 1 });
    const second = makeAddedWord({ word: 'perro', addedAt: 2 });
    const s = serving(makeData([], []), learner({ added: [first, second] }));
    expect(s.addedWords).toEqual([first]);
  });
});

describe('due today', () => {
  const NOW = Date.UTC(2026, 11, 17, 15, 0, 0);
  const MIN = 60_000;
  const d = makeData([], [
    word('uno', { pairLines: [pairLine('p', 'x')] }),
    word('dos', { pairLines: [pairLine('p', 'x')] }),
    word('tres', { pairLines: [pairLine('p', 'x')] }),
    word('cuatro', { pairLines: [pairLine('p', 'x')] }),
    word('sin'),
  ]);
  const pairs = ['uno', 'dos', 'tres', 'cuatro'];
  const ear = (due: number, extra: object = {}) => ({ etapa: 1, due, ...extra });
  function make(met: [string, object][], options: { now?: number } = {}) {
    return serving(d, learner({ met, now: options.now ?? NOW }), { pairs });
  }

  test('without a time only what the store says is due is counted', () => {
    const s = make([
      ['uno', ear(NOW - MIN)],
      ['dos', ear(NOW + 10 * MIN)],
    ]);
    expect(s.dueToday()).toEqual(['uno']);
    expect(s.dueTodayCount()).toBe(1);
    expect(s.isDueToday('uno')).toBe(true);
    expect(s.isDueToday('dos')).toBe(false);
  });

  test('with a time, a word due later the same local day is counted too, after the due ones', () => {
    const s = make([
      ['dos', ear(NOW + 30 * MIN)],
      ['uno', ear(NOW - MIN)],
      ['tres', ear(NOW + 10 * MIN)],
    ]);
    expect(s.dueToday(NOW)).toEqual(['uno', 'tres', 'dos']);
    expect(s.dueTodayCount(NOW)).toBe(3);
    expect(s.isDueToday('dos', NOW)).toBe(true);
    expect(s.isDueToday('dos')).toBe(false);
  });

  test('a word due the next local day is not due today', () => {
    const midnight = Date.UTC(2026, 11, 18, 0, 0, 0);
    const s = make([
      ['uno', ear(midnight)],
      ['dos', ear(NOW + 8 * 60 * MIN)],
    ]);
    expect(s.dueToday(NOW)).toEqual(['dos']);
    expect(s.isDueToday('uno', NOW)).toBe(false);
  });

  test('the same calendar day is the injected local day, not the UTC day', () => {
    // A learner at UTC-5: 15:00 UTC is 10:00 local; 23:00 UTC is 18:00 local, still today;
    // 05:00 UTC next day is 00:00 local, tomorrow.
    const minus5 = (ms: number): string => UTC_DAY(ms - 5 * 60 * MIN);
    const lateUtc = Date.UTC(2026, 11, 17, 23, 0, 0);
    const earlyNextUtc = Date.UTC(2026, 11, 18, 5, 0, 0);
    const learnerAt = (due: number) => learner({ met: [['uno', ear(due)]], now: NOW });
    const local = (due: number) => serving(d, learnerAt(due), { pairs, localDayOf: minus5 });
    const utc = (due: number) => serving(d, learnerAt(due), { pairs, localDayOf: UTC_DAY });
    expect(local(lateUtc).dueToday(NOW)).toEqual(['uno']);
    expect(local(earlyNextUtc).dueToday(NOW)).toEqual([]);
    expect(utc(earlyNextUtc).dueToday(NOW)).toEqual([]);
    const twoAmUtcNext = Date.UTC(2026, 11, 18, 2, 0, 0);
    expect(local(twoAmUtcNext).dueToday(NOW)).toEqual(['uno']);
    expect(utc(twoAmUtcNext).dueToday(NOW)).toEqual([]);
  });

  test('parked words, words with no stage or no due time, and non-finite times are left out', () => {
    const s = make([
      ['uno', ear(NOW + MIN, { aparcada: NOW + 5 * MIN })],
      ['dos', { etapa: 0, due: NOW + MIN }],
      ['tres', ear(0)],
      ['cuatro', ear(Number.POSITIVE_INFINITY)],
    ]);
    expect(s.dueToday(NOW)).toEqual([]);
    expect(s.isDueToday('uno', NOW)).toBe(false);
  });

  test('a park that has ended does not hold a word back', () => {
    const s = make([['uno', ear(NOW + MIN, { aparcada: NOW })]]);
    expect(s.dueToday(NOW)).toEqual(['uno']);
  });

  test('later-today words are ordered by due time, then by the store\'s order', () => {
    const s = make([
      ['tres', ear(NOW + 20 * MIN)],
      ['uno', ear(NOW + 10 * MIN)],
      ['dos', ear(NOW + 10 * MIN)],
    ]);
    expect(s.dueToday(NOW)).toEqual(['uno', 'dos', 'tres']);
  });

  test('words the course cannot serve are never counted', () => {
    const s = make([
      ['sin', ear(NOW - MIN)],
      ['uno', ear(NOW + MIN)],
    ]);
    expect(s.dueToday(NOW)).toEqual(['uno']);
    expect(s.isDueToday('sin', NOW)).toBe(false);
  });

  test('a word that is the same under the folded key is counted once', () => {
    const s = serving(
      makeData([], [word('uno', { pairLines: [pairLine('p', 'x')] })]),
      learner({ met: [['uno', ear(NOW - MIN)], ['UNO', ear(NOW + MIN)]], now: NOW }),
      { pairs: ['uno'] },
    );
    expect(s.dueToday(NOW)).toEqual(['uno']);
  });

  test('the local day is asked of whole milliseconds', () => {
    const asked: number[] = [];
    const s = serving(d, learner({ met: [['uno', ear(NOW + MIN + 0.7)]], now: NOW }), {
      pairs,
      localDayOf: (ms) => {
        asked.push(ms);
        return UTC_DAY(ms);
      },
    });
    expect(s.dueToday(NOW)).toEqual(['uno']);
    expect(asked).toEqual([NOW + MIN, NOW]);
  });

  test('a NaN "now" never counts anything later', () => {
    const s = make([['uno', ear(NOW + MIN)]]);
    expect(s.dueToday(Number.NaN)).toEqual([]);
  });
});

describe('repasoServing', () => {
  const progress = met(...all);

  test('is made from a course that has the data, with the course\'s pairs and language', () => {
    const arabic = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl' });
    const course = plainCourse({ repaso: data, pairs: [pair('puerta')], language: arabic });
    const s = repasoServing(course, progress, { localDayOf: UTC_DAY });
    expect(s).toBeInstanceOf(RepasoServing);
    expect(must(s).language).toBe(arabic);
    expect(must(s).hasPair(must(data.word('puerta')))).toBe(true);
    expect(must(s).canServe('puerta')).toBe(true);
  });

  test('defaults to Spanish when the course has no language', () => {
    const s = repasoServing(plainCourse({ repaso: data }), progress, { localDayOf: UTC_DAY });
    expect(must(s).language).toBe(SPANISH);
  });

  test('reads a raw JSON file a catalog has not parsed yet', () => {
    const raw = {
      v: 1,
      frases: [],
      palabras: [{ w: 'puerta', lugar: 'casa', puntua: 'cual', cual: [{ clip: 'p', text: 'x' }] }],
    };
    const s = repasoServing(plainCourse({ repaso: raw, pairs: [pair('puerta')] }), progress, {
      localDayOf: UTC_DAY,
    });
    expect(must(s).canServe('puerta')).toBe(true);
  });

  test('a course that has not read the file gives no rule', () => {
    const options = { localDayOf: UTC_DAY };
    expect(repasoServing(plainCourse({ repaso: null }), progress, options)).toBeNull();
    expect(repasoServing(plainCourse(), progress, options)).toBeNull();
    expect(repasoServing(plainCourse({ repaso: { v: 9 } }), progress, options)).toBeNull();
  });
});

describe('language-aware serving', () => {
  const arabic = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl' });

  test('wrong tiles and ¿Qué oyes? use the language\'s own folding', () => {
    const s1 = sentence('ar1', 's1', 'أُرِيدُ قَهْوَةً وَمَاءً.', { build: true, forbidden: ['قهوة'] });
    const d = makeData(
      [{ ...s1, tokens: ['اريد', 'قهوة', 'وماء'] }],
      [
        word('قهوة', { sentences: [0] }),
        word('أريد'),
        word('شاي'),
        word('حليب'),
        word('صباح الخير'),
      ],
    );
    const progress = learner({
      met: ['قهوة', 'أريد', 'شاي', 'حليب', 'صباح الخير'],
      stories: { s1: played() },
    });
    const s = serving(d, progress, { language: arabic });
    expect(s.language).toBe(arabic);
    const target = must(d.word('قهوة'));
    expect(s.wrongTileChoices(target, must(d.sentences[0])).map((w) => w.word)).toEqual([
      'شاي',
      'حليب',
      'صباح الخير',
    ]);
    expect(
      s.wrongTileChoices(target, must(d.sentences[0]), { singleWords: true }).map((w) => w.word),
    ).toEqual(['شاي', 'حليب']);
    expect(s.canServe('قهوة')).toBe(true);
    expect(s.hearSentences(target)).toEqual([d.sentences[0]]);
  });
});
