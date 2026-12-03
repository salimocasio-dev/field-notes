import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_slot_renderer.dart';
import 'package:coqui_world/src/town_unlocks.dart';

/// World flag key storing the learner's active Town life stage
/// (`'a1_kid'` or `'a2_adult'`).
const String kTownLifeStageFlag = 'lifeStage';

/// Life stage value for learners still living at the A1 family house.
const String kTownLifeStageKid = 'a1_kid';

/// Life stage value for A2+ learners who have moved into their own home.
const String kTownLifeStageAdult = 'a2_adult';

/// World flag key tracking whether the learner has moved out to adult `'home'`.
const String kTownMovedOutFlag = 'movedOut';

/// World flag key storing the learner's highest unlocked A1 stage ID.
const String kTownA1StageFlag = 'a1Stage';

/// Building ID for the A1 family home.
const String kTownFamilyHouseBuildingId = 'family_house';

/// Building ID for the A2+ independent home.
const String kTownAdultHomeBuildingId = 'home';

/// Default fraction of a stage's core A1 items required to unlock the next stage.
const double kDefaultA1StageUnlockThreshold = 0.75;

/// Default fraction of all A1 core items required for A1 graduation readiness.
const double kDefaultA1GraduationThreshold = 0.80;

/// Default number of unmet A1 items in an extra-intro batch.
const int kDefaultA1ExtraIntroBatchSize = 3;

/// Default initial A1 stage ID when no pack stages override it.
const String kDefaultA1InitialStageId = 'a1_1';

const Set<String> _kCompanionRoles = {
  'companion',
  'mother',
  'parent',
  'guardian',
};

const Set<String> _kSpoilerIgnoredFormKeys = {
  'gender',
  'article',
  'articlePlural',
  'articleDual',
  'measureArticle',
  'clipId',
  'audio',
  'measureGender',
  'measureClassifier',
  'classifier',
  'countForm',
};

final RegExp _trailingIntRe = RegExp(r'(\d+)$');
final RegExp _combiningMarksRe = RegExp(r'[\p{M}]+', unicode: true);
final RegExp _nonLetterOrDigitRe = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final Expando<List<TownA1Stage>> _a1StagesCache = Expando<List<TownA1Stage>>(
  'townA1Stages',
);

/// An extracted A1 progression stage with its items, rooms, and buildings.
final class TownA1Stage {
  TownA1Stage({
    required this.id,
    required this.orderIndex,
    required List<TownItem> items,
    required List<TownItem> coreItems,
    required Set<String> buildingIds,
    required Set<String> roomIds,
  }) : items = List<TownItem>.unmodifiable(items),
       coreItems = List<TownItem>.unmodifiable(coreItems),
       buildingIds = Set<String>.unmodifiable(buildingIds),
       roomIds = Set<String>.unmodifiable(roomIds);

  final String id;
  final int orderIndex;
  final List<TownItem> items;
  final List<TownItem> coreItems;
  final Set<String> buildingIds;
  final Set<String> roomIds;
}

/// Compares two A1 stage keys using natural ordering on trailing integers when
/// their prefixes match (so `a1_2` precedes `a1_10`).
int compareA1StageKeys(String a, String b) {
  final matchA = _trailingIntRe.firstMatch(a);
  final matchB = _trailingIntRe.firstMatch(b);
  if (matchA != null && matchB != null) {
    final prefixA = a.substring(0, matchA.start);
    final prefixB = b.substring(0, matchB.start);
    if (prefixA == prefixB) {
      final numA = int.parse(matchA.group(1)!);
      final numB = int.parse(matchB.group(1)!);
      if (numA != numB) return numA.compareTo(numB);
    }
  }
  return a.compareTo(b);
}

/// Returns the deduplicated, naturally sorted A1 stage keys declared on [item].
List<String> itemA1StageKeys(TownItem item) {
  if (item.level != CefrLevel.a1) return const [];
  final keys = <String>{};
  final rawSituation = item.situationId?.trim();
  if (rawSituation != null &&
      rawSituation.isNotEmpty &&
      !kTownSituationOrder.contains(normalizeSituationId(rawSituation))) {
    keys.add(rawSituation);
  }
  const stagePrefix = 'stage:';
  for (final tag in item.tags) {
    if (tag.startsWith(stagePrefix)) {
      final value = tag.substring(stagePrefix.length).trim();
      if (value.isNotEmpty) {
        keys.add(value);
      }
    }
  }
  if (keys.isEmpty) return const [];
  final sorted = keys.toList()..sort(compareA1StageKeys);
  return List<String>.unmodifiable(sorted);
}

