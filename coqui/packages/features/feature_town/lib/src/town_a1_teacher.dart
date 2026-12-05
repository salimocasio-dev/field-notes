import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Pedagogical beat modes for the A1 companion teacher in Town.
enum TownA1TeachingMode { introduce, pointAndFind, sayItBack, needGuidance }

/// Active non-blocking guidance beat shown by the A1 companion in a room.
final class TownA1GuidanceBeat {
  const TownA1GuidanceBeat({
    required this.mode,
    required this.text,
    this.clipId,
    this.targetItemId,
    this.targetDoorwayId,
    this.activeNeed,
    this.isRoomGreeting = false,
  });

  final TownA1TeachingMode mode;
  final String text;
  final String? clipId;
  final String? targetItemId;
  final String? targetDoorwayId;
  final NeedArea? activeNeed;
  final bool isRoomGreeting;
}

/// Pure-Dart, language-agnostic A1 teacher orchestrating room curriculum
/// introduction, point-and-find, say-it-back, and need-driven room guidance.
abstract final class TownA1Teacher {
  /// Returns `true` when [clipId] is non-empty and not in [unrecordedClipIds].
  static bool isClipRecorded(
    TownPack pack,
    String? clipId, {
    Set<String>? unrecordedClipIds,
  }) {
    if (clipId == null || clipId.trim().isEmpty) return false;
    if (unrecordedClipIds != null && unrecordedClipIds.contains(clipId)) {
      return false;
    }
    return true;
  }

  /// Resolves the preferred playable clip ID from [ruleClipId] and [item],
  /// favoring recorded clips over unrecorded ones.
  static String? preferredClipId(
    TownPack pack, {
    String? ruleClipId,
    TownItem? item,
    Set<String>? unrecordedClipIds,
  }) {
    final trimmedRule = _nonEmpty(ruleClipId);
    final trimmedItem = _nonEmpty(item?.forms['clipId']);
    if (isClipRecorded(
      pack,
      trimmedRule,
      unrecordedClipIds: unrecordedClipIds,
    )) {
      return trimmedRule;
    }
    if (isClipRecorded(
      pack,
      trimmedItem,
      unrecordedClipIds: unrecordedClipIds,
    )) {
      return trimmedItem;
    }
    return trimmedRule ?? trimmedItem;
  }

  /// Returns `true` if [area] overlaps any doorway in [layout] by more than
  /// half of [area]'s surface.
  static bool touchAreaOverlapsDoorway(
    TownTouchArea area,
    TownRoomLayout layout,
  ) {
    final areaSize = area.w * area.h;
    if (areaSize <= 0) return false;
    for (final doorway in layout.doorways) {
      final ix = math.max(area.x, doorway.x);
      final iy = math.max(area.y, doorway.y);
      final ix2 = math.min(area.x + area.w, doorway.x + doorway.w);
      final iy2 = math.min(area.y + area.h, doorway.y + doorway.h);
      if (ix2 <= ix || iy2 <= iy) continue;
      final overlap = (ix2 - ix) * (iy2 - iy);
      if (overlap > 0.5 * areaSize) return true;
    }
    return false;
  }

  /// Unique A1 items in [layout.touchAreas], sorted by A1 stage order
  /// (unstaged A1 items last), preserving room touch-area order within a stage.
  static List<TownItem> orderedRoomCurriculumItems({
    required TownPack pack,
    required TownRoomLayout layout,
  }) {
    final stages = TownA1Layer.extractStages(pack);
    final stageIndexByItemId = <String, int>{};
    for (var i = 0; i < stages.length; i++) {
      for (final item in stages[i].items) {
        stageIndexByItemId.putIfAbsent(item.id, () => i);
      }
    }

    final seen = <String>{};
    final ordered = <({TownItem item, int stageIndex, int touchOrder})>[];
    var touchOrder = 0;
    for (final ta in layout.touchAreas) {
      final itemId = ta.itemId;
      if (itemId == null || !seen.add(itemId)) continue;
      final item = pack.items[itemId];
      if (item == null || item.level != CefrLevel.a1) continue;
      ordered.add((
        item: item,
        stageIndex: stageIndexByItemId[itemId] ?? stages.length,
        touchOrder: touchOrder++,
      ));
    }
    ordered.sort((a, b) {
      final stageCmp = a.stageIndex.compareTo(b.stageIndex);
      return stageCmp != 0 ? stageCmp : a.touchOrder.compareTo(b.touchOrder);
    });
    return [for (final entry in ordered) entry.item];
  }

