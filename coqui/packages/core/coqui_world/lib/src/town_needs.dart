import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_unlocks.dart';
import 'package:coqui_world/src/town_interactions.dart';

/// Evaluation of all five [NeedArea]s and per-building active need flags.
final class TownNeedReport {
  TownNeedReport({
    required Map<NeedArea, NeedSeverity> areaNeeds,
    required Map<String, Set<NeedArea>> buildingNeeds,
    required Map<NeedArea, int> metCoreCounts,
    required Map<NeedArea, int> dueCoreCounts,
  }) : areaNeeds = Map<NeedArea, NeedSeverity>.unmodifiable(areaNeeds),
       buildingNeeds = Map<String, Set<NeedArea>>.unmodifiable({
         for (final e in buildingNeeds.entries)
           e.key: Set<NeedArea>.unmodifiable(e.value),
       }),
       metCoreCounts = Map<NeedArea, int>.unmodifiable(metCoreCounts),
       dueCoreCounts = Map<NeedArea, int>.unmodifiable(dueCoreCounts);

  final Map<NeedArea, NeedSeverity> areaNeeds;
  final Map<String, Set<NeedArea>> buildingNeeds;
  final Map<NeedArea, int> metCoreCounts;
  final Map<NeedArea, int> dueCoreCounts;

  /// True when any of the five need areas is above [NeedSeverity.none].
  bool get hasAnyNeed =>
      areaNeeds.values.any((severity) => severity != NeedSeverity.none);
}

/// Evaluates qualitative need severities across all five [NeedArea]s at [atMs].
///
/// Enforces the unmet-word-zero-need invariant (0 met core words -> `none`)
/// and maps capped due-fraction shares (`due / met`) to [NeedSeverity].
TownNeedReport evaluateNeeds({
  required TownPack pack,
  required ProgressStore progress,
  required int atMs,
  required Set<String> unlockedBuildingIds,
  int receptiveFirstMinPasses = 2,
  Set<NeedArea> suppressedAreas = const {},
}) {
  final earDue = progress.due(Skill.ear, at: atMs).toSet();
  final mouthDue = progress.due(Skill.mouth, at: atMs).toSet();
  final readDue = progress is TownProgressStore
      ? progress.due(Skill.read, at: atMs).toSet()
      : const <String>{};

  final areaNeeds = <NeedArea, NeedSeverity>{};
  final metCoreCounts = <NeedArea, int>{
    for (final area in NeedArea.values) area: 0,
  };
  final dueCoreCounts = <NeedArea, int>{
    for (final area in NeedArea.values) area: 0,
  };

  for (final item in pack.items.values) {
    final area = item.area;
    if (!item.isCore || area == null) continue;
    if (suppressedAreas.contains(area)) continue;

    if (!isItemMet(progress, item)) continue;

    metCoreCounts[area] = metCoreCounts[area]! + 1;

    final key = cachedItemProgressKey(item);
    var isDue = earDue.contains(key) || readDue.contains(key);
    if (!isDue && mouthDue.contains(key)) {
      isDue = isItemEligibleForSpeaking(
        progress,
        item,
        receptiveFirstMinPasses: receptiveFirstMinPasses,
      );
    }

    if (isDue) {
      dueCoreCounts[area] = dueCoreCounts[area]! + 1;
    }
  }

  for (final area in NeedArea.values) {
    final metCount = metCoreCounts[area]!;
    final dueCount = dueCoreCounts[area]!;
    if (metCount == 0 || dueCount == 0) {
      areaNeeds[area] = NeedSeverity.none;
    } else {
      final share = (dueCount / metCount).clamp(0.0, 1.0);
      if (share < 0.25) {
        areaNeeds[area] = NeedSeverity.low;
      } else if (share < 0.60) {
        areaNeeds[area] = NeedSeverity.medium;
      } else {
        areaNeeds[area] = NeedSeverity.high;
      }
    }
  }

  final buildingNeeds = <String, Set<NeedArea>>{};
  for (final building in pack.layout.buildings) {
    if (!unlockedBuildingIds.contains(building.id)) continue;
    final primary = building.primaryArea;
    if (primary != null && areaNeeds[primary] != NeedSeverity.none) {
      buildingNeeds[building.id] = {primary};
    }
  }

  return TownNeedReport(
    areaNeeds: areaNeeds,
    buildingNeeds: buildingNeeds,
    metCoreCounts: metCoreCounts,
    dueCoreCounts: dueCoreCounts,
  );
}
