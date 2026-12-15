import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_challenge_handler.dart';
import 'package:coqui_world/src/engine/town_encounter_handler.dart';
import 'package:coqui_world/src/engine/town_engine_dialogue.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/engine/town_learning_outcome_handler.dart';
import 'package:coqui_world/src/engine/town_navigation_handler.dart';
import 'package:coqui_world/src/engine/town_save_codec.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;

/// Pure-Dart headless Town simulation engine implementing [TownEngine].
class TownWorldEngine implements TownEngine {
  TownWorldEngine({
    required TownPack pack,
    required ProgressStore progress,
    required Clock clock,
    required Rng rng,
    String? homeBuildingId,
    CharacterAppearance? initialAppearance,
    int initialMoney = 0,
    int normalDailyNeedTarget = kDefaultNormalDailyNeedTarget,
    CefrLevel? initialLearnerLevel,
    TownEconomyConfig economyConfig = const TownEconomyConfig(),
    TownInteractionConfig interactionConfig = const TownInteractionConfig(),
    bool quietMode = false,
    TownSave? initialSave,
    Duration? utcOffset,
  }) : homeBuildingId = TownEngineState.resolveHomeBuildingId(
         pack,
         homeBuildingId,
       ) {
    _world = TownEngineState(
      pack: pack,
      progress: progress,
      clock: clock,
      rng: rng,
      homeBuildingId: this.homeBuildingId,
      hasExplicitHomeBuildingOverride: homeBuildingId != null,
      initialAppearance: initialAppearance,
      initialMoney: initialMoney,
      normalDailyNeedTarget: normalDailyNeedTarget,
      initialLearnerLevel: initialLearnerLevel,
      economyConfig: economyConfig,
      interactionConfig: interactionConfig,
      quietMode: quietMode,
      utcOffset: utcOffset,
    );
    final dialogue = TownEngineDialogue(_world);
    _learning = TownLearningOutcomeHandler(_world);
    _navigation = TownNavigationHandler(_world, _learning);
    _challenges = TownChallengeHandler(
      _world,
      _navigation,
      dialogue,
      _learning,
    );
    _encounters = TownEncounterHandler(
      _world,
      _navigation,
      _challenges,
      dialogue,
    );
    _saves = TownSaveCodec(_world, _navigation);
    _world.lastRealDayUtc = _world.calendar.dayKey(_world.clock.nowMs());
    if (initialSave != null) {
      _saves.loadSave(initialSave, emit: false);
    } else {
      final level = unlocks.resolveLearnerLevel(
        _world.progress,
        minimumLevel: _world.initialLearnerLevel,
      );
      if (level.index >= CefrLevel.a2.index) {
        _world.lifeStage = a1.kTownLifeStageAdult;
        _world.movedOutFlag = true;
        _world.storedA1Stage = null;
      } else if (a1.packSupportsA1KidMode(_world.pack)) {
        _world.lifeStage = a1.kTownLifeStageKid;
        _world.movedOutFlag = false;
        _world.storedA1Stage = _world.resolvedCurrentA1Stage();
      } else {
        _world.lifeStage = null;
        _world.movedOutFlag = null;
        _world.storedA1Stage = null;
      }
      _world.currentBuildingId = _world.activeHomeBuildingId;
      _world.currentRoomId = _world.pack.layout
          .buildingById(_world.currentBuildingId)
          ?.entryRoomId;
      _world.refreshDailyWorld();
      _world.refreshSnapshot();
    }
    _progressSub = _world.progress.changes.listen((_) {
      if (!_world.changes.isClosed) {
        _world.refreshSnapshotAndEmit();
      }
    });
  }

  late final TownEngineState _world;
  late final TownLearningOutcomeHandler _learning;
  late final TownNavigationHandler _navigation;
  late final TownChallengeHandler _challenges;
  late final TownEncounterHandler _encounters;
  late final TownSaveCodec _saves;
  StreamSubscription<void>? _progressSub;

