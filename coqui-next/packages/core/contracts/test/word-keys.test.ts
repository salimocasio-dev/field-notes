// Ports of the pure merge and fold cases in coqui_progress/test/word_key_merge_test.dart
// and added_word_keys_test.dart. Cases there that go through the store (saving, events,
// load-time scheduling, removing an added word) belong to the progress package; the
// records the Dart store would build are written out here.
import { describe, expect, test } from 'vitest';
import { foldWordAliasRecords, mergeWordKeyRecords, SKILLS } from '../src/index';

const FROM = 'item_bed';
const INTO = 'cama';
const NOW = 1772452800000;
const DAY = 86400000;

type Words = Record<string, unknown>;

function deepFreeze<T>(value: T): T {
  if (typeof value === 'object' && value !== null) {
    for (const child of Object.values(value)) deepFreeze(child);
    Object.freeze(value);
  }
  return value;
}

function merge(words: Words, from = FROM, into = INTO): Words {
  const result = mergeWordKeyRecords(deepFreeze(words), from, into);
  expect(result.changed).toBe(true);
  return result.words;
}

function record(words: Words, key: string): Record<string, unknown> {
  return words[key] as Record<string, unknown>;
}

// Expected results come from the real Dart code (palabras_word_records.dart) on the VM.
describe('merged success histories', () => {
  const fold = (history: readonly unknown[]): unknown => {
    const words = { A: { w: 'A', ear: { aciertos: history } }, a: { w: 'a' } };
    const result = foldWordAliasRecords(deepFreeze(words), new Set(['a']));
    return (record(result.words, 'a')['ear'] as Record<string, unknown>)['aciertos'];
  };

  test.each<[string, unknown[], unknown[]]>([
    ['a written "-0" goes before 0', [0, '-0'], ['-0', 0]],
    ['and stays there', ['-0', 0], ['-0', 0]],
    ['a saved -0.0 goes before 0', [0, JSON.parse('-0.0')], [-0, 0]],
    [
      'equal zeros keep their order',
      [0, '-0.0', -1, '-0', JSON.parse('0.0')],
      [-1, '-0.0', '-0', 0, 0],
    ],
  ])('%s', (_, history, expected) => {
    // toEqual tells -0 from 0.
    expect(fold(history)).toEqual(expected);
  });

  test('a history of 200,000 entries is kept whole', () => {
    const history = fold(new Array<number>(200000).fill(1)) as unknown[];
    expect(history).toHaveLength(200000);
    expect(history.every((entry) => entry === 1)).toBe(true);
  });
});

describe('the Dart VM lower case', () => {
  test('dotted İ folds onto the plain spelling on load', () => {
    const words = {
      İstanbul: { w: 'İstanbul', oida: 2 },
      istanbul: { w: 'istanbul', oida: 3 },
    };
    const options = { includeCaseDuplicates: true };
    expect(foldWordAliasRecords(deepFreeze(words), new Set(['istanbul']), options)).toEqual({
      changed: true,
      words: { istanbul: { w: 'istanbul', oida: 5, primera: 0 } },
    });
  });

  test('a capital sigma key is its own case duplicate', () => {
    const words = { ΟΣ: { w: 'ΟΣ', oida: 2 }, οσ: { w: 'οσ', oida: 3 } };
    const options = { includeCaseDuplicates: true };
    expect(foldWordAliasRecords(deepFreeze(words), new Set(), options)).toEqual({
      changed: true,
      words: { οσ: { w: 'οσ', oida: 5, primera: 0 } },
    });
  });
});

