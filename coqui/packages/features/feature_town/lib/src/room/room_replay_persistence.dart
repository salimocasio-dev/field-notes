import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';

/// Snapshot of all five in-memory/persisted copies of house state, used to
/// roll back atomically if an awaited replay or bedtime write fails.
final class HouseFiveCopySnapshot {
  const HouseFiveCopySnapshot({
    required this.scriptSave,
    required this.houseJson,
    required this.cachedSave,
    required this.worldFlags,
    required this.encoded,
  });

  final Map<String, Object?> scriptSave;
  final Map<String, Object?> houseJson;
  final TownSave? cachedSave;
  final Map<String, Object?> worldFlags;
  final String encoded;
}

/// Awaited persistence, read-back verification, and 5-copy rollback for replay
/// quest-card taps and script-driven sleep-at-home transitions.
final class RoomReplayPersistence {
  RoomReplayPersistence({
    required this.host,
    required this.session,
    required this.voice,
    required this.actors,
    required this.speech,
    required this.softOutlines,
    required this.onSyncCompanion,
    required this.onActInRoom,
    required this.onSleepAtHome,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomVoiceLines voice;
  final RoomActorsController actors;
  final RoomSpeechTurn Function()? speech;
  final RoomSoftOutlineTracker Function()? softOutlines;
  final void Function(TownRoomVisualBundle bundle) onSyncCompanion;
  final void Function(bool Function(RoomScriptHost host) act) onActInRoom;
  final void Function()? Function()? onSleepAtHome;

  /// Returns the target room ID when `worldFlags` holds an active replay lap
  /// whose `pendingReplayRoomId` differs from [currentRoomId], or `null` if no
  /// redirect is needed.
  static String? pendingReplayRedirectRoomId(
    Map<String, Object?> worldFlags, {
    required String? currentRoomId,
  }) {
    final rawHouse = worldFlags[HouseLoopSave.worldFlagKey];
    if (rawHouse is! Map) return null;
    final houseSave = HouseLoopSave.fromJson(
      Map<String, Object?>.from(rawHouse),
    );
    final pendingRoomId = houseSave.scriptState['pendingReplayRoomId'];
    if (houseSave.scriptState['lapRunning'] == true &&
        pendingRoomId is String &&
        pendingRoomId.isNotEmpty &&
        pendingRoomId != currentRoomId) {
      return pendingRoomId;
    }
    final pendingMigrationRoom =
        houseSave.scriptState['pendingMigrationRoomId'];
    if (pendingMigrationRoom is String &&
        pendingMigrationRoom.isNotEmpty &&
        pendingMigrationRoom != currentRoomId) {
      return pendingMigrationRoom;
    }
    return null;
  }

  static bool redirectPendingReplayIfNeeded(
    RoomScreenHost host,
    TownSnapshot snapshot,
    TownRoomLayout layout,
  ) {
    final pendingRoomId = pendingReplayRedirectRoomId(
      host.worldFlags,
      currentRoomId: layout.id,
    );
    if (pendingRoomId == null) return false;
    host.services.townEngine?.dispatch(
      TravelTo(snapshot.currentBuildingId, roomId: pendingRoomId),
    );
    return true;
  }

  static TownSave copySaveWithFlags(
    TownSave baseSave,
    Map<String, Object?> nextFlags,
  ) => TownSave(
    schemaVersion: baseSave.schemaVersion,
    townDay: baseSave.townDay,
    timeBlock: baseSave.timeBlock,
    currentBuildingId: baseSave.currentBuildingId,
    currentRoomId: baseSave.currentRoomId,
    money: baseSave.money,
    slumpLevel: baseSave.slumpLevel,
    ownedHomeItems: baseSave.ownedHomeItems,
    activePlans: baseSave.activePlans,
    appearance: baseSave.appearance,
    dialogueCooldowns: baseSave.dialogueCooldowns,
    worldFlags: nextFlags,
    normalDailyNeedTarget: baseSave.normalDailyNeedTarget,
    lastRealDayUtc: baseSave.lastRealDayUtc,
  );

  Future<void> _pending = Future.value();
  int _revision = 0;
  bool _sleepInFlight = false;

  // Settings have their own key but share the room's single writer.
  void writeTips(KeyValueStore store, String value) {
    _pending = _pending.then((_) async {
      try {
        await store.write(TownSaveStore.tipsKey, value);
      } on Object {
        // The in-memory settings still apply when storage is unavailable.
      }
    });
  }

  // All script writes share a queue, including rollback. A late normal
  // write must never overwrite a verified sleep/replay checkpoint.
  Future<bool> writeFlags(
    Map<String, Object?> flags, {
    bool Function(HouseLoopSave readBack)? verify,
    bool critical = false,
  }) {
    final revision = ++_revision;
    final snapshot = HouseLoopSave.cloneJsonMap(flags);
    final base = session.cachedSave ?? host.services.townEngine?.exportSave();
    if (base != null) session.cachedSave = copySaveWithFlags(base, snapshot);
    final result = _pending.then((_) async {
      try {
        final store = host.services.storage(TownSaveStore.storageSpace);
        final saved = await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: snapshot,
          engine: host.services.townEngine,
          clock: host.services.clock,
        );
        if (critical) {
          final actual = TownSaveStore.read(store);
          final raw = actual?.worldFlags[HouseLoopSave.worldFlagKey];
          if (raw is! Map ||
              actual?.townDay != saved.townDay ||
              jsonEncode(raw) !=
                  jsonEncode(snapshot[HouseLoopSave.worldFlagKey])) {
            return false;
          }
          if (verify != null &&
              !verify(HouseLoopSave.fromJson(Map<String, Object?>.from(raw)))) {
            return false;
          }
        }
        if (host.mounted && revision == _revision) session.cachedSave = saved;
        return true;
      } on Object {
        return false;
      }
    });
    _pending = result.then<void>((_) {});
    return result;
  }

  Future<bool> persistHouseSaveNow({
    bool Function(HouseLoopSave readBack)? verify,
  }) async {
    final roomHost = session.roomHost;
    if (roomHost == null) return false;
    final ok = await writeFlags(
      roomHost.currentWorldFlags,
      verify: verify,
      critical: true,
    );
    if (ok && identical(roomHost, session.roomHost)) roomHost.markPersisted();
    return ok;
  }

  HouseFiveCopySnapshot snapshotFiveCopies(RoomScriptHost roomHost) =>
      HouseFiveCopySnapshot(
        scriptSave: HouseLoopSave.cloneJsonMap(roomHost.script.save()),
        houseJson: roomHost.houseSave.toJson(),
        cachedSave: session.cachedSave,
        worldFlags: HouseLoopSave.cloneJsonMap(roomHost.currentWorldFlags),
        encoded: roomHost.lastPersistedEncoding,
      );

  Future<void> restoreFiveCopies(
    RoomScriptHost roomHost,
    HouseFiveCopySnapshot snap,
  ) async {
    roomHost.script.restore(snap.scriptSave);
    roomHost.houseSave.restoreFromJson(snap.houseJson);
    session.cachedSave = snap.cachedSave;
    roomHost.restorePersisted(snap.worldFlags, snap.encoded);
    await writeFlags(snap.worldFlags);
    softOutlines?.call().syncWithScript(session.activeScript);
    if (host.mounted) host.update(() {});
  }

  /// Handles tapping a quest card (such as an `iconOnly` replay card),
  /// awaiting storage read-back before transitioning or rolling back on failure.
  Future<bool> handleTapQuestCard(String questId) async {
    if (session.replayStarting) return false;
    final roomHost = session.roomHost;
    final bundle = host.currentVisualBundle;
    if (roomHost == null || bundle == null) return false;
    final snap = snapshotFiveCopies(roomHost);
    var changed = false;
    onActInRoom((h) {
      changed = h.tapQuestCard(questId);
      return changed;
    });
    if (!changed) return false;
    session.replayStarting = true;
    try {
      final clearedHeld = roomHost.script.heldItem == null;
      if (clearedHeld) {
        roomHost.houseSave.clearHeld();
        roomHost.syncHouseSaveToWorldFlags();
      }
      speech?.call().cancel();
      session.micState = NocheMicState.ready;
      session.speechFeedbackText = null;
      voice.cancelRoomAudio();
      host.prompts.guidanceBeat = null;
      host.prompts.clearLocalPrompt();
      actors.walkTarget = null;
      actors.clearDoorwayState();
      session.itemsDrawerOpen = false;
      session.floorPlanOpen = false;
      session.plannedRoomQueue.clear();

      final expectedLap = roomHost.houseSave.scriptState['lap'];
      final expectedLapRunning = roomHost.houseSave.scriptState['lapRunning'];
      final expectedQuest = roomHost.houseSave.questNumber;
      final expectedStep = roomHost.houseSave.scriptState['step'];
      final ok = await persistHouseSaveNow(
        verify: (readBack) =>
            readBack.scriptState['lap'] == expectedLap &&
            readBack.scriptState['lapRunning'] == expectedLapRunning &&
            readBack.questNumber == expectedQuest &&
            readBack.scriptState['step'] == expectedStep &&
            (!clearedHeld || readBack.heldItemId == null),
      );
      if (!ok) {
        await restoreFiveCopies(roomHost, snap);
        return false;
      }
      final pendingRoomId =
          roomHost.houseSave.scriptState['pendingReplayRoomId'];
      final currentRoomId = host.snapshot?.currentRoomId;
      final buildingId = host.snapshot?.currentBuildingId;
      if (pendingRoomId is String &&
          pendingRoomId.isNotEmpty &&
          currentRoomId != pendingRoomId &&
          buildingId != null &&
          buildingId.isNotEmpty) {
        session.didTriggerRoomTransition = true;
        host.services.townEngine?.dispatch(
          TravelTo(buildingId, roomId: pendingRoomId),
        );
      } else {
        roomHost.enter();
        final activeBundle = host.currentVisualBundle;
        if (activeBundle != null) onSyncCompanion(activeBundle);
        if (host.mounted) host.update(() => host.render());
      }
      return true;
    } finally {
      session.replayStarting = false;
    }
  }

  /// Handles `RoomCtx.sleepAtHome`: persists before sleeping, rolls back all
  /// 5 copies (from [preRun] when triggered inside `RoomScriptHost._run`) on
  /// failure, or triggers sleep + `onSleepLanded` on success.
  Future<void> handleScriptSleepAtHome([
    RoomScriptPreRunSnapshot? preRun,
  ]) async {
    final roomHost = session.roomHost;
    if (roomHost == null) return;
    if (_sleepInFlight) return;
    _sleepInFlight = true;
    try {
      final before = preRun == null
          ? snapshotFiveCopies(roomHost)
          : HouseFiveCopySnapshot(
              scriptSave: preRun.scriptSave,
              houseJson: preRun.houseSaveJson,
              cachedSave: session.cachedSave,
              worldFlags: preRun.worldFlags,
              encoded: preRun.lastPersistedEncoding,
            );
      final expectedPendingDay =
          roomHost.houseSave.scriptState['pendingSleepFromDay'];
      final ok = await persistHouseSaveNow(
        verify: expectedPendingDay == null
            ? null
            : (readBack) =>
                  readBack.scriptState['pendingSleepFromDay'] ==
                  expectedPendingDay,
      );
      if (!ok) {
        if (host.mounted && identical(session.roomHost, roomHost)) {
          // A script can have asked for sleep during the tap itself or
          // at the end of a later goodnight line. In the latter case the
          // pre-run snapshot is already in bed, so restore a usable retry.
          if (before.scriptSave['pendingSleepFromDay'] == null) {
            await restoreFiveCopies(roomHost, before);
          } else {
            onActInRoom((h) {
              h.sleepWriteFailed();
              return false;
            });
          }
        }
        return;
      }
      if (!host.mounted || !identical(session.roomHost, roomHost)) return;
      if (expectedPendingDay is int &&
          roomHost.world.townDay <= expectedPendingDay) {
        onSleepAtHome?.call()?.call();
      }
      onActInRoom((h) => h.sleepLanded());
    } finally {
      _sleepInFlight = false;
    }
  }
}
