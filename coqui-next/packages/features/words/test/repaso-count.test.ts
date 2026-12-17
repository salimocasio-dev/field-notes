import { addAddedWord, makeAddedWord } from '@coqui/contracts';
import { FakeClock } from '@coqui/testing';
import { describe, expect, it } from 'vitest';
import {
  buildWordsViewSync,
  RepasoData,
  repasoDataFromCatalog,
  repasoServingFromCatalog,
  wordPictureIndexOf,
  wordPicturePathOf,
  WORDS_WORDING,
} from '../src/index.ts';
import {
  makePair,
  makePlace,
  makeRepasoSentence,
  makeRepasoWord,
  RawGetterCourseCatalog,
  Rig,
  TestCourseCatalog,
} from './support.tsx';

function gamesData(): RepasoData {
  return new RepasoData(
    [
      makeRepasoSentence({
        clip: 'a-s1',
        story: 's1',
        text: 'Abuela pone la mesa.',
        tokens: ['abuela', 'pone', 'la', 'mesa'],
        forbidden: ['mesa'],
      }),
      makeRepasoSentence({
        clip: 'a-s2',
        story: 's2',
        text: 'El sol brilla.',
        tokens: ['el', 'sol', 'brilla'],
        forbidden: ['sol'],
      }),
    ],
    [
      makeRepasoWord({
        word: 'puerta',
        scoring: 'cual',
        pairLines: [{ clip: 'p', text: 'Esta es la puerta.', story: null }],
      }),
      makeRepasoWord({
        word: 'mesa',
        scoring: 'queOyes',
        sentences: [0],
      }),
      makeRepasoWord({
        word: 'sol',
        scoring: 'queOyes',
        sentences: [1],
      }),
      makeRepasoWord({
        word: 'luna',
        scoring: 'queOyes',
      }),
    ],
  );
}

function createRig(options: {
  readonly games?: RepasoData | null;
  readonly played?: boolean;
  readonly puertaDue?: boolean;
  readonly mesaDue?: boolean;
} = {}): Rig {
  const course = new TestCourseCatalog({
    places: [makePlace('casa', 1, 'La casa', ['s1', 's2'])],
    pairs: [makePair('puerta')],
    repaso: options.games ?? null,
  });
  const rig = new Rig({ course });
  if (options.played ?? true) rig.played('s1');
  rig.seedWord('puerta', { ear: 1, due: options.puertaDue ?? true ? -1 : 30 });
  rig.seedWord('mesa', { ear: 1, due: options.mesaDue ?? true ? -1 : 30 });
  rig.seedWord('sol', { ear: 1, due: 30 });
  rig.seedWord('luna', { ear: 1, due: 30 });
  return rig;
}

