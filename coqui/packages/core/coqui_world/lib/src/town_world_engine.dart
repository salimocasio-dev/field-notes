import 'dart:async';
import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_dialogue_selector.dart';
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_plans.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_speech_matcher.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;
import 'package:coqui_world/src/utc_day.dart';

part 'town_world_engine_interactions.dart';

final class _ActiveChallenge {
  _ActiveChallenge({
    required this.targetWordId,
    required this.sceneItemIds,
    required this.speakingPromptText,
    this.speakingClipId,
    this.speakerId,
    this.correctionClipId,
    this.ruleId,
    this.progressKey,
    this.isIntroOnly = false,
  });

  final String targetWordId;
  final List<String> sceneItemIds;
  final String speakingPromptText;
  final String? speakingClipId;
  final String? speakerId;
  final String? correctionClipId;
  final String? ruleId;
  final String? progressKey;
  final bool isIntroOnly;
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
       _hasExplicitHomeBuildingOverride = homeBuildingId != null,
       homeBuildingId = _resolveHomeBuildingId(pack, homeBuildingId),
       _normalDailyNeedTarget = normalDailyNeedTarget < 1
           ? 1
           : normalDailyNeedTarget,
       _appearance = initialAppearance ?? _defaultAppearance,
       _money = initialMoney {
    _lastRealDayUtc = utcDayKey(_clock.nowMs());
    if (initialSave != null) {
      _loadSaveInternal(initialSave, emit: false);
    } else {
      final level = unlocks.resolveLearnerLevel(
        _progress,
        minimumLevel: _initialLearnerLevel,
      );
      if (level.index >= CefrLevel.a2.index) {
        _lifeStage = a1.kTownLifeStageAdult;
        _movedOut = true;
        _a1Stage = null;
      } else if (a1.packSupportsA1KidMode(_pack)) {
        _lifeStage = a1.kTownLifeStageKid;
        _movedOut = false;
        _a1Stage = _resolvedCurrentA1Stage();
      } else {
        _lifeStage = null;
        _movedOut = null;
        _a1Stage = null;
      }
      _currentBuildingId = activeHomeBuildingId;
      _currentRoomId = _pack.layout
          .buildingById(_currentBuildingId)
          ?.entryRoomId;
      _refreshDailyWorld();
      _state = _buildSnapshot();
    }
    _progressSub = _progress.changes.listen((_) {
      if (!_changes.isClosed) {
        _refreshSnapshotAndEmit();
      }
    });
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
  StreamSubscription<void>? _progressSub;

  /// Building ID treated as the player's home.
  final String homeBuildingId;
  final bool _hasExplicitHomeBuildingOverride;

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
  String? _lifeStage;
  bool? _movedOut;
  String? _a1Stage;
  int _companionPokeCycle = 0;
  final List<String> _a1ExtraIntroQueue = <String>[];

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
  late final DialogueSelector _dialogueSelector = DialogueSelector(_pack);
  late final bool _hasWordListCriteriaRules = _pack.dialogueRules.any(
    (r) =>
        r.criteria.containsKey('wordIds') ||
        r.criteria.containsKey('lineWordIds'),
  );
  late final bool _hasWeatherCriteriaRules = _pack.dialogueRules.any(
    (r) =>
        r.criteria.containsKey('weather') ||
        r.criteria.containsKey('worldFlags'),
  );
  Map<String, Object?> _externalWorldFlags = {};
  TownActivePrompt? _activePrompt;
  _ActiveChallenge? _activeChallenge;
  String? _armedQuietBubbleOptionId;
  late TownDailyState _dailyState;
  late TownSnapshot _state;
  int _lastSnapshotAtMs = -1;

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

  String? get lifeStage => _lifeStage;

  bool get movedOut => _movedOut ?? (_lifeStage == a1.kTownLifeStageAdult);

  bool get isA1KidMode => _lifeStage == a1.kTownLifeStageKid;

  late final List<a1.TownA1Stage> _a1Stages = a1.extractA1Stages(_pack);
  late final TownNpc? _defaultCompanionNpc = a1.findCompanionNpc(_pack);

  List<a1.TownA1Stage> get a1Stages => _a1Stages;

  Set<String> get unlockedA1Stages {
    final stages = _a1Stages;
    if (stages.isEmpty) return const <String>{};
    if (_learnerLevel.index >= CefrLevel.a2.index) {
      return Set.unmodifiable({for (final s in stages) s.id});
    }
    return a1.computeUnlockedA1Stages(
      pack: _pack,
      progress: _progress,
      threshold: _economyConfig.a1StageUnlockThreshold,
    );
  }

  String? get a1Stage {
    if (_a1Stages.isNotEmpty &&
        (isA1KidMode || _learnerLevel == CefrLevel.a1 || _a1Stage != null)) {
      return _resolvedCurrentA1Stage();
    }
    return _a1Stage;
  }

  bool isA1StageUnlocked(String stageId) =>
      unlockedA1Stages.contains(stageId.trim());

  bool get isA1GraduationReady =>
      a1.isA1GraduationReadyForPack(pack: _pack, progress: _progress);

  TownNpc? get companionNpc => _currentRoomId == null
      ? _defaultCompanionNpc
      : a1.findCompanionNpc(_pack, room: _pack.rooms[_currentRoomId]);

  String get activeHomeBuildingId =>
      (isA1KidMode &&
          !_hasExplicitHomeBuildingOverride &&
          _pack.layout.buildingById(a1.kTownFamilyHouseBuildingId) != null)
      ? a1.kTownFamilyHouseBuildingId
      : homeBuildingId;

  List<String> get pendingA1ExtraIntroIds =>
      List.unmodifiable(_a1ExtraIntroQueue);

  Set<NeedArea> get _suppressedNeedAreas =>
      isA1KidMode ? const {NeedArea.bills} : const {};

  String? _resolvedCurrentA1Stage() {
    final stages = a1Stages;
    if (stages.isEmpty) return _a1Stage;
    final unlocked = unlockedA1Stages;
    for (var i = stages.length - 1; i >= 0; i--) {
      if (unlocked.contains(stages[i].id)) {
        return stages[i].id;
      }
    }
    return stages.first.id;
  }

  void _syncA1StageProgress() {
    // A learner can reach A2 while Town is open on a pack without A1 Kid mode.
    if (_lifeStage == null && _learnerLevel.index >= CefrLevel.a2.index) {
      _lifeStage = a1.kTownLifeStageAdult;
      _movedOut = true;
    }
    if (a1Stages.isNotEmpty &&
        (isA1KidMode || _learnerLevel == CefrLevel.a1 || _a1Stage != null)) {
      _a1Stage = _resolvedCurrentA1Stage();
    }
  }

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
  }) => _startListeningChallengeInternal(
    targetWordId: targetWordId,
    speakerId: speakerId,
    optionItemIds: optionItemIds,
    choiceCount: choiceCount,
    promptText: promptText,
    clipId: clipId,
    correctionClipId: correctionClipId,
    rule: rule,
    lineWordIds: lineWordIds,
    dueWordIds: dueWordIds,
  );

  TownActivePrompt _startListeningChallengeInternal({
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
    String? progressKey,
    bool isIntroOnly = false,
  }) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    assertGradedLineMaxOneDueWord(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      targetWordId: targetWordId,
      lineWordIds: lineWordIds,
      dueWordIds: dueWordIds,
      rule: rule,
    );
    final level = _learnerLevel;
    final a1Unlocked = level == CefrLevel.a1 && a1Stages.isNotEmpty
        ? unlockedA1Stages
        : null;
    final options = buildListeningOptions(
      pack: _pack,
      rng: _rng,
      targetWordId: targetWordId,
      currentRoomId: _currentRoomId,
      explicitOptionItemIds: optionItemIds,
      desiredCount:
          choiceCount ?? _interactionConfig.defaultListeningChoiceCount,
      isItemAllowed: a1Unlocked == null
          ? null
          : (item) => unlocks.isItemUnlocked(
              item: item,
              learnerLevel: level,
              unlockedSituations: const {},
              unlockedA1Stages: a1Unlocked,
            ),
    );
    return _activateChallenge(
      kind: TownPromptKind.listening,
      targetWordId: targetWordId,
      speakerId: speakerId,
      options: options,
      sceneItemIds: [
        for (final o in options)
          if (o.itemId != null) o.itemId!,
      ],
      promptText: promptText,
      clipId: clipId,
      correctionClipId: correctionClipId,
      rule: rule,
      progressKey: progressKey,
      isIntroOnly: isIntroOnly,
    );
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
  }) => _startSpeakingChallengeInternal(
    targetWordId: targetWordId,
    speakerId: speakerId,
    sceneItemIds: sceneItemIds,
    promptText: promptText,
    clipId: clipId,
    rule: rule,
    lineWordIds: lineWordIds,
    dueWordIds: dueWordIds,
  );

  TownActivePrompt _startSpeakingChallengeInternal({
    required String targetWordId,
    String? speakerId,
    List<String>? sceneItemIds,
    String? promptText,
    String? clipId,
    TownDialogueRule? rule,
    Iterable<String> lineWordIds = const [],
    Iterable<String> dueWordIds = const [],
    String? progressKey,
  }) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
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
      return _startListeningChallengeInternal(
        targetWordId: targetWordId,
        speakerId: speakerId,
        promptText: promptText,
        clipId: clipId,
        rule: rule,
        lineWordIds: lineWordIds,
        dueWordIds: dueWordIds,
        progressKey: progressKey,
      );
    }
    return _activateChallenge(
      kind: TownPromptKind.speaking,
      targetWordId: targetWordId,
      speakerId: speakerId,
      options: const [],
      sceneItemIds: sceneItemIds != null
          ? List<String>.from(sceneItemIds)
          : _collectCurrentSceneItemIds(),
      promptText: promptText,
      clipId: clipId,
      rule: rule,
      progressKey: progressKey,
    );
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
    if (!_quietMode || _learnerLevel.index < CefrLevel.a2.index) {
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

  /// Starts a listening prompt for the next unlocked A1 item needing a
  /// same-session re-check, or returns `null` when none is pending.
  TownActivePrompt? startA1SessionRecheckPrompt({String? speakerId}) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    final candidate = a1.nextA1SessionRecheckItem(
      pack: _pack,
      progress: _progress,
      learnerLevel: _learnerLevel,
      unlockedA1Stages: unlockedA1Stages,
      unlockedSituations: unlockedSituations,
      currentRoomId: _currentRoomId,
      a1StageUnlockThreshold: _economyConfig.a1StageUnlockThreshold,
    );
    if (candidate == null) return null;
    final resolvedSpeakerId = speakerId ?? companionNpc?.id;
    return _startListeningChallengeInternal(
      targetWordId: candidate.item.id,
      speakerId: resolvedSpeakerId,
      progressKey: candidate.progressKey,
    );
  }

  /// Starts an A1 prompt for a same-session re-check (when
  /// [includeSessionRecheck] is true) or the next unlocked due review.
  TownActivePrompt? startA1DuePrompt({
    String? speakerId,
    bool includeSessionRecheck = true,
  }) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    if (includeSessionRecheck) {
      final recheck = startA1SessionRecheckPrompt(speakerId: speakerId);
      if (recheck != null) return recheck;
    }
    final due = a1.nextA1DueReview(
      pack: _pack,
      progress: _progress,
      nowMs: _clock.nowMs(),
      learnerLevel: _learnerLevel,
      unlockedA1Stages: unlockedA1Stages,
      unlockedSituations: unlockedSituations,
      currentRoomId: _currentRoomId,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
      a1StageUnlockThreshold: _economyConfig.a1StageUnlockThreshold,
      includeMouth: !_quietMode,
    );
    if (due == null) return null;
    final resolvedSpeakerId = speakerId ?? companionNpc?.id;
    if (due.skill == Skill.mouth &&
        !_quietMode &&
        isItemEligibleForSpeaking(due.item.id)) {
      return _startSpeakingChallengeInternal(
        targetWordId: due.item.id,
        speakerId: resolvedSpeakerId,
        progressKey: due.progressKey,
      );
    }
    return _startListeningChallengeInternal(
      targetWordId: due.item.id,
      speakerId: resolvedSpeakerId,
      progressKey: due.progressKey,
    );
  }

  /// Returns up to [maxBatchSize] unmet unlocked A1 items in strict stage order.
  List<TownItem> nextA1ExtraIntroBatch({
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    return a1.nextA1ExtraIntroBatch(
      pack: _pack,
      progress: _progress,
      learnerLevel: _learnerLevel,
      unlockedA1Stages: unlockedA1Stages,
      currentRoomId: _currentRoomId,
      maxBatchSize: maxBatchSize,
      a1StageUnlockThreshold: _economyConfig.a1StageUnlockThreshold,
    );
  }

  /// Pops the next item from the A1 extra-intro batch (replenishing up to
  /// [maxBatchSize] unmet unlocked items) and starts a listening prompt.
  TownActivePrompt? startA1ExtraIntroPrompt({
    String? speakerId,
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    _a1ExtraIntroQueue.removeWhere((id) {
      final item = _pack.items[id];
      return item == null ||
          a1.isA1ItemMet(_progress, item) ||
          !isItemUnlocked(id);
    });
    if (_a1ExtraIntroQueue.isEmpty) {
      final batch = a1.nextA1ExtraIntroBatch(
        pack: _pack,
        progress: _progress,
        learnerLevel: _learnerLevel,
        unlockedA1Stages: unlockedA1Stages,
        currentRoomId: _currentRoomId,
        maxBatchSize: maxBatchSize,
        a1StageUnlockThreshold: _economyConfig.a1StageUnlockThreshold,
      );
      for (final item in batch) {
        _a1ExtraIntroQueue.add(item.id);
      }
    }
    if (_a1ExtraIntroQueue.isEmpty) return null;

    final targetId = _a1ExtraIntroQueue.removeAt(0);
    final targetItem = _pack.items[targetId];
    final resolvedSpeakerId = speakerId ?? companionNpc?.id;
    final introRule =
        _selectRuleForEngine(
          event: 'intro',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        ) ??
        _selectRuleForEngine(
          event: 'prompt',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        ) ??
        _selectRuleForEngine(
          event: 'listen_prompt',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        );
    if (introRule != null) {
      assertRuleMaxOneDueWord(introRule);
    }
    return _startListeningChallengeInternal(
      targetWordId: targetId,
      speakerId: resolvedSpeakerId,
      rule: introRule,
      isIntroOnly: true,
    );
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
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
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
    final planId = id ?? _allocatePlanId();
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
    final homeId = activeHomeBuildingId;
    if (buildingId == homeId) return true;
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
      homeBuildingId: homeId,
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockedSituations: situations,
      config: _economyConfig,
      unlockedA1Stages: _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages,
      isA1KidMode: isA1KidMode,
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
      unlockedA1Stages: _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages,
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
      suppressedAreas: _suppressedNeedAreas,
    );
  }

  /// Synchronizes the engine with the real UTC clock, rolling over any elapsed
  /// days through the slump machine and refreshing [state].
  TownDayAdvancedEvent? syncClock() => _syncClockInternal(emit: true);

  TownDayAdvancedEvent? _syncClockInternal({
    required bool emit,
    bool forceEmit = false,
    bool deferSameTimestampRefresh = false,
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
        suppressedAreas: _suppressedNeedAreas,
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
            suppressedAreas: _suppressedNeedAreas,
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
        final homeId = activeHomeBuildingId;
        _currentBuildingId = homeId;
        _currentRoomId = _pack.layout.buildingById(homeId)?.entryRoomId;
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

    _syncA1StageProgress();
    final clockChanged = _clock.nowMs() != _lastSnapshotAtMs;
    if (daysElapsed > 0 ||
        passOutEvent != null ||
        forceEmit ||
        clockChanged ||
        !deferSameTimestampRefresh) {
      if (emit) {
        _refreshSnapshotAndEmit(forceEmit: forceEmit || passOutEvent != null);
      } else {
        _state = _buildSnapshot();
      }
    }
    return passOutEvent;
  }

  /// Marks [wordId] met in [ProgressStore] if not already met, tracks new-word
  /// daily volume for binge-day immunity, and refreshes [state].
  void recordWordMet(String wordId) {
    _syncClockInternal(emit: true, deferSameTimestampRefresh: true);
    if (!_progress.isMet(wordId)) {
      _progress.markMet(wordId);
      _newWordsMetToday += 1;
    }
    _syncA1StageProgress();
    _refreshSnapshotAndEmit();
  }

  /// Completes a Town stop/activity, stepping the town clock forward (clamped at
  /// [TownTimeBlock.night]) and optionally stepping down slump.
  TownDayAdvancedEvent completeStop({
    NeedArea? clearedNeedArea,
    int rewardMoney = 0,
    bool countsAsNeed = true,
  }) {
    final passOut = _syncClockInternal(
      emit: true,
      deferSameTimestampRefresh: true,
    );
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
    final passOut = _syncClockInternal(
      emit: true,
      deferSameTimestampRefresh: true,
    );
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
    final passOut = _syncClockInternal(
      emit: true,
      deferSameTimestampRefresh: true,
    );
    if (passOut != null) {
      // Quiet mode is a learner setting, not a move in the world, so passing
      // out must not drop it.
      if (cmd is SetQuietMode) setQuietMode(cmd.enabled);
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
      SetQuietMode() => _handleSetQuietMode(cmd),
      CompleteStop() => completeStop(
        clearedNeedArea: cmd.clearedNeedArea,
        rewardMoney: cmd.rewardMoney,
        countsAsNeed: cmd.countsAsNeed,
      ),
      PayExpense() => _handlePayExpense(cmd),
      SchedulePlan() => _handleSchedulePlan(cmd),
    };
    _emitEvent(event);
    return event;
  }

  TownEvent _handlePayExpense(PayExpense cmd) {
    if (cmd.expenseId.trim().isEmpty) {
      return const TownNoOpEvent(reason: 'blank_expense_id');
    }
    return payExpense(
      expenseId: cmd.expenseId,
      amount: cmd.amount,
      clearedNeedArea: cmd.clearedNeedArea,
      advanceTownClock: cmd.advanceTownClock,
    );
  }

  TownEvent _handleSchedulePlan(SchedulePlan cmd) {
    if (cmd.wordId.trim().isEmpty) {
      return const TownNoOpEvent(reason: 'blank_word_id');
    }
    if (cmd.buildingId.trim().isEmpty) {
      return const TownNoOpEvent(reason: 'blank_building_id');
    }
    if (_pack.layout.buildingById(cmd.buildingId) == null) {
      return const TownNoOpEvent(reason: 'unknown_building');
    }
    final townDay = cmd.townDay;
    if (townDay != null && townDay < 1) {
      return const TownNoOpEvent(reason: 'invalid_town_day');
    }
    final id = cmd.id;
    if (id != null) {
      if (id.trim().isEmpty) {
        return const TownNoOpEvent(reason: 'blank_plan_id');
      }
      if (_hasActivePlanId(id)) {
        return const TownNoOpEvent(reason: 'duplicate_plan_id');
      }
    }
    return TownPlanScheduledEvent(
      plan: schedulePlan(
        wordId: cmd.wordId,
        buildingId: cmd.buildingId,
        kind: cmd.kind,
        townDay: townDay,
        timeBlock: cmd.timeBlock,
        id: id,
      ),
    );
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

    if (targetBuilding.id == a1.kTownAdultHomeBuildingId &&
        (_lifeStage == a1.kTownLifeStageKid || _movedOut == false)) {
      _lifeStage = a1.kTownLifeStageAdult;
      _movedOut = true;
    }
    if (targetBuilding.id != fromBuildingId) {
      _a1ExtraIntroQueue.clear();
    }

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
    if (_currentBuildingId != activeHomeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    _townDay += 1;
    _timeBlock = TownTimeBlock.morning;
    _stopsCompletedInTownDay = 0;
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;

    _dialogueSelector.tickCooldowns();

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
      _emitEvent(
        _completeWrongItemMiss(
          targetWordId: _activePrompt!.dueWordId!,
          speakerId: _activePrompt!.speakerId,
          wrongId: cmd.itemId,
          spokenText: _activeChallenge!.pendingWrongSpokenText,
          progressKey: _activeChallenge?.progressKey,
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
    if (_currentBuildingId != activeHomeBuildingId) {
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

  /// Applies the learner's Quiet mode toggle. There is no dedicated event: the
  /// new value reaches listeners through [changes] (the same shape as
  /// `WalkAway`'s `walked_away`).
  TownEvent _handleSetQuietMode(SetQuietMode cmd) {
    setQuietMode(cmd.enabled);
    return TownNoOpEvent(
      reason: cmd.enabled ? 'quiet_mode_on' : 'quiet_mode_off',
    );
  }

  @override
  TownSave exportSave() {
    _syncA1StageProgress();
    final sortedRecurring = [..._recurringPlanIds]..sort();
    final sortedGradedToday = [..._gradedPlanWordsToday]..sort();
    final currentStage = a1Stage;
    final worldFlags = <String, Object?>{
      ..._externalWorldFlags,
      if (_lifeStage != null) a1.kTownLifeStageFlag: _lifeStage,
      if (_movedOut != null) a1.kTownMovedOutFlag: _movedOut,
      a1.kTownA1StageFlag: ?currentStage,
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
      dialogueCooldowns: _dialogueSelector.cooldowns,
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

    final flags = save.worldFlags;
    _externalWorldFlags = {
      for (final e in flags.entries)
        if (!e.key.startsWith('world.') &&
            e.key != a1.kTownLifeStageFlag &&
            e.key != a1.kTownMovedOutFlag &&
            e.key != a1.kTownA1StageFlag)
          e.key: e.value,
    };

    final rawLifeStage = flags[a1.kTownLifeStageFlag];
    final rawMovedOut = flags[a1.kTownMovedOutFlag];
    final rawA1Stage = flags[a1.kTownA1StageFlag];
    if (rawLifeStage == a1.kTownLifeStageAdult || rawMovedOut == true) {
      _lifeStage = a1.kTownLifeStageAdult;
      _movedOut = true;
    } else if (rawLifeStage == a1.kTownLifeStageKid) {
      _lifeStage = a1.kTownLifeStageKid;
      _movedOut = false;
    } else if (rawLifeStage == null &&
        rawMovedOut == null &&
        a1.packSupportsA1KidMode(_pack) &&
        save.currentBuildingId == a1.kTownAdultHomeBuildingId &&
        flags.keys.any((k) => k.startsWith('world.'))) {
      _lifeStage = a1.kTownLifeStageAdult;
      _movedOut = true;
    } else if (_learnerLevel.index >= CefrLevel.a2.index) {
      _lifeStage = a1.kTownLifeStageAdult;
      _movedOut = true;
    } else if (a1.packSupportsA1KidMode(_pack)) {
      _lifeStage = a1.kTownLifeStageKid;
      _movedOut = false;
    } else {
      _lifeStage = null;
      _movedOut = null;
    }
    if (rawA1Stage is String && rawA1Stage.trim().isNotEmpty) {
      _a1Stage = rawA1Stage.trim();
    } else if (_lifeStage == a1.kTownLifeStageKid) {
      _a1Stage = _resolvedCurrentA1Stage();
    } else {
      _a1Stage = null;
    }
    _a1ExtraIntroQueue.clear();
    _companionPokeCycle = 0;

    _townDay = save.townDay < 1 ? 1 : save.townDay;
    _timeBlock = save.timeBlock;
    if (_pack.layout.buildings.isNotEmpty &&
        _pack.layout.buildingById(save.currentBuildingId) == null) {
      _currentBuildingId = activeHomeBuildingId;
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
    _dialogueSelector.setCooldowns(save.dialogueCooldowns);
    _normalDailyNeedTarget = save.normalDailyNeedTarget > 0
        ? save.normalDailyNeedTarget
        : kDefaultNormalDailyNeedTarget;
    _lastRealDayUtc = save.lastRealDayUtc;
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;
    _lastResolvedPlans.clear();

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
    await _progressSub?.cancel();
    _progressSub = null;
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

  TownItem? _itemByWordOrLemma(String wordId) {
    final direct = _pack.items[wordId];
    if (direct != null) return direct;
    for (final item in _pack.items.values) {
      if (item.lemma == wordId) return item;
    }
    return null;
  }

  bool _hasActiveNeedForArea(NeedArea? area) {
    if (area != null) {
      if (_suppressedNeedAreas.contains(area)) return false;
      final atMs = _clock.nowMs();
      final earDue = _progress.due(Skill.ear, at: atMs).toSet();
      final mouthDue = _progress.due(Skill.mouth, at: atMs).toSet();
      final readDue = _progress is TownProgressStore
          ? _progress.due(Skill.read, at: atMs).toSet()
          : const <String>{};
      for (final item in _pack.items.values) {
        if (!item.isCore || item.area != area) continue;
        if (!unlocks.isItemMet(_progress, item)) continue;
        final keys = unlocks.itemWordKeys(item);
        if (keys.any((k) => earDue.contains(k) || readDue.contains(k))) {
          return true;
        }
        if (keys.any(mouthDue.contains) &&
            unlocks.isItemEligibleForSpeaking(
              _progress,
              item,
              receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
            )) {
          return true;
        }
      }
      return false;
    }
    return inspectNeeds().hasAnyNeed;
  }

  void _creditNeedClearedIfActive(NeedArea? area) {
    if (_hasActiveNeedForArea(area)) {
      _needsClearedToday += 1;
      if (_slumpLevel > 0) {
        _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
      }
    }
  }

  bool _hasActivePlanId(String id) => _activePlans.any((plan) => plan.id == id);

  String _allocatePlanId() {
    String id;
    do {
      id = 'plan_${++_nextPlanSeq}';
    } while (_hasActivePlanId(id));
    return id;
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
        final item = _itemByWordOrLemma(plan.wordId);
        final area = item?.area;
        final contributesToNeed = item != null && item.isCore && area != null;
        final hadActiveNeed =
            remembered && contributesToNeed && _hasActiveNeedForArea(area);
        _progress.answer(key, Skill.ear, ok: remembered);
        _gradedPlanWordsToday.add(key);
        if (remembered &&
            hadActiveNeed &&
            !isWordDueInProgress(
              _progress,
              _pack,
              plan.wordId,
              atMs: _clock.nowMs(),
              skill: Skill.ear,
            )) {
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
          id: _allocatePlanId(),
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
    final homeId = activeHomeBuildingId;
    final stages = _a1Stages.isEmpty ? const <String>{} : unlockedA1Stages;
    final kidMode = isA1KidMode;
    final unlocked = <String>{homeId};
    for (final building in _pack.layout.buildings) {
      if (unlocks.isBuildingUnlocked(
        building: building,
        homeBuildingId: homeId,
        pack: _pack,
        progress: _progress,
        learnerLevel: level,
        unlockedSituations: unlockedSituations,
        config: _economyConfig,
        unlockedA1Stages: stages,
        isA1KidMode: kidMode,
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
    final nowMs = _clock.nowMs();
    _lastSnapshotAtMs = nowMs;
    _syncA1StageProgress();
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
      atMs: nowMs,
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
      suppressedAreas: _suppressedNeedAreas,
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
