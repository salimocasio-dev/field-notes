import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';

/// One curriculum stage extracted from A1 [TownItem]s in a [TownPack].
final class TownA1Stage {
  TownA1Stage({
    required this.id,
    required this.orderIndex,
    required List<TownItem> items,
    required List<TownItem> coreItems,
    required Set<String> buildingIds,
    required Set<String> roomIds,
  }) : items = List.unmodifiable(items),
       coreItems = List.unmodifiable(coreItems),
       buildingIds = Set.unmodifiable(buildingIds),
       roomIds = Set.unmodifiable(roomIds);

  final String id;
  final int orderIndex;
  final List<TownItem> items;
  final List<TownItem> coreItems;
  final Set<String> buildingIds;
  final Set<String> roomIds;
}

/// Pure-Dart, language-agnostic A1 Kid + Companion & word-gated interaction
/// layer for `feature_town`.
abstract final class TownA1Layer {
  static const String characterCreatedFlag = 'characterCreated';
  static const String lifeStageFlag = 'lifeStage';
  static const String lifeStageKid = 'a1_kid';
  static const String lifeStageAdult = 'a2_adult';
  static const String movedOutFlag = 'movedOut';
  static const String a1StageFlag = 'a1Stage';

  static final Expando<List<TownA1Stage>> _stagesCache =
      Expando<List<TownA1Stage>>('townA1Stages');

  static final RegExp _trailingIntRe = RegExp(r'(\d+)$');
  static final RegExp _stripMarksRe = RegExp(r'[\p{M}\u0640]+', unicode: true);
  static final RegExp _nonWordRe = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Returns `true` when the learner is in A1 Kid + Companion mode.
  static bool isA1KidMode({
    required TownSnapshot snapshot,
    required TownPack pack,
    TownSave? save,
  }) {
    if (snapshot.learnerLevel.index >= CefrLevel.a2.index) return false;
    if (save?.worldFlags[lifeStageFlag] == lifeStageAdult ||
        save?.worldFlags[movedOutFlag] == true) {
      return false;
    }
    if (save?.worldFlags[lifeStageFlag] == lifeStageKid) return true;
    return snapshot.learnerLevel == CefrLevel.a1 &&
        (findCompanionNpc(pack) != null ||
            pack.layout.buildingById('family_house')?.lockedUntilLevel ==
                CefrLevel.a1 ||
            extractStages(pack).isNotEmpty);
  }

  /// Returns `true` when an A1 Kid save has graduated to A2+ and should run
  /// the Grow-Up & Move-Out transition once in this session.
  static bool shouldTriggerGrowUp({
    required TownSnapshot snapshot,
    required ProgressStore progress,
    TownSave? save,
    required bool alreadyHandledInSession,
  }) {
    if (alreadyHandledInSession) return false;
    if (save?.worldFlags[movedOutFlag] == true) return false;
    final lifeStage = save?.worldFlags[lifeStageFlag];
    final isLegacyKid =
        lifeStage == null &&
        save?.worldFlags[characterCreatedFlag] == true &&
        CreatorCatalog.isKidBodyId(save?.appearance.bodyId);
    if (lifeStage != lifeStageKid && !isLegacyKid) return false;
    return snapshot.learnerLevel.index >= CefrLevel.a2.index || progress.a1Done;
  }

  /// Returns `true` when at least [threshold] (default 80%) of A1 core items
  /// (or all A1 items if none are marked `isCore`) are met in [progress].
  static bool isA1GraduationReady({
    required TownPack pack,
    required ProgressStore progress,
    double threshold = 0.80,
  }) {
    final a1Items = [
      for (final item in pack.items.values)
        if (item.level == CefrLevel.a1) item,
    ];
    final core = [
      for (final item in a1Items)
        if (item.isCore) item,
    ];
    final basis = core.isNotEmpty ? core : a1Items;
    if (basis.isEmpty) return false;
    var metCount = 0;
    for (final item in basis) {
      if (isItemMetInProgress(progress, item)) {
        metCount++;
      }
    }
    return metCount / basis.length >= threshold;
  }

