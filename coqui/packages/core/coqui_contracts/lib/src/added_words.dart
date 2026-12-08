/// Learner-added words (`addedWords`) that Repaso can schedule and serve,
/// plus the optional [AddedWordsProgressStore] capability interface.
///
/// Kept pure Dart with no Flutter dependency. [ProgressStore.added] (`db.extra`)
/// stays untouched for daily goals and legacy saves.
library;

import 'package:coqui_contracts/src/progress.dart';
import 'package:coqui_contracts/src/word_progress_key.dart';

/// Where a learner-added word originated.
enum AddedWordSource {
  /// Typed by the learner in the Words tab's add sheet.
  typed,

  /// Kept from a video transcript ("Keep this word").
  video,

  /// Kept from a text or book.
  text,

  /// Migrated from a legacy `db.extra` entry that matched a course word.
  migrated,
}

final RegExp _whitespaceRuns = RegExp(r'\s+');

String _collapseWhitespace(String value) =>
    value.trim().replaceAll(_whitespaceRuns, ' ');

String _requireNonEmptyWord(String word) {
  final normalized = _collapseWhitespace(word);
  if (normalized.isEmpty) {
    throw ArgumentError.value(word, 'word', 'Must not be empty.');
  }
  return normalized;
}

String? _normalizeOptionalText(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Canonical deduplication and lookup key for an added word.
///
/// Trims outer whitespace, collapses internal whitespace runs to a single space,
/// and folds to lowercase while preserving accents (so `'papa'` != `'papá'`,
/// while `'Zapato'`, `'zapato'`, and `'  ZAPATO  '` share the same key).
///
/// The same rule as [wordProgressKey], which it calls, so the two never drift
/// apart.
String addedWordKey(String word) => wordProgressKey(word);

/// Returns an unmodifiable list keeping only the first entry for each
/// `addedWordKey(w.word)`.
List<AddedWord> deduplicateAddedWords(Iterable<AddedWord> words) {
  final seen = <String>{};
  final result = <AddedWord>[];
  for (final entry in words) {
    if (seen.add(addedWordKey(entry.word))) {
      result.add(entry);
    }
  }
  return List.unmodifiable(result);
}

/// A word added by the learner (typed, saved from video/text, or migrated).
class AddedWord {
  /// Creates an immutable [AddedWord].
  ///
  /// Trims [word] and collapses internal whitespace runs, throwing
  /// [ArgumentError] if empty after trimming. Trims [meaning], [sentence], and
  /// [sourceTitle] and normalizes empty/whitespace values to `null`. Throws
  /// [RangeError] if [addedAt] is negative.
  AddedWord({
    required String word,
    String? meaning,
    String? sentence,
    this.source = AddedWordSource.typed,
    String? sourceTitle,
    required this.addedAt,
  }) : word = _requireNonEmptyWord(word),
       meaning = _normalizeOptionalText(meaning),
       sentence = _normalizeOptionalText(sentence),
       sourceTitle = _normalizeOptionalText(sourceTitle) {
    if (addedAt < 0) {
      throw RangeError.value(addedAt, 'addedAt', 'Must be non-negative.');
    }
  }

  /// Parses an [AddedWord] from JSON, validating all fields and throwing
  /// [FormatException] on invalid values.
  factory AddedWord.fromJson(Map<String, dynamic> j) {
    final rawWord = j['word'];
    if (rawWord is! String || _collapseWhitespace(rawWord).isEmpty) {
      throw FormatException(
        'AddedWord.word must be a non-empty String.',
        rawWord,
      );
    }

    final rawMeaning = j['meaning'];
    if (rawMeaning != null && rawMeaning is! String) {
      throw FormatException(
        'AddedWord.meaning must be a String or null.',
        rawMeaning,
      );
    }

    final rawSentence = j['sentence'];
    if (rawSentence != null && rawSentence is! String) {
      throw FormatException(
        'AddedWord.sentence must be a String or null.',
        rawSentence,
      );
    }

    final rawSourceTitle = j['sourceTitle'];
    if (rawSourceTitle != null && rawSourceTitle is! String) {
      throw FormatException(
        'AddedWord.sourceTitle must be a String or null.',
        rawSourceTitle,
      );
    }

    final rawSource = j['source'];
    final AddedWordSource source;
    if (rawSource == null) {
      source = AddedWordSource.typed;
    } else if (rawSource is String) {
      source = AddedWordSource.values.firstWhere(
        (value) => value.name == rawSource,
        orElse: () => throw FormatException(
          'Unknown AddedWord.source: $rawSource',
          rawSource,
        ),
      );
    } else {
      throw FormatException(
        'AddedWord.source must be a String or null.',
        rawSource,
      );
    }

    final rawAddedAt = j['addedAt'];
    if (rawAddedAt is! num ||
        !rawAddedAt.isFinite ||
        rawAddedAt != rawAddedAt.truncateToDouble() ||
        rawAddedAt < 0) {
      throw FormatException(
        'AddedWord.addedAt must be a finite non-negative whole number.',
        rawAddedAt,
      );
    }

    return AddedWord(
      word: rawWord,
      meaning: rawMeaning,
      sentence: rawSentence,
      source: source,
      sourceTitle: rawSourceTitle,
      addedAt: rawAddedAt.toInt(),
    );
  }

  /// Display text of the word, trimmed with internal whitespace collapsed.
  final String word;

  /// Optional English meaning, trimmed and `null` when empty.
  final String? meaning;

  /// Optional context sentence, trimmed and `null` when empty.
  final String? sentence;

  /// How the learner added this word.
  final AddedWordSource source;

  /// Optional title of the source video or text, trimmed and `null` when empty.
  final String? sourceTitle;

  /// Timestamp when the word was added, in milliseconds since epoch (`>= 0`).
  final int addedAt;

  /// Canonical deduplication key (`addedWordKey(word)`).
  String get key => addedWordKey(word);

  /// Whether a non-empty [meaning] is present.
  bool get hasMeaning => meaning != null;

  /// Whether a non-empty [sentence] is present.
  bool get hasSentence => sentence != null;

  /// Returns an updated copy of this [AddedWord].
  ///
  /// Setting `clearMeaning: true` sets [meaning] to `null` (taking precedence
  /// over [meaning]). Passing an empty or whitespace-only [meaning] also
  /// normalizes to `null`, while passing `meaning: null` with
  /// `clearMeaning: false` keeps `this.meaning`. The same rules apply to
  /// [sentence] / [clearSentence] and [sourceTitle] / [clearSourceTitle].
  AddedWord copyWith({
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
    AddedWordSource? source,
    String? sourceTitle,
    bool clearSourceTitle = false,
    int? addedAt,
  }) => AddedWord(
    word: word,
    meaning: clearMeaning ? null : (meaning ?? this.meaning),
    sentence: clearSentence ? null : (sentence ?? this.sentence),
    source: source ?? this.source,
    sourceTitle: clearSourceTitle ? null : (sourceTitle ?? this.sourceTitle),
    addedAt: addedAt ?? this.addedAt,
  );

  /// Serializes this [AddedWord] to JSON, omitting null optional fields.
  Map<String, dynamic> toJson() => {
    'word': word,
    'meaning': ?meaning,
    'sentence': ?sentence,
    'source': source.name,
    'sourceTitle': ?sourceTitle,
    'addedAt': addedAt,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AddedWord &&
          other.word == word &&
          other.meaning == meaning &&
          other.sentence == sentence &&
          other.source == source &&
          other.sourceTitle == sourceTitle &&
          other.addedAt == addedAt;

  @override
  int get hashCode => Object.hash(
    AddedWord,
    word,
    meaning,
    sentence,
    source,
    sourceTitle,
    addedAt,
  );

  @override
  String toString() =>
      'AddedWord(word: $word, source: ${source.name}, addedAt: $addedAt'
      '${meaning != null ? ', meaning: $meaning' : ''}'
      '${sentence != null ? ', sentence: $sentence' : ''}'
      '${sourceTitle != null ? ', sourceTitle: $sourceTitle' : ''})';
}

/// Optional interface for a [ProgressStore] that stores learner-added words
/// (`addedWords`) for Repaso and the Words tab.
///
/// Kept separate from [ProgressStore] (following [LevelProgressStore] and
/// `CheckProgressStore`); [ProgressStore.added] (`db.extra`) stays untouched for
/// goals and old saves.
///
/// Implementations must:
/// - Deduplicate entries by [addedWordKey]: adding a word twice or differing
///   only in capitalization/outer-or-extra spacing never creates a second entry
///   and returns the existing entry unchanged.
/// - Schedule newly added words due today on [Skill.ear], while preserving
///   existing progress records for words that are already tracked.
/// - Take a removed word out of Repaso so it is no longer served or counted as
///   due.
abstract interface class AddedWordsProgressStore {
  /// All learner-added words in the store, deduplicated by [addedWordKey].
  List<AddedWord> get addedWords;

  /// Looks up an added word by [addedWordKey], returning `null` if absent.
  AddedWord? addedWord(String word);

  /// Adds [entry] if no entry with the same [addedWordKey] exists, scheduling it
  /// due today on [Skill.ear] (preserving existing progress if already tracked).
  /// If an entry with the same [addedWordKey] already exists, returns that
  /// existing entry unchanged without creating a duplicate.
  AddedWord addAddedWord(AddedWord entry);

  /// Updates the [meaning] and/or [sentence] of the entry matching
  /// `addedWordKey(word)`, returning the updated entry or `null` if absent.
  AddedWord? editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  });

  /// Removes the entry matching `addedWordKey(word)` and takes it out of
  /// Repaso, returning `true` if an entry was removed.
  bool removeAddedWord(String word);
}