/// Extracts and caches ordered [TownA1Stage] descriptors from [pack].
List<TownA1Stage> extractA1Stages(TownPack pack) {
  final cached = _a1StagesCache[pack];
  if (cached != null) return cached;

  final byStage = <String, List<TownItem>>{};
  for (final item in pack.items.values) {
    if (item.level != CefrLevel.a1) continue;
    for (final key in itemA1StageKeys(item)) {
      byStage.putIfAbsent(key, () => <TownItem>[]).add(item);
    }
  }

  if (byStage.isEmpty) {
    const empty = <TownA1Stage>[];
    _a1StagesCache[pack] = empty;
    return empty;
  }

  final sortedKeys = byStage.keys.toList()..sort(compareA1StageKeys);
  final sortedRooms = pack.rooms.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  final stages = <TownA1Stage>[];
  for (var i = 0; i < sortedKeys.length; i++) {
    final stageId = sortedKeys[i];
    final stageItems = byStage[stageId]!..sort((a, b) => a.id.compareTo(b.id));
    final coreItems = <TownItem>[
      for (final item in stageItems)
        if (item.isCore) item,
    ];
    final stageItemIds = <String>{for (final item in stageItems) item.id};
    final buildingIds = <String>{};
    final roomIds = <String>{};
    for (final room in sortedRooms) {
      final hasStageItem = room.touchAreas.any(
        (area) => area.itemId != null && stageItemIds.contains(area.itemId),
      );
      if (hasStageItem) {
        roomIds.add(room.id);
        buildingIds.add(room.buildingId);
      }
    }
    stages.add(
      TownA1Stage(
        id: stageId,
        orderIndex: i,
        items: stageItems,
        coreItems: coreItems,
        buildingIds: buildingIds,
        roomIds: roomIds,
      ),
    );
  }

  final result = List<TownA1Stage>.unmodifiable(stages);
  _a1StagesCache[pack] = result;
  return result;
}

/// Whether an A1 [item] counts as actively met in [progress].
///
/// Passive [ProgressStore.heard] encounters never count as met.
bool isA1ItemMet(ProgressStore progress, TownItem item) {
  final keys = itemWordKeys(item);
  if (progress is TownProgressStore) {
    for (final k in keys) {
      if (progress.isMet(k) || progress.word(k)?.ear.presunta != null) {
        return true;
      }
    }
    return false;
  }

  for (final k in keys) {
    final r = progress.word(k);
    if (r != null &&
        (r.ear.bien > 0 ||
            r.ear.etapa >= 2 ||
            r.ear.presunta != null ||
            r.mouth.bien > 0 ||
            (r.read != null && r.read!.bien > 0))) {
      return true;
    }
  }
  return false;
}

double _clampThreshold(double threshold) =>
    threshold <= 0.0 ? 1e-9 : (threshold > 1.0 ? 1.0 : threshold);

/// Computes the sequential set of unlocked A1 stage IDs in [pack].
Set<String> computeUnlockedA1Stages({
  required TownPack pack,
  required ProgressStore progress,
  double threshold = kDefaultA1StageUnlockThreshold,
}) {
  final effectiveThreshold = _clampThreshold(threshold);
  final stages = extractA1Stages(pack);
  if (stages.isEmpty) return const <String>{};

  final unlocked = <String>{stages.first.id};
  for (var i = 1; i < stages.length; i++) {
    final prev = stages[i - 1];
    final basis = prev.coreItems.isNotEmpty ? prev.coreItems : prev.items;
    if (basis.isEmpty) break;
    var metCount = 0;
    for (final item in basis) {
      if (isA1ItemMet(progress, item)) {
        metCount++;
      }
    }
    if (metCount / basis.length >= effectiveThreshold) {
      unlocked.add(stages[i].id);
    } else {
      break;
    }
  }
  return Set<String>.unmodifiable(unlocked);
}

