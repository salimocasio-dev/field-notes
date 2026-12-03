/// Keeping a tapped reader word for Repaso. Pure Dart: no Flutter.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_library/src/reading.dart';

/// Where a tapped reader word stands with Repaso.
enum ReaderKeepState { notKept, inRepaso, inRepasoToday }

final RegExp _sentenceBoundaryRe = RegExp(
  r'''([.!?؟…][\p{Pe}\p{Pf}"'»”’]*)\s+''',
  unicode: true,
);

final RegExp _sentenceOpeningPrefixRe = RegExp(
  r'''^[\s¿¡\p{Ps}\p{Pi}"'«“‘(]*$''',
  unicode: true,
);

/// Extracts ONLY the single sentence containing [charOffset] inside [paragraph],
/// plus whether that word opens the sentence.
({String sentence, bool opensSentence}) extractReaderSentence(
  ReaderParagraph paragraph,
  int charOffset,
) {
  final ranges = paragraph.sentenceRanges;
  if (ranges.isEmpty) {
    return (sentence: '', opensSentence: true);
  }

  var chosen = ranges.first;
  var matched = false;
  for (final r in ranges) {
    if (charOffset >= r.start && charOffset < r.end) {
      chosen = r;
      matched = true;
      break;
    }
  }
  if (!matched) {
    var bestDistance = 1 << 30;
    for (final r in ranges) {
      final distance = charOffset < r.start
          ? r.start - charOffset
          : (charOffset > r.end ? charOffset - r.end : 0);
      if (distance < bestDistance) {
        bestDistance = distance;
        chosen = r;
      }
    }
  }

  final rawText = chosen.sentence.text;
  if (rawText.trim().isEmpty) {
    return (sentence: '', opensSentence: true);
  }

  final localOffset = (charOffset - chosen.start).clamp(0, rawText.length);
  final spans = <({int start, int end, int nextStart})>[];
  var cursor = 0;
  for (final match in _sentenceBoundaryRe.allMatches(rawText)) {
    final end = match.start + match.group(1)!.length;
    spans.add((start: cursor, end: end, nextStart: match.end));
    cursor = match.end;
  }
  spans.add((start: cursor, end: rawText.length, nextStart: rawText.length));

  var target = spans.last;
  for (final span in spans) {
    if (localOffset >= span.start && localOffset < span.nextStart) {
      target = span;
      break;
    }
  }

  final slice = rawText.substring(target.start, target.end);
  final trimmed = slice.trim();
  final leadingTrim = slice.indexOf(trimmed);
  final contentStart = leadingTrim >= 0
      ? target.start + leadingTrim
      : target.start;
  final prefixEnd = localOffset.clamp(contentStart, target.end);
  final before = rawText.substring(contentStart, prefixEnd);

  return (
    sentence: trimmed,
    opensSentence: _sentenceOpeningPrefixRe.hasMatch(before),
  );
}

/// Adds a tapped reader word to Repaso with its single sentence. Writes the
/// added word and nothing else: no minutes, no points, no streak.
class ReaderWordKeeper {
  ReaderWordKeeper({
    required this._progress,
    required this._course,
    required this._nowMs,
  });

  final ProgressStore _progress;
  final CourseCatalog _course;
  final int Function() _nowMs;

  /// Whether this progress store can hold words the learner adds.
  bool get canKeep => _progress.supportsAddedWords;

  /// A word is in Repaso when the learner added it, or when it is a course word
  /// already met that Repaso can serve.
  ReaderKeepState stateOf(String word) {
    final serving = repasoServing(_course, _progress);
    if (!_progress.isAddedWord(word) && !_reviews(serving, word)) {
      return ReaderKeepState.notKept;
    }
    final now = _nowMs();
    final today = serving != null
        ? serving.isDueToday(word, atMs: now)
        : _progress
              .due(Skill.ear, at: now)
              .any((w) => addedWordKey(w) == addedWordKey(word));
    return today ? ReaderKeepState.inRepasoToday : ReaderKeepState.inRepaso;
  }

  bool _reviews(RepasoServing? serving, String word) {
    final courseWord = serving?.courseWord(word);
    if (serving == null || courseWord == null) return false;
    final record = _progress.word(courseWord.word);
    return record != null && record.ear.etapa > 0 && serving.canServe(word);
  }

  /// Whether the learner has to type a meaning before [word] can be kept:
  /// neither the course word nor [meaning] has one.
  bool needsMeaning(String word, {String? meaning}) =>
      _knownMeaning(meaning, _courseWord(word)) == null;

  /// Adds [word] with [sentence] and says whether it did. Nothing is added
  /// without a non-empty meaning, for a blank word, when this store cannot hold
  /// added words, or when the word is already in Repaso.
  bool keep({
    required String word,
    String? meaning,
    required String? sentence,
    required bool opensSentence,
    String? sourceTitle,
    String? typedMeaning,
  }) {
    if (word.trim().isEmpty ||
        !canKeep ||
        stateOf(word) != ReaderKeepState.notKept) {
      return false;
    }
    final courseWord = _courseWord(word);
    final resolvedMeaning =
        _knownMeaning(meaning, courseWord) ?? _filled(typedMeaning);
    if (resolvedMeaning == null) return false;
    _progress.addAddedWord(
      AddedWord(
        word:
            courseWord?.word ??
            (opensSentence ? _withoutSentenceCapital(word) : word),
        meaning: resolvedMeaning,
        sentence: sentence,
        source: AddedWordSource.text,
        sourceTitle: sourceTitle,
        addedAt: _nowMs(),
      ),
    );
    return true;
  }

  RepasoWord? _courseWord(String word) =>
      repasoServing(_course, _progress)?.courseWord(word);

  String? _knownMeaning(String? meaning, RepasoWord? courseWord) =>
      _filled(courseWord?.meaning) ?? _filled(meaning);

  static String? _filled(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _withoutSentenceCapital(String word) {
    if (word.isEmpty) return word;
    final firstEnd =
        word.codeUnitAt(0) >= 0xD800 &&
            word.codeUnitAt(0) <= 0xDBFF &&
            word.length > 1
        ? 2
        : 1;
    final rest = word.substring(firstEnd);
    if (rest != rest.toLowerCase()) return word;
    return '${word.substring(0, firstEnd).toLowerCase()}$rest';
  }
}
