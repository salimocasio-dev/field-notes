part of 'town_room_play_controller.dart';

extension _TownRoomPlayMama on TownRoomPlayController {
  TownSpokenBeat? _speak({
    required String? lineKey,
    String? speakerNpcId,
    List<String> provesWordIds = const <String>[],
    bool markWords = true,
    _ActionTrace? trace,
  }) {
    if (lineKey == null || lineKey.isEmpty) return null;

    final keyMatches = <TownDialogueRule>[];
    for (final rule in pack.dialogueRules) {
      if (rule.criteria['event'] != 'quest') continue;
      final ruleRoom = rule.criteria['room'];
      if (ruleRoom != null && ruleRoom != script.roomId) continue;
      final matchesKey =
          rule.criteria['beat'] == lineKey ||
          rule.criteria['lineKey'] == lineKey ||
          rule.id == lineKey;
      if (matchesKey) keyMatches.add(rule);
    }
    if (keyMatches.isEmpty) return null;

    var candidates = keyMatches;
    if (speakerNpcId != null && speakerNpcId.isNotEmpty) {
      final exact = [
        for (final rule in keyMatches)
          if (rule.criteria['speaker'] == speakerNpcId) rule,
      ];
      if (exact.isNotEmpty) {
        candidates = exact;
      } else {
        final unspecified = [
          for (final rule in keyMatches)
            if (rule.criteria['speaker'] == null) rule,
        ];
        if (unspecified.isNotEmpty) candidates = unspecified;
      }
    }

    final picked = lineDeck.pickRule(
      poolKey: 'quest:${script.roomId}:$lineKey',
      candidates: candidates,
      isTeachingLine: false,
    );
    if (picked == null) return null;

    final ruleProves = <String>[
      if (picked.criteria['provesWords'] is List)
        for (final entry in picked.criteria['provesWords'] as List)
          if (entry is String && entry.isNotEmpty) entry,
    ];
    final mergedProves = <String>{...provesWordIds, ...ruleProves}.toList();
    if (markWords && !deferSpeechWordMarks) {
      _markWordsMet(mergedProves);
    }

    final resolvedSpeaker =
        (picked.criteria['speaker'] as String?) ??
        speakerNpcId ??
        script.companionNpcId;
    final beat = TownSpokenBeat(
      speakerNpcId: resolvedSpeaker,
      lineKey: lineKey,
      ruleId: picked.id,
      text: picked.template,
      clipId: picked.clipId,
      provesWordIds: mergedProves,
      timestampMs: _nowMs(),
      marksWords: markWords,
    );
    _latestSpeech = beat;
    _spokenHistory.add(beat);
    trace?.spokenBeats.add(beat);
    onSpeak?.call(beat);
    return beat;
  }

