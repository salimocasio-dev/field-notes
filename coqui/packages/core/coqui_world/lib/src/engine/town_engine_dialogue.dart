import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/town_dialogue_selector.dart';

/// Builds the current dialogue context for encounters and challenges.
final class TownEngineDialogue {
  TownEngineDialogue(this._world);

  final TownEngineState _world;

  late final bool _hasWordListCriteriaRules = _world.pack.dialogueRules.any(
    (r) =>
        r.criteria.containsKey('wordIds') ||
        r.criteria.containsKey('lineWordIds'),
  );
  late final bool _hasWeatherCriteriaRules = _world.pack.dialogueRules.any(
    (r) =>
        r.criteria.containsKey('weather') ||
        r.criteria.containsKey('worldFlags'),
  );

  TownDialogueRule? selectRule({
    required String event,
    String? speakerId,
    TownItem? item,
    NeedArea? activeNeed,
    String? recentEvent,
    TownPromptKind? promptKind,
    int? count,
  }) {
    return _world.dialogueSelector.select(
      DialogueContext(
        event: event,
        speaker: speakerId,
        place: _world.currentBuildingId,
        room: _world.currentRoomId,
        timeBlock: _world.timeBlock,
        activeNeed: activeNeed ?? item?.area,
        recentEvent: recentEvent,
        level: _world.learnerLevel,
        promptKind: promptKind,
        count: count,
        item: item,
        worldFlags: _world.effectiveWorldFlags(
          includeWeather: _hasWeatherCriteriaRules,
        ),
        dueProgressKeys: _collectActiveDueProgressKeys(),
      ),
      rng: _world.rng,
      applyCooldown: false,
    );
  }

  void applyCooldown(TownDialogueRule? rule) {
    if (rule != null) {
      _world.dialogueSelector.recordSelected(rule);
    }
  }

  Set<String> _collectActiveDueProgressKeys() {
    if (!_hasWordListCriteriaRules) return const {};
    final atMs = _world.clock.nowMs();
    final progress = _world.progress;
    return {
      ...progress.due(Skill.ear, at: atMs),
      ...progress.due(Skill.mouth, at: atMs),
      if (progress is TownProgressStore) ...progress.due(Skill.read, at: atMs),
    };
  }
}
