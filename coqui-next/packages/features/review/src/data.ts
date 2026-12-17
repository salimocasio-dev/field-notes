import {
  addedWordKey,
  languageTokens,
  normalizeForLanguage,
  type CourseCatalog,
  type Language,
  type WordToken,
} from '@coqui/contracts';

type Fields = Readonly<Record<string, unknown>>;

/** Structural capability of the current ContentCatalog. Remove when contracts expose Repaso. */
interface CatalogWithReview extends CourseCatalog {
  readonly repaso: unknown;
  readonly wordPictureIndex?: unknown;
}

export interface ReviewLine {
  readonly clip: string;
  readonly story: string | null;
  readonly text: string;
}

export interface ReviewSentence extends ReviewLine {
  readonly tokens: readonly string[];
  readonly forbidden: readonly string[];
  readonly picture: string | null;
  readonly forHearing: boolean;
  readonly forBuilding: boolean;
}

export interface SayLine extends ReviewLine {
  readonly forms: readonly string[];
  readonly before: string;
  readonly picture: string | null;
}

export interface ReviewWord {
  readonly word: string;
  readonly place: string;
  readonly scoring: 'cual' | 'que_oyes' | 'none';
  readonly solo: string | null;
  readonly meaning: string | null;
  readonly apart: readonly string[];
  readonly meaningApart: readonly string[];
  readonly pairLines: readonly ReviewLine[];
  readonly sentences: readonly number[];
  readonly where: readonly { readonly sentence: number; readonly others: readonly string[] }[];
  readonly say: readonly SayLine[];
}

export interface ReviewData {
  readonly sentences: readonly ReviewSentence[];
  readonly words: readonly ReviewWord[];
}

export interface WordPicture {
  readonly yes: string;
  readonly no: string | null;
}

export function fields(value: unknown): Fields | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? Object.fromEntries(Object.entries(value))
    : null;
}

function record(value: unknown): Fields {
  const row = fields(value);
  if (row === null) throw new TypeError('Expected Repaso record');
  return row;
}

function list(value: unknown): readonly unknown[] {
  if (!Array.isArray(value)) throw new TypeError('Expected Repaso list');
  return value;
}

function string(value: unknown): string {
  if (typeof value !== 'string') throw new TypeError('Expected Repaso text');
  return value;
}

const optional = (value: unknown) => value == null ? null : string(value);
const strings = (value: unknown) => list(value ?? []).map(string);

function line(row: Fields): ReviewLine {
  const clip = string(row['clip']);
  if (!clip.trim()) throw new TypeError('Repaso clip is empty');
  return { clip, story: optional(row['cuento']), text: string(row['text']) };
}

/** Port of the v1 Flutter Repaso parser. Reject invalid references before a session starts. */
export function parseReviewData(value: unknown): ReviewData {
  const root = record(value);
  if (root['v'] !== 1) throw new TypeError('Unsupported Repaso version');
  const sentences = list(root['frases']).map((value): ReviewSentence => {
    const row = record(value);
    return {
      ...line(row),
      story: string(row['cuento']),
      tokens: strings(row['tokens']),
      forbidden: strings(row['prohibidas']),
      picture: optional(row['img']),
      forHearing: row['oyes'] === true,
      forBuilding: row['arma'] === true,
    };
  });
  function sentenceIndex(index: unknown): number {
    if (typeof index !== 'number' || !Number.isInteger(index) || index < 0 || index >= sentences.length) {
      throw new RangeError('Invalid Repaso sentence reference');
    }
    return index;
  }
  const words = list(root['palabras']).map((value): ReviewWord => {
    const row = record(value);
    const scoring = row['puntua'];
    return {
      word: string(row['w']),
      place: string(row['lugar']),
      scoring: scoring === 'cual' || scoring === 'que_oyes' ? scoring : 'none',
      solo: optional(row['solo'])?.trim() || null,
      meaning: optional(row['en'])?.trim() || null,
      apart: strings(row['no_juntas']),
      meaningApart: strings(row['no_juntas_en']),
      pairLines: list(row['cual'] ?? []).map((item) => line(record(item))),
      sentences: list(row['frases'] ?? []).map(sentenceIndex),
      where: list(row['donde'] ?? []).map((item) => {
        const location = record(item);
        return { sentence: sentenceIndex(location['frase']), others: strings(location['otras']) };
      }),
      say: list(row['dilo'] ?? []).map((item) => {
        const spoken = record(item);
        return {
          ...line(spoken),
          story: string(spoken['cuento']),
          forms: strings(spoken['formas']),
          before: string(spoken['antes']),
          picture: optional(spoken['img']),
        };
      }),
    };
  });
  return { sentences, words };
}

