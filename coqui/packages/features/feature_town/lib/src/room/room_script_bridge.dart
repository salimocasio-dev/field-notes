import 'dart:async';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/first_quest_tips.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_replay_persistence.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';

/// Between the screen and the room's script: makes its host, runs taps on it,
/// saves its flags, follows its companion and goes through doorways.
final class RoomScriptBridge {
  RoomScriptBridge(
    this.host,
    this.session, {
    required this.voice,
    required this.wordMeaning,
    required this.idleNudge,
    required this.npc,
    required this.actors,
    this.titles,
    this.softOutlines,
    this.speech,
    this.onSleepAtHome,
  });

  /// The room's caption, when it needs to know a call changed the room.
  final RoomTitleCaption Function()? titles;
  final RoomSoftOutlineTracker Function()? softOutlines;
  final RoomSpeechTurn Function()? speech;
  final VoidCallback Function()? onSleepAtHome;

  final RoomScreenHost host;
  final RoomSession session;
  final RoomVoiceLines voice;
  final RoomWordMeaning wordMeaning;
  final RoomIdleNudge idleNudge;
  final RoomNpcRoutine npc;
  final RoomActorsController actors;

  Timer? _questToastTimer;

  late final RoomReplayPersistence _replayPersistence = RoomReplayPersistence(
    host: host,
    session: session,
    voice: voice,
    actors: actors,
    speech: speech,
    softOutlines: softOutlines,
    onSyncCompanion: syncCompanionToRoomPlay,
    onActInRoom: (act) => actInRoom(act),
    onSleepAtHome: onSleepAtHome,
  );

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  /// The scripted room's companion as the script shows them.
  NpcStageView? get companionView {
    final script = session.activeScript;
    return script?.npcs[script.companionId];
  }

  /// Stops the finished quest's sentence from being taken down later.
  void cancelQuestToast() => _questToastTimer?.cancel();

  /// The touch area of the room script's door target for [doorwayId], if the
  /// script has one.
  String? doorTargetTouchId(String doorwayId) {
    for (final e
        in session.activeScript?.targets.entries ??
            const Iterable<MapEntry<String, RoomTarget>>.empty()) {
      if (e.value.kind == RoomTargetKind.door && e.value.id == doorwayId) {
        return e.key;
      }
    }
    return null;
  }

  RoomScriptHost createRoomHost(RoomScript script, TownPack pack) {
    final room = _makeHost(script, pack);
    if (script.dialogueRoomId != null) {
      final tips = session.tips ??= FirstQuestTips(
        host.services.storage(TownSaveStore.storageSpace),
        _replayPersistence.writeTips,
      );
      tips.attach(room);
    }
    return room;
  }