/// Whether the learner meets the A1 graduation threshold for [pack].
bool isA1GraduationReadyForPack({
  required TownPack pack,
  required ProgressStore progress,
  double threshold = kDefaultA1GraduationThreshold,
}) {
  final effectiveThreshold = _clampThreshold(threshold);
  final a1Items = <TownItem>[
    for (final item in pack.items.values)
      if (item.level == CefrLevel.a1) item,
  ];
  final core = <TownItem>[
    for (final item in a1Items)
      if (item.isCore) item,
  ];
  final basis = core.isNotEmpty ? core : a1Items;
  if (basis.isEmpty) return false;
  var metCount = 0;
  for (final item in basis) {
    if (isA1ItemMet(progress, item)) {
      metCount++;
    }
  }
  return metCount / basis.length >= effectiveThreshold;
}

/// Finds the A1 companion NPC in [pack] using tag, role, and spot priority.
TownNpc? findCompanionNpc(TownPack pack, {TownRoomLayout? room}) {
  final sortedNpcs = pack.npcs.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));
  if (sortedNpcs.isEmpty) return null;

  for (final npc in sortedNpcs) {
    if (npc.tags.contains('a1_companion') || npc.tags.contains('companion')) {
      return npc;
    }
  }
  for (final npc in sortedNpcs) {
    if (_kCompanionRoles.contains(npc.role)) {
      return npc;
    }
  }
  for (final npc in sortedNpcs) {
    final spotKey = '${npc.id}_spot';
    if (room?.spots.containsKey(spotKey) == true ||
        pack.rooms.values.any((r) => r.spots.containsKey(spotKey))) {
      return npc;
    }
  }
  return null;
}

/// Whether [pack] supports A1 Kid + Companion mode.
bool packSupportsA1KidMode(TownPack pack) =>
    findCompanionNpc(pack) != null ||
    pack.layout.buildingById(kTownFamilyHouseBuildingId)?.lockedUntilLevel ==
        CefrLevel.a1 ||
    extractA1Stages(pack).isNotEmpty;

String _normalizeUnicodeForSpoilerCheck(String input) {
  final stripped = input.toLowerCase().replaceAll(_combiningMarksRe, '');
  final folded = StringBuffer();
  for (final rune in stripped.runes) {
    if (rune == 0x0640) continue;
    if (rune == 0x0622 || rune == 0x0623 || rune == 0x0625 || rune == 0x0671) {
      folded.writeCharCode(0x0627);
    } else {
      folded.writeCharCode(rune);
    }
  }
  final cleaned = folded.toString().replaceAll(_nonLetterOrDigitRe, ' ').trim();
  return cleaned.isEmpty ? '' : ' $cleaned ';
}

String _normalizeWithLanguage(String input, Language? language) {
  if (language == null) return '';
  try {
    final normalized = language.normalize(input).trim();
    return normalized.isEmpty ? '' : ' $normalized ';
  } on UnsupportedError {
    return '';
  }
}

/// Whether [text] reveals [targetItem]'s lemma, inflected forms, or synonyms.
bool lineSpoilsTargetWord(
  String text,
  TownItem targetItem, {
  Language? language,
}) {
  final langText = _normalizeWithLanguage(text, language);
  final uniText = _normalizeUnicodeForSpoilerCheck(text);
  if (langText.isEmpty && uniText.isEmpty) return false;

  final candidates = <String>[
    targetItem.lemma,
    for (final entry in targetItem.forms.entries)
      if (!_kSpoilerIgnoredFormKeys.contains(entry.key)) entry.value,
    ...targetItem.synonyms,
  ];

  for (final rawCand in candidates) {
    if (rawCand.trim().isEmpty) continue;
    if (langText.isNotEmpty) {
      final langCand = _normalizeWithLanguage(rawCand, language);
      if (langCand.isNotEmpty && langText.contains(langCand)) {
        return true;
      }
    }
    if (uniText.isNotEmpty) {
      final uniCand = _normalizeUnicodeForSpoilerCheck(rawCand);
      if (uniCand.isNotEmpty && uniText.contains(uniCand)) {
        return true;
      }
    }
  }
  return false;
}