  /// First unmet A1 item in [layout] in curriculum order, optionally preferring
  /// items whose touch areas do not overlap a doorway and/or unintroduced items.
  static TownItem? nextUnmetRoomItem({
    required TownPack pack,
    required TownRoomLayout layout,
    required ProgressStore progress,
    Set<String> introducedItemIds = const {},
    bool preferUnintroduced = false,
    bool avoidDoorwayOverlap = false,
  }) {
    final unmet = [
      for (final item in orderedRoomCurriculumItems(pack: pack, layout: layout))
        if (!TownA1Layer.isItemMetInProgress(progress, item)) item,
    ];
    if (unmet.isEmpty) return null;

    var pool = unmet;
    if (avoidDoorwayOverlap) {
      final nonDoorway = [
        for (final item in unmet)
          if (layout.touchAreas.any(
            (ta) =>
                ta.itemId == item.id && !touchAreaOverlapsDoorway(ta, layout),
          ))
            item,
      ];
      if (nonDoorway.isNotEmpty) {
        pool = nonDoorway;
      }
    }

    if (preferUnintroduced) {
      for (final item in pool) {
        if (!introducedItemIds.contains(item.id)) {
          return item;
        }
      }
    }
    return pool.first;
  }

  /// All item IDs referenced by any room's touch areas in [pack].
  static Set<String> allRoomPropItemIds(TownPack pack) => {
    for (final r in pack.rooms.values)
      for (final ta in r.touchAreas)
        if (ta.itemId != null && ta.itemId!.isNotEmpty) ta.itemId!,
  };

  /// First unmet, unlocked A1 curriculum item not tied to any physical room
  /// prop in [pack], preferring stages containing [layout] and unintroduced
  /// items when [preferUnintroduced] is `true`.
  ///
  /// When no non-prop items remain and every unlocked room's unlocked A1 props
  /// are already met, falls back to [TownA1Layer.nextExtraIntroBatch] so
  /// unreachable-room stage items remain learnable.
  static TownItem? nextUnmetNonPropA1Item({
    required TownPack pack,
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required ProgressStore progress,
    Set<String> introducedItemIds = const {},
    bool preferUnintroduced = false,
  }) {
    final stages = TownA1Layer.extractStages(pack);
    final unlockedStages = TownA1Layer.computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
    );
    final propIds = allRoomPropItemIds(pack);

    bool isEligibleNonProp(TownItem item) =>
        item.level == CefrLevel.a1 &&
        !propIds.contains(item.id) &&
        !TownA1Layer.isItemMetInProgress(progress, item) &&
        TownA1Layer.isItemUnlockedForLevel(
          item: item,
          snapshot: snapshot,
          pack: pack,
          progress: progress,
          unlockedStages: unlockedStages,
        );

    final currentRoomStageItems = <TownItem>[];
    final otherStageItems = <TownItem>[];
    if (stages.isNotEmpty) {
      for (final stage in stages) {
        if (!unlockedStages.contains(stage.id)) continue;
        final targetList = stage.roomIds.contains(layout.id)
            ? currentRoomStageItems
            : otherStageItems;
        for (final item in stage.items) {
          if (isEligibleNonProp(item)) {
            targetList.add(item);
          }
        }
      }
    } else {
      for (final item in pack.items.values) {
        if (isEligibleNonProp(item)) {
          otherStageItems.add(item);
        }
      }
    }

