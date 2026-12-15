import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_calendar.dart';
import 'package:coqui_world/src/town_dialogue_selector.dart';
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;

final class TownActiveChallenge {
  TownActiveChallenge({
    required this.targetWordId,
    required this.sceneItemIds,
    required this.speakingPromptText,
    this.speakingClipId,
    this.speakerId,
    this.correctionClipId,
    this.ruleId,
    this.isIntroOnly = false,
    this.acceptedPhrases = const [],
  });

  final String targetWordId;
  final List<String> sceneItemIds;
  final String speakingPromptText;
  final String? speakingClipId;
  final String? speakerId;
  final String? correctionClipId;
  final String? ruleId;
  final bool isIntroOnly;
  final List<String> acceptedPhrases;
  String? pendingWrongItemId;
  String? pendingWrongSpokenText;
}

/// Mutable runtime data, derived queries, and notifications for one engine.
final class TownEngineState {
  TownEngineState({
    required this.pack,
    required this.progress,
    required this.clock,
    required this.rng,
    required this.homeBuildingId,
    required this._hasExplicitHomeBuildingOverride,
    required CharacterAppearance? initialAppearance,
    required int initialMoney,
    required int normalDailyNeedTarget,
    required this.initialLearnerLevel,
    required this.economyConfig,
    required this.interactionConfig,
    required this.quietMode,
    Duration? utcOffset,
  }) : normalDailyNeedTarget = normalDailyNeedTarget < 1
           ? 1
           : normalDailyNeedTarget,
       appearance = initialAppearance ?? _defaultAppearance,
       money = initialMoney,
       calendar = TownCalendar(utcOffset);

  static final CharacterAppearance _defaultAppearance = CharacterAppearance(
    bodyId: 'default',
    skinToneId: 'default',
    hairId: 'default',
    hairColorId: 'default',
    accentColorId: 'default',
  );

  static String resolveHomeBuildingId(TownPack pack, String? requested) {
    if (requested != null) return requested;
    if (pack.layout.buildingById('home') != null) return 'home';
    if (pack.layout.buildings.isNotEmpty) return pack.layout.buildings.first.id;
    return 'home';
  }

  final TownPack pack;
  final ProgressStore progress;
  final Clock clock;
  final Rng rng;
  final CefrLevel? initialLearnerLevel;
  final TownEconomyConfig economyConfig;
  final TownInteractionConfig interactionConfig;
  final TownCalendar calendar;
  final StreamController<TownSnapshot> changes =
      StreamController<TownSnapshot>.broadcast();
  final StreamController<TownEvent> events =
      StreamController<TownEvent>.broadcast();

  /// Building ID treated as the player's home.
  final String homeBuildingId;
  final bool _hasExplicitHomeBuildingOverride;

  int normalDailyNeedTarget;
  int townDay = 1;
  TownTimeBlock timeBlock = TownTimeBlock.morning;
  late String currentBuildingId;
  String? currentRoomId;
  int money;
  int slumpLevel = 0;
  late String lastRealDayUtc;
  int stopsCompletedInTownDay = 0;
  int needsClearedToday = 0;
  int newWordsMetToday = 0;
  bool savedWordCompletedToday = false;
  int newWordsMetYesterday = 0;
  int bingeSurplus = 0;
  String? streakRecordedDayUtc;
  bool quietMode;
  String? lifeStage;
  bool? movedOutFlag;
  String? storedA1Stage;
  int companionPokeCycle = 0;
  final List<String> a1ExtraIntroQueue = <String>[];

  List<String> ownedHomeItems = [];
  Map<String, bool> homeItemStates = {};
  Map<String, String> placedHomeItemSpots = {};
  Map<String, int> purchasedConsumables = {};
  List<String> paidExpenses = [];
  List<TownPlan> activePlans = [];
  final Set<String> recurringPlanIds = <String>{};
  final Set<String> gradedPlanWordsToday = <String>{};
  final Set<String> externalLearningOutcomeIdsToday = <String>{};
  final List<TownPlanResolvedEvent> lastResolvedPlans =
      <TownPlanResolvedEvent>[];
  int nextPlanSeq = 0;
  CharacterAppearance appearance;
  late final DialogueSelector dialogueSelector = DialogueSelector(
    pack,
    progress: progress,
  );

