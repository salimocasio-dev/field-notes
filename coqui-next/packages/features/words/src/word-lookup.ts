import {
  addedWordKey,
  addedWordsOf,
  courseLanguage,
  languageTokens,
  normalizeForLanguage,
  type AddedWord,
  type Clock,
  type CourseCatalog,
  type DictionaryMeaning,
  type Language,
  type PhoneVoice,
  type ProgressStore,
  type WordDictionary,
  type WordRecord,
} from '@coqui/contracts';
import { wordPicturePathOf } from './word-pictures.ts';
import { wordTokens } from './text-rules.ts';
import { earReturnLine, ServingView } from './words-view.ts';

export interface LookupEmpty {
  readonly kind: 'empty';
}

export interface LookupAlready {
  readonly kind: 'already';
  readonly word: string;
  readonly meaning: string | null;
  readonly back: string;
  readonly record: WordRecord | null;
  readonly picturePath: string | null;
  readonly soloClip: string | null;
  readonly suggested: boolean;
}

export interface LookupKnown {
  readonly kind: 'known';
  readonly word: string;
  readonly meaning: string | null;
  readonly picturePath: string | null;
  readonly soloClip: string | null;
  readonly suggested: boolean;
}

export interface LookupUnknown {
  readonly kind: 'unknown';
  readonly word: string;
}

export type WordLookup = LookupEmpty | LookupAlready | LookupKnown | LookupUnknown;

export function soloClipOf(course: CourseCatalog, soloId: string | null | undefined): string | null {
  const solo = soloId?.trim();
  if (solo === undefined || solo === '' || course.clip(solo) === null) return null;
  return solo;
}

function collapseSpaces(value: string): string {
  return value.trim().replace(/\s+/g, ' ');
}

export function hasEarProgress(record: WordRecord): boolean {
  return (
    record.ear.etapa > 0 ||
    record.ear.due !== 0 ||
    record.ear.n > 0 ||
    (record.ear.presunta !== null && record.ear.presunta !== 0) ||
    record.oida > 0
  );
}

export interface WordLookupDeps {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly phoneVoice?: PhoneVoice | null;
}

function byKey<T>(items: Iterable<T>, key: string, wordOf: (item: T) => string): T | null {
  for (const item of items) {
    if (addedWordKey(wordOf(item)) === key) return item;
  }
  return null;
}

function suggest(result: WordLookup): WordLookup {
  if (result.kind === 'already' || result.kind === 'known') {
    return { ...result, suggested: true };
  }
  return result;
}

class Finder {
  readonly lang: Language;
  readonly view: ServingView;
  readonly added: readonly AddedWord[];
  readonly records: readonly WordRecord[];
  readonly courseWords: readonly string[];
  private readonly deps: WordLookupDeps;

  constructor(deps: WordLookupDeps) {
    this.deps = deps;
    this.lang = courseLanguage(deps.course);
    this.view = new ServingView(deps.course, deps.progress, deps.phoneVoice ?? null);
    this.added = addedWordsOf(deps.progress);
    this.records = Array.from(deps.progress.words);
    this.courseWords =
      this.view.serving !== null
        ? this.view.serving.data.words.map((w) => w.word)
        : deps.course.pairs.map((p) => p.word);
  }

  private candidates(): string[] {
    return [
      ...this.added.map((a) => a.word),
      ...this.records.map((r) => r.w),
      ...this.courseWords,
    ];
  }

  exact(text: string): { readonly found: boolean; readonly result: WordLookup | null } {
    const key = addedWordKey(text);
    for (const candidate of this.candidates()) {
      if (addedWordKey(candidate) === key) {
        return { found: true, result: this.classify(candidate, false) };
      }
    }
    return { found: false, result: null };
  }

  normalized(text: string): WordLookup | null {
    const norm = normalizeForLanguage(this.lang, text).trim();
    if (norm === '') return null;
    for (const candidate of this.candidates()) {
      if (normalizeForLanguage(this.lang, candidate).trim() !== norm) continue;
      const result = this.classify(candidate, true);
      if (result !== null) return result;
    }
    return null;
  }