  RoomScriptHost _makeHost(RoomScript script, TownPack pack) => RoomScriptHost(
    script: script,
    pack: pack,
    lineDeck: _prompts.lineDeck,
    worldFlags: host.worldFlags,
    learnerSex:
        host.snapshot?.appearance.sex ??
        session.cachedSave?.appearance.sex ??
        CharacterSex.male,
    onLines: (lines) {
      if (session.capturing) speech?.call().cancel();
      voice.sayRoomLines(
        lines,
        onInterrupted: (keys) {
          if (!identical(session.activeScript, script)) return;
          actInRoom((h) {
            h.script.onBeatsInterrupted(keys);
            return false;
          });
        },
      );
    },
    onPersist: persistWorldFlags,
    progress: host.services.progress,
    clock: host.services.clock,
    onQuestDone: _showQuestDone,
    onEnterDoor: (id) {
      final bundle = _bundle;
      if (bundle == null) return;
      final door = RoomTapRouter.doorwayById(bundle, id);
      if (door != null) enterDoorway(door);
    },
    townDayOf: () =>
        host.snapshot?.townDay ??
        session.cachedSave?.townDay ??
        host.services.townEngine?.exportSave().townDay ??
        TownSaveStore.read(host.services.storage(TownSaveStore.storageSpace))
            ?.townDay ??
        0,
    onSleepAtHome: (preRun) => unawaited(handleScriptSleepAtHome(preRun)),
    quietModeOf: () => session.quietMode,
    speechAvailableOf: () =>
        !session.speechUnavailableThisSession && session.speechProbedAvailable,
    onNeutralTone: () =>
        host.services.clips.tone(392.0, dur: 0.08, wave: 'sine', vol: 0.03),
    onRightTone: () => host.services.clips
      ..tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04)
      ..tone(659.25, at: 0.08, dur: 0.1, wave: 'sine', vol: 0.04),
  );

  /// Updates `session.cachedSave` synchronously and persists [nextFlags]
  /// into `TownSaveStore`.
  void persistWorldFlags(Map<String, Object?> nextFlags) {
    unawaited(_replayPersistence.writeFlags(nextFlags));
  }

  Future<bool> persistHouseSaveNow({
    bool Function(HouseLoopSave readBack)? verify,
  }) => _replayPersistence.persistHouseSaveNow(verify: verify);

  Future<bool> handleTapQuestCard(String questId) =>
      _replayPersistence.handleTapQuestCard(questId);

  Future<void> handleScriptSleepAtHome([RoomScriptPreRunSnapshot? preRun]) =>
      _replayPersistence.handleScriptSleepAtHome(preRun);

  /// A finished quest: two rising notes, and the goal ring flashes for it for
  /// a moment. The screen redraws after the script call that reported it.
  void _showQuestDone(QuestCard card) {
    host.services.clips
      ..tone(523.25, dur: 0.09, wave: 'sine', vol: 0.04)
      ..tone(659.25, at: 0.1, dur: 0.12, wave: 'sine', vol: 0.04);
    session.questJustDone = card;
    _questToastTimer?.cancel();
    _questToastTimer = Timer(TownMotion.questToastDisplay, () {
      if (!host.mounted) return;
      host.update(() => session.questJustDone = null);
    });
  }

  void syncCompanionToRoomPlay(
    TownRoomVisualBundle bundle, {
    bool snap = false,
    bool initialEntry = false,
  }) {
    if (!session.hasActiveScript) return;
    final roomHost = session.roomHost;
    if (roomHost == null) return;
    final script = roomHost.script;
    final guidedDoorId = script.guidedDoorwayId;
    final hasMamaSpot =
        bundle.layout.spots.containsKey('mama_spot') ||
        (bundle.scene3d?.roomSafeSpots.containsKey('mama_spot') ?? false);
    final guideSpotId =
        (guidedDoorId != null &&
            (companionView?.spotId == null ||
                script.doorMode == HouseDoorMode.guided) &&
            HouseFloorPlanGraph.isHouseRoom(bundle.layout.id))
        ? (HouseDoorGuide.mamaStandSpotIdForDoorway(
                roomId: bundle.layout.id,
                doorwayId: guidedDoorId,
              ) ??
              (hasMamaSpot ? 'mama_spot' : null))
        : null;
    final seatId = guideSpotId != null ? null : companionView?.seatId;
    final targetSpotId =
        guideSpotId ??
        companionView?.spotId ??
        (seatId != null
            ? (bundle.scene3d?.seatById(seatId)?.standPoint != null
                  ? 'seat:$seatId'
                  : null)
            : null);
    var effectiveSnap = snap;
    if (initialEntry && !host.services.reduceMotion) {
      final entrySpotKey = '${roomHost.script.companionId}_spot';
      final entrySpot =
          bundle.scene3d?.roomSafeSpots[entrySpotKey] ??
          bundle.layout.spots[entrySpotKey];
      if (entrySpot != null &&
          targetSpotId != null &&
          targetSpotId != entrySpotKey) {
        npc.placeAt(bundle.runtime.clampToWalkable(entrySpot.x, entrySpot.y));
        npc.lastSpotId = entrySpotKey;
        effectiveSnap = false;
      }
    }
    final placed = npc.syncToSpot(
      bundle,
      targetSpotId,
      (spotId) {
        if (spotId.startsWith('seat:')) {
          return bundle.scene3d?.seatById(spotId.substring(5))?.standPoint;
        }
        return bundle.scene3d?.roomSafeSpots[spotId] ??
            bundle.layout.spots[spotId];
      },
      snap: effectiveSnap,
      reduceMotion: host.services.reduceMotion,
    );
    if (placed || (!snap && npc.position != null)) return;
    final pack = host.services.townPack;
    final companion = pack != null ? host.activeCompanionNpc(pack) : null;
    if (companion == null) return;
    final homeSpot = TownA1Layer.companionHomeSpot(
      bundle.layout,
      companion,
      actors.playerPos,
    );
    npc.placeAt(bundle.runtime.clampToWalkable(homeSpot.x, homeSpot.y));
  }

  Future<void> handleOpenQuestSheet() async {
    final roomHost = session.roomHost;
    final pack = host.services.townPack;
    if (roomHost == null || pack == null) return;
    idleNudge.reset();
    wordMeaning.clearSelectedWordMeaning();
    host.update(() => session.tips?.openedTasks());
    try {
      await host.showQuestSheet(roomHost, pack);
    } finally {
      if (host.mounted) host.update(() => session.tips?.sheetOpen = false);
    }
  }

  void onRoomBeatStart(RoomLine line) {
    if (session.micState == NocheMicState.right) {
      session.micState = NocheMicState.ready;
      session.sparkleTicks = 0;
    }
    final key = line.lineKey;
    if (key == null || !session.hasActiveScript || session.replayStarting) {
      return;
    }
    actInRoom((h) {
      h.beatStarted(key);
      return false;
    });
  }

  void onRoomBeatComplete(RoomLine line) {
    final key = line.lineKey;
    if (key == null || !session.hasActiveScript || session.replayStarting) {
      return;
    }
    actInRoom((h) {
      session.tips?.completed(key);
      h.beatCompleted(key, recordWrites: line.recordOnComplete);
      return false;
    });
  }

  /// Runs one tap on the room script and redraws what it changed. A sparkle
  /// (when [sparkle] asks for one) says something really happened: only when
  /// [act] answers true.
  void actInRoom(
    bool Function(RoomScriptHost host) act, {
    bool sparkle = false,
    String? sparkleAt,
    bool canSetState = true,
    VoidCallback? onUnchanged,
  }) {
    if (session.replayStarting) return;
    final roomHost = session.roomHost;
    final bundle = _bundle;
    if (roomHost == null || bundle == null) return;
    idleNudge.cancel();
    final caption = titles?.call();
    final serialBefore = caption?.lineSerial ?? 0;
    final changed = act(roomHost);
    if (changed && canSetState) caption?.noteStateChange(serialBefore);
    // A script door may have taken the kid out of this room.
    if (!identical(session.roomHost, roomHost)) return;
    softOutlines?.call().syncWithScript(session.activeScript);
    syncCompanionToRoomPlay(bundle);
    idleNudge.reset();
    void apply() {
      if (changed && sparkle) {
        if (sparkleAt != null) session.lastReactedTouchAreaId = sparkleAt;
        session.sparkleTicks = host.services.reduceMotion ? 0 : 10;
      } else if (!changed) {
        onUnchanged?.call();
      }
      host.refreshA1UnlockCache();
      host.render(notifyPaint: canSetState);
    }

    if (canSetState) {
      host.update(apply);
    } else {
      apply();
    }
  }

  /// Handles a ChoiceDock option tap from the room controls.
  void handlePickChoice(String id) =>
      actInRoom((h) => h.pickChoice(id), sparkle: true);

  /// The kid has arrived at a script target: a seat or a prop.
  void handleRoomPlayAct(RoomTapBound tap) => actInRoom(
    (h) => tap is RoomTapSeat
        ? h.tapChair(tap.target.id)
        : h.tapProp(tap.target.id),
    sparkle: true,
    sparkleAt: tap.touchAreaId,
    onUnchanged: () => RoomTouchFeedback.applyFreeTapPropFeedback(
      host: host,
      session: session,
      touchAreaId: tap.touchAreaId,
      itemId: tap.target.id,
      item: host.services.townPack?.items[tap.target.id],
      bundle: _bundle,
    ),
  );

  void enterDoorway(TownRoomDoorway doorway) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    switch (doorway.targetKind) {
      case TownDoorwayTargetKind.townMap:
        host.services.clips.tone(440.0, dur: 0.06, wave: 'sine', vol: 0.03);
        host.onOpenMap?.call();
      case TownDoorwayTargetKind.room:
        if (doorway.targetRoomId != null && doorway.targetRoomId!.isNotEmpty) {
          session.didTriggerRoomTransition = true;
          host.services.clips.tone(523.25, dur: 0.07, wave: 'sine', vol: 0.03);
          host.services.townEngine?.dispatch(
            TravelTo(snapshot.currentBuildingId, roomId: doorway.targetRoomId),
          );
        }
    }
  }
}
