import 'dart:async';
import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_plans.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_speech_matcher.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;
import 'package:coqui_world/src/utc_day.dart';

final class _ActiveChallenge {
  _ActiveChallenge({
    required this.targetWordId,
    required this.sceneItemIds,
    required this.speakingPromptText,
    this.speakingClipId,
    this.speakerId,
    this.correctionClipId,
    this.ruleId,
  });

  final String targetWordId;
  final List<String> sceneItemIds;
  final String speakingPromptText;
  final String? speakingClipId;
  final String? speakerId;
  final String? correctionClipId;
  final String? ruleId;
  bool firstPickGraded = false;
  String? pendingWrongItemId;
  String? pendingWrongSpokenText;
}

/// Pure-Dart headless Town simulation engine implementing [TownEngine].
class TownWorldEngine implements TownEngine {
  TownWorldEngine({
    required TownPack pack,
    required this._progress,
    required this._clock,
    required this._rng,
    String? homeBuildingId,
    CharacterAppearance? initialAppearance,
    int initialMoney = 0,
    int normalDailyNeedTarget = kDefaultNormalDailyNeedTarget,
    this._initialLearnerLevel,
    this._economyConfig = const TownEconomyConfig(),
    this._interactionConfig = const TownInteractionConfig(),
    this._quietMode = false,
    TownSave? initialSave,
  }) : _pack = pack,
       homeBuildingId = _resolveHomeBuildingId(pack, homeBuildingId),
       _normalDailyNeedTarget = normalDailyNeedTarget < 1
           ? 1
           : normalDailyNeedTarget,
       _appearance = initialAppearance ?? _defaultAppearance,
       _money = initialMoney {
    _currentBuildingId = this.homeBuildingId;
    _currentRoomId = _pack.layout
        .buildingById(this.homeBuildingId)
        ?.entryRoomId;
    _lastRealDayUtc = utcDayKey(_clock.nowMs());
    if (initialSave != null) {
      _loadSaveInternal(initialSave, emit: false);
    } else {
      _refreshDailyWorld();
      _state = _buildSnapshot();
    }
  }

  static final CharacterAppearance _defaultAppearance = CharacterAppearance(
    bodyId: 'default',
    skinToneId: 'default',
    hairId: 'default',
    hairColorId: 'default',
    accentColorId: 'default',
  );

  static String _resolveHomeBuildingId(TownPack pack, String? requested) {
    if (requested != null) return requested;
    if (pack.layout.buildingById('home') != null) return 'home';
    if (pack.layout.buildings.isNotEmpty) return pack.layout.buildings.first.id;
    return 'home';
  }

  final TownPack _pack;
  final ProgressStore _progress;
  final Clock _clock;
  final Rng _rng;
  final CefrLevel? _initialLearnerLevel;
  final TownEconomyConfig _economyConfig;
  final TownInteractionConfig _interactionConfig;
  final StreamController<TownSnapshot> _changes =
      StreamController<TownSnapshot>.broadcast();
  final StreamController<TownEvent> _events =
      StreamController<TownEvent>.broadcast();

  /// Building ID treated as the player's home.
  final String homeBuildingId;

  int _normalDailyNeedTarget;
  int _townDay = 1;
  TownTimeBlock _timeBlock = TownTimeBlock.morning;
  late String _currentBuildingId;
  String? _currentRoomId;
  int _money;
  int _slumpLevel = 0;
  late String _lastRealDayUtc;
  int _stopsCompletedInTownDay = 0;
  int _needsClearedToday = 0;
  int _newWordsMetToday = 0;
  int _newWordsMetYesterday = 0;
  int _bingeSurplus = 0;
  bool _quietMode;

  List<String> _ownedHomeItems = [];
  Map<String, bool> _homeItemStates = {};
  Map<String, String> _placedHomeItemSpots = {};
  Map<String, int> _purchasedConsumables = {};
  List<String> _paidExpenses = [];
  List<TownPlan> _activePlans = [];
  final Set<String> _recurringPlanIds = <String>{};
  final Set<String> _gradedPlanWordsToday = <String>{};
  final List<TownPlanResolvedEvent> _lastResolvedPlans =
      <TownPlanResolvedEvent>[];
  int _nextPlanSeq = 0;
  CharacterAppearance _appearance;
  Map<String, int> _dialogueCooldowns = {};
  Map<String, Object?> _externalWorldFlags = {};
  TownActivePrompt? _activePrompt;
  _ActiveChallenge? _activeChallenge;
  String? _armedQuietBubbleOptionId;
  late TownDailyState _dailyState;
  late TownSnapshot _state;

  @override
  TownSnapshot get state => _state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  /// Broadcast stream of every [TownEvent] emitted by [dispatch] and any
  /// [TownPlanResolvedEvent] resolved during clock/travel/stop transitions.
  Stream<TownEvent> get events => _events.stream;

  /// Plans resolved during the most recent plan-resolution pass.
  List<TownPlanResolvedEvent> get lastResolvedPlans =>
      List.unmodifiable(_lastResolvedPlans);

  /// The Quiet-mode reply option ID currently armed for preview, if any.
  String? get armedQuietBubbleOptionId => _armedQuietBubbleOptionId;

  /// Whether [optionId] is currently armed in a Quiet-mode reply prompt.
  bool isQuietBubbleArmed(String optionId) =>
      _armedQuietBubbleOptionId == optionId;

  int get slumpLevel => _slumpLevel;
  int get normalDailyNeedTarget => _normalDailyNeedTarget;
  String get lastRealDayUtc => _lastRealDayUtc;
  int get stopsCompletedInTownDay => _stopsCompletedInTownDay;
  int get needsClearedToday => _needsClearedToday;
  int get newWordsMetToday => _newWordsMetToday;
  bool get bingeImmunityActive =>
      _newWordsMetYesterday >= bingeNewWordThreshold(_normalDailyNeedTarget) ||
      _bingeSurplus > 0;
  TownDailyState get dailyState => _dailyState;

  /// Enables or disables Quiet mode, clearing incompatible active prompts.
  void setQuietMode(bool enabled) {
    if (_quietMode == enabled) return;
    _quietMode = enabled;
    if (enabled &&
        (_activePrompt?.kind == TownPromptKind.speaking ||
            _activePrompt?.kind == TownPromptKind.wrongItemConfirm)) {
      _activePrompt = null;
      _activeChallenge = null;
    } else if (!enabled && _activePrompt?.kind == TownPromptKind.quietChoice) {
      _activePrompt = null;
      _armedQuietBubbleOptionId = null;
    }
    _refreshSnapshotAndEmit(forceEmit: true);
  }

  /// Starts a listening challenge (3-4 object choices, grading `Skill.ear` on
  /// the first pick only) enforcing the max-1-due-word guard.
  TownActivePrompt startListeningChallenge({
    required String targetWordId,
    String? speakerId,
    List<String>? optionItemIds,
    int? choiceCount,
    String? promptText,
    String? clipId,
    String? correctionClipId,
    TownDialogueRule? rule,
    Iterable<String> lineWordIds = const [],
    Iterable<String> dueWordIds = const [],
  }) {
    syncClock();
    assertGradedLineMaxOneDueWord(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      targetWordId: targetWordId,
      lineWordIds: lineWordIds,
      dueWordIds: dueWordIds,
      rule: rule,
    );

    final options = buildListeningOptions(
      pack: _pack,
      rng: _rng,
      targetWordId: targetWordId,
      currentRoomId: _currentRoomId,
      explicitOptionItemIds: optionItemIds,
      desiredCount:
          choiceCount ?? _interactionConfig.defaultListeningChoiceCount,
    );

    final effectiveRule = _resolvePromptRule(
      targetWordId: targetWordId,
      speakerId: speakerId,
      explicitRule: rule,
    );
    if (effectiveRule != null && rule == null) {
      assertRuleMaxOneDueWord(effectiveRule);
    }

    final targetItem = _pack.items[targetWordId];
    final resolvedText =
        promptText ??
        (effectiveRule != null
            ? renderDialogueTemplate(
                _pack,
                effectiveRule.template,
                item: targetItem,
                speakerName: speakerId == null
                    ? null
                    : _pack.npcs[speakerId]?.name,
                buildingId: _currentBuildingId,
              )
            : displayLabelForItem(_pack, targetWordId));
    final resolvedClipId =
        clipId ?? effectiveRule?.clipId ?? clipIdForItem(_pack, targetWordId);

    if (effectiveRule != null && effectiveRule.cooldownTicks > 0) {
      _dialogueCooldowns[effectiveRule.id] = effectiveRule.cooldownTicks;
    }

    _armedQuietBubbleOptionId = null;
    _activePrompt = TownActivePrompt(
      kind: TownPromptKind.listening,
      speakerId: speakerId,
      text: resolvedText,
      clipId: resolvedClipId,
      dueWordId: targetWordId,
      options: options,
      allowQuietBubbles: false,
    );
    _activeChallenge = _ActiveChallenge(
      targetWordId: targetWordId,
      sceneItemIds: [
        for (final option in options)
          if (option.itemId != null) option.itemId!,
      ],
      speakingPromptText: resolvedText,
      speakingClipId: resolvedClipId,
      speakerId: speakerId,
      correctionClipId: correctionClipId ?? clipIdForItem(_pack, targetWordId),
      ruleId: effectiveRule?.id,
    );
    _refreshSnapshotAndEmit(forceEmit: true);
    return _activePrompt!;
  }

