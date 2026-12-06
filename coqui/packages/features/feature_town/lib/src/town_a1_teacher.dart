import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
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
    this.introducesComeVerb = false,
    this.isWordModeled = false,
  });

  final TownA1TeachingMode mode;
  final String text;
  final String? clipId;
  final String? targetItemId;
  final String? targetDoorwayId;
  final NeedArea? activeNeed;
  final bool isRoomGreeting;
  final bool introducesComeVerb;
  final bool isWordModeled;
}

/// Pure-Dart, language-agnostic A1 teacher orchestrating room curriculum
/// introduction, point-and-find, say-it-back, and need-driven room guidance.
abstract final class TownA1Teacher {
  static final Expando<Map<String, bool>> _manifestRecordedCache =
      Expando<Map<String, bool>>('townPackManifestRecorded');
  static final RegExp _trailingIntRe = RegExp(r'(\d+)$');
  static final RegExp _whitespaceRe = RegExp(r'\s+');

  static const Set<String> _nonPropPrefixes = {
    'phrase_',
    'verb_',
    'adj_',
    'adv_',
    'vform_',
    'num_',
    'pron_',
    'prep_',
    'conj_',
    'interj_',
  };

  static const Set<String> _abstractItemIds = {
    'item_morning',
    'item_afternoon',
    'item_evening',
    'item_night',
    'item_day',
    'item_week',
    'item_month',
    'item_year',
    'item_birthday',
    'item_time',
    'item_today',
    'item_tomorrow',
    'item_yesterday',
    'item_weather',
    'item_wind',
    'item_rain',
    'item_electricity',
  };

  static const Set<String> _nonPropTags = {
    'abstract',
    'non_prop',
    'time',
    'quest_lookup',
  };

  static Map<String, bool> _packManifestRecordedMap(TownPack pack) {
    final cached = _manifestRecordedCache[pack];
    if (cached != null) return cached;
    final map = <String, bool>{};
    try {
      final rawManifest = (pack as dynamic).audioManifest;
      if (rawManifest is Map) {
        for (final entry in rawManifest.entries) {
          final key = entry.key.toString().trim();
          if (key.isEmpty) continue;
          final val = entry.value;
          var recorded = false;
          if (val is Map) {
            final meta = val['metadata'];
            if (meta is Map) {
              recorded = meta['recorded'] == true;
            } else {
              recorded = val['recorded'] == true;
            }
          } else if (val != null) {
            try {
              final meta = (val as dynamic).metadata;
              if (meta is Map) {
                recorded = meta['recorded'] == true;
              }
            } on NoSuchMethodError catch (_) {}
          }
          map[key] = recorded;
        }
      }
    } on NoSuchMethodError catch (_) {
      // TownPack implementation does not expose audioManifest yet.
    }
    _manifestRecordedCache[pack] = map;
    return map;
  }

  /// Returns all clip IDs in [pack]'s `audioManifest` whose
  /// `metadata['recorded']` is not `true`.
  static Set<String> unrecordedManifestClipIds(TownPack pack) => {
    for (final entry in _packManifestRecordedMap(pack).entries)
      if (!entry.value) entry.key,
  };

  /// Returns `true` when [clipId] is non-empty, not in [unrecordedClipIds],
  /// and marked recorded in [recordedClipIds] or [pack]'s manifest when
  /// available.
  static bool isClipRecorded(
    TownPack pack,
    String? clipId, {
    Set<String>? unrecordedClipIds,
    Set<String>? recordedClipIds,
  }) {
    if (clipId == null || clipId.trim().isEmpty) return false;
    final trimmed = clipId.trim();
    if (unrecordedClipIds != null && unrecordedClipIds.contains(trimmed)) {
      return false;
    }
    if (recordedClipIds != null) {
      return recordedClipIds.contains(trimmed);
    }
    final manifestMap = _packManifestRecordedMap(pack);
    if (manifestMap.isNotEmpty) {
      return manifestMap[trimmed] == true;
    }
    return true;
  }