  /// Finds the A1 companion NPC from [pack] using language-agnostic metadata.
  static TownNpc? findCompanionNpc(TownPack pack, {TownRoomLayout? room}) {
    final npcs = pack.npcs.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (npcs.isEmpty) return null;

    for (final npc in npcs) {
      if (npc.tags.contains('a1_companion') || npc.tags.contains('companion')) {
        return npc;
      }
    }

    for (final npc in npcs) {
      final spotKey = '${npc.id}_spot';
      if (room?.spots.containsKey(spotKey) == true ||
          pack.rooms.values.any((r) => r.spots.containsKey(spotKey))) {
        return npc;
      }
    }

    const companionRoles = {'companion', 'mother', 'parent', 'guardian'};
    for (final npc in npcs) {
      if (companionRoles.contains(npc.role)) {
        return npc;
      }
    }

    return null;
  }

  /// Returns NPCs present in [layout], including the A1 companion on outings
  /// when [isA1KidMode] is active.
  static List<TownNpc> npcsForRoom({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required bool isA1KidMode,
  }) {
    final roomNpcs =
        pack.npcs.values
            .where((n) => n.homeBuildingId == snapshot.currentBuildingId)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));

    if (!isA1KidMode) return roomNpcs;
    final companion = findCompanionNpc(pack, room: layout);
    if (companion == null) return roomNpcs;
    return [
      companion,
      for (final npc in roomNpcs)
        if (npc.id != companion.id) npc,
    ];
  }

  /// Resolves the resting spot for [companion] inside [layout].
  static TownPoint companionHomeSpot(
    TownRoomLayout layout,
    TownNpc companion,
    TownPoint playerPos,
  ) =>
      layout.spots['${companion.id}_spot'] ??
      layout.spots['companion_spot'] ??
      layout.spots[companion.id] ??
      layout.spots['npc_${companion.id}'] ??
      (x: playerPos.x - 22.0, y: playerPos.y + 4.0);

  /// Computes a trailing position ~22px behind [playerPos] based on
  /// [playerDir].
  static TownPoint trailingPosition({
    required TownPoint playerPos,
    required CreatorDirection playerDir,
  }) => switch (playerDir) {
    CreatorDirection.right => (x: playerPos.x - 22.0, y: playerPos.y + 2.0),
    CreatorDirection.left => (x: playerPos.x + 22.0, y: playerPos.y + 2.0),
    CreatorDirection.back => (x: playerPos.x, y: playerPos.y + 22.0),
    CreatorDirection.front => (x: playerPos.x, y: playerPos.y - 22.0),
  };

  /// Language-agnostic check returning `true` if [text] contains [targetItem]'s
  /// lemma, inflected forms, or synonyms on a word boundary.
  static bool lineSpoilsTargetWord(
    String text,
    TownItem targetItem, {
    Language? language,
  }) {
    final candidates = <String>[
      targetItem.lemma,
      for (final entry in targetItem.forms.entries)
        if (entry.key != 'gender' && entry.key != 'article') entry.value,
      ...targetItem.synonyms,
    ];
    final normText = _normalizeForMatch(text, language);
    final normUnicodeText = _normalizeUnicode(text);

    for (final raw in candidates) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final normCand = _normalizeForMatch(trimmed, language).trim();
      if (normCand.isNotEmpty && normText.contains(' $normCand ')) {
        return true;
      }
      final unicodeCand = _normalizeUnicode(trimmed).trim();
      if (unicodeCand.isNotEmpty &&
          normUnicodeText.contains(' $unicodeCand ')) {
        return true;
      }
    }
    return false;
  }

  static String _normalizeForMatch(String input, Language? language) {
    if (language != null) {
      try {
        final normalized = language.normalize(input).trim();
        return normalized.isEmpty ? '  ' : ' $normalized ';
      } on UnsupportedError {
        // Fall through to script-neutral normalization for unsupported scripts.
      }
    }
    return _normalizeUnicode(input);
  }

  static String _normalizeUnicode(String input) {
    final buf = StringBuffer();
    final stripped = input.toLowerCase().replaceAll(_stripMarksRe, '');
    for (final rune in stripped.runes) {
      if (rune == 0x0622 ||
          rune == 0x0623 ||
          rune == 0x0625 ||
          rune == 0x0671) {
        buf.writeCharCode(0x0627);
      } else {
        buf.writeCharCode(rune);
      }
    }
    final cleaned = buf.toString().replaceAll(_nonWordRe, ' ').trim();
    return cleaned.isEmpty ? '  ' : ' $cleaned ';
  }

  /// Selects a safe, non-spoiling warm-poke dialogue rule for [companion].
  static TownDialogueRule? selectWarmPokeRule({
    required TownPack pack,
    required TownNpc companion,
    int cycleIndex = 0,
    TownItem? forbiddenTargetItem,
  }) {
    final matches = <TownDialogueRule>[];
    for (final rule in pack.dialogueRules) {
      if (rule.dueWordSlot != null) continue;
      final speaker = rule.criteria['speaker'];
      final role = rule.criteria['role'];
      final matchesSpeaker =
          speaker == companion.id ||
          (speaker == null && role == companion.role);
      if (!matchesSpeaker) continue;

      final event = rule.criteria['event'];
      final kind = rule.criteria['kind'];
      final isWarmPoke =
          event == 'warm_poke' || event == 'poke' || kind == 'warm_poke';
      if (!isWarmPoke) continue;

      if (rule.criteria['petName'] == true || rule.criteria['dating'] == true) {
        continue;
      }
      if (forbiddenTargetItem != null &&
          lineSpoilsTargetWord(
            rule.template,
            forbiddenTargetItem,
            language: pack.language,
          )) {
        continue;
      }
      matches.add(rule);
    }

    if (matches.isEmpty) return null;
    final idx = cycleIndex < 0 ? 0 : cycleIndex % matches.length;
    return matches[idx];
  }

  /// Extracts ordered A1 curriculum stages from [pack.items] using
  /// `situationId` or `stage:<id>` tags. Returns empty if no A1 item declares
  /// an explicit stage.
  static List<TownA1Stage> extractStages(TownPack pack) {
    final cached = _stagesCache[pack];
    if (cached != null) return cached;

    final byStage = <String, List<TownItem>>{};
    var hasExplicitStage = false;

    for (final item in pack.items.values) {
      if (item.level != CefrLevel.a1) continue;
      final stageKey = _stageKeyForItem(item);
      if (stageKey == null) continue;
      hasExplicitStage = true;
      (byStage[stageKey] ??= <TownItem>[]).add(item);
    }

    if (!hasExplicitStage || byStage.isEmpty) {
      _stagesCache[pack] = const <TownA1Stage>[];
      return const <TownA1Stage>[];
    }

    final sortedKeys = byStage.keys.toList()..sort(_compareStageKeys);
    final stages = <TownA1Stage>[];
    for (var i = 0; i < sortedKeys.length; i++) {
      final key = sortedKeys[i];
      final stageItems = byStage[key]!;
      final itemIds = {for (final item in stageItems) item.id};
      final coreItems = [
        for (final item in stageItems)
          if (item.isCore) item,
      ];
      final buildingIds = <String>{};
      final roomIds = <String>{};
      for (final room in pack.rooms.values) {
        final referencesStage = room.touchAreas.any(
          (ta) => ta.itemId != null && itemIds.contains(ta.itemId),
        );
        if (referencesStage) {
          roomIds.add(room.id);
          buildingIds.add(room.buildingId);
        }
      }
      stages.add(
        TownA1Stage(
          id: key,
          orderIndex: i,
          items: stageItems,
          coreItems: coreItems,
          buildingIds: buildingIds,
          roomIds: roomIds,
        ),
      );
    }
    final result = List<TownA1Stage>.unmodifiable(stages);
    _stagesCache[pack] = result;
    return result;
  }

  static String? _stageKeyForItem(TownItem item) {
    final sit = item.situationId?.trim();
    if (sit != null && sit.isNotEmpty) return sit;
    final sortedTags = item.tags.toList()..sort();
    for (final tag in sortedTags) {
      if (tag.startsWith('stage:')) {
        final key = tag.substring('stage:'.length).trim();
        if (key.isNotEmpty) return key;
      }
    }
    return null;
  }

  static int _compareStageKeys(String a, String b) {
    final ma = _trailingIntRe.firstMatch(a);
    final mb = _trailingIntRe.firstMatch(b);
    if (ma != null && mb != null) {
      final prefixA = a.substring(0, ma.start);
      final prefixB = b.substring(0, mb.start);
      if (prefixA == prefixB) {
        return int.parse(ma.group(1)!).compareTo(int.parse(mb.group(1)!));
      }
    }
    return a.compareTo(b);
  }

  /// Whether [item] has been actively met (or presumed via level check) in
  /// [progress]. Passive [ProgressStore.heard] never counts as met.
  static bool isItemMetInProgress(ProgressStore progress, TownItem item) {
    final keys = <String>[item.id, if (item.lemma != item.id) item.lemma];
    for (final k in keys) {
      if (_isSingleKeyMetInProgress(progress, k)) return true;
    }
    return false;
  }

  static bool _isSingleKeyMetInProgress(ProgressStore progress, String key) {
    if (progress is TownProgressStore) {
      if ((progress as TownProgressStore).isMet(key)) return true;
      return progress.word(key)?.ear.presunta != null;
    }
    final r = progress.word(key);
    return r != null &&
        (r.ear.bien > 0 ||
            r.ear.etapa >= 2 ||
            r.ear.presunta != null ||
            r.mouth.bien > 0 ||
            (r.read != null && r.read!.bien > 0));
  }

  /// Whether [key] (referencing a [TownItem] ID or word key) is met in
  /// [progress].
  static bool isWordKeyKnownInProgress(
    ProgressStore progress,
    String key,
    TownPack pack,
  ) {
    final item = pack.items[key];
    if (item != null) return isItemMetInProgress(progress, item);
    return _isSingleKeyMetInProgress(progress, key);
  }

  /// Records that [wordKey] was actively met in [progress].
  static void recordWordMetInProgress(ProgressStore progress, String wordKey) {
    if (progress is TownProgressStore) {
      (progress as TownProgressStore).markMet(wordKey);
      return;
    }
    progress.answer(wordKey, Skill.ear, ok: true, intro: true);
  }

  /// Returns `true` when [wordKey] needs a same-session re-check before
  /// normal spacing takes over.
  static bool needsSessionRecheckInProgress(
    ProgressStore progress,
    String wordKey,
    Set<String> localRecheckIds,
  ) {
    if (progress is TownProgressStore) {
      return (progress as TownProgressStore).needsSessionRecheck(wordKey) ||
          localRecheckIds.contains(wordKey);
    }
    return localRecheckIds.contains(wordKey);
  }

  /// Computes the set of unlocked A1 stage IDs (`stages[0]` always unlocked;
  /// stage `i` unlocks when stage `i - 1` meets at least [threshold]).
  static Set<String> computeUnlockedA1Stages({
    required TownPack pack,
    required ProgressStore progress,
    double threshold = 0.75,
  }) {
    final stages = extractStages(pack);
    if (stages.isEmpty) return const <String>{};

    final unlocked = <String>{stages.first.id};
    for (var i = 1; i < stages.length; i++) {
      final prev = stages[i - 1];
      final basis = prev.coreItems.isNotEmpty ? prev.coreItems : prev.items;
      if (basis.isEmpty) break;
      var metCount = 0;
      for (final item in basis) {
        if (isItemMetInProgress(progress, item)) {
          metCount++;
        }
      }
      if (metCount / basis.length >= threshold) {
        unlocked.add(stages[i].id);
      } else {
        break;
      }
    }
    return unlocked;
  }

  /// Whether [building] is unlocked under CEFR level, `unlockWords`, A1 stage
  /// progression, and [TownSnapshot.unlockedBuildingIds].
  static bool isBuildingUnlockedForA1({
    required TownBuilding building,
    required TownSnapshot snapshot,
    required TownPack pack,
    required ProgressStore progress,
    Set<String>? unlockedStages,
  }) {
    if (building.id == snapshot.currentBuildingId) return true;
    if (snapshot.unlockedBuildingIds.isEmpty) return false;
    if (!snapshot.unlockedBuildingIds.contains(building.id)) return false;
    if (building.lockedUntilLevel.index > snapshot.learnerLevel.index) {
      return false;
    }
    if (building.unlockWords.isNotEmpty) {
      for (final w in building.unlockWords) {
        if (!isWordKeyKnownInProgress(progress, w, pack)) return false;
      }
    }
    if (snapshot.learnerLevel == CefrLevel.a1) {
      final stages = extractStages(pack);
      if (stages.isNotEmpty) {
        int? earliestIdx;
        for (var i = 0; i < stages.length; i++) {
          if (stages[i].buildingIds.contains(building.id)) {
            earliestIdx = i;
            break;
          }
        }
        if (earliestIdx != null && earliestIdx > 0) {
          final resolvedUnlockedStages =
              unlockedStages ??
              computeUnlockedA1Stages(pack: pack, progress: progress);
          if (!resolvedUnlockedStages.contains(stages[earliestIdx].id)) {
            return false;
          }
        }
      }
    }
    return true;
  }

  /// Whether [item] is unlocked at [snapshot.learnerLevel] and the learner's
  /// current A1 stage progress.
  static bool isItemUnlockedForLevel({
    required TownItem item,
    required TownSnapshot snapshot,
    required TownPack pack,
    required ProgressStore progress,
    Set<String>? unlockedStages,
  }) {
    if (item.level.index > snapshot.learnerLevel.index) return false;
    if (snapshot.learnerLevel == CefrLevel.a1) {
      final stageKey = _stageKeyForItem(item);
      if (stageKey != null && extractStages(pack).isNotEmpty) {
        final resolvedUnlockedStages =
            unlockedStages ??
            computeUnlockedA1Stages(pack: pack, progress: progress);
        if (!resolvedUnlockedStages.contains(stageKey)) return false;
      }
    }
    return true;
  }

  /// Returns at most 1 due review item, skill, and exact matching progress key
  /// (`Skill.ear` before `Skill.mouth`, respecting
  /// [ProgressStore.openForSpeaking]), preferring items in [currentRoomId].
  static ({TownItem item, Skill skill, String progressKey})? nextDueReview({
    required TownPack pack,
    required ProgressStore progress,
    required int nowMs,
    required CefrLevel learnerLevel,
    required TownSnapshot snapshot,
    String? currentRoomId,
  }) {
    final roomItemIds = _roomItemIds(pack, currentRoomId);
    final unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? computeUnlockedA1Stages(pack: pack, progress: progress)
        : null;

    TownItem? resolveItem(String key) {
      final direct = pack.items[key];
      if (direct != null) return direct;
      for (final item in pack.items.values) {
        if (item.lemma == key) return item;
      }
      return null;
    }

    ({TownItem item, String progressKey})? pickForSkill(
      List<String> keys, {
      required bool requireSpeaking,
    }) {
      ({TownItem item, String progressKey})? fallback;
      for (final key in keys) {
        if (requireSpeaking && !progress.openForSpeaking(key)) continue;
        final item = resolveItem(key);
        if (item == null) continue;
        if (item.level.index > learnerLevel.index) continue;
        if (!isItemUnlockedForLevel(
          item: item,
          snapshot: snapshot,
          pack: pack,
          progress: progress,
          unlockedStages: unlockedStages,
        )) {
          continue;
        }
        if (roomItemIds.contains(item.id)) {
          return (item: item, progressKey: key);
        }
        fallback ??= (item: item, progressKey: key);
      }
      return fallback;
    }

    final earDue = progress.due(Skill.ear, at: nowMs);
    final earPick = pickForSkill(earDue, requireSpeaking: false);
    if (earPick != null) {
      return (
        item: earPick.item,
        skill: Skill.ear,
        progressKey: earPick.progressKey,
      );
    }

    final mouthDue = progress.due(Skill.mouth, at: nowMs);
    final mouthPick = pickForSkill(mouthDue, requireSpeaking: true);
    if (mouthPick != null) {
      return (
        item: mouthPick.item,
        skill: Skill.mouth,
        progressKey: mouthPick.progressKey,
      );
    }

    return null;
  }

  /// Returns the first unlocked A1 item needing a same-session re-check and
  /// its exact matching progress key, preferring items in [currentRoomId].
  static ({TownItem item, String progressKey})? nextSessionRecheckItem({
    required TownPack pack,
    required ProgressStore progress,
    required Set<String> localRecheckIds,
    required TownSnapshot snapshot,
    String? currentRoomId,
  }) {
    final roomItemIds = _roomItemIds(pack, currentRoomId);
    final unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? computeUnlockedA1Stages(pack: pack, progress: progress)
        : null;
    ({TownItem item, String progressKey})? fallback;
    for (final item in pack.items.values) {
      if (item.level != CefrLevel.a1) continue;
      if (!isItemUnlockedForLevel(
        item: item,
        snapshot: snapshot,
        pack: pack,
        progress: progress,
        unlockedStages: unlockedStages,
      )) {
        continue;
      }
      String? matchedKey;
      if (needsSessionRecheckInProgress(progress, item.id, localRecheckIds)) {
        matchedKey = item.id;
      } else if (item.lemma != item.id &&
          needsSessionRecheckInProgress(
            progress,
            item.lemma,
            localRecheckIds,
          )) {
        matchedKey = item.lemma;
      }
      if (matchedKey == null) continue;
      if (roomItemIds.contains(item.id)) {
        return (item: item, progressKey: matchedKey);
      }
      fallback ??= (item: item, progressKey: matchedKey);
    }
    return fallback;
  }

  /// Returns up to [maxBatchSize] unmet unlocked A1 items in strict stage
  /// order, preferring [currentRoomId]'s items first.
  static List<TownItem> nextExtraIntroBatch({
    required TownPack pack,
    required ProgressStore progress,
    required TownSnapshot snapshot,
    String? currentRoomId,
    int maxBatchSize = 3,
  }) {
    if (maxBatchSize <= 0) return const [];
    final stages = extractStages(pack);
    final unlockedStages = computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
    );
    final roomItemIds = _roomItemIds(pack, currentRoomId);

    final orderedCandidates = <TownItem>[];
    if (stages.isNotEmpty) {
      for (final stage in stages) {
        if (!unlockedStages.contains(stage.id)) continue;
        orderedCandidates.addAll(stage.items);
      }
    } else {
      for (final item in pack.items.values) {
        if (item.level == CefrLevel.a1) orderedCandidates.add(item);
      }
    }

    final unmet = <TownItem>[
      for (final item in orderedCandidates)
        if (!isItemMetInProgress(progress, item) &&
            isItemUnlockedForLevel(
              item: item,
              snapshot: snapshot,
              pack: pack,
              progress: progress,
              unlockedStages: unlockedStages,
            ))
          item,
    ];
    if (unmet.isEmpty) return const [];

    final inRoom = <TownItem>[
      for (final item in unmet)
        if (roomItemIds.contains(item.id)) item,
    ];
    final outOfRoom = <TownItem>[
      for (final item in unmet)
        if (!roomItemIds.contains(item.id)) item,
    ];
    return [...inRoom, ...outOfRoom].take(maxBatchSize).toList();
  }

  static Set<String> _roomItemIds(TownPack pack, String? currentRoomId) {
    if (currentRoomId == null) return const <String>{};
    final room = pack.rooms[currentRoomId];
    if (room == null) return const <String>{};
    return {
      for (final ta in room.touchAreas)
        if (ta.itemId != null && ta.itemId!.isNotEmpty) ta.itemId!,
    };
  }

  /// Builds a language-agnostic A1 listening or speaking prompt for
  /// [targetItem], strictly disabling quiet bubbles (`allowQuietBubbles: false`).
  static TownActivePrompt buildA1InteractionPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required Skill skill,
    required bool quietMode,
    TownNpc? speaker,
    TownRoomLayout? room,
    TownSnapshot? snapshot,
    ProgressStore? progress,
    Set<String>? unlockedStages,
  }) {
    final resolved = _resolvePromptLine(
      pack: pack,
      targetItem: targetItem,
      skill: skill,
      speaker: speaker,
    );

    if (quietMode || skill != Skill.mouth) {
      final distractors = <TownItem>[];
      final seenIds = <String>{targetItem.id};
      final effectiveUnlockedStages =
          unlockedStages ??
          (snapshot != null &&
                  progress != null &&
                  snapshot.learnerLevel == CefrLevel.a1
              ? computeUnlockedA1Stages(pack: pack, progress: progress)
              : null);

      void addCandidate(TownItem? item) {
        if (item == null || seenIds.contains(item.id)) return;
        if (distractors.length >= 3) return;
        if (item.level.index > targetItem.level.index) return;
        if (snapshot != null &&
            progress != null &&
            !isItemUnlockedForLevel(
              item: item,
              snapshot: snapshot,
              pack: pack,
              progress: progress,
              unlockedStages: effectiveUnlockedStages,
            )) {
          return;
        }
        seenIds.add(item.id);
        distractors.add(item);
      }

      if (room != null) {
        for (final ta in room.touchAreas) {
          if (ta.itemId != null) {
            addCandidate(pack.items[ta.itemId!]);
          }
        }
      }
      final targetStage = _stageKeyForItem(targetItem);
      if (targetStage != null) {
        for (final item in pack.items.values) {
          if (_stageKeyForItem(item) == targetStage) {
            addCandidate(item);
          }
        }
      }
      for (final item in pack.items.values) {
        if (item.level == targetItem.level) {
          addCandidate(item);
        }
      }
      for (final item in pack.items.values) {
        addCandidate(item);
      }

      final options = <TownPromptOption>[
        TownPromptOption(
          id: targetItem.id,
          label: targetItem.lemma,
          itemId: targetItem.id,
        ),
        for (final d in distractors)
          TownPromptOption(id: d.id, label: d.lemma, itemId: d.id),
      ]..sort((a, b) => a.id.compareTo(b.id));

      return TownActivePrompt(
        kind: TownPromptKind.listening,
        speakerId: speaker?.id,
        text: resolved.text,
        clipId: resolved.clipId,
        dueWordId: targetItem.id,
        options: options,
        allowQuietBubbles: false,
      );
    }

    return TownActivePrompt(
      kind: TownPromptKind.speaking,
      speakerId: speaker?.id,
      text: resolved.text,
      clipId: resolved.clipId,
      dueWordId: targetItem.id,
      options: const [],
      allowQuietBubbles: false,
    );
  }

  static ({String text, String? clipId}) _resolvePromptLine({
    required TownPack pack,
    required TownItem targetItem,
    required Skill skill,
    TownNpc? speaker,
  }) {
    final targetEvent = skill == Skill.mouth ? 'speak_prompt' : 'listen_prompt';
    TownDialogueRule? bestRule;
    var bestScore = -1;

    for (final rule in pack.dialogueRules) {
      final event = rule.criteria['event'];
      final kind = rule.criteria['kind'];
      if (event == 'warm_poke' ||
          event == 'poke' ||
          event == 'grow_up_sendoff' ||
          kind == 'warm_poke') {
        continue;
      }
      final ruleSpeaker = rule.criteria['speaker'];
      final ruleRole = rule.criteria['role'];
      if (speaker != null && ruleSpeaker != null && ruleSpeaker != speaker.id) {
        continue;
      }
      if (speaker != null &&
          ruleSpeaker == null &&
          ruleRole != null &&
          ruleRole != speaker.role) {
        continue;
      }

      final hasPlaceholder =
          rule.dueWordSlot != null ||
          rule.template.contains('{item}') ||
          rule.template.contains('{word}');
      final matchesSkill =
          rule.criteria['skill'] == skill.name || event == targetEvent;
      if (!hasPlaceholder && !matchesSkill) continue;

      var score = 0;
      if (speaker != null && ruleSpeaker == speaker.id) score += 4;
      if (matchesSkill) score += 2;
      if (hasPlaceholder) score += 1;
      if (score > bestScore) {
        bestScore = score;
        bestRule = rule;
      }
    }

    if (bestRule == null) {
      return (text: targetItem.lemma, clipId: null);
    }

    final rendered = bestRule.template
        .replaceAll('{item}', targetItem.lemma)
        .replaceAll('{word}', targetItem.lemma)
        .trim();
    return (
      text: rendered.isEmpty ? targetItem.lemma : rendered,
      clipId: bestRule.clipId,
    );
  }
}
