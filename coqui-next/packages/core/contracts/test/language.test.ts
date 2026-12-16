// Ports of coqui_contracts_test.dart (normalize, Mulberry32),
// language_entitlements_routes_test.dart and spanish_ref_parity_test.dart. The Dart
// parity test over coqui/ref/ reads outside this package, so the old-rule comparison
// runs over in-package lines.
import { describe, expect, test } from 'vitest';
import {
  ALLOW_ALL_ENTITLEMENTS,
  callBriefToJson,
  courseLanguage,
  type CourseCatalog,
  FEATURES,
  type Language,
  type LanguageCatalog,
  languageTokens,
  makeCallBrief,
  makeLanguage,
  Mulberry32,
  normalize,
  normalizeForLanguage,
  parseCallBrief,
  PLANS,
  SPANISH,
  SPANISH_CALL_AGENT_ID,
  UnsupportedCapabilityError,
} from '../src/index';
import { legacySpanishNormalize } from './fixtures/legacy-spanish-normalize';
import { decode, type Json, oldCode } from './fixtures/old-code';

const arabic = makeLanguage({
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-SA',
  direction: 'rtl',
  script: 'Arab',
  partnerName: 'Tariq',
  callAgentId: 'agent_arabic_test',
  micWords: {
    ready: 'اضغط وتكلم',
    listening: 'أسمعك',
    thinking: 'لحظة',
    theySpeak: 'استمع',
    right: 'ممتاز',
    notYet: 'مرة أخرى',
  },
  tabNames: { library: 'المكتبة', words: 'الكلمات', map: 'الخريطة', speak: 'تكلم', me: 'أنا' },
});

const french: Language = { ...SPANISH, code: 'fr', englishName: 'French' };
const cyrillic: Language = { ...SPANISH, code: 'ru', englishName: 'Russian', script: 'Cyrl' };

describe('normalize is PAL.norm', () => {
  test('there are 30 strings', () => {
    expect(oldCode.normCases).toHaveLength(30);
  });

  test.each(oldCode.normCases)('%j -> %j', (input, expected) => {
    expect(normalize(input)).toBe(expected);
    expect(normalizeForLanguage(SPANISH, input)).toBe(expected);
  });

  test('matches the frozen old rules on stored lines', () => {
    const lines = [
      ...oldCode.normCases.map(([input]) => input),
      ...oldCode.cursoJson.split('"'),
      ...oldCode.cualFrenteJson.split('"'),
      ...oldCode.llamadasJson.split('"'),
    ];
    for (const line of lines) {
      expect(normalize(line), String(line)).toBe(legacySpanishNormalize(line));
    }
  });

  test('folds the French oe ligature', () => {
    for (const word of ['œuf', 'ŒUF', 'Œuf']) {
      expect(normalizeForLanguage(french, word)).toBe(' oeuf ');
      expect(normalize(word)).toBe(' oeuf ');
    }
    expect(normalize("l'œuf")).toBe(' l oeuf ');
    expect(normalize('CŒUR')).toBe(normalize('coeur'));
    expect(normalize('Un œuf fraîchement cuit !')).toBe(' un oeuf fraichement cuit ');
    const tokens = languageTokens(french, "3 œufs et l'ŒUF");
    expect(tokens.map((token) => token.text)).toEqual(['3', 'œufs', 'et', 'l', 'ŒUF']);
  });
});

describe('Mulberry32', () => {
  test('seed 1 gives the ten values node gives', () => {
    const rng = new Mulberry32(1);
    expect(Array.from({ length: 10 }, () => rng.next())).toEqual(oldCode.mulberry32Seed1);
  });

  test('values stay in [0, 1) and two of one seed agree', () => {
    const a = new Mulberry32(123456789);
    const b = new Mulberry32(123456789);
    for (let index = 0; index < 1000; index += 1) {
      const value = a.next();
      expect(value).toBeGreaterThanOrEqual(0);
      expect(value).toBeLessThan(1);
      expect(b.next()).toBe(value);
    }
  });
});

describe('Language', () => {
  test('Spanish has the recorded fields and frozen words', () => {
    expect(SPANISH).toMatchObject({
      code: 'es',
      englishName: 'Spanish',
      nativeName: 'Español',
      recognitionLocale: 'es-US',
      direction: 'ltr',
      script: 'Latn',
      partnerName: 'Danny',
      callAgentId: SPANISH_CALL_AGENT_ID,
      a11yWords: {},
    });
    expect(SPANISH.micWords).toEqual({
      ready: 'Toca y habla',
      listening: 'Te escucho',
      thinking: 'Un momento',
      theySpeak: 'Escucha',
      right: '¡Muy bien!',
      notYet: 'Otra vez',
    });
    expect(SPANISH.tabNames).toEqual({
      library: 'Biblioteca',
      words: 'Palabras',
      map: 'Mapa',
      speak: 'Hablar',
      me: 'Yo',
    });
    expect(Object.isFrozen(SPANISH.micWords)).toBe(true);
    expect(Object.isFrozen(SPANISH.tabNames)).toBe(true);
    expect(Object.isFrozen(SPANISH.a11yWords)).toBe(true);
  });

  test('tokens keep UTF-16 offsets', () => {
    for (const line of ['¡Hola, abuela! ¿Cómo estás?', '   ...   ', '', 'uno-dos/tres 😀 ya']) {
      for (const token of languageTokens(SPANISH, line)) {
        expect(line.slice(token.start, token.end)).toBe(token.text);
      }
    }
    expect(languageTokens(SPANISH, 'uno-dos')).toEqual([
      { text: 'uno', start: 0, end: 3 },
      { text: 'dos', start: 4, end: 7 },
    ]);
  });

  test.each<[string, Record<string, string>]>([
    ['missing tab', { library: 'a', words: 'b', speak: 'd', me: 'e' }],
    ['extra tab', { ...SPANISH.tabNames, extra: 'Extra' }],
    ['blank tab', { ...SPANISH.tabNames, me: '   ' }],
  ])('rejects %s', (_, tabNames) => {
    expect(() => makeLanguage({ ...SPANISH, tabNames })).toThrow(TypeError);
  });

  test('rejects wrong mic words and keeps a11y words', () => {
    expect(() => makeLanguage({ ...SPANISH, micWords: {} })).toThrow(TypeError);
    expect(() =>
      makeLanguage({ ...SPANISH, micWords: { ...SPANISH.micWords, notYet: '' } }),
    ).toThrow(/empty: notYet/);
    expect(makeLanguage({ ...SPANISH, a11yWords: { close: 'Cerrar' } }).a11yWords).toEqual({
      close: 'Cerrar',
    });
  });
});

