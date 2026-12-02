import 'dart:async';
import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_economy.dart';
import 'package:coqui_world/src/town_needs.dart';
import 'package:coqui_world/src/town_slump.dart';
import 'package:coqui_world/src/town_unlocks.dart' as unlocks;
import 'package:coqui_world/src/utc_day.dart';

/// Pure-Dart headless Town simulation engine implementing [TownEngine].
class TownWorldEngine implements TownEngine {
  TownWorldEngine({
    required TownPack pack,
    required this._progress,
    required this._clock,
    required this._rng,
    String? homeBuildingId,
    CharacterAppearance? initialAppearance,
    int initialMoney = 0,
    int normalDailyNeedTarget = kDefaultNormalDailyNeedTarget,
    this._initialLearnerLevel,
    this._economyConfig = const TownEconomyConfig(),
    TownSave? initialSave,
  }) : _pack = pack,
       homeBuildingId = _resolveHomeBuildingId(pack, homeBuildingId),
       _normalDailyNeedTarget = normalDailyNeedTarget < 1
           ? 1
           : normalDailyNeedTarget,
       _appearance = initialAppearance ?? _defaultAppearance,
       _money = initialMoney {
    _currentBuildingId = this.homeBuildingId;
    _currentRoomId = _pack.layout
        .buildingById(this.homeBuildingId)
        ?.entryRoomId;
    _lastRealDayUtc = utcDayKey(_clock.nowMs());
    if (initialSave != null) {
      _loadSaveInternal(initialSave, emit: false);
    } else {
      _refreshDailyWorld();
      _state = _buildSnapshot();
    }
  }

  static final CharacterAppearance _defaultAppearance = CharacterAppearance(
    bodyId: 'default',
    skinToneId: 'default',
    hairId: 'default',
    hairColorId: 'default',
    accentColorId: 'default',
  );

  static String _resolveHomeBuildingId(TownPack pack, String? requested) {
    if (requested != null) return requested;
    if (pack.layout.buildingById('home') != null) return 'home';
    if (pack.layout.buildings.isNotEmpty) return pack.layout.buildings.first.id;
    return 'home';
  }

  final TownPack _pack;
  final ProgressStore _progress;
  final Clock _clock;
  final Rng _rng;
  final CefrLevel? _initialLearnerLevel;
  final TownEconomyConfig _economyConfig;
  final StreamController<TownSnapshot> _changes =
      StreamController<TownSnapshot>.broadcast();

  /// Building ID treated as the player's home.
  final String homeBuildingId;

  int _normalDailyNeedTarget;
  int _townDay = 1;
  TownTimeBlock _timeBlock = TownTimeBlock.morning;
  late String _currentBuildingId;
  String? _currentRoomId;
  int _money;
  int _slumpLevel = 0;
  late String _lastRealDayUtc;
  int _stopsCompletedInTownDay = 0;
  int _needsClearedToday = 0;
  int _newWordsMetToday = 0;
  int _newWordsMetYesterday = 0;
  int _bingeSurplus = 0;
  bool _quietMode = false;

  List<String> _ownedHomeItems = [];
  Map<String, bool> _homeItemStates = {};
  Map<String, String> _placedHomeItemSpots = {};
  Map<String, int> _purchasedConsumables = {};
  List<String> _paidExpenses = [];
  List<TownPlan> _activePlans = [];
  CharacterAppearance _appearance;
  Map<String, int> _dialogueCooldowns = {};
  Map<String, Object?> _externalWorldFlags = {};
  TownActivePrompt? _activePrompt;
  late TownDailyState _dailyState;
  late TownSnapshot _state;

