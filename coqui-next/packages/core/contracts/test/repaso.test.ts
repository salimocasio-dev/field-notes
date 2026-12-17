// Port of repaso_test.dart and the data rules of repaso_serving_test.dart.
import { describe, expect, test } from 'vitest';
import {
  REPASO_GAMES,
  RepasoData,
  SPANISH,
  isScoredRepasoGame,
  makeLanguage,
  needsMeaningRepasoGame,
  parseRepasoData,
  repasoDataOf,
  repasoStoryFinished,
  repasoTokens,
  supportsRepasoCatalog,
  type RepasoGame,
  type StoryRecord,
} from '../src/index';
import { must, plainCourse, plainStore } from './fakes';

/** A small file in the shape `make_repaso.py --app` writes. */
function file(): Record<string, unknown> {
  return structuredClone({
    v: 1,
    frases: [
      {
        clip: 'a',
        cuento: 's1',
        text: 'Abuela abre la puerta.',
        tokens: ['abuela', 'abre', 'la', 'puerta'],
        prohibidas: ['abre', 'abuela', 'puerta'],
        img: 'img/s1-2.png',
        oyes: true,
        arma: true,
      },
      {
        clip: 'b',
        cuento: 's2',
        text: 'Luis dice: ¡La puerta!',
        tokens: ['la', 'puerta'],
        prohibidas: ['puerta'],
        img: null,
        oyes: true,
        arma: false,
      },
    ],
    palabras: [
      {
        w: 'puerta',
        lugar: 'casa',
        puntua: 'cual',
        solo: null,
        no_juntas: ['puerto'],
        cual: [
          { clip: 'esta_puerta', text: 'Esta es la puerta.', cuento: null },
          { clip: 'a', text: 'Abuela abre la puerta.', cuento: 's1' },
        ],
        frases: [1, 0],
        donde: [{ frase: 0, otras: ['img/s1-4.png', 'img/s1-1.png'] }],
        dilo: [{ clip: 'd', cuento: 's1', text: '¡La puerta!', formas: ['puerta'], antes: 'q', img: null }],
      },
      {
        w: '¿quién?',
        lugar: 'casa',
        puntua: 'que_oyes',
        solo: 'cq_quien',
        no_juntas: [],
        cual: [],
        frases: [],
        donde: [],
        dilo: [],
      },
      {
        w: 'hace calor',
        lugar: 'cocina',
        puntua: 'nada',
        solo: null,
        no_juntas: [],
        cual: [],
        frases: [],
        donde: [],
        dilo: [],
      },
    ],
  });
}

function wordList(json: Record<string, unknown>): Record<string, unknown>[] {
  return json['palabras'] as Record<string, unknown>[];
}

describe('RepasoGame', () => {
  test('the games are the Dart enum names in order', () => {
    expect(REPASO_GAMES).toEqual(['cual', 'meaning', 'hear', 'match', 'say', 'build']);
  });

  test('only ¿Qué significa? needs a meaning', () => {
    expect(REPASO_GAMES.filter(needsMeaningRepasoGame)).toEqual(['meaning']);
  });

  test('¿Cuál?, ¿Qué significa? and ¿Qué oyes? score the ear', () => {
    expect(REPASO_GAMES.filter(isScoredRepasoGame)).toEqual<RepasoGame[]>(['cual', 'meaning', 'hear']);
  });
});

