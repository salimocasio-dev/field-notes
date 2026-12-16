import { normalizeForLanguage, SPANISH, type DictionaryMeaning, type WordDictionary } from '@coqui/contracts';
import type { ReadText } from './read-text';

export const SPANISH_DICTIONARY_PATH = 'coqui/app/assets/dictionary/es-en.tsv';
export const SPANISH_DICTIONARY_NOTICE_PATH = 'coqui/app/assets/dictionary/NOTICE.md';

const EMPTY: readonly DictionaryMeaning[] = Object.freeze([]);

function normalized(spelling: string): string {
  return normalizeForLanguage(SPANISH, spelling).trim();
}

// offline_dictionary.dart: _DictionaryIndex.parse
function parseIndex(text: string): (word: string) => readonly DictionaryMeaning[] {
  const headwords = new Map<string, DictionaryMeaning>();
  const forms = new Map<string, readonly DictionaryMeaning[]>();
  const firstSpelling = new Map<string, string>();

  for (const line of text.split(/\r\n|\r|\n/u)) {
    const fields = line.split('\t');
    const [kind, spelling, value] = fields;
    if (kind !== 'L' && kind !== 'F') continue;
    if (fields.length !== 3 || !spelling?.trim() || !value?.trim()) return () => EMPTY;
    if (kind === 'L') {
      if (forms.size > 0 || headwords.has(spelling) || Array.from(value).length > 80) return () => EMPTY;
      headwords.set(spelling, Object.freeze({ headword: spelling, meaning: value }));
    } else {
      const targets = value.split('|');
      if (targets.length > 2 || forms.has(spelling)) return () => EMPTY;
      const meanings: DictionaryMeaning[] = [];
      for (const target of targets) {
        const meaning = headwords.get(target);
        if (meaning === undefined) return () => EMPTY;
        meanings.push(meaning);
      }
      forms.set(spelling, meanings);
    }
    const key = normalized(spelling);
    if (key !== '' && !firstSpelling.has(key)) firstSpelling.set(key, spelling);
  }

  return (input) => {
    const word = input.trim().replace(/^[^\p{L}]+|[^\p{L}]+$/gu, '').toLowerCase();
    const spelling = headwords.has(word) || forms.has(word) ? word : firstSpelling.get(normalized(word));
    if (spelling === undefined) return EMPTY;
    const headword = headwords.get(spelling);
    const meanings = headword === undefined ? [] : [headword];
    meanings.push(...(forms.get(spelling) ?? EMPTY));
    return Object.freeze([...new Set(meanings)].slice(0, 2));
  };
}

export class OfflineDictionary implements WordDictionary {
  readonly languageCode = SPANISH.code;
  readonly #read: () => Promise<string>;
  #index: Promise<ReturnType<typeof parseIndex>> | undefined;

  private constructor(read: () => Promise<string>) {
    this.#read = read;
  }

  static load(read: ReadText, path = SPANISH_DICTIONARY_PATH): OfflineDictionary {
    return new OfflineDictionary(() => read(path));
  }

  static parse(text: string): OfflineDictionary {
    const dictionary = new OfflineDictionary(() => Promise.resolve(text));
    dictionary.#index = Promise.resolve(parseIndex(text));
    return dictionary;
  }

  async warm(): Promise<void> {
    await this.#initialize();
  }

  async lookup(word: string): Promise<readonly DictionaryMeaning[]> {
    return (await this.#initialize())(word);
  }

  #initialize(): Promise<ReturnType<typeof parseIndex>> {
    this.#index ??= Promise.resolve().then(this.#read).then(parseIndex).catch(() => () => EMPTY);
    return this.#index;
  }
}
