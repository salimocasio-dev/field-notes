import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_challenge_handler.dart';
import 'package:coqui_world/src/engine/town_engine_dialogue.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/engine/town_navigation_handler.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_interactions.dart';
import 'package:collection/collection.dart';

/// Object and NPC encounters and the A1 companion's lesson prompts.
final class TownEncounterHandler {
  TownEncounterHandler(
    this._world,
    this._navigation,
    this._challenges,
    this._dialogue,
  );

  final TownEngineState _world;
  final TownNavigationHandler _navigation;
  final TownChallengeHandler _challenges;
  final TownEngineDialogue _dialogue;

  TownEvent handleTapObject(TapObject cmd) {
    final room = _world.currentRoomId == null
        ? null
        : _world.pack.rooms[_world.currentRoomId];
    TownTouchArea? matchedArea;
    if (room != null) {
      matchedArea = room.touchAreas.firstWhereOrNull(
        (a) => a.id == cmd.touchAreaId,
      );
      if (matchedArea == null) {
        return const TownNoOpEvent(reason: 'unknown_touch_area');
      }
    }

    final resolvedItemId = cmd.itemId ?? matchedArea?.itemId;
    if (_world.activePrompt?.kind == TownPromptKind.listening &&
        resolvedItemId != null &&
        _world.activePrompt!.options.any(
          (o) => o.itemId == resolvedItemId || o.id == resolvedItemId,
        )) {
      return _challenges.handleSubmitListeningPick(
        SubmitListeningPick(resolvedItemId),
      );
    }

    final item = resolvedItemId == null
        ? null
        : _world.pack.items[resolvedItemId];
    final rule = _dialogue.selectRule(event: 'tap_object', item: item);
    _dialogue.applyCooldown(rule);

    final clipId =
        rule?.clipId ??
        (resolvedItemId == null
            ? null
            : clipIdForItem(_world.pack, resolvedItemId));
    final label = item != null
        ? displayLabelForItem(_world.pack, item.id)
        : (_world.pack.signs[cmd.touchAreaId] ?? resolvedItemId);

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
      pack: _world.pack,
      companion: companion,
      cycleIndex: _world.companionPokeCycle,
      forbiddenTargetItem: forbiddenTargetItem,
      cooldowns: _world.dialogueSelector.cooldowns,
      buildingId: _world.currentBuildingId,
      roomId: _world.currentRoomId,
      timeBlock: _world.timeBlock,
      level: _world.learnerLevel,
      a1Stage: _world.a1Stage,
      townDay: _world.townDay,
      money: _world.money,
    );
    if (rule == null) {
      return const TownNoOpEvent(reason: 'no_safe_warm_poke');
    }
    _world.companionPokeCycle += 1;
    _dialogue.applyCooldown(rule);
    final renderedText = renderDialogueTemplate(
      _world.pack,
      rule.template,
      speakerId: companion.id,
      speakerName: companion.name,
      buildingId: _world.currentBuildingId,
      roomId: _world.currentRoomId,
      timeBlock: _world.timeBlock,
      townDay: _world.townDay,
      money: _world.money,
    );
    return TownDialogueEvent(
      speakerId: companion.id,
      text: renderedText,
      clipId: rule.clipId,
      ruleId: rule.id,
    );
  }

  TownEvent handleTapPerson(TapPerson cmd) {
    final npc = _world.pack.npcs[cmd.npcId];
    if (npc == null) {
      return const TownNoOpEvent(reason: 'unknown_npc');
    }
    final companion = _world.companionNpc;
    final isCompanion =
        _world.isA1KidMode && companion != null && cmd.npcId == companion.id;
    if (!_isNpcPresent(npc, isCompanion: isCompanion)) {
      return const TownNoOpEvent(reason: 'npc_not_present');
    }

    if (isCompanion) {
      if (_world.activePrompt != null) {
        final forbiddenItem = _world.activePrompt!.dueWordId == null
            ? null
            : _world.itemByWordOrLemma(_world.activePrompt!.dueWordId!);
        return _handleCompanionWarmPoke(
          companion,
          forbiddenTargetItem: forbiddenItem,
        );
      }
      if (a1.hasWarmPokeRulesForCompanion(_world.pack, companion)) {
        return _handleCompanionWarmPoke(companion);
      }
    }

    final targetId = _findDueRoomItemId();
    if (targetId != null) {
      final useSpeaking =
          !_world.quietMode &&
          _world.isItemEligibleForSpeaking(targetId) &&
          isWordDueInProgress(
            _world.progress,
            _world.pack,
            targetId,
            atMs: _world.clock.nowMs(),
            skill: Skill.mouth,
          );
      final prompt = useSpeaking
          ? _challenges.startSpeakingChallenge(
              targetWordId: targetId,
              speakerId: cmd.npcId,
            )
          : _challenges.startListeningChallenge(
              targetWordId: targetId,
              speakerId: cmd.npcId,
            );
      return TownDialogueEvent(
        speakerId: cmd.npcId,
        text: prompt.text,
        clipId: prompt.clipId,
        ruleId: _world.activeChallenge?.ruleId,
        dueWordId: targetId,
      );
    }

    final greetingRule = _dialogue.selectRule(
      event: 'greet',
      speakerId: cmd.npcId,
    );
    _dialogue.applyCooldown(greetingRule);
    final greetingText = greetingRule != null
        ? renderDialogueTemplate(
            _world.pack,
            greetingRule.template,
            dueWordSlot: greetingRule.dueWordSlot,
            speakerId: cmd.npcId,
            speakerName: npc.name,
            buildingId: _world.currentBuildingId,
            roomId: _world.currentRoomId,
            timeBlock: _world.timeBlock,
            townDay: _world.townDay,
            money: _world.money,
          )
        : npc.name;
    final greetingClipId = greetingRule?.clipId;

    if (_world.quietMode && _world.learnerLevel.index >= CefrLevel.a2.index) {
      final quietOptions =
          _world.interactionConfig.quietReplyOptionsBySpeaker[cmd.npcId];
      if (quietOptions != null &&
          quietOptions.length >= kMinQuietBubbleChoices &&
          quietOptions.length <= kMaxQuietBubbleChoices) {
        _challenges.startQuietBubblePrompt(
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

  late final bool _packPlacesNpcsInRooms = _world.pack.npcs.values.any(
    (npc) => npc.hasRoomPlacement,
  );

  bool _isNpcPresent(TownNpc npc, {required bool isCompanion}) {
    final level = _world.learnerLevel;
    final lifeStage = _world.isA1KidMode
        ? TownLifeStage.a1Kid
        : (_world.movedOut || level.index >= CefrLevel.a2.index)
        ? TownLifeStage.a2Adult
        : TownLifeStage.a1Kid;
    if (!npc.isVisibleFor(
      learnerLevel: level,
      lifeStage: lifeStage,
      worldFlags: _world.effectiveWorldFlags(),
    )) {
      return false;
    }
    if (npc.hasRoomPlacement) {
      final roomId = npc.roomForBlock(_world.timeBlock);
      return roomId != null && (roomId == _world.currentRoomId || isCompanion);
    }
    if (isCompanion) return true;
    if (_packPlacesNpcsInRooms) return false;
    final buildingId = _world.currentBuildingId;
    return npc.homeBuildingId == buildingId ||
        (_world.dailyState.npcPresence[buildingId]?.contains(npc.id) ?? false);
  }

  TownActivePrompt? startA1SessionRecheckPrompt({String? speakerId}) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    final candidate = a1.nextA1SessionRecheckItem(
      pack: _world.pack,
      progress: _world.progress,
      learnerLevel: _world.learnerLevel,
      unlockedA1Stages: _world.unlockedA1Stages,
      unlockedSituations: _world.unlockedSituations,
      currentRoomId: _world.currentRoomId,
      a1StageUnlockThreshold: _world.economyConfig.a1StageUnlockThreshold,
    );
    if (candidate == null) return null;
    final resolvedSpeakerId = speakerId ?? _world.companionNpc?.id;
    return _challenges.startListeningChallenge(
      targetWordId: candidate.item.id,
      speakerId: resolvedSpeakerId,
    );
  }

  TownActivePrompt? startA1DuePrompt({
    String? speakerId,
    bool includeSessionRecheck = true,
  }) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    if (includeSessionRecheck) {
      final recheck = startA1SessionRecheckPrompt(speakerId: speakerId);
      if (recheck != null) return recheck;
    }
    final due = a1.nextA1DueReview(
      pack: _world.pack,
      progress: _world.progress,
      nowMs: _world.clock.nowMs(),
      learnerLevel: _world.learnerLevel,
      unlockedA1Stages: _world.unlockedA1Stages,
      unlockedSituations: _world.unlockedSituations,
      currentRoomId: _world.currentRoomId,
      receptiveFirstMinPasses: _world.economyConfig.receptiveFirstMinPasses,
      a1StageUnlockThreshold: _world.economyConfig.a1StageUnlockThreshold,
      includeMouth: !_world.quietMode,
    );
    if (due == null) return null;
    final resolvedSpeakerId = speakerId ?? _world.companionNpc?.id;
    if (due.skill == Skill.mouth &&
        !_world.quietMode &&
        _world.isItemEligibleForSpeaking(due.item.id)) {
      return _challenges.startSpeakingChallenge(
        targetWordId: due.item.id,
        speakerId: resolvedSpeakerId,
      );
    }
    return _challenges.startListeningChallenge(
      targetWordId: due.item.id,
      speakerId: resolvedSpeakerId,
    );
  }

  List<TownItem> nextA1ExtraIntroBatch({
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    return a1.nextA1ExtraIntroBatch(
      pack: _world.pack,
      progress: _world.progress,
      learnerLevel: _world.learnerLevel,
      unlockedA1Stages: _world.unlockedA1Stages,
      currentRoomId: _world.currentRoomId,
      maxBatchSize: maxBatchSize,
      a1StageUnlockThreshold: _world.economyConfig.a1StageUnlockThreshold,
    );
  }

  TownActivePrompt? startA1ExtraIntroPrompt({
    String? speakerId,
    int maxBatchSize = a1.kDefaultA1ExtraIntroBatchSize,
  }) {
    _navigation.syncClock(emit: true, deferSameTimestampRefresh: true);
    _world.a1ExtraIntroQueue.removeWhere((id) {
      final item = _world.pack.items[id];
      return item == null ||
          a1.isA1ItemMet(_world.progress, item) ||
          !_world.isItemUnlocked(id);
    });
    if (_world.a1ExtraIntroQueue.isEmpty) {
      final batch = a1.nextA1ExtraIntroBatch(
        pack: _world.pack,
        progress: _world.progress,
        learnerLevel: _world.learnerLevel,
        unlockedA1Stages: _world.unlockedA1Stages,
        currentRoomId: _world.currentRoomId,
        maxBatchSize: maxBatchSize,
        a1StageUnlockThreshold: _world.economyConfig.a1StageUnlockThreshold,
      );
      for (final item in batch) {
        _world.a1ExtraIntroQueue.add(item.id);
      }
    }
    if (_world.a1ExtraIntroQueue.isEmpty) return null;

    final targetId = _world.a1ExtraIntroQueue.removeAt(0);
    final targetItem = _world.pack.items[targetId];
    final resolvedSpeakerId = speakerId ?? _world.companionNpc?.id;
    final introRule =
        _dialogue.selectRule(
          event: 'intro',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        ) ??
        _dialogue.selectRule(
          event: 'prompt',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        ) ??
        _dialogue.selectRule(
          event: 'listen_prompt',
          speakerId: resolvedSpeakerId,
          item: targetItem,
          promptKind: TownPromptKind.listening,
        );
    if (introRule != null) {
      assertRuleMaxOneDueWord(introRule);
    }
    return _challenges.startListeningChallenge(
      targetWordId: targetId,
      speakerId: resolvedSpeakerId,
      rule: introRule,
      isIntroOnly: true,
    );
  }

  String? _findDueRoomItemId() {
    final room = _world.currentRoomId == null
        ? null
        : _world.pack.rooms[_world.currentRoomId];
    if (room == null) return null;
    final atMs = _world.clock.nowMs();
    final candidates = <String>{};
    for (final area in room.touchAreas) {
      final id = area.itemId;
      if (id == null || !_world.pack.items.containsKey(id)) continue;
      if (!_world.isItemUnlocked(id)) continue;
      bool due(Skill s) => isWordDueInProgress(
        _world.progress,
        _world.pack,
        id,
        atMs: atMs,
        skill: s,
      );
      if (due(Skill.ear) ||
          (!_world.quietMode &&
              _world.isItemEligibleForSpeaking(id) &&
              due(Skill.mouth))) {
        candidates.add(id);
      }
    }
    if (candidates.isEmpty) return null;
    final sorted = candidates.toList()
      ..sort((a, b) {
        final coreA = _world.pack.items[a]?.isCore == true ? 0 : 1;
        final coreB = _world.pack.items[b]?.isCore == true ? 0 : 1;
        return coreA != coreB ? coreA.compareTo(coreB) : a.compareTo(b);
      });
    return sorted.first;
  }
}
