import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_economy.dart';

/// Canonical ordering of the ten Town everyday situations (`S1`–`S10`).
const List<String> kTownSituationOrder = [
  's1',
  's2',
  's3',
  's4',
  's5',
  's6',
  's7',
  's8',
  's9',
  's10',
];

/// Normalizes a situation identifier for comparison (`' S1 '` -> `'s1'`).
String normalizeSituationId(String id) => id.trim().toLowerCase();

/// Derives the learner's active [CefrLevel] from [progress], taking at least
/// [minimumLevel] when supplied.
CefrLevel resolveLearnerLevel(
  ProgressStore progress, {
  CefrLevel? minimumLevel,
}) {
  final nivel = progress.levelResult;
  var derived = CefrLevel.a1;
  final rawCefr = nivel?['cefr'];
  if (rawCefr is String) {
    derived = switch (rawCefr.trim().toLowerCase()) {
      'a1' => CefrLevel.a1,
      'a2' => CefrLevel.a2,
      'b1' => CefrLevel.b1,
      'b2' || 'c1' || 'c2' => CefrLevel.b2,
      _ => CefrLevel.a1,
    };
  }
  final a1Done = nivel?['a1Done'];
  final hasA1Done = a1Done == true || (a1Done is num && a1Done > 0);
  if (hasA1Done && derived.index < CefrLevel.a2.index) {
    derived = CefrLevel.a2;
  }
  final minLevel = minimumLevel ?? CefrLevel.a1;
  return derived.index >= minLevel.index ? derived : minLevel;
}

/// Returns the distinct progress keys associated with [item] (`id` and, when
/// different, `lemma`).
List<String> itemWordKeys(TownItem item) =>
    item.lemma == item.id ? [item.id] : [item.id, item.lemma];

/// Whether the learner has actively met [item] in [progress].
bool isItemMet(ProgressStore progress, TownItem item) {
  for (final key in itemWordKeys(item)) {
    if (progress.isMet(key)) return true;
  }
  return false;
}

/// Whether [wordKey] counts as known for unlocking buildings and situations.
bool isWordKnown(ProgressStore progress, String wordKey, {TownPack? pack}) {
  final item = pack?.items[wordKey];
  final keys = item == null ? [wordKey] : itemWordKeys(item);
  for (final k in keys) {
    if (progress.isFullyLearned(k)) return true;
    if (progress.isMet(k) && !progress.needsSessionRecheck(k)) {
      final record = progress.word(k);
      if (record == null) return true;
      final hasSignal =
          record.ear.bien > 0 ||
          record.ear.presunta != null ||
          record.ear.etapa > 0 ||
          record.mouth.bien > 0 ||
          (record.read != null &&
              (record.read!.bien > 0 || record.read!.etapa > 0));
      if (hasSignal) return true;
    }
  }
  return false;
}

/// Whether [item] is eligible for spoken production prompts.
bool isItemEligibleForSpeaking(
  ProgressStore progress,
  TownItem item, {
  int receptiveFirstMinPasses = 2,
}) {
  if (!isItemMet(progress, item)) return false;
  final k = progress.isMet(item.id) ? item.id : item.lemma;
  if (item.speakingTier == SpeakingTier.active) {
    return progress.openForSpeaking(k) || (progress.word(k)?.mouth.n ?? 0) > 0;
  }
  if (!progress.openForSpeaking(k)) return false;
  final record = progress.word(k);
  if (record == null) return false;
  if (record.mouth.bien > 0) return true;
  final receptivePasses = record.ear.bien + (record.read?.bien ?? 0);
  return receptivePasses >= receptiveFirstMinPasses && record.ear.bien >= 1;
}

/// Returns the skills currently eligible for [item].
Set<Skill> eligibleSkillsForItem(
  ProgressStore progress,
  TownItem item, {
  int receptiveFirstMinPasses = 2,
}) => {
  Skill.ear,
  Skill.read,
  if (isItemEligibleForSpeaking(
    progress,
    item,
    receptiveFirstMinPasses: receptiveFirstMinPasses,
  ))
    Skill.mouth,
};

