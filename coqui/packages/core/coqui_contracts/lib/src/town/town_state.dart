import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/town/town_enums.dart';
import 'package:coqui_contracts/src/town/town_codec.dart';
import 'package:coqui_contracts/src/town/town_entities.dart';

/// An active intention/plan linking a due word to a Town place and time block.
final class TownPlan {
  const TownPlan({
    required this.id,
    required this.wordId,
    required this.buildingId,
    required this.townDay,
    required this.timeBlock,
  });

  factory TownPlan.fromJson(Map<String, dynamic> j) => TownPlan(
    id: j['id'] as String,
    wordId: j['wordId'] as String,
    buildingId: j['buildingId'] as String,
    townDay: jsonInt(j['townDay']),
    timeBlock: townEnumByName(TownTimeBlock.values, j['timeBlock']),
  );

  final String id;
  final String wordId;
  final String buildingId;
  final int townDay;
  final TownTimeBlock timeBlock;

  Map<String, dynamic> toJson() => {
    'id': id,
    'wordId': wordId,
    'buildingId': buildingId,
    'townDay': townDay,
    'timeBlock': timeBlock.name,
  };

  @override
  bool operator ==(Object other) =>
      other is TownPlan &&
      other.id == id &&
      other.wordId == wordId &&
      other.buildingId == buildingId &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock;

  @override
  int get hashCode =>
      Object.hash(TownPlan, id, wordId, buildingId, townDay, timeBlock);

  @override
  String toString() =>
      'TownPlan($id, word: $wordId, building: $buildingId, day: $townDay)';
}

/// Versioned serializable save state for the Town simulation.
final class TownSave {
  TownSave({
    this.schemaVersion = currentSchemaVersion,
    required this.townDay,
    required this.timeBlock,
    required this.currentBuildingId,
    this.currentRoomId,
    required this.money,
    required this.slumpLevel,
    List<String> ownedHomeItems = const [],
    List<TownPlan> activePlans = const [],
    required this.appearance,
    Map<String, int> dialogueCooldowns = const {},
    Map<String, Object?> worldFlags = const {},
    required this.normalDailyNeedTarget,
    required this.lastRealDayUtc,
  }) : ownedHomeItems = List.unmodifiable(ownedHomeItems),
       activePlans = List.unmodifiable(activePlans),
       dialogueCooldowns = Map.unmodifiable(dialogueCooldowns),
       worldFlags = townFreezeMap(worldFlags);

