import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/engine/town_engine_state.dart';
import 'package:coqui_world/src/engine/town_navigation_handler.dart';
import 'package:coqui_world/src/town_a1.dart' as a1;
import 'package:coqui_world/src/town_calendar.dart';
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_slump.dart';

/// Exports and restores engine data using the TownSave schema.
final class TownSaveCodec {
  TownSaveCodec(this._world, this._navigation);

  final TownEngineState _world;
  final TownNavigationHandler _navigation;

  TownSave exportSave() {
    _world.syncA1StageProgress();
    final sortedRecurring = [..._world.recurringPlanIds]..sort();
    final sortedGradedToday = [..._world.gradedPlanWordsToday]..sort();
    final isCurrentRealDay =
        _world.lastRealDayUtc == _world.calendar.dayKey(_world.clock.nowMs());
    final currentStage = _world.a1Stage;
    final worldFlags = <String, Object?>{
      ..._world.externalWorldFlags,
      if (_world.lifeStage != null) a1.kTownLifeStageFlag: _world.lifeStage,
      if (_world.movedOutFlag != null)
        a1.kTownMovedOutFlag: _world.movedOutFlag,
      a1.kTownA1StageFlag: ?currentStage,
      'world.homeItemStates': Map<String, bool>.from(_world.homeItemStates),
      'world.placedHomeItemSpots': Map<String, String>.from(
        _world.placedHomeItemSpots,
      ),
      'world.purchasedConsumables': Map<String, int>.from(
        _world.purchasedConsumables,
      ),
      'world.paidExpenses': [..._world.paidExpenses],
      'world.stopsCompletedInTownDay': _world.stopsCompletedInTownDay,
      'world.needsClearedToday': _world.needsClearedToday,
      'world.newWordsMetToday': _world.newWordsMetToday,
      'world.newWordsMetYesterday': _world.newWordsMetYesterday,
      'world.bingeSurplus': _world.bingeSurplus,
      'world.quietMode': _world.quietMode,
      'world.recurringPlanIds': sortedRecurring,
      'world.gradedPlanWordsToday': sortedGradedToday,
      'world.savedWordCompletedToday':
          isCurrentRealDay && _world.savedWordCompletedToday,
      'world.externalLearningOutcomeIdsToday': isCurrentRealDay
          ? ([..._world.externalLearningOutcomeIdsToday]..sort())
          : <String>[],
      'world.nextPlanSeq': _world.nextPlanSeq,
      'world.dailyState': _world.dailyState.toJson(),
    };

    return TownSave(
      schemaVersion: TownSave.currentSchemaVersion,
      townDay: _world.townDay,
      timeBlock: _world.timeBlock,
      currentBuildingId: _world.currentBuildingId,
      currentRoomId: _world.currentRoomId,
      money: _world.money,
      slumpLevel: _world.slumpLevel,
      ownedHomeItems: _world.ownedHomeItems,
      activePlans: _world.activePlans,
      appearance: _world.appearance,
      dialogueCooldowns: _world.dialogueSelector.cooldowns,
      worldFlags: worldFlags,
      normalDailyNeedTarget: _world.normalDailyNeedTarget,
      lastRealDayUtc: _world.lastRealDayUtc,
    );
  }

