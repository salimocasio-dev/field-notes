import { hasMethods, UnsupportedCapabilityError } from './capability';
import { dartToLowerCase } from './dart-lowercase';
import type { ProgressStore } from './progress-store';
import { collapseWhitespace } from './text';

// word_progress_key.dart: wordProgressKey
/**
 * The saved name of a word: trimmed, inner whitespace runs collapsed, lower case.
 * Accents and punctuation stay as written. Lower case is the Dart VM's.
 */
export function wordProgressKey(word: string): string {
  return dartToLowerCase(collapseWhitespace(word));
}

// word_progress_key.dart: WordKeyMergeStore
export interface WordKeyMergeStore {
  /**
   * Moves the record saved under `from` onto `into` and returns true, or returns false
   * and changes nothing (no record under `from`, or `from` equals `into`). The merge
   * rules are in `mergeWordKeyRecords`.
   */
  mergeWordKey(from: string, into: string): boolean;
}

// word_progress_key.dart: WordKeyMerge.supportsWordKeyMerge
export function supportsWordKeyMerge(
  store: ProgressStore,
): store is ProgressStore & WordKeyMergeStore {
  return hasMethods(store, 'mergeWordKey');
}

// word_progress_key.dart: WordKeyMerge.mergeWordKey
/** Throws when unsupported: a merge deletes a record, so it never reports quiet success. */
export function mergeWordKey(store: ProgressStore, from: string, into: string): boolean {
  if (supportsWordKeyMerge(store)) return store.mergeWordKey(from, into);
  throw new UnsupportedCapabilityError('This store does not implement WordKeyMergeStore.');
}
