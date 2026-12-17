import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ContentCatalog } from '@coqui/content';
import { makeAddedWord, makeLanguage, Mulberry32, SPANISH } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { dedicatedPicture, findWord, heardRight, parseReviewData, reviewContent } from '../src/data';
import { ReviewPlanner } from '../src/planner';
import { storyFinished } from '../src/serving';
import { DAY, model, START, storeWith, terms } from './rig';

const root = pathToFileURL(resolve(import.meta.dirname, '../../../../..') + '/');

describe('Repaso content adapter', () => {
  it('loads the real catalog and only serves dedicated pictures and finished-story audio', async () => {
    const catalog = new ContentCatalog((path) => readFile(new URL(path, root), 'utf8'));
    await catalog.load();
    const content = reviewContent(catalog);
    if (!content) throw new Error('Expected the canonical Repaso catalog content');
    expect(content.data.words).toHaveLength(167);
    expect(content.data.sentences.length).toBeGreaterThan(600);
    const sample = content.data.words.slice(0, 30).map(({ word }, index) =>
      [word, { n: index % 3, etapa: 2, due: START - 100_000 + index * 100 }] as const);
    const { clock, progress } = storeWith(sample, { story: { 'el-jugo': { n: 1, presunto: 1 } }, heard: { 'la-lluvia': 1 } });
    expect(storyFinished(progress, 'el-jugo')).toBe(false);
    expect(storyFinished(progress, 'la-lluvia')).toBe(true);
    const planner = new ReviewPlanner({ ...content, progress, clock, language: catalog.language, rng: new Mulberry32(7), phoneVoice: false });
    const plan = planner.plan();
    expect(plan.entries).toHaveLength(10);
    expect(plan.practice).toBe(false);
    const sources = new Map(content.data.sentences.map((sentence) => [sentence.clip, sentence]));
    for (const { item, target } of plan.entries) {
      expect(['cual', 'hear', 'meaning']).toContain(item.kind);
      for (const option of item.choices) {
        if (option.picture) {
          expect(dedicatedPicture(option.picture)).toBe(option.picture);
          expect((await readFile(new URL(`historia/libros/${option.picture}`, root))).byteLength).toBeGreaterThan(0);
        }
      }
      expect(new Set(item.choices.map((choice) => choice.picture ?? choice.label)).size).toBe(item.choices.length);
      if (item.kind === 'hear') {
        const source = sources.get(item.clip.id);
        if (source) expect(source.forbidden.filter((word) => word !== target.word))
          .not.toContain(item.choices.find((_, index) => index !== item.answer)?.label);
      }
    }
    progress.dispose();
  });

  it('rejects unknown versions, bad indices and non-dedicated media', () => {
    expect(() => parseReviewData({ v: 2, frases: [], palabras: [] })).toThrow('Unsupported Repaso version');
    expect(() => parseReviewData({
      v: 1, frases: [], palabras: [{ w: 'x', lugar: 'home', frases: [0] }],
    })).toThrow('Invalid Repaso sentence reference');
    for (const path of ['img/page.png', 'libros/img/page.png', '/word_assets/items.png', 'word_assets/../page.png',
      'word_assets/foo\\bar.png', 'word_assets/foo%2Fbar.png', 'word_assets/']) {
      expect(dedicatedPicture(path)).toBeNull();
    }
  });

  it('uses course-language normalization without partial-word speech matches', () => {
    const ar = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl', recognitionLocale: 'ar-SA' });
    expect(findWord(ar, 'أَيْنَ البَيْتُ؟', 'البيت')).toEqual([7, 15]);
    expect(heardRight(ar, ['أَيْنَ البَيْتُ؟'], ['البيت'])).toBe(true);
    expect(heardRight(SPANISH, ['Un corazón grande'], ['corazon'])).toBe(true);
    expect(heardRight(SPANISH, ['corazones'], ['corazón'])).toBe(false);
    expect(heardRight(SPANISH, ['a no hay'], ['no hay'])).toBe(true);
  });
});

