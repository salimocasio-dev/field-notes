/// What the add sheet finds for a typed word: the learner's own words first,
/// then the course's, then nothing. Pure: it reads the services and draws
/// nothing.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/text_rules.dart';
import 'package:feature_words/src/word_parts.dart' show wordPicturePathOf;
import 'package:feature_words/src/words_view.dart';

/// The answer of [lookUpWord].
sealed class WordLookup {
  const WordLookup();
}

/// Nothing in the text is a word: blank, or bare punctuation.
final class LookupEmpty extends WordLookup {
  const LookupEmpty();
}

/// The word is already one of the learner's words.
final class LookupAlready extends WordLookup {
  const LookupAlready({
    required this.word,
    required this.meaning,
    required this.back,
    required this.record,
    required this.picturePath,
    required this.soloClip,
    required this.suggested,
  });

  /// The record's own spelling (else the added word's).
  final String word;
  final String? meaning;

  /// When it comes back, as the word sheet words it; '' when there is nothing
  /// to say.
  final String back;

  /// The learner's record for the word, or null when there is none.
  final WordRecord? record;
  final String? picturePath;
  final String? soloClip;

  /// Found by a looser match than the exact text.
  final bool suggested;
}

/// The course has the word and the learner does not.
final class LookupKnown extends WordLookup {
  const LookupKnown({
    required this.word,
    required this.meaning,
    required this.picturePath,
    required this.soloClip,
    required this.suggested,
  });

  /// The course's own spelling: this is what gets added.
  final String word;
  final String? meaning;
  final String? picturePath;
  final String? soloClip;
  final bool suggested;
}

/// Neither the learner nor the course has the word.
final class LookupUnknown extends WordLookup {
  const LookupUnknown({required this.word});

  /// The typed text, trimmed, inner spaces collapsed.
  final String word;
}

/// The course's own recording of the word alone, when there is one the player
/// can find: the word's `solo` non-empty and a clip of that id.
String? soloClipOf(CourseCatalog course, String? soloId) {
  final solo = soloId?.trim();
  if (solo == null || solo.isEmpty || course.clip(solo) == null) return null;
  return solo;
}

final RegExp _spaces = RegExp(r'\s+');

String _collapse(String s) => s.trim().replaceAll(_spaces, ' ');

/// Whether the store would leave a record's Ear alone when the word is added
/// (the rule of its `_scheduleAddedWordRecord`): any Ear progress, or a word
/// he has heard. A record with only Mouth progress has none, so adding the
/// word schedules its Ear.
bool hasEarProgress(WordRecord r) =>
    r.ear.etapa > 0 ||
    r.ear.due != 0 ||
    r.ear.n > 0 ||
    (r.ear.presunta != null && r.ear.presunta != 0) ||
    r.oida > 0;

/// Looks [typed] up. Candidates in order, the first hit stops the search:
///
/// 1. The exact word (`addedWordKey`) among the learner's added words, his
///    records and the course's words.
/// 2. Unless [asTyped]: the same word without accents and punctuation
///    (`pajaro` finds `pájaro`). Suggested.
/// 3. Unless [asTyped]: two or more words, the first of at most three letters,
///    and the rest found by 1 or 2 (a short word in front: `la casa` finds
///    `casa`). Suggested. No list of such words is kept.
WordLookup lookUpWord(Services s, String typed, {bool asTyped = false}) {
  final lang = s.course.language;
  if (wordTokens(typed, language: lang).isEmpty) return const LookupEmpty();
  final typedWord = _collapse(typed);
  final finder = _Finder(s);

  final exact = finder.exact(typedWord);
  if (exact.found) {
    return exact.result ?? LookupUnknown(word: typedWord);
  }
  if (asTyped) return LookupUnknown(word: typedWord);

  final loose = finder.normalized(typedWord);
  if (loose != null) return loose;

  final tokens = wordTokens(typedWord, language: lang);
  if (tokens.length >= 2 && tokens.first.runes.length <= 3) {
    final parts = lang.tokens(typedWord);
    if (parts.length >= 2) {
      final rest = typedWord.substring(parts[1].start).trim();
      if (rest.isNotEmpty) {
        final e = finder.exact(rest);
        if (e.found && e.result != null) return _suggest(e.result!);
        final n = finder.normalized(rest);
        if (n != null) return n;
      }
    }
  }
  return LookupUnknown(word: typedWord);
}

WordLookup _suggest(WordLookup r) => switch (r) {
  LookupAlready() => LookupAlready(
    word: r.word,
    meaning: r.meaning,
    back: r.back,
    record: r.record,
    picturePath: r.picturePath,
    soloClip: r.soloClip,
    suggested: true,
  ),
  LookupKnown() => LookupKnown(
    word: r.word,
    meaning: r.meaning,
    picturePath: r.picturePath,
    soloClip: r.soloClip,
    suggested: true,
  ),
  _ => r,
};