describe('parseRepasoData', () => {
  test('the file reads into its types', () => {
    const d = parseRepasoData(file());
    expect(d.sentences).toHaveLength(2);
    const s = must(d.sentences[0]);
    expect([s.clip, s.story, s.text, s.picture]).toEqual([
      'a',
      's1',
      'Abuela abre la puerta.',
      'img/s1-2.png',
    ]);
    expect(s.tokens).toEqual(['abuela', 'abre', 'la', 'puerta']);
    expect(s.forbidden).toEqual(['abre', 'abuela', 'puerta']);
    expect([s.forHearing, s.forBuilding]).toEqual([true, true]);
    expect(must(d.sentences[1]).picture).toBeNull();
    expect(must(d.sentences[1]).forBuilding).toBe(false);

    const w = must(d.word('puerta'));
    expect([w.place, w.scoring, w.solo]).toEqual(['casa', 'cual', null]);
    expect(w.apart).toEqual(['puerto']);
    expect(w.pairLines.map((p) => [p.clip, p.story])).toEqual([
      ['esta_puerta', null],
      ['a', 's1'],
    ]);
    expect(w.sentences).toEqual([1, 0]);
    expect(w.where).toEqual([{ sentence: 0, others: ['img/s1-4.png', 'img/s1-1.png'] }]);
    expect(w.say).toEqual([
      { clip: 'd', story: 's1', text: '¡La puerta!', forms: ['puerta'], before: 'q', picture: null },
    ]);
    expect(d.word('nada')).toBeNull();
  });

  test('puntua: cual, que_oyes (as queOyes) and anything else (as none)', () => {
    const d = parseRepasoData(file());
    expect(must(d.word('puerta')).scoring).toBe('cual');
    expect(must(d.word('¿quién?')).scoring).toBe('queOyes');
    expect(must(d.word('¿quién?')).solo).toBe('cq_quien');
    expect(must(d.word('hace calor')).scoring).toBe('none');
    const json = file();
    must(wordList(json)[0])['puntua'] = 'queOyes';
    expect(must(parseRepasoData(json).word('puerta')).scoring).toBe('none');
    Reflect.deleteProperty(must(wordList(json)[0]), 'puntua');
    expect(must(parseRepasoData(json).word('puerta')).scoring).toBe('none');
  });

  test('another version, or a word that names a sentence that is not there, is refused', () => {
    expect(() => parseRepasoData({ ...file(), v: 2 })).toThrow(/version 2, not 1/);
    expect(() => parseRepasoData({ ...file(), v: undefined })).toThrow(TypeError);
    const bad = file();
    must(wordList(bad)[0])['frases'] = [5];
    expect(() => parseRepasoData(bad)).toThrow(/puerta names sentence 5 of 2/);
    const negative = file();
    must(wordList(negative)[0])['frases'] = [-1];
    expect(() => parseRepasoData(negative)).toThrow(TypeError);
    const where = file();
    must(wordList(where)[0])['donde'] = [{ frase: 2, otras: [] }];
    expect(() => parseRepasoData(where)).toThrow(/names sentence 2 of 2/);
  });

  test('a value that is not the file is refused', () => {
    for (const junk of [null, undefined, 3, 'x', [], { v: 1 }, { v: 1, frases: [] }]) {
      expect(() => parseRepasoData(junk)).toThrow(TypeError);
    }
    expect(() => parseRepasoData({ v: 1, frases: [{}], palabras: [] })).toThrow(TypeError);
    expect(() => parseRepasoData({ v: 1, frases: [], palabras: [{ w: 'x' }] })).toThrow(TypeError);
  });

  test('a word reads its English meaning and the words never offered beside it', () => {
    const json = file();
    Object.assign(must(wordList(json)[0]), { en: 'the water', no_juntas_en: ['el agua', 'la leche'] });
    const w = must(parseRepasoData(json).word('puerta'));
    expect(w.meaning).toBe('the water');
    expect(w.meaningApart).toEqual(['el agua', 'la leche']);
  });

  test('a word without the meaning keys has no meaning and nothing apart; "en": null is no meaning', () => {
    const d = parseRepasoData(file());
    for (const w of d.words) {
      expect(w.meaning).toBeNull();
      expect(w.meaningApart).toEqual([]);
    }
    const json = file();
    must(wordList(json)[0])['en'] = null;
    expect(must(parseRepasoData(json).word('puerta')).meaning).toBeNull();
  });

  test('missing lists read as empty, wrong-typed ones are refused', () => {
    const json = file();
    const entry = must(wordList(json)[1]);
    for (const key of ['cual', 'frases', 'donde', 'dilo', 'no_juntas', 'no_juntas_en']) {
      Reflect.deleteProperty(entry, key);
    }
    const w = must(parseRepasoData(json).word('¿quién?'));
    expect([w.pairLines, w.sentences, w.where, w.say, w.apart]).toEqual([[], [], [], [], []]);
    entry['cual'] = 'x';
    expect(() => parseRepasoData(json)).toThrow(TypeError);
  });

  test('a word that appears twice resolves to its last entry, as Dart does', () => {
    const json = file();
    wordList(json).push({ ...must(wordList(json)[0]), lugar: 'patio' });
    expect(must(parseRepasoData(json).word('puerta')).place).toBe('patio');
  });

  test('what it builds is frozen', () => {
    const d = parseRepasoData(file());
    expect(Object.isFrozen(d.words)).toBe(true);
    expect(Object.isFrozen(d.words[0])).toBe(true);
    expect(Object.isFrozen(must(d.sentences[0]).tokens)).toBe(true);
  });
});

