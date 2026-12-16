import { UnsupportedCapabilityError } from './capability';
import { dartToLowerCase } from './dart-lowercase';
import { isDartLetterMarkOrNumber, isDartLetterOrNumber } from './dart-unicode-classes';
import { normalizeLatin } from './latin-rules';
import { dartTrim } from './text';

// language.dart: LanguageDirection
export const LANGUAGE_DIRECTIONS = ['ltr', 'rtl'] as const;
export type LanguageDirection = (typeof LANGUAGE_DIRECTIONS)[number];

// language.dart: languageTabKeys
/** The five keys of `tabNames`, in the tab bar's order. */
export const LANGUAGE_TAB_KEYS = ['library', 'words', 'map', 'speak', 'me'] as const;
export type LanguageTabKey = (typeof LANGUAGE_TAB_KEYS)[number];

// language.dart: languageMicKeys
/** The six keys of `micWords`. */
export const LANGUAGE_MIC_KEYS = [
  'ready',
  'listening',
  'thinking',
  'theySpeak',
  'right',
  'notYet',
] as const;
export type LanguageMicKey = (typeof LANGUAGE_MIC_KEYS)[number];

// language.dart: spanishCallAgentId
export const SPANISH_CALL_AGENT_ID = 'agent_3301m795q3xtfpx8c99zc0s870vm';

// language.dart: WordToken
/** One word of a text: `text` as written, `start` and `end` as UTF-16 offsets `[start, end)`. */
export interface WordToken {
  readonly text: string;
  readonly start: number;
  readonly end: number;
}

// language.dart: Language
/** A language the app teaches. Build one with `makeLanguage`. */
export interface Language {
  /** BCP-47 tag, such as `es`. */
  readonly code: string;
  readonly englishName: string;
  readonly nativeName: string;
  readonly recognitionLocale: string;
  readonly direction: LanguageDirection;
  /** ISO 15924 script code, such as `Latn` or `Arab`. */
  readonly script: string;
  readonly partnerName: string;
  readonly callAgentId: string;
  readonly micWords: Readonly<Record<LanguageMicKey, string>>;
  readonly tabNames: Readonly<Record<LanguageTabKey, string>>;
  /** Optional accessibility labels. */
  readonly a11yWords: Readonly<Record<string, string>>;
}

export interface LanguageSpec extends Omit<Language, 'micWords' | 'tabNames' | 'a11yWords'> {
  readonly micWords: Readonly<Record<string, string>>;
  readonly tabNames: Readonly<Record<string, string>>;
  readonly a11yWords?: Readonly<Record<string, string>>;
}

// language.dart: _exactly
function exactly<K extends string>(
  what: string,
  given: Readonly<Record<string, string>>,
  keys: readonly K[],
): Readonly<Record<K, string>> {
  const known: readonly string[] = keys;
  const missing = keys.filter((key) => !Object.hasOwn(given, key));
  const extra = Object.keys(given).filter((key) => !known.includes(key));
  const empty = keys.filter(
    (key) => Object.hasOwn(given, key) && dartTrim(given[key] ?? '') === '',
  );
  if (missing.length > 0 || extra.length > 0 || empty.length > 0) {
    const detail = [
      missing.length > 0 ? `; missing: ${missing.join(', ')}` : '',
      extra.length > 0 ? `; extra: ${extra.join(', ')}` : '',
      empty.length > 0 ? `; empty: ${empty.join(', ')}` : '',
    ].join('');
    // Dart: ArgumentError
    throw new TypeError(
      `${what}: must have non-empty values for exactly ${keys.join(', ')}${detail}`,
    );
  }
  const entries = keys.map((key): [K, string] => [key, given[key] ?? '']);
  return Object.freeze(Object.fromEntries(entries) as Record<K, string>);
}

// language.dart: Language constructor
/**
 * Throws TypeError when `micWords` or `tabNames` does not have exactly its keys with
 * non-empty values: a course without them does not load.
 */
export function makeLanguage(spec: LanguageSpec): Language {
  return Object.freeze({
    code: spec.code,
    englishName: spec.englishName,
    nativeName: spec.nativeName,
    recognitionLocale: spec.recognitionLocale,
    direction: spec.direction,
    script: spec.script,
    partnerName: spec.partnerName,
    callAgentId: spec.callAgentId,
    micWords: exactly('micWords', spec.micWords, LANGUAGE_MIC_KEYS),
    tabNames: exactly('tabNames', spec.tabNames, LANGUAGE_TAB_KEYS),
    a11yWords: Object.freeze({ ...spec.a11yWords }),
  });
}

// language.dart: Language.spanish
export const SPANISH: Language = makeLanguage({
  code: 'es',
  englishName: 'Spanish',
  nativeName: 'Español',
  recognitionLocale: 'es-US',
  direction: 'ltr',
  script: 'Latn',
  partnerName: 'Danny',
  callAgentId: SPANISH_CALL_AGENT_ID,
  micWords: {
    ready: 'Toca y habla',
    listening: 'Te escucho',
    thinking: 'Un momento',
    theySpeak: 'Escucha',
    right: '¡Muy bien!',
    notYet: 'Otra vez',
  },
  tabNames: {
    library: 'Biblioteca',
    words: 'Palabras',
    map: 'Mapa',
    speak: 'Hablar',
    me: 'Yo',
  },
});

function unsupportedScript(language: Language): UnsupportedCapabilityError {
  return new UnsupportedCapabilityError(
    `No word rules for script "${language.script}" (${language.englishName}).`,
  );
}

// What Dart's allMatches gives for a `[...]+` class in unicode mode: the runs of code
// points that are in it, at their UTF-16 offsets.
function wordRuns(value: string, inWord: (codePoint: number) => boolean): WordToken[] {
  const tokens: WordToken[] = [];
  let start = -1;
  let at = 0;
  const close = (): void => {
    if (start >= 0) tokens.push({ text: value.slice(start, at), start, end: at });
    start = -1;
  };
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && inWord(codePoint)) {
      if (start < 0) start = at;
    } else {
      close();
    }
    at += character.length;
  }
  close();
  return tokens;
}

// language.dart: _normalizeArabic. Not yet reviewed by a native Arabic speaker.
// Strips tashkeel and tatweel, folds the alef variants to bare alef, keeps ta marbuta,
// ha, alef maksura and ya distinct, and never converts between digit sets.
function normalizeArabic(value: string | null): string {
  // The two classes are explicit code points, so they match Dart's on every host.
  const out = dartToLowerCase(value ?? '')
    .replace(/[ؐ-ًؚ-ٰٟۖ-ۭـ]/g, '')
    .replace(/[آأإٱ]/g, 'ا');
  // Dart: everything that is not a letter or number becomes one space, then trim.
  const words = wordRuns(out, isDartLetterOrNumber).map((token) => token.text);
  return ` ${words.join(' ')} `;
}

// language.dart: Language.normalize
/** Normalises `value` for word matching. `Latn` and `Arab` only. */
export function normalizeForLanguage(language: Language, value: string | null): string {
  if (language.script === 'Latn') return normalizeLatin(value);
  if (language.script === 'Arab') return normalizeArabic(value);
  throw unsupportedScript(language);
}

// language.dart: Language.tokens
/** Splits `value` into words as written. `Latn` and `Arab` only. */
export function languageTokens(language: Language, value: string): WordToken[] {
  let inWord: (codePoint: number) => boolean;
  if (language.script === 'Latn') inWord = isDartLetterOrNumber;
  else if (language.script === 'Arab') inWord = isDartLetterMarkOrNumber;
  else throw unsupportedScript(language);
  return wordRuns(value, inWord);
}
