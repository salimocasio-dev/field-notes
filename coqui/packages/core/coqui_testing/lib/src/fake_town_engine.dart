import 'dart:async';
import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/src/fake_town_pack.dart';

/// In-memory [TownEngine] fake for UI and feature tests.
///
/// What it does: holds a current [TownSnapshot], records every dispatched
/// [TownCommand] in [commands], advances through optional [scriptedSnapshots]
/// and [scriptedEvents] (or delegates to [onDispatch]), emits state updates on
/// the broadcast [changes] stream via [emitSnapshot], and supports [loadSave] /
/// [exportSave] round-trips.
///
/// What it does not do: no real Town simulation rules, need decay, SRS
/// scheduling, dialogue selection, or persistence on disk.
class FakeTownEngine implements TownEngine {
  FakeTownEngine({
    TownSnapshot? initialState,
    Iterable<TownSnapshot> scriptedSnapshots = const [],
    Iterable<TownEvent> scriptedEvents = const [],
    this.onDispatch,
    TownSave? initialSave,
    this.defaultLastRealDayUtc = '2026-11-19',
  }) : scriptedSnapshots = Queue<TownSnapshot>.of(scriptedSnapshots),
       scriptedEvents = Queue<TownEvent>.of(scriptedEvents),
       _lastSave = initialSave,
       _state =
           initialState ??
           (initialSave != null
               ? _snapshotFromSave(
                   defaultSnapshot(appearance: initialSave.appearance),
                   initialSave,
                 )
               : defaultSnapshot());

  /// Default starting snapshot (`home` / `home_room`, day 1 morning, 20 money).
  static TownSnapshot defaultSnapshot({CharacterAppearance? appearance}) =>
      TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 20,
        appearance: appearance ?? FakeTownPack.defaultPlayerAppearance,
        unlockedBuildingIds: const {'home', 'colmado'},
      );

  final StreamController<TownSnapshot> _changes =
      StreamController<TownSnapshot>.broadcast();

  TownSnapshot _state;
  TownSave? _lastSave;

  /// Every [TownCommand] passed to [dispatch], in order.
  final List<TownCommand> commands = [];

  /// Every [TownSave] passed to [loadSave], in order.
  final List<TownSave> loadedSaves = [];

  /// How many times [exportSave] has been called.
  int exportCount = 0;

  /// Optional queue of snapshots consumed one per [dispatch] call.
  final Queue<TownSnapshot> scriptedSnapshots;

  /// Optional queue of events returned one per [dispatch] call when
  /// [onDispatch] is null.
  final Queue<TownEvent> scriptedEvents;

  /// Optional handler invoked by [dispatch] after recording the command and
  /// advancing any queued scripted snapshot.
  TownEvent Function(TownCommand cmd, FakeTownEngine engine)? onDispatch;

  /// Fallback `lastRealDayUtc` used by [exportSave] when no save was seeded.
  final String defaultLastRealDayUtc;

  /// Appends [snapshot] to [scriptedSnapshots].
  void enqueueSnapshot(TownSnapshot snapshot) =>
      scriptedSnapshots.add(snapshot);

  /// Appends all [snapshots] to [scriptedSnapshots].
  void enqueueSnapshots(Iterable<TownSnapshot> snapshots) =>
      scriptedSnapshots.addAll(snapshots);

  /// Appends [event] to [scriptedEvents].
  void enqueueEvent(TownEvent event) => scriptedEvents.add(event);

  /// Appends all [events] to [scriptedEvents].
  void enqueueEvents(Iterable<TownEvent> events) =>
      scriptedEvents.addAll(events);

  /// Updates [state] to [next] and broadcasts it on [changes] if open.
  void emitSnapshot(TownSnapshot next) {
    _state = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  /// Closes the [changes] stream. Safe to call multiple times.
  void dispose() {
    if (!_changes.isClosed) _changes.close();
  }

  @override
  TownSnapshot get state => _state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  @override
  TownEvent dispatch(TownCommand cmd) {
    commands.add(cmd);
    if (scriptedSnapshots.isNotEmpty) {
      emitSnapshot(scriptedSnapshots.removeFirst());
    }
    if (onDispatch != null) {
      return onDispatch!(cmd, this);
    }
    if (scriptedEvents.isNotEmpty) {
      return scriptedEvents.removeFirst();
    }
    return const TownNoOpEvent(reason: 'fake');
  }

  @override
  TownSave exportSave() {
    exportCount++;
    final slumpLevel =
        _lastSave != null &&
            _slumpTierFor(_lastSave!.slumpLevel) == _state.slumpTier
        ? _lastSave!.slumpLevel
        : _slumpLevelFor(_state.slumpTier);
    return TownSave(
      schemaVersion: _lastSave?.schemaVersion ?? TownSave.currentSchemaVersion,
      townDay: _state.townDay,
      timeBlock: _state.timeBlock,
      currentBuildingId: _state.currentBuildingId,
      currentRoomId: _state.currentRoomId,
      money: _state.money,
      slumpLevel: slumpLevel,
      ownedHomeItems: _state.ownedHomeItems,
      activePlans: _state.activePlans,
      appearance: _state.appearance,
      dialogueCooldowns: _lastSave?.dialogueCooldowns ?? const {},
      worldFlags: _lastSave?.worldFlags ?? const {},
      normalDailyNeedTarget: _lastSave?.normalDailyNeedTarget ?? 3,
      lastRealDayUtc: _lastSave?.lastRealDayUtc ?? defaultLastRealDayUtc,
    );
  }

  @override
  void loadSave(TownSave save) {
    loadedSaves.add(save);
    _lastSave = save;
    emitSnapshot(_snapshotFromSave(_state, save));
  }

  static TownSnapshot _snapshotFromSave(TownSnapshot base, TownSave save) =>
      TownSnapshot(
        currentBuildingId: save.currentBuildingId,
        currentRoomId: save.currentRoomId,
        timeBlock: save.timeBlock,
        townDay: save.townDay,
        learnerLevel: base.learnerLevel,
        areaNeeds: base.areaNeeds,
        buildingNeeds: base.buildingNeeds,
        slumpTier: _slumpTierFor(save.slumpLevel),
        activePrompt: base.activePrompt,
        homeItemStates: base.homeItemStates,
        ownedHomeItems: save.ownedHomeItems,
        activePlans: save.activePlans,
        money: save.money,
        appearance: save.appearance,
        unlockedBuildingIds: base.unlockedBuildingIds,
        quietMode: base.quietMode,
      );

  static SlumpTier _slumpTierFor(int slumpLevel) {
    if (slumpLevel <= 0) return SlumpTier.none;
    if (slumpLevel == 1) return SlumpTier.mild;
    if (slumpLevel == 2) return SlumpTier.heavy;
    return SlumpTier.passedOut;
  }

  static int _slumpLevelFor(SlumpTier tier) => switch (tier) {
    SlumpTier.none => 0,
    SlumpTier.mild => 1,
    SlumpTier.heavy => 2,
    SlumpTier.passedOut => 3,
  };
}