  factory TownSave.fromJson(Map<String, dynamic> j) {
    final schemaVersion = jsonInt(j['schemaVersion'], currentSchemaVersion);
    if (schemaVersion != currentSchemaVersion) {
      throw FormatException(
        'Unsupported TownSave schemaVersion: $schemaVersion',
      );
    }
    return TownSave(
      schemaVersion: schemaVersion,
      townDay: jsonInt(j['townDay']),
      timeBlock: townEnumByName(TownTimeBlock.values, j['timeBlock']),
      currentBuildingId: j['currentBuildingId'] as String,
      currentRoomId: j['currentRoomId'] as String?,
      money: jsonInt(j['money']),
      slumpLevel: jsonInt(j['slumpLevel']),
      ownedHomeItems: jsonStrings(j['ownedHomeItems']),
      activePlans: [
        for (final p in (j['activePlans'] as List?) ?? const [])
          TownPlan.fromJson(jsonMap(p)),
      ],
      appearance: CharacterAppearance.fromJson(jsonMap(j['appearance'])),
      dialogueCooldowns: {
        for (final e in jsonMap(j['dialogueCooldowns']).entries)
          e.key: jsonInt(e.value),
      },
      worldFlags: jsonMap(j['worldFlags']),
      normalDailyNeedTarget: jsonInt(j['normalDailyNeedTarget']),
      lastRealDayUtc: j['lastRealDayUtc'] as String,
    );
  }

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final int townDay;
  final TownTimeBlock timeBlock;
  final String currentBuildingId;
  final String? currentRoomId;
  final int money;
  final int slumpLevel;
  final List<String> ownedHomeItems;
  final List<TownPlan> activePlans;
  final CharacterAppearance appearance;
  final Map<String, int> dialogueCooldowns;
  final Map<String, Object?> worldFlags;
  final int normalDailyNeedTarget;
  final String lastRealDayUtc;

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'townDay': townDay,
    'timeBlock': timeBlock.name,
    'currentBuildingId': currentBuildingId,
    if (currentRoomId != null) 'currentRoomId': currentRoomId,
    'money': money,
    'slumpLevel': slumpLevel,
    'ownedHomeItems': [...ownedHomeItems],
    'activePlans': [for (final p in activePlans) p.toJson()],
    'appearance': appearance.toJson(),
    'dialogueCooldowns': Map<String, int>.from(dialogueCooldowns),
    'worldFlags': Map<String, Object?>.from(worldFlags),
    'normalDailyNeedTarget': normalDailyNeedTarget,
    'lastRealDayUtc': lastRealDayUtc,
  };

  @override
  bool operator ==(Object other) =>
      other is TownSave &&
      other.schemaVersion == schemaVersion &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.currentBuildingId == currentBuildingId &&
      other.currentRoomId == currentRoomId &&
      other.money == money &&
      other.slumpLevel == slumpLevel &&
      townStringListEq.equals(other.ownedHomeItems, ownedHomeItems) &&
      townDeepEq.equals(other.activePlans, activePlans) &&
      other.appearance == appearance &&
      townDeepEq.equals(other.dialogueCooldowns, dialogueCooldowns) &&
      townDeepEq.equals(other.worldFlags, worldFlags) &&
      other.normalDailyNeedTarget == normalDailyNeedTarget &&
      other.lastRealDayUtc == lastRealDayUtc;

  @override
  int get hashCode => Object.hash(
    TownSave,
    schemaVersion,
    townDay,
    timeBlock,
    currentBuildingId,
    currentRoomId,
    money,
    slumpLevel,
    townStringListEq.hash(ownedHomeItems),
    townDeepEq.hash(activePlans),
    appearance,
    townDeepEq.hash(dialogueCooldowns),
    townDeepEq.hash(worldFlags),
    normalDailyNeedTarget,
    lastRealDayUtc,
  );

  @override
  String toString() =>
      'TownSave(v$schemaVersion, day: $townDay ${timeBlock.name}, building: $currentBuildingId)';
}

/// One selectable option inside a [TownActivePrompt].
final class TownPromptOption {
  const TownPromptOption({
    required this.id,
    required this.label,
    this.clipId,
    this.itemId,
  });

  final String id;
  final String label;
  final String? clipId;
  final String? itemId;

  @override
  bool operator ==(Object other) =>
      other is TownPromptOption &&
      other.id == id &&
      other.label == label &&
      other.clipId == clipId &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(TownPromptOption, id, label, clipId, itemId);

  @override
  String toString() => 'TownPromptOption($id, $label)';
}

/// The active interaction prompt presented to the learner.
final class TownActivePrompt {
  TownActivePrompt({
    required this.kind,
    this.speakerId,
    required this.text,
    this.clipId,
    this.dueWordId,
    List<TownPromptOption> options = const [],
    this.allowQuietBubbles = false,
  }) : options = List.unmodifiable(options);

  final TownPromptKind kind;
  final String? speakerId;
  final String text;
  final String? clipId;
  final String? dueWordId;
  final List<TownPromptOption> options;
  final bool allowQuietBubbles;

  @override
  bool operator ==(Object other) =>
      other is TownActivePrompt &&
      other.kind == kind &&
      other.speakerId == speakerId &&
      other.text == text &&
      other.clipId == clipId &&
      other.dueWordId == dueWordId &&
      townDeepEq.equals(other.options, options) &&
      other.allowQuietBubbles == allowQuietBubbles;

