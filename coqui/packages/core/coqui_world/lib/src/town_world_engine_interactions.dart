part of 'town_world_engine.dart';

extension _TownWorldEngineInteractions on TownWorldEngine {
  CefrLevel get _learnerLevel => unlocks.resolveLearnerLevel(
    _progress,
    minimumLevel: _initialLearnerLevel,
  );

  void _clearPromptState({bool emitSnapshot = false}) {
    _activePrompt = null;
    _activeChallenge = null;
    _armedQuietBubbleOptionId = null;
    if (emitSnapshot) {
      _refreshSnapshotAndEmit(forceEmit: true);
    }
  }

  void _ensureWordMet(String key) {
    if (!_progress.isMet(key)) {
      _progress.markMet(key);
      _newWordsMetToday += 1;
    }
  }

  void _applyCooldown(TownDialogueRule? rule) {
    if (rule != null) {
      _dialogueSelector.recordSelected(rule);
    }
  }

  Set<String> _collectActiveDueWordIds() {
    if (!_hasWordListCriteriaRules) return const {};
    final atMs = _clock.nowMs();
    final earDue = _progress.due(Skill.ear, at: atMs).toSet();
    final mouthDue = _progress.due(Skill.mouth, at: atMs).toSet();
    final readDue = _progress is TownProgressStore
        ? _progress.due(Skill.read, at: atMs).toSet()
        : const <String>{};
    return <String>{...earDue, ...mouthDue, ...readDue};
  }

