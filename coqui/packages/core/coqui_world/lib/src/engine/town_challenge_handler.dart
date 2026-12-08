import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_dialogue.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/engine/town_navigation_handler.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_speech_matcher.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;
import 'package:collection/collection.dart';

/// Prompt activation, submissions, grading, and Quiet-mode responses.
final class TownChallengeHandler {
  TownChallengeHandler(this._world, this._navigation, this._dialogue);

  final TownEngineState _world;
  final TownNavigationHandler _navigation;
  final TownEngineDialogue _dialogue;

  void setQuietMode(bool enabled) {
    if (_world.quietMode == enabled) return;
    _world.quietMode = enabled;
    if (enabled &&
        (_world.activePrompt?.kind == TownPromptKind.speaking ||
            _world.activePrompt?.kind == TownPromptKind.wrongItemConfirm)) {
      _world.activePrompt = null;
      _world.activeChallenge = null;
    } else if (!enabled &&
        _world.activePrompt?.kind == TownPromptKind.quietChoice) {
      _world.activePrompt = null;
      _world.armedQuietBubbleOptionId = null;
    }
    _world.refreshSnapshotAndEmit(forceEmit: true);
  }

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
    String? progressKey,
    bool isIntroOnly = false,
  }) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    assertGradedLineMaxOneDueWord(
      pack: _world.pack,
      progress: _world.progress,
      atMs: _world.clock.nowMs(),
      targetWordId: targetWordId,
      lineWordIds: lineWordIds,
      dueWordIds: dueWordIds,
      rule: rule,
    );
    final level = _world.learnerLevel;
    final a1Unlocked = level == CefrLevel.a1 && _world.a1Stages.isNotEmpty
        ? _world.unlockedA1Stages
        : null;
    final options = buildListeningOptions(
      pack: _world.pack,
      rng: _world.rng,
      targetWordId: targetWordId,
      currentRoomId: _world.currentRoomId,
      explicitOptionItemIds: optionItemIds,
      desiredCount:
          choiceCount ?? _world.interactionConfig.defaultListeningChoiceCount,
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

  TownActivePrompt startSpeakingChallenge({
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
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    assertGradedLineMaxOneDueWord(
      pack: _world.pack,
      progress: _world.progress,
      atMs: _world.clock.nowMs(),
      targetWordId: targetWordId,
      lineWordIds: lineWordIds,
      dueWordIds: dueWordIds,
      rule: rule,
    );
    if (_world.quietMode) {
      return startListeningChallenge(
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

  TownActivePrompt? startQuietBubblePrompt({
    required String speakerId,
    required String promptText,
    required List<TownPromptOption> options,
    String? clipId,
  }) {
    _navigation.syncClock(emit: true);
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
    if (!_world.quietMode || _world.learnerLevel.index < CefrLevel.a2.index) {
      return null;
    }
    _world.activeChallenge = null;
    _world.armedQuietBubbleOptionId = null;
    _world.activePrompt = TownActivePrompt(
      kind: TownPromptKind.quietChoice,
      speakerId: speakerId,
      text: promptText,
      clipId: clipId,
      dueWordId: null,
      options: options,
      allowQuietBubbles: true,
    );
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return _world.activePrompt;
  }

  TownActivePrompt _activateChallenge({
    required TownPromptKind kind,
    required String targetWordId,
    required String? speakerId,
    required List<TownPromptOption> options,
    required List<String> sceneItemIds,
    required String? promptText,
    required String? clipId,
    String? correctionClipId,
    TownDialogueRule? rule,
    String? progressKey,
    bool isIntroOnly = false,
  }) {
    final targetItem = _world.pack.items[targetWordId];
    final effectiveRule =
        rule ??
        _dialogue.selectRule(
          event: 'prompt',
          speakerId: speakerId,
          item: targetItem,
          promptKind: kind,
        ) ??
        _dialogue.selectRule(
          event: kind == TownPromptKind.speaking
              ? 'speak_prompt'
              : 'listen_prompt',
          speakerId: speakerId,
          item: targetItem,
          promptKind: kind,
        );
    if (effectiveRule != null && rule == null) {
      assertRuleMaxOneDueWord(effectiveRule);
    }
    final text =
        promptText ??
        (effectiveRule != null
            ? renderDialogueTemplate(
                _world.pack,
                effectiveRule.template,
                item: targetItem,
                dueWordSlot: effectiveRule.dueWordSlot,
                speakerId: speakerId,
                speakerName: speakerId == null
                    ? null
                    : _world.pack.npcs[speakerId]?.name,
                buildingId: _world.currentBuildingId,
                roomId: _world.currentRoomId,
                timeBlock: _world.timeBlock,
                townDay: _world.townDay,
                money: _world.money,
              )
            : displayLabelForItem(_world.pack, targetWordId));
    final resolvedClip =
        clipId ??
        effectiveRule?.clipId ??
        clipIdForItem(_world.pack, targetWordId);
    _dialogue.applyCooldown(effectiveRule);
    _world.armedQuietBubbleOptionId = null;
    _world.activePrompt = TownActivePrompt(
      kind: kind,
      speakerId: speakerId,
      text: text,
      clipId: resolvedClip,
      dueWordId: targetWordId,
      options: options,
      allowQuietBubbles: false,
    );
    _world.activeChallenge = TownActiveChallenge(
      targetWordId: targetWordId,
      sceneItemIds: sceneItemIds,
      speakingPromptText: text,
      speakingClipId: resolvedClip,
      speakerId: speakerId,
      correctionClipId:
          correctionClipId ?? clipIdForItem(_world.pack, targetWordId),
      ruleId: effectiveRule?.id,
      progressKey: progressKey,
      isIntroOnly: isIntroOnly,
    );
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return _world.activePrompt!;
  }

  TownSpeechOutcomeEvent _speechOutcome({
    required String targetWordId,
    required TownSpeechOutcomeKind kind,
    required String event,
    required TownItem? item,
    required String? speakerId,
    required String? fallbackText,
    required String? fallbackClipId,
    String? matchedItemId,
    String? spokenText,
  }) {
    final rule = _dialogue.selectRule(
      event: event,
      speakerId: speakerId,
      item: item,
      promptKind: kind == TownSpeechOutcomeKind.wrongValidItem
          ? TownPromptKind.wrongItemConfirm
          : null,
    );
    _dialogue.applyCooldown(rule);
    final text = rule != null
        ? renderDialogueTemplate(
            _world.pack,
            rule.template,
            item: item,
            dueWordSlot: rule.dueWordSlot,
            speakerId: speakerId,
            speakerName: speakerId == null
                ? null
                : _world.pack.npcs[speakerId]?.name,
            buildingId: _world.currentBuildingId,
            roomId: _world.currentRoomId,
            timeBlock: _world.timeBlock,
            townDay: _world.townDay,
            money: _world.money,
          )
        : fallbackText;
    return TownSpeechOutcomeEvent(
      targetWordId: targetWordId,
      kind: kind,
      matchedItemId: matchedItemId,
      spokenText: spokenText,
      responseText: text,
      clipId: rule?.clipId ?? fallbackClipId,
    );
  }

  TownSpeechOutcomeEvent _completeWrongItemMiss({
    required String targetWordId,
    required String? speakerId,
    required String? wrongId,
    required String? spokenText,
    String? progressKey,
  }) {
    final key =
        progressKey ??
        canonicalProgressKey(_world.progress, _world.pack, targetWordId);
    _world.ensureWordMet(key);
    _world.progress.answer(key, Skill.mouth, ok: false);
    _world.recordStreakDayIfMet();
    _world.clearPromptState();
    return _speechOutcome(
      targetWordId: targetWordId,
      kind: TownSpeechOutcomeKind.missed,
      event: 'speech_missed',
      item: wrongId == null ? null : _world.pack.items[wrongId],
      speakerId: speakerId,
      matchedItemId: wrongId,
      spokenText: spokenText,
      fallbackText:
          _world.pack.signs[_world
              .interactionConfig
              .confirmWrongOptionSignKey] ??
          (wrongId == null ? null : displayLabelForItem(_world.pack, wrongId)),
      fallbackClipId: wrongId == null
          ? null
          : clipIdForItem(_world.pack, wrongId),
    );
  }

  TownEvent handleWalkAway() {
    if (_world.activePrompt != null ||
        _world.activeChallenge != null ||
        _world.armedQuietBubbleOptionId != null) {
      _world.clearPromptState(emitSnapshot: true);
    }
    return const TownNoOpEvent(reason: 'walked_away');
  }

  TownEvent handleRepeatPrompt() {
    final prompt = _world.activePrompt;
    if (prompt == null) {
      return const TownNoOpEvent(reason: 'no_active_prompt');
    }
    return TownDialogueEvent(
      speakerId: prompt.speakerId ?? 'narrator',
      text: prompt.text,
      clipId: prompt.clipId,
      ruleId: _world.activeChallenge?.ruleId,
      dueWordId: prompt.dueWordId,
    );
  }

  TownEvent handleSubmitListeningPick(SubmitListeningPick cmd) {
    final prompt = _world.activePrompt;
    if (prompt?.kind == TownPromptKind.wrongItemConfirm) {
      final challenge = _world.activeChallenge!;
      final targetWordId = prompt!.dueWordId!;
      if (cmd.itemId == kWrongItemRetryOptionId) {
        _world.activePrompt = TownActivePrompt(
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
        _world.refreshSnapshotAndEmit(forceEmit: true);
        return TownDialogueEvent(
          speakerId: _world.activePrompt!.speakerId ?? 'narrator',
          text: _world.activePrompt!.text,
          clipId: _world.activePrompt!.clipId,
          ruleId: challenge.ruleId,
          dueWordId: targetWordId,
        );
      }
      if (cmd.itemId == kWrongItemConfirmOptionId ||
          cmd.itemId == challenge.pendingWrongItemId) {
        final outcome = _completeWrongItemMiss(
          targetWordId: targetWordId,
          speakerId: prompt.speakerId,
          wrongId: challenge.pendingWrongItemId,
          spokenText: challenge.pendingWrongSpokenText,
          progressKey: challenge.progressKey,
        );
        _world.refreshSnapshotAndEmit(forceEmit: true);
        return outcome;
      }
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (prompt?.kind != TownPromptKind.listening) {
      return const TownNoOpEvent(reason: 'no_listening_prompt');
    }

    final matchedOption = prompt!.options.firstWhereOrNull(
      (o) => o.itemId == cmd.itemId || o.id == cmd.itemId,
    );
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    final pickedId = matchedOption.itemId ?? matchedOption.id;
    final targetWordId = prompt.dueWordId!;
    final correct = pickedId == targetWordId;
    final challenge = _world.activeChallenge!;

    if (challenge.isIntroOnly) {
      if (correct) {
        final key =
            challenge.progressKey ??
            canonicalProgressKey(_world.progress, _world.pack, targetWordId);
        if (_world.progress is TownProgressStore) {
          _world.ensureWordMet(key);
          _world.syncA1StageProgress();
        } else {
          _world.progress.answer(key, Skill.ear, ok: true, intro: true);
          _world.syncA1StageProgress();
        }
        _world.recordStreakDayIfMet();
        _world.clearPromptState(emitSnapshot: true);
        return TownListeningOutcomeEvent(
          targetWordId: targetWordId,
          pickedItemId: pickedId,
          correct: true,
        );
      }
      final correctionClipId =
          challenge.correctionClipId ??
          clipIdForItem(_world.pack, targetWordId);
      _world.refreshSnapshotAndEmit(forceEmit: true);
      return TownListeningOutcomeEvent(
        targetWordId: targetWordId,
        pickedItemId: pickedId,
        correct: false,
        correctionClipId: correctionClipId,
      );
    }

    if (!challenge.firstPickGraded) {
      challenge.firstPickGraded = true;
      _recordGradedOutcome(
        wordId: targetWordId,
        skill: Skill.ear,
        ok: correct,
        atMs: _world.clock.nowMs(),
        progressKey: challenge.progressKey,
      );
    }

    if (correct) {
      _world.clearPromptState(emitSnapshot: true);
      return TownListeningOutcomeEvent(
        targetWordId: targetWordId,
        pickedItemId: pickedId,
        correct: true,
      );
    }

    final correctionClipId =
        challenge.correctionClipId ?? clipIdForItem(_world.pack, targetWordId);
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownListeningOutcomeEvent(
      targetWordId: targetWordId,
      pickedItemId: pickedId,
      correct: false,
      correctionClipId: correctionClipId,
    );
  }

  TownEvent handleSubmitSpeech(SubmitSpeech cmd) {
    if (_world.quietMode) {
      return const TownNoOpEvent(reason: 'quiet_mode_no_speaking');
    }
    final prompt = _world.activePrompt;
    if (prompt == null ||
        (prompt.kind != TownPromptKind.speaking &&
            prompt.kind != TownPromptKind.wrongItemConfirm)) {
      return const TownNoOpEvent(reason: 'no_speaking_prompt');
    }

    final challenge = _world.activeChallenge!;
    final targetWordId = prompt.dueWordId!;
    final match = matchTopOneSpeech(
      pack: _world.pack,
      result: cmd.result,
      targetWordId: targetWordId,
      sceneItemIds: challenge.sceneItemIds,
      minConfidence: _world.interactionConfig.minSpeechConfidence,
    );

    switch (match.kind) {
      case TownSpeechOutcomeKind.accepted:
        _recordGradedOutcome(
          wordId: targetWordId,
          skill: Skill.mouth,
          ok: true,
          atMs: _world.clock.nowMs(),
          checkSpeakingEligibility: true,
          progressKey: challenge.progressKey,
        );
        _world.clearPromptState(emitSnapshot: true);
        return _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.accepted,
          event: 'speech_accepted',
          item: _world.pack.items[targetWordId],
          speakerId: prompt.speakerId,
          matchedItemId: targetWordId,
          spokenText: match.spokenText,
          fallbackText: _world.pack.language.micWords['right'],
          fallbackClipId: clipIdForItem(_world.pack, targetWordId),
        );

      case TownSpeechOutcomeKind.wrongValidItem:
        final wrongId = match.matchedItemId!;
        final wrongLabel = displayLabelForItem(_world.pack, wrongId);
        final wrongClip = clipIdForItem(_world.pack, wrongId);
        final outcome = _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.wrongValidItem,
          event: 'wrong_item',
          item: _world.pack.items[wrongId],
          speakerId: prompt.speakerId,
          matchedItemId: wrongId,
          spokenText: match.spokenText,
          fallbackText:
              _world.pack.signs[_world.interactionConfig.wrongItemSignKey] ??
              wrongLabel,
          fallbackClipId: wrongClip,
        );
        final retryLabel =
            _world.pack.signs[_world.interactionConfig.retryOptionSignKey] ??
            _world.pack.language.micWords['notYet'] ??
            kWrongItemRetryOptionId;
        challenge.pendingWrongItemId = wrongId;
        challenge.pendingWrongSpokenText = match.spokenText;
        _world.activePrompt = TownActivePrompt(
          kind: TownPromptKind.wrongItemConfirm,
          speakerId: prompt.speakerId,
          text: outcome.responseText ?? wrongLabel,
          clipId: outcome.clipId,
          dueWordId: targetWordId,
          options: [
            TownPromptOption(
              id: kWrongItemConfirmOptionId,
              label: wrongLabel,
              clipId: wrongClip,
              itemId: wrongId,
            ),
            TownPromptOption(id: kWrongItemRetryOptionId, label: retryLabel),
          ],
          allowQuietBubbles: false,
        );
        _world.refreshSnapshotAndEmit(forceEmit: true);
        return outcome;

      case TownSpeechOutcomeKind.unrecognized:
      case TownSpeechOutcomeKind.missed:
        return _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.unrecognized,
          event: 'unrecognized',
          item: _world.pack.items[targetWordId],
          speakerId: prompt.speakerId,
          spokenText: match.spokenText,
          fallbackText:
              _world.pack.signs[_world.interactionConfig.unrecognizedSignKey] ??
              _world.pack.language.micWords['notYet'] ??
              _world.interactionConfig.unrecognizedSignKey,
          fallbackClipId: null,
        );
    }
  }

  TownEvent handleSubmitQuietBubble(SubmitQuietBubble cmd) {
    if (_world.learnerLevel.index < CefrLevel.a2.index) {
      return const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1');
    }
    if (!_world.quietMode) {
      return const TownNoOpEvent(reason: 'quiet_mode_inactive');
    }
    final prompt = _world.activePrompt;
    if (prompt == null ||
        prompt.kind != TownPromptKind.quietChoice ||
        !prompt.allowQuietBubbles) {
      return const TownNoOpEvent(reason: 'no_quiet_prompt');
    }

    final matchedOption = prompt.options.firstWhereOrNull(
      (o) => o.id == cmd.optionId,
    );
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (_world.armedQuietBubbleOptionId != matchedOption.id) {
      _world.armedQuietBubbleOptionId = matchedOption.id;
    } else {
      _world.clearPromptState(emitSnapshot: true);
    }
    return TownQuietReplyEvent(
      optionId: matchedOption.id,
      text: matchedOption.label,
      clipId: matchedOption.clipId,
    );
  }

  List<String> _collectCurrentSceneItemIds() {
    final ids = <String>{};
    final room = _world.currentRoomId == null
        ? null
        : _world.pack.rooms[_world.currentRoomId];
    if (room != null) {
      for (final area in room.touchAreas) {
        final itemId = area.itemId;
        if (itemId != null && itemId.isNotEmpty) {
          ids.add(itemId);
        }
      }
    }
    final stock = _world.dailyState.shopStock[_world.currentBuildingId];
    if (stock != null) {
      ids.addAll(stock);
    }
    return ids.toList()..sort();
  }

  void _recordGradedOutcome({
    required String wordId,
    required Skill skill,
    required bool ok,
    required int atMs,
    bool checkSpeakingEligibility = false,
    String? progressKey,
  }) {
    final key =
        progressKey ??
        canonicalProgressKey(_world.progress, _world.pack, wordId);
    final item = _world.itemByWordOrLemma(wordId);
    final area = item?.area;
    final contributesToNeed = item != null && item.isCore && area != null;
    bool isSelectedDue() => progressKey != null
        ? _world.progress.due(skill, at: atMs).contains(key)
        : isWordDueInProgress(
            _world.progress,
            _world.pack,
            wordId,
            atMs: atMs,
            skill: skill,
          );
    final wasDue =
        (!checkSpeakingEligibility ||
            _world.isItemEligibleForSpeaking(wordId)) &&
        isSelectedDue();
    final hadActiveNeed =
        contributesToNeed && wasDue && _world.hasActiveNeedForArea(area);
    _world.ensureWordMet(key);
    _world.progress.answer(key, skill, ok: ok);
    _world.syncA1StageProgress();
    if (ok && hadActiveNeed && !isSelectedDue()) {
      _world.needsClearedToday += 1;
      if (_world.slumpLevel > 0) {
        _world.slumpLevel = recoverSlumpOnNeedCleared(_world.slumpLevel);
      }
    }
    _world.recordStreakDayIfMet();
  }

  void confirmWrongItemPurchase(String itemId) {
    if (_world.activePrompt?.kind == TownPromptKind.wrongItemConfirm &&
        itemId == _world.activeChallenge?.pendingWrongItemId) {
      _world.emitEvent(
        _completeWrongItemMiss(
          targetWordId: _world.activePrompt!.dueWordId!,
          speakerId: _world.activePrompt!.speakerId,
          wrongId: itemId,
          spokenText: _world.activeChallenge!.pendingWrongSpokenText,
          progressKey: _world.activeChallenge?.progressKey,
        ),
      );
    }
  }
}
