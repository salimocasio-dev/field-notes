import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_calendar.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_plans.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;

/// Travel, scheduled plans, and transitions of the Town and UTC clocks.
final class TownNavigationHandler {
  TownNavigationHandler(this._world);

  final TownEngineState _world;

  TownPlan schedulePlan({
    required String wordId,
    required String buildingId,
    TownPlanKind? kind,
    int? townDay,
    TownTimeBlock? timeBlock,
    String? id,
  }) {
    syncClock(emit: true, deferSameTimestampRefresh: true);
    if (_world.pack.layout.buildings.isNotEmpty &&
        _world.pack.layout.buildingById(buildingId) == null) {
      throw ArgumentError.value(
        buildingId,
        'buildingId',
        'Unknown buildingId "$buildingId".',
      );
    }
    final slot = resolveScheduledSlot(
      currentTownDay: _world.townDay,
      currentTimeBlock: _world.timeBlock,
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
    _world.activePlans.add(plan);
    if (kind == TownPlanKind.recurring) {
      _world.recurringPlanIds.add(plan.id);
    }
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return plan;
  }

  /// Evaluates all active plans against the current Town day, time block, and
  /// building, returning any newly resolved plan events.
  List<TownPlanResolvedEvent> resolvePlans() {
    final resolvedDuringSync = <TownPlanResolvedEvent>[];
    final passOut = syncClock(emit: true, resolvedPlansOut: resolvedDuringSync);
    if (passOut != null) {
      final resolvedAfter = _resolvePlansInternal(clearIfEmpty: false);
      if (resolvedAfter.isNotEmpty) {
        _world.refreshSnapshotAndEmit(forceEmit: true);
        final combined = [...resolvedDuringSync, ...resolvedAfter];
        _world.lastResolvedPlans
          ..clear()
          ..addAll(combined);
        return List.unmodifiable(combined);
      }
      return List.unmodifiable(resolvedDuringSync);
    }
    final resolved = _resolvePlansInternal();
    if (resolved.isNotEmpty) {
      _world.refreshSnapshotAndEmit(forceEmit: true);
    }
    return List.unmodifiable(resolved);
  }

  TownDayAdvancedEvent? syncClock({
    required bool emit,
    bool forceEmit = false,
    bool deferSameTimestampRefresh = false,
    List<TownPlanResolvedEvent>? resolvedPlansOut,
  }) {
    final currentDay = _world.calendar.dayKey(_world.clock.nowMs());
    final rawDaysElapsed = TownCalendar.daysBetween(
      _world.lastRealDayUtc,
      currentDay,
    );
    final clampedFutureDay = rawDaysElapsed < 0;
    if (clampedFutureDay) {
      final previousDay = _world.lastRealDayUtc;
      _world.lastRealDayUtc = currentDay;
      if (_world.streakRecordedDayUtc == previousDay) {
        _world.streakRecordedDayUtc = currentDay;
      }
    }
    final daysElapsed = rawDaysElapsed < 0 ? 0 : rawDaysElapsed;
    TownDayAdvancedEvent? passOutEvent;

    if (daysElapsed > 0) {
      final level = unlocks.resolveLearnerLevel(
        _world.progress,
        minimumLevel: _world.initialLearnerLevel,
      );
      final situations = unlocks.computeUnlockedSituations(
        pack: _world.pack,
        progress: _world.progress,
        learnerLevel: level,
        unlockThreshold: _world.economyConfig.situationUnlockThreshold,
      );
      final unlockedBuildings = _world.computeUnlockedBuildingIds(
        level,
        situations,
      );

      final prevNeeds = evaluateNeeds(
        pack: _world.pack,
        progress: _world.progress,
        atMs: _world.calendar.dayEndMs(_world.lastRealDayUtc),
        unlockedBuildingIds: unlockedBuildings,
        receptiveFirstMinPasses: _world.economyConfig.receptiveFirstMinPasses,
        suppressedAreas: _world.suppressedNeedAreas,
      );

      final rollover = evaluateRealDayRollover(
        currentSlumpLevel: _world.slumpLevel,
        daysElapsed: daysElapsed,
        hadActiveNeedsOnPreviousDay: prevNeeds.hasAnyNeed,
        hasActiveNeedsOnSkippedDay: (offset) {
          final skippedDay = TownCalendar.addDays(
            _world.lastRealDayUtc,
            offset,
          );
          final report = evaluateNeeds(
            pack: _world.pack,
            progress: _world.progress,
            atMs: _world.calendar.dayEndMs(skippedDay),
            unlockedBuildingIds: unlockedBuildings,
            receptiveFirstMinPasses:
                _world.economyConfig.receptiveFirstMinPasses,
            suppressedAreas: _world.suppressedNeedAreas,
          );
          return report.hasAnyNeed;
        },
        needsClearedPreviousDay: _world.needsClearedToday,
        normalDailyNeedTarget: _world.normalDailyNeedTarget,
        newWordsMetPreviousDay: _world.newWordsMetToday,
        newWordsMetDayBefore: _world.newWordsMetYesterday,
        bingeSurplus: _world.bingeSurplus,
      );

      _world.slumpLevel = rollover.slumpLevel;
      _world.newWordsMetYesterday = rollover.newWordsMetYesterday;
      _world.bingeSurplus = rollover.bingeSurplus;
      _world.lastRealDayUtc = currentDay;
      _world.needsClearedToday = 0;
      _world.newWordsMetToday = 0;
      _world.streakRecordedDayUtc = null;
      _world.gradedPlanWordsToday.clear();

      if (rollover.passedOut) {
        final homeId = _world.activeHomeBuildingId;
        _world.currentBuildingId = homeId;
        _world.currentRoomId = _world.pack.layout
            .buildingById(homeId)
            ?.entryRoomId;
        _world.clearPromptState();
        _world.townDay += 1;
        _world.timeBlock = TownTimeBlock.morning;
        _world.stopsCompletedInTownDay = 0;
        _world.refreshDailyWorld();
        final resolved = _resolvePlansInternal();
        if (resolvedPlansOut != null) {
          resolvedPlansOut.addAll(resolved);
        }
        passOutEvent = TownDayAdvancedEvent(
          townDay: _world.townDay,
          timeBlock: TownTimeBlock.morning,
          passedOut: true,
        );
      }
    }

    _world.syncA1StageProgress();
    final clockChanged = _world.clock.nowMs() != _world.lastSnapshotAtMs;
    if (daysElapsed > 0 ||
        clampedFutureDay ||
        passOutEvent != null ||
        forceEmit ||
        clockChanged ||
        !deferSameTimestampRefresh) {
      if (emit) {
        _world.refreshSnapshotAndEmit(
          forceEmit: forceEmit || passOutEvent != null,
        );
      } else {
        _world.refreshSnapshot();
      }
    }
    return passOutEvent;
  }

  TownDayAdvancedEvent completeStop({
    NeedArea? clearedNeedArea,
    int rewardMoney = 0,
    bool countsAsNeed = true,
  }) {
    final passOut = syncClock(emit: true, deferSameTimestampRefresh: true);
    if (passOut != null) return passOut;
    if (rewardMoney > 0) {
      _world.money += rewardMoney;
    }
    if (countsAsNeed) {
      _world.creditNeedClearedIfActive(clearedNeedArea);
    }
    advanceStopClock();
    _world.recordStreakDayIfMet();
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _world.townDay,
      timeBlock: _world.timeBlock,
      passedOut: false,
    );
  }

