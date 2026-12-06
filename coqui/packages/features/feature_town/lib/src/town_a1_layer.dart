import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';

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

  /// Quiet personal/private interior rooms where the companion does not follow.
  static const Set<String> quietPersonalRoomIds = {
    'family_house_bedroom',
    'family_house_bathroom',
    'home_living',
    'home_kitchen',
  };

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
        if (item.level == CefrLevel.a1 && !item.tags.contains('quest_lookup'))
          item,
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

    const companionRoles = {'companion', 'mother', 'parent', 'guardian'};
    for (final npc in npcs) {
      if (companionRoles.contains(npc.role)) {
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

    return null;
  }

  /// Returns the pre-cap scheduled NPCs visible in [layout] for [snapshot],
  /// [effectiveLifeStage], and [worldFlags], sorted by ID.
  static List<TownNpc> scheduledNpcsForRoom({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownLifeStage effectiveLifeStage,
    Map<String, Object?> worldFlags = const {},
  }) {
    final sorted = pack.npcs.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));

    final anyRoomPlaced = pack.npcs.values.any((n) => n.hasRoomPlacement);
    final scheduled = <TownNpc>[];
    for (final npc in sorted) {
      if (!npc.isVisibleFor(
        learnerLevel: snapshot.learnerLevel,
        lifeStage: effectiveLifeStage,
        worldFlags: worldFlags,
      )) {
        continue;
      }
      if (npc.hasRoomPlacement) {
        if (npc.roomForBlock(snapshot.timeBlock) == layout.id) {
          scheduled.add(npc);
        }
      } else if (!anyRoomPlaced) {
        if (npc.homeBuildingId == snapshot.currentBuildingId) {
          scheduled.add(npc);
        }
      }
    }
    return scheduled;
  }

  /// Returns NPCs present in [layout], filtered by room placement, time block,
  /// learner level, life stage, and world flags, plus the trailing A1 companion
  /// when appropriate (capped at 2 actors for room-placed packs).
  static List<TownNpc> npcsForRoom({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required bool isA1KidMode,
    TownLifeStage? lifeStage,
    Map<String, Object?> worldFlags = const {},
  }) {
    final TownLifeStage effectiveLifeStage;
    if (lifeStage != null) {
      effectiveLifeStage = lifeStage;
    } else if (isA1KidMode) {
      effectiveLifeStage = TownLifeStage.a1Kid;
    } else if (snapshot.learnerLevel.index >= CefrLevel.a2.index ||
        worldFlags[lifeStageFlag] == lifeStageAdult ||
        worldFlags[movedOutFlag] == true) {
      effectiveLifeStage = TownLifeStage.a2Adult;
    } else {
      effectiveLifeStage = TownLifeStage.a1Kid;
    }

    final anyRoomPlaced = pack.npcs.values.any((n) => n.hasRoomPlacement);
    final scheduled = scheduledNpcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      effectiveLifeStage: effectiveLifeStage,
      worldFlags: worldFlags,
    );

    var result = scheduled;
    if (isA1KidMode) {
      final companion = findCompanionNpc(pack, room: layout);
      final companionAllowed =
          companion != null &&
          companion.isVisibleFor(
            learnerLevel: snapshot.learnerLevel,
            lifeStage: effectiveLifeStage,
            worldFlags: worldFlags,
          ) &&
          (!companion.hasRoomPlacement ||
              companion.roomForBlock(snapshot.timeBlock) != null) &&
          (!anyRoomPlaced || !quietPersonalRoomIds.contains(layout.id));

      if (companion != null && scheduled.any((n) => n.id == companion.id)) {
        result = [
          companion,
          for (final npc in scheduled)
            if (npc.id != companion.id) npc,
        ];
      } else if (companionAllowed && (!anyRoomPlaced || scheduled.length < 2)) {
        result = [companion, ...scheduled];
      }
    }

    if (anyRoomPlaced && result.length > 2) {
      return result.sublist(0, 2);
    }
    return result;
  }

  /// Returns the companion [TownNpc] only if it is present in [npcsForRoom].
  static TownNpc? activeCompanionForRoom({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required bool isA1KidMode,
    TownLifeStage? lifeStage,
    Map<String, Object?> worldFlags = const {},
  }) {
    if (!isA1KidMode) return null;
    final companion = findCompanionNpc(pack, room: layout);
    if (companion == null) return null;
    final npcs = npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: isA1KidMode,
      lifeStage: lifeStage,
      worldFlags: worldFlags,
    );
    for (final npc in npcs) {
      if (npc.id == companion.id) return npc;
    }
    return null;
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
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final matches = <TownDialogueRule>[];
    for (final rule in pack.dialogueRules) {
      if (rule.dueWordSlot != null || rule.template.contains('{')) continue;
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
      if (_nonEmpty(rule.clipId) != null &&
          !TownA1Teacher.isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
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
    final recordedOnly = [
      for (final r in matches)
        if (_nonEmpty(r.clipId) != null) r,
    ];
    var pool = recordedOnly.isNotEmpty ? recordedOnly : matches;
    if (activeStageOrder != null) {
      pool = TownA1Teacher.filterForStageLength(
        pool,
        activeStageOrder: activeStageOrder,
      );
    }
    if (pool.isEmpty) return null;
    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: 'poke:${companion.id}',
        candidates: pool,
        isTeachingLine: false,
      );
    }
    final idx = cycleIndex < 0 ? 0 : cycleIndex % pool.length;
    return pool[idx];
  }

  /// Selects a non-spoiling `event == 'greet'` rule for [npc], preferring
  /// matching [timeBlock], [buildingId], [learnerLevel], and a recorded `clipId`.
  static TownDialogueRule? selectGreetingRule({
    required TownPack pack,
    required TownNpc npc,
    required TownTimeBlock timeBlock,
    String? buildingId,
    String? roomId,
    CefrLevel? learnerLevel,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    final matches =
        <
          ({
            TownDialogueRule rule,
            int score,
            bool hasRoom,
            bool hasBuilding,
            bool hasTimeBlock,
            bool hasClip,
          })
        >[];

    for (final rule in pack.dialogueRules) {
      if (rule.dueWordSlot != null) continue;
      if (rule.criteria['event'] != 'greet') continue;
      if (rule.criteria['petName'] == true || rule.criteria['dating'] == true) {
        continue;
      }

      final speaker = rule.criteria['speaker'];
      final role = rule.criteria['role'];
      final exactSpeaker = speaker == npc.id;
      final roleMatch = speaker == null && role == npc.role;
      if (!exactSpeaker && !roleMatch) continue;

      final ruleBlock = rule.criteria['timeBlock'];
      if (ruleBlock != null && ruleBlock != timeBlock.name) continue;

      final ruleBuilding = rule.criteria['building'];
      if (ruleBuilding is String && ruleBuilding.isNotEmpty) {
        if (buildingId == null || ruleBuilding != buildingId) {
          continue;
        }
      } else if (ruleBuilding != null &&
          buildingId != null &&
          ruleBuilding != buildingId) {
        continue;
      }

      final ruleRoom = rule.criteria['room'];
      if (ruleRoom is String && ruleRoom.isNotEmpty) {
        if (roomId == null || ruleRoom != roomId) {
          continue;
        }
      }

      final hasClip = _nonEmpty(rule.clipId) != null;
      if (hasClip &&
          !TownA1Teacher.isClipRecorded(
            pack,
            rule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          )) {
        continue;
      }

      var score = exactSpeaker ? 8 : 2;
      final matchesRoom = roomId != null && ruleRoom == roomId;
      final matchesBuilding = buildingId != null && ruleBuilding == buildingId;
      final matchesTimeBlock = ruleBlock == timeBlock.name;
      if (matchesRoom) score += 6;
      if (matchesBuilding) score += 4;
      if (matchesTimeBlock) score += 4;
      if (learnerLevel != null && rule.criteria['level'] == learnerLevel.name) {
        score += 6;
      }
      if (hasClip) {
        score += 6;
      }

      matches.add((
        rule: rule,
        score: score,
        hasRoom: matchesRoom,
        hasBuilding: matchesBuilding,
        hasTimeBlock: matchesTimeBlock,
        hasClip: hasClip,
      ));
    }

    if (matches.isEmpty) return null;
    final clipped = [
      for (final m in matches)
        if (m.hasClip) m,
    ];
    var eligible = clipped.isNotEmpty ? clipped : matches;

    if (learnerLevel != null) {
      final levelMatched = [
        for (final m in eligible)
          if (m.rule.criteria['level'] == learnerLevel.name) m,
      ];
      if (levelMatched.isNotEmpty) {
        eligible = levelMatched;
      }
    }

    final roomMatches = [
      for (final m in eligible)
        if (m.hasRoom) m,
    ];
    if (roomMatches.isNotEmpty) {
      eligible = roomMatches;
    }

    final buildingMatches = [
      for (final m in eligible)
        if (m.hasBuilding) m,
    ];
    if (buildingMatches.isNotEmpty) {
      eligible = buildingMatches;
    }

    final timeBlockMatches = [
      for (final m in eligible)
        if (m.hasTimeBlock) m,
    ];
    if (timeBlockMatches.isNotEmpty) {
      eligible = timeBlockMatches;
    }

    if (activeStageOrder != null) {
      final filteredRules = TownA1Teacher.filterForStageLength([
        for (final m in eligible) m.rule,
      ], activeStageOrder: activeStageOrder).toSet();
      final next = [
        for (final m in eligible)
          if (filteredRules.contains(m.rule)) m,
      ];
      if (next.isNotEmpty) {
        eligible = next;
      }
    }

    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: 'greet:${npc.id}:${timeBlock.name}',
        candidates: [for (final m in eligible) m.rule],
        isTeachingLine: false,
      );
    }

    var best = eligible.first;
    for (final m in eligible.skip(1)) {
      if (m.score > best.score) {
        best = m;
      }
    }
    return best.rule;
  }

  static const List<String> _meaningIdPrefixes = [
    'item_',
    'verb_',
    'adj_',
    'adv_',
    'phrase_',
    'vform_',
    'num_',
    'pron_',
    'prep_',
    'conj_',
    'interj_',
  ];

  static const Set<String> _leadingCategoryTags = {'month', 'day'};

  static const Set<String> _trailingMeaningQualifiers = {
    'pr',
    '1s',
    '2s',
    '3s',
    '1p',
    '3p',
    'sg',
    'pl',
    'pret',
    'imp',
    'subj',
    'fut',
    'm',
    'f',
  };

  /// Returns the concise English gloss for [item]: explicit [TownItem.meaning]
  /// when present, otherwise derived from canonical semantic ID prefixes on
  /// unmodified production packs.
  static String? meaningForItem(TownItem item) {
    final explicit = item.meaning?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;

    String? matchedPrefix;
    for (final prefix in _meaningIdPrefixes) {
      if (item.id.startsWith(prefix)) {
        matchedPrefix = prefix;
        break;
      }
    }
    if (matchedPrefix == null) return null;

    final body = item.id.substring(matchedPrefix.length);
    final tokens = body.split('_').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return null;

    if (tokens.length > 1 && _leadingCategoryTags.contains(tokens.first)) {
      tokens.removeAt(0);
    }
    while (tokens.length > 1 &&
        _trailingMeaningQualifiers.contains(tokens.last)) {
      tokens.removeLast();
    }
    if (tokens.isEmpty) return null;

    final phrase = tokens.join(' ');
    return matchedPrefix == 'verb_' ? 'to $phrase' : phrase;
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
      if (item.level != CefrLevel.a1 || item.tags.contains('quest_lookup')) {
        continue;
      }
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

  /// Returns the set of room IDs whose building is currently unlocked for
  /// [snapshot] and [progress].
  static Set<String> unlockedRoomIds({
    required TownPack pack,
    required TownSnapshot snapshot,
    required ProgressStore progress,
    Set<String>? unlockedStages,
  }) {
    final resolvedUnlockedStages =
        unlockedStages ??
        (snapshot.learnerLevel == CefrLevel.a1
            ? computeUnlockedA1Stages(pack: pack, progress: progress)
            : const <String>{});
    final ids = <String>{};
    for (final room in pack.rooms.values) {
      final building = pack.layout.buildingById(room.buildingId);
      final roomUnlocked = building == null
          ? room.buildingId == snapshot.currentBuildingId
          : isBuildingUnlockedForA1(
              building: building,
              snapshot: snapshot,
              pack: pack,
              progress: progress,
              unlockedStages: resolvedUnlockedStages,
            );
      if (roomUnlocked) {
        ids.add(room.id);
      }
    }
    return ids;
  }

  /// Returns active need badges that have at least one due/recheck word with a
  /// real tap target in an unlocked room, sorted descending by severity.
  static List<
    ({NeedArea area, NeedSeverity severity, List<String> targetRoomIds})
  >
  actionableNeedBadges({
    required TownPack pack,
    required TownSnapshot snapshot,
    required ProgressStore progress,
    required int nowMs,
    Set<String> localRecheckIds = const {},
    Set<String>? unlockedStages,
    bool suppressBillsNeed = false,
  }) {
    final resolvedUnlockedStages =
        unlockedStages ??
        (snapshot.learnerLevel == CefrLevel.a1
            ? computeUnlockedA1Stages(pack: pack, progress: progress)
            : const <String>{});

    final unlockedRooms = unlockedRoomIds(
      pack: pack,
      snapshot: snapshot,
      progress: progress,
      unlockedStages: resolvedUnlockedStages,
    );
    final itemToRooms = <String, List<String>>{};
    for (final roomId in unlockedRooms) {
      final room = pack.rooms[roomId];
      if (room == null) continue;
      for (final ta in room.touchAreas) {
        final itemId = ta.itemId;
        if (itemId == null || itemId.isEmpty) continue;
        final roomsForItem = itemToRooms[itemId] ??= <String>[];
        if (!roomsForItem.contains(room.id)) {
          roomsForItem.add(room.id);
        }
      }
    }

    final earDue = progress.due(Skill.ear, at: nowMs).toSet();
    final mouthDue = progress
        .due(Skill.mouth, at: nowMs)
        .where(progress.openForSpeaking)
        .toSet();

    final badges =
        <
          ({NeedArea area, NeedSeverity severity, List<String> targetRoomIds})
        >[];
    for (final area in NeedArea.values) {
      if (suppressBillsNeed && area == NeedArea.bills) continue;
      final severity = snapshot.areaNeeds[area] ?? NeedSeverity.none;
      if (severity == NeedSeverity.none) continue;

      final targetRoomIds = <String>[];
      final seenRoomIds = <String>{};
      for (final item in pack.items.values) {
        if (item.area != area || item.tags.contains('quest_lookup')) continue;
        if (item.level.index > snapshot.learnerLevel.index) continue;
        if (!isItemUnlockedForLevel(
          item: item,
          snapshot: snapshot,
          pack: pack,
          progress: progress,
          unlockedStages: resolvedUnlockedStages,
        )) {
          continue;
        }
        final isDue =
            earDue.contains(item.id) ||
            earDue.contains(item.lemma) ||
            mouthDue.contains(item.id) ||
            mouthDue.contains(item.lemma) ||
            needsSessionRecheckInProgress(progress, item.id, localRecheckIds) ||
            needsSessionRecheckInProgress(
              progress,
              item.lemma,
              localRecheckIds,
            );
        if (!isDue) continue;
        final roomsForItem = itemToRooms[item.id];
        if (roomsForItem == null || roomsForItem.isEmpty) continue;
        for (final roomId in roomsForItem) {
          if (seenRoomIds.add(roomId)) {
            targetRoomIds.add(roomId);
          }
        }
      }
      if (targetRoomIds.isNotEmpty) {
        badges.add((
          area: area,
          severity: severity,
          targetRoomIds: List<String>.unmodifiable(targetRoomIds),
        ));
      }
    }

    badges.sort((a, b) {
      final sevCmp = b.severity.index.compareTo(a.severity.index);
      return sevCmp != 0 ? sevCmp : a.area.index.compareTo(b.area.index);
    });
    return badges;
  }

  /// Returns at most 1 due review item, skill, and exact matching progress key
  /// (`Skill.ear` before `Skill.mouth`, respecting
  /// [ProgressStore.openForSpeaking]), preferring items in [currentRoomId]
  /// (and [preferredArea] when provided).
  static ({TownItem item, Skill skill, String progressKey})? nextDueReview({
    required TownPack pack,
    required ProgressStore progress,
    required int nowMs,
    required CefrLevel learnerLevel,
    required TownSnapshot snapshot,
    String? currentRoomId,
    NeedArea? preferredArea,
    bool inRoomOnly = false,
    Set<String>? allowedItemIds,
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

    ({
      ({TownItem item, Skill skill, String progressKey})? inRoomPreferred,
      ({TownItem item, Skill skill, String progressKey})? inRoomOther,
      ({TownItem item, Skill skill, String progressKey})? outOfRoom,
    })
    scanSkill(
      List<String> keys, {
      required Skill skill,
      required bool requireSpeaking,
    }) {
      ({TownItem item, Skill skill, String progressKey})? inRoomPreferred;
      ({TownItem item, Skill skill, String progressKey})? inRoomOther;
      ({TownItem item, Skill skill, String progressKey})? outOfRoom;
      for (final key in keys) {
        if (requireSpeaking && !progress.openForSpeaking(key)) continue;
        final item = resolveItem(key);
        if (item == null || item.tags.contains('quest_lookup')) continue;
        if (allowedItemIds != null && !allowedItemIds.contains(item.id)) {
          continue;
        }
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
        final candidate = (item: item, skill: skill, progressKey: key);
        if (roomItemIds.contains(item.id)) {
          if (preferredArea != null && item.area == preferredArea) {
            inRoomPreferred ??= candidate;
            break;
          }
          inRoomOther ??= candidate;
          if (preferredArea == null) break;
          continue;
        }
        if (!inRoomOnly) {
          outOfRoom ??= candidate;
        }
      }
      return (
        inRoomPreferred: inRoomPreferred,
        inRoomOther: inRoomOther,
        outOfRoom: outOfRoom,
      );
    }

    final ear = scanSkill(
      progress.due(Skill.ear, at: nowMs),
      skill: Skill.ear,
      requireSpeaking: false,
    );
    final mouth = scanSkill(
      progress.due(Skill.mouth, at: nowMs),
      skill: Skill.mouth,
      requireSpeaking: true,
    );
    if (preferredArea != null) {
      return ear.inRoomPreferred ??
          mouth.inRoomPreferred ??
          ear.inRoomOther ??
          mouth.inRoomOther ??
          ear.outOfRoom ??
          mouth.outOfRoom;
    }
    return ear.inRoomOther ??
        ear.outOfRoom ??
        mouth.inRoomOther ??
        mouth.outOfRoom;
  }

  /// Returns the first unlocked A1 item needing a same-session re-check and
  /// its exact matching progress key, preferring items in [currentRoomId]
  /// (and [preferredArea] when provided).
  static ({TownItem item, String progressKey})? nextSessionRecheckItem({
    required TownPack pack,
    required ProgressStore progress,
    required Set<String> localRecheckIds,
    required TownSnapshot snapshot,
    String? currentRoomId,
    NeedArea? preferredArea,
    bool inRoomOnly = false,
    Set<String>? allowedItemIds,
  }) {
    final roomItemIds = _roomItemIds(pack, currentRoomId);
    final unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? computeUnlockedA1Stages(pack: pack, progress: progress)
        : null;
    ({TownItem item, String progressKey})? inRoomOther;
    ({TownItem item, String progressKey})? fallback;
    for (final item in pack.items.values) {
      if (item.level != CefrLevel.a1 || item.tags.contains('quest_lookup')) {
        continue;
      }
      if (allowedItemIds != null && !allowedItemIds.contains(item.id)) {
        continue;
      }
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
        if (preferredArea == null || item.area == preferredArea) {
          return (item: item, progressKey: matchedKey);
        }
        inRoomOther ??= (item: item, progressKey: matchedKey);
        continue;
      }
      if (!inRoomOnly) {
        fallback ??= (item: item, progressKey: matchedKey);
      }
    }
    return inRoomOther ?? fallback;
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
        if (!item.tags.contains('quest_lookup') &&
            !isItemMetInProgress(progress, item) &&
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

  static final RegExp _slotPattern = RegExp(
    r'\{([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?\}',
  );

  static const Set<String> _implicitItemForms = {
    'singular',
    'plural',
    'dual',
    'dualAcc',
    'definite',
    'indefinite',
    'gender',
    'article',
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
    'elided',
    'partitive',
    'sg',
    'pl',
  };

  static const Set<String> _measureModifiers = {
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
  };

  static const List<String> _measurePresenceFormKeys = [
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
    'measureGender',
  ];

  static const Set<String> _excludedPromptEvents = {
    'warm_poke',
    'poke',
    'grow_up_sendoff',
    'unrecognized',
    'greet',
    'offer',
    'resolve',
    'plan',
    'weather',
    'power_outage',
    'intro',
    'speech_accepted',
    'speech_missed',
    'wrong_item',
    'cheer',
    'retry',
    'correction',
    'need_cue',
    'room_move',
    'come_here',
    'idle_nudge',
    'tap_object',
    'repeat_tap',
    'bedtime',
    'scene_beat',
    'context_cue',
    'quietChoice',
  };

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
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
  }) {
    final promptKind = (quietMode || skill != Skill.mouth)
        ? TownPromptKind.listening
        : TownPromptKind.speaking;
    final resolved = _resolvePromptLine(
      pack: pack,
      targetItem: targetItem,
      skill: skill,
      promptKind: promptKind,
      speaker: speaker,
      room: room,
      unrecordedClipIds: unrecordedClipIds,
      lineDeck: lineDeck,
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
      final targetInRoom =
          room != null &&
          room.touchAreas.any((ta) => ta.itemId == targetItem.id);

      void addCandidate(TownItem? item, {bool fromRoomTouchArea = false}) {
        if (item == null ||
            seenIds.contains(item.id) ||
            item.tags.contains('quest_lookup')) {
          return;
        }
        if (distractors.length >= 3) return;
        if (item.level.index > targetItem.level.index) return;
        if (fromRoomTouchArea &&
            room != null &&
            !TownA1Teacher.isAskablePhysicalProp(item: item, layout: room)) {
          return;
        }
        if (targetInRoom && TownA1Teacher.isAbstractOrNonPropItem(item)) {
          return;
        }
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
            addCandidate(pack.items[ta.itemId!], fromRoomTouchArea: true);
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

  /// Renders a Town dialogue [template] with `SlotRenderer`-compatible slot
  /// substitution, returning `null` if any `{...}` placeholder remains
  /// unresolved or the rendered output is empty.
  static String? renderDialogueTemplate({
    required TownPack pack,
    required String template,
    required TownItem targetItem,
    String? dueWordSlot,
    int? count,
    bool? useMeasure,
    TownNpc? speaker,
    TownRoomLayout? room,
  }) {
    final declaredSlot = dueWordSlot?.trim();
    if (!template.contains('{') && !template.contains('}')) {
      final trimmed = template.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    var templateUsesMeasure = false;
    if (useMeasure == null && template.contains('measure')) {
      for (final match in _slotPattern.allMatches(template)) {
        final root = match.group(1)!;
        final modifier = match.group(2);
        if ((modifier != null && _measureModifiers.contains(modifier)) ||
            (modifier == null && _measureModifiers.contains(root))) {
          templateUsesMeasure = true;
          break;
        }
      }
    }

    final usingMeasure = _shouldUseMeasure(
      targetItem,
      useMeasure: useMeasure,
      templateUsesMeasure: templateUsesMeasure,
      hasCount: count != null,
    );

    final rendered = template.replaceAllMapped(_slotPattern, (match) {
      final root = match.group(1)!;
      final modifier = match.group(2);

      if (root == 'count') {
        if (count == null) return match.group(0)!;
        return _resolveCount(
          pack,
          count,
          modifier: modifier,
          item: targetItem,
          usingMeasure: usingMeasure,
        );
      }

      if (root == 'item' ||
          root == 'word' ||
          (declaredSlot != null &&
              declaredSlot.isNotEmpty &&
              root == declaredSlot)) {
        return _resolveItemSlot(
          targetItem,
          modifier: modifier,
          count: count,
          usingMeasure: usingMeasure,
        );
      }

      if (root == 'article' && modifier == null) {
        return _resolveArticle(
              targetItem,
              count: count,
              usingMeasure: usingMeasure,
            ) ??
            match.group(0)!;
      }

      if (root == 'speaker' || root == 'npc') {
        return _nonEmpty(speaker?.name) ?? match.group(0)!;
      }

      if (root == 'place' || root == 'building') {
        if (room == null) return match.group(0)!;
        return _nonEmpty(pack.signs['sign_${room.buildingId}']) ??
            _nonEmpty(room.buildingId) ??
            match.group(0)!;
      }

      if (root == 'room') {
        return _nonEmpty(room?.id) ?? match.group(0)!;
      }

      if (modifier == null && _implicitItemForms.contains(root)) {
        return _resolveItemSlot(
          targetItem,
          modifier: root,
          count: count,
          usingMeasure: usingMeasure,
        );
      }

      final refItem = pack.items[root];
      if (refItem != null) {
        if (modifier != null) {
          return _nonEmpty(refItem.forms[modifier]) ?? refItem.lemma;
        }
        if (refItem.kind == ItemKind.verbForm ||
            refItem.forms.containsKey('sg') ||
            refItem.forms.containsKey('pl') ||
            refItem.forms.containsKey('dual')) {
          return _resolveAgreementMap(
                refItem.forms,
                count,
                fallback: refItem.lemma,
              ) ??
              refItem.lemma;
        }
        return _nonEmpty(refItem.forms['singular']) ?? refItem.lemma;
      }

      if (modifier == null) {
        final signAgreement = _resolvePrefixedAgreement(
          pack.signs,
          root,
          count,
        );
        if (signAgreement != null) return signAgreement;
        final directSign = _nonEmpty(pack.signs[root]);
        if (directSign != null) return directSign;
      }

      return match.group(0)!;
    });

    if (rendered.contains('{') ||
        rendered.contains('}') ||
        rendered.trim().isEmpty) {
      return null;
    }
    return rendered.trim();
  }

  static bool _shouldUseMeasure(
    TownItem item, {
    required bool? useMeasure,
    required bool templateUsesMeasure,
    required bool hasCount,
  }) {
    if (useMeasure != null) return useMeasure;
    if (templateUsesMeasure) return true;
    if (!hasCount) return false;
    final hasMeasureForm = _measurePresenceFormKeys.any(
      (key) => _nonEmpty(item.forms[key]) != null,
    );
    if (!hasMeasureForm) return false;
    if (item.tags.contains('measurable')) return true;
    return !item.tags.contains('countable');
  }

  static String _resolveCount(
    TownPack pack,
    int count, {
    required String? modifier,
    required TownItem item,
    required bool usingMeasure,
  }) {
    final formsForCount = pack.countWords[count];
    if (formsForCount != null) {
      if (modifier != null) {
        final direct = _nonEmpty(formsForCount[modifier]);
        if (direct != null) return direct;
      }

      final sortedTags = item.tags.toList()..sort();
      if (usingMeasure) {
        for (final formKey in const [
          'measureGender',
          'measureClassifier',
          'classifier',
        ]) {
          final lookup = _nonEmpty(item.forms[formKey]);
          if (lookup != null) {
            final resolved = _nonEmpty(formsForCount[lookup]);
            if (resolved != null) return resolved;
          }
        }
        for (final tag in sortedTags) {
          if (!tag.startsWith('measure_')) continue;
          final direct = _nonEmpty(formsForCount[tag]);
          if (direct != null) return direct;
          final strippedKey = tag.substring(8);
          if (strippedKey.isNotEmpty) {
            final stripped = _nonEmpty(formsForCount[strippedKey]);
            if (stripped != null) return stripped;
          }
        }
      }

      for (final formKey in const ['countForm', 'classifier']) {
        final lookup = _nonEmpty(item.forms[formKey]);
        if (lookup != null) {
          final resolved = _nonEmpty(formsForCount[lookup]);
          if (resolved != null) return resolved;
        }
      }
      for (final tag in sortedTags) {
        final resolved = _nonEmpty(formsForCount[tag]);
        if (resolved != null) return resolved;
      }
      final gender = _nonEmpty(item.forms['gender']);
      if (gender != null) {
        final resolved = _nonEmpty(formsForCount[gender]);
        if (resolved != null) return resolved;
      }

      final fallback = _nonEmpty(formsForCount['default']);
      if (fallback != null) return fallback;
    }

    return _nonEmpty(pack.digitWords['$count']) ?? '$count';
  }

  static String _resolveItemSlot(
    TownItem item, {
    required String? modifier,
    required int? count,
    required bool usingMeasure,
  }) {
    if (modifier != null) {
      switch (modifier) {
        case 'measureDualAcc':
          return _nonEmpty(item.forms['measureDualAcc']) ??
              _nonEmpty(item.forms['dualAcc']) ??
              _nonEmpty(item.forms['measureDual']) ??
              _nonEmpty(item.forms['dual']) ??
              item.lemma;
        case 'measureDual':
          return _nonEmpty(item.forms['measureDual']) ??
              _nonEmpty(item.forms['dual']) ??
              item.lemma;
        case 'measurePlural':
          return _nonEmpty(item.forms['measurePlural']) ??
              _nonEmpty(item.forms['plural']) ??
              item.lemma;
        case 'measureWord':
          return _nonEmpty(item.forms['measureWord']) ??
              _nonEmpty(item.forms['singular']) ??
              item.lemma;
        case 'dualAcc':
          if (usingMeasure) {
            final measureDualAcc = _nonEmpty(item.forms['measureDualAcc']);
            if (measureDualAcc != null) return measureDualAcc;
          }
          return _nonEmpty(item.forms['dualAcc']) ??
              (usingMeasure ? _nonEmpty(item.forms['measureDual']) : null) ??
              _nonEmpty(item.forms['dual']) ??
              item.lemma;
        case 'agree' || 'verb':
          if (count == 2) {
            final dual = _nonEmpty(item.forms['dual']);
            if (dual != null) return dual;
          }
          if (count == null || count == 1) {
            return _nonEmpty(item.forms['sg']) ??
                _nonEmpty(item.forms['singular']) ??
                item.lemma;
          }
          return _nonEmpty(item.forms['pl']) ??
              _nonEmpty(item.forms['plural']) ??
              item.lemma;
        default:
          return _nonEmpty(item.forms[modifier]) ?? item.lemma;
      }
    }

    if (usingMeasure) {
      if (count == 2) {
        final measureDual =
            _nonEmpty(item.forms['measureDual']) ??
            _nonEmpty(item.forms['dual']);
        if (measureDual != null) return measureDual;
      }
      if (count != null && count != 1) {
        final measurePlural =
            _nonEmpty(item.forms['measurePlural']) ??
            _nonEmpty(item.forms['plural']);
        if (measurePlural != null) return measurePlural;
      }
      final measureWord = _nonEmpty(item.forms['measureWord']);
      if (measureWord != null) return measureWord;
    }

    if (count == 2) {
      return _nonEmpty(item.forms['dual']) ??
          _nonEmpty(item.forms['plural']) ??
          item.lemma;
    }
    if (count != null && count != 1) {
      return _nonEmpty(item.forms['plural']) ?? item.lemma;
    }
    return _nonEmpty(item.forms['singular']) ?? item.lemma;
  }

  static String? _resolveArticle(
    TownItem item, {
    required int? count,
    required bool usingMeasure,
  }) {
    if (usingMeasure) {
      final measureArticle = _nonEmpty(item.forms['measureArticle']);
      if (measureArticle != null) return measureArticle;
    }
    if (count == 2) {
      final articleDual = _nonEmpty(item.forms['articleDual']);
      if (articleDual != null) return articleDual;
    }
    if (count != null && count != 1) {
      final articlePlural = _nonEmpty(item.forms['articlePlural']);
      if (articlePlural != null) return articlePlural;
    }
    return _nonEmpty(item.forms['article']);
  }

  static String? _resolveAgreementMap(
    Map<String, String> forms,
    int? count, {
    String? fallback,
  }) {
    if (count == 2) {
      final dual = _nonEmpty(forms['dual']);
      if (dual != null) return dual;
    }
    if (count == null || count == 1) {
      final sg = _nonEmpty(forms['sg']);
      if (sg != null) return sg;
    } else {
      final pl = _nonEmpty(forms['pl']);
      if (pl != null) return pl;
    }
    return _nonEmpty(forms['sg']) ?? _nonEmpty(forms['default']) ?? fallback;
  }

  static String? _resolvePrefixedAgreement(
    Map<String, String> map,
    String key,
    int? count,
  ) {
    if (count == 2) {
      final dual = _nonEmpty(map['$key.dual']) ?? _nonEmpty(map['${key}_dual']);
      if (dual != null) return dual;
    }
    final tag = (count == null || count == 1) ? 'sg' : 'pl';
    return _nonEmpty(map['$key.$tag']) ?? _nonEmpty(map['${key}_$tag']);
  }

  static String? _nonEmpty(String? value) =>
      value != null && value.trim().isNotEmpty ? value : null;

  static String _usableTargetWordPrompt(TownItem item) =>
      _nonEmpty(item.forms['singular']) ?? item.lemma;

  static CefrLevel? _parseCefrLevel(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final level in CefrLevel.values) {
      if (level.name == normalized) return level;
    }
    return null;
  }

  static ({String text, String? clipId}) _resolvePromptLine({
    required TownPack pack,
    required TownItem targetItem,
    required Skill skill,
    required TownPromptKind promptKind,
    TownNpc? speaker,
    TownRoomLayout? room,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
  }) {
    final targetEvent = skill == Skill.mouth ? 'speak_prompt' : 'listen_prompt';
    final candidates =
        <
          ({TownDialogueRule rule, String rendered, int score, bool recorded})
        >[];

    void scan({required bool allowSlotlessSpeakingFallback}) {
      for (final rule in pack.dialogueRules) {
        final criteria = rule.criteria;
        final event = criteria['event'];
        final kind = criteria['kind'];
        if ((event is String && _excludedPromptEvents.contains(event)) ||
            kind == 'warm_poke') {
          continue;
        }

        final ruleSpeaker = criteria['speaker'];
        final ruleRole = criteria['role'];
        if (ruleSpeaker is String && ruleSpeaker.isNotEmpty) {
          if (speaker == null || ruleSpeaker != speaker.id) continue;
        } else if (ruleRole is String && ruleRole.isNotEmpty) {
          if (speaker == null || ruleRole != speaker.role) continue;
        }

        final ruleBuilding = criteria['building'];
        if (ruleBuilding is String && ruleBuilding.isNotEmpty) {
          if (room == null || ruleBuilding != room.buildingId) continue;
        }

        final rulePromptKind = criteria['promptKind'];
        if (rulePromptKind is String && rulePromptKind.isNotEmpty) {
          if (rulePromptKind != promptKind.name) continue;
        }

        final ruleItemId = criteria['itemId'];
        if (ruleItemId is String && ruleItemId.isNotEmpty) {
          if (ruleItemId != targetItem.id) continue;
        }

        if (allowSlotlessSpeakingFallback) {
          if (rulePromptKind != TownPromptKind.speaking.name ||
              _slotPattern.hasMatch(rule.template)) {
            continue;
          }
        } else {
          final ruleItemTags = criteria['itemTags'];
          if (ruleItemTags is List) {
            if (!ruleItemTags.every(
              (t) => t is String && targetItem.tags.contains(t),
            )) {
              continue;
            }
          } else if (ruleItemTags is String && ruleItemTags.isNotEmpty) {
            if (!targetItem.tags.contains(ruleItemTags)) continue;
          }
          final ruleItemTag = criteria['itemTag'];
          if (ruleItemTag is String && ruleItemTag.isNotEmpty) {
            if (!targetItem.tags.contains(ruleItemTag)) continue;
          }
        }

        final rawLevel = criteria['level'];
        if (rawLevel is String && rawLevel.trim().isNotEmpty) {
          final ruleLevel = _parseCefrLevel(rawLevel);
          if (ruleLevel == null || ruleLevel.index > targetItem.level.index) {
            continue;
          }
        }

        final ruleSkill = criteria['skill'];
        if (ruleSkill is String && ruleSkill.isNotEmpty) {
          if (ruleSkill != skill.name) continue;
        }
        if ((event == 'listen_prompt' || event == 'speak_prompt') &&
            event != targetEvent) {
          continue;
        }

        final hasPlaceholder =
            rule.dueWordSlot != null || _slotPattern.hasMatch(rule.template);
        final matchesSkill =
            ruleSkill == skill.name ||
            event == targetEvent ||
            rulePromptKind == promptKind.name;
        if (!hasPlaceholder && !matchesSkill) continue;

        final ruleCount = criteria['count'] is num
            ? (criteria['count'] as num).toInt()
            : null;

        final rendered = renderDialogueTemplate(
          pack: pack,
          template: rule.template,
          targetItem: targetItem,
          dueWordSlot: rule.dueWordSlot,
          count: ruleCount,
          speaker: speaker,
          room: room,
        );
        if (rendered == null) continue;

        final isRecorded = TownA1Teacher.isClipRecorded(
          pack,
          rule.clipId,
          unrecordedClipIds: unrecordedClipIds,
        );
        var score = 0;
        if (isRecorded) score += 6;
        if (ruleItemId is String && ruleItemId == targetItem.id) score += 4;
        if (speaker != null &&
            ruleSpeaker is String &&
            ruleSpeaker == speaker.id) {
          score += 8;
        }
        if (room != null &&
            ruleBuilding is String &&
            ruleBuilding == room.buildingId) {
          score += 4;
        }
        if (_nonEmpty(rule.clipId) != null) score += 4;
        if (rulePromptKind is String && rulePromptKind == promptKind.name) {
          score += 2;
        }
        if (matchesSkill) score += 1;

        candidates.add((
          rule: rule,
          rendered: rendered,
          score: score,
          recorded: isRecorded,
        ));
      }
    }

    scan(allowSlotlessSpeakingFallback: false);
    if (candidates.isEmpty && promptKind == TownPromptKind.speaking) {
      scan(allowSlotlessSpeakingFallback: true);
    }

    final recordedCandidates = [
      for (final c in candidates)
        if (c.recorded) c,
    ];
    final activePool = recordedCandidates.isNotEmpty
        ? recordedCandidates
        : candidates;

    TownDialogueRule? bestRule;
    String? bestRendered;
    if (activePool.isNotEmpty) {
      var topScore = activePool.first.score;
      for (final c in activePool.skip(1)) {
        if (c.score > topScore) topScore = c.score;
      }
      final topMatches = [
        for (final c in activePool)
          if (c.score == topScore) c,
      ];
      if (lineDeck != null && topMatches.length > 1) {
        final renderedById = {
          for (final c in topMatches) c.rule.id: c.rendered,
        };
        final picked = lineDeck.pickRule(
          poolKey: 'ask:${targetItem.id}',
          candidates: [for (final c in topMatches) c.rule],
          isTeachingLine: true,
          renderText: (rule) => renderedById[rule.id] ?? rule.template,
          recordSelection: false,
        );
        if (picked != null) {
          bestRule = picked;
          bestRendered = renderedById[picked.id];
        }
      }
      if (bestRule == null) {
        bestRule = topMatches.first.rule;
        bestRendered = topMatches.first.rendered;
      }
    }

    late final String finalText;
    late final String? finalClipId;
    var usedRule = false;

    if (promptKind == TownPromptKind.speaking) {
      finalClipId = TownA1Teacher.preferredClipId(
        pack,
        ruleClipId: bestRule?.clipId,
        item: null,
        unrecordedClipIds: unrecordedClipIds,
      );
      if (bestRule == null || bestRendered == null) {
        finalText = _usableTargetWordPrompt(targetItem);
      } else {
        finalText = bestRendered;
        usedRule = true;
      }
    } else {
      final ruleClipRecorded =
          bestRule != null &&
          TownA1Teacher.isClipRecorded(
            pack,
            bestRule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          );
      if (ruleClipRecorded && bestRendered != null) {
        finalText = bestRendered;
        finalClipId = bestRule.clipId!.trim();
        usedRule = true;
      } else {
        final itemClipId = _nonEmpty(targetItem.forms['clipId']);
        if (itemClipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              itemClipId,
              unrecordedClipIds: unrecordedClipIds,
            )) {
          finalText = TownA1Teacher.spokenItemLabel(targetItem);
          finalClipId = itemClipId.trim();
        } else if (bestRule != null &&
            _nonEmpty(bestRule.clipId) == null &&
            bestRendered != null) {
          finalText = bestRendered;
          finalClipId = null;
          usedRule = true;
        } else {
          finalText = TownA1Teacher.spokenItemLabel(targetItem);
          finalClipId = null;
        }
      }
    }

    if (lineDeck != null && finalText.isNotEmpty) {
      lineDeck.recordSpoken(finalText, ruleId: usedRule ? bestRule!.id : null);
    }
    return (text: finalText, clipId: finalClipId);
  }
}