describe('mergeWordKeyRecords', () => {
  test('moves an id-only record and uses both names exactly', () => {
    const source = {
      w: 'old label',
      ear: { etapa: 1, extraSkillField: [7] },
      agregada: 1,
      earAgregada: 1,
      futureWordField: { status: true },
    };
    const words = { ' Item_Bed ': source, [INTO]: { w: INTO } };
    expect(mergeWordKeyRecords(words, FROM, ' CAMA ').changed).toBe(false);
    expect(merge(words, ' Item_Bed ', ' CAMA ')).toEqual({
      ' CAMA ': { ...source, w: ' CAMA ' },
      [INTO]: { w: INTO },
    });
  });

  test('a missing source and the same key are untouched', () => {
    const words = { [INTO]: { w: INTO, met: 1, read: { etapa: 3 } } };
    for (const [from, into] of [
      [FROM, INTO],
      [INTO, INTO],
      [FROM, 'absent'],
    ] as const) {
      expect(mergeWordKeyRecords(words, from, into)).toEqual({ changed: false, words });
    }
  });

  test('chooses each whole skill and keeps unknown word fields', () => {
    const ear = { etapa: 3, bien: 1, ultima: 10, aciertos: [10], gap: 1.25 };
    const mouth = { etapa: 2, bien: 6, ultima: 10, due: 123.5 };
    const read = { etapa: '2', bien: 3, ultima: 50, futureSkillField: 'read' };
    const words = {
      [FROM]: {
        w: FROM,
        primera: 75,
        oida: 4,
        ear,
        mouth: { etapa: 2, bien: 5, ultima: 1000, fallos: 2 },
        read,
        sourceOnly: [1, 2],
        shared: { from: 1 },
      },
      [INTO]: {
        w: INTO,
        primera: 100,
        oida: 6,
        ear: { etapa: 2, bien: 100, ultima: 100, losingField: true },
        mouth,
        read: { etapa: 2, bien: 3, ultima: 40, losingField: true },
        destinationOnly: null,
        shared: { into: 2 },
      },
    };
    expect(merge(words)).toEqual({
      [INTO]: {
        w: INTO,
        primera: 75,
        oida: 10,
        ear,
        mouth,
        read,
        sourceOnly: [1, 2],
        destinationOnly: null,
        shared: { into: 2 },
      },
    });
  });

  test.each(SKILLS)('%s keeps the destination on a numeric tie', (skill) => {
    const kept = { etapa: 0, bien: 0, ultima: 0, due: 25 };
    const words = {
      [FROM]: { w: FROM, [skill]: { etapa: 'Infinity', bien: 'NaN', due: 40 } },
      [INTO]: { w: INTO, [skill]: kept },
    };
    expect(merge(words)).toEqual({ [INTO]: { w: INTO, primera: 0, oida: 0, [skill]: kept } });
  });

  test('takes sole skill maps and never fills in absent fields or skills', () => {
    const words = {
      [FROM]: { w: FROM, primera: 0, ear: { due: 40 }, mouth: null },
      [INTO]: { w: INTO, primera: 8, oida: 5, ear: null, read: {} },
    };
    expect(merge(words)).toEqual({
      [INTO]: { w: INTO, primera: 8, oida: 5, ear: { due: 40 }, read: {} },
    });
  });

  const met = { met: 1, recheck: 0 };
  const metRecheck = { met: 'yes', recheck: 1 };
  const unusedRecheck = { met: 0, recheck: true };
  test.each<[string, object, object, boolean, boolean]>([
    ['neither met ignores stray recheck', {}, unusedRecheck, false, false],
    ['only source met can keep recheck', metRecheck, {}, true, true],
    ['only destination met can keep recheck', {}, metRecheck, true, true],
    ['both met still need recheck', metRecheck, metRecheck, true, true],
    ['a passed source recheck clears it', met, metRecheck, true, false],
    ['a passed destination recheck clears it', metRecheck, met, true, false],
  ])('%s', (_, source, destination, isMet, needsRecheck) => {
    const words = { [FROM]: { w: FROM, ...source }, [INTO]: { w: INTO, ...destination } };
    expect(merge(words)).toEqual({
      [INTO]: {
        w: INTO,
        primera: 0,
        oida: 0,
        ...(isMet ? { met: true } : {}),
        ...(needsRecheck ? { recheck: true } : {}),
      },
    });
  });

  test('folds two ids into one word', () => {
    const words = {
      item_bank: { w: 'item_bank', primera: 90, oida: 3, ear: { etapa: 2 } },
      item_park_bench: { w: 'item_park_bench', primera: 60, oida: 2, mouth: { etapa: 1 } },
    };
    const first = merge(words, 'item_bank', 'banco');
    const second = merge(first, 'item_park_bench', 'banco');
    expect(second).toEqual({
      banco: { w: 'banco', primera: 60, oida: 5, ear: { etapa: 2 }, mouth: { etapa: 1 } },
    });
    expect(mergeWordKeyRecords(second, 'item_bank', 'banco').changed).toBe(false);
  });

  const addedOnly = { agregada: 1, oida: 0, ear: { etapa: 1, due: NOW } };

  test('an added-only destination loses the marker that would delete the word', () => {
    const words = {
      [FROM]: { w: FROM, mouth: { etapa: 3, n: 1 } },
      [INTO]: { w: INTO, ...addedOnly },
    };
    expect(record(merge(words), INTO)).not.toHaveProperty('agregada');
  });

  test.each([2, 1])('an earned ear (stage %i) loses the add-only ear marker', (etapa) => {
    const words = {
      [FROM]: { w: FROM, ear: { etapa, due: 500 } },
      [INTO]: { w: INTO, oida: 0, earAgregada: 1, ear: { etapa: 1, due: NOW } },
    };
    expect(record(merge(words), INTO)).not.toHaveProperty('earAgregada');
  });

  test('a purely synthetic ear keeps a marker that lets removal clear it', () => {
    const words = {
      [FROM]: { w: FROM, read: { etapa: 2 } },
      [INTO]: { w: INTO, oida: 0, earAgregada: 1, ear: { etapa: 1, due: NOW } },
    };
    const merged = record(merge(words), INTO);
    expect(merged['earAgregada']).toBe(1);
    expect(merged).not.toHaveProperty('agregada');
  });

  test('two added-only records stay removable as one added word', () => {
    const words = { [FROM]: { w: FROM, ...addedOnly }, [INTO]: { w: INTO, ...addedOnly } };
    expect(record(merge(words), INTO)['agregada']).toBe(1);
  });
});