typedef _Hit = ({bool found, WordLookup? result});

class _Finder {
  _Finder(this.s)
    : lang = s.course.language,
      view = ServingView(s.course, s.progress),
      added = s.progress.addedWords,
      records = s.progress.words.toList(growable: false);

  final Services s;
  final Language lang;
  final ServingView view;
  final List<AddedWord> added;
  final List<WordRecord> records;

  /// The course's words, in the course's order.
  late final List<String> courseWords = view.serving != null
      ? [for (final w in view.serving!.data.words) w.word]
      : [for (final p in s.course.pairs) p.word];

  /// Every candidate spelling, the learner's first.
  Iterable<String> get candidates sync* {
    for (final a in added) {
      yield a.word;
    }
    for (final r in records) {
      yield r.w;
    }
    yield* courseWords;
  }

  _Hit exact(String text) {
    final key = addedWordKey(text);
    for (final c in candidates) {
      if (addedWordKey(c) == key) {
        return (found: true, result: _classify(c, suggested: false));
      }
    }
    return (found: false, result: null);
  }

  WordLookup? normalized(String text) {
    final n = lang.normalize(text).trim();
    if (n.isEmpty) return null;
    for (final c in candidates) {
      if (lang.normalize(c).trim() != n) continue;
      final r = _classify(c, suggested: true);
      if (r != null) return r;
    }
    return null;
  }

  /// Already, Known, or null for a word that is neither.
  WordLookup? _classify(String w, {required bool suggested}) {
    final key = addedWordKey(w);
    final addedWord = _byKey(added, key, (a) => a.word);
    final record = _byKey(records, key, (r) => r.w);
    final courseWord = view.serving?.courseWord(w);
    final courseSpelling =
        courseWord?.word ?? _byKey(s.course.pairs, key, (p) => p.word)?.word;
    final inCourse = courseSpelling != null;
    final already =
        addedWord != null || (record != null && hasEarProgress(record));
    final spelling = already ? (record?.w ?? addedWord!.word) : courseSpelling;
    if (!already && !inCourse) return null;
    final picturePath = wordPicturePathOf(s.course, spelling!);
    final course = view.serving?.courseWord(spelling);
    final courseMeaning = course?.meaning?.trim();
    final meaning = (courseMeaning != null && courseMeaning.isNotEmpty)
        ? courseMeaning
        : addedWord?.meaning;
    final soloClip = soloClipOf(s.course, course?.solo);
    if (already) {
      return LookupAlready(
        word: spelling,
        meaning: meaning,
        back: earReturnLine(
          record: record,
          serves: view.canServe(spelling),
          returnsInStory: view.returnsInStory(spelling),
          nowMs: s.clock.nowMs(),
        ),
        record: record,
        picturePath: picturePath,
        soloClip: soloClip,
        suggested: suggested,
      );
    }
    return LookupKnown(
      word: spelling,
      meaning: meaning,
      picturePath: picturePath,
      soloClip: soloClip,
      suggested: suggested,
    );
  }
}

T? _byKey<T>(Iterable<T> items, String key, String Function(T) wordOf) {
  for (final i in items) {
    if (addedWordKey(wordOf(i)) == key) return i;
  }
  return null;
}

/// The offline dictionary when it matches the active course's language, else
/// null (page 38, section 6).
WordDictionary? dictionaryForCourse(Services s) {
  final dict = s.dictionary;
  if (dict == null || dict.languageCode != s.course.language.code) return null;
  return dict;
}

final RegExp _edgeNonWord = RegExp(
  r'^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$',
  unicode: true,
);

/// Formats dictionary [meanings] for the "Add a word" meaning field (page 38,
/// section 6): joined by ` / `; a result whose headword matches [typedWord]
/// shows its meaning alone, and any other headword shows `headword: meaning`.
/// Returns null when there are no non-empty meanings.
String? formatDictionaryMeanings(
  String typedWord,
  List<DictionaryMeaning> meanings,
) {
  if (meanings.isEmpty) return null;
  final cleaned = typedWord.trim().replaceAll(_edgeNonWord, '');
  final typedKey = addedWordKey(cleaned.isEmpty ? typedWord : cleaned);
  final parts = <String>[];
  for (final m in meanings) {
    final meaning = m.meaning.trim();
    if (meaning.isEmpty) continue;
    final headword = m.headword.trim();
    if (headword.isEmpty || addedWordKey(headword) == typedKey) {
      parts.add(meaning);
    } else {
      parts.add('$headword: $meaning');
    }
  }
  return parts.isEmpty ? null : parts.join(' / ');
}
