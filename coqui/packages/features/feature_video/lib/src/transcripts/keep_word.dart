/// Keeping a tapped transcript word for Repaso. Pure Dart: no Flutter.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';

/// Where a tapped word stands with Repaso.
enum KeepState { notKept, inRepaso, inRepasoToday }

/// Adds a tapped word to Repaso with the one line it was tapped in. It writes
/// the added word and nothing else: no minutes, no points, no streak.
class WordKeeper {
  WordKeeper({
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
  KeepState stateOf(String word) {
    // Made fresh each time: it reads progress once, then holds that moment.
    final serving = repasoServing(_course, _progress);
    if (!_progress.isAddedWord(word) && !_reviews(serving, word)) {
      return KeepState.notKept;
    }
    final now = _nowMs();
    final today = serving != null
        ? serving.isDueToday(word, atMs: now)
        : _progress
              .due(Skill.ear, at: now)
              .any((w) => addedWordKey(w) == addedWordKey(word));
    return today ? KeepState.inRepasoToday : KeepState.inRepaso;
  }

  bool _reviews(RepasoServing? serving, String word) {
    final courseWord = serving?.courseWord(word);
    if (serving == null || courseWord == null) return false;
    final record = _progress.word(courseWord.word);
    return record != null && record.ear.etapa > 0 && serving.canServe(word);
  }

  /// Adds the word of [info] with [line]. Does nothing when this store cannot
  /// hold added words, or when the word is already in Repaso.
  void keep(
    WordInfo info, {
    required String line,
    required bool opensSentence,
  }) {
    if (!canKeep || stateOf(info.word) != KeepState.notKept) return;
    final courseWord = repasoServing(_course, _progress)?.courseWord(info.word);
    _progress.addAddedWord(
      AddedWord(
        word:
            courseWord?.word ??
            (opensSentence ? _withoutSentenceCapital(info.word) : info.word),
        meaning: courseWord?.meaning ?? info.meaning,
        sentence: line,
        source: AddedWordSource.video,
        addedAt: _nowMs(),
      ),
    );
  }

  /// [word] with its first letter in lower case, when that is its only capital:
  /// such a capital belongs to the sentence it opens, not to the word.
  static String _withoutSentenceCapital(String word) {
    final rest = word.substring(1);
    if (rest != rest.toLowerCase()) return word;
    return '${word.substring(0, 1).toLowerCase()}$rest';
  }

  /// A sentence ending, with any closing quotes or brackets after it.
  static final _sentenceEnd = RegExp(
    r'''[.!?…][\p{Pe}\p{Pf}"']*$''',
    unicode: true,
  );

  /// Whether the chunk at [index] of a line's [written] chunks opens a sentence.
  static bool opensSentence(List<String> written, int index) {
    if (index == 0) return true;
    final chunk = written[index];
    if (chunk.startsWith('¿') || chunk.startsWith('¡')) return true;
    final before = written[index - 1];
    return WordLookup.trimEdges(before).isEmpty ||
        _sentenceEnd.hasMatch(before);
  }
}
