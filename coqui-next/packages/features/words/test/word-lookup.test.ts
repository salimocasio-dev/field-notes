import {
  addAddedWord,
  makeAddedWord,
  makeSkillRecord,
  SPANISH,
  type DictionaryMeaning,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  dictionaryForCourse,
  formatDictionaryAutofill,
  formatDictionaryMeanings,
  hasEarProgress,
  lookupSingleWordMeaning,
  lookUpWord,
  RepasoData,
  sanitizeDictionarySenses,
  WORDS_WORDING,
} from '../src/index.ts';
import {
  addedRig,
  ARABIC,
  FakeWordDictionary,
  makePair,
  makeRepasoSentence,
  makeRepasoWord,
  makeWordPicture,
  Rig,
  TestCourseCatalog,
} from './support.tsx';

describe('word-lookup: lookUpWord', () => {
  it('returns empty for blank, spaces, or bare punctuation', async () => {
    const rig = addedRig();
    await rig.course.load();
    for (const typed of ['', '   ', '¿?!', ' . , ']) {
      expect(lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, typed)).toEqual({
        kind: 'empty',
      });
    }
  });

  it('returns unknown collapsed for words neither learner nor course knows', async () => {
    const rig = addedRig();
    await rig.course.load();
    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, '  za   pato '),
    ).toEqual({ kind: 'unknown', word: 'za pato' });

    rig.seedWord('luna', { ear: 0, mouth: 1 });
    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'luna'),
    ).toEqual({ kind: 'unknown', word: 'luna' });
  });

  it('returns known for unmet course words with spelling, meaning, picture, and sound', async () => {
    const rig = addedRig({ zapatoInCourse: true });
    await rig.course.load();
    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'ZAPATO'),
    ).toEqual({
      kind: 'known',
      word: 'zapato',
      meaning: 'shoe',
      picturePath: 'word_assets/zapato.png',
      soloClip: 'solo-zapato',
      suggested: false,
    });
  });

  it('rejects picturable:false or non-word_assets paths for picturePath', async () => {
    const rig = addedRig({
      zapatoInCourse: true,
      wordPictures: [
        makeWordPicture({
          word: 'zapato',
          picturable: false,
          image: 'word_assets/zapato.png',
        }),
        makeWordPicture({
          word: 'pájaro',
          picturable: true,
          image: 'img/story.png',
        }),
      ],
    });
    await rig.course.load();
    const zapato = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'zapato',
    );
    expect(zapato.kind === 'known' ? zapato.picturePath : 'bad').toBeNull();
    const pajaro = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'pájaro',
    );
    expect(pajaro.kind === 'known' ? pajaro.picturePath : 'bad').toBeNull();
  });

  it('returns already for learner words and added words', async () => {
    const rig = addedRig();
    await rig.course.load();
    const casa = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'CASA',
    );
    expect(casa.kind).toBe('already');
    if (casa.kind === 'already') {
      expect(casa.word).toBe('casa');
      expect(casa.meaning).toBe('house');
      expect(casa.back).toBe(WORDS_WORDING.comesBackInDays(3));
      expect(casa.suggested).toBe(false);
    }

    addAddedWord(
      rig.progress,
      makeAddedWord({ word: 'zapato', meaning: 'shoe', addedAt: rig.now }),
    );
    const zapato = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'Zapato',
    );
    expect(zapato.kind).toBe('already');
    if (zapato.kind === 'already') {
      expect(zapato.word).toBe('zapato');
      expect(zapato.meaning).toBe('shoe');
      expect(zapato.back).toBe(WORDS_WORDING.comesBackToday);
    }
  });

  it('hasEarProgress counts any ear progress or oida, not mouth alone', () => {
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 0,
        ear: makeSkillRecord({ etapa: 1 }),
        mouth: makeSkillRecord(),
        read: null,
      }),
    ).toBe(true);
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 0,
        ear: makeSkillRecord({ due: 5 }),
        mouth: makeSkillRecord(),
        read: null,
      }),
    ).toBe(true);
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 0,
        ear: makeSkillRecord({ n: 1 }),
        mouth: makeSkillRecord(),
        read: null,
      }),
    ).toBe(true);
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 0,
        ear: makeSkillRecord({ presunta: 1 }),
        mouth: makeSkillRecord(),
        read: null,
      }),
    ).toBe(true);
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 1,
        ear: makeSkillRecord(),
        mouth: makeSkillRecord(),
        read: null,
      }),
    ).toBe(true);
    expect(
      hasEarProgress({
        w: 'x',
        primera: 0,
        oida: 0,
        ear: makeSkillRecord(),
        mouth: makeSkillRecord({ etapa: 2, n: 2 }),
        read: null,
      }),
    ).toBe(false);
  });

  it('returns "Comes back in the Town" only when an unfinished story references it', () => {
    const rig = addedRig();
    rig.course.repaso = new RepasoData(
      [
        makeRepasoSentence({
          clip: 'c-sol',
          story: 's2',
          text: 'El sol.',
          tokens: ['el', 'sol'],
          forbidden: ['sol'],
        }),
      ],
      [
        makeRepasoWord({ word: 'sol', scoring: 'none', sentences: [0] }),
        makeRepasoWord({ word: 'luna', scoring: 'none' }),
      ],
    );
    rig.seedWord('sol', { ear: 2, due: 4 });
    rig.seedWord('luna', { ear: 2, due: 4 });
    const sol = lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'sol');
    const luna = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'luna',
    );
    expect(sol.kind === 'already' ? sol.back : null).toBe(WORDS_WORDING.comesBackInStory);
    expect(luna.kind === 'already' ? luna.back : null).toBe('');
  });

  it('suggests normalized and short-prefix-stripped matches unless asTyped is true', async () => {
    const rig = addedRig();
    await rig.course.load();

    const pajaro = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'pajaro',
    );
    expect(pajaro.kind).toBe('known');
    if (pajaro.kind === 'known') {
      expect(pajaro.word).toBe('pájaro');
      expect(pajaro.suggested).toBe(true);
    }

    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'pajaro', {
        asTyped: true,
      }),
    ).toEqual({ kind: 'unknown', word: 'pajaro' });

    const laCasa = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'la casa',
    );
    expect(laCasa.kind === 'already' ? { word: laCasa.word, suggested: laCasa.suggested } : null).toEqual({
      word: 'casa',
      suggested: true,
    });

    const elPajaro = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'el pajaro',
    );
    expect(elPajaro.kind === 'known' ? { word: elPajaro.word, suggested: elPajaro.suggested } : null).toEqual({
      word: 'pájaro',
      suggested: true,
    });

    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'dame casa')
        .kind,
    ).toBe('unknown');
  });

  it('supports Arabic RTL courses and dictionary formatting', async () => {
    const arCourse = new TestCourseCatalog({
      language: ARABIC,
      pairs: [makePair('بيت')],
    });
    const rig = new Rig({ course: arCourse });
    await arCourse.load();
    rig.seedWord('بيت', { ear: 2, due: 3 });

    const found = lookUpWord(
      { course: rig.course, progress: rig.progress, clock: rig.clock },
      'بيت',
    );
    expect(found.kind === 'already' ? found.word : null).toBe('بيت');
    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, '؟!').kind,
    ).toBe('empty');
    expect(
      lookUpWord({ course: rig.course, progress: rig.progress, clock: rig.clock }, 'قطة').kind,
    ).toBe('unknown');

    const dict = new FakeWordDictionary({
      languageCode: 'es',
      entries: {
        casa: [{ headword: 'casa', meaning: 'house; home' }],
        fue: [
          { headword: 'ir', meaning: 'to go' },
          { headword: 'ser', meaning: 'to be' },
        ],
      },
    });
    expect(dictionaryForCourse(dict, SPANISH)).toBe(dict);
    expect(dictionaryForCourse(dict, ARABIC)).toBeNull();
    expect(
      formatDictionaryMeanings('¡Casa!', [{ headword: 'casa', meaning: 'house; home' }]),
    ).toBe('house; home');
    expect(
      formatDictionaryMeanings('fue', [
        { headword: 'ir', meaning: 'to go' },
        { headword: 'ser', meaning: 'to be' },
      ]),
    ).toBe('ir: to go / ser: to be');
    expect(
      formatDictionaryMeanings('cancion', [{ headword: 'canción', meaning: 'song' }]),
    ).toBe('canción: song');
    const emptyMeanings: readonly DictionaryMeaning[] = [
      { headword: 'casa', meaning: '   ' },
    ];
    expect(formatDictionaryMeanings('casa', emptyMeanings)).toBeNull();
    expect(await lookupSingleWordMeaning(dict, SPANISH, 'fue')).toBe('ir: to go / ser: to be');
  });

  it('sanitizes pejorative/vulgar clauses and returns primary autofill without jumping to secondary senses', () => {
    expect(
      sanitizeDictionarySenses('butterfly; male homosexual; butterfly stroke'),
    ).toEqual(['butterfly', 'butterfly stroke']);
    expect(
      formatDictionaryMeanings('mariposa', [
        { headword: 'mariposa', meaning: 'butterfly; male homosexual; butterfly stroke' },
      ]),
    ).toBe('butterfly; butterfly stroke');
    expect(
      formatDictionaryAutofill('mariposa', [
        { headword: 'mariposa', meaning: 'butterfly; male homosexual; butterfly stroke' },
      ]),
    ).toBe('butterfly');

    // Plain anatomical/medical terms remain intact.
    expect(
      formatDictionaryAutofill('pene', [
        { headword: 'pene', meaning: 'penis; penny (1 cent coin)' },
      ]),
    ).toBe('penis');
    expect(
      formatDictionaryMeanings('bollo', [
        { headword: 'bollo', meaning: 'vulva; bun; puff, tuft' },
      ]),
    ).toBe('vulva; bun; puff, tuft');

    // Clause-level filtering preserves clean comma clauses inside a primary sense.
    expect(
      formatDictionaryAutofill('perra', [
        { headword: 'perra', meaning: 'bitch, female dog; prostitute, whore, slut; cash, dosh, dough (money)' },
      ]),
    ).toBe('female dog');
    expect(
      formatDictionaryMeanings('perra', [
        { headword: 'perra', meaning: 'bitch, female dog; prostitute, whore, slut; cash, dosh, dough (money)' },
      ]),
    ).toBe('female dog; cash, dosh, dough (money)');
    expect(
      formatDictionaryAutofill('quejarse', [
        { headword: 'quejarse', meaning: 'to complain, to whine, to gripe, to grouse, to fuss, to bitch, to beef' },
      ]),
    ).toBe('to complain, to whine, to gripe, to grouse, to fuss, to beef');
    expect(
      formatDictionaryAutofill('retrasado', [
        { headword: 'retrasado', meaning: 'delayed, retarded; retarded, moronic, dumb; moron' },
      ]),
    ).toBe('delayed');

    // Ambiguous ordinary English words ("chink", "retard") are not blocked, and original spacing is preserved.
    expect(
      formatDictionaryAutofill('grieta', [
        { headword: 'grieta', meaning: 'crack, chink, crevice; chap (cleft in the skin)' },
      ]),
    ).toBe('crack, chink, crevice');
    expect(
      formatDictionaryAutofill('retrasar', [
        { headword: 'retrasar', meaning: 'to delay, to set back, to slow down, to postpone, to retard, to hold up, to…' },
      ]),
    ).toBe('to delay, to set back, to slow down, to postpone, to retard, to hold up, to…');

    // Parenthesized commas stay intact when splitting clauses.
    expect(
      sanitizeDictionarySenses('bitch, helper (small, quick); other'),
    ).toEqual(['helper (small, quick)', 'other']);

    // Fully blocked entries return null.
    expect(
      formatDictionaryMeanings('rusa', [
        { headword: 'rusa', meaning: 'tit fuck, titwank, titjob (mammary intercourse)' },
      ]),
    ).toBeNull();
    expect(
      formatDictionaryAutofill('rusa', [
        { headword: 'rusa', meaning: 'tit fuck, titwank, titjob (mammary intercourse)' },
      ]),
    ).toBeNull();
    expect(
      formatDictionaryAutofill('loca', [
        { headword: 'loca', meaning: 'an effeminate man or boy; a very flirtatious homosexual man or boy' },
      ]),
    ).toBeNull();

    // When the primary sense is completely blocked, autofill returns null instead of jumping to a later sense.
    expect(
      formatDictionaryAutofill('mandado', [
        { headword: 'mandado', meaning: 'cock (penis); errand; shopping, act of buying' },
      ]),
    ).toBeNull();
    expect(
      formatDictionaryMeanings('mandado', [
        { headword: 'mandado', meaning: 'cock (penis); errand; shopping, act of buying' },
      ]),
    ).toBe('errand; shopping, act of buying');

    expect(
      formatDictionaryAutofill('fue', [
        { headword: 'ir', meaning: 'to go' },
        { headword: 'ser', meaning: 'to be' },
      ]),
    ).toBe('to go');
    expect(
      formatDictionaryMeanings('fue', [
        { headword: 'ir', meaning: 'to go' },
        { headword: 'ser', meaning: 'to be' },
      ]),
    ).toBe('ir: to go / ser: to be');

    // When an exact-headword entry's primary sense is blocked, autofill may fall back to another clean lemma entry.
    expect(
      formatDictionaryAutofill('mojada', [
        { headword: 'mojada', meaning: 'wetback' },
        { headword: 'mojado', meaning: 'wet' },
      ]),
    ).toBe('wet');
    expect(
      formatDictionaryMeanings('mojada', [
        { headword: 'mojada', meaning: 'wetback' },
        { headword: 'mojado', meaning: 'wet' },
      ]),
    ).toBe('mojado: wet');

    expect(
      formatDictionaryAutofill('juju', [
        { headword: 'juju', meaning: 'pussy, cunt, snatch (vagina)' },
      ]),
    ).toBeNull();
    expect(
      formatDictionaryMeanings('juju', [
        { headword: 'juju', meaning: 'pussy, cunt, snatch (vagina)' },
      ]),
    ).toBeNull();

    expect(
      formatDictionaryAutofill('acabadura', [
        { headword: 'acabadura', meaning: 'cum, semen' },
      ]),
    ).toBe('semen');
  });
});