/// Whether [rule] represents a companion warm-poke reaction rule.
bool isWarmPokeRule(TownDialogueRule rule) {
  final ev = rule.criteria['event'];
  final kind = rule.criteria['kind'];
  return ev == 'warm_poke' || ev == 'poke' || kind == 'warm_poke';
}

bool _matchesRuleCriterion(Object? expected, String? actual) {
  if (actual == null) return false;
  if (expected is String) return expected == actual;
  if (expected is List) {
    return expected.any((entry) => entry is String && entry == actual);
  }
  return false;
}

bool _matchesWarmPokeSpeaker(TownDialogueRule rule, TownNpc companion) {
  final speaker = rule.criteria['speaker'];
  if (speaker != null) {
    return _matchesRuleCriterion(speaker, companion.id);
  }
  final role = rule.criteria['role'];
  return role != null && _matchesRuleCriterion(role, companion.role);
}

/// Whether [pack] defines at least one warm-poke rule for [companion].
bool hasWarmPokeRulesForCompanion(TownPack pack, TownNpc companion) =>
    pack.dialogueRules.any(
      (rule) =>
          isWarmPokeRule(rule) && _matchesWarmPokeSpeaker(rule, companion),
    );

/// Selects a deterministic, anti-spoiler warm-poke dialogue rule for [companion].
TownDialogueRule? selectWarmPokeRule({
  required TownPack pack,
  required TownNpc companion,
  int cycleIndex = 0,
  TownItem? forbiddenTargetItem,
  Map<String, int> cooldowns = const {},
  String? buildingId,
  String? roomId,
  TownTimeBlock? timeBlock,
  CefrLevel? level,
  String? a1Stage,
  int? townDay,
  int? money,
}) {
  final renderer = SlotRenderer(pack);
  final matches = <TownDialogueRule>[];

  for (final rule in pack.dialogueRules) {
    if (rule.dueWordSlot != null) continue;
    if (!isWarmPokeRule(rule)) continue;
    if (!_matchesWarmPokeSpeaker(rule, companion)) continue;

    final c = rule.criteria;
    if (c['petName'] == true || c['dating'] == true) continue;
    if (c.containsKey('level') &&
        !_matchesRuleCriterion(c['level'], level?.name)) {
      continue;
    }
    if (c.containsKey('building') &&
        !_matchesRuleCriterion(c['building'], buildingId)) {
      continue;
    }
    if (c.containsKey('place') &&
        !_matchesRuleCriterion(c['place'], buildingId)) {
      continue;
    }
    if (c.containsKey('room') && !_matchesRuleCriterion(c['room'], roomId)) {
      continue;
    }
    if (c.containsKey('timeBlock') &&
        !_matchesRuleCriterion(c['timeBlock'], timeBlock?.name)) {
      continue;
    }
    if (c.containsKey('a1Stage') &&
        !_matchesRuleCriterion(c['a1Stage'], a1Stage)) {
      continue;
    }
    if (c['worldFlags'] is Map) {
      final wf = c['worldFlags'] as Map;
      if (wf.containsKey('a1Stage') &&
          !_matchesRuleCriterion(wf['a1Stage'], a1Stage)) {
        continue;
      }
    }

    if (forbiddenTargetItem != null) {
      final rendered = renderer.render(
        rule.template,
        speakerId: companion.id,
        speakerName: companion.name,
        buildingId: buildingId,
        roomId: roomId,
        timeBlock: timeBlock,
        townDay: townDay,
        money: money,
      );
      if (lineSpoilsTargetWord(
            rendered,
            forbiddenTargetItem,
            language: pack.language,
          ) ||
          lineSpoilsTargetWord(
            rule.template,
            forbiddenTargetItem,
            language: pack.language,
          )) {
        continue;
      }
    }

    matches.add(rule);
  }

  if (matches.isEmpty) return null;
  matches.sort((a, b) => a.id.compareTo(b.id));

  final ready = <TownDialogueRule>[
    for (final rule in matches)
      if ((cooldowns[rule.id] ?? 0) <= 0) rule,
  ];
  final pool = ready.isNotEmpty ? ready : matches;
  final safeIndex = cycleIndex < 0 ? 0 : cycleIndex;
  return pool[safeIndex % pool.length];
}