  @override
  int get hashCode => Object.hash(
    TownActivePrompt,
    kind,
    speakerId,
    text,
    clipId,
    dueWordId,
    townDeepEq.hash(options),
    allowQuietBubbles,
  );

  @override
  String toString() => 'TownActivePrompt(${kind.name}, $text)';
}

/// Immutable view of the current Town world state (no raw need numbers).
final class TownSnapshot {
  TownSnapshot({
    required this.currentBuildingId,
    this.currentRoomId,
    required this.timeBlock,
    required this.townDay,
    this.learnerLevel = CefrLevel.a1,
    Map<NeedArea, NeedSeverity> areaNeeds = const {},
    Map<String, Set<NeedArea>> buildingNeeds = const {},
    this.slumpTier = SlumpTier.none,
    this.activePrompt,
    Map<String, bool> homeItemStates = const {},
    List<String> ownedHomeItems = const [],
    List<TownPlan> activePlans = const [],
    required this.money,
    required this.appearance,
    Set<String> unlockedBuildingIds = const {},
    this.quietMode = false,
  }) : areaNeeds = Map.unmodifiable(areaNeeds),
       buildingNeeds = Map.unmodifiable({
         for (final e in buildingNeeds.entries)
           e.key: Set.unmodifiable(e.value),
       }),
       homeItemStates = Map.unmodifiable(homeItemStates),
       ownedHomeItems = List.unmodifiable(ownedHomeItems),
       activePlans = List.unmodifiable(activePlans),
       unlockedBuildingIds = Set.unmodifiable(unlockedBuildingIds);

  final String currentBuildingId;
  final String? currentRoomId;
  final TownTimeBlock timeBlock;
  final int townDay;
  final CefrLevel learnerLevel;
  final Map<NeedArea, NeedSeverity> areaNeeds;
  final Map<String, Set<NeedArea>> buildingNeeds;
  final SlumpTier slumpTier;
  final TownActivePrompt? activePrompt;
  final Map<String, bool> homeItemStates;
  final List<String> ownedHomeItems;
  final List<TownPlan> activePlans;
  final int money;
  final CharacterAppearance appearance;
  final Set<String> unlockedBuildingIds;
  final bool quietMode;

  @override
  bool operator ==(Object other) =>
      other is TownSnapshot &&
      other.currentBuildingId == currentBuildingId &&
      other.currentRoomId == currentRoomId &&
      other.timeBlock == timeBlock &&
      other.townDay == townDay &&
      other.learnerLevel == learnerLevel &&
      townDeepEq.equals(other.areaNeeds, areaNeeds) &&
      townDeepEq.equals(other.buildingNeeds, buildingNeeds) &&
      other.slumpTier == slumpTier &&
      other.activePrompt == activePrompt &&
      townDeepEq.equals(other.homeItemStates, homeItemStates) &&
      townStringListEq.equals(other.ownedHomeItems, ownedHomeItems) &&
      townDeepEq.equals(other.activePlans, activePlans) &&
      other.money == money &&
      other.appearance == appearance &&
      townStringSetEq.equals(other.unlockedBuildingIds, unlockedBuildingIds) &&
      other.quietMode == quietMode;

  @override
  int get hashCode => Object.hash(
    TownSnapshot,
    currentBuildingId,
    currentRoomId,
    timeBlock,
    townDay,
    learnerLevel,
    townDeepEq.hash(areaNeeds),
    townDeepEq.hash(buildingNeeds),
    slumpTier,
    activePrompt,
    townDeepEq.hash(homeItemStates),
    townStringListEq.hash(ownedHomeItems),
    townDeepEq.hash(activePlans),
    money,
    appearance,
    townStringSetEq.hash(unlockedBuildingIds),
    quietMode,
  );

  @override
  String toString() =>
      'TownSnapshot(day: $townDay ${timeBlock.name}, building: $currentBuildingId, room: $currentRoomId)';
}