  /// Starts a speaking challenge (or delegates to [startListeningChallenge]
  /// when Quiet mode is active so `Skill.mouth` is never graded in Quiet mode).
  TownActivePrompt startSpeakingChallenge({
    required String targetWordId,
    String? speakerId,
    List<String>? sceneItemIds,
    String? promptText,
    String? clipId,
    TownDialogueRule? rule,
    Iterable<String> lineWordIds = const [],
    Iterable<String> dueWordIds = const [],
  }) {
    syncClock();
    assertGradedLineMaxOneDueWord(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      targetWordId: targetWordId,
      lineWordIds: lineWordIds,
      dueWordIds: dueWordIds,
      rule: rule,
    );

    if (_quietMode) {
      return startListeningChallenge(
        targetWordId: targetWordId,
        speakerId: speakerId,
        promptText: promptText,
        clipId: clipId,
        rule: rule,
        lineWordIds: lineWordIds,
        dueWordIds: dueWordIds,
      );
    }

    final effectiveRule = _resolvePromptRule(
      targetWordId: targetWordId,
      speakerId: speakerId,
      explicitRule: rule,
    );
    if (effectiveRule != null && rule == null) {
      assertRuleMaxOneDueWord(effectiveRule);
    }

    final targetItem = _pack.items[targetWordId];
    final resolvedText =
        promptText ??
        (effectiveRule != null
            ? renderDialogueTemplate(
                _pack,
                effectiveRule.template,
                item: targetItem,
                speakerName: speakerId == null
                    ? null
                    : _pack.npcs[speakerId]?.name,
                buildingId: _currentBuildingId,
              )
            : displayLabelForItem(_pack, targetWordId));
    final resolvedClipId =
        clipId ?? effectiveRule?.clipId ?? clipIdForItem(_pack, targetWordId);

    if (effectiveRule != null && effectiveRule.cooldownTicks > 0) {
      _dialogueCooldowns[effectiveRule.id] = effectiveRule.cooldownTicks;
    }

    final resolvedSceneIds = sceneItemIds != null
        ? List<String>.from(sceneItemIds)
        : _collectCurrentSceneItemIds();

    _armedQuietBubbleOptionId = null;
    _activePrompt = TownActivePrompt(
      kind: TownPromptKind.speaking,
      speakerId: speakerId,
      text: resolvedText,
      clipId: resolvedClipId,
      dueWordId: targetWordId,
      options: const [],
      allowQuietBubbles: false,
    );
    _activeChallenge = _ActiveChallenge(
      targetWordId: targetWordId,
      sceneItemIds: resolvedSceneIds,
      speakingPromptText: resolvedText,
      speakingClipId: resolvedClipId,
      speakerId: speakerId,
      correctionClipId: clipIdForItem(_pack, targetWordId),
      ruleId: effectiveRule?.id,
    );
    _refreshSnapshotAndEmit(forceEmit: true);
    return _activePrompt!;
  }

  /// Starts a Quiet-mode non-object reply bubble prompt (2-3 target-language
  /// options). Returns `null` when Quiet mode is inactive or learner is `A1`.
  TownActivePrompt? startQuietBubblePrompt({
    required String speakerId,
    required String promptText,
    required List<TownPromptOption> options,
    String? clipId,
  }) {
    syncClock();
    if (options.length < kMinQuietBubbleChoices ||
        options.length > kMaxQuietBubbleChoices ||
        options.any((option) => option.label.trim().isEmpty)) {
      throw ArgumentError.value(
        options,
        'options',
        'Quiet-mode reply prompts require $kMinQuietBubbleChoices-'
            '$kMaxQuietBubbleChoices non-empty options.',
      );
    }
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    if (!_quietMode || level.index < CefrLevel.a2.index) {
      return null;
    }
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;
    _activePrompt = TownActivePrompt(
      kind: TownPromptKind.quietChoice,
      speakerId: speakerId,
      text: promptText,
      clipId: clipId,
      dueWordId: null,
      options: options,
      allowQuietBubbles: true,
    );
    _refreshSnapshotAndEmit(forceEmit: true);
    return _activePrompt;
  }

  /// Confirms the wrong spoken valid item during a `wrongItemConfirm` prompt,
  /// recording a clean `Skill.mouth` miss on the due target word.
  TownEvent confirmWrongSpokenItem() {
    if (_activePrompt?.kind != TownPromptKind.wrongItemConfirm) {
      const event = TownNoOpEvent(reason: 'no_wrong_item_confirm');
      _emitEvent(event);
      return event;
    }
    return dispatch(const SubmitListeningPick(kWrongItemConfirmOptionId));
  }

  /// Returns from a `wrongItemConfirm` prompt back to the active speaking
  /// prompt without recording a miss.
  TownEvent retrySpeakingPrompt() {
    if (_activePrompt?.kind != TownPromptKind.wrongItemConfirm) {
      const event = TownNoOpEvent(reason: 'no_wrong_item_confirm');
      _emitEvent(event);
      return event;
    }
    return dispatch(const SubmitListeningPick(kWrongItemRetryOptionId));
  }

  /// Schedules a Town intention/plan for [wordId] at [buildingId].
  TownPlan schedulePlan({
    required String wordId,
    required String buildingId,
    TownPlanKind? kind,
    int? townDay,
    TownTimeBlock? timeBlock,
    String? id,
  }) {
    syncClock();
    if (_pack.layout.buildings.isNotEmpty &&
        _pack.layout.buildingById(buildingId) == null) {
      throw ArgumentError.value(
        buildingId,
        'buildingId',
        'Unknown buildingId "$buildingId".',
      );
    }
    final slot = resolveScheduledSlot(
      currentTownDay: _townDay,
      currentTimeBlock: _timeBlock,
      kind: kind,
      townDay: townDay,
      timeBlock: timeBlock,
    );
    final planId = id ?? 'plan_${++_nextPlanSeq}';
    final plan = TownPlan(
      id: planId,
      wordId: wordId,
      buildingId: buildingId,
      townDay: slot.townDay,
      timeBlock: slot.timeBlock,
    );
    _activePlans.add(plan);
    if (kind == TownPlanKind.recurring) {
      _recurringPlanIds.add(plan.id);
    }
    _refreshSnapshotAndEmit(forceEmit: true);
    return plan;
  }