export function dedicatedPicture(path: unknown): string | null {
  if (typeof path !== 'string') return null;
  const name = path.trim();
  return /^word_assets\/(?:[\p{L}\p{M}\p{N}_-]+\/)*[\p{L}\p{M}\p{N}_.-]+$/u.test(name) && !name.includes('..')
    ? name
    : null;
}

export function parseWordPictures(value: unknown): ReadonlyMap<string, WordPicture> {
  const index = new Map<string, WordPicture>();
  const rows = fields(value)?.['palabras'];
  if (!Array.isArray(rows)) return index;
  for (const entry of rows) {
    const row = fields(entry);
    if (row === null || row['picturable'] === false || typeof row['w'] !== 'string') continue;
    const yes = dedicatedPicture(row['yes'] ?? row['img']);
    const no = dedicatedPicture(row['no']);
    if (yes !== null) index.set(row['w'], { yes, no: no !== yes ? no : null });
  }
  return index;
}

function supportsReview(catalog: CourseCatalog): catalog is CatalogWithReview {
  return 'repaso' in catalog;
}

export function reviewContent(catalog: CourseCatalog) {
  if (!supportsReview(catalog) || catalog.repaso == null) return null;
  try {
    return {
      data: parseReviewData(catalog.repaso),
      pictures: parseWordPictures(catalog.wordPictureIndex),
      pairs: catalog.pairs,
    };
  } catch {
    return null;
  }
}

export function folded(language: Language, text: string): readonly string[] {
  return normalizeForLanguage(language, text).trim().split(/\s+/u).filter(Boolean);
}

/** Prefer the written form before folding accents. Latin plural endings may match the last word. */
export function findWord(language: Language, text: string, word: string): readonly [number, number] | null {
  const haystack = languageTokens(language, text);
  const needle = languageTokens(language, word);
  const lower = (token: WordToken) => token.text.toLowerCase();
  const fold = (token: WordToken) => folded(language, token.text).join('');
  if (needle.length === 0) return null;
  for (const form of [lower, fold]) {
    const want = needle.map(form);
    for (let i = 0; i <= haystack.length - want.length; i++) {
      const slice = haystack.slice(i, i + want.length);
      if (slice.every((token, j) => {
        const value = form(token);
        const desired = want[j];
        return desired !== undefined && (value === desired || (language.script === 'Latn' && j === want.length - 1 &&
          (value === `${desired}s` || value === `${desired}es`)));
      })) {
        const first = slice[0];
        const last = slice.at(-1);
        if (first && last) return [first.start, last.end];
      }
    }
  }
  return null;
}

export function heardRight(language: Language, alternatives: readonly string[], forms: readonly string[]): boolean {
  const heard = alternatives.map((value) => ` ${folded(language, value).join(' ')} `);
  return forms.some((value) => {
    const form = folded(language, value).join(' ');
    return form !== '' && heard.some((transcript) => transcript.includes(` ${form} `));
  });
}

export function courseWordIndex(words: readonly ReviewWord[]): ReadonlyMap<string, ReviewWord> {
  const index = new Map<string, ReviewWord>();
  for (const word of words) {
    const key = addedWordKey(word.word);
    if (!index.has(key)) index.set(key, word);
  }
  return index;
}