/// Learner-added word helpers on [ProgressStore], delegating to
/// [AddedWordsProgressStore] when implemented.
extension AddedWordsProgress on ProgressStore {
  /// Whether this store implements [AddedWordsProgressStore].
  bool get supportsAddedWords => this is AddedWordsProgressStore;

  /// Learner-added words when [AddedWordsProgressStore] is implemented, or
  /// `const []` otherwise.
  List<AddedWord> get addedWords {
    final p = this;
    return p is AddedWordsProgressStore
        ? (p as AddedWordsProgressStore).addedWords
        : const [];
  }

  /// Looks up an added word by [addedWordKey], returning `null` when absent or
  /// when [AddedWordsProgressStore] is not implemented.
  AddedWord? addedWord(String word) {
    final p = this;
    return p is AddedWordsProgressStore
        ? (p as AddedWordsProgressStore).addedWord(word)
        : null;
  }

  /// Whether [word] (matched by [addedWordKey]) is currently in [addedWords].
  bool isAddedWord(String word) => addedWord(word) != null;

  /// Delegates to [AddedWordsProgressStore.addAddedWord], throwing
  /// [UnsupportedError] when this store does not implement
  /// [AddedWordsProgressStore].
  AddedWord addAddedWord(AddedWord entry) {
    final p = this;
    if (p is AddedWordsProgressStore) {
      return (p as AddedWordsProgressStore).addAddedWord(entry);
    }
    throw UnsupportedError(
      '$runtimeType does not implement AddedWordsProgressStore',
    );
  }

  /// Delegates to [AddedWordsProgressStore.editAddedWord], throwing
  /// [UnsupportedError] when this store does not implement
  /// [AddedWordsProgressStore].
  AddedWord? editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final p = this;
    if (p is AddedWordsProgressStore) {
      return (p as AddedWordsProgressStore).editAddedWord(
        word,
        meaning: meaning,
        clearMeaning: clearMeaning,
        sentence: sentence,
        clearSentence: clearSentence,
      );
    }
    throw UnsupportedError(
      '$runtimeType does not implement AddedWordsProgressStore',
    );
  }

  /// Delegates to [AddedWordsProgressStore.removeAddedWord], throwing
  /// [UnsupportedError] when this store does not implement
  /// [AddedWordsProgressStore].
  bool removeAddedWord(String word) {
    final p = this;
    if (p is AddedWordsProgressStore) {
      return (p as AddedWordsProgressStore).removeAddedWord(word);
    }
    throw UnsupportedError(
      '$runtimeType does not implement AddedWordsProgressStore',
    );
  }
}
