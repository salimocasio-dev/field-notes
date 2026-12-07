import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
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
    final currentStage = _world.a1Stage;
    final includeWeather =
        _hasWeatherCriteriaRules && _world.dailyState.weather.isNotEmpty;
    final worldFlags =
        (_world.externalWorldFlags.isEmpty &&
            !includeWeather &&
            _world.lifeStage == null &&
            _world.movedOutFlag == null &&
            currentStage == null)
        ? const <String, Object?>{}
        : <String, Object?>{
            ..._world.externalWorldFlags,
            if (_world.dailyState.weather.isNotEmpty)
              'weather': _world.dailyState.weather,
            if (_world.lifeStage != null)
              a1.kTownLifeStageFlag: _world.lifeStage,
            if (_world.movedOutFlag != null)
              a1.kTownMovedOutFlag: _world.movedOutFlag,
            a1.kTownA1StageFlag: ?currentStage,
          };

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
        worldFlags: worldFlags,
        dueWordIds: _collectActiveDueWordIds(),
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

  Set<String> _collectActiveDueWordIds() {
    if (!_hasWordListCriteriaRules) return const {};
    final atMs = _world.clock.nowMs();
    final earDue = _world.progress.due(Skill.ear, at: atMs).toSet();
    final mouthDue = _world.progress.due(Skill.mouth, at: atMs).toSet();
    final readDue = _world.progress is TownProgressStore
        ? _world.progress.due(Skill.read, at: atMs).toSet()
        : const <String>{};
    return <String>{...earDue, ...mouthDue, ...readDue};
  }
}