describe('repaso-count & buildWordsViewSync', () => {
  it('excludes unservable scheduled words from counts/buckets and sorts them after dated rows', () => {
    const rig = createRig({ games: gamesData(), puertaDue: false, mesaDue: true });
    rig.seedWord('sol', { ear: 1, due: -1 });
    rig.seedWord('luna', { ear: 1, due: 30 });

    const view = buildWordsViewSync({
      course: rig.course,
      progress: rig.progress,
      clock: rig.clock,
    });
    const sol = view.listening.rows.find((r) => r.record.w === 'sol');
    expect(sol?.inStory).toBe(true);
    expect(sol?.bucket).toBeNull();
    expect(sol?.isDueToday).toBe(false);
    expect(sol?.daysUntilDue).toBe(0);
    expect(sol?.dueLine).toBe(WORDS_WORDING.backInStory);

    const luna = view.listening.rows.find((r) => r.record.w === 'luna');
    expect(luna?.inStory).toBe(false);
    expect(luna?.bucket).toBeNull();
    expect(luna?.dueLine).toBe('');

    const order = view.listening.rows.map((r) => r.record.w);
    expect(order.indexOf('sol')).toBeGreaterThan(order.indexOf('puerta'));
    expect(order.indexOf('luna')).toBeGreaterThan(order.indexOf('puerta'));

    expect(view.listening.totalWords).toBe(2);
    expect(view.listening.buckets.total).toBe(2);
    expect(view.listening.dueToday).toBe(1);
    expect(view.listening.buckets.today).toBe(1);
    expect(view.hasReviewDue).toBe(true);
    expect(view.speaking.rows.some((r) => r.inStory)).toBe(false);
  });

  it('falls back to picture pairs when repaso data is absent', () => {
    const rig = createRig({ games: null, puertaDue: false, mesaDue: true });
    const view = buildWordsViewSync({
      course: rig.course,
      progress: rig.progress,
      clock: rig.clock,
    });
    expect(view.hasReviewDue).toBe(false);
    expect(view.listening.dueToday).toBe(0);
    expect(view.nextBackDays).toBe(30);
    expect(view.nextBackCount).toBe(1);
  });

  it('does not count words whose only sentence belongs to an unplayed story', () => {
    const rig = createRig({ games: gamesData(), played: false, puertaDue: false, mesaDue: true });
    const view = buildWordsViewSync({
      course: rig.course,
      progress: rig.progress,
      clock: rig.clock,
    });
    expect(view.hasReviewDue).toBe(false);
    expect(view.hasReviewWords).toBe(true);
  });

  it('matches RepasoServing.dueTodayCount across normal, later-today, parked, unservable, added, and duplicate-case keys', () => {
    const now = new Date(2026, 10, 30, 15, 0, 0).getTime();
    const laterToday = now + 10 * 60 * 1000;
    const course = new TestCourseCatalog({
      places: [makePlace('casa', 1, 'La casa', ['s1', 's2'])],
      pairs: [makePair('puerta'), makePair('casa'), makePair('ventana')],
      repaso: new RepasoData(
        [
          makeRepasoSentence({ clip: 'a-s1', story: 's1' }),
          makeRepasoSentence({ clip: 'a-s2', story: 's2', text: 'El sol brilla.' }),
        ],
        [
          makeRepasoWord({
            word: 'puerta',
            scoring: 'cual',
            pairLines: [{ clip: 'p', text: 'Esta es la puerta.', story: null }],
          }),
          makeRepasoWord({
            word: 'casa',
            scoring: 'cual',
            pairLines: [{ clip: 'c', text: 'Esta es la casa.', story: null }],
          }),
          makeRepasoWord({
            word: 'ventana',
            scoring: 'cual',
            pairLines: [{ clip: 'v', text: 'Esta es la ventana.', story: null }],
          }),
          makeRepasoWord({
            word: 'sol',
            scoring: 'queOyes',
            sentences: [1],
          }),
        ],
      ),
    });
    const rig = new Rig({ course, clock: new FakeClock(now), palabrasJsScheduler: true });
    rig.played('s1');
    rig.seedWord('puerta', { ear: 1, due: -1 });
    rig.seedWord('casa', { ear: 2, dueMs: laterToday });
    rig.seedWord('ventana', { ear: 2, dueMs: laterToday, earAparc: laterToday });
    rig.seedWord('sol', { ear: 1, due: -1 });
    rig.seedWord('Puerta', { ear: 1, due: -1 });
    addAddedWord(
      rig.progress,
      makeAddedWord({ word: 'zapato', meaning: 'shoe', addedAt: now }),
    );

    const serving = repasoServingFromCatalog(rig.course, rig.progress);
    expect(serving).not.toBeNull();
    const servingCount = serving?.dueTodayCount(rig.now) ?? -1;
    expect(servingCount).toBe(3);

    const view = buildWordsViewSync({
      course: rig.course,
      progress: rig.progress,
      clock: rig.clock,
    });
    expect(view.listening.dueToday).toBe(servingCount);
    expect(view.listening.buckets.today).toBe(servingCount);
    expect(view.hasReviewDue).toBe(true);
    expect(view.parkedTodayCount).toBe(1);
  });

  it('reads prototype getters returning raw JSON and caches parsed RepasoData and WordPictureIndex', () => {
    const rawRepaso: Readonly<Record<string, unknown>> = {
      v: 1,
      frases: [
        {
          clip: 'c-mesa',
          cuento: 's1',
          text: 'Abuela pone la mesa.',
          tokens: ['abuela', 'pone', 'la', 'mesa'],
          prohibidas: ['mesa'],
          oyes: true,
          arma: false,
        },
      ],
      palabras: [
        {
          w: 'mesa',
          lugar: 'casa',
          puntua: 'que_oyes',
          en: 'table',
          frases: [0],
        },
        { w: 'gato', lugar: 'casa', puntua: 'none' },
        { w: 'perro', lugar: 'casa', puntua: 'none' },
      ],
    };
    const rawPictures: Readonly<Record<string, unknown>> = {
      v: 1,
      palabras: [
        {
          w: 'mesa',
          lugar: 'casa',
          picturable: true,
          img: 'word_assets/mesa.png',
        },
      ],
    };

    const catalog = new RawGetterCourseCatalog({
      inner: new TestCourseCatalog({
        places: [makePlace('casa', 1, 'La casa', ['s1'])],
      }),
      rawRepaso,
      rawWordPictureIndex: rawPictures,
    });
    expect(Object.hasOwn(catalog, 'repaso')).toBe(false);
    expect(Object.hasOwn(catalog, 'wordPictureIndex')).toBe(false);
    const rig = new Rig({ course: catalog });
    rig.played('s1');
    rig.seedWord('mesa', { ear: 1, due: -1 });
    rig.seedWord('gato', { ear: 1, due: 10 });
    rig.seedWord('perro', { ear: 1, due: 10 });

    const data1 = repasoDataFromCatalog(catalog);
    const data2 = repasoDataFromCatalog(catalog);
    expect(data1).not.toBeNull();
    expect(data1).toBe(data2);
    expect(data1?.word('mesa')?.meaning).toBe('table');

    const index1 = wordPictureIndexOf(catalog);
    const index2 = wordPictureIndexOf(catalog);
    expect(index1).toBe(index2);
    expect(wordPicturePathOf(catalog, 'MESA')).toBe('word_assets/mesa.png');

    const serving = repasoServingFromCatalog(catalog, rig.progress);
    expect(serving?.dueTodayCount(rig.now)).toBe(1);
  });
});
