import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_unlocks.dart';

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

final Expando<List<TownItem>> _coreItemsCache = Expando<List<TownItem>>();

List<TownItem> _coreItemsFor(TownPack pack) {
  final cached = _coreItemsCache[pack];
  if (cached != null) return cached;
  final core = [
    for (final item in pack.items.values)
      if (item.isCore && item.area != null) item,
  ];
  _coreItemsCache[pack] = core;
  return core;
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

  for (final item in _coreItemsFor(pack)) {
    final area = item.area!;

    final id = item.id;
    final lemma = item.lemma;
    final hasDistinctLemma = lemma != id;
    if (!progress.isMet(id) && !(hasDistinctLemma && progress.isMet(lemma))) {
      continue;
    }

    metCoreCounts[area] = metCoreCounts[area]! + 1;

    var isDue =
        earDue.contains(id) ||
        readDue.contains(id) ||
        (hasDistinctLemma &&
            (earDue.contains(lemma) || readDue.contains(lemma)));

    if (!isDue &&
        (mouthDue.contains(id) ||
            (hasDistinctLemma && mouthDue.contains(lemma)))) {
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