  /// Language-agnostic spoken display label for [item], combining its
  /// `article` and `singular` form when both exist.
  static String spokenItemLabel(TownItem item) {
    final article = _nonEmpty(item.forms['article']);
    final singular = _nonEmpty(item.forms['singular']);
    if (article != null && singular != null) {
      if (singular.toLowerCase().startsWith('${article.toLowerCase()} ')) {
        return singular;
      }
      return '$article $singular';
    }
    return singular ?? item.lemma;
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

  /// Returns `true` if [item] is an abstract or non-physical-prop item that
  /// should never be asked as a physical point-and-find target.
  static bool isAbstractOrNonPropItem(TownItem item) {
    if (_abstractItemIds.contains(item.id)) return true;
    for (final prefix in _nonPropPrefixes) {
      if (item.id.startsWith(prefix)) return true;
    }
    for (final tag in item.tags) {
      if (_nonPropTags.contains(tag)) return true;
    }
    return false;
  }

  /// Returns `true` if [area] is ambiguously overlapped by another touch area
  /// belonging to a different item in [layout].
  static bool touchAreaIsAmbiguouslyOverlapped(
    TownTouchArea area,
    TownRoomLayout layout,
  ) {
    final areaSize = area.w * area.h;
    if (areaSize <= 0) return false;
    final cx1 = area.x + area.w / 2;
    final cy1 = area.y + area.h / 2;
    for (final other in layout.touchAreas) {
      if (other.id == area.id) continue;
      if (other.itemId == null ||
          other.itemId!.isEmpty ||
          other.itemId == area.itemId) {
        continue;
      }
      final otherSize = other.w * other.h;
      if (otherSize <= 0) continue;
      final cx2 = other.x + other.w / 2;
      final cy2 = other.y + other.h / 2;
      final dist = math.sqrt(
        (cx1 - cx2) * (cx1 - cx2) + (cy1 - cy2) * (cy1 - cy2),
      );
      if (dist < 8.0) return true;
      final ix = math.max(area.x, other.x);
      final iy = math.max(area.y, other.y);
      final ix2 = math.min(area.x + area.w, other.x + other.w);
      final iy2 = math.min(area.y + area.h, other.y + other.h);
      if (ix2 <= ix || iy2 <= iy) continue;
      final inter = (ix2 - ix) * (iy2 - iy);
      final union = areaSize + otherSize - inter;
      if (union > 0 && inter / union >= 0.80) return true;
      if (inter / areaSize >= 0.90 && otherSize <= areaSize) return true;
    }
    return false;
  }

  /// Returns `true` when [item] is a concrete physical prop in [layout] with
  /// at least one unambiguous, non-doorway-overlapping touch area.
  static bool isAskablePhysicalProp({
    required TownItem item,
    required TownRoomLayout layout,
  }) {
    if (isAbstractOrNonPropItem(item)) return false;
    return layout.touchAreas.any(
      (ta) =>
          ta.itemId == item.id &&
          !touchAreaOverlapsDoorway(ta, layout) &&
          !touchAreaIsAmbiguouslyOverlapped(ta, layout),
    );
  }

  /// Ordered A1 physical props in [layout] eligible for point-and-find and
  /// introduction.
  static List<TownItem> askableRoomProps({
    required TownPack pack,
    required TownRoomLayout layout,
  }) => [
    for (final item in orderedRoomCurriculumItems(pack: pack, layout: layout))
      if (isAskablePhysicalProp(item: item, layout: layout)) item,
  ];

  /// Highest unlocked A1 stage `orderIndex` for [progress] (defaults to `0`).
  static int activeA1StageOrder({
    required TownPack pack,
    required ProgressStore progress,
  }) {
    final stages = TownA1Layer.extractStages(pack);
    if (stages.isEmpty) return 0;
    final unlocked = TownA1Layer.computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
    );
    var highest = 0;
    for (final stage in stages) {
      if (unlocked.contains(stage.id) && stage.orderIndex > highest) {
        highest = stage.orderIndex;
      }
    }
    return highest;
  }