  T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }

  void _recordGradedOutcome({
    required String wordId,
    required Skill skill,
    required bool ok,
    required int atMs,
    bool checkSpeakingEligibility = false,
    String? progressKey,
  }) {
    final key = progressKey ?? canonicalProgressKey(_progress, _pack, wordId);
    final item = _itemByWordOrLemma(wordId);
    final area = item?.area;
    final contributesToNeed = item != null && item.isCore && area != null;
    bool isSelectedDue() => progressKey != null
        ? _progress.due(skill, at: atMs).contains(key)
        : isWordDueInProgress(
            _progress,
            _pack,
            wordId,
            atMs: atMs,
            skill: skill,
          );
    final wasDue =
        (!checkSpeakingEligibility || isItemEligibleForSpeaking(wordId)) &&
        isSelectedDue();
    final hadActiveNeed =
        contributesToNeed && wasDue && _hasActiveNeedForArea(area);
    _ensureWordMet(key);
    _progress.answer(key, skill, ok: ok);
    _syncA1StageProgress();
    if (ok && hadActiveNeed && !isSelectedDue()) {
      _needsClearedToday += 1;
      if (_slumpLevel > 0) {
        _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
      }
    }
  }

  TownDialogueRule? _selectRuleForEngine({
    required String event,
    String? speakerId,
    TownItem? item,
    NeedArea? activeNeed,
    String? recentEvent,
    TownPromptKind? promptKind,
    int? count,
  }) {
    final currentStage = a1Stage;
    final includeWeather =
        _hasWeatherCriteriaRules && _dailyState.weather.isNotEmpty;
    final worldFlags =
        (_externalWorldFlags.isEmpty &&
            !includeWeather &&
            _lifeStage == null &&
            _movedOut == null &&
            currentStage == null)
        ? const <String, Object?>{}
        : <String, Object?>{
            ..._externalWorldFlags,
            if (_dailyState.weather.isNotEmpty) 'weather': _dailyState.weather,
            if (_lifeStage != null) a1.kTownLifeStageFlag: _lifeStage,
            if (_movedOut != null) a1.kTownMovedOutFlag: _movedOut,
            a1.kTownA1StageFlag: ?currentStage,
          };

    return _dialogueSelector.select(
      DialogueContext(
        event: event,
        speaker: speakerId,
        place: _currentBuildingId,
        room: _currentRoomId,
        timeBlock: _timeBlock,
        activeNeed: activeNeed ?? item?.area,
        recentEvent: recentEvent,
        level: _learnerLevel,
        promptKind: promptKind,
        count: count,
        item: item,
        worldFlags: worldFlags,
        dueWordIds: _collectActiveDueWordIds(),
      ),
      rng: _rng,
      applyCooldown: false,
    );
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
    final targetItem = _pack.items[targetWordId];
    final effectiveRule =
        rule ??
        _selectRuleForEngine(
          event: 'prompt',
          speakerId: speakerId,
          item: targetItem,
          promptKind: kind,
        ) ??
        _selectRuleForEngine(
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
                _pack,
                effectiveRule.template,
                item: targetItem,
                dueWordSlot: effectiveRule.dueWordSlot,
                speakerId: speakerId,
                speakerName: speakerId == null
                    ? null
                    : _pack.npcs[speakerId]?.name,
                buildingId: _currentBuildingId,
                roomId: _currentRoomId,
                timeBlock: _timeBlock,
                townDay: _townDay,
                money: _money,
              )
            : displayLabelForItem(_pack, targetWordId));
    final resolvedClip =
        clipId ?? effectiveRule?.clipId ?? clipIdForItem(_pack, targetWordId);
    _applyCooldown(effectiveRule);
    _armedQuietBubbleOptionId = null;
    _activePrompt = TownActivePrompt(
      kind: kind,
      speakerId: speakerId,
      text: text,
      clipId: resolvedClip,
      dueWordId: targetWordId,
      options: options,
      allowQuietBubbles: false,
    );
    _activeChallenge = _ActiveChallenge(
      targetWordId: targetWordId,
      sceneItemIds: sceneItemIds,
      speakingPromptText: text,
      speakingClipId: resolvedClip,
      speakerId: speakerId,
      correctionClipId: correctionClipId ?? clipIdForItem(_pack, targetWordId),
      ruleId: effectiveRule?.id,
      progressKey: progressKey,
      isIntroOnly: isIntroOnly,
    );
    _refreshSnapshotAndEmit(forceEmit: true);
    return _activePrompt!;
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
    final rule = _selectRuleForEngine(
      event: event,
      speakerId: speakerId,
      item: item,
      promptKind: kind == TownSpeechOutcomeKind.wrongValidItem
          ? TownPromptKind.wrongItemConfirm
          : null,
    );
    _applyCooldown(rule);
    final text = rule != null
        ? renderDialogueTemplate(
            _pack,
            rule.template,
            item: item,
            dueWordSlot: rule.dueWordSlot,
            speakerId: speakerId,
            speakerName: speakerId == null ? null : _pack.npcs[speakerId]?.name,
            buildingId: _currentBuildingId,
            roomId: _currentRoomId,
            timeBlock: _timeBlock,
            townDay: _townDay,
            money: _money,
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
        progressKey ?? canonicalProgressKey(_progress, _pack, targetWordId);
    _ensureWordMet(key);
    _progress.answer(key, Skill.mouth, ok: false);
    _clearPromptState();
    return _speechOutcome(
      targetWordId: targetWordId,
      kind: TownSpeechOutcomeKind.missed,
      event: 'speech_missed',
      item: wrongId == null ? null : _pack.items[wrongId],
      speakerId: speakerId,
      matchedItemId: wrongId,
      spokenText: spokenText,
      fallbackText:
          _pack.signs[_interactionConfig.confirmWrongOptionSignKey] ??
          (wrongId == null ? null : displayLabelForItem(_pack, wrongId)),
      fallbackClipId: wrongId == null ? null : clipIdForItem(_pack, wrongId),
    );
  }

  TownEvent _handleWalkAway() {
    if (_activePrompt != null ||
        _activeChallenge != null ||
        _armedQuietBubbleOptionId != null) {
      _clearPromptState(emitSnapshot: true);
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
      matchedArea = _firstWhereOrNull(
        room.touchAreas,
        (a) => a.id == cmd.touchAreaId,
      );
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
    final rule = _selectRuleForEngine(event: 'tap_object', item: item);
    _applyCooldown(rule);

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

  TownEvent _handleCompanionWarmPoke(
    TownNpc companion, {
    TownItem? forbiddenTargetItem,
  }) {
    final rule = a1.selectWarmPokeRule(
      pack: _pack,
      companion: companion,
      cycleIndex: _companionPokeCycle,
      forbiddenTargetItem: forbiddenTargetItem,
      cooldowns: _dialogueSelector.cooldowns,
      buildingId: _currentBuildingId,
      roomId: _currentRoomId,
      timeBlock: _timeBlock,
      level: _learnerLevel,
      a1Stage: a1Stage,
      townDay: _townDay,
      money: _money,
    );
    if (rule == null) {
      return const TownNoOpEvent(reason: 'no_safe_warm_poke');
    }
    _companionPokeCycle += 1;
    _applyCooldown(rule);
    final renderedText = renderDialogueTemplate(
      _pack,
      rule.template,
      speakerId: companion.id,
      speakerName: companion.name,
      buildingId: _currentBuildingId,
      roomId: _currentRoomId,
      timeBlock: _timeBlock,
      townDay: _townDay,
      money: _money,
    );
    return TownDialogueEvent(
      speakerId: companion.id,
      text: renderedText,
      clipId: rule.clipId,
      ruleId: rule.id,
    );
  }

  TownEvent _handleTapPerson(TapPerson cmd) {
    final npc = _pack.npcs[cmd.npcId];
    if (npc == null) {
      return const TownNoOpEvent(reason: 'unknown_npc');
    }
    final companion = companionNpc;
    final isCompanion =
        isA1KidMode && companion != null && cmd.npcId == companion.id;
    final presentAtBuilding =
        isCompanion ||
        npc.homeBuildingId == _currentBuildingId ||
        (_dailyState.npcPresence[_currentBuildingId]?.contains(cmd.npcId) ??
            false);
    if (!presentAtBuilding) {
      return const TownNoOpEvent(reason: 'npc_not_present');
    }

    if (isCompanion) {
      if (_activePrompt != null) {
        final forbiddenItem = _activePrompt!.dueWordId == null
            ? null
            : _itemByWordOrLemma(_activePrompt!.dueWordId!);
        return _handleCompanionWarmPoke(
          companion,
          forbiddenTargetItem: forbiddenItem,
        );
      }
      if (a1.hasWarmPokeRulesForCompanion(_pack, companion)) {
        return _handleCompanionWarmPoke(companion);
      }
    }

    final targetId = _findDueRoomItemId();
    if (targetId != null) {
      final useSpeaking =
          !_quietMode &&
          isItemEligibleForSpeaking(targetId) &&
          isWordDueInProgress(
            _progress,
            _pack,
            targetId,
            atMs: _clock.nowMs(),
            skill: Skill.mouth,
          );
      final prompt = useSpeaking
          ? startSpeakingChallenge(targetWordId: targetId, speakerId: cmd.npcId)
          : startListeningChallenge(
              targetWordId: targetId,
              speakerId: cmd.npcId,
            );
      return TownDialogueEvent(
        speakerId: cmd.npcId,
        text: prompt.text,
        clipId: prompt.clipId,
        ruleId: _activeChallenge?.ruleId,
        dueWordId: targetId,
      );
    }

    final greetingRule = _selectRuleForEngine(
      event: 'greet',
      speakerId: cmd.npcId,
    );
    _applyCooldown(greetingRule);
    final greetingText = greetingRule != null
        ? renderDialogueTemplate(
            _pack,
            greetingRule.template,
            dueWordSlot: greetingRule.dueWordSlot,
            speakerId: cmd.npcId,
            speakerName: npc.name,
            buildingId: _currentBuildingId,
            roomId: _currentRoomId,
            timeBlock: _timeBlock,
            townDay: _townDay,
            money: _money,
          )
        : npc.name;
    final greetingClipId = greetingRule?.clipId;

    if (_quietMode && _learnerLevel.index >= CefrLevel.a2.index) {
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
        final outcome = _completeWrongItemMiss(
          targetWordId: targetWordId,
          speakerId: prompt.speakerId,
          wrongId: challenge.pendingWrongItemId,
          spokenText: challenge.pendingWrongSpokenText,
          progressKey: challenge.progressKey,
        );
        _refreshSnapshotAndEmit(forceEmit: true);
        return outcome;
      }
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (prompt?.kind != TownPromptKind.listening) {
      return const TownNoOpEvent(reason: 'no_listening_prompt');
    }

    final matchedOption = _firstWhereOrNull(
      prompt!.options,
      (o) => o.itemId == cmd.itemId || o.id == cmd.itemId,
    );
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    final pickedId = matchedOption.itemId ?? matchedOption.id;
    final targetWordId = prompt.dueWordId!;
    final correct = pickedId == targetWordId;
    final challenge = _activeChallenge!;

    if (challenge.isIntroOnly) {
      if (correct) {
        final key =
            challenge.progressKey ??
            canonicalProgressKey(_progress, _pack, targetWordId);
        if (_progress is TownProgressStore) {
          _ensureWordMet(key);
          _syncA1StageProgress();
        } else {
          _progress.answer(key, Skill.ear, ok: true, intro: true);
          _syncA1StageProgress();
        }
        _clearPromptState(emitSnapshot: true);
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

    if (!challenge.firstPickGraded) {
      challenge.firstPickGraded = true;
      _recordGradedOutcome(
        wordId: targetWordId,
        skill: Skill.ear,
        ok: correct,
        atMs: _clock.nowMs(),
        progressKey: challenge.progressKey,
      );
    }

    if (correct) {
      _clearPromptState(emitSnapshot: true);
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
        _recordGradedOutcome(
          wordId: targetWordId,
          skill: Skill.mouth,
          ok: true,
          atMs: _clock.nowMs(),
          checkSpeakingEligibility: true,
          progressKey: challenge.progressKey,
        );
        _clearPromptState(emitSnapshot: true);
        return _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.accepted,
          event: 'speech_accepted',
          item: _pack.items[targetWordId],
          speakerId: prompt.speakerId,
          matchedItemId: targetWordId,
          spokenText: match.spokenText,
          fallbackText: _pack.language.micWords['right'],
          fallbackClipId: clipIdForItem(_pack, targetWordId),
        );

      case TownSpeechOutcomeKind.wrongValidItem:
        final wrongId = match.matchedItemId!;
        final wrongLabel = displayLabelForItem(_pack, wrongId);
        final wrongClip = clipIdForItem(_pack, wrongId);
        final outcome = _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.wrongValidItem,
          event: 'wrong_item',
          item: _pack.items[wrongId],
          speakerId: prompt.speakerId,
          matchedItemId: wrongId,
          spokenText: match.spokenText,
          fallbackText:
              _pack.signs[_interactionConfig.wrongItemSignKey] ?? wrongLabel,
          fallbackClipId: wrongClip,
        );
        final retryLabel =
            _pack.signs[_interactionConfig.retryOptionSignKey] ??
            _pack.language.micWords['notYet'] ??
            kWrongItemRetryOptionId;
        challenge.pendingWrongItemId = wrongId;
        challenge.pendingWrongSpokenText = match.spokenText;
        _activePrompt = TownActivePrompt(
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
        _refreshSnapshotAndEmit(forceEmit: true);
        return outcome;

      case TownSpeechOutcomeKind.unrecognized:
      case TownSpeechOutcomeKind.missed:
        return _speechOutcome(
          targetWordId: targetWordId,
          kind: TownSpeechOutcomeKind.unrecognized,
          event: 'unrecognized',
          item: _pack.items[targetWordId],
          speakerId: prompt.speakerId,
          spokenText: match.spokenText,
          fallbackText:
              _pack.signs[_interactionConfig.unrecognizedSignKey] ??
              _pack.language.micWords['notYet'] ??
              _interactionConfig.unrecognizedSignKey,
          fallbackClipId: null,
        );
    }
  }

  TownEvent _handleSubmitQuietBubble(SubmitQuietBubble cmd) {
    if (_learnerLevel.index < CefrLevel.a2.index) {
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

    final matchedOption = _firstWhereOrNull(
      prompt.options,
      (o) => o.id == cmd.optionId,
    );
    if (matchedOption == null) {
      return const TownNoOpEvent(reason: 'invalid_option');
    }

    if (_armedQuietBubbleOptionId != matchedOption.id) {
      _armedQuietBubbleOptionId = matchedOption.id;
    } else {
      _clearPromptState(emitSnapshot: true);
    }
    return TownQuietReplyEvent(
      optionId: matchedOption.id,
      text: matchedOption.label,
      clipId: matchedOption.clipId,
    );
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
      final id = area.itemId;
      if (id == null || !_pack.items.containsKey(id)) continue;
      if (!isItemUnlocked(id)) continue;
      bool due(Skill s) =>
          isWordDueInProgress(_progress, _pack, id, atMs: atMs, skill: s);
      if (due(Skill.ear) ||
          (!_quietMode && isItemEligibleForSpeaking(id) && due(Skill.mouth))) {
        candidates.add(id);
      }
    }
    if (candidates.isEmpty) return null;
    final sorted = candidates.toList()
      ..sort((a, b) {
        final coreA = _pack.items[a]?.isCore == true ? 0 : 1;
        final coreB = _pack.items[b]?.isCore == true ? 0 : 1;
        return coreA != coreB ? coreA.compareTo(coreB) : a.compareTo(b);
      });
    return sorted.first;
  }
}