  private classify(word: string, suggested: boolean): WordLookup | null {
    const key = addedWordKey(word);
    const addedWord = byKey(this.added, key, (a) => a.word);
    const record = byKey(this.records, key, (r) => r.w);
    const courseWord = this.view.serving?.courseWord(word) ?? null;
    const pair = byKey(this.deps.course.pairs, key, (p) => p.word);
    const courseSpelling = courseWord?.word ?? pair?.word ?? null;
    const inCourse = courseSpelling !== null;
    const already = addedWord !== null || (record !== null && hasEarProgress(record));
    const spelling = already ? (record?.w ?? addedWord?.word ?? null) : courseSpelling;
    if ((!already && !inCourse) || spelling === null) return null;

    const picturePath = wordPicturePathOf(this.deps.course, spelling);
    const courseEntry = this.view.serving?.courseWord(spelling) ?? null;
    const courseMeaning = courseEntry?.meaning?.trim();
    const meaning =
      courseMeaning !== undefined && courseMeaning !== ''
        ? courseMeaning
        : (addedWord?.meaning ?? null);
    const soloClip = soloClipOf(this.deps.course, courseEntry?.solo);

    if (already) {
      return {
        kind: 'already',
        word: spelling,
        meaning,
        back: earReturnLine({
          record,
          serves: this.view.canServe(spelling),
          returnsInStory: this.view.returnsInStory(spelling),
          nowMs: this.deps.clock.nowMs(),
        }),
        record,
        picturePath,
        soloClip,
        suggested,
      };
    }

    return {
      kind: 'known',
      word: spelling,
      meaning,
      picturePath,
      soloClip,
      suggested,
    };
  }
}

export function lookUpWord(
  deps: WordLookupDeps,
  typed: string,
  options: { readonly asTyped?: boolean } = {},
): WordLookup {
  const asTyped = options.asTyped ?? false;
  const lang = courseLanguage(deps.course);
  if (wordTokens(typed, lang).length === 0) return { kind: 'empty' };
  const typedWord = collapseSpaces(typed);
  const finder = new Finder(deps);

  const exact = finder.exact(typedWord);
  if (exact.found) {
    return exact.result ?? { kind: 'unknown', word: typedWord };
  }
  if (asTyped) return { kind: 'unknown', word: typedWord };

  const loose = finder.normalized(typedWord);
  if (loose !== null) return loose;

  const tokens = wordTokens(typedWord, lang);
  const firstToken = tokens[0];
  if (tokens.length >= 2 && firstToken !== undefined && Array.from(firstToken).length <= 3) {
    const parts = languageTokens(lang, typedWord);
    const secondPart = parts[1];
    if (parts.length >= 2 && secondPart !== undefined) {
      const rest = typedWord.slice(secondPart.start).trim();
      if (rest !== '') {
        const restExact = finder.exact(rest);
        if (restExact.found && restExact.result !== null) return suggest(restExact.result);
        const restNorm = finder.normalized(rest);
        if (restNorm !== null) return restNorm;
      }
    }
  }

  return { kind: 'unknown', word: typedWord };
}

export function dictionaryForCourse(
  dictionary: WordDictionary | null | undefined,
  language: Language,
): WordDictionary | null {
  if (dictionary === undefined || dictionary === null) return null;
  return dictionary.languageCode === language.code ? dictionary : null;
}

const EDGE_NON_WORD = /^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$/gu;

const BLOCKED_CLAUSE_PATTERN = new RegExp(
  [
    '\\b(?:male homosexual|effeminate man|flirtatious homosexual|affected homosexual|to be queer)\\b',
    '\\b(?:faggot|dyke|tranny|shemale|nigg(?:er|a)s?|spics?|kikes?|wetbacks?)\\b',
    '\\b(?:prostitut(?:e|ion)|whore(?:house)?|slut|brothel|pimp|cuckold)\\b',
    '\\b(?:bitch(?:es)?|asshole|arsehole|bastard|fuck(?:ing|er|ed|s)?|shit(?:ty|ting|s)?|cunt|dick|cum)\\b',
    '\\bpussy\\b(?!\\s*cat)',
    '\\bcock\\s*\\(penis\\)',
    '\\bsnatch\\s*\\(vagina\\)',
    '\\b(?:blowjob|suck off|tit\\s*fuck|titwank|titjob|mammary intercourse|boob(?:s|ies)|knockers|well-hung)\\b',
    '\\b(?:masturbat\\w*|ejaculat\\w*|fellatio|cunnilingus|dildo|porn(?:o|ography)?|horny|sodomy)\\b',
    '\\b(?:retarded|moron(?:ic)?)\\b',
  ].join('|'),
  'i',
);