  /// Building ID treated as the player's home.
  final String homeBuildingId;

  @override
  TownSnapshot get state => _world.snapshot;

  @override
  Stream<TownSnapshot> get changes => _world.changes.stream;

  /// Broadcast stream of every [TownEvent] emitted by [dispatch] and any
  /// [TownPlanResolvedEvent] resolved during clock/travel/stop transitions.
  Stream<TownEvent> get events => _world.events.stream;

  /// Plans resolved during the most recent plan-resolution pass.
  List<TownPlanResolvedEvent> get lastResolvedPlans =>
      List.unmodifiable(_world.lastResolvedPlans);

  /// The Quiet-mode reply option ID currently armed for preview, if any.
  String? get armedQuietBubbleOptionId => _world.armedQuietBubbleOptionId;

  /// Whether [optionId] is currently armed in a Quiet-mode reply prompt.
  bool isQuietBubbleArmed(String optionId) =>
      _world.armedQuietBubbleOptionId == optionId;

  int get slumpLevel => _world.slumpLevel;
  int get normalDailyNeedTarget => _world.normalDailyNeedTarget;
  String get lastRealDayUtc => _world.lastRealDayUtc;
  int get stopsCompletedInTownDay => _world.stopsCompletedInTownDay;
  int get needsClearedToday => _world.needsClearedToday;
  int get newWordsMetToday => _world.newWordsMetToday;
  bool get bingeImmunityActive => _world.bingeImmunityActive;

  /// Whether no Town need remains and the learner cleared a need, met a new
  /// word, or completed a graded saved-word activity today.
  bool get dailyNeedsMet => _world.dailyNeedsMet;

  TownDailyState get dailyState => _world.dailyState;

  String? get lifeStage => _world.lifeStage;

  bool get movedOut => _world.movedOut;

  bool get isA1KidMode => _world.isA1KidMode;

  List<a1.TownA1Stage> get a1Stages => _world.a1Stages;

  Set<String> get unlockedA1Stages => _world.unlockedA1Stages;

  String? get a1Stage => _world.a1Stage;

  bool isA1StageUnlocked(String stageId) => _world.isA1StageUnlocked(stageId);

  bool get isA1GraduationReady => _world.isA1GraduationReady;

  TownNpc? get companionNpc => _world.companionNpc;

  String get activeHomeBuildingId => _world.activeHomeBuildingId;

  List<String> get pendingA1ExtraIntroIds => _world.pendingA1ExtraIntroIds;

