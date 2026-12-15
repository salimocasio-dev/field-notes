import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/town_calendar.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_plans.dart';
import 'package:coqui_world/src/town_slump.dart';

/// Grades Town outcomes in the shared progress store.
final class TownLearningOutcomeHandler {
  TownLearningOutcomeHandler(this._world);

  final TownEngineState _world;
  final _consumedChallenges = Expando<bool>();

  void recordWordMet(String wordId) {
    _markMet(_resolve(wordId));
    _world.syncA1StageProgress();
    _world.recordStreakDayIfMet();
  }

  void recordChallenge(
    TownActiveChallenge challenge, {
    required Skill skill,
    required bool ok,
  }) {
    if (_consumedChallenges[challenge] == true ||
        (challenge.isIntroOnly && !ok)) {
      return;
    }
    _consumedChallenges[challenge] = true;
    final target = _resolve(challenge.targetWordId);
    if (challenge.isIntroOnly) {
      if (_world.progress is TownProgressStore) {
        _markMet(target);
        _world.syncA1StageProgress();
      } else {
        _answer(target.key, skill, ok: ok, intro: true);
      }
    } else {
      _grade(target, skill, ok: ok, markMet: true);
    }
    _world.recordStreakDayIfMet();
  }

  bool recordPlan(String wordId, {required bool remembered}) {
    if (!canGradePlanWordOnRealClock(
      pack: _world.pack,
      progress: _world.progress,
      wordId: wordId,
      nowMs: _world.clock.nowMs(),
      gradedPlanWordsToday: _world.gradedPlanWordsToday,
      calendar: _world.calendar,
    )) {
      return false;
    }
    final target = _resolve(wordId);
    _world.gradedPlanWordsToday.add(target.key);
    _grade(
      target,
      Skill.ear,
      ok: remembered,
      markMet: remembered && target.isSavedWord,
    );
    return true;
  }

  /// Called after the engine has synchronized the real clock.
  bool recordExternal({
    required String outcomeId,
    required int occurredAtMs,
    required String wordId,
    required Skill skill,
    required bool ok,
  }) {
    if (outcomeId.trim().isEmpty ||
        occurredAtMs > _world.clock.nowMs() ||
        _world.externalLearningOutcomeIdsToday.contains(outcomeId)) {
      return false;
    }
    final yesterday = TownCalendar.addDays(_world.lastRealDayUtc, -1);
    if (occurredAtMs <= _world.calendar.dayEndMs(yesterday)) return false;

    final target = _resolve(wordId);
    if (target.item == null && !target.isSavedWord) return false;
    if (skill == Skill.mouth &&
        (_world.quietMode ||
            (target.isSavedWord &&
                !_world.progress.openForSpeaking(target.key)))) {
      return false;
    }
    _world.externalLearningOutcomeIdsToday.add(outcomeId);
    final item = target.item;
    _grade(
      item == null
          ? target
          : (key: cachedItemProgressKey(item), item: item, isSavedWord: false),
      skill,
      ok: ok,
      markMet: true,
    );
    _world.recordStreakDayIfMet();
    return true;
  }

  void _markMet(_LearningTarget target) {
    if (target.isSavedWord) {
      // The initial saved-list schedule becomes an active encounter without
      // contributing to Town's new-word volume.
      if (!_world.progress.isMet(target.key)) {
        _world.progress.markMet(target.key);
      }
    } else {
      _world.ensureWordMet(target.key);
    }
  }

  _LearningTarget _resolve(String wordId) {
    final directItem = _world.pack.items[wordId];
    if (directItem != null) {
      return (
        key: cachedItemProgressKey(directItem),
        item: directItem,
        isSavedWord: false,
      );
    }
    final added = _world.progress.addedWord(wordId);
    return (
      key: added?.key ?? wordId,
      item: added == null ? _world.itemByWordOrLemma(wordId) : null,
      isSavedWord: added != null,
    );
  }

  void _grade(
    _LearningTarget target,
    Skill skill, {
    required bool ok,
    required bool markMet,
  }) {
    final item = target.item;
    final area = item?.area;
    final atMs = _world.clock.nowMs();
    bool isSelectedDue() =>
        _world.progress.due(skill, at: atMs).contains(target.key);
    final hadActiveNeed =
        ok &&
        item != null &&
        item.isCore &&
        area != null &&
        (skill != Skill.mouth || _world.isItemEligibleForSpeaking(item.id)) &&
        isSelectedDue() &&
        _world.hasActiveNeedForArea(area);
    if (markMet) _markMet(target);
    _answer(target.key, skill, ok: ok);
    if (ok && target.isSavedWord) _world.savedWordCompletedToday = true;
    if (hadActiveNeed && !isSelectedDue()) {
      _world.needsClearedToday += 1;
      if (_world.slumpLevel > 0) {
        _world.slumpLevel = recoverSlumpOnNeedCleared(_world.slumpLevel);
      }
    }
  }

  void _answer(
    String key,
    Skill skill, {
    required bool ok,
    bool intro = false,
  }) {
    _world.progress.answer(key, skill, ok: ok, intro: intro);
    _world.syncA1StageProgress();
  }
}

typedef _LearningTarget = ({String key, TownItem? item, bool isSavedWord});