Set<String> _roomTouchItemIds(TownPack pack, String? roomId) {
  if (roomId == null) return const {};
  final room = pack.rooms[roomId];
  if (room == null) return const {};
  return {
    for (final area in room.touchAreas)
      if (area.itemId != null && area.itemId!.isNotEmpty) area.itemId!,
  };
}

Set<String>? _effectiveUnlockedA1Stages({
  required TownPack pack,
  required ProgressStore progress,
  required CefrLevel learnerLevel,
  required Set<String>? unlockedA1Stages,
  required double a1StageUnlockThreshold,
}) {
  if (unlockedA1Stages != null) return unlockedA1Stages;
  if (learnerLevel == CefrLevel.a1) {
    return computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
      threshold: a1StageUnlockThreshold,
    );
  }
  return null;
}

bool _isA1CandidateUnlocked({
  required TownItem item,
  required CefrLevel learnerLevel,
  required Set<String>? unlockedA1Stages,
  required Set<String> unlockedSituations,
}) {
  if (item.level.index > learnerLevel.index) return false;
  if (learnerLevel == CefrLevel.a1) {
    final stageKeys = itemA1StageKeys(item);
    if (stageKeys.isNotEmpty &&
        unlockedA1Stages != null &&
        unlockedA1Stages.isNotEmpty) {
      return stageKeys.any(unlockedA1Stages.contains);
    }
    return true;
  }
  return isItemUnlocked(
    item: item,
    learnerLevel: learnerLevel,
    unlockedSituations: unlockedSituations,
    unlockedA1Stages: unlockedA1Stages,
  );
}

/// Selects the next unlocked A1 item needing a same-session re-check, preferring
/// items present in [currentRoomId].
({TownItem item, String progressKey})? nextA1SessionRecheckItem({
  required TownPack pack,
  required ProgressStore progress,
  required CefrLevel learnerLevel,
  Set<String>? unlockedA1Stages,
  Set<String>? unlockedSituations,
  String? currentRoomId,
  double a1StageUnlockThreshold = kDefaultA1StageUnlockThreshold,
}) {
  final stages = _effectiveUnlockedA1Stages(
    pack: pack,
    progress: progress,
    learnerLevel: learnerLevel,
    unlockedA1Stages: unlockedA1Stages,
    a1StageUnlockThreshold: a1StageUnlockThreshold,
  );
  final effectiveSituations =
      unlockedSituations ??
      (learnerLevel.index >= CefrLevel.a2.index
          ? computeUnlockedSituations(
              pack: pack,
              progress: progress,
              learnerLevel: learnerLevel,
            )
          : const <String>{});
  final roomItemIds = _roomTouchItemIds(pack, currentRoomId);
  final sortedItems = pack.items.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  ({TownItem item, String progressKey})? fallback;
  for (final item in sortedItems) {
    if (item.level != CefrLevel.a1) continue;
    if (!_isA1CandidateUnlocked(
      item: item,
      learnerLevel: learnerLevel,
      unlockedA1Stages: stages,
      unlockedSituations: effectiveSituations,
    )) {
      continue;
    }

    String? progressKey;
    if (progress.needsSessionRecheck(item.id)) {
      progressKey = item.id;
    } else if (item.lemma != item.id &&
        progress.needsSessionRecheck(item.lemma)) {
      progressKey = item.lemma;
    }
    if (progressKey == null) continue;

    final candidate = (item: item, progressKey: progressKey);
    if (roomItemIds.contains(item.id)) {
      return candidate;
    }
    fallback ??= candidate;
  }
  return fallback;
}