  @override
  TownSnapshot get state => _state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  int get slumpLevel => _slumpLevel;
  int get normalDailyNeedTarget => _normalDailyNeedTarget;
  String get lastRealDayUtc => _lastRealDayUtc;
  int get stopsCompletedInTownDay => _stopsCompletedInTownDay;
  int get needsClearedToday => _needsClearedToday;
  int get newWordsMetToday => _newWordsMetToday;
  bool get bingeImmunityActive =>
      _newWordsMetYesterday >= bingeNewWordThreshold(_normalDailyNeedTarget) ||
      _bingeSurplus > 0;
  TownDailyState get dailyState => _dailyState;

  Set<String> get unlockedSituations {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    return unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
  }

  /// Capabilities enabled by home items currently placed at home.
  Set<String> get activeHomeCapabilities {
    final caps = <String>{};
    for (final entry in _homeItemStates.entries) {
      if (!entry.value) continue;
      final item = _pack.items[entry.key];
      if (item != null) {
        caps.addAll(_economyConfig.capabilitiesForItem(item));
      } else {
        final configured = _economyConfig.homeItemCapabilities[entry.key];
        if (configured != null) {
          caps.addAll(configured);
        }
      }
    }
    return Set.unmodifiable(caps);
  }

  bool hasHomeCapability(String capability) =>
      activeHomeCapabilities.contains(capability);

  bool isBuildingUnlocked(String buildingId) {
    if (buildingId == homeBuildingId) return true;
    final building = _pack.layout.buildingById(buildingId);
    if (building == null) return false;
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    return unlocks.isBuildingUnlocked(
      building: building,
      homeBuildingId: homeBuildingId,
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockedSituations: situations,
      config: _economyConfig,
    );
  }

  bool isItemUnlocked(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return false;
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    return unlocks.isItemUnlocked(
      item: item,
      learnerLevel: level,
      unlockedSituations: situations,
    );
  }

  bool isSituationUnlocked(String situationId) =>
      unlockedSituations.contains(unlocks.normalizeSituationId(situationId));