  /// Evaluates all active plans against the current Town day, time block, and
  /// building, returning any newly resolved plan events.
  List<TownPlanResolvedEvent> resolvePlans() {
    final resolvedDuringSync = <TownPlanResolvedEvent>[];
    final passOut = _syncClockInternal(
      emit: true,
      resolvedPlansOut: resolvedDuringSync,
    );
    if (passOut != null) {
      final resolvedAfter = _resolvePlansInternal(clearIfEmpty: false);
      if (resolvedAfter.isNotEmpty) {
        _refreshSnapshotAndEmit(forceEmit: true);
        final combined = [...resolvedDuringSync, ...resolvedAfter];
        _lastResolvedPlans
          ..clear()
          ..addAll(combined);
        return List.unmodifiable(combined);
      }
      return List.unmodifiable(resolvedDuringSync);
    }
    final resolved = _resolvePlansInternal();
    if (resolved.isNotEmpty) {
      _refreshSnapshotAndEmit(forceEmit: true);
    }
    return List.unmodifiable(resolved);
  }

  Set<String> get unlockedSituations {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    return unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
  }

  /// Capabilities enabled by home items currently placed at home.
  Set<String> get activeHomeCapabilities {
    final caps = <String>{};
    for (final entry in _homeItemStates.entries) {
      if (!entry.value) continue;
      final item = _pack.items[entry.key];
      if (item != null) {
        caps.addAll(_economyConfig.capabilitiesForItem(item));
      } else {
        final configured = _economyConfig.homeItemCapabilities[entry.key];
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
    if (buildingId == homeBuildingId) return true;
    final building = _pack.layout.buildingById(buildingId);
    if (building == null) return false;
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    return unlocks.isBuildingUnlocked(
      building: building,
      homeBuildingId: homeBuildingId,
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockedSituations: situations,
      config: _economyConfig,
    );
  }

  bool isItemUnlocked(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return false;
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    return unlocks.isItemUnlocked(
      item: item,
      learnerLevel: level,
      unlockedSituations: situations,
    );
  }

  bool isSituationUnlocked(String situationId) =>
      unlockedSituations.contains(unlocks.normalizeSituationId(situationId));

  bool isItemEligibleForSpeaking(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return false;
    return unlocks.isItemEligibleForSpeaking(
      _progress,
      item,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  Set<Skill> eligibleSkillsFor(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return const {Skill.ear, Skill.read};
    return unlocks.eligibleSkillsForItem(
      _progress,
      item,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  int priceOf(String itemId) => _economyConfig.priceFor(itemId);

  /// Re-evaluates needs against [ProgressStore] at `clock.nowMs()`.
  TownNeedReport inspectNeeds() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    return evaluateNeeds(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  /// Synchronizes the engine with the real UTC clock, rolling over any elapsed
  /// days through the slump machine and refreshing [state].
  TownDayAdvancedEvent? syncClock() => _syncClockInternal(emit: true);

  TownDayAdvancedEvent? _syncClockInternal({
    required bool emit,
    bool forceEmit = false,
    List<TownPlanResolvedEvent>? resolvedPlansOut,
  }) {
    final currentDay = utcDayKey(_clock.nowMs());
    final daysElapsed = daysBetweenUtcKeys(_lastRealDayUtc, currentDay);
    TownDayAdvancedEvent? passOutEvent;

    if (daysElapsed > 0) {
      final level = unlocks.resolveLearnerLevel(
        _progress,
        minimumLevel: _initialLearnerLevel,
      );
      final situations = unlocks.computeUnlockedSituations(
        pack: _pack,
        progress: _progress,
        learnerLevel: level,
        unlockThreshold: _economyConfig.situationUnlockThreshold,
      );
      final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);

      final prevNeeds = evaluateNeeds(
        pack: _pack,
        progress: _progress,
        atMs: utcDayEndMs(_lastRealDayUtc),
        unlockedBuildingIds: unlockedBuildings,
        receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
      );

      final rollover = evaluateRealDayRollover(
        currentSlumpLevel: _slumpLevel,
        daysElapsed: daysElapsed,
        hadActiveNeedsOnPreviousDay: prevNeeds.hasAnyNeed,
        hasActiveNeedsOnSkippedDay: (offset) {
          final skippedDay = addUtcDays(_lastRealDayUtc, offset);
          final report = evaluateNeeds(
            pack: _pack,
            progress: _progress,
            atMs: utcDayEndMs(skippedDay),
            unlockedBuildingIds: unlockedBuildings,
            receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
          );
          return report.hasAnyNeed;
        },
        needsClearedPreviousDay: _needsClearedToday,
        normalDailyNeedTarget: _normalDailyNeedTarget,
        newWordsMetPreviousDay: _newWordsMetToday,
        newWordsMetDayBefore: _newWordsMetYesterday,
        bingeSurplus: _bingeSurplus,
      );

      _slumpLevel = rollover.slumpLevel;
      _newWordsMetYesterday = rollover.newWordsMetYesterday;
      _bingeSurplus = rollover.bingeSurplus;
      _lastRealDayUtc = currentDay;
      _needsClearedToday = 0;
      _newWordsMetToday = 0;
      _gradedPlanWordsToday.clear();

      if (rollover.passedOut) {
        _currentBuildingId = homeBuildingId;
        _currentRoomId = _pack.layout.buildingById(homeBuildingId)?.entryRoomId;
        _activePrompt = null;
        _activeChallenge = null;
        _armedQuietBubbleOptionId = null;
        _townDay += 1;
        _timeBlock = TownTimeBlock.morning;
        _stopsCompletedInTownDay = 0;
        _refreshDailyWorld();
        final resolved = _resolvePlansInternal();
        if (resolvedPlansOut != null) {
          resolvedPlansOut.addAll(resolved);
        }
        passOutEvent = TownDayAdvancedEvent(
          townDay: _townDay,
          timeBlock: TownTimeBlock.morning,
          passedOut: true,
        );
      }
    }

    if (emit) {
      _refreshSnapshotAndEmit(forceEmit: forceEmit || passOutEvent != null);
    } else {
      _state = _buildSnapshot();
    }
    return passOutEvent;
  }

  /// Marks [wordId] met in [ProgressStore] if not already met, tracks new-word
  /// daily volume for binge-day immunity, and refreshes [state].
  void recordWordMet(String wordId) {
    syncClock();
    if (!_progress.isMet(wordId)) {
      _progress.markMet(wordId);
      _newWordsMetToday += 1;
    }
    _refreshSnapshotAndEmit();
  }

  /// Completes a Town stop/activity, stepping the town clock forward (clamped at
  /// [TownTimeBlock.night]) and optionally stepping down slump.
  TownDayAdvancedEvent completeStop({
    NeedArea? clearedNeedArea,
    int rewardMoney = 0,
    bool countsAsNeed = true,
  }) {
    final passOut = syncClock();
    if (passOut != null) return passOut;
    if (rewardMoney > 0) {
      _money += rewardMoney;
    }
    if (countsAsNeed) {
      _creditNeedClearedIfActive(clearedNeedArea);
    }
    _stopsCompletedInTownDay += 1;
    _timeBlock = _nextTimeBlock(_timeBlock);
    _resolvePlansInternal();
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _townDay,
      timeBlock: _timeBlock,
      passedOut: false,
    );
  }

  /// Pays an expense such as rent or a bill.
  TownEvent payExpense({
    required String expenseId,
    required int amount,
    NeedArea? clearedNeedArea,
    bool advanceTownClock = true,
  }) {
    final passOut = syncClock();
    if (passOut != null) return passOut;
    if (amount <= 0) {
      return const TownNoOpEvent(reason: 'invalid_amount');
    }
    if (_paidExpenses.contains(expenseId)) {
      return const TownNoOpEvent(reason: 'already_paid');
    }
    if (_money < amount) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }
    _money -= amount;
    _paidExpenses.add(expenseId);
    if (clearedNeedArea != null) {
      _creditNeedClearedIfActive(clearedNeedArea);
    }
    if (advanceTownClock) {
      _stopsCompletedInTownDay += 1;
      _timeBlock = _nextTimeBlock(_timeBlock);
      _resolvePlansInternal();
    }
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: expenseId,
      money: _money,
      placed: false,
    );
  }

  @override
  TownEvent dispatch(TownCommand cmd) {
    final passOut = syncClock();
    if (passOut != null) {
      _emitEvent(passOut);
      return passOut;
    }

    final event = switch (cmd) {
      TravelTo() => _handleTravelTo(cmd),
      SleepAtHome() => _handleSleepAtHome(),
      BuyItem() => _handleBuyItem(cmd),
      PlaceHomeItem() => _handlePlaceHomeItem(cmd),
      UpdateAppearance() => _handleUpdateAppearance(cmd),
      WalkAway() => _handleWalkAway(),
      RepeatPrompt() => _handleRepeatPrompt(),
      TapObject() => _handleTapObject(cmd),
      TapPerson() => _handleTapPerson(cmd),
      SubmitListeningPick() => _handleSubmitListeningPick(cmd),
      SubmitSpeech() => _handleSubmitSpeech(cmd),
      SubmitQuietBubble() => _handleSubmitQuietBubble(cmd),
    };
    _emitEvent(event);
    return event;
  }

  TownEvent _handleTravelTo(TravelTo cmd) {
    final targetBuilding = _pack.layout.buildingById(cmd.buildingId);
    if (targetBuilding == null) {
      return const TownNoOpEvent(reason: 'unknown_building');
    }
    if (!isBuildingUnlocked(cmd.buildingId)) {
      return const TownNoOpEvent(reason: 'building_locked');
    }

    final targetRoomId = cmd.roomId ?? targetBuilding.entryRoomId;
    if (_pack.rooms.isNotEmpty) {
      final room = _pack.rooms[targetRoomId];
      if (room == null || room.buildingId != targetBuilding.id) {
        return const TownNoOpEvent(reason: 'unknown_room');
      }
    }

    final fromBuildingId = _currentBuildingId;
    final fromNodeId = _pack.layout.buildingById(fromBuildingId)?.nodeId;
    final routeStreetIds = fromNodeId == null
        ? const <String>[]
        : _shortestStreetPath(fromNodeId, targetBuilding.nodeId);

    _currentBuildingId = targetBuilding.id;
    _currentRoomId = targetRoomId;
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;
    _resolvePlansInternal();
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownTravelledEvent(
      fromBuildingId: fromBuildingId,
      toBuildingId: targetBuilding.id,
      roomId: targetRoomId,
      routeStreetIds: routeStreetIds,
    );
  }

  TownEvent _handleSleepAtHome() {
    if (_currentBuildingId != homeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    _townDay += 1;
    _timeBlock = TownTimeBlock.morning;
    _stopsCompletedInTownDay = 0;
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;

    final nextCooldowns = <String, int>{};
    for (final entry in _dialogueCooldowns.entries) {
      final nextValue = entry.value - 1;
      if (nextValue > 0) {
        nextCooldowns[entry.key] = nextValue;
      }
    }
    _dialogueCooldowns = nextCooldowns;

    _refreshDailyWorld();
    _resolvePlansInternal();
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _townDay,
      timeBlock: TownTimeBlock.morning,
      passedOut: false,
    );
  }

  TownEvent _handleBuyItem(BuyItem cmd) {
    if (cmd.count <= 0) {
      return const TownNoOpEvent(reason: 'invalid_count');
    }
    final item = _pack.items[cmd.itemId];
    if (item == null) {
      return const TownNoOpEvent(reason: 'unknown_item');
    }
    if (!isItemUnlocked(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_locked');
    }

    final isHome = _economyConfig.isHomeItem(item);
    if (isHome) {
      if (cmd.count != 1) {
        return const TownNoOpEvent(reason: 'invalid_count');
      }
      if (_ownedHomeItems.contains(cmd.itemId)) {
        return const TownNoOpEvent(reason: 'already_owned');
      }
    }

    final stock = _dailyState.shopStock[_currentBuildingId];
    if (stock == null || !stock.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'out_of_stock');
    }

    final totalCost = _economyConfig.priceFor(cmd.itemId) * cmd.count;
    if (_money < totalCost) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }

    _money -= totalCost;
    if (isHome) {
      _ownedHomeItems.add(cmd.itemId);
      _homeItemStates.putIfAbsent(cmd.itemId, () => false);
    } else {
      _purchasedConsumables[cmd.itemId] =
          (_purchasedConsumables[cmd.itemId] ?? 0) + cmd.count;
    }

    if (_activePrompt?.kind == TownPromptKind.wrongItemConfirm &&
        cmd.itemId == _activeChallenge?.pendingWrongItemId) {
      final challenge = _activeChallenge!;
      final targetWordId = _activePrompt!.dueWordId!;
      final key = canonicalProgressKey(_progress, _pack, targetWordId);
      if (!_progress.isMet(key)) {
        _progress.markMet(key);
        _newWordsMetToday += 1;
      }
      _progress.answer(key, Skill.mouth, ok: false);
      final feedback = _resolveSpeechOutcomeFeedback(
        event: 'speech_missed',
        item: _pack.items[cmd.itemId],
        speakerId: _activePrompt!.speakerId,
        fallbackText:
            _pack.signs[_interactionConfig.confirmWrongOptionSignKey] ??
            displayLabelForItem(_pack, cmd.itemId),
        fallbackClipId: clipIdForItem(_pack, cmd.itemId),
      );
      _activePrompt = null;
      _activeChallenge = null;
      _armedQuietBubbleOptionId = null;
      _emitEvent(
        TownSpeechOutcomeEvent(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.missed,
          matchedItemId: cmd.itemId,
          spokenText: challenge.pendingWrongSpokenText,
          responseText: feedback.text,
          clipId: feedback.clipId,
        ),
      );
    }

    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _money,
      placed: false,
    );
  }

  TownEvent _handlePlaceHomeItem(PlaceHomeItem cmd) {
    if (_currentBuildingId != homeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    if (!_ownedHomeItems.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_not_owned');
    }
    if (cmd.spotId != null) {
      final room = _currentRoomId == null ? null : _pack.rooms[_currentRoomId];
      if (room != null &&
          room.spots.isNotEmpty &&
          !room.spots.containsKey(cmd.spotId)) {
        return const TownNoOpEvent(reason: 'unknown_spot');
      }
    }

    _homeItemStates[cmd.itemId] = true;
    _placedHomeItemSpots[cmd.itemId] = cmd.spotId ?? '';
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _money,
      placed: true,
      spotId: cmd.spotId,
    );
  }

  TownEvent _handleUpdateAppearance(UpdateAppearance cmd) {
    for (final gearId in cmd.appearance.gearIds) {
      if (_pack.items.containsKey(gearId) && !isItemUnlocked(gearId)) {
        return const TownNoOpEvent(reason: 'gear_locked');
      }
    }
    _appearance = cmd.appearance;
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownAppearanceUpdatedEvent(appearance: cmd.appearance);
  }

  TownEvent _handleWalkAway() {
    if (_activePrompt != null ||
        _activeChallenge != null ||
        _armedQuietBubbleOptionId != null) {
      _activePrompt = null;
      _activeChallenge = null;
      _armedQuietBubbleOptionId = null;
      _refreshSnapshotAndEmit(forceEmit: true);
    }
    return const TownNoOpEvent(reason: 'walked_away');
  }

  TownEvent _handleRepeatPrompt() {
    final prompt = _activePrompt;
    if (prompt == null) {
      return const TownNoOpEvent(reason: 'no_active_prompt');
    }
    return TownDialogueEvent(
      speakerId: prompt.speakerId ?? 'narrator',
      text: prompt.text,
      clipId: prompt.clipId,
      ruleId: _activeChallenge?.ruleId,
      dueWordId: prompt.dueWordId,
    );
  }

  TownEvent _handleTapObject(TapObject cmd) {
    final room = _currentRoomId == null ? null : _pack.rooms[_currentRoomId];
    TownTouchArea? matchedArea;
    if (room != null) {
      for (final area in room.touchAreas) {
        if (area.id == cmd.touchAreaId) {
          matchedArea = area;
          break;
        }
      }
      if (matchedArea == null) {
        return const TownNoOpEvent(reason: 'unknown_touch_area');
      }
    }

    final resolvedItemId = cmd.itemId ?? matchedArea?.itemId;
    if (_activePrompt?.kind == TownPromptKind.listening &&
        resolvedItemId != null &&
        _activePrompt!.options.any(
          (o) => o.itemId == resolvedItemId || o.id == resolvedItemId,
        )) {
      return _handleSubmitListeningPick(SubmitListeningPick(resolvedItemId));
    }

    final item = resolvedItemId == null ? null : _pack.items[resolvedItemId];
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final rule = selectDialogueRule(
      pack: _pack,
      event: 'tap_object',
      buildingId: _currentBuildingId,
      timeBlock: _timeBlock,
      needArea: item?.area,
      learnerLevel: level,
      cooldowns: _dialogueCooldowns,
    );
    if (rule != null && rule.cooldownTicks > 0) {
      _dialogueCooldowns[rule.id] = rule.cooldownTicks;
    }

    final clipId =
        rule?.clipId ??
        (resolvedItemId == null ? null : clipIdForItem(_pack, resolvedItemId));
    final label = item != null
        ? displayLabelForItem(_pack, item.id)
        : (_pack.signs[cmd.touchAreaId] ?? resolvedItemId);

    return TownObjectReactedEvent(
      touchAreaId: cmd.touchAreaId,
      itemId: resolvedItemId,
      clipId: clipId,
      label: label,
    );
  }

  TownEvent _handleTapPerson(TapPerson cmd) {
    final npc = _pack.npcs[cmd.npcId];
    if (npc == null) {
      return const TownNoOpEvent(reason: 'unknown_npc');
    }
    final presentAtBuilding =
        npc.homeBuildingId == _currentBuildingId ||
        (_dailyState.npcPresence[_currentBuildingId]?.contains(cmd.npcId) ??
            false);
    if (!presentAtBuilding) {
      return const TownNoOpEvent(reason: 'npc_not_present');
    }

    final targetId = _findDueRoomItemId();
    if (targetId != null) {
      final TownActivePrompt prompt;
      if (_quietMode) {
        prompt = startListeningChallenge(
          targetWordId: targetId,
          speakerId: cmd.npcId,
        );
      } else if (isItemEligibleForSpeaking(targetId) &&
          isWordDueInProgress(
            _progress,
            _pack,
            targetId,
            atMs: _clock.nowMs(),
            skill: Skill.mouth,
          )) {
        prompt = startSpeakingChallenge(
          targetWordId: targetId,
          speakerId: cmd.npcId,
        );
      } else {
        prompt = startListeningChallenge(
          targetWordId: targetId,
          speakerId: cmd.npcId,
        );
      }
      return TownDialogueEvent(
        speakerId: cmd.npcId,
        text: prompt.text,
        clipId: prompt.clipId,
        ruleId: _activeChallenge?.ruleId,
        dueWordId: targetId,
      );
    }

    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final greetingRule = selectDialogueRule(
      pack: _pack,
      event: 'greet',
      speakerId: cmd.npcId,
      buildingId: _currentBuildingId,
      timeBlock: _timeBlock,
      learnerLevel: level,
      cooldowns: _dialogueCooldowns,
    );
    if (greetingRule != null && greetingRule.cooldownTicks > 0) {
      _dialogueCooldowns[greetingRule.id] = greetingRule.cooldownTicks;
    }
    final greetingText = greetingRule != null
        ? renderDialogueTemplate(
            _pack,
            greetingRule.template,
            speakerName: npc.name,
            buildingId: _currentBuildingId,
          )
        : npc.name;
    final greetingClipId = greetingRule?.clipId;

    if (_quietMode && level.index >= CefrLevel.a2.index) {
      final quietOptions =
          _interactionConfig.quietReplyOptionsBySpeaker[cmd.npcId];
      if (quietOptions != null &&
          quietOptions.length >= kMinQuietBubbleChoices &&
          quietOptions.length <= kMaxQuietBubbleChoices) {
        startQuietBubblePrompt(
          speakerId: cmd.npcId,
          promptText: greetingText,
          options: quietOptions,
          clipId: greetingClipId,
        );
        return TownDialogueEvent(
          speakerId: cmd.npcId,
          text: greetingText,
          clipId: greetingClipId,
          ruleId: greetingRule?.id,
          dueWordId: null,
        );
      }
    }

    return TownDialogueEvent(
      speakerId: cmd.npcId,
      text: greetingText,
      clipId: greetingClipId,
      ruleId: greetingRule?.id,
    );
  }

  TownEvent _handleSubmitListeningPick(SubmitListeningPick cmd) {
    final prompt = _activePrompt;
    if (prompt?.kind == TownPromptKind.wrongItemConfirm) {
      final challenge = _activeChallenge!;
      final targetWordId = prompt!.dueWordId!;
      if (cmd.itemId == kWrongItemRetryOptionId) {
        _activePrompt = TownActivePrompt(
          kind: TownPromptKind.speaking,
          speakerId: challenge.speakerId ?? prompt.speakerId,
          text: challenge.speakingPromptText,
          clipId: challenge.speakingClipId,
          dueWordId: targetWordId,
          options: const [],
          allowQuietBubbles: false,
        );
        challenge.pendingWrongItemId = null;
        challenge.pendingWrongSpokenText = null;
        _refreshSnapshotAndEmit(forceEmit: true);
        return TownDialogueEvent(
          speakerId: _activePrompt!.speakerId ?? 'narrator',
          text: _activePrompt!.text,
          clipId: _activePrompt!.clipId,
          ruleId: challenge.ruleId,
          dueWordId: targetWordId,
        );
      }
      if (cmd.itemId == kWrongItemConfirmOptionId ||
          cmd.itemId == challenge.pendingWrongItemId) {
        final key = canonicalProgressKey(_progress, _pack, targetWordId);
        if (!_progress.isMet(key)) {
          _progress.markMet(key);
          _newWordsMetToday += 1;
        }
        _progress.answer(key, Skill.mouth, ok: false);
        final wrongId = challenge.pendingWrongItemId;
        final spokenText = challenge.pendingWrongSpokenText;
        final feedback = _resolveSpeechOutcomeFeedback(
          event: 'speech_missed',
          item: wrongId == null ? null : _pack.items[wrongId],
          speakerId: prompt.speakerId,
          fallbackText:
              _pack.signs[_interactionConfig.confirmWrongOptionSignKey] ??
              (wrongId == null ? null : displayLabelForItem(_pack, wrongId)),
          fallbackClipId: wrongId == null
              ? null
              : clipIdForItem(_pack, wrongId),
        );
        _activePrompt = null;
        _activeChallenge = null;
        _armedQuietBubbleOptionId = null;
        _refreshSnapshotAndEmit(forceEmit: true);
        return TownSpeechOutcomeEvent(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.missed,
          matchedItemId: wrongId,
          spokenText: spokenText,
          responseText: feedback.text,
          clipId: feedback.clipId,
        );
      }
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (prompt?.kind != TownPromptKind.listening) {
      return const TownNoOpEvent(reason: 'no_listening_prompt');
    }

    TownPromptOption? matchedOption;
    for (final option in prompt!.options) {
      if (option.itemId == cmd.itemId || option.id == cmd.itemId) {
        matchedOption = option;
        break;
      }
    }
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    final pickedId = matchedOption.itemId ?? matchedOption.id;
    final targetWordId = prompt.dueWordId!;
    final correct = pickedId == targetWordId;
    final challenge = _activeChallenge!;

    if (!challenge.firstPickGraded) {
      challenge.firstPickGraded = true;
      final atMs = _clock.nowMs();
      final key = canonicalProgressKey(_progress, _pack, targetWordId);
      final targetArea = _pack.items[targetWordId]?.area;
      final targetWasDueForEar = isWordDueInProgress(
        _progress,
        _pack,
        targetWordId,
        atMs: atMs,
        skill: Skill.ear,
      );
      final hadActiveNeed =
          targetWasDueForEar && _hasActiveNeedForArea(targetArea);
      if (!_progress.isMet(key)) {
        _progress.markMet(key);
        _newWordsMetToday += 1;
      }
      _progress.answer(key, Skill.ear, ok: correct);
      if (correct &&
          hadActiveNeed &&
          !isWordDueInProgress(
            _progress,
            _pack,
            targetWordId,
            atMs: atMs,
            skill: Skill.ear,
          )) {
        _needsClearedToday += 1;
        if (_slumpLevel > 0) {
          _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
        }
      }
    }

    if (correct) {
      _activePrompt = null;
      _activeChallenge = null;
      _armedQuietBubbleOptionId = null;
      _refreshSnapshotAndEmit(forceEmit: true);
      return TownListeningOutcomeEvent(
        targetWordId: targetWordId,
        pickedItemId: pickedId,
        correct: true,
      );
    }

    final correctionClipId =
        challenge.correctionClipId ?? clipIdForItem(_pack, targetWordId);
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownListeningOutcomeEvent(
      targetWordId: targetWordId,
      pickedItemId: pickedId,
      correct: false,
      correctionClipId: correctionClipId,
    );
  }

  TownEvent _handleSubmitSpeech(SubmitSpeech cmd) {
    if (_quietMode) {
      return const TownNoOpEvent(reason: 'quiet_mode_no_speaking');
    }
    final prompt = _activePrompt;
    if (prompt == null ||
        (prompt.kind != TownPromptKind.speaking &&
            prompt.kind != TownPromptKind.wrongItemConfirm)) {
      return const TownNoOpEvent(reason: 'no_speaking_prompt');
    }

    final challenge = _activeChallenge!;
    final targetWordId = prompt.dueWordId!;
    final match = matchTopOneSpeech(
      pack: _pack,
      result: cmd.result,
      targetWordId: targetWordId,
      sceneItemIds: challenge.sceneItemIds,
      minConfidence: _interactionConfig.minSpeechConfidence,
    );

    switch (match.kind) {
      case TownSpeechOutcomeKind.accepted:
        final atMs = _clock.nowMs();
        final key = canonicalProgressKey(_progress, _pack, targetWordId);
        final targetItem = _pack.items[targetWordId];
        final targetWasDueForMouth =
            isItemEligibleForSpeaking(targetWordId) &&
            isWordDueInProgress(
              _progress,
              _pack,
              targetWordId,
              atMs: atMs,
              skill: Skill.mouth,
            );
        final hadActiveNeed =
            targetWasDueForMouth && _hasActiveNeedForArea(targetItem?.area);
        if (!_progress.isMet(key)) {
          _progress.markMet(key);
          _newWordsMetToday += 1;
        }
        _progress.answer(key, Skill.mouth, ok: true);
        if (hadActiveNeed &&
            !isWordDueInProgress(
              _progress,
              _pack,
              targetWordId,
              atMs: atMs,
              skill: Skill.mouth,
            )) {
          _needsClearedToday += 1;
          if (_slumpLevel > 0) {
            _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
          }
        }
        final feedback = _resolveSpeechOutcomeFeedback(
          event: 'speech_accepted',
          item: targetItem,
          speakerId: prompt.speakerId,
          fallbackText: _pack.language.micWords['right'],
          fallbackClipId: clipIdForItem(_pack, targetWordId),
        );
        _activePrompt = null;
        _activeChallenge = null;
        _armedQuietBubbleOptionId = null;
        _refreshSnapshotAndEmit(forceEmit: true);
        return TownSpeechOutcomeEvent(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.accepted,
          matchedItemId: targetWordId,
          spokenText: match.spokenText,
          responseText: feedback.text,
          clipId: feedback.clipId,
        );

      case TownSpeechOutcomeKind.wrongValidItem:
        final wrongItemId = match.matchedItemId!;
        final wrongItem = _pack.items[wrongItemId];
        final feedback = _resolveSpeechOutcomeFeedback(
          event: 'wrong_item',
          item: wrongItem,
          speakerId: prompt.speakerId,
          fallbackText:
              _pack.signs[_interactionConfig.wrongItemSignKey] ??
              displayLabelForItem(_pack, wrongItemId),
          fallbackClipId: clipIdForItem(_pack, wrongItemId),
        );
        final retryLabel =
            _pack.signs[_interactionConfig.retryOptionSignKey] ??
            _pack.language.micWords['notYet'] ??
            kWrongItemRetryOptionId;
        challenge.pendingWrongItemId = wrongItemId;
        challenge.pendingWrongSpokenText = match.spokenText;
        _activePrompt = TownActivePrompt(
          kind: TownPromptKind.wrongItemConfirm,
          speakerId: prompt.speakerId,
          text: feedback.text ?? displayLabelForItem(_pack, wrongItemId),
          clipId: feedback.clipId,
          dueWordId: targetWordId,
          options: [
            TownPromptOption(
              id: kWrongItemConfirmOptionId,
              label: displayLabelForItem(_pack, wrongItemId),
              clipId: clipIdForItem(_pack, wrongItemId),
              itemId: wrongItemId,
            ),
            TownPromptOption(id: kWrongItemRetryOptionId, label: retryLabel),
          ],
          allowQuietBubbles: false,
        );
        _refreshSnapshotAndEmit(forceEmit: true);
        return TownSpeechOutcomeEvent(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.wrongValidItem,
          matchedItemId: wrongItemId,
          spokenText: match.spokenText,
          responseText: feedback.text,
          clipId: feedback.clipId,
        );

      case TownSpeechOutcomeKind.unrecognized:
      case TownSpeechOutcomeKind.missed:
        final feedback = _resolveSpeechOutcomeFeedback(
          event: 'unrecognized',
          item: _pack.items[targetWordId],
          speakerId: prompt.speakerId,
          fallbackText:
              _pack.signs[_interactionConfig.unrecognizedSignKey] ??
              _pack.language.micWords['notYet'] ??
              _interactionConfig.unrecognizedSignKey,
          fallbackClipId: null,
        );
        return TownSpeechOutcomeEvent(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.unrecognized,
          spokenText: match.spokenText,
          responseText: feedback.text,
          clipId: feedback.clipId,
        );
    }
  }

  TownEvent _handleSubmitQuietBubble(SubmitQuietBubble cmd) {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    if (level.index < CefrLevel.a2.index) {
      return const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1');
    }
    if (!_quietMode) {
      return const TownNoOpEvent(reason: 'quiet_mode_inactive');
    }
    final prompt = _activePrompt;
    if (prompt == null ||
        prompt.kind != TownPromptKind.quietChoice ||
        !prompt.allowQuietBubbles) {
      return const TownNoOpEvent(reason: 'no_quiet_prompt');
    }

    TownPromptOption? matchedOption;
    for (final option in prompt.options) {
      if (option.id == cmd.optionId) {
        matchedOption = option;
        break;
      }
    }
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (_armedQuietBubbleOptionId != matchedOption.id) {
      _armedQuietBubbleOptionId = matchedOption.id;
      return TownQuietReplyEvent(
        optionId: matchedOption.id,
        text: matchedOption.label,
        clipId: matchedOption.clipId,
      );
    }

    _armedQuietBubbleOptionId = null;
    _activePrompt = null;
    _activeChallenge = null;
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownQuietReplyEvent(
      optionId: matchedOption.id,
      text: matchedOption.label,
      clipId: matchedOption.clipId,
    );
  }

  @override
  TownSave exportSave() {
    final sortedRecurring = [..._recurringPlanIds]..sort();
    final sortedGradedToday = [..._gradedPlanWordsToday]..sort();
    final worldFlags = <String, Object?>{
      ..._externalWorldFlags,
      'world.homeItemStates': Map<String, bool>.from(_homeItemStates),
      'world.placedHomeItemSpots': Map<String, String>.from(
        _placedHomeItemSpots,
      ),
      'world.purchasedConsumables': Map<String, int>.from(
        _purchasedConsumables,
      ),
      'world.paidExpenses': [..._paidExpenses],
      'world.stopsCompletedInTownDay': _stopsCompletedInTownDay,
      'world.needsClearedToday': _needsClearedToday,
      'world.newWordsMetToday': _newWordsMetToday,
      'world.newWordsMetYesterday': _newWordsMetYesterday,
      'world.bingeSurplus': _bingeSurplus,
      'world.quietMode': _quietMode,
      'world.recurringPlanIds': sortedRecurring,
      'world.gradedPlanWordsToday': sortedGradedToday,
      'world.nextPlanSeq': _nextPlanSeq,
      'world.dailyState': _dailyState.toJson(),
    };

    return TownSave(
      schemaVersion: TownSave.currentSchemaVersion,
      townDay: _townDay,
      timeBlock: _timeBlock,
      currentBuildingId: _currentBuildingId,
      currentRoomId: _currentRoomId,
      money: _money,
      slumpLevel: _slumpLevel,
      ownedHomeItems: _ownedHomeItems,
      activePlans: _activePlans,
      appearance: _appearance,
      dialogueCooldowns: _dialogueCooldowns,
      worldFlags: worldFlags,
      normalDailyNeedTarget: _normalDailyNeedTarget,
      lastRealDayUtc: _lastRealDayUtc,
    );
  }

  @override
  void loadSave(TownSave save) => _loadSaveInternal(save, emit: true);

  void _loadSaveInternal(TownSave save, {required bool emit}) {
    if (save.schemaVersion != TownSave.currentSchemaVersion) {
      throw FormatException(
        'Unsupported TownSave schemaVersion: ${save.schemaVersion}',
      );
    }
    parseUtcDayKey(save.lastRealDayUtc);

    _townDay = save.townDay < 1 ? 1 : save.townDay;
    _timeBlock = save.timeBlock;
    if (_pack.layout.buildings.isNotEmpty &&
        _pack.layout.buildingById(save.currentBuildingId) == null) {
      _currentBuildingId = homeBuildingId;
    } else {
      _currentBuildingId = save.currentBuildingId;
    }
    final candidateRoomId =
        save.currentRoomId ??
        _pack.layout.buildingById(_currentBuildingId)?.entryRoomId;
    if (_pack.rooms.isNotEmpty &&
        (candidateRoomId == null ||
            _pack.rooms[candidateRoomId] == null ||
            _pack.rooms[candidateRoomId]!.buildingId != _currentBuildingId)) {
      _currentRoomId = _pack.layout
          .buildingById(_currentBuildingId)
          ?.entryRoomId;
    } else {
      _currentRoomId = candidateRoomId;
    }
    _money = save.money < 0 ? 0 : save.money;
    _slumpLevel = save.slumpLevel.clamp(0, kMaxSlumpLevel);
    _ownedHomeItems = [...save.ownedHomeItems];
    _activePlans = [...save.activePlans];
    _appearance = save.appearance;
    _dialogueCooldowns = Map<String, int>.from(save.dialogueCooldowns);
    _normalDailyNeedTarget = save.normalDailyNeedTarget > 0
        ? save.normalDailyNeedTarget
        : kDefaultNormalDailyNeedTarget;
    _lastRealDayUtc = save.lastRealDayUtc;
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;
    _lastResolvedPlans.clear();

    final flags = save.worldFlags;
    _externalWorldFlags = {
      for (final e in flags.entries)
        if (!e.key.startsWith('world.')) e.key: e.value,
    };

    final homeStates = <String, bool>{};
    final rawHomeStates = flags['world.homeItemStates'];
    if (rawHomeStates is Map) {
      for (final e in rawHomeStates.entries) {
        if (e.key is String && e.value is bool) {
          homeStates[e.key as String] = e.value as bool;
        }
      }
    }
    for (final itemId in _ownedHomeItems) {
      homeStates.putIfAbsent(itemId, () => false);
    }
    _homeItemStates = homeStates;

    final spots = <String, String>{};
    final rawSpots = flags['world.placedHomeItemSpots'];
    if (rawSpots is Map) {
      for (final e in rawSpots.entries) {
        if (e.key is String && e.value is String) {
          spots[e.key as String] = e.value as String;
        }
      }
    }
    _placedHomeItemSpots = spots;

    final consumables = <String, int>{};
    final rawConsumables = flags['world.purchasedConsumables'];
    if (rawConsumables is Map) {
      for (final e in rawConsumables.entries) {
        if (e.key is String && e.value is num) {
          consumables[e.key as String] = (e.value as num).toInt();
        }
      }
    }
    _purchasedConsumables = consumables;

    final rawPaid = flags['world.paidExpenses'];
    _paidExpenses = rawPaid is List
        ? [
            for (final v in rawPaid)
              if (v is String) v,
          ]
        : [];

    _stopsCompletedInTownDay = _readIntFlag(
      flags['world.stopsCompletedInTownDay'],
    );
    _needsClearedToday = _readIntFlag(flags['world.needsClearedToday']);
    _newWordsMetToday = _readIntFlag(flags['world.newWordsMetToday']);
    _newWordsMetYesterday = _readIntFlag(flags['world.newWordsMetYesterday']);
    _bingeSurplus = _readIntFlag(flags['world.bingeSurplus']);
    _quietMode = flags['world.quietMode'] == true;

    _recurringPlanIds.clear();
    final rawRecurring = flags['world.recurringPlanIds'];
    if (rawRecurring is List) {
      for (final v in rawRecurring) {
        if (v is String && v.isNotEmpty) {
          _recurringPlanIds.add(v);
        }
      }
    }

    _gradedPlanWordsToday.clear();
    final rawGraded = flags['world.gradedPlanWordsToday'];
    if (rawGraded is List) {
      for (final v in rawGraded) {
        if (v is String && v.isNotEmpty) {
          _gradedPlanWordsToday.add(v);
        }
      }
    }
    _nextPlanSeq = _readIntFlag(flags['world.nextPlanSeq']);

    final rawDaily = flags['world.dailyState'];
    if (rawDaily is Map) {
      _dailyState = TownDailyState.fromJson(
        Map<String, dynamic>.from(rawDaily),
      );
    } else {
      _refreshDailyWorld();
    }

    _syncClockInternal(emit: emit, forceEmit: emit);
  }

  /// Closes the [changes] and [events] stream controllers.
  Future<void> dispose() async {
    if (!_changes.isClosed) {
      await _changes.close();
    }
    if (!_events.isClosed) {
      await _events.close();
    }
  }

  void _emitEvent(TownEvent event) {
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  bool _hasActiveNeedForArea(NeedArea? area) {
    final needs = inspectNeeds();
    if (area != null) {
      return (needs.areaNeeds[area] ?? NeedSeverity.none) != NeedSeverity.none;
    }
    return needs.hasAnyNeed;
  }

  void _creditNeedClearedIfActive(NeedArea? area) {
    if (_hasActiveNeedForArea(area)) {
      _needsClearedToday += 1;
      if (_slumpLevel > 0) {
        _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
      }
    }
  }

  TownDialogueRule? _resolvePromptRule({
    required String targetWordId,
    String? speakerId,
    TownDialogueRule? explicitRule,
  }) {
    if (explicitRule != null) return explicitRule;
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    return selectDialogueRule(
      pack: _pack,
      event: 'prompt',
      speakerId: speakerId,
      buildingId: _currentBuildingId,
      timeBlock: _timeBlock,
      needArea: _pack.items[targetWordId]?.area,
      learnerLevel: level,
      cooldowns: _dialogueCooldowns,
    );
  }

  ({String? text, String? clipId}) _resolveSpeechOutcomeFeedback({
    required String event,
    required TownItem? item,
    required String? speakerId,
    required String? fallbackText,
    required String? fallbackClipId,
  }) {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final rule = selectDialogueRule(
      pack: _pack,
      event: event,
      speakerId: speakerId,
      buildingId: _currentBuildingId,
      timeBlock: _timeBlock,
      needArea: item?.area,
      learnerLevel: level,
      cooldowns: _dialogueCooldowns,
    );
    if (rule != null && rule.cooldownTicks > 0) {
      _dialogueCooldowns[rule.id] = rule.cooldownTicks;
    }
    final text = rule != null
        ? renderDialogueTemplate(
            _pack,
            rule.template,
            item: item,
            speakerName: speakerId == null ? null : _pack.npcs[speakerId]?.name,
            buildingId: _currentBuildingId,
          )
        : fallbackText;
    final clipId = rule?.clipId ?? fallbackClipId;
    return (text: text, clipId: clipId);
  }

  List<String> _collectCurrentSceneItemIds() {
    final ids = <String>{};
    final room = _currentRoomId == null ? null : _pack.rooms[_currentRoomId];
    if (room != null) {
      for (final area in room.touchAreas) {
        final itemId = area.itemId;
        if (itemId != null && itemId.isNotEmpty) {
          ids.add(itemId);
        }
      }
    }
    final stock = _dailyState.shopStock[_currentBuildingId];
    if (stock != null) {
      ids.addAll(stock);
    }
    return ids.toList()..sort();
  }

  String? _findDueRoomItemId() {
    final room = _currentRoomId == null ? null : _pack.rooms[_currentRoomId];
    if (room == null) return null;
    final atMs = _clock.nowMs();
    final candidates = <String>{};
    for (final area in room.touchAreas) {
      final itemId = area.itemId;
      if (itemId != null && _pack.items.containsKey(itemId)) {
        final earDue = isWordDueInProgress(
          _progress,
          _pack,
          itemId,
          atMs: atMs,
          skill: Skill.ear,
        );
        final mouthDue =
            !_quietMode &&
            isItemEligibleForSpeaking(itemId) &&
            isWordDueInProgress(
              _progress,
              _pack,
              itemId,
              atMs: atMs,
              skill: Skill.mouth,
            );
        if (earDue || mouthDue) {
          candidates.add(itemId);
        }
      }
    }
    if (candidates.isEmpty) return null;
    final sorted = candidates.toList()
      ..sort((a, b) {
        final coreA = _pack.items[a]?.isCore == true ? 0 : 1;
        final coreB = _pack.items[b]?.isCore == true ? 0 : 1;
        if (coreA != coreB) return coreA.compareTo(coreB);
        return a.compareTo(b);
      });
    return sorted.first;
  }

  List<TownPlanResolvedEvent> _resolvePlansInternal({
    bool clearIfEmpty = true,
  }) {
    final remaining = <TownPlan>[];
    final resolved = <TownPlanResolvedEvent>[];
    final rescheduled = <TownPlan>[];

    for (final plan in _activePlans) {
      final isDueNow =
          plan.townDay == _townDay &&
          plan.timeBlock == _timeBlock &&
          plan.buildingId == _currentBuildingId;
      final isExpired =
          compareTownSchedule(
            _townDay,
            _timeBlock,
            plan.townDay,
            plan.timeBlock,
          ) >
          0;
      if (!isDueNow && !isExpired) {
        remaining.add(plan);
        continue;
      }

      final remembered = isDueNow;
      final graded = canGradePlanWordOnRealClock(
        pack: _pack,
        progress: _progress,
        wordId: plan.wordId,
        nowMs: _clock.nowMs(),
        gradedPlanWordsToday: _gradedPlanWordsToday,
      );
      if (graded) {
        final key = canonicalProgressKey(_progress, _pack, plan.wordId);
        final area = _pack.items[plan.wordId]?.area;
        final hadActiveNeed = remembered && _hasActiveNeedForArea(area);
        _progress.answer(key, Skill.ear, ok: remembered);
        _gradedPlanWordsToday.add(key);
        if (remembered && hadActiveNeed) {
          _needsClearedToday += 1;
          if (_slumpLevel > 0) {
            _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
          }
        }
      }

      if (_recurringPlanIds.remove(plan.id)) {
        final nextTownDay = plan.townDay >= _townDay
            ? plan.townDay + 1
            : (_timeBlock.index < plan.timeBlock.index
                  ? _townDay
                  : _townDay + 1);
        final nextPlan = TownPlan(
          id: 'plan_${++_nextPlanSeq}',
          wordId: plan.wordId,
          buildingId: plan.buildingId,
          townDay: nextTownDay,
          timeBlock: plan.timeBlock,
        );
        rescheduled.add(nextPlan);
        _recurringPlanIds.add(nextPlan.id);
      }

      resolved.add(
        TownPlanResolvedEvent(
          plan: plan,
          remembered: remembered,
          gradedOnRealClock: graded,
        ),
      );
    }

    _activePlans = [...remaining, ...rescheduled];
    if (resolved.isNotEmpty || clearIfEmpty) {
      _lastResolvedPlans
        ..clear()
        ..addAll(resolved);
    }
    for (final event in resolved) {
      _emitEvent(event);
    }
    return resolved;
  }

  int _readIntFlag(Object? value, [int fallback = 0]) =>
      value is num ? value.toInt() : fallback;

  TownTimeBlock _nextTimeBlock(TownTimeBlock block) => switch (block) {
    TownTimeBlock.morning => TownTimeBlock.midday,
    TownTimeBlock.midday => TownTimeBlock.afternoon,
    TownTimeBlock.afternoon => TownTimeBlock.evening,
    TownTimeBlock.evening => TownTimeBlock.night,
    TownTimeBlock.night => TownTimeBlock.night,
  };

  Set<String> _computeUnlockedBuildingIds(
    CefrLevel level,
    Set<String> unlockedSituations,
  ) {
    final unlocked = <String>{homeBuildingId};
    for (final building in _pack.layout.buildings) {
      if (unlocks.isBuildingUnlocked(
        building: building,
        homeBuildingId: homeBuildingId,
        pack: _pack,
        progress: _progress,
        learnerLevel: level,
        unlockedSituations: unlockedSituations,
        config: _economyConfig,
      )) {
        unlocked.add(building.id);
      }
    }
    return unlocked;
  }

  void _refreshDailyWorld() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    _dailyState = refreshDailyState(
      pack: _pack,
      rng: _rng,
      config: _economyConfig,
      unlockedBuildingIds: unlockedBuildings,
    );
  }

  TownSnapshot _buildSnapshot() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    final needs = evaluateNeeds(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );

    return TownSnapshot(
      currentBuildingId: _currentBuildingId,
      currentRoomId: _currentRoomId,
      timeBlock: _timeBlock,
      townDay: _townDay,
      learnerLevel: level,
      areaNeeds: needs.areaNeeds,
      buildingNeeds: needs.buildingNeeds,
      slumpTier: slumpTierForLevel(_slumpLevel),
      activePrompt: _activePrompt,
      homeItemStates: _homeItemStates,
      ownedHomeItems: _ownedHomeItems,
      activePlans: _activePlans,
      money: _money,
      appearance: _appearance,
      unlockedBuildingIds: unlockedBuildings,
      quietMode: _quietMode,
    );
  }

  void _refreshSnapshotAndEmit({bool forceEmit = false}) {
    final next = _buildSnapshot();
    final changed = next != _state;
    _state = next;
    if ((changed || forceEmit) && !_changes.isClosed) {
      _changes.add(next);
    }
  }

  List<String> _shortestStreetPath(String fromNodeId, String toNodeId) {
    if (fromNodeId == toNodeId) return const [];

    final sortedStreets = [..._pack.layout.streets]
      ..sort((a, b) => a.id.compareTo(b.id));
    final adj = <String, List<({String toNodeId, String streetId})>>{};
    for (final street in sortedStreets) {
      adj.putIfAbsent(street.fromNodeId, () => []).add((
        toNodeId: street.toNodeId,
        streetId: street.id,
      ));
      adj.putIfAbsent(street.toNodeId, () => []).add((
        toNodeId: street.fromNodeId,
        streetId: street.id,
      ));
    }

    final visited = <String>{fromNodeId};
    final parentNode = <String, String>{};
    final parentStreet = <String, String>{};
    final queue = ListQueue<String>()..add(fromNodeId);

    var found = false;
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final neighbors = adj[current];
      if (neighbors == null) continue;
      for (final edge in neighbors) {
        if (visited.contains(edge.toNodeId)) continue;
        visited.add(edge.toNodeId);
        parentNode[edge.toNodeId] = current;
        parentStreet[edge.toNodeId] = edge.streetId;
        if (edge.toNodeId == toNodeId) {
          found = true;
          break;
        }
        queue.add(edge.toNodeId);
      }
      if (found) break;
    }

    if (!found) return const [];
    final reversed = <String>[];
    var cursor = toNodeId;
    while (cursor != fromNodeId) {
      reversed.add(parentStreet[cursor]!);
      cursor = parentNode[cursor]!;
    }
    return reversed.reversed.toList();
  }
}
