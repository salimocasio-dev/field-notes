import 'package:coqui_contracts/coqui_contracts.dart';

/// Schedules cold listening checks for words supported by the kept result.
bool presumeListeningWords({
  required ProgressStore progress,
  required CourseCatalog course,
  required TownPack? townPack,
  required Rng rng,
  required CheckLevel listeningLevel,
}) {
  final languageCode = course.language.code;
  // The legacy ProgressStore.presume fallback uses a different schedule.
  if (!listeningLevel.isStage ||
      progress is! TownProgressStore ||
      progress.language.code != languageCode) {
    return false;
  }

  final keys = <String>{};
  final levelledKeys = <String>{};
  if (townPack != null && townPack.language.code == languageCode) {
    for (final item in townPack.items.values) {
      final key = item.progressKey;
      final level = CheckLevel.tryParseStage(item.level.name);
      if (key.isEmpty || level == null) continue;
      levelledKeys.add(key);
      if (level.index <= listeningLevel.index) keys.add(key);
    }
  }

  final repaso = course is RepasoCatalog
      ? (course as RepasoCatalog).repaso
      : null;
  for (final word in [
    if (repaso != null) ...repaso.words.map((item) => item.word),
    ...course.pairs.map((pair) => pair.word),
    ...course.levelItems.map((item) => item.word),
  ]) {
    final key = wordProgressKey(word);
    if (key.isNotEmpty && !levelledKeys.contains(key)) keys.add(key);
  }
  if (keys.isEmpty) return false;

  for (final record in progress.words) {
    final key = wordProgressKey(record.w);
    // Leave legacy spellings in place and avoid creating a parallel record.
    if (record.w != key || !record.ear.isUntouched) keys.remove(key);
  }
  keys.removeWhere(progress.needsSessionRecheck);
  if (keys.isEmpty) return false;

  progress.presumeSpread(
    keys.toList(),
    const [],
    const [],
    rng: rng,
    minDays: 14,
    maxDays: 60,
  );
  return true;
}