  bool isItemEligibleForSpeaking(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return false;
    return unlocks.isItemEligibleForSpeaking(
      _progress,
      item,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  Set<Skill> eligibleSkillsFor(String itemId) {
    final item = _pack.items[itemId];
    if (item == null) return const {Skill.ear, Skill.read};
    return unlocks.eligibleSkillsForItem(
      _progress,
      item,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  int priceOf(String itemId) => _economyConfig.priceFor(itemId);

  /// Re-evaluates needs against [ProgressStore] at `clock.nowMs()`.
  TownNeedReport inspectNeeds() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    return evaluateNeeds(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );
  }

  /// Synchronizes the engine with the real UTC clock, rolling over any elapsed
  /// days through the slump machine and refreshing [state].
  TownDayAdvancedEvent? syncClock() => _syncClockInternal(emit: true);

  TownDayAdvancedEvent? _syncClockInternal({
    required bool emit,
    bool forceEmit = false,
  }) {
    final currentDay = utcDayKey(_clock.nowMs());
    final daysElapsed = daysBetweenUtcKeys(_lastRealDayUtc, currentDay);
    TownDayAdvancedEvent? passOutEvent;

    if (daysElapsed > 0) {
      final level = unlocks.resolveLearnerLevel(
        _progress,
        minimumLevel: _initialLearnerLevel,
      );
      final situations = unlocks.computeUnlockedSituations(
        pack: _pack,
        progress: _progress,
        learnerLevel: level,
        unlockThreshold: _economyConfig.situationUnlockThreshold,
      );
      final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);

      final prevNeeds = evaluateNeeds(
        pack: _pack,
        progress: _progress,
        atMs: utcDayEndMs(_lastRealDayUtc),
        unlockedBuildingIds: unlockedBuildings,
        receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
      );

      final rollover = evaluateRealDayRollover(
        currentSlumpLevel: _slumpLevel,
        daysElapsed: daysElapsed,
        hadActiveNeedsOnPreviousDay: prevNeeds.hasAnyNeed,
        hasActiveNeedsOnSkippedDay: (offset) {
          final skippedDay = addUtcDays(_lastRealDayUtc, offset);
          final report = evaluateNeeds(
            pack: _pack,
            progress: _progress,
            atMs: utcDayEndMs(skippedDay),
            unlockedBuildingIds: unlockedBuildings,
            receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
          );
          return report.hasAnyNeed;
        },
        needsClearedPreviousDay: _needsClearedToday,
        normalDailyNeedTarget: _normalDailyNeedTarget,
        newWordsMetPreviousDay: _newWordsMetToday,
        newWordsMetDayBefore: _newWordsMetYesterday,
        bingeSurplus: _bingeSurplus,
      );

      _slumpLevel = rollover.slumpLevel;
      _newWordsMetYesterday = rollover.newWordsMetYesterday;
      _bingeSurplus = rollover.bingeSurplus;
      _lastRealDayUtc = currentDay;
      _needsClearedToday = 0;
      _newWordsMetToday = 0;

      if (rollover.passedOut) {
        _currentBuildingId = homeBuildingId;
        _currentRoomId = _pack.layout.buildingById(homeBuildingId)?.entryRoomId;
        _activePrompt = null;
        _townDay += 1;
        _timeBlock = TownTimeBlock.morning;
        _stopsCompletedInTownDay = 0;
        _refreshDailyWorld();
        passOutEvent = TownDayAdvancedEvent(
          townDay: _townDay,
          timeBlock: TownTimeBlock.morning,
          passedOut: true,
        );
      }
    }

    if (emit) {
      _refreshSnapshotAndEmit(forceEmit: forceEmit || passOutEvent != null);
    } else {
      _state = _buildSnapshot();
    }
    return passOutEvent;
  }

  /// Marks [wordId] met in [ProgressStore] if not already met, tracks new-word
  /// daily volume for binge-day immunity, and refreshes [state].
  void recordWordMet(String wordId) {
    syncClock();
    if (!_progress.isMet(wordId)) {
      _progress.markMet(wordId);
      _newWordsMetToday += 1;
    }
    _refreshSnapshotAndEmit();
  }

  /// Completes a Town stop/activity, stepping the town clock forward (clamped at
  /// [TownTimeBlock.night]) and optionally stepping down slump.
  TownDayAdvancedEvent completeStop({
    NeedArea? clearedNeedArea,
    int rewardMoney = 0,
    bool countsAsNeed = true,
  }) {
    final passOut = syncClock();
    if (passOut != null) return passOut;
    if (rewardMoney > 0) {
      _money += rewardMoney;
    }
    if (countsAsNeed) {
      final needs = inspectNeeds();
      final hasMatchingNeed = clearedNeedArea != null
          ? (needs.areaNeeds[clearedNeedArea] ?? NeedSeverity.none) !=
                NeedSeverity.none
          : needs.hasAnyNeed;
      if (hasMatchingNeed) {
        _needsClearedToday += 1;
        if (_slumpLevel > 0) {
          _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
        }
      }
    }
    _stopsCompletedInTownDay += 1;
    _timeBlock = _nextTimeBlock(_timeBlock);
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _townDay,
      timeBlock: _timeBlock,
      passedOut: false,
    );
  }

  /// Pays an expense such as rent or a bill.
  TownEvent payExpense({
    required String expenseId,
    required int amount,
    NeedArea? clearedNeedArea,
    bool advanceTownClock = true,
  }) {
    final passOut = syncClock();
    if (passOut != null) return passOut;
    if (amount <= 0) {
      return const TownNoOpEvent(reason: 'invalid_amount');
    }
    if (_paidExpenses.contains(expenseId)) {
      return const TownNoOpEvent(reason: 'already_paid');
    }
    if (_money < amount) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }
    _money -= amount;
    _paidExpenses.add(expenseId);
    if (clearedNeedArea != null) {
      final needs = inspectNeeds();
      if ((needs.areaNeeds[clearedNeedArea] ?? NeedSeverity.none) !=
          NeedSeverity.none) {
        _needsClearedToday += 1;
        if (_slumpLevel > 0) {
          _slumpLevel = recoverSlumpOnNeedCleared(_slumpLevel);
        }
      }
    }
    if (advanceTownClock) {
      _stopsCompletedInTownDay += 1;
      _timeBlock = _nextTimeBlock(_timeBlock);
    }
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: expenseId,
      money: _money,
      placed: false,
    );
  }

  @override
  TownEvent dispatch(TownCommand cmd) {
    final passOut = syncClock();
    if (passOut != null) return passOut;

    return switch (cmd) {
      TravelTo() => _handleTravelTo(cmd),
      SleepAtHome() => _handleSleepAtHome(),
      BuyItem() => _handleBuyItem(cmd),
      PlaceHomeItem() => _handlePlaceHomeItem(cmd),
      UpdateAppearance() => _handleUpdateAppearance(cmd),
      WalkAway() => _handleWalkAway(),
      RepeatPrompt() ||
      TapObject() ||
      TapPerson() ||
      SubmitListeningPick() ||
      SubmitSpeech() ||
      SubmitQuietBubble() => const TownNoOpEvent(reason: 'not_handled'),
    };
  }

  TownEvent _handleTravelTo(TravelTo cmd) {
    final targetBuilding = _pack.layout.buildingById(cmd.buildingId);
    if (targetBuilding == null) {
      return const TownNoOpEvent(reason: 'unknown_building');
    }
    if (!isBuildingUnlocked(cmd.buildingId)) {
      return const TownNoOpEvent(reason: 'building_locked');
    }

    final targetRoomId = cmd.roomId ?? targetBuilding.entryRoomId;
    if (_pack.rooms.isNotEmpty) {
      final room = _pack.rooms[targetRoomId];
      if (room == null || room.buildingId != targetBuilding.id) {
        return const TownNoOpEvent(reason: 'unknown_room');
      }
    }

    final fromBuildingId = _currentBuildingId;
    final fromNodeId = _pack.layout.buildingById(fromBuildingId)?.nodeId;
    final routeStreetIds = fromNodeId == null
        ? const <String>[]
        : _shortestStreetPath(fromNodeId, targetBuilding.nodeId);

    _currentBuildingId = targetBuilding.id;
    _currentRoomId = targetRoomId;
    _activePrompt = null;
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownTravelledEvent(
      fromBuildingId: fromBuildingId,
      toBuildingId: targetBuilding.id,
      roomId: targetRoomId,
      routeStreetIds: routeStreetIds,
    );
  }

  TownEvent _handleSleepAtHome() {
    if (_currentBuildingId != homeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    _townDay += 1;
    _timeBlock = TownTimeBlock.morning;
    _stopsCompletedInTownDay = 0;
    _activePrompt = null;

    final nextCooldowns = <String, int>{};
    for (final entry in _dialogueCooldowns.entries) {
      final nextValue = entry.value - 1;
      if (nextValue > 0) {
        nextCooldowns[entry.key] = nextValue;
      }
    }
    _dialogueCooldowns = nextCooldowns;

    _refreshDailyWorld();
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownDayAdvancedEvent(
      townDay: _townDay,
      timeBlock: TownTimeBlock.morning,
      passedOut: false,
    );
  }

  TownEvent _handleBuyItem(BuyItem cmd) {
    if (cmd.count <= 0) {
      return const TownNoOpEvent(reason: 'invalid_count');
    }
    final item = _pack.items[cmd.itemId];
    if (item == null) {
      return const TownNoOpEvent(reason: 'unknown_item');
    }
    if (!isItemUnlocked(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_locked');
    }

    final isHome = _economyConfig.isHomeItem(item);
    if (isHome) {
      if (cmd.count != 1) {
        return const TownNoOpEvent(reason: 'invalid_count');
      }
      if (_ownedHomeItems.contains(cmd.itemId)) {
        return const TownNoOpEvent(reason: 'already_owned');
      }
    }

    final stock = _dailyState.shopStock[_currentBuildingId];
    if (stock == null || !stock.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'out_of_stock');
    }

    final totalCost = _economyConfig.priceFor(cmd.itemId) * cmd.count;
    if (_money < totalCost) {
      return const TownNoOpEvent(reason: 'insufficient_funds');
    }

    _money -= totalCost;
    if (isHome) {
      _ownedHomeItems.add(cmd.itemId);
      _homeItemStates.putIfAbsent(cmd.itemId, () => false);
    } else {
      _purchasedConsumables[cmd.itemId] =
          (_purchasedConsumables[cmd.itemId] ?? 0) + cmd.count;
    }

    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _money,
      placed: false,
    );
  }

  TownEvent _handlePlaceHomeItem(PlaceHomeItem cmd) {
    if (_currentBuildingId != homeBuildingId) {
      return const TownNoOpEvent(reason: 'not_at_home');
    }
    if (!_ownedHomeItems.contains(cmd.itemId)) {
      return const TownNoOpEvent(reason: 'item_not_owned');
    }
    if (cmd.spotId != null) {
      final room = _currentRoomId == null ? null : _pack.rooms[_currentRoomId];
      if (room != null &&
          room.spots.isNotEmpty &&
          !room.spots.containsKey(cmd.spotId)) {
        return const TownNoOpEvent(reason: 'unknown_spot');
      }
    }

    _homeItemStates[cmd.itemId] = true;
    _placedHomeItemSpots[cmd.itemId] = cmd.spotId ?? '';
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownInventoryChangedEvent(
      itemId: cmd.itemId,
      money: _money,
      placed: true,
      spotId: cmd.spotId,
    );
  }

  TownEvent _handleUpdateAppearance(UpdateAppearance cmd) {
    for (final gearId in cmd.appearance.gearIds) {
      if (_pack.items.containsKey(gearId) && !isItemUnlocked(gearId)) {
        return const TownNoOpEvent(reason: 'gear_locked');
      }
    }
    _appearance = cmd.appearance;
    _refreshSnapshotAndEmit(forceEmit: true);
    return TownAppearanceUpdatedEvent(appearance: cmd.appearance);
  }

  TownEvent _handleWalkAway() {
    if (_activePrompt != null) {
      _activePrompt = null;
      _refreshSnapshotAndEmit(forceEmit: true);
    }
    return const TownNoOpEvent(reason: 'walked_away');
  }

  @override
  TownSave exportSave() {
    final worldFlags = <String, Object?>{
      ..._externalWorldFlags,
      'world.homeItemStates': Map<String, bool>.from(_homeItemStates),
      'world.placedHomeItemSpots': Map<String, String>.from(
        _placedHomeItemSpots,
      ),
      'world.purchasedConsumables': Map<String, int>.from(
        _purchasedConsumables,
      ),
      'world.paidExpenses': [..._paidExpenses],
      'world.stopsCompletedInTownDay': _stopsCompletedInTownDay,
      'world.needsClearedToday': _needsClearedToday,
      'world.newWordsMetToday': _newWordsMetToday,
      'world.newWordsMetYesterday': _newWordsMetYesterday,
      'world.bingeSurplus': _bingeSurplus,
      'world.quietMode': _quietMode,
      'world.dailyState': _dailyState.toJson(),
    };

    return TownSave(
      schemaVersion: TownSave.currentSchemaVersion,
      townDay: _townDay,
      timeBlock: _timeBlock,
      currentBuildingId: _currentBuildingId,
      currentRoomId: _currentRoomId,
      money: _money,
      slumpLevel: _slumpLevel,
      ownedHomeItems: _ownedHomeItems,
      activePlans: _activePlans,
      appearance: _appearance,
      dialogueCooldowns: _dialogueCooldowns,
      worldFlags: worldFlags,
      normalDailyNeedTarget: _normalDailyNeedTarget,
      lastRealDayUtc: _lastRealDayUtc,
    );
  }

  @override
  void loadSave(TownSave save) => _loadSaveInternal(save, emit: true);

  void _loadSaveInternal(TownSave save, {required bool emit}) {
    if (save.schemaVersion != TownSave.currentSchemaVersion) {
      throw FormatException(
        'Unsupported TownSave schemaVersion: ${save.schemaVersion}',
      );
    }
    parseUtcDayKey(save.lastRealDayUtc);

    _townDay = save.townDay < 1 ? 1 : save.townDay;
    _timeBlock = save.timeBlock;
    if (_pack.layout.buildings.isNotEmpty &&
        _pack.layout.buildingById(save.currentBuildingId) == null) {
      _currentBuildingId = homeBuildingId;
    } else {
      _currentBuildingId = save.currentBuildingId;
    }
    final candidateRoomId =
        save.currentRoomId ??
        _pack.layout.buildingById(_currentBuildingId)?.entryRoomId;
    if (_pack.rooms.isNotEmpty &&
        (candidateRoomId == null ||
            _pack.rooms[candidateRoomId] == null ||
            _pack.rooms[candidateRoomId]!.buildingId != _currentBuildingId)) {
      _currentRoomId = _pack.layout
          .buildingById(_currentBuildingId)
          ?.entryRoomId;
    } else {
      _currentRoomId = candidateRoomId;
    }
    _money = save.money < 0 ? 0 : save.money;
    _slumpLevel = save.slumpLevel.clamp(0, kMaxSlumpLevel);
    _ownedHomeItems = [...save.ownedHomeItems];
    _activePlans = [...save.activePlans];
    _appearance = save.appearance;
    _dialogueCooldowns = Map<String, int>.from(save.dialogueCooldowns);
    _normalDailyNeedTarget = save.normalDailyNeedTarget > 0
        ? save.normalDailyNeedTarget
        : kDefaultNormalDailyNeedTarget;
    _lastRealDayUtc = save.lastRealDayUtc;
    _activePrompt = null;

    final flags = save.worldFlags;
    _externalWorldFlags = {
      for (final e in flags.entries)
        if (!e.key.startsWith('world.')) e.key: e.value,
    };

    final homeStates = <String, bool>{};
    final rawHomeStates = flags['world.homeItemStates'];
    if (rawHomeStates is Map) {
      for (final e in rawHomeStates.entries) {
        if (e.key is String && e.value is bool) {
          homeStates[e.key as String] = e.value as bool;
        }
      }
    }
    for (final itemId in _ownedHomeItems) {
      homeStates.putIfAbsent(itemId, () => false);
    }
    _homeItemStates = homeStates;

    final spots = <String, String>{};
    final rawSpots = flags['world.placedHomeItemSpots'];
    if (rawSpots is Map) {
      for (final e in rawSpots.entries) {
        if (e.key is String && e.value is String) {
          spots[e.key as String] = e.value as String;
        }
      }
    }
    _placedHomeItemSpots = spots;

    final consumables = <String, int>{};
    final rawConsumables = flags['world.purchasedConsumables'];
    if (rawConsumables is Map) {
      for (final e in rawConsumables.entries) {
        if (e.key is String && e.value is num) {
          consumables[e.key as String] = (e.value as num).toInt();
        }
      }
    }
    _purchasedConsumables = consumables;

    final rawPaid = flags['world.paidExpenses'];
    _paidExpenses = rawPaid is List
        ? [
            for (final v in rawPaid)
              if (v is String) v,
          ]
        : [];

    _stopsCompletedInTownDay = _readIntFlag(
      flags['world.stopsCompletedInTownDay'],
    );
    _needsClearedToday = _readIntFlag(flags['world.needsClearedToday']);
    _newWordsMetToday = _readIntFlag(flags['world.newWordsMetToday']);
    _newWordsMetYesterday = _readIntFlag(flags['world.newWordsMetYesterday']);
    _bingeSurplus = _readIntFlag(flags['world.bingeSurplus']);
    _quietMode = flags['world.quietMode'] == true;

    final rawDaily = flags['world.dailyState'];
    if (rawDaily is Map) {
      _dailyState = TownDailyState.fromJson(
        Map<String, dynamic>.from(rawDaily),
      );
    } else {
      _refreshDailyWorld();
    }

    _syncClockInternal(emit: emit, forceEmit: emit);
  }

  /// Closes the [changes] stream controller.
  Future<void> dispose() async {
    if (!_changes.isClosed) {
      await _changes.close();
    }
  }

  int _readIntFlag(Object? value, [int fallback = 0]) =>
      value is num ? value.toInt() : fallback;

  TownTimeBlock _nextTimeBlock(TownTimeBlock block) => switch (block) {
    TownTimeBlock.morning => TownTimeBlock.midday,
    TownTimeBlock.midday => TownTimeBlock.afternoon,
    TownTimeBlock.afternoon => TownTimeBlock.evening,
    TownTimeBlock.evening => TownTimeBlock.night,
    TownTimeBlock.night => TownTimeBlock.night,
  };

  Set<String> _computeUnlockedBuildingIds(
    CefrLevel level,
    Set<String> unlockedSituations,
  ) {
    final unlocked = <String>{homeBuildingId};
    for (final building in _pack.layout.buildings) {
      if (unlocks.isBuildingUnlocked(
        building: building,
        homeBuildingId: homeBuildingId,
        pack: _pack,
        progress: _progress,
        learnerLevel: level,
        unlockedSituations: unlockedSituations,
        config: _economyConfig,
      )) {
        unlocked.add(building.id);
      }
    }
    return unlocked;
  }

  void _refreshDailyWorld() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    _dailyState = refreshDailyState(
      pack: _pack,
      rng: _rng,
      config: _economyConfig,
      unlockedBuildingIds: unlockedBuildings,
    );
  }

  TownSnapshot _buildSnapshot() {
    final level = unlocks.resolveLearnerLevel(
      _progress,
      minimumLevel: _initialLearnerLevel,
    );
    final situations = unlocks.computeUnlockedSituations(
      pack: _pack,
      progress: _progress,
      learnerLevel: level,
      unlockThreshold: _economyConfig.situationUnlockThreshold,
    );
    final unlockedBuildings = _computeUnlockedBuildingIds(level, situations);
    final needs = evaluateNeeds(
      pack: _pack,
      progress: _progress,
      atMs: _clock.nowMs(),
      unlockedBuildingIds: unlockedBuildings,
      receptiveFirstMinPasses: _economyConfig.receptiveFirstMinPasses,
    );

    return TownSnapshot(
      currentBuildingId: _currentBuildingId,
      currentRoomId: _currentRoomId,
      timeBlock: _timeBlock,
      townDay: _townDay,
      learnerLevel: level,
      areaNeeds: needs.areaNeeds,
      buildingNeeds: needs.buildingNeeds,
      slumpTier: slumpTierForLevel(_slumpLevel),
      activePrompt: _activePrompt,
      homeItemStates: _homeItemStates,
      ownedHomeItems: _ownedHomeItems,
      activePlans: _activePlans,
      money: _money,
      appearance: _appearance,
      unlockedBuildingIds: unlockedBuildings,
      quietMode: _quietMode,
    );
  }

  void _refreshSnapshotAndEmit({bool forceEmit = false}) {
    final next = _buildSnapshot();
    final changed = next != _state;
    _state = next;
    if ((changed || forceEmit) && !_changes.isClosed) {
      _changes.add(next);
    }
  }

  List<String> _shortestStreetPath(String fromNodeId, String toNodeId) {
    if (fromNodeId == toNodeId) return const [];

    final sortedStreets = [..._pack.layout.streets]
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
}