  Map<String, Object?> externalWorldFlags = {};

  Map<String, Object?> effectiveWorldFlags({bool includeWeather = true}) => {
    ...externalWorldFlags,
    if (includeWeather && dailyState.weather.isNotEmpty)
      'weather': dailyState.weather,
    a1.kTownLifeStageFlag: ?lifeStage,
    a1.kTownMovedOutFlag: ?movedOutFlag,
    a1.kTownA1StageFlag: ?a1Stage,
  };

  TownActivePrompt? activePrompt;
  TownActiveChallenge? activeChallenge;
  String? armedQuietBubbleOptionId;
  late TownDailyState dailyState;
  late TownSnapshot _snapshot;
  int _lastSnapshotAtMs = -1;

  TownSnapshot get snapshot => _snapshot;
  int get lastSnapshotAtMs => _lastSnapshotAtMs;

  bool get bingeImmunityActive =>
      newWordsMetYesterday >= bingeNewWordThreshold(normalDailyNeedTarget) ||
      bingeSurplus > 0;

  /// Whether the learner did qualifying work today and no Town need remains.
  bool get dailyNeedsMet =>
      (needsClearedToday >= 1 ||
          newWordsMetToday >= 1 ||
          savedWordCompletedToday) &&
      !inspectNeeds().hasAnyNeed;

  /// Records a streak day when the learner meets today's needs or succeeds
  /// on a saved word, guarded by the current real day.
  void recordStreakDayIfMet() {
    if (streakRecordedDayUtc == lastRealDayUtc) return;
    if (!savedWordCompletedToday && !dailyNeedsMet) return;
    streakRecordedDayUtc = lastRealDayUtc;
    progress.recordStreakDay();
  }

  bool get movedOut => movedOutFlag ?? (lifeStage == a1.kTownLifeStageAdult);

  bool get isA1KidMode => lifeStage == a1.kTownLifeStageKid;

  late final List<a1.TownA1Stage> _a1Stages = a1.extractA1Stages(pack);
  late final TownNpc? _defaultCompanionNpc = a1.findCompanionNpc(pack);

  List<a1.TownA1Stage> get a1Stages => _a1Stages;

  Set<String> get unlockedA1Stages {
    final stages = _a1Stages;
    if (stages.isEmpty) return const <String>{};
    if (learnerLevel.index >= CefrLevel.a2.index) {
      return Set.unmodifiable({for (final s in stages) s.id});
    }
    return a1.computeUnlockedA1Stages(
      pack: pack,
      progress: progress,
      threshold: economyConfig.a1StageUnlockThreshold,
    );
  }

  String? get a1Stage {
    if (_a1Stages.isNotEmpty &&
        (isA1KidMode ||
            learnerLevel == CefrLevel.a1 ||
            storedA1Stage != null)) {
      return resolvedCurrentA1Stage();
    }
    return storedA1Stage;
  }

  bool isA1StageUnlocked(String stageId) =>
      unlockedA1Stages.contains(stageId.trim());

  bool get isA1GraduationReady =>
      a1.isA1GraduationReadyForPack(pack: pack, progress: progress);

  TownNpc? get companionNpc => currentRoomId == null
      ? _defaultCompanionNpc
      : a1.findCompanionNpc(pack, room: pack.rooms[currentRoomId]);

  String get activeHomeBuildingId =>
      (isA1KidMode &&
          !_hasExplicitHomeBuildingOverride &&
          pack.layout.buildingById(a1.kTownFamilyHouseBuildingId) != null)
      ? a1.kTownFamilyHouseBuildingId
      : homeBuildingId;

  List<String> get pendingA1ExtraIntroIds =>
      List.unmodifiable(a1ExtraIntroQueue);

  Set<NeedArea> get suppressedNeedAreas =>
      isA1KidMode ? const {NeedArea.bills} : const {};

  String? resolvedCurrentA1Stage() {
    final stages = a1Stages;
    if (stages.isEmpty) return storedA1Stage;
    final unlocked = unlockedA1Stages;
    for (var i = stages.length - 1; i >= 0; i--) {
      if (unlocked.contains(stages[i].id)) {
        return stages[i].id;
      }
    }
    return stages.first.id;
  }