describe('repasoStoryFinished', () => {
  const story = (fields: Partial<StoryRecord>): StoryRecord => ({
    n: 1,
    primera: 1,
    ultima: null,
    perdido: null,
    presunto: null,
    ...fields,
  });
  const learner = (stories: Record<string, StoryRecord>, raw: Record<string, unknown> = {}) =>
    plainStore({ story: (id) => stories[id] ?? null, raw });

  test('a story played to its end is finished; an unknown one is not', () => {
    expect(repasoStoryFinished(learner({ s1: story({}) }), 's1')).toBe(true);
    expect(repasoStoryFinished(learner({ s1: story({}) }), 'nope')).toBe(false);
    expect(repasoStoryFinished(learner({ s1: story({ n: 0 }) }), 's1')).toBe(false);
  });

  test('a story the level check only presumed is not finished until it is played', () => {
    expect(repasoStoryFinished(learner({ s1: story({ presunto: 1 }) }), 's1')).toBe(false);
    expect(repasoStoryFinished(learner({ s1: story({ n: 2, presunto: 1 }) }), 's1')).toBe(true);
    expect(repasoStoryFinished(learner({ s1: story({ presunto: 0 }) }), 's1')).toBe(true);
  });

  test('a picture story is finished when heard to its end (oidos)', () => {
    expect(repasoStoryFinished(learner({}, { oidos: { s9: 1 } }), 's9')).toBe(true);
    expect(repasoStoryFinished(learner({}, { oidos: { s9: 0 } }), 's9')).toBe(false);
    expect(repasoStoryFinished(learner({}, { oidos: { s9: '1' } }), 's9')).toBe(false);
    expect(repasoStoryFinished(learner({}, { oidos: [1] }), '0')).toBe(false);
    expect(repasoStoryFinished(learner({}, { oidos: null }), 's9')).toBe(false);
    expect(repasoStoryFinished(learner({}, { oidos: { s8: 1 } }), 's9')).toBe(false);
  });
});

describe('repasoTokens', () => {
  const arabic = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl' });

  test('uses Spanish by default and honours an explicit language', () => {
    expect(repasoTokens('¡El café, por favor!')).toEqual(['el', 'cafe', 'por', 'favor']);
    expect(repasoTokens('  ')).toEqual([]);
    expect(repasoTokens('أُرِيدُ قَهْوَةً، مِنْ فَضْلِكَ!')).toEqual([]);
    expect(repasoTokens('أُرِيدُ قَهْوَةً، مِنْ فَضْلِكَ!', arabic)).toEqual([
      'اريد',
      'قهوة',
      'من',
      'فضلك',
    ]);
  });
});

describe('the Repaso catalog capability', () => {
  const data = parseRepasoData(file());

  test('a course with a RepasoData or null supports it', () => {
    expect(supportsRepasoCatalog(plainCourse({ repaso: data }))).toBe(true);
    expect(supportsRepasoCatalog(plainCourse({ repaso: null }))).toBe(true);
  });

  test('a course without it, or with something else in it, does not', () => {
    expect(supportsRepasoCatalog(plainCourse())).toBe(false);
    expect(supportsRepasoCatalog(plainCourse({ repaso: file() }))).toBe(false);
    expect(supportsRepasoCatalog(plainCourse({ repaso: undefined }))).toBe(false);
    expect(supportsRepasoCatalog(plainCourse({ repaso: 3 }))).toBe(false);
  });

  test('repasoDataOf returns an instance as it is', () => {
    expect(repasoDataOf(plainCourse({ repaso: data }))).toBe(data);
  });

  test('repasoDataOf parses raw JSON once per object and keeps the result', () => {
    const raw = file();
    const first = repasoDataOf(plainCourse({ repaso: raw }));
    expect(first).toBeInstanceOf(RepasoData);
    expect(must(first).word('puerta')).not.toBeNull();
    expect(repasoDataOf(plainCourse({ repaso: raw }))).toBe(first);
    // A second object with the same content is parsed again.
    expect(repasoDataOf(plainCourse({ repaso: file() }))).not.toBe(first);
  });

  test('repasoDataOf gives null for invalid raw JSON (and remembers it), and for anything else', () => {
    const broken = { ...file(), v: 7 };
    const course = plainCourse({ repaso: broken });
    expect(repasoDataOf(course)).toBeNull();
    expect(repasoDataOf(course)).toBeNull();
    for (const junk of [null, undefined, 3, 'x', true, [], [1], {}]) {
      expect(repasoDataOf(plainCourse({ repaso: junk }))).toBeNull();
    }
    expect(repasoDataOf(plainCourse())).toBeNull();
  });

  test('a getter on the catalog is read each time it is asked', () => {
    let current: unknown = null;
    const course = plainCourse();
    Object.defineProperty(course, 'repaso', { get: () => current });
    expect(repasoDataOf(course)).toBeNull();
    current = data;
    expect(repasoDataOf(course)).toBe(data);
  });
});