  /// Enables or disables Quiet mode, clearing incompatible active prompts.
  void setQuietMode(bool enabled) => _challenges.setQuietMode(enabled);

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
  }) => _challenges.startListeningChallenge(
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

  /// Starts a speaking challenge (or delegates to [startListeningChallenge]
  /// when Quiet mode is active so `Skill.mouth` is never graded in Quiet mode).
  TownActivePrompt startSpeakingChallenge({
    required String targetWordId,
    String? speakerId,
    List<String>? sceneItemIds,
    Iterable<String> acceptedPhrases = const [],
    String? promptText,
    String? clipId,
    TownDialogueRule? rule,
    Iterable<String> lineWordIds = const [],
    Iterable<String> dueWordIds = const [],
  }) => _challenges.startSpeakingChallenge(
    targetWordId: targetWordId,
    speakerId: speakerId,
    sceneItemIds: sceneItemIds,
    acceptedPhrases: acceptedPhrases,
    promptText: promptText,
    clipId: clipId,
    rule: rule,
    lineWordIds: lineWordIds,
    dueWordIds: dueWordIds,
  );

  /// Starts a Quiet-mode non-object reply bubble prompt (2-3 target-language
  /// options). Returns `null` when Quiet mode is inactive or learner is `A1`.
  TownActivePrompt? startQuietBubblePrompt({
    required String speakerId,
    required String promptText,
    required List<TownPromptOption> options,
    String? clipId,
  }) => _challenges.startQuietBubblePrompt(
    speakerId: speakerId,
    promptText: promptText,
    options: options,
    clipId: clipId,
  );

  /// Starts a listening prompt for the next unlocked A1 item needing a
  /// same-session re-check, or returns `null` when none is pending.
  TownActivePrompt? startA1SessionRecheckPrompt({String? speakerId}) =>
      _encounters.startA1SessionRecheckPrompt(speakerId: speakerId);

  /// Starts an A1 prompt for a same-session re-check (when
  /// [includeSessionRecheck] is true) or the next unlocked due review.
  TownActivePrompt? startA1DuePrompt({
    String? speakerId,
    bool includeSessionRecheck = true,
  }) => _encounters.startA1DuePrompt(
    speakerId: speakerId,
    includeSessionRecheck: includeSessionRecheck,
  );

  /// Returns up to [maxBatchSize] unmet unlocked A1 items in strict stage order.
  List<TownItem> nextA1ExtraIntroBatch({
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) => _encounters.nextA1ExtraIntroBatch(maxBatchSize: maxBatchSize);

  /// Pops the next item from the A1 extra-intro batch (replenishing up to
  /// [maxBatchSize] unmet unlocked items) and starts a listening prompt.
  TownActivePrompt? startA1ExtraIntroPrompt({
    String? speakerId,
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) => _encounters.startA1ExtraIntroPrompt(
    speakerId: speakerId,
    maxBatchSize: maxBatchSize,
  );

  /// Confirms the wrong spoken valid item during a `wrongItemConfirm` prompt,
  /// recording a clean `Skill.mouth` miss on the due target word.
  TownEvent confirmWrongSpokenItem() {
    if (_world.activePrompt?.kind != TownPromptKind.wrongItemConfirm) {
      const event = TownNoOpEvent(reason: 'no_wrong_item_confirm');
      _world.emitEvent(event);
      return event;
    }
    return dispatch(const SubmitListeningPick(kWrongItemConfirmOptionId));
  }

  /// Returns from a `wrongItemConfirm` prompt back to the active speaking
  /// prompt without recording a miss.
  TownEvent retrySpeakingPrompt() {
    if (_world.activePrompt?.kind != TownPromptKind.wrongItemConfirm) {
      const event = TownNoOpEvent(reason: 'no_wrong_item_confirm');
      _world.emitEvent(event);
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
  }) => _navigation.schedulePlan(
    wordId: wordId,
    buildingId: buildingId,
    kind: kind,
    townDay: townDay,
    timeBlock: timeBlock,
    id: id,
  );

  /// Evaluates all active plans against the current Town day, time block, and
  /// building, returning any newly resolved plan events.
  List<TownPlanResolvedEvent> resolvePlans() => _navigation.resolvePlans();

  Set<String> get unlockedSituations => _world.unlockedSituations;

  /// Capabilities enabled by home items currently placed at home.
  Set<String> get activeHomeCapabilities => _world.activeHomeCapabilities;

  bool hasHomeCapability(String capability) =>
      _world.hasHomeCapability(capability);

  bool isBuildingUnlocked(String buildingId) =>
      _world.isBuildingUnlocked(buildingId);

  bool isItemUnlocked(String itemId) => _world.isItemUnlocked(itemId);

  bool isSituationUnlocked(String situationId) =>
      _world.isSituationUnlocked(situationId);

  bool isItemEligibleForSpeaking(String itemId) =>
      _world.isItemEligibleForSpeaking(itemId);

  Set<Skill> eligibleSkillsFor(String itemId) =>
      _world.eligibleSkillsFor(itemId);

  int priceOf(String itemId) => _world.priceOf(itemId);

  /// Re-evaluates needs against [ProgressStore] at `clock.nowMs()`.
  TownNeedReport inspectNeeds() => _world.inspectNeeds();

  /// Synchronizes the engine with the real UTC clock, rolling over any elapsed
  /// days through the slump machine and refreshing [state].
  TownDayAdvancedEvent? syncClock() => _navigation.syncClock(emit: true);

  /// Records a validated scripted or quest outcome in shared progress.
  ///
  /// Provide one unique opaque [outcomeId] per result and skill. A replay
  /// must retain the same ID and original [occurredAtMs]. Only results from
  /// the current real local day are accepted. Returns true when accepted.
  bool recordLearningOutcome({
    required String outcomeId,
    required int occurredAtMs,
    required String wordId,
    required Skill skill,
    required bool ok,
  }) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    final accepted = _learning.recordExternal(
      outcomeId: outcomeId,
      occurredAtMs: occurredAtMs,
      wordId: wordId,
      skill: skill,
      ok: ok,
    );
    if (accepted) _world.refreshSnapshotAndEmit(forceEmit: true);
    return accepted;
  }

  /// Marks [wordId] met in [ProgressStore] and refreshes [state].
  /// New Town words count toward daily volume for binge-day immunity.
  void recordWordMet(String wordId) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    _learning.recordWordMet(wordId);
    _world.refreshSnapshotAndEmit();
  }

  /// Completes a Town stop/activity, stepping the town clock forward (clamped at
  /// [TownTimeBlock.night]) and optionally stepping down slump.
  TownDayAdvancedEvent completeStop({
    NeedArea? clearedNeedArea,
    int rewardMoney = 0,
    bool countsAsNeed = true,
  }) => _navigation.completeStop(
    clearedNeedArea: clearedNeedArea,
    rewardMoney: rewardMoney,
    countsAsNeed: countsAsNeed,
  );

  /// Pays an expense such as rent or a bill.
  TownEvent payExpense({
    required String expenseId,
    required int amount,
    NeedArea? clearedNeedArea,
    bool advanceTownClock = true,
  }) {
    final passOut = _navigation.syncClock(
      emit: true,
      deferSameTimestampRefresh: true,
    );
    if (passOut != null) return passOut;
    if (amount <= 0) {
      return const TownNoOpEvent(reason: 'invalid_amount');
    }
    if (_world.paidExpenses.contains(expenseId)) {
      return const TownNoOpEvent(reason: 'already_paid');
    }
    if (_world.money < amount) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }
    _world.money -= amount;
    _world.paidExpenses.add(expenseId);
    if (clearedNeedArea != null) {
      _world.creditNeedClearedIfActive(clearedNeedArea);
    }
    if (advanceTownClock) {
      _navigation.advanceStopClock();
    }
    _world.recordStreakDayIfMet();
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: expenseId,
      money: _world.money,
      placed: false,
    );
  }

  @override
  TownEvent dispatch(TownCommand cmd) {
    final passOut = _navigation.syncClock(
      emit: true,
      deferSameTimestampRefresh: true,
    );
    if (passOut != null) {
      // Quiet mode is a learner setting, not a move in the world, so passing
      // out must not drop it.
      if (cmd is SetQuietMode) setQuietMode(cmd.enabled);
      _world.emitEvent(passOut);
      return passOut;
    }

    final event = switch (cmd) {
      TravelTo() => _navigation.handleTravelTo(cmd),
      SleepAtHome() => _navigation.handleSleepAtHome(),
      BuyItem() => _handleBuyItem(cmd),
      PlaceHomeItem() => _handlePlaceHomeItem(cmd),
      UpdateAppearance() => _handleUpdateAppearance(cmd),
      WalkAway() => _challenges.handleWalkAway(),
      RepeatPrompt() => _challenges.handleRepeatPrompt(),
      TapObject() => _encounters.handleTapObject(cmd),
      TapPerson() => _encounters.handleTapPerson(cmd),
      SubmitListeningPick() => _challenges.handleSubmitListeningPick(cmd),
      SubmitSpeech() => _challenges.handleSubmitSpeech(cmd),
      SubmitQuietBubble() => _challenges.handleSubmitQuietBubble(cmd),
      SetQuietMode() => _handleSetQuietMode(cmd),
      CompleteStop() => completeStop(
        clearedNeedArea: cmd.clearedNeedArea,
        rewardMoney: cmd.rewardMoney,
        countsAsNeed: cmd.countsAsNeed,
      ),
      PayExpense() => _handlePayExpense(cmd),
      SchedulePlan() => _navigation.handleSchedulePlan(cmd),
    };
    _world.emitEvent(event);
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

  TownEvent _handleBuyItem(BuyItem cmd) {
    if (cmd.count <= 0) {
      return const TownNoOpEvent(reason: 'invalid_count');
    }
    final item = _world.pack.items[cmd.itemId];
    if (item == null) {
      return const TownNoOpEvent(reason: 'unknown_item');
    }
    if (!_world.isItemUnlocked(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_locked');
    }

    final isHome = _world.economyConfig.isHomeItem(item);
    if (isHome) {
      if (cmd.count != 1) {
        return const TownNoOpEvent(reason: 'invalid_count');
      }
      if (_world.ownedHomeItems.contains(cmd.itemId)) {
        return const TownNoOpEvent(reason: 'already_owned');
      }
    }

    final stock = _world.dailyState.shopStock[_world.currentBuildingId];
    if (stock == null || !stock.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'out_of_stock');
    }

    final totalCost = _world.economyConfig.priceFor(cmd.itemId) * cmd.count;
    if (_world.money < totalCost) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }

    _world.money -= totalCost;
    if (isHome) {
      _world.ownedHomeItems.add(cmd.itemId);
      _world.homeItemStates.putIfAbsent(cmd.itemId, () => false);
    } else {
      _world.purchasedConsumables[cmd.itemId] =
          (_world.purchasedConsumables[cmd.itemId] ?? 0) + cmd.count;
    }

    _challenges.confirmWrongItemPurchase(cmd.itemId);

    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _world.money,
      placed: false,
    );
  }

  TownEvent _handlePlaceHomeItem(PlaceHomeItem cmd) {
    if (_world.currentBuildingId != _world.activeHomeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    if (!_world.ownedHomeItems.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_not_owned');
    }
    if (cmd.spotId != null) {
      final room = _world.currentRoomId == null
          ? null
          : _world.pack.rooms[_world.currentRoomId];
      if (room != null &&
          room.spots.isNotEmpty &&
          !room.spots.containsKey(cmd.spotId)) {
        return const TownNoOpEvent(reason: 'unknown_spot');
      }
    }

    _world.homeItemStates[cmd.itemId] = true;
    _world.placedHomeItemSpots[cmd.itemId] = cmd.spotId ?? '';
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _world.money,
      placed: true,
      spotId: cmd.spotId,
    );
  }

  TownEvent _handleUpdateAppearance(UpdateAppearance cmd) {
    for (final gearId in cmd.appearance.gearIds) {
      if (_world.pack.items.containsKey(gearId) &&
          !_world.isItemUnlocked(gearId)) {
        return const TownNoOpEvent(reason: 'gear_locked');
      }
    }
    _world.appearance = cmd.appearance;
    _world.refreshSnapshotAndEmit(forceEmit: true);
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
  TownSave exportSave() => _saves.exportSave();

  @override
  void loadSave(TownSave save) => _saves.loadSave(save, emit: true);

  /// Closes the [changes] and [events] stream controllers.
  Future<void> dispose() async {
    await _progressSub?.cancel();
    _progressSub = null;
    if (!_world.changes.isClosed) {
      await _world.changes.close();
    }
    if (!_world.events.isClosed) {
      await _world.events.close();
    }
  }
}