describe('foldWordAliasRecords', () => {
  test('a heard ear keeps its due date over a synthetic ear on a review tie', () => {
    const storyDue = NOW + DAY;
    const words = deepFreeze({
      aceite: {
        w: 'aceite',
        agregada: 1,
        oida: 0,
        ear: { etapa: 1, gap: 1, due: NOW, n: 0, ultima: 0 },
      },
      Aceite: { w: 'Aceite', oida: 1, ear: { etapa: 1, gap: 1, due: storyDue, n: 0, ultima: 0 } },
    });
    const result = foldWordAliasRecords(words, new Set(['aceite']), {
      includeCaseDuplicates: true,
    });
    expect(result.changed).toBe(true);
    expect(Object.keys(result.words)).toEqual(['aceite']);
    expect(record(result.words, 'aceite')).toMatchObject({ oida: 1, ear: { due: storyDue } });
    expect(record(result.words, 'aceite')).not.toHaveProperty('agregada');
  });

  test('folds independent skill schedules and keeps unknown fields', () => {
    const recent = NOW - DAY;
    const older = NOW - 2 * DAY;
    const first = NOW - 5 * DAY;
    const park = recent + 7 * DAY;
    const words = deepFreeze({
      aceite: {
        w: 'aceite',
        primera: NOW,
        agregada: 1,
        ear: { etapa: 1, gap: 1, due: NOW, n: 0, bien: 0 },
      },
      Aceite: {
        w: 'Aceite',
        primera: first,
        oida: 5,
        met: 1,
        ear: {
          etapa: 4,
          ultima: older,
          n: 5,
          bien: 4,
          aciertos: [first, older],
          earExtra: [1],
        },
        mouth: { etapa: 3, ultima: recent, gap: 2.5, n: 2, bien: 2, aciertos: [recent] },
        extraWordField: 'keep',
      },
      ' ACEITE ': {
        w: ' ACEITE ',
        primera: 0,
        oida: 2,
        met: 1,
        recheck: true,
        ear: {
          etapa: 2,
          ultima: recent,
          gap: 1.5,
          due: park,
          aparcada: park,
          marca: 1,
          seguidas: 0,
          n: 3,
          bien: 1,
          aciertos: [older - DAY],
        },
        mouth: { etapa: 4, ultima: older, gap: 6, n: 5, bien: 4, aciertos: [older] },
        read: { etapa: 1, n: 1, bien: 1 },
      },
    });
    const result = foldWordAliasRecords(words, new Set(['aceite']));
    expect(Object.keys(result.words)).toEqual(['aceite']);
    const aceite = record(result.words, 'aceite');
    expect(aceite).toMatchObject({
      w: 'aceite',
      primera: first,
      oida: 7,
      met: true,
      extraWordField: 'keep',
      ear: {
        etapa: 2,
        gap: 1.5,
        due: park,
        aparcada: park,
        marca: 1,
        n: 8,
        bien: 5,
        aciertos: [first, older - DAY, older],
        earExtra: [1],
      },
      mouth: { etapa: 3, gap: 2.5, n: 7, bien: 6, aciertos: [older, recent] },
      read: { n: 1 },
    });
    expect(aceite).not.toHaveProperty('recheck');
    expect(aceite).not.toHaveProperty('agregada');
  });

  test('folds case duplicates on load and keeps unrelated spellings', () => {
    const skill = (bien: number, due: number) => ({ etapa: 3, ultima: NOW, bien, due });
    const spelled = (w: string) => ({ w, ear: skill(3, NOW + 3), mouth: skill(4, NOW + 4) });
    const words = deepFreeze({
      ACEITE: spelled('ACEITE'),
      Aceite: spelled('Aceite'),
      aceite: { w: 'aceite', ear: skill(5, NOW + 5), mouth: skill(4, NOW + 5) },
      ' CAMA ': { w: ' CAMA ' },
      cama: { w: 'cama' },
      Pan: { w: 'Pan' },
      '  HACE\tCALOR ': { w: '  HACE\tCALOR ', oida: 1 },
    });
    const result = foldWordAliasRecords(words, new Set(['hace calor']), {
      includeCaseDuplicates: true,
    });
    expect(Object.keys(result.words)).toEqual(['aceite', ' CAMA ', 'cama', 'Pan', 'hace calor']);
    expect(record(result.words, 'hace calor')).toMatchObject({ w: 'hace calor', oida: 1 });
    expect(record(result.words, 'aceite')).toMatchObject({
      ear: { bien: 11, due: NOW + 5 },
      mouth: { bien: 12, due: NOW + 5 },
    });
    expect(record(result.words, 'aceite')).not.toHaveProperty('read');
    expect(
      foldWordAliasRecords(result.words, new Set(['hace calor']), { includeCaseDuplicates: true })
        .changed,
    ).toBe(false);
  });

  test('does not overwrite malformed destinations or move empty keys', () => {
    const words = deepFreeze({
      Aceite: { w: 'Aceite', oida: 1 },
      aceite: null,
      '   ': { w: ' ' },
      Pan: { w: 'Pan' },
      pan: { w: false },
    });
    for (const added of [['aceite'], ['aceite', 'pan']]) {
      expect(foldWordAliasRecords(words, new Set(added))).toEqual({ changed: false, words });
    }
  });
});
