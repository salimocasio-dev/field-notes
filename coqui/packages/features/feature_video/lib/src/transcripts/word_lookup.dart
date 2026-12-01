/// What the learner knows of each word in a transcript. Pure Dart: no Flutter.
library;

import 'package:coqui_contracts/coqui_contracts.dart';

/// Where a word stands for the learner.
enum WordStatus {
  /// Has a progress record and has been answered right at least once.
  known,

  /// Has a progress record but has never been answered right (only heard).
  learning,

  /// No progress record.
  unknown,
}

/// One word as the card shows it.
class WordInfo {
  const WordInfo({required this.word, required this.status, this.meaning});

  /// The word as written in the transcript, punctuation trimmed.
  final String word;
  final WordStatus status;

  /// From the course's Repaso data; null when the course has none.
  final String? meaning;
}

/// Looks words up in progress and in the course.
///
/// [WordStatus.known] is exactly `knownWordsFrom` (either skill has an answer
/// right, `bien > 0`) and "unknown" is exactly "not in `seenWordsFrom`" (no
/// record at all), so the hub's % known and i+1 count and this panel agree.
/// A word with a record but no right answer is [WordStatus.learning].
class WordLookup {
  WordLookup({
    required String Function(String?) normalize,
    required Iterable<WordRecord> records,
    Map<String, String> meanings = const {},
  }) : _normalize = normalize,
       _meanings = {
         for (final e in meanings.entries)
           if (normalize(e.key).trim().isNotEmpty && e.value.trim().isNotEmpty)
             normalize(e.key).trim(): e.value.trim(),
       } {
    for (final r in records) {
      final k = normalize(r.w).trim();
      if (k.isEmpty) continue;
      final right = r.ear.bien > 0 || r.mouth.bien > 0;
      if (right || !_status.containsKey(k)) {
        _status[k] = right ? WordStatus.known : WordStatus.learning;
      }
    }
  }

  /// Reads progress and, when the course keeps Repaso data, its meanings.
  factory WordLookup.fromServices(
    ProgressStore progress,
    CourseCatalog course,
  ) {
    final c = course;
    final repaso = c is RepasoCatalog ? (c as RepasoCatalog).repaso : null;
    return WordLookup(
      normalize: course.language.normalize,
      records: progress.words,
      meanings: {
        for (final w in repaso?.words ?? const <RepasoWord>[])
          if (w.meaning != null) w.word: w.meaning!,
      },
    );
  }

  final String Function(String?) _normalize;
  final Map<String, String> _meanings;
  final _status = <String, WordStatus>{};

  static final _edges = RegExp(
    r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
    unicode: true,
  );

  /// [written] without the punctuation at its edges ("¿Qué" is "Qué",
  /// "amigos." is "amigos"). The card shows this form.
  static String trimEdges(String written) => written.replaceAll(_edges, '');

  /// The key a written word is looked up by; empty for pure punctuation.
  /// Edge punctuation is trimmed first, so a word's colour, its i+1 count and
  /// its card never depend on what the course language's rule does with it.
  String keyOf(String written) => _normalize(trimEdges(written)).trim();

  WordStatus statusOf(String written) =>
      _status[keyOf(written)] ?? WordStatus.unknown;

  WordInfo infoFor(String written) {
    final k = keyOf(written);
    return WordInfo(
      word: trimEdges(written),
      status: _status[k] ?? WordStatus.unknown,
      meaning: _meanings[k],
    );
  }

  /// The written words of [line] that can be tapped: whitespace chunks with
  /// at least one letter, in order. Same split as `TranscriptScorer`.
  List<String> wordsOf(String line) => [
    for (final chunk in line.split(RegExp(r'\s+')))
      if (keyOf(chunk).isNotEmpty) chunk,
  ];

  /// A cue is i+1 when exactly one of its words is unknown.
  bool isIPlusOne(String line) =>
      wordsOf(line).where((w) => statusOf(w) == WordStatus.unknown).length == 1;
}
