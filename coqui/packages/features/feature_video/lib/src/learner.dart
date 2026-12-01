/// What the hub knows about the learner. Pure Dart: no Flutter.
library;

import 'package:coqui_contracts/coqui_contracts.dart';

/// The CEFR levels the registry uses, easiest first.
const cefrLevels = <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

/// The words the learner knows: every word with a progress record, heard or
/// practised. A word Coquí has only played once still counts, because the
/// score asks "would you follow this?", not "would you pass a test?".
Set<String> knownWordsFrom(
  Iterable<WordRecord> words,
  String Function(String?) normalize,
) => {
  for (final r in words)
    if (normalize(r.w).trim().isNotEmpty) normalize(r.w).trim(),
};

/// The learner's CEFR level. Progress keeps no CEFR string (`levelResult` is
/// {t, log, historias}: a time, a log and a story count), so this reads one
/// only if a future result carries `cefr` or `level`, and otherwise says 'A1'.
String learnerCefrLevel(Map<String, dynamic>? levelResult) {
  for (final key in const ['cefr', 'level']) {
    final v = levelResult?[key];
    if (v is String && cefrLevels.contains(v.toUpperCase())) {
      return v.toUpperCase();
    }
  }
  return 'A1';
}

/// 0 for the same level, 1 for the next one up or down, and so on. A level
/// this file does not know is far away.
int levelDistance(String a, String b) {
  final i = cefrLevels.indexOf(a.toUpperCase());
  final j = cefrLevels.indexOf(b.toUpperCase());
  if (i < 0 || j < 0) return cefrLevels.length;
  return (i - j).abs();
}