  void loadSave(TownSave save, {required bool emit}) {
    if (save.schemaVersion != TownSave.currentSchemaVersion) {
      throw FormatException(
        'Unsupported TownSave schemaVersion: ${save.schemaVersion}',
      );
    }
    TownCalendar.parseDayKey(save.lastRealDayUtc);

    final flags = save.worldFlags;
    _world.externalWorldFlags = {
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
      _world.lifeStage = a1.kTownLifeStageAdult;
      _world.movedOutFlag = true;
    } else if (rawLifeStage == a1.kTownLifeStageKid) {
      _world.lifeStage = a1.kTownLifeStageKid;
      _world.movedOutFlag = false;
    } else if (rawLifeStage == null &&
        rawMovedOut == null &&
        a1.packSupportsA1KidMode(_world.pack) &&
        save.currentBuildingId == a1.kTownAdultHomeBuildingId &&
        flags.keys.any((k) => k.startsWith('world.'))) {
      _world.lifeStage = a1.kTownLifeStageAdult;
      _world.movedOutFlag = true;
    } else if (_world.learnerLevel.index >= CefrLevel.a2.index) {
      _world.lifeStage = a1.kTownLifeStageAdult;
      _world.movedOutFlag = true;
    } else if (a1.packSupportsA1KidMode(_world.pack)) {
      _world.lifeStage = a1.kTownLifeStageKid;
      _world.movedOutFlag = false;
    } else {
      _world.lifeStage = null;
      _world.movedOutFlag = null;
    }
    if (rawA1Stage is String && rawA1Stage.trim().isNotEmpty) {
      _world.storedA1Stage = rawA1Stage.trim();
    } else if (_world.lifeStage == a1.kTownLifeStageKid) {
      _world.storedA1Stage = _world.resolvedCurrentA1Stage();
    } else {
      _world.storedA1Stage = null;
    }
    _world.a1ExtraIntroQueue.clear();
    _world.companionPokeCycle = 0;

    _world.townDay = save.townDay < 1 ? 1 : save.townDay;
    _world.timeBlock = save.timeBlock;
    if (_world.pack.layout.buildings.isNotEmpty &&
        _world.pack.layout.buildingById(save.currentBuildingId) == null) {
      _world.currentBuildingId = _world.activeHomeBuildingId;
    } else {
      _world.currentBuildingId = save.currentBuildingId;
    }
    final candidateRoomId =
        save.currentRoomId ??
        _world.pack.layout.buildingById(_world.currentBuildingId)?.entryRoomId;
    if (_world.pack.rooms.isNotEmpty &&
        (candidateRoomId == null ||
            _world.pack.rooms[candidateRoomId] == null ||
            _world.pack.rooms[candidateRoomId]!.buildingId !=
                _world.currentBuildingId)) {
      _world.currentRoomId = _world.pack.layout
          .buildingById(_world.currentBuildingId)
          ?.entryRoomId;
    } else {
      _world.currentRoomId = candidateRoomId;
    }
    _world.money = save.money < 0 ? 0 : save.money;
    _world.slumpLevel = save.slumpLevel.clamp(0, kMaxSlumpLevel);
    _world.ownedHomeItems = [...save.ownedHomeItems];
    _world.activePlans = [...save.activePlans];
    _world.appearance = save.appearance;
    _world.dialogueSelector.setCooldowns(save.dialogueCooldowns);
    _world.normalDailyNeedTarget = save.normalDailyNeedTarget > 0
        ? save.normalDailyNeedTarget
        : kDefaultNormalDailyNeedTarget;
    _world.lastRealDayUtc = save.lastRealDayUtc;
    _world.streakRecordedDayUtc = null;
    _world.clearPromptState();
    _world.lastResolvedPlans.clear();

    final homeStates = <String, bool>{};
    final rawHomeStates = flags['world.homeItemStates'];
    if (rawHomeStates is Map) {
      for (final e in rawHomeStates.entries) {
        if (e.key is String && e.value is bool) {
          homeStates[e.key as String] = e.value as bool;
        }
      }
    }
    for (final itemId in _world.ownedHomeItems) {
      homeStates.putIfAbsent(itemId, () => false);
    }
    _world.homeItemStates = homeStates;

    final spots = <String, String>{};
    final rawSpots = flags['world.placedHomeItemSpots'];
    if (rawSpots is Map) {
      for (final e in rawSpots.entries) {
        if (e.key is String && e.value is String) {
          spots[e.key as String] = e.value as String;
        }
      }
    }
    _world.placedHomeItemSpots = spots;

    final consumables = <String, int>{};
    final rawConsumables = flags['world.purchasedConsumables'];
    if (rawConsumables is Map) {
      for (final e in rawConsumables.entries) {
        if (e.key is String && e.value is num) {
          consumables[e.key as String] = (e.value as num).toInt();
        }
      }
    }
    _world.purchasedConsumables = consumables;

    final rawPaid = flags['world.paidExpenses'];
    _world.paidExpenses = rawPaid is List
        ? [
            for (final v in rawPaid)
              if (v is String) v,
          ]
        : [];

    _world.stopsCompletedInTownDay = _readIntFlag(
      flags['world.stopsCompletedInTownDay'],
    );
    _world.needsClearedToday = _readIntFlag(flags['world.needsClearedToday']);
    _world.newWordsMetToday = _readIntFlag(flags['world.newWordsMetToday']);
    _world.newWordsMetYesterday = _readIntFlag(
      flags['world.newWordsMetYesterday'],
    );
    _world.bingeSurplus = _readIntFlag(flags['world.bingeSurplus']);
    _world.quietMode = flags['world.quietMode'] == true;

    _world.recurringPlanIds.clear();
    final rawRecurring = flags['world.recurringPlanIds'];
    if (rawRecurring is List) {
      for (final v in rawRecurring) {
        if (v is String && v.isNotEmpty) {
          _world.recurringPlanIds.add(v);
        }
      }
    }

    _world.gradedPlanWordsToday.clear();
    final rawGraded = flags['world.gradedPlanWordsToday'];
    if (rawGraded is List) {
      for (final v in rawGraded) {
        if (v is String && v.isNotEmpty) {
          _world.gradedPlanWordsToday.add(
            canonicalProgressKey(_world.progress, _world.pack, v),
          );
        }
      }
    }
    _world.nextPlanSeq = _readIntFlag(flags['world.nextPlanSeq']);

    final sameRealDay =
        save.lastRealDayUtc == _world.calendar.dayKey(_world.clock.nowMs());
    _world.savedWordCompletedToday =
        sameRealDay && flags['world.savedWordCompletedToday'] == true;
    _world.externalLearningOutcomeIdsToday.clear();
    final rawOutcomeIds = flags['world.externalLearningOutcomeIdsToday'];
    if (sameRealDay && rawOutcomeIds is List) {
      _world.externalLearningOutcomeIdsToday.addAll(
        rawOutcomeIds.whereType<String>().where((id) => id.trim().isNotEmpty),
      );
    }

    final rawDaily = flags['world.dailyState'];
    if (rawDaily is Map) {
      _world.dailyState = TownDailyState.fromJson(
        Map<String, dynamic>.from(rawDaily),
      );
    } else {
      _world.refreshDailyWorld();
    }

    _navigation.syncClock(emit: emit, forceEmit: emit);
    _world.recordStreakDayIfMet();
  }

  int _readIntFlag(Object? value, [int fallback = 0]) =>
      value is num ? value.toInt() : fallback;
}