final Expando<({List<String> order, Map<String, List<TownItem>> basis})>
_situationBasisCache =
    Expando<({List<String> order, Map<String, List<TownItem>> basis})>();

({List<String> order, Map<String, List<TownItem>> basis}) _situationBasisFor(
  TownPack pack,
) {
  final cached = _situationBasisCache[pack];
  if (cached != null) return cached;

  final bySituation = <String, List<TownItem>>{};
  for (final item in pack.items.values) {
    final rawId = item.situationId;
    if (rawId == null) continue;
    final id = normalizeSituationId(rawId);
    if (id.isEmpty) continue;
    bySituation.putIfAbsent(id, () => []).add(item);
  }
  final present = <String>[
    for (final s in kTownSituationOrder)
      if (bySituation.containsKey(s)) s,
  ];
  final extras = [
    for (final s in bySituation.keys)
      if (!kTownSituationOrder.contains(s)) s,
  ]..sort();
  present.addAll(extras);

  final basisBySituation = <String, List<TownItem>>{};
  for (final id in present) {
    final all = bySituation[id]!;
    final core = [
      for (final item in all)
        if (item.isCore) item,
    ];
    basisBySituation[id] = core.isNotEmpty ? core : all;
  }

  final computed = (order: present, basis: basisBySituation);
  _situationBasisCache[pack] = computed;
  return computed;
}

/// Computes the set of unlocked situation IDs (`s1`–`s10`) from [pack] and
/// [progress].
Set<String> computeUnlockedSituations({
  required TownPack pack,
  required ProgressStore progress,
  required CefrLevel learnerLevel,
  double unlockThreshold = 0.5,
}) {
  final threshold = unlockThreshold <= 0.0
      ? 1e-9
      : (unlockThreshold > 1.0 ? 1.0 : unlockThreshold);

  if (learnerLevel.index < CefrLevel.a2.index) {
    return const {};
  }
  final grouped = _situationBasisFor(pack);
  if (grouped.order.isEmpty) {
    return const {};
  }

  final present = grouped.order;
  final unlocked = <String>{present.first};
  for (var i = 1; i < present.length; i++) {
    final prevId = present[i - 1];
    final basis = grouped.basis[prevId]!;
    if (basis.isEmpty) break;
    var knownCount = 0;
    for (final item in basis) {
      if (isWordKnown(progress, item.id, pack: pack)) {
        knownCount++;
      }
    }
    final fraction = knownCount / basis.length;
    if (knownCount >= 1 && fraction >= threshold) {
      unlocked.add(present[i]);
    } else {
      break;
    }
  }
  return Set.unmodifiable(unlocked);
}

/// Whether [item] is unlocked at [learnerLevel] and [unlockedSituations].
bool isItemUnlocked({
  required TownItem item,
  required CefrLevel learnerLevel,
  required Set<String> unlockedSituations,
}) {
  if (learnerLevel.index < item.level.index) return false;
  final situationId = item.situationId;
  if (situationId != null && situationId.trim().isNotEmpty) {
    return unlockedSituations.contains(normalizeSituationId(situationId));
  }
  return true;
}

/// Whether [building] is accessible given level, word gates, and situation
/// requirements.
bool isBuildingUnlocked({
  required TownBuilding building,
  required String homeBuildingId,
  required TownPack pack,
  required ProgressStore progress,
  required CefrLevel learnerLevel,
  required Set<String> unlockedSituations,
  required TownEconomyConfig config,
}) {
  if (building.id == homeBuildingId) return true;
  if (learnerLevel.index < building.lockedUntilLevel.index) return false;
  for (final wordKey in building.unlockWords) {
    if (!isWordKnown(progress, wordKey, pack: pack)) return false;
  }
  final requiredSituation = config.buildingSituationRequirements[building.id];
  if (requiredSituation != null && requiredSituation.trim().isNotEmpty) {
    if (!unlockedSituations.contains(normalizeSituationId(requiredSituation))) {
      return false;
    }
  }
  return true;
}