  void syncA1StageProgress() {
    // A learner can reach A2 while Town is open on a pack without A1 Kid mode.
    if (lifeStage == null && learnerLevel.index >= CefrLevel.a2.index) {
      lifeStage = a1.kTownLifeStageAdult;
      movedOutFlag = true;
    }
    if (a1Stages.isNotEmpty &&
        (isA1KidMode ||
            learnerLevel == CefrLevel.a1 ||
            storedA1Stage != null)) {
      storedA1Stage = resolvedCurrentA1Stage();
    }
  }

  CefrLevel get learnerLevel =>
      unlocks.resolveLearnerLevel(progress, minimumLevel: initialLearnerLevel);

  Set<String> get unlockedSituations {
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    return unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
  }

  /// Capabilities enabled by home items currently placed at home.
  Set<String> get activeHomeCapabilities {
    final caps = <String>{};
    for (final entry in homeItemStates.entries) {
      if (!entry.value) continue;
      final item = pack.items[entry.key];
      if (item != null) {
        caps.addAll(economyConfig.capabilitiesForItem(item));
      } else {
        final configured = economyConfig.homeItemCapabilities[entry.key];
        if (configured != null) {
          caps.addAll(configured);
        }
      }
    }
    return Set.unmodifiable(caps);
  }

  bool hasHomeCapability(String capability) =>
      activeHomeCapabilities.contains(capability);

  bool isBuildingUnlocked(String buildingId) {
    final homeId = activeHomeBuildingId;
    if (buildingId == homeId) return true;
    final building = pack.layout.buildingById(buildingId);
    if (building == null) return false;
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
    return unlocks.isBuildingUnlocked(
      building: building,
      homeBuildingId: homeId,
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockedSituations: situations,
      config: economyConfig,
      unlockedA1Stages: _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages,
      isA1KidMode: isA1KidMode,
    );
  }

  bool isItemUnlocked(String itemId) {
    final item = pack.items[itemId];
    if (item == null) return false;
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
    return unlocks.isItemUnlocked(
      item: item,
      learnerLevel: level,
      unlockedSituations: situations,
      unlockedA1Stages: _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages,
    );
  }

  bool isSituationUnlocked(String situationId) =>
      unlockedSituations.contains(unlocks.normalizeSituationId(situationId));

  bool isItemEligibleForSpeaking(String itemId) {
    final item = pack.items[itemId];
    if (item == null) {
      final added = progress.addedWord(itemId);
      return added != null && progress.openForSpeaking(added.key);
    }
    return unlocks.isItemEligibleForSpeaking(
      progress,
      item,
      receptiveFirstMinPasses: economyConfig.receptiveFirstMinPasses,
    );
  }

  Set<Skill> eligibleSkillsFor(String itemId) {
    final item = pack.items[itemId];
    if (item == null) {
      return {
        Skill.ear,
        Skill.read,
        if (isItemEligibleForSpeaking(itemId)) Skill.mouth,
      };
    }
    return unlocks.eligibleSkillsForItem(
      progress,
      item,
      receptiveFirstMinPasses: economyConfig.receptiveFirstMinPasses,
    );
  }

  int priceOf(String itemId) => economyConfig.priceFor(itemId);

  /// Re-evaluates needs against [ProgressStore] at `clock.nowMs()`.
  TownNeedReport inspectNeeds() {
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = computeUnlockedBuildingIds(level, situations);
    return evaluateNeeds(
      pack: pack,
      progress: progress,
      atMs: clock.nowMs(),
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: economyConfig.receptiveFirstMinPasses,
      suppressedAreas: suppressedNeedAreas,
    );
  }

  void emitEvent(TownEvent event) {
    if (!events.isClosed) {
      events.add(event);
    }
  }

  TownItem? itemByWordOrLemma(String wordId) {
    final direct = pack.items[wordId];
    if (direct != null) return direct;
    for (final item in pack.items.values) {
      if (item.lemma == wordId) return item;
    }
    return null;
  }

