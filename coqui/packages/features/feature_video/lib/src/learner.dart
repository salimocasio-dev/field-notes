/// What the hub knows about the learner. Pure Dart: no Flutter.
library;

import 'package:coqui_contracts/coqui_contracts.dart';

/// The CEFR levels the registry uses, easiest first.
const cefrLevels = <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

/// The words the learner knows: a progress record with a right answer in
/// either skill (`bien > 0`). The transcript panel's word card uses the same
/// rule (`WordStatus.known`); a word only heard is learning, not known.
Set<String> knownWordsFrom(
  Iterable<WordRecord> words,
  String Function(String?) normalize,
) => {
  for (final r in words)
    if ((r.ear.bien > 0 || r.mouth.bien > 0) &&
        normalize(r.w).trim().isNotEmpty)
      normalize(r.w).trim(),
};

/// Every word with a progress record, known or learning. A word outside this
/// set is new (`WordStatus.unknown`), which is what the i+1 mark counts.
Set<String> seenWordsFrom(
  Iterable<WordRecord> words,
  String Function(String?) normalize,
) => {
  for (final r in words)
    if (normalize(r.w).trim().isNotEmpty) normalize(r.w).trim(),
};

/// The learner's CEFR level, or null when progress records none.
///
/// The level check writes `levelResult` as {t, log, historias}: a time, a log
/// and how many stories the learner already follows. No story or map place
/// carries a CEFR level, so a story count has no honest CEFR mapping. This
/// reads a level only when the result carries `cefr` or `level`; otherwise it
/// says null and the hub ranks by % known alone. It never assumes A1.
String? learnerCefrLevel(Map<String, dynamic>? levelResult) {
  for (final key in const ['cefr', 'level']) {
    final v = levelResult?[key];
    if (v is String && cefrLevels.contains(v.toUpperCase())) {
      return v.toUpperCase();
    }
  }
  return null;
}

/// 0 for the same level, 1 for the next one up or down, and so on. A level
/// this file does not know is far away.
int levelDistance(String a, String b) {
  final i = cefrLevels.indexOf(a.toUpperCase());
  final j = cefrLevels.indexOf(b.toUpperCase());
  if (i < 0 || j < 0) return cefrLevels.length;
  return (i - j).abs();
}