  void _recordFailedAttempt(_ActionTrace trace) {
    if (_mama.mode != TownMamaMode.withYou) return;
    final next = _mama.consecutiveFailedAttempts + 1;
    if (next < 2) {
      _mama = _mama.copyWith(consecutiveFailedAttempts: next);
      return;
    }

    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    TownQuestHintStep? helpStep;
    final snap = snapshot;
    for (final quest in script.quests) {
      if (!_revealedQuestIds.contains(quest.id) ||
          _doneQuestIds.contains(quest.id) ||
          quest.isPrankOnMama) {
        continue;
      }
      for (final step in quest.hintSteps) {
        if (!step.until.evaluate(snap)) {
          helpStep = step;
          break;
        }
      }
      if (helpStep != null) break;
    }

    if (helpStep != null) {
      _mama = _mama.copyWith(
        pose: 'kneeling_point',
        currentSpotId: helpStep.targetId,
        pointedTargetId: helpStep.targetId,
      );
      _emitEvent(
        TownRoomPlayEventKind.mamaSteppedInHelp,
        targetId: helpStep.targetId,
        trace: trace,
      );
      _speak(
        lineKey: script.helpStepInLineKey ?? helpStep.lineKey,
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    } else if (script.helpStepInLineKey != null) {
      _emitEvent(TownRoomPlayEventKind.mamaSteppedInHelp, trace: trace);
      _speak(
        lineKey: script.helpStepInLineKey,
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    }
  }

  _TroubleDecision _evaluateTroubleRules({
    required TownPlayVerb verb,
    String? targetId,
    String? targetFixtureStateAfter,
    required _ActionTrace trace,
  }) {
    final snap = snapshot;
    TownTroubleRule? matched;
    for (final rule in script.troubleRules) {
      if (!rule.verbs.contains(verb)) continue;
      if (rule.targetId != null && rule.targetId != targetId) continue;
      if (rule.targetFixtureStateAfter != null &&
          rule.targetFixtureStateAfter != targetFixtureStateAfter) {
        continue;
      }
      if (rule.when != null && !rule.when!.evaluate(snap)) continue;
      matched = rule;
      break;
    }
    if (matched == null) return const _TroubleDecision.allow();

    final isWatching =
        (_mama.mode == TownMamaMode.withYou && matched.caughtWhenWithYou) ||
        (_mama.mode == TownMamaMode.busy &&
            (!_mama.backTurned || matched.caughtWhenBusy));

    if (isWatching) {
      final counterKey = 'trouble_catches:${matched.id}';
      final catches = _counters[counterKey] ?? 0;
      if (matched.maxCatchesBeforeGiveUp == null ||
          catches < matched.maxCatchesBeforeGiveUp!) {
        _counters[counterKey] = catches + 1;
        _mama = _mama.copyWith(pose: 'scolding_warm');
        _emitEvent(
          TownRoomPlayEventKind.troubleCaught,
          verb: verb,
          subjectId: targetId,
          targetId: matched.id,
          trace: trace,
        );
        _speak(
          lineKey: matched.catchLineKey,
          speakerNpcId: script.companionNpcId,
          provesWordIds: matched.provesWordIds,
          trace: trace,
        );
        return _TroubleDecision(
          caught: true,
          restoreOnCatch: matched.restoreOnCatch,
          gaveUp: false,
        );
      }

      _mama = _mama.copyWith(pose: 'laughing');
      if (matched.setFlagOnSuccess != null) {
        _flags[matched.setFlagOnSuccess!] = true;
      }
      _markWordsMet(matched.provesWordIds);
      _emitEvent(
        TownRoomPlayEventKind.troubleGiveUp,
        verb: verb,
        subjectId: targetId,
        targetId: matched.id,
        trace: trace,
      );
      _speak(
        lineKey: matched.giveUpLineKey,
        speakerNpcId: script.companionNpcId,
        provesWordIds: matched.provesWordIds,
        trace: trace,
      );
      return const _TroubleDecision(
        caught: false,
        restoreOnCatch: false,
        gaveUp: true,
      );
    }

    if (matched.setFlagOnSuccess != null) {
      _flags[matched.setFlagOnSuccess!] = true;
    }
    _markWordsMet(matched.provesWordIds);
    _emitEvent(
      TownRoomPlayEventKind.troubleMissed,
      verb: verb,
      subjectId: targetId,
      targetId: matched.id,
      trace: trace,
    );
    return const _TroubleDecision.allow();
  }

  void _performTapMama({String? focusedQuestId, required _ActionTrace trace}) {
    TownRoomQuest? targetQuest;
    if (focusedQuestId != null &&
        _revealedQuestIds.contains(focusedQuestId) &&
        !_doneQuestIds.contains(focusedQuestId)) {
      for (final q in script.quests) {
        if (q.id == focusedQuestId) {
          targetQuest = q;
          break;
        }
      }
    }
    targetQuest ??= [
      for (final q in script.quests)
        if (_revealedQuestIds.contains(q.id) && !_doneQuestIds.contains(q.id))
          q,
    ].firstOrNull;

    if (targetQuest == null || targetQuest.isPrankOnMama) {
      _mama = _mama.copyWith(pose: 'laughing', pointedTargetId: null);
      _emitEvent(
        TownRoomPlayEventKind.mamaHintLaughed,
        verb: TownPlayVerb.tapMama,
        targetId: targetQuest?.id,
        trace: trace,
      );
      if (script.prankHintLaughLineKey != null) {
        _speak(
          lineKey: script.prankHintLaughLineKey,
          speakerNpcId: script.companionNpcId,
          trace: trace,
        );
      }
      return;
    }

    final snap = snapshot;
    final nextStep = [
      for (final step in targetQuest.hintSteps)
        if (!step.until.evaluate(snap)) step,
    ].firstOrNull;

    if (nextStep == null) {
      _mama = _mama.copyWith(pose: 'laughing', pointedTargetId: null);
      _emitEvent(
        TownRoomPlayEventKind.mamaHintLaughed,
        verb: TownPlayVerb.tapMama,
        targetId: targetQuest.id,
        trace: trace,
      );
      return;
    }

    _mama = _mama.copyWith(
      pose: 'kneeling_point',
      currentSpotId: nextStep.targetId,
      pointedTargetId: nextStep.targetId,
    );
    _emitEvent(
      TownRoomPlayEventKind.mamaHintPointed,
      verb: TownPlayVerb.tapMama,
      subjectId: targetQuest.id,
      targetId: nextStep.targetId,
      trace: trace,
    );
    if (nextStep.lineKey != null) {
      _speak(
        lineKey: nextStep.lineKey,
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    }
  }

  bool _applyMamaBusySpot(
    String idleSpotId,
    _ActionTrace trace, {
    bool speakLine = true,
  }) {
    final spot = [
      for (final s in script.mamaIdleSpots)
        if (s.id == idleSpotId) s,
    ].firstOrNull;
    if (spot == null) return false;
    if (spot.availableWhen != null && !spot.availableWhen!.evaluate(snapshot)) {
      return false;
    }

    _mama = _mama.copyWith(
      mode: TownMamaMode.busy,
      busySpotId: spot.id,
      currentSpotId: spot.spotId,
      backTurned: spot.backTurned,
      showsMusicNote: spot.showsMusicNote,
      facingKid: false,
      pointedTargetId: null,
      pose: 'busy',
    );
    _emitEvent(
      TownRoomPlayEventKind.mamaModeChanged,
      targetId: spot.id,
      stateValue: 'busy',
      trace: trace,
    );
    if (speakLine &&
        spot.enterLineKey != null &&
        _spokenIdleSpots.add(spot.id)) {
      _speak(
        lineKey: spot.enterLineKey,
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    }
    return true;
  }

  void _applyReturnMamaToWithYou(_ActionTrace trace) {
    _mama = _mama.copyWith(
      mode: TownMamaMode.withYou,
      busySpotId: null,
      backTurned: false,
      showsMusicNote: false,
      facingKid: true,
      pose: 'idle',
    );

    final snap = snapshot;
    for (final rule in script.troubleRules) {
      if (rule.discoveryWhen == null) continue;
      final flagKey = rule.discoveryReactionFlag;
      if (flagKey != null && _flags[flagKey] == true) continue;
      if (!rule.discoveryWhen!.evaluate(snap)) continue;

      if (flagKey != null) _flags[flagKey] = true;
      _mama = _mama.copyWith(pose: 'laughing');
      _markWordsMet(rule.provesWordIds);
      _emitEvent(
        TownRoomPlayEventKind.mamaDiscoveredTrouble,
        targetId: rule.id,
        trace: trace,
      );
      if (rule.discoveryLineKey != null) {
        _speak(
          lineKey: rule.discoveryLineKey,
          speakerNpcId: script.companionNpcId,
          provesWordIds: rule.provesWordIds,
          trace: trace,
        );
      }
    }

    _emitEvent(
      TownRoomPlayEventKind.mamaModeChanged,
      stateValue: 'withYou',
      trace: trace,
    );
  }
}