  bool hasActiveNeedForArea(NeedArea? area) {
    if (area != null) {
      if (suppressedNeedAreas.contains(area)) return false;
      final atMs = clock.nowMs();
      final earDue = progress.due(Skill.ear, at: atMs).toSet();
      final mouthDue = progress.due(Skill.mouth, at: atMs).toSet();
      final readDue = progress is TownProgressStore
          ? progress.due(Skill.read, at: atMs).toSet()
          : const <String>{};
      for (final item in pack.items.values) {
        if (!item.isCore || item.area != area) continue;
        if (!unlocks.isItemMet(progress, item)) continue;
        final key = cachedItemProgressKey(item);
        if (earDue.contains(key) || readDue.contains(key)) {
          return true;
        }
        if (mouthDue.contains(key) &&
            unlocks.isItemEligibleForSpeaking(
              progress,
              item,
              receptiveFirstMinPasses: economyConfig.receptiveFirstMinPasses,
            )) {
          return true;
        }
      }
      return false;
    }
    return inspectNeeds().hasAnyNeed;
  }

  void creditNeedClearedIfActive(NeedArea? area) {
    if (hasActiveNeedForArea(area)) {
      needsClearedToday += 1;
      if (slumpLevel > 0) {
        slumpLevel = recoverSlumpOnNeedCleared(slumpLevel);
      }
    }
  }

  Set<String> computeUnlockedBuildingIds(
    CefrLevel level,
    Set<String> unlockedSituations,
  ) {
    final homeId = activeHomeBuildingId;
    final stages = _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages;
    final kidMode = isA1KidMode;
    final unlocked = <String>{homeId};
    for (final building in pack.layout.buildings) {
      if (unlocks.isBuildingUnlocked(
        building: building,
        homeBuildingId: homeId,
        pack: pack,
        progress: progress,
        learnerLevel: level,
        unlockedSituations: unlockedSituations,
        config: economyConfig,
        unlockedA1Stages: stages,
        isA1KidMode: kidMode,
      )) {
        unlocked.add(building.id);
      }
    }
    return unlocked;
  }

  void refreshDailyWorld() {
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = computeUnlockedBuildingIds(level, situations);
    dailyState = refreshDailyState(
      pack: pack,
      rng: rng,
      config: economyConfig,
      unlockedBuildingIds: unlockedBuildings,
    );
  }

  TownSnapshot _buildSnapshot() {
    final nowMs = clock.nowMs();
    _lastSnapshotAtMs = nowMs;
    syncA1StageProgress();
    final level = unlocks.resolveLearnerLevel(
      progress,
      minimumLevel: initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: pack,
      progress: progress,
      learnerLevel: level,
      unlockThreshold: economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = computeUnlockedBuildingIds(level, situations);
    final needs = evaluateNeeds(
      pack: pack,
      progress: progress,
      atMs: nowMs,
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: economyConfig.receptiveFirstMinPasses,
      suppressedAreas: suppressedNeedAreas,
    );

    return TownSnapshot(
      currentBuildingId: currentBuildingId,
      currentRoomId: currentRoomId,
      timeBlock: timeBlock,
      townDay: townDay,
      learnerLevel: level,
      areaNeeds: needs.areaNeeds,
      buildingNeeds: needs.buildingNeeds,
      slumpTier: slumpTierForLevel(slumpLevel),
      activePrompt: activePrompt,
      homeItemStates: homeItemStates,
      ownedHomeItems: ownedHomeItems,
      activePlans: activePlans,
      money: money,
      appearance: appearance,
      unlockedBuildingIds: unlockedBuildings,
      quietMode: quietMode,
    );
  }

  void refreshSnapshotAndEmit({bool forceEmit = false}) {
    final next = _buildSnapshot();
    final changed = next != _snapshot;
    _snapshot = next;
    if ((changed || forceEmit) && !changes.isClosed) {
      changes.add(next);
    }
  }

  void refreshSnapshot() {
    _snapshot = _buildSnapshot();
  }

  void clearPromptState({bool emitSnapshot = false}) {
    activePrompt = null;
    activeChallenge = null;
    armedQuietBubbleOptionId = null;
    if (emitSnapshot) {
      refreshSnapshotAndEmit(forceEmit: true);
    }
  }

  void ensureWordMet(String key) {
    if (!progress.isMet(key)) {
      progress.markMet(key);
      newWordsMetToday += 1;
    }
  }
}