describe('day, rotation and distractors', () => {
  it('takes unasked added words before the ten most overdue and uses the original due record spelling', () => {
    const records = terms.map((word, index) => [
      index === 0 ? 'Libro' : word,
      { n: 5, etapa: 4, due: START - (terms.length - index) * DAY },
    ] as const);
    const { clock, progress } = storeWith(records);
    progress.addAddedWord(makeAddedWord({ word: 'Lápiz', meaning: 'pencil', addedAt: START }));
    const planner = new ReviewPlanner({
      ...model(), progress, clock, rng: new Mulberry32(4), language: SPANISH, phoneVoice: false,
    });
    const plan = planner.plan();
    expect(plan.entries).toHaveLength(10);
    expect(plan.due).toBe(13);
    expect(plan.entries[0]?.target).toMatchObject({ word: 'Lápiz', own: true, added: true });
    expect(plan.entries[1]?.target).toMatchObject({ word: 'libro', recordKey: 'Libro' });
    expect(plan.entries.map(({ target }) => target.word).slice(2)).toEqual(terms.slice(1, 9));
    progress.dispose();
  });

  it('appends later-today words sorted by due, skips parked words and puts undues in practice only', () => {
    const { clock, progress } = storeWith([
      ['libro', { n: 2, etapa: 2, due: START + 4_000 }],
      ['mesa', { n: 2, etapa: 2, due: START + 3_000, aparcada: START + DAY }],
      ['luna', { n: 2, etapa: 2, due: START - 300 }],
      ['perro', { n: 2, etapa: 2, due: START + DAY }],
      ['leche', { n: 2, etapa: 2, due: START + 2_000 }],
    ], { legacy: true });
    const make = () => new ReviewPlanner({
      ...model(), progress, clock, rng: new Mulberry32(4), language: SPANISH, phoneVoice: false,
    });
    expect(make().plan().entries.map(({ target }) => target.word)).toEqual(['luna', 'leche', 'libro']);
    clock.set(START - DAY * 2);
    expect(make().plan().practice).toBe(true);
    progress.dispose();
  });

  it.each([
    { n: 0, fallos: 0, kind: 'cual' },
    { n: 1, fallos: 0, kind: 'hear' },
    { n: 2, fallos: 0, kind: 'meaning' },
    { n: 2, fallos: 1, kind: 'cual' },
  ])('chooses $kind with $n earlier answers and $fallos misses', ({ n, fallos, kind }) => {
    const { clock, progress } = storeWith(terms.slice(0, 4).map((word) =>
      [word, { n, fallos, etapa: 2, due: START - 1 }]), { heard: { done: 1 } });
    const options = { ...model(), progress, clock, rng: new Mulberry32(12), language: SPANISH, phoneVoice: false };
    const first = new ReviewPlanner(options).plan({ only: ['libro'] }).entries[0];
    expect(first?.item.kind).toBe(kind);
    if (!first) throw new Error('Expected scoreable target');
    const next = new ReviewPlanner({ ...options, rng: new Mulberry32(12),
      lastAsked: new Map([['libro', first.item.clip.id]]) }).plan({ only: ['libro'] }).entries[0];
    if (kind !== 'meaning') expect(next?.item.clip.id).not.toBe(first.item.clip.id);
    const alternate = new ReviewPlanner(options).returnItem(first);
    if (kind === 'meaning') expect(alternate.choices).not.toEqual(first.item.choices);
    else expect(alternate.text).not.toBe(first.item.text);
    progress.dispose();
  });

  it('chooses a different graded line when another due word occurs in the prompt', () => {
    const { clock, progress } = storeWith(terms.slice(0, 5).map((word) =>
      [word, { n: 3, etapa: 4, due: START - 1 }]), { heard: { done: 1 } });
    const { data, ...options } = model();
    const words = data.words.map((word) => word.word !== 'libro' ? word : {
      ...word,
      pairLines: word.pairLines.map((line, i) => i === 0 ? { ...line, text: 'Libro y mesa.' } : line),
      say: word.say.map((line) => ({ ...line, text: 'Libro y mesa.' })),
    });
    const planner = new ReviewPlanner({
      ...options, data: { ...data, words }, progress, clock, rng: new Mulberry32(4), language: SPANISH,
      phoneVoice: false, nextKind: 2,
    });
    const entry = planner.plan({ only: ['libro'] }).entries[0];
    if (!entry) throw new Error('Expected an alternate picture round');
    expect(entry.item.text).toBe('Mira libro.');
    expect(planner.playItem([entry.target], true)?.kind).not.toBe('say');
    progress.dispose();
  });

  it('keeps same-place fair distractors and excludes prohibited words from hearing and meaning', () => {
    const { clock, progress } = storeWith(terms.map((word) => [word, { n: 1, etapa: 2, due: START - 1 }]),
      { heard: { done: 1 } });
    const { data, ...options } = model();
    const words = data.words.map((word) => word.word === 'libro'
      ? { ...word, apart: ['mesa', 'luna'], meaningApart: ['perro'] } : word);
    const planner = new ReviewPlanner({
      ...options, data: { ...data, words }, progress, clock, rng: new Mulberry32(4), language: SPANISH, phoneVoice: false,
    });
    const entry = planner.plan({ only: ['libro'] }).entries[0];
    const word = planner.serving.courseWord('libro');
    if (!entry || !word) throw new Error('Expected catalog word');
    expect(entry.item.choices.map(({ label }) => label)).not.toContain('mesa');
    expect(entry.item.choices.map(({ label }) => label)).not.toContain('luna');
    expect(planner.serving.meaningPool(word).map(({ word }) => word)).not.toContain('perro');
    progress.dispose();
  });
});
