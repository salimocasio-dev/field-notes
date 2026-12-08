/// The one saved name of a word in the progress store, and the optional
/// [WordKeyMergeStore] that moves a record saved under another name onto it.
///
/// Pure Dart. Design: docs/proyecto/40-word-names-and-backup.md, part 1.
library;

import 'package:coqui_contracts/src/progress.dart';

final RegExp _whitespaceRuns = RegExp(r'\s+');

/// The saved name of [word] in the progress store.
///
/// Trims outer whitespace, collapses inner whitespace runs to one space, and
/// lowercases. Accents and punctuation stay as written, so `'papa'` and
/// `'papá'` are two words, `'Cama'`, `'cama'` and `'  CAMA  '` share one name,
/// and `'¿Cómo  estás?'` becomes `'¿cómo estás?'`.
///
/// `addedWordKey` is this same function, so the two rules can never drift
/// apart. A Town item's saved name is `TownItem.progressKey` (its lemma through
/// this rule), never its item id.
String wordProgressKey(String word) =>
    word.trim().replaceAll(_whitespaceRuns, ' ').toLowerCase();

/// Optional interface for a [ProgressStore] that can move the record saved
/// under one name onto another: an old Town record saved under an item id
/// (`item_bed`) onto the word itself (`cama`).
///
/// Kept separate from [ProgressStore] (same pattern as
/// [FlushableProgressStore]): adding a member to [ProgressStore] would break
/// every store implemented in other packages. Read it through
/// [WordKeyMerge.mergeWordKey].
abstract interface class WordKeyMergeStore {
  /// Moves the record saved under [from] onto [into] and returns true, or
  /// returns false and changes nothing.
  ///
  /// Returns false when there is no record under [from], or when [from] equals
  /// [into]. Both names are used exactly as given: the caller passes a saved
  /// name as [into] (`item.progressKey`).
  ///
  /// When there is no record under [into], the record under [from] is saved
  /// under [into] unchanged, except that its `w` is set to [into].
  ///
  /// When both records exist they are merged:
  /// - Each skill on its own (ear, mouth, read). The whole skill record is
  ///   taken from whichever side has the higher `etapa` (stage), then the
  ///   higher `bien`, then the later `ultima`; when all three are equal the
  ///   [into] side's skill record is kept. Numbers are never added together:
  ///   the schedule fields only make sense as a set.
  /// - `primera` (first seen) is the earlier of the two non-zero values, or 0
  ///   when both are 0.
  /// - `oida` (times heard) is the sum of both.
  /// - `met` is set if either side has it.
  /// - The recheck flag stays only if every side that is met still needs it:
  ///   a recheck one side already passed is not asked again.
  /// - The result is saved under [into], with `w` set to [into].
  ///
  /// The record under [from] is deleted in the same save, so storage never
  /// holds both records, or neither. Folding two ids into one word is two
  /// calls; each folds one more record into [into] by the same rules.
  bool mergeWordKey(String from, String into);
}

/// Word-name merge helpers on [ProgressStore], delegating to
/// [WordKeyMergeStore] when implemented.
extension WordKeyMerge on ProgressStore {
  /// Whether this store implements [WordKeyMergeStore].
  bool get supportsWordKeyMerge => this is WordKeyMergeStore;

  /// Delegates to [WordKeyMergeStore.mergeWordKey].
  ///
  /// Throws [UnsupportedError] when this store does not implement
  /// [WordKeyMergeStore]: a merge deletes a record, so it never reports quiet
  /// success. Check [supportsWordKeyMerge] first.
  bool mergeWordKey(String from, String into) {
    final p = this;
    if (p is WordKeyMergeStore) {
      return (p as WordKeyMergeStore).mergeWordKey(from, into);
    }
    throw UnsupportedError('$runtimeType does not implement WordKeyMergeStore');
  }
}