function splitTopLevelCommas(sense: string): string[] {
  const clauses: string[] = [];
  let depth = 0;
  let start = 0;
  for (let i = 0; i < sense.length; i += 1) {
    const ch = sense[i];
    if (ch === '(') {
      depth += 1;
    } else if (ch === ')' && depth > 0) {
      depth -= 1;
    } else if (ch === ',' && depth === 0) {
      const clause = sense.slice(start, i).trim();
      if (clause !== '') clauses.push(clause);
      start = i + 1;
    }
  }
  const tail = sense.slice(start).trim();
  if (tail !== '') clauses.push(tail);
  return clauses;
}

function cleanDictionarySense(sense: string): string | null {
  const trimmed = sense.trim();
  if (trimmed === '') return null;
  const clauses = splitTopLevelCommas(trimmed);
  if (clauses.length === 0) return null;
  const kept = clauses.filter((clause) => !BLOCKED_CLAUSE_PATTERN.test(clause));
  if (kept.length === 0) return null;
  if (kept.length === clauses.length) return trimmed;
  return kept.join(', ');
}

export function sanitizeDictionarySenses(meaning: string): readonly string[] {
  return meaning
    .split(';')
    .map((segment) => segment.trim())
    .filter((segment) => segment !== '')
    .map(cleanDictionarySense)
    .filter((sense): sense is string => sense !== null);
}

function cleanedTypedKey(typedWord: string): string {
  const cleaned = typedWord.trim().replace(EDGE_NON_WORD, '');
  return addedWordKey(cleaned === '' ? typedWord : cleaned);
}

export function formatDictionaryMeanings(
  typedWord: string,
  meanings: readonly DictionaryMeaning[],
): string | null {
  if (meanings.length === 0) return null;
  const typedKey = cleanedTypedKey(typedWord);
  const parts: string[] = [];
  for (const entry of meanings) {
    const senses = sanitizeDictionarySenses(entry.meaning);
    if (senses.length === 0) continue;
    const meaning = senses.join('; ');
    const headword = entry.headword.trim();
    if (headword === '' || addedWordKey(headword) === typedKey) {
      parts.push(meaning);
    } else {
      parts.push(`${headword}: ${meaning}`);
    }
  }
  return parts.length === 0 ? null : parts.join(' / ');
}

export function formatDictionaryAutofill(
  typedWord: string,
  meanings: readonly DictionaryMeaning[],
): string | null {
  if (meanings.length === 0) return null;
  const typedKey = cleanedTypedKey(typedWord);
  let fallback: string | null = null;
  for (const entry of meanings) {
    const firstRawSense = entry.meaning
      .split(';')
      .map((segment) => segment.trim())
      .find((segment) => segment !== '');
    if (firstRawSense === undefined) continue;
    const cleaned = cleanDictionarySense(firstRawSense);
    if (cleaned === null) continue;
    if (addedWordKey(entry.headword.trim()) === typedKey) {
      return cleaned;
    }
    if (fallback === null) {
      fallback = cleaned;
    }
  }
  return fallback;
}

export async function lookupSingleWordMeaning(
  dictionary: WordDictionary | null | undefined,
  language: Language,
  word: string,
): Promise<string | null> {
  const dict = dictionaryForCourse(dictionary, language);
  if (dict === null) return null;
  const trimmed = word.trim();
  if (trimmed === '') return null;
  try {
    const meanings = await dict.lookup(trimmed);
    return formatDictionaryMeanings(trimmed, meanings);
  } catch {
    return null;
  }
}