  TownEvent handleSchedulePlan(SchedulePlan cmd) {
    if (cmd.wordId.trim().isEmpty) {
      return const TownNoOpEvent(reason: 'blank_word_id');
    }
    if (cmd.buildingId.trim().isEmpty) {
      return const TownNoOpEvent(reason: 'blank_building_id');
    }
    if (_world.pack.layout.buildingById(cmd.buildingId) == null) {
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

  TownEvent handleTravelTo(TravelTo cmd) {
    final targetBuilding = _world.pack.layout.buildingById(cmd.buildingId);
    if (targetBuilding == null) {
      return const TownNoOpEvent(reason: 'unknown_building');
    }
    if (!_world.isBuildingUnlocked(cmd.buildingId)) {
      return const TownNoOpEvent(reason: 'building_locked');
    }

    final targetRoomId = cmd.roomId ?? targetBuilding.entryRoomId;
    if (_world.pack.rooms.isNotEmpty) {
      final room = _world.pack.rooms[targetRoomId];
      if (room == null || room.buildingId != targetBuilding.id) {
        return const TownNoOpEvent(reason: 'unknown_room');
      }
    }

    final fromBuildingId = _world.currentBuildingId;
    final fromNodeId = _world.pack.layout.buildingById(fromBuildingId)?.nodeId;
    final routeStreetIds = fromNodeId == null
        ? const <String>[]
        : _shortestStreetPath(fromNodeId, targetBuilding.nodeId);

    if (targetBuilding.id == a1.kTownAdultHomeBuildingId &&
        (_world.lifeStage == a1.kTownLifeStageKid ||
            _world.movedOutFlag == false)) {
      _world.lifeStage = a1.kTownLifeStageAdult;
      _world.movedOutFlag = true;
    }
    if (targetBuilding.id != fromBuildingId) {
      _world.a1ExtraIntroQueue.clear();
    }

    _world.currentBuildingId = targetBuilding.id;
    _world.currentRoomId = targetRoomId;
    _world.clearPromptState();
    _resolvePlansInternal();
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownTravelledEvent(
      fromBuildingId: fromBuildingId,
      toBuildingId: targetBuilding.id,
      roomId: targetRoomId,
      routeStreetIds: routeStreetIds,
    );
  }

  TownEvent handleSleepAtHome() {
    if (_world.currentBuildingId != _world.activeHomeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    _world.townDay += 1;
    _world.timeBlock = TownTimeBlock.morning;
    _world.stopsCompletedInTownDay = 0;
    _world.clearPromptState();

    _world.dialogueSelector.tickCooldowns();

    _world.refreshDailyWorld();
    _resolvePlansInternal();
    _world.refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _world.townDay,
      timeBlock: TownTimeBlock.morning,
      passedOut: false,
    );
  }

  bool _hasActivePlanId(String id) =>
      _world.activePlans.any((plan) => plan.id == id);

  String _allocatePlanId() {
    String id;
    do {
      id = 'plan_${++_world.nextPlanSeq}';
    } while (_hasActivePlanId(id));
    return id;
  }

  List<TownPlanResolvedEvent> _resolvePlansInternal({
    bool clearIfEmpty = true,
  }) {
    final remaining = <TownPlan>[];
    final resolved = <TownPlanResolvedEvent>[];
    final rescheduled = <TownPlan>[];

    for (final plan in _world.activePlans) {
      final isDueNow =
          plan.townDay == _world.townDay &&
          plan.timeBlock == _world.timeBlock &&
          plan.buildingId == _world.currentBuildingId;
      final isExpired =
          compareTownSchedule(
            _world.townDay,
            _world.timeBlock,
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
        pack: _world.pack,
        progress: _world.progress,
        wordId: plan.wordId,
        nowMs: _world.clock.nowMs(),
        gradedPlanWordsToday: _world.gradedPlanWordsToday,
        calendar: _world.calendar,
      );
      if (graded) {
        final key = canonicalProgressKey(
          _world.progress,
          _world.pack,
          plan.wordId,
        );
        final item = _world.itemByWordOrLemma(plan.wordId);
        final area = item?.area;
        final contributesToNeed = item != null && item.isCore && area != null;
        final hadActiveNeed =
            remembered &&
            contributesToNeed &&
            _world.hasActiveNeedForArea(area);
        _world.progress.answer(key, Skill.ear, ok: remembered);
        _world.gradedPlanWordsToday.add(key);
        if (remembered &&
            hadActiveNeed &&
            !isWordDueInProgress(
              _world.progress,
              _world.pack,
              plan.wordId,
              atMs: _world.clock.nowMs(),
              skill: Skill.ear,
            )) {
          _world.needsClearedToday += 1;
          if (_world.slumpLevel > 0) {
            _world.slumpLevel = recoverSlumpOnNeedCleared(_world.slumpLevel);
          }
        }
      }

      if (_world.recurringPlanIds.remove(plan.id)) {
        final nextTownDay = plan.townDay >= _world.townDay
            ? plan.townDay + 1
            : (_world.timeBlock.index < plan.timeBlock.index
                  ? _world.townDay
                  : _world.townDay + 1);
        final nextPlan = TownPlan(
          id: _allocatePlanId(),
          wordId: plan.wordId,
          buildingId: plan.buildingId,
          townDay: nextTownDay,
          timeBlock: plan.timeBlock,
        );
        rescheduled.add(nextPlan);
        _world.recurringPlanIds.add(nextPlan.id);
      }

      resolved.add(
        TownPlanResolvedEvent(
          plan: plan,
          remembered: remembered,
          gradedOnRealClock: graded,
        ),
      );
    }

    _world.activePlans = [...remaining, ...rescheduled];
    if (resolved.isNotEmpty) {
      _world.recordStreakDayIfMet();
    }
    if (resolved.isNotEmpty || clearIfEmpty) {
      _world.lastResolvedPlans
        ..clear()
        ..addAll(resolved);
    }
    for (final event in resolved) {
      _world.emitEvent(event);
    }
    return resolved;
  }

  TownTimeBlock _nextTimeBlock(TownTimeBlock block) => switch (block) {
    TownTimeBlock.morning => TownTimeBlock.midday,
    TownTimeBlock.midday => TownTimeBlock.afternoon,
    TownTimeBlock.afternoon => TownTimeBlock.evening,
    TownTimeBlock.evening => TownTimeBlock.night,
    TownTimeBlock.night => TownTimeBlock.night,
  };

  List<String> _shortestStreetPath(String fromNodeId, String toNodeId) {
    if (fromNodeId == toNodeId) return const [];

    final sortedStreets = [..._world.pack.layout.streets]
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

  void advanceStopClock() {
    _world.stopsCompletedInTownDay += 1;
    _world.timeBlock = _nextTimeBlock(_world.timeBlock);
    _resolvePlansInternal();
  }
}