describe('Arabic and unsupported scripts', () => {
  const n = (value: string): string => normalizeForLanguage(arabic, value);

  test('strips marks and tatweel and folds alef', () => {
    expect(n('مرحبا')).toBe(' مرحبا ');
    expect(n('مَرْحَبًا')).toBe(' مرحبا ');
    expect(n('السَّلَامُ عَلَيْكُمْ!')).toBe(' السلام عليكم ');
    expect(n('أحمد، إبراهيم، آمين')).toBe(' احمد ابراهيم امين ');
    expect(n('مـرحـبا')).toBe(' مرحبا ');
    const line = 'مَرْحَبًا، كَيْفَ حَالُكَ؟';
    expect(languageTokens(arabic, line).map((token) => token.text)).toEqual([
      'مَرْحَبًا',
      'كَيْفَ',
      'حَالُكَ',
    ]);
  });

  test('keeps ta marbuta, ha, alef maksura and ya apart', () => {
    expect(n('مدرسة')).not.toBe(n('مدرسه'));
    expect(n('على')).not.toBe(n('علي'));
    expect(n('عَلَى')).toBe(' على ');
    expect(n('عَلِيّ')).toBe(' علي ');
  });

  test('keeps both digit sets', () => {
    expect(n('٠١٢٣٤٥٦٧٨٩')).toBe(' ٠١٢٣٤٥٦٧٨٩ ');
    expect(n('0123456789')).toBe(' 0123456789 ');
    expect(n('٣ تُفَّاحَات')).toBe(' ٣ تفاحات ');
    expect(n('شـــاي 5')).toBe(' شاي 5 ');
    expect(n('إثنان ٢ و 2')).toBe(' اثنان ٢ و 2 ');
    expect(n('١٢،٣٤')).toBe(' ١٢ ٣٤ ');
    expect(languageTokens(arabic, '٣ تفاحات و 5 أرغفة').map((token) => token.text)).toEqual([
      '٣',
      'تفاحات',
      'و',
      '5',
      'أرغفة',
    ]);
  });

  test('an unknown script throws, naming the script', () => {
    expect(() => normalizeForLanguage(cyrillic, 'Привет')).toThrow(UnsupportedCapabilityError);
    expect(() => normalizeForLanguage(cyrillic, 'Привет')).toThrow(/Cyrl/);
    expect(() => languageTokens(cyrillic, 'Привет')).toThrow(/Cyrl/);
  });
});

test('a course without a language is Spanish', () => {
  const plain = {} as CourseCatalog;
  expect(courseLanguage(plain)).toBe(SPANISH);
  const aware = { language: arabic } as CourseCatalog & LanguageCatalog;
  expect(courseLanguage(aware)).toBe(arabic);
});

test('AllowAllEntitlements allows everything and has no prices', async () => {
  expect(PLANS).toEqual(['free', 'course', 'courseAndCalls']);
  expect(FEATURES).toEqual(['calls', 'everyPlace', 'library']);
  expect(ALLOW_ALL_ENTITLEMENTS.plan).toBe('courseAndCalls');
  for (const feature of FEATURES) expect(ALLOW_ALL_ENTITLEMENTS.has(feature)).toBe(true);
  for (const plan of PLANS) {
    expect(ALLOW_ALL_ENTITLEMENTS.priceOf(plan)).toBeNull();
    expect(ALLOW_ALL_ENTITLEMENTS.callMinutes(plan)).toBeNull();
    await ALLOW_ALL_ENTITLEMENTS.buy(plan);
  }
  await ALLOW_ALL_ENTITLEMENTS.restore();
  ALLOW_ALL_ENTITLEMENTS.changes.subscribe(() => {
    throw new Error('never fires');
  })();
});

test('CallBrief agent id defaults to Spanish and round-trips when set', () => {
  const casa = decode(oldCode.llamadasJson)['casa'] as Json;
  const brief = parseCallBrief('casa', casa);
  expect(brief.agentId).toBe(SPANISH_CALL_AGENT_ID);
  expect(callBriefToJson(brief)).toEqual(casa);

  const viaParameter = parseCallBrief('casa', casa, arabic.callAgentId);
  expect(callBriefToJson(viaParameter)['agentId']).toBe(arabic.callAgentId);
  const viaJson = parseCallBrief('casa', { ...casa, agentId: 'agent_custom_123' });
  expect(callBriefToJson(viaJson)['agentId']).toBe('agent_custom_123');
  expect(
    makeCallBrief({ placeId: 'casa', minutes: 5, job: 'j', opening: 'o' }).agentId,
  ).toBe(SPANISH_CALL_AGENT_ID);
});