/// Selects the next unlocked due review (`Skill.ear` before `Skill.mouth`),
/// preferring items present in [currentRoomId].
({TownItem item, Skill skill, String progressKey})? nextA1DueReview({
  required TownPack pack,
  required ProgressStore progress,
  required int nowMs,
  required CefrLevel learnerLevel,
  Set<String>? unlockedA1Stages,
  Set<String>? unlockedSituations,
  String? currentRoomId,
  int receptiveFirstMinPasses = 2,
  double a1StageUnlockThreshold = kDefaultA1StageUnlockThreshold,
  bool includeMouth = true,
}) {
  final stages = _effectiveUnlockedA1Stages(
    pack: pack,
    progress: progress,
    learnerLevel: learnerLevel,
    unlockedA1Stages: unlockedA1Stages,
    a1StageUnlockThreshold: a1StageUnlockThreshold,
  );
  final effectiveSituations =
      unlockedSituations ??
      (learnerLevel.index >= CefrLevel.a2.index
          ? computeUnlockedSituations(
              pack: pack,
              progress: progress,
              learnerLevel: learnerLevel,
            )
          : const <String>{});
  final roomItemIds = _roomTouchItemIds(pack, currentRoomId);
  final sortedItems = pack.items.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  TownItem? resolveItem(String key) {
    final direct = pack.items[key];
    if (direct != null) return direct;
    for (final item in sortedItems) {
      if (item.lemma == key) return item;
    }
    return null;
  }

  ({TownItem item, Skill skill, String progressKey})? pickForSkill(
    Skill skill,
  ) {
    ({TownItem item, Skill skill, String progressKey})? fallback;
    for (final key in progress.due(skill, at: nowMs)) {
      final item = resolveItem(key);
      if (item == null) continue;
      if (item.level.index > learnerLevel.index) continue;
      if (!_isA1CandidateUnlocked(
        item: item,
        learnerLevel: learnerLevel,
        unlockedA1Stages: stages,
        unlockedSituations: effectiveSituations,
      )) {
        continue;
      }
      if (skill == Skill.mouth &&
          !isItemEligibleForSpeaking(
            progress,
            item,
            receptiveFirstMinPasses: receptiveFirstMinPasses,
          )) {
        continue;
      }
      final candidate = (item: item, skill: skill, progressKey: key);
      if (roomItemIds.contains(item.id)) {
        return candidate;
      }
      fallback ??= candidate;
    }
    return fallback;
  }

  return pickForSkill(Skill.ear) ??
      (includeMouth ? pickForSkill(Skill.mouth) : null);
}

/// Returns up to [maxBatchSize] unmet unlocked A1 items in strict stage order,
/// prioritizing items in [currentRoomId].
List<TownItem> nextA1ExtraIntroBatch({
  required TownPack pack,
  required ProgressStore progress,
  required CefrLevel learnerLevel,
  Set<String>? unlockedA1Stages,
  String? currentRoomId,
  int maxBatchSize = kDefaultA1ExtraIntroBatchSize,
  double a1StageUnlockThreshold = kDefaultA1StageUnlockThreshold,
}) {
  if (maxBatchSize <= 0) return const [];

  final allStages = extractA1Stages(pack);
  final Set<String> stages;
  if (unlockedA1Stages != null) {
    stages = unlockedA1Stages;
  } else if (learnerLevel == CefrLevel.a1) {
    stages = computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
      threshold: a1StageUnlockThreshold,
    );
  } else {
    stages = {for (final stage in allStages) stage.id};
  }

  final orderedCandidates = <TownItem>[];
  if (allStages.isNotEmpty) {
    final seenIds = <String>{};
    for (final stage in allStages) {
      if (!stages.contains(stage.id)) continue;
      for (final item in stage.items) {
        if (!isA1ItemMet(progress, item) && seenIds.add(item.id)) {
          orderedCandidates.add(item);
        }
      }
    }
  } else {
    final sortedItems = pack.items.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final item in sortedItems) {
      if (item.level == CefrLevel.a1 && !isA1ItemMet(progress, item)) {
        orderedCandidates.add(item);
      }
    }
  }

  if (orderedCandidates.isEmpty) return const [];

  final roomItemIds = _roomTouchItemIds(pack, currentRoomId);
  final inRoom = <TownItem>[];
  final outOfRoom = <TownItem>[];
  for (final item in orderedCandidates) {
    if (roomItemIds.contains(item.id)) {
      inRoom.add(item);
    } else {
      outOfRoom.add(item);
    }
  }

  final combined = <TownItem>[...inRoom, ...outOfRoom];
  return List<TownItem>.unmodifiable(combined.take(maxBatchSize));
}