  static int? _parseStageOrder(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) {
      final trimmed = raw.trim();
      final direct = int.tryParse(trimmed);
      if (direct != null) return direct;
      final match = _trailingIntRe.firstMatch(trimmed);
      if (match != null) {
        final oneBased = int.parse(match.group(1)!);
        return oneBased > 0 ? oneBased - 1 : 0;
      }
    }
    return null;
  }

  static int _wordCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(_whitespaceRe).where((w) => w.isNotEmpty).length;
  }

  /// Filters [rules] for stage-appropriate length: at A1-1 / A1-2
  /// (`activeStageOrder <= 1`), skips future-stage `a1Stage` rules and prefers
  /// short toddler lines (`<= toddlerMaxWords`), falling back to shortest-first
  /// when no candidate is short enough.
  static List<TownDialogueRule> filterForStageLength(
    List<TownDialogueRule> rules, {
    required int activeStageOrder,
    int toddlerMaxWords = 6,
  }) {
    if (rules.isEmpty) return const [];
    if (activeStageOrder >= 2) {
      return [
        for (final r in rules)
          if ((_parseStageOrder(r.criteria['a1Stage']) ?? 0) <=
              activeStageOrder)
            r,
      ];
    }
    final stageFiltered = <TownDialogueRule>[];
    for (final r in rules) {
      final ruleStage = _parseStageOrder(r.criteria['a1Stage']);
      if (ruleStage != null && ruleStage > activeStageOrder) continue;
      stageFiltered.add(r);
    }
    final base = stageFiltered.isNotEmpty ? stageFiltered : rules;
    final shortOnes = [
      for (final r in base)
        if (_wordCount(r.template) <= toddlerMaxWords) r,
    ];
    if (shortOnes.isNotEmpty) return shortOnes;
    final sorted = List<TownDialogueRule>.of(
      base,
    )..sort((a, b) => _wordCount(a.template).compareTo(_wordCount(b.template)));
    return sorted;
  }

  /// Computes a picture-space stand spot beside [itemId] in [layout] so the
  /// companion stands right beside the prop without covering its center.
  static TownPoint? companionStandSpotForProp({
    required TownRoomLayout layout,
    required String itemId,
    TownPoint? referencePos,
  }) {
    TownTouchArea? targetArea;
    for (final ta in layout.touchAreas) {
      if (ta.itemId != itemId) continue;
      if (!touchAreaOverlapsDoorway(ta, layout) &&
          !touchAreaIsAmbiguouslyOverlapped(ta, layout)) {
        targetArea = ta;
        break;
      }
      targetArea ??= ta;
    }
    if (targetArea == null) return null;

    final cx = targetArea.x + targetArea.w / 2;
    final offset = math.max(targetArea.w / 2 + 12.0, 18.0);
    final minX = 24.0;
    final maxX = math.max(minX, layout.sizeW - 24.0);
    final leftX = cx - offset;
    final rightX = cx + offset;
    final leftFits = leftX >= minX;
    final rightFits = rightX <= maxX;

    double chosenX;
    if (leftFits && rightFits) {
      if (referencePos != null) {
        chosenX =
            (referencePos.x - leftX).abs() <= (referencePos.x - rightX).abs()
            ? leftX
            : rightX;
      } else {
        chosenX = leftX;
      }
    } else if (rightFits) {
      chosenX = rightX;
    } else if (leftFits) {
      chosenX = leftX;
    } else {
      chosenX = cx.clamp(minX, maxX);
    }

    final maxY = math.max(18.0, layout.sizeH - 18.0);
    final belowY = targetArea.y + targetArea.h + 10.0;
    final chosenY = belowY <= maxY
        ? belowY
        : math.min(maxY, targetArea.y + targetArea.h * 0.7);
    return (x: chosenX, y: chosenY);
  }

  /// Computes a picture-space stand spot beside [doorwayId] in [layout].
  static TownPoint? companionStandSpotForDoorway({
    required TownRoomLayout layout,
    required String doorwayId,
  }) {
    TownRoomDoorway? doorway;
    for (final d in layout.doorways) {
      if (d.id == doorwayId) {
        doorway = d;
        break;
      }
    }
    if (doorway == null) return null;

    final cx = doorway.x + doorway.w / 2;
    final sideOffset = doorway.w / 2 + 14.0;
    final minX = 24.0;
    final maxX = math.max(minX, layout.sizeW - 24.0);
    final x = (cx + sideOffset <= maxX)
        ? (cx + sideOffset)
        : math.max(minX, cx - sideOffset);

    final y = (doorway.y + doorway.h >= layout.sizeH - 16.0)
        ? math.max(24.0, doorway.y - 8.0)
        : math.min(
            math.max(24.0, layout.sizeH - 24.0),
            doorway.y + doorway.h + 6.0,
          );
    return (x: x, y: y);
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
      if (item == null ||
          item.level != CefrLevel.a1 ||
          item.tags.contains('quest_lookup')) {
        continue;
      }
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
    bool askableOnly = true,
  }) {
    bool isEligibleTouchArea(TownTouchArea ta, String itemId) =>
        ta.itemId == itemId &&
        (!askableOnly || !touchAreaIsAmbiguouslyOverlapped(ta, layout));

    final unmet = [
      for (final item in orderedRoomCurriculumItems(pack: pack, layout: layout))
        if (!TownA1Layer.isItemMetInProgress(progress, item) &&
            (!askableOnly ||
                (!isAbstractOrNonPropItem(item) &&
                    layout.touchAreas.any(
                      (ta) => isEligibleTouchArea(ta, item.id),
                    ))))
          item,
    ];
    if (unmet.isEmpty) return null;

    var pool = unmet;
    if (avoidDoorwayOverlap) {
      final nonDoorway = [
        for (final item in unmet)
          if (layout.touchAreas.any(
            (ta) =>
                isEligibleTouchArea(ta, item.id) &&
                !touchAreaOverlapsDoorway(ta, layout),
          ))
            item,
      ];
      if (askableOnly) {
        pool = nonDoorway;
        if (pool.isEmpty) return null;
      } else if (nonDoorway.isNotEmpty) {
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

  /// All item IDs that satisfy [isAskablePhysicalProp] in at least one room of
  /// [pack].
  static Set<String> allAskableRoomPropItemIds(TownPack pack) => {
    for (final r in pack.rooms.values)
      for (final ta in r.touchAreas)
        if (ta.itemId != null &&
            ta.itemId!.isNotEmpty &&
            pack.items[ta.itemId!] != null &&
            isAskablePhysicalProp(item: pack.items[ta.itemId!]!, layout: r))
          ta.itemId!,
  };

  /// First unmet, unlocked A1 curriculum item not tied to any askable physical
  /// room prop in [pack], preferring stages containing [layout] and
  /// unintroduced items when [preferUnintroduced] is `true`.
  ///
  /// When no non-prop items remain and every unlocked room's unlocked askable
  /// A1 props are already met, falls back to [TownA1Layer.nextExtraIntroBatch]
  /// so unreachable-room stage items remain learnable.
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
    final askablePropIds = allAskableRoomPropItemIds(pack);

    bool isEligibleNonProp(TownItem item) =>
        item.level == CefrLevel.a1 &&
        !item.tags.contains('quest_lookup') &&
        !askablePropIds.contains(item.id) &&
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
        if (!isAskablePhysicalProp(item: item, layout: room)) continue;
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
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final matches = <({TownDialogueRule rule, int score, bool hasClip})>[];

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

      final hasClip = _nonEmpty(rule.clipId) != null;
      if (hasClip &&
          !isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
        continue;
      }

      var score = c['speaker'] == speaker.id ? 8 : 2;
      if (buildingId != null && ruleBuilding == buildingId) score += 4;
      if (c['level'] == CefrLevel.a1.name) score += 4;
      if (hasClip) score += 6;
      matches.add((rule: rule, score: score, hasClip: hasClip));
    }
    if (matches.isEmpty) return null;
    final clipped = [
      for (final m in matches)
        if (m.hasClip) m,
    ];
    var pool = [
      for (final m in (clipped.isNotEmpty ? clipped : matches)) m.rule,
    ];
    if (activeStageOrder != null) {
      pool = filterForStageLength(pool, activeStageOrder: activeStageOrder);
    }
    if (pool.isEmpty) return null;
    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: 'need:${need.name}:${speaker.id}',
        candidates: pool,
        isTeachingLine: false,
      );
    }
    var best = matches.first;
    for (final m in matches.skip(1)) {
      if (m.score > best.score) best = m;
    }
    return best.rule;
  }

  /// Selects a feedback rule (`speech_accepted`/`cheer`, `wrong_item`/`retry`,
  /// `speech_missed`, or `unrecognized`) for [speaker].
  static TownDialogueRule? selectFeedbackRule({
    required TownPack pack,
    required TownNpc speaker,
    required String event,
    String? itemId,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final matches = <({TownDialogueRule rule, int score, bool hasClip})>[];

    bool matchesEvent(Object? ruleEvent) {
      if (ruleEvent == event) return true;
      if (event == 'speech_accepted' && ruleEvent == 'cheer') return true;
      if (event == 'wrong_item' && ruleEvent == 'retry') return true;
      return false;
    }

    for (final rule in pack.dialogueRules) {
      final c = rule.criteria;
      if (!matchesEvent(c['event'])) continue;
      if (!_matchesSpeakerOrRole(c, speaker)) continue;

      final ruleItemId = c['itemId'];
      if (ruleItemId is String &&
          ruleItemId.isNotEmpty &&
          ruleItemId != itemId) {
        continue;
      }

      final hasClip = _nonEmpty(rule.clipId) != null;
      if (hasClip &&
          !isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
        continue;
      }

      var score = c['speaker'] == speaker.id ? 8 : 2;
      if (itemId != null && ruleItemId == itemId) score += 4;
      if (c['level'] == CefrLevel.a1.name) score += 4;
      if (hasClip) score += 6;
      matches.add((rule: rule, score: score, hasClip: hasClip));
    }

    final clipped = [
      for (final m in matches)
        if (m.hasClip) m,
    ];
    var primaryPool = [
      for (final m in (clipped.isNotEmpty ? clipped : matches)) m.rule,
    ];
    if (activeStageOrder != null && primaryPool.isNotEmpty) {
      primaryPool = filterForStageLength(
        primaryPool,
        activeStageOrder: activeStageOrder,
      );
    }

    if (lineDeck != null) {
      if (event == 'speech_accepted' && primaryPool.length < 2) {
        final primaryNotRecent = primaryPool.any(
          (r) => !lineDeck.recentNormalizedLines.contains(
            TownA1LineDeck.normalizeText(r.template),
          ),
        );
        if (primaryPool.isNotEmpty && primaryNotRecent) {
          final picked = lineDeck.pickRule(
            poolKey: 'feedback:$event:${speaker.id}',
            candidates: primaryPool,
            isTeachingLine: false,
          );
          if (picked != null) return picked;
        }
        final cheerPokes = <TownDialogueRule>[];
        for (final rule in pack.dialogueRules) {
          if (rule.dueWordSlot != null || rule.template.contains('{')) {
            continue;
          }
          final c = rule.criteria;
          final ev = c['event'];
          if (ev != 'poke' && ev != 'warm_poke') continue;
          if (c['kind'] == 'retry') continue;
          if (c['petName'] == true || c['dating'] == true) continue;
          if (!_matchesSpeakerOrRole(c, speaker)) continue;
          if (_nonEmpty(rule.clipId) != null &&
              !isClipRecorded(
                pack,
                rule.clipId,
                unrecordedClipIds: unrecordedClipIds,
              )) {
            continue;
          }
          cheerPokes.add(rule);
        }
        var combined = <TownDialogueRule>[...primaryPool, ...cheerPokes];
        if (activeStageOrder != null && combined.isNotEmpty) {
          combined = filterForStageLength(
            combined,
            activeStageOrder: activeStageOrder,
          );
        }
        return lineDeck.pickRule(
          poolKey: 'feedback:$event:${speaker.id}',
          candidates: combined,
          isTeachingLine: false,
        );
      }
      if (primaryPool.isEmpty) return null;
      return lineDeck.pickRule(
        poolKey: 'feedback:$event:${speaker.id}',
        candidates: primaryPool,
        isTeachingLine: false,
      );
    }

    if (matches.isEmpty) return null;
    final pool = clipped.isNotEmpty ? clipped : matches;
    var best = pool.first;
    for (final m in pool.skip(1)) {
      if (m.score > best.score) best = m;
    }
    return best.rule;
  }

  /// Resolves an introductory modeling line and playable clip for [targetItem].
  static ({String text, String? clipId}) resolveIntroduceLine({
    required TownPack pack,
    required TownNpc speaker,
    required TownItem targetItem,
    TownRoomLayout? room,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final candidates =
        <
          ({TownDialogueRule rule, String rendered, int score, bool recorded})
        >[];

    for (final rule in pack.dialogueRules) {
      final c = rule.criteria;
      if (c['event'] != 'intro' && c['event'] != 'show') continue;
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

      final rendered = TownA1Layer.renderDialogueTemplate(
        pack: pack,
        template: rule.template,
        targetItem: targetItem,
        dueWordSlot: rule.dueWordSlot,
        speaker: speaker,
        room: room,
      );
      if (rendered == null) continue;

      final recorded = isClipRecorded(
        pack,
        rule.clipId,
        unrecordedClipIds: unrecordedClipIds,
      );
      var score = 0;
      if (ruleItemId is String && ruleItemId == targetItem.id) score += 10;
      if (c['speaker'] == speaker.id) score += 8;
      if (recorded) score += 6;
      if (room != null && ruleBuilding == room.buildingId) score += 4;
      score += tagSpecificity;

      candidates.add((
        rule: rule,
        rendered: rendered,
        score: score,
        recorded: recorded,
      ));
    }

    final recordedCandidates = [
      for (final c in candidates)
        if (c.recorded) c,
    ];

    TownDialogueRule? bestRule;
    String? bestText;
    if (recordedCandidates.isNotEmpty) {
      var pool = recordedCandidates;
      if (activeStageOrder != null) {
        final stageRules = filterForStageLength([
          for (final c in pool) c.rule,
        ], activeStageOrder: activeStageOrder).toSet();
        final filtered = [
          for (final c in pool)
            if (stageRules.contains(c.rule)) c,
        ];
        if (filtered.isNotEmpty) pool = filtered;
      }
      var topScore = pool.first.score;
      for (final c in pool.skip(1)) {
        if (c.score > topScore) topScore = c.score;
      }
      final topMatches = [
        for (final c in pool)
          if (c.score == topScore) c,
      ];
      if (lineDeck != null && topMatches.length > 1) {
        final renderedById = {
          for (final c in topMatches) c.rule.id: c.rendered,
        };
        final picked = lineDeck.pickRule(
          poolKey: 'intro:${targetItem.id}',
          candidates: [for (final c in topMatches) c.rule],
          isTeachingLine: true,
          renderText: (rule) => renderedById[rule.id] ?? rule.template,
          recordSelection: false,
        );
        if (picked != null) {
          bestRule = picked;
          bestText = renderedById[picked.id];
        }
      }
      if (bestRule == null) {
        bestRule = topMatches.first.rule;
        bestText = topMatches.first.rendered;
      }
      if (lineDeck != null && bestText != null && bestText.isNotEmpty) {
        lineDeck.recordSpoken(bestText, ruleId: bestRule.id);
      }
      return (text: bestText!, clipId: bestRule.clipId!.trim());
    }

    // No recorded intro rule matched: fall back to targetItem's single-word
    // clip if recorded, matching its spoken label so subtitle == voice.
    final itemClipId = _nonEmpty(targetItem.forms['clipId']);
    if (itemClipId != null &&
        isClipRecorded(
          pack,
          itemClipId,
          unrecordedClipIds: unrecordedClipIds,
        )) {
      final label = spokenItemLabel(targetItem);
      lineDeck?.recordSpoken(label);
      return (text: label, clipId: itemClipId);
    }

    // If a clip-less rule existed (synthetic packs without clipIds), honor it.
    for (final c in candidates) {
      if (_nonEmpty(c.rule.clipId) == null) {
        lineDeck?.recordSpoken(c.rendered, ruleId: c.rule.id);
        return (text: c.rendered, clipId: null);
      }
    }

    final fallbackLabel = spokenItemLabel(targetItem);
    lineDeck?.recordSpoken(fallbackLabel);
    return (text: fallbackLabel, clipId: null);
  }

  /// Selects an `event == 'scene_beat'` rule for [room], preferring [speaker]
  /// and recorded clips.
  static TownDialogueRule? selectSceneBeatRule({
    required TownPack pack,
    required TownNpc speaker,
    required TownRoomLayout room,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final matches = <({TownDialogueRule rule, int score, bool hasClip})>[];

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

      final hasClip = _nonEmpty(rule.clipId) != null;
      if (hasClip &&
          !isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
        continue;
      }

      var score = exactSpeaker ? 8 : (roleMatch ? 3 : 1);
      if (hasClip) score += 6;
      if (c['level'] == CefrLevel.a1.name) score += 2;
      matches.add((rule: rule, score: score, hasClip: hasClip));
    }

    if (matches.isEmpty) return null;
    final clipped = [
      for (final m in matches)
        if (m.hasClip) m,
    ];
    var pool = [
      for (final m in (clipped.isNotEmpty ? clipped : matches)) m.rule,
    ];
    if (activeStageOrder != null) {
      pool = filterForStageLength(pool, activeStageOrder: activeStageOrder);
    }
    if (pool.isEmpty) return null;
    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: 'scene_beat:${room.id}:${speaker.id}',
        candidates: pool,
        isTeachingLine: false,
      );
    }
    var best = matches.first;
    for (final m in matches.skip(1)) {
      if (m.score > best.score) best = m;
    }
    return best.rule;
  }

  /// Returns `true` when [rule] or [spokenText] actually introduces the
  /// pack's `verb_come_imp` item (either via an explicit `come`/`beckon`
  /// dialogue event with spoken text, or by containing `verb_come_imp`'s
  /// lemma/forms/synonyms).
  static bool cueIntroducesComeVerb({
    required TownPack pack,
    TownDialogueRule? rule,
    String? spokenText,
  }) {
    final trimmedText = spokenText?.trim() ?? '';
    if (trimmedText.isEmpty) return false;
    final comeItem = pack.items['verb_come_imp'];
    if (comeItem == null) return false;
    if (rule != null &&
        (rule.criteria['event'] == 'come' ||
            rule.criteria['event'] == 'beckon')) {
      return true;
    }
    return TownA1Layer.lineSpoilsTargetWord(
      trimmedText,
      comeItem,
      language: pack.language,
    );
  }

  /// Selects a recorded beckoning or room-move cue (`come`, `beckon`,
  /// `room_move`, falling back to `poke` or `scene_beat` rules) for
  /// [speaker] in [room], returning `null` if nothing new is eligible.
  static TownDialogueRule? selectBeckonOrMoveRule({
    required TownPack pack,
    required TownNpc speaker,
    required TownRoomLayout room,
    String? targetRoomId,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
    TownItem? forbiddenTargetItem,
  }) {
    final directCome = <TownDialogueRule>[];
    final directMove = <TownDialogueRule>[];
    final fallback = <TownDialogueRule>[];

    for (final rule in pack.dialogueRules) {
      if (rule.dueWordSlot != null || rule.template.contains('{')) continue;
      final c = rule.criteria;
      if (c['petName'] == true || c['dating'] == true) continue;
      if (c['kind'] == 'retry') continue;

      final ruleBuilding = c['building'];
      if (ruleBuilding is String &&
          ruleBuilding.isNotEmpty &&
          ruleBuilding != room.buildingId) {
        continue;
      }
      final ruleRoom = c['room'];
      if (ruleRoom is String && ruleRoom.isNotEmpty && ruleRoom != room.id) {
        continue;
      }
      final ruleTargetRoom = c['targetRoom'];
      if (ruleTargetRoom is String && ruleTargetRoom.isNotEmpty) {
        if (targetRoomId != null) {
          if (ruleTargetRoom != targetRoomId) continue;
        } else if (!room.doorways.any(
          (d) => d.targetRoomId == ruleTargetRoom,
        )) {
          continue;
        }
      }

      if (_nonEmpty(rule.clipId) != null &&
          !isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
        continue;
      }

      if (forbiddenTargetItem != null &&
          TownA1Layer.lineSpoilsTargetWord(
            rule.template,
            forbiddenTargetItem,
            language: pack.language,
          )) {
        continue;
      }

      final event = c['event'];
      if (event == 'come' || event == 'beckon') {
        if (_matchesSpeakerOrRole(c, speaker) ||
            (c['speaker'] == null && c['role'] == null)) {
          directCome.add(rule);
        }
      } else if (event == 'room_move') {
        if (_matchesSpeakerOrRole(c, speaker) ||
            (c['speaker'] == null && c['role'] == null)) {
          directMove.add(rule);
        }
      } else if (event == 'poke' ||
          event == 'warm_poke' ||
          (event == 'scene_beat' && c['room'] == room.id)) {
        if (_matchesSpeakerOrRole(c, speaker)) {
          fallback.add(rule);
        }
      }
    }

    final direct = (targetRoomId == null && directCome.isNotEmpty)
        ? directCome
        : (directMove.isNotEmpty ? directMove : directCome);

    List<TownDialogueRule> applyStage(List<TownDialogueRule> list) {
      final clipped = [
        for (final r in list)
          if (_nonEmpty(r.clipId) != null) r,
      ];
      final base = clipped.isNotEmpty ? clipped : list;
      if (activeStageOrder != null) {
        return filterForStageLength(base, activeStageOrder: activeStageOrder);
      }
      return base;
    }

    final directPool = applyStage(direct);
    if (directPool.isNotEmpty) {
      if (lineDeck != null) {
        final picked = lineDeck.pickRule(
          poolKey: 'beckon:${room.id}:${speaker.id}',
          candidates: directPool,
          isTeachingLine: false,
        );
        if (picked != null) return picked;
      } else {
        return directPool.first;
      }
    }

    final fallbackPool = applyStage(fallback);
    if (fallbackPool.isEmpty) return null;
    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: 'beckon:${room.id}:${speaker.id}',
        candidates: fallbackPool,
        isTeachingLine: false,
      );
    }
    return fallbackPool.first;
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

  static TownItem? _firstUnmetNeedPropInRoom({
    required TownPack pack,
    required TownRoomLayout layout,
    required ProgressStore progress,
    required NeedArea need,
  }) {
    for (final item in askableRoomProps(pack: pack, layout: layout)) {
      if (item.area == need &&
          !TownA1Layer.isItemMetInProgress(progress, item)) {
        return item;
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
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
    bool needCueAlreadySpoken = false,
  }) {
    final stageOrder =
        activeStageOrder ?? activeA1StageOrder(pack: pack, progress: progress);

    var topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    if (topNeed == null && snapshot.slumpTier != SlumpTier.none) {
      topNeed = NeedArea.tired;
    }

    final askableItemIds = {
      for (final it in askableRoomProps(pack: pack, layout: layout)) it.id,
    };

    ({TownItem item, Skill skill})? inRoomDueItem({NeedArea? preferredArea}) {
      final recheck = TownA1Layer.nextSessionRecheckItem(
        pack: pack,
        progress: progress,
        localRecheckIds: localRecheckIds,
        snapshot: snapshot,
        currentRoomId: layout.id,
        preferredArea: preferredArea,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      if (recheck != null &&
          isAskablePhysicalProp(item: recheck.item, layout: layout) &&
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
          allowedItemIds: askableItemIds,
        );
        if (due != null &&
            isAskablePhysicalProp(item: due.item, layout: layout) &&
            (preferredArea == null || due.item.area == preferredArea)) {
          return (item: due.item, skill: due.skill);
        }
      }
      return null;
    }

    if (topNeed != null) {
      final alreadySpoken =
          needCueAlreadySpoken ||
          (lineDeck?.hasSpokenNeedCue(topNeed) ?? false);
      final dueNeedItem = inRoomDueItem(preferredArea: topNeed);
      final unmetNeedProp = _firstUnmetNeedPropInRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        need: topNeed,
      );

      if (!alreadySpoken) {
        final rule =
            selectNeedCueRule(
              pack: pack,
              speaker: companion,
              need: topNeed,
              buildingId: snapshot.currentBuildingId,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            ) ??
            TownA1Layer.selectGreetingRule(
              pack: pack,
              npc: companion,
              timeBlock: snapshot.timeBlock,
              buildingId: snapshot.currentBuildingId,
              roomId: layout.id,
              learnerLevel: snapshot.learnerLevel,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            );
        if (rule != null) {
          lineDeck?.markNeedCueSpoken(topNeed);
        }
        final text = _nonEmpty(rule?.template);
        if (text == null && lineDeck == null) return null;

        String? targetItemId;
        String? targetDoorwayId;
        if (dueNeedItem != null && dueNeedItem.item.area == topNeed) {
          targetItemId = dueNeedItem.item.id;
        } else if (unmetNeedProp != null) {
          targetItemId = unmetNeedProp.id;
        } else {
          targetDoorwayId = doorwayForNeedOrNextRoom(
            pack: pack,
            layout: layout,
            progress: progress,
            activeNeed: topNeed,
          );
          if (targetDoorwayId == null) {
            targetItemId =
                needItemInRoom(pack: pack, layout: layout, need: topNeed)?.id ??
                dueNeedItem?.item.id;
          }
        }
        return TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: text ?? '',
          clipId: _nonEmpty(rule?.clipId),
          targetItemId: targetItemId,
          targetDoorwayId: targetDoorwayId,
          activeNeed: topNeed,
          isRoomGreeting: true,
        );
      }

      if (dueNeedItem != null && dueNeedItem.item.area == topNeed) {
        final rule =
            TownA1Layer.selectGreetingRule(
              pack: pack,
              npc: companion,
              timeBlock: snapshot.timeBlock,
              buildingId: snapshot.currentBuildingId,
              roomId: layout.id,
              learnerLevel: snapshot.learnerLevel,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            ) ??
            selectSceneBeatRule(
              pack: pack,
              speaker: companion,
              room: layout,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            );
        return TownA1GuidanceBeat(
          mode: dueNeedItem.skill == Skill.mouth
              ? TownA1TeachingMode.sayItBack
              : TownA1TeachingMode.pointAndFind,
          text: _nonEmpty(rule?.template) ?? '',
          clipId: _nonEmpty(rule?.clipId),
          targetItemId: dueNeedItem.item.id,
          activeNeed: topNeed,
          isRoomGreeting: true,
        );
      }

      if (unmetNeedProp != null) {
        return buildIntroduceBeat(
          pack: pack,
          companion: companion,
          layout: layout,
          targetItem: unmetNeedProp,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        );
      }

      final targetDoorwayId = doorwayForNeedOrNextRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        activeNeed: topNeed,
      );
      if (targetDoorwayId != null) {
        final beckonRule = selectBeckonOrMoveRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        );
        final beckonText = _nonEmpty(beckonRule?.template) ?? '';
        return TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: beckonText,
          clipId: _nonEmpty(beckonRule?.clipId),
          targetDoorwayId: targetDoorwayId,
          activeNeed: topNeed,
          isRoomGreeting: true,
          introducesComeVerb: cueIntroducesComeVerb(
            pack: pack,
            rule: beckonRule,
            spokenText: beckonText,
          ),
        );
      }
    }

    final greetRule =
        TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: companion,
          timeBlock: snapshot.timeBlock,
          buildingId: snapshot.currentBuildingId,
          roomId: layout.id,
          learnerLevel: snapshot.learnerLevel,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        ) ??
        selectSceneBeatRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        ) ??
        TownA1Layer.selectWarmPokeRule(
          pack: pack,
          companion: companion,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        );
    final text = _nonEmpty(greetRule?.template);
    if (text == null && lineDeck == null) return null;
    final clipId = _nonEmpty(greetRule?.clipId);

    final inRoomDue = inRoomDueItem();
    if (inRoomDue != null) {
      return TownA1GuidanceBeat(
        mode: inRoomDue.skill == Skill.mouth
            ? TownA1TeachingMode.sayItBack
            : TownA1TeachingMode.pointAndFind,
        text: text ?? '',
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
        text: text ?? '',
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
      text: text ?? '',
      clipId: clipId,
      targetDoorwayId: nextDoorway,
      isRoomGreeting: true,
      introducesComeVerb: cueIntroducesComeVerb(
        pack: pack,
        rule: greetRule,
        spokenText: text,
      ),
    );
  }

  /// Builds a Mode 1 Introduce & Model beat for [targetItem] in [layout].
  static TownA1GuidanceBeat buildIntroduceBeat({
    required TownPack pack,
    required TownNpc companion,
    required TownRoomLayout layout,
    required TownItem targetItem,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final line = resolveIntroduceLine(
      pack: pack,
      speaker: companion,
      targetItem: targetItem,
      room: layout,
      unrecordedClipIds: unrecordedClipIds,
      lineDeck: lineDeck,
      activeStageOrder: activeStageOrder,
    );
    return TownA1GuidanceBeat(
      mode: TownA1TeachingMode.introduce,
      text: line.text,
      clipId: line.clipId,
      targetItemId: targetItem.id,
      isRoomGreeting: false,
      isWordModeled: true,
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
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
    bool needCueAlreadySpoken = false,
  }) {
    final stageOrder =
        activeStageOrder ?? activeA1StageOrder(pack: pack, progress: progress);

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
      final alreadySpoken =
          needCueAlreadySpoken ||
          (lineDeck?.hasSpokenNeedCue(topNeed) ?? false);
      TownDialogueRule? rule;
      if (!alreadySpoken) {
        rule =
            selectNeedCueRule(
              pack: pack,
              speaker: companion,
              need: topNeed,
              buildingId: snapshot.currentBuildingId,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            ) ??
            selectSceneBeatRule(
              pack: pack,
              speaker: companion,
              room: layout,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            ) ??
            TownA1Layer.selectGreetingRule(
              pack: pack,
              npc: companion,
              timeBlock: snapshot.timeBlock,
              buildingId: snapshot.currentBuildingId,
              roomId: layout.id,
              learnerLevel: snapshot.learnerLevel,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            ) ??
            TownA1Layer.selectWarmPokeRule(
              pack: pack,
              companion: companion,
              unrecordedClipIds: unrecordedClipIds,
              lineDeck: lineDeck,
              activeStageOrder: stageOrder,
            );
        if (rule != null) {
          lineDeck?.markNeedCueSpoken(topNeed);
        }
      } else {
        rule = selectBeckonOrMoveRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        );
      }

      final text = _nonEmpty(rule?.template);
      if (text == null && lineDeck == null) return null;
      final unmetNeedProp = _firstUnmetNeedPropInRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        need: topNeed,
      );
      final doorwayId = unmetNeedProp != null
          ? null
          : doorwayForNeedOrNextRoom(
              pack: pack,
              layout: layout,
              progress: progress,
              activeNeed: topNeed,
            );
      final item =
          unmetNeedProp ??
          (doorwayId == null
              ? needItemInRoom(pack: pack, layout: layout, need: topNeed)
              : null);
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: text ?? '',
        clipId: _nonEmpty(rule?.clipId),
        targetItemId: item?.id,
        targetDoorwayId: doorwayId,
        activeNeed: topNeed,
        isRoomGreeting: false,
        introducesComeVerb: cueIntroducesComeVerb(
          pack: pack,
          rule: rule,
          spokenText: text,
        ),
      );
    }

    final rule =
        selectSceneBeatRule(
          pack: pack,
          speaker: companion,
          room: layout,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        ) ??
        TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: companion,
          timeBlock: snapshot.timeBlock,
          buildingId: snapshot.currentBuildingId,
          roomId: layout.id,
          learnerLevel: snapshot.learnerLevel,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        ) ??
        TownA1Layer.selectWarmPokeRule(
          pack: pack,
          companion: companion,
          unrecordedClipIds: unrecordedClipIds,
          lineDeck: lineDeck,
          activeStageOrder: stageOrder,
        );
    final text = _nonEmpty(rule?.template);
    if (text == null && lineDeck == null) return null;
    final doorwayId = doorwayForNeedOrNextRoom(
      pack: pack,
      layout: layout,
      progress: progress,
      activeNeed: null,
    );
    return TownA1GuidanceBeat(
      mode: TownA1TeachingMode.needGuidance,
      text: text ?? '',
      clipId: _nonEmpty(rule?.clipId),
      targetDoorwayId: doorwayId,
      isRoomGreeting: false,
      introducesComeVerb: cueIntroducesComeVerb(
        pack: pack,
        rule: rule,
        spokenText: text,
      ),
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
