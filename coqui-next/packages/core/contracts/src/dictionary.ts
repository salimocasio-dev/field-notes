// dictionary.dart: DictionaryMeaning
export interface DictionaryMeaning {
  /** The word the meaning belongs to: the word itself, or its headword. */
  readonly headword: string;
  /** Short English meaning, at most 80 characters. */
  readonly meaning: string;
}

// dictionary.dart: WordDictionary
/** Word meanings kept on the device. Never uses a network; no promise rejects. */
export interface WordDictionary {
  readonly languageCode: string;
  /** Up to two meanings, more used first; empty when unknown. */
  lookup(word: string): Promise<readonly DictionaryMeaning[]>;
}