    final candidates = [...currentRoomStageItems, ...otherStageItems];
    if (candidates.isNotEmpty) {
      if (preferUnintroduced) {
        for (final item in candidates) {
          if (!introducedItemIds.contains(item.id)) {
            return item;
          }
        }
      }
      return candidates.first;
    }

    if (_allUnlockedRoomsPropsMet(
      pack: pack,
      snapshot: snapshot,
      progress: progress,
      unlockedStages: unlockedStages,
    )) {
      final extra = TownA1Layer.nextExtraIntroBatch(
        pack: pack,
        progress: progress,
        snapshot: snapshot,
        currentRoomId: layout.id,
        maxBatchSize: 1,
      );
      if (extra.isNotEmpty) {
        return extra.first;
      }
    }
    return null;
  }

  static bool _allUnlockedRoomsPropsMet({
    required TownPack pack,
    required TownSnapshot snapshot,
    required ProgressStore progress,
    required Set<String> unlockedStages,
  }) {
    for (final room in pack.rooms.values) {
      final building = pack.layout.buildingById(room.buildingId);
      if (building != null &&
          !TownA1Layer.isBuildingUnlockedForA1(
            building: building,
            snapshot: snapshot,
            pack: pack,
            progress: progress,
            unlockedStages: unlockedStages,
          )) {
        continue;
      }
      for (final ta in room.touchAreas) {
        final itemId = ta.itemId;
        if (itemId == null || itemId.isEmpty) continue;
        final item = pack.items[itemId];
        if (item == null || item.level != CefrLevel.a1) continue;
        if (!TownA1Layer.isItemMetInProgress(progress, item) &&
            TownA1Layer.isItemUnlockedForLevel(
              item: item,
              snapshot: snapshot,
              pack: pack,
              progress: progress,
              unlockedStages: unlockedStages,
            )) {
          return false;
        }
      }
    }
    return true;
  }

  /// Selects an `event == 'need_cue'` rule matching [need] for [speaker].
  static TownDialogueRule? selectNeedCueRule({
    required TownPack pack,
    required TownNpc speaker,
    required NeedArea need,
    String? buildingId,
    Set<String>? unrecordedClipIds,
  }) {
    TownDialogueRule? best;
    var bestScore = -1;

    for (final rule in pack.dialogueRules) {
      if (rule.dueWordSlot != null || rule.template.contains('{')) continue;
      final c = rule.criteria;
      if (c['event'] != 'need_cue') continue;
      if (c['activeNeed'] != need.name) continue;
      if (!_matchesSpeakerOrRole(c, speaker)) continue;

      final ruleBuilding = c['building'];
      if (ruleBuilding is String && ruleBuilding.isNotEmpty) {
        if (buildingId == null || ruleBuilding != buildingId) continue;
      }

      var score = c['speaker'] == speaker.id ? 8 : 2;
      if (buildingId != null && ruleBuilding == buildingId) score += 4;
      if (c['level'] == CefrLevel.a1.name) score += 4;
      if (isClipRecorded(
        pack,
        rule.clipId,
        unrecordedClipIds: unrecordedClipIds,
      )) {
        score += 6;
      }
      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  /// Selects a feedback rule (`speech_accepted`, `wrong_item`,
  /// `speech_missed`, or `unrecognized`) for [speaker].
  static TownDialogueRule? selectFeedbackRule({
    required TownPack pack,
    required TownNpc speaker,
    required String event,
    Set<String>? unrecordedClipIds,
  }) {
    TownDialogueRule? best;
    var bestScore = -1;

    for (final rule in pack.dialogueRules) {
      final c = rule.criteria;
      if (c['event'] != event) continue;
      if (!_matchesSpeakerOrRole(c, speaker)) continue;

      var score = c['speaker'] == speaker.id ? 8 : 2;
      if (c['level'] == CefrLevel.a1.name) score += 4;
      if (isClipRecorded(
        pack,
        rule.clipId,
        unrecordedClipIds: unrecordedClipIds,
      )) {
        score += 6;
      }
      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  /// Resolves an introductory modeling line and playable clip for [targetItem].
  static ({String text, String? clipId}) resolveIntroduceLine({
    required TownPack pack,
    required TownNpc speaker,
    required TownItem targetItem,
    TownRoomLayout? room,
    Set<String>? unrecordedClipIds,
  }) {
    TownDialogueRule? bestRule;
    String? bestText;
    var bestScore = -1;

    for (final rule in pack.dialogueRules) {
      final c = rule.criteria;
      if (c['event'] != 'intro') continue;
      if (!_matchesSpeakerOrRole(c, speaker)) continue;

      final ruleBuilding = c['building'];
      if (ruleBuilding is String && ruleBuilding.isNotEmpty) {
        if (room == null || ruleBuilding != room.buildingId) continue;
      }

      final ruleItemId = c['itemId'];
      if (ruleItemId is String && ruleItemId.isNotEmpty) {
        if (ruleItemId != targetItem.id) continue;
      }

      var tagSpecificity = 0;
      final ruleItemTags = c['itemTags'];
      if (ruleItemTags is List) {
        if (!ruleItemTags.every(
          (t) => t is String && targetItem.tags.contains(t),
        )) {
          continue;
        }
        tagSpecificity += ruleItemTags.length;
      } else if (ruleItemTags is String && ruleItemTags.isNotEmpty) {
        if (!targetItem.tags.contains(ruleItemTags)) continue;
        tagSpecificity += 1;
      }
      final ruleItemTag = c['itemTag'];
      if (ruleItemTag is String && ruleItemTag.isNotEmpty) {
        if (!targetItem.tags.contains(ruleItemTag)) continue;
        tagSpecificity += 1;
      }

      final rawLevel = c['level'];
      if (rawLevel is String && rawLevel.trim().isNotEmpty) {
        final ruleLevel = _parseLevel(rawLevel);
        if (ruleLevel == null || ruleLevel.index > targetItem.level.index) {
          continue;
        }
      }

      var score = 0;
      if (ruleItemId is String && ruleItemId == targetItem.id) score += 10;
      if (c['speaker'] == speaker.id) score += 8;
      if (isClipRecorded(
        pack,
        rule.clipId,
        unrecordedClipIds: unrecordedClipIds,
      )) {
        score += 6;
      }
      if (room != null && ruleBuilding == room.buildingId) score += 4;
      score += tagSpecificity;
      if (score <= bestScore) continue;

      final rendered = TownA1Layer.renderDialogueTemplate(
        pack: pack,
        template: rule.template,
        targetItem: targetItem,
        dueWordSlot: rule.dueWordSlot,
        speaker: speaker,
        room: room,
      );
      if (rendered == null) continue;

      bestScore = score;
      bestRule = rule;
      bestText = rendered;
    }

    final clipId = preferredClipId(
      pack,
      ruleClipId: bestRule?.clipId,
      item: targetItem,
      unrecordedClipIds: unrecordedClipIds,
    );
    final fallbackText =
        _nonEmpty(targetItem.forms['singular']) ?? targetItem.lemma;
    return (text: bestText ?? fallbackText, clipId: clipId);
  }

  /// Selects an `event == 'scene_beat'` rule for [room], preferring [speaker]
  /// and recorded clips.
  static TownDialogueRule? selectSceneBeatRule({
    required TownPack pack,
    required TownNpc speaker,
    required TownRoomLayout room,
    Set<String>? unrecordedClipIds,
  }) {
    TownDialogueRule? best;
    var bestScore = -1;

    for (final rule in pack.dialogueRules) {
      final c = rule.criteria;
      if (c['event'] != 'scene_beat') continue;
      if (c['room'] != room.id) continue;
      if (rule.dueWordSlot != null) continue;

      final ruleSpeaker = c['speaker'];
      final ruleRole = c['role'];
      final exactSpeaker = ruleSpeaker == speaker.id;
      final roleMatch = ruleSpeaker == null && ruleRole == speaker.role;
      final unspecifiedSpeaker = ruleSpeaker == null && ruleRole == null;
      if (!exactSpeaker && !roleMatch && !unspecifiedSpeaker) continue;

      var score = exactSpeaker ? 8 : (roleMatch ? 3 : 1);
      if (isClipRecorded(
        pack,
        rule.clipId,
        unrecordedClipIds: unrecordedClipIds,
      )) {
        score += 6;
      }
      if (c['level'] == CefrLevel.a1.name) score += 2;
      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  /// Finds the first doorway ID in [layout] along the shortest BFS path to any
  /// room in [targetRoomIds], returning `null` if already in a target room and
  /// falling back to a `townMap` doorway if unreachable via inter-room doors.
  ///
  /// When [unlockedRoomIds] is provided, only neighbor rooms in
  /// [unlockedRoomIds] (or `layout.id`) are traversed.
  static String? doorwayTowardRooms({
    required TownPack pack,
    required TownRoomLayout layout,
    required Set<String> targetRoomIds,
    Set<String>? unlockedRoomIds,
  }) {
    if (targetRoomIds.isEmpty || targetRoomIds.contains(layout.id)) return null;
    if (layout.doorways.isEmpty) return null;

    bool isRoomAllowed(String roomId) =>
        unlockedRoomIds == null ||
        roomId == layout.id ||
        unlockedRoomIds.contains(roomId);

    final visited = <String>{layout.id};
    final queue = <({String roomId, String firstDoorwayId})>[];
    for (final d in layout.doorways) {
      if (d.targetKind == TownDoorwayTargetKind.room &&
          d.targetRoomId != null &&
          d.targetRoomId!.isNotEmpty) {
        final nextRoomId = d.targetRoomId!;
        if (!isRoomAllowed(nextRoomId)) continue;
        if (targetRoomIds.contains(nextRoomId)) {
          return d.id;
        }
        if (visited.add(nextRoomId)) {
          queue.add((roomId: nextRoomId, firstDoorwayId: d.id));
        }
      }
    }

    var head = 0;
    while (head < queue.length) {
      final current = queue[head++];
      final room = pack.rooms[current.roomId];
      if (room == null) continue;
      for (final d in room.doorways) {
        if (d.targetKind != TownDoorwayTargetKind.room ||
            d.targetRoomId == null ||
            d.targetRoomId!.isEmpty) {
          continue;
        }
        final nextRoomId = d.targetRoomId!;
        if (!isRoomAllowed(nextRoomId)) continue;
        if (targetRoomIds.contains(nextRoomId)) {
          return current.firstDoorwayId;
        }
        if (visited.add(nextRoomId)) {
          queue.add((
            roomId: nextRoomId,
            firstDoorwayId: current.firstDoorwayId,
          ));
        }
      }
    }

    for (final d in layout.doorways) {
      if (d.targetKind == TownDoorwayTargetKind.townMap) {
        return d.id;
      }
    }
    return null;
  }

  /// Resolves the doorway ID in [layout] guiding the learner toward [activeNeed]
  /// or the next A1 progression room when [activeNeed] is `null`.
  static String? doorwayForNeedOrNextRoom({
    required TownPack pack,
    required TownRoomLayout layout,
    required ProgressStore progress,
    NeedArea? activeNeed,
  }) {
    if (layout.doorways.isEmpty) return null;

    String? doorwayTo(String roomId) {
      for (final d in layout.doorways) {
        if (d.targetKind == TownDoorwayTargetKind.room &&
            d.targetRoomId == roomId) {
          return d.id;
        }
      }
      return null;
    }

    String? townMapDoorway() {
      for (final d in layout.doorways) {
        if (d.targetKind == TownDoorwayTargetKind.townMap) {
          return d.id;
        }
      }
      return null;
    }

    bool roomHasUnmetA1Items(String roomId) {
      final room = pack.rooms[roomId];
      if (room == null) return false;
      return orderedRoomCurriculumItems(
        pack: pack,
        layout: room,
      ).any((item) => !TownA1Layer.isItemMetInProgress(progress, item));
    }

    switch (activeNeed) {
      case NeedArea.hungry:
        if (layout.id == 'family_house_kitchen' ||
            layout.id == 'colmado_interior') {
          return null;
        }
        return doorwayTo('family_house_kitchen') ??
            doorwayTo('family_house_living') ??
            townMapDoorway();
      case NeedArea.tired:
        if (layout.id == 'family_house_bedroom') return null;
        return doorwayTo('family_house_bedroom') ??
            doorwayTo('family_house_living') ??
            townMapDoorway();
      case NeedArea.messyHome:
        if (layout.id == 'family_house_living' ||
            layout.id == 'family_house_kitchen') {
          return null;
        }
        return doorwayTo('family_house_living') ?? townMapDoorway();
      case NeedArea.lonely:
        if (layout.id == 'family_house_patio' || layout.id == 'plaza_square') {
          return null;
        }
        return doorwayTo('family_house_patio') ??
            doorwayTo('family_house_living') ??
            townMapDoorway();
      case NeedArea.bills:
        return townMapDoorway();
      case null:
        if (layout.id == 'family_house_front') {
          if (roomHasUnmetA1Items('family_house_living') ||
              roomHasUnmetA1Items('family_house_patio') ||
              roomHasUnmetA1Items('family_house_kitchen')) {
            return doorwayTo('family_house_living') ?? townMapDoorway();
          }
          return townMapDoorway() ?? doorwayTo('family_house_living');
        }
        if (layout.id == 'family_house_living') {
          if (roomHasUnmetA1Items('family_house_patio')) {
            return doorwayTo('family_house_patio');
          }
          if (roomHasUnmetA1Items('family_house_kitchen')) {
            return doorwayTo('family_house_kitchen');
          }
          return doorwayTo('family_house_front');
        }
        if (layout.id == 'family_house_patio' ||
            layout.id == 'family_house_kitchen' ||
            layout.id == 'family_house_bedroom' ||
            layout.id == 'family_house_bathroom') {
          return doorwayTo('family_house_living');
        }
        return townMapDoorway() ?? layout.doorways.first.id;
    }
  }

  /// First room item in [layout] matching [need] (or the bed in bedroom when
  /// [need] is [NeedArea.tired]).
  static TownItem? needItemInRoom({
    required TownPack pack,
    required TownRoomLayout layout,
    required NeedArea need,
  }) {
    for (final ta in layout.touchAreas) {
      final itemId = ta.itemId;
      if (itemId == null) continue;
      final item = pack.items[itemId];
      if (item != null && item.area == need) return item;
    }
    if (need == NeedArea.tired && layout.id == 'family_house_bedroom') {
      for (final ta in layout.touchAreas) {
        final itemId = ta.itemId;
        if (itemId == null) continue;
        final item = pack.items[itemId];
        if (item != null &&
            (item.id == 'item_bed' || item.tags.contains('bed'))) {
          return item;
        }
      }
    }
    return null;
  }

  /// Builds the initial greeting / guidance beat when entering [layout] in A1
  /// Kid mode, returning `null` if [pack] provides no usable text.
  static TownA1GuidanceBeat? buildRoomEntryBeat({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownNpc companion,
    required ProgressStore progress,
    required Set<String> introducedItemIds,
    Set<String>? unrecordedClipIds,
    int? nowMs,
    Set<String> localRecheckIds = const {},
  }) {
    var topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    if (topNeed == null && snapshot.slumpTier != SlumpTier.none) {
      topNeed = NeedArea.tired;
    }

    ({TownItem item, Skill skill})? inRoomDueItem({NeedArea? preferredArea}) {
      final recheck = TownA1Layer.nextSessionRecheckItem(
        pack: pack,
        progress: progress,
        localRecheckIds: localRecheckIds,
        snapshot: snapshot,
        currentRoomId: layout.id,
        preferredArea: preferredArea,
        inRoomOnly: true,
      );
      if (recheck != null &&
          (preferredArea == null || recheck.item.area == preferredArea)) {
        return (item: recheck.item, skill: Skill.ear);
      }
      if (nowMs != null) {
        final due = TownA1Layer.nextDueReview(
          pack: pack,
          progress: progress,
          nowMs: nowMs,
          learnerLevel: snapshot.learnerLevel,
          snapshot: snapshot,
          currentRoomId: layout.id,
          preferredArea: preferredArea,
          inRoomOnly: true,
        );
        if (due != null &&
            (preferredArea == null || due.item.area == preferredArea)) {
          return (item: due.item, skill: due.skill);
        }
        if (recheck != null) return (item: recheck.item, skill: Skill.ear);
        if (due != null) return (item: due.item, skill: due.skill);
        return null;
      }
      return recheck != null ? (item: recheck.item, skill: Skill.ear) : null;
    }

    if (topNeed != null) {
      final rule =
          selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: topNeed,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: unrecordedClipIds,
          ) ??
          TownA1Layer.selectGreetingRule(
            pack: pack,
            npc: companion,
            timeBlock: snapshot.timeBlock,
            buildingId: snapshot.currentBuildingId,
            learnerLevel: snapshot.learnerLevel,
            unrecordedClipIds: unrecordedClipIds,
          );
      final text = _nonEmpty(rule?.template);
      if (text == null) return null;
      final targetDoorwayId = doorwayForNeedOrNextRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        activeNeed: topNeed,
      );
      final dueNeedItem = targetDoorwayId == null
          ? inRoomDueItem(preferredArea: topNeed)?.item
          : null;
      final targetItemId = targetDoorwayId == null
          ? (dueNeedItem?.area == topNeed
                ? dueNeedItem!.id
                : needItemInRoom(
                        pack: pack,
                        layout: layout,
                        need: topNeed,
                      )?.id ??
                      dueNeedItem?.id)
          : null;
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: text,
        clipId: _nonEmpty(rule?.clipId),
        targetItemId: targetItemId,
        targetDoorwayId: targetDoorwayId,
        activeNeed: topNeed,
        isRoomGreeting: true,
      );
    }

    final greetRule =
        TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: companion,
          timeBlock: snapshot.timeBlock,
          buildingId: snapshot.currentBuildingId,
          learnerLevel: snapshot.learnerLevel,
          unrecordedClipIds: unrecordedClipIds,
        ) ??
        selectSceneBeatRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
        ) ??
        TownA1Layer.selectWarmPokeRule(pack: pack, companion: companion);
    final text = _nonEmpty(greetRule?.template);
    if (text == null) return null;
    final clipId = _nonEmpty(greetRule?.clipId);

    final inRoomDue = inRoomDueItem();
    if (inRoomDue != null) {
      return TownA1GuidanceBeat(
        mode: inRoomDue.skill == Skill.mouth
            ? TownA1TeachingMode.sayItBack
            : TownA1TeachingMode.pointAndFind,
        text: text,
        clipId: clipId,
        targetItemId: inRoomDue.item.id,
        isRoomGreeting: true,
      );
    }

    final nextItem = nextUnmetRoomItem(
      pack: pack,
      layout: layout,
      progress: progress,
      introducedItemIds: introducedItemIds,
      preferUnintroduced: true,
      avoidDoorwayOverlap: true,
    );
    if (nextItem != null) {
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.introduce,
        text: text,
        clipId: clipId,
        targetItemId: nextItem.id,
        isRoomGreeting: true,
      );
    }

    final nextDoorway = doorwayForNeedOrNextRoom(
      pack: pack,
      layout: layout,
      progress: progress,
      activeNeed: null,
    );
    return TownA1GuidanceBeat(
      mode: TownA1TeachingMode.needGuidance,
      text: text,
      clipId: clipId,
      targetDoorwayId: nextDoorway,
      isRoomGreeting: true,
    );
  }

  /// Builds a Mode 1 Introduce & Model beat for [targetItem] in [layout].
  static TownA1GuidanceBeat buildIntroduceBeat({
    required TownPack pack,
    required TownNpc companion,
    required TownRoomLayout layout,
    required TownItem targetItem,
    Set<String>? unrecordedClipIds,
  }) {
    final line = resolveIntroduceLine(
      pack: pack,
      speaker: companion,
      targetItem: targetItem,
      room: layout,
      unrecordedClipIds: unrecordedClipIds,
    );
    return TownA1GuidanceBeat(
      mode: TownA1TeachingMode.introduce,
      text: line.text,
      clipId: line.clipId,
      targetItemId: targetItem.id,
      isRoomGreeting: false,
    );
  }

  /// Builds a Mode 4 need-driven or next-room progression guidance beat.
  static TownA1GuidanceBeat? buildNeedOrNextRoomBeat({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownNpc companion,
    required ProgressStore progress,
    Set<String>? unrecordedClipIds,
  }) {
    var topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    if (topNeed == null && snapshot.slumpTier != SlumpTier.none) {
      topNeed = NeedArea.tired;
    }
    if (topNeed == null &&
        snapshot.timeBlock == TownTimeBlock.night &&
        nextUnmetRoomItem(pack: pack, layout: layout, progress: progress) ==
            null) {
      topNeed = NeedArea.tired;
    }

    if (topNeed != null) {
      final rule =
          selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: topNeed,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: unrecordedClipIds,
          ) ??
          selectSceneBeatRule(
            pack: pack,
            speaker: companion,
            room: layout,
            unrecordedClipIds: unrecordedClipIds,
          ) ??
          TownA1Layer.selectGreetingRule(
            pack: pack,
            npc: companion,
            timeBlock: snapshot.timeBlock,
            buildingId: snapshot.currentBuildingId,
            learnerLevel: snapshot.learnerLevel,
            unrecordedClipIds: unrecordedClipIds,
          ) ??
          TownA1Layer.selectWarmPokeRule(pack: pack, companion: companion);
      final text = _nonEmpty(rule?.template);
      if (text == null) return null;
      final doorwayId = doorwayForNeedOrNextRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        activeNeed: topNeed,
      );
      final item = doorwayId == null
          ? needItemInRoom(pack: pack, layout: layout, need: topNeed)
          : null;
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: text,
        clipId: _nonEmpty(rule?.clipId),
        targetItemId: item?.id,
        targetDoorwayId: doorwayId,
        activeNeed: topNeed,
        isRoomGreeting: false,
      );
    }

    final rule =
        selectSceneBeatRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
        ) ??
        TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: companion,
          timeBlock: snapshot.timeBlock,
          buildingId: snapshot.currentBuildingId,
          learnerLevel: snapshot.learnerLevel,
          unrecordedClipIds: unrecordedClipIds,
        ) ??
        TownA1Layer.selectWarmPokeRule(pack: pack, companion: companion);
    final text = _nonEmpty(rule?.template);
    if (text == null) return null;
    final doorwayId = doorwayForNeedOrNextRoom(
      pack: pack,
      layout: layout,
      progress: progress,
      activeNeed: null,
    );
    return TownA1GuidanceBeat(
      mode: TownA1TeachingMode.needGuidance,
      text: text,
      clipId: _nonEmpty(rule?.clipId),
      targetDoorwayId: doorwayId,
      isRoomGreeting: false,
    );
  }

  static bool _matchesSpeakerOrRole(
    Map<String, Object?> criteria,
    TownNpc speaker,
  ) {
    final ruleSpeaker = criteria['speaker'];
    final ruleRole = criteria['role'];
    if (ruleSpeaker is String && ruleSpeaker.isNotEmpty) {
      return ruleSpeaker == speaker.id;
    }
    if (ruleRole is String && ruleRole.isNotEmpty) {
      return ruleRole == speaker.role;
    }
    return false;
  }

  static CefrLevel? _parseLevel(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final level in CefrLevel.values) {
      if (level.name == norm) return level;
    }
    return null;
  }

  static String? _nonEmpty(String? value) =>
      value != null && value.trim().isNotEmpty ? value.trim() : null;
}
