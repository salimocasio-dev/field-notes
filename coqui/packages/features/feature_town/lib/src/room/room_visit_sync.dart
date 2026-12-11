import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_scripts.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_bundle_loader.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_frame_renderer.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_replay_persistence.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_teacher_guidance.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';

/// Keeps the visit up to date with the engine, the progress store and the
/// save: what the learner may use, which room is on screen, and its script.
final class RoomVisitSync {
  RoomVisitSync(
    this.host,
    this.session, {
    required this.actors,
    required this.camera,
    required this.npc,
    required this.speech,
    required this.voice,
    required this.wordMeaning,
    required this.idleNudge,
    required this.guidance,
    required this.bridge,
    required this.homeActions,
    required this.companion,
    required this.titles,
    required this.renderer,
    required this.loader,
    required this.softOutlines,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomActorsController actors;
  final RoomCameraController camera;
  final RoomNpcRoutine npc;
  final RoomSpeechTurn speech;
  final RoomVoiceLines voice;
  final RoomWordMeaning wordMeaning;
  final RoomIdleNudge idleNudge;
  final RoomTeacherGuidance guidance;
  final RoomScriptBridge bridge;
  final RoomHomeActions homeActions;
  final RoomCompanionSync companion;
  final RoomTitleCaption titles;
  final RoomFrameRenderer renderer;
  final RoomBundleLoader loader;
  final RoomSoftOutlineTracker softOutlines;

  StreamSubscription<TownSnapshot>? _snapshotSub;
  StreamSubscription<void>? _progressSub;

  /// The engine's state, if there is an engine.
  TownSnapshot? snapshot;

  /// A1 stages the learner has unlocked.
  Set<String> unlockedStages = const <String>{};

  /// Touch areas the learner may not use yet.
  Set<String> lockedTouchAreaIds = const <String>{};

  String? _handledArrivalPlanId;

  void cancelSubscriptions() {
    _snapshotSub?.cancel();
    _progressSub?.cancel();
  }

  void refreshCachedSave() {
    session.cachedSave = TownSaveStore.read(
      host.services.storage(TownSaveStore.storageSpace),
    );
  }

  void bindProgress(ProgressStore progress) {
    _progressSub = progress.changes.listen((_) {
      if (!host.mounted) return;
      host.update(() {
        refreshA1UnlockCache();
        host.render();
      });
    });
  }

  /// Listens to another progress store in place of the old one.
  void rebindProgress(ProgressStore progress) {
    _progressSub?.cancel();
    bindProgress(progress);
  }

  void refreshA1UnlockCache() {
    final snapshot = this.snapshot;
    final pack = host.services.townPack;
    if (snapshot == null || pack == null) {
      unlockedStages = const <String>{};
      lockedTouchAreaIds = const <String>{};
      return;
    }
    unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? TownA1Layer.computeUnlockedA1Stages(
            pack: pack,
            progress: host.services.progress,
          )
        : const <String>{};
    // Open-room props are never locked inside an open room (Fix 3).
    lockedTouchAreaIds = const <String>{};
  }

  void bindEngine(TownEngine? engine) {
    if (engine == null) {
      snapshot = null;
      return;
    }
    final persistedQuiet = TownSaveStore.readQuietMode(
      host.services.storage(TownSaveStore.storageSpace),
    );
    if (persistedQuiet != null) {
      session.quietMode = persistedQuiet;
      if (engine.state.quietMode != persistedQuiet) {
        engine.dispatch(SetQuietMode(persistedQuiet));
      }
    } else {
      session.quietMode = engine.state.quietMode;
    }
    snapshot = engine.state;
    _snapshotSub = engine.changes.listen(_handleSnapshot);
  }

  /// Listens to another engine in place of the old one.
  void rebindEngine(TownEngine? engine) {
    _snapshotSub?.cancel();
    bindEngine(engine);
  }

  /// Runs the encounter of a plan the screen was opened with, once per plan.
  void applyArrivalPlan(TownPlan? plan, void Function()? onHandled) {
    if (plan != null && plan.id != _handledArrivalPlanId) {
      _handledArrivalPlanId = plan.id;
      homeActions.applyPlanArrivalEncounter(plan, canSetState: false);
      onHandled?.call();
    }
  }

  void _handleSnapshot(TownSnapshot next) {
    if (!host.mounted) return;
    final prev = snapshot;
    snapshot = next;
    final prompts = host.prompts;

    if (prev == null || prev.quietMode != next.quietMode) {
      session.quietMode = next.quietMode;
      if (session.quietMode) {
        speech.cancel();
        session.micState = NocheMicState.ready;
      }
    }

    final roomChanged =
        prev == null ||
        prev.currentBuildingId != next.currentBuildingId ||
        prev.currentRoomId != next.currentRoomId;
    if (prev == null || prev.learnerLevel != next.learnerLevel) {
      refreshCachedSave();
    }
    if (roomChanged) {
      voice.cancelRoomAudio();
      actors.walkTarget = null;
      actors.clearDoorwayState();
      session.manualPanX = 0.0;
      session.hasManualPan = false;
      actors.playerDirection = CreatorDirection.front;
      actors.playerPose = CreatorPose.idle;
      actors.playerWorldYaw = 0.0;
      npc.target = null;
      npc.direction = CreatorDirection.front;
      npc.worldYaw = null;
      camera.resetFocus();
      session.companionWarmTicks = 0;
      session.companionWarmActive = false;
      session.companionPokeText = null;
      prompts.guidanceBeat = null;
      prompts.lastAutoGreetedRoomKey = null;
      session.lockedInteractionHint = null;
      session.shopFeedbackText = null;
      session.itemsDrawerOpen = false;
      session.lastDialogueSpeakerId = null;
      session.lastSpokenClipId = null;
      wordMeaning.clearSelectedWordMeaning();
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
      prompts.clearLocalPrompt();
      session.freeTapLabel = null;
      session.speechFeedbackText = null;
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.previewedQuietOptionId = null;
      session.sparkleTicks = 0;
      prompts.beckoningActive = false;
      prompts.comeCueIntroduced = false;
      prompts.metPropsSinceLastAsk = 0;
      prompts.guidedFaceItemId = null;
      session.idleEscalationStage = 0;
      session.hasEverTapped = false;
      session.companionIdleWaveActive = false;
      session.tapRingPicPos = null;
      session.tapRingIsInteractive = false;
      session.tapRingTicks = 0;
      session.tapBounceTargetId = null;
      session.tapBounceTicks = 0;
      session.tappedTargetHighlightId = null;
      session.tapAckPlayedOnDown = false;
      session.floorPlanOpen = false;
      session.activePlayerSeatId = null;
      session.houseProps.settleRoomVisitTransientStates();
      final pack = host.services.townPack;
      if (pack != null) {
        final held = RoomHeldItemBridge.heldViewFromSave(
          session.cachedSave,
          pack,
        );
        session.houseProps.syncFromHeld(itemId: held?.itemId, propId: held?.id);
      }
      if (!HouseFloorPlan.isHouseRoom(next.currentRoomId ?? '')) {
        session.plannedRoomQueue.clear();
        session.lastPlannedQueueRoomId = null;
      }
      softOutlines.reset();
      idleNudge.cancel();
      if (session.activeArrivalPlan?.buildingId != next.currentBuildingId) {
        session.activeArrivalPlan = null;
        session.dialogueText = null;
      }
    }

    if (next.activePrompt != null) {
      prompts.guidanceBeat = null;
      prompts.comeCueIntroduced = false;
      prompts.clearLocalPrompt();
    }

    if (next.activePrompt == null && prompts.localPrompt == null) {
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.previewedQuietOptionId = null;
      if (session.micState != NocheMicState.right) {
        session.micState = NocheMicState.ready;
      }
    } else if (next.activePrompt != null) {
      if (next.activePrompt!.kind != TownPromptKind.listening) {
        session.heldCorrectionItemId = null;
      }
      if (next.activePrompt!.kind != TownPromptKind.wrongItemConfirm) {
        session.counterPlacedItemId = null;
      }
      if (prev?.activePrompt != next.activePrompt) {
        session.speechFeedbackText = null;
        wordMeaning.clearSelectedWordMeaning();
        session.lastTappedClosetProp = false;
        session.previewedQuietOptionId = null;
        session.companionWarmActive = false;
        session.companionPokeText = null;
        host.showCaption(
          scheduleFadeNow:
              next.activePrompt!.clipId == null ||
              next.activePrompt!.clipId!.isEmpty,
        );
        if (session.activeSpeechTurn != null) {
          speech.cancel();
        }
        if (next.activePrompt!.kind == TownPromptKind.speaking) {
          session.micState = NocheMicState.ready;
        }
      }
    }

    host.update(() {
      syncRoomAndRender(notifyPaint: true);
      if (roomChanged) {
        guidance.maybeTriggerA1RoomEntryGuidance(
          canSetState: false,
          roomChanged: true,
        );
        idleNudge.reset();
      }
    });
  }

  TownRoomLayout? resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack) {
    if (snapshot == null || pack == null) return null;
    return TownRoomVisualCache.resolveRoomLayout(
      pack,
      snapshot.currentBuildingId,
      roomId: snapshot.currentRoomId,
    );
  }

  bool isHomeBuilding(TownSnapshot snapshot, TownPack pack) =>
      TownRoomVisualCache.isHomeBuildingFor(pack, snapshot.currentBuildingId);

  String _resolveRoomTitle(
    TownRoomLayout layout,
    TownPack pack,
    TownSnapshot snapshot,
  ) {
    for (final anchor in layout.signAnchors) {
      final raw = pack.signs[anchor.textKey]?.trim();
      if (raw != null && raw.isNotEmpty) {
        final concise = raw.split(' — ').first.trim();
        if (concise.isNotEmpty) return concise;
      }
    }
    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    if (building != null) {
      final label = TownRoomTopBar.buildingLabel(
        building,
        pack,
      ).split(' — ').first.trim();
      if (label.isNotEmpty) return label;
    }
    return TownWording.roomFallbackLabel(layout.id);
  }

  /// Builds the room again (the world sprites have just arrived) and puts the player back where they were.
  void reloadBundleKeepingPlayer() {
    loader.loadedRoomKey = null;
    syncRoomAndRender(notifyPaint: true, keepScene: true);
  }

  void syncRoomAndRender({
    required bool notifyPaint,
    bool deferFrameCallback = false,
    bool keepScene = false,
  }) {
    final prevRoomId = loader.currentRoomId;
    final snapshot = this.snapshot;
    final pack = host.services.townPack;
    final layout = resolveRoomLayout(snapshot, pack);
    if (snapshot == null || pack == null || layout == null) {
      session.roomHost?.dispose();
      session.roomHost = null;
      session.lastPlannedQueueRoomId = null;
      loader.clear();
      actors.clearDoorwayState();
      voice.lastPreloadedAudioKey = null;
      unlockedStages = const <String>{};
      lockedTouchAreaIds = const <String>{};
      host.syncPlayTimeVisibility();
      return;
    }
    if (RoomReplayPersistence.redirectPendingReplayIfNeeded(
      host,
      snapshot,
      layout,
    )) {
      return;
    }
    final nextRoomId = layout.id;
    if (prevRoomId != null && nextRoomId != prevRoomId) {
      host.flushPlayTime();
      final leavingScript = session.activeScript;
      if (leavingScript != null &&
          leavingScript.doorMode == HouseDoorMode.unhelped &&
          leavingScript.expectedTargetRoomId != null &&
          !HouseFloorPlanGraph.isOnShortestPath(
            prevRoomId,
            nextRoomId,
            leavingScript.expectedTargetRoomId!,
          )) {
        session.roomHost?.wrongRoomEntered(nextRoomId);
      }
    }

    final nextScript = RoomScripts.forRoom(
      layout.id,
      pack,
      isA1KidMode: host.isA1KidMode,
      rng: host.services.rng,
    );
    if (nextScript != null && !session.speechUnavailableThisSession) {
      unawaited(speech.probeAvailability());
    }
    var enteredRoomPlay = false;
    if (nextScript == null) {
      session.roomHost?.dispose();
      session.roomHost = null;
    } else if (session.roomHost == null ||
        session.roomHost!.script.roomId != nextScript.roomId) {
      session.roomHost?.dispose();
      session.roomHost = bridge.createRoomHost(nextScript, pack);
      enteredRoomPlay = true;
    }
    softOutlines.syncWithScript(session.activeScript);

    final roomKey = '${snapshot.currentBuildingId}:${layout.id}';
    if (loader.loadedRoomKey != roomKey) {
      loader.load(
        roomKey: roomKey,
        layout: layout,
        pack: pack,
        snapshot: snapshot,
        keepScene: keepScene,
        enteredRoomPlay: enteredRoomPlay,
        showTitle: () => titles.showRoomTitle(
          _resolveRoomTitle(layout, pack, snapshot),
          persistent: HouseFloorPlan.isHouseRoom(layout.id),
        ),
      );
    } else {
      if (enteredRoomPlay) session.roomHost?.enter();
      companion.syncCompanionInRoom(preserveExisting: true);
    }

    if (nextRoomId != session.lastPlannedQueueRoomId) {
      session.lastPlannedQueueRoomId = nextRoomId;
      if (session.plannedRoomQueue.isNotEmpty) {
        if (session.plannedRoomQueue.first == layout.id) {
          session.plannedRoomQueue.removeAt(0);
        }
        if (session.plannedRoomQueue.isNotEmpty) {
          final nextTargetId = session.plannedRoomQueue.first;
          final doorId = HouseFloorPlan.nextDoorwayId(layout, nextTargetId);
          final hiddenDoors =
              session.activeScript?.hiddenDoorwayIds ?? const <String>{};
          final loadedBundle = host.currentVisualBundle;
          final matched = doorId != null && !hiddenDoors.contains(doorId)
              ? layout.doorways.where((d) => d.id == doorId).firstOrNull
              : null;
          if (matched != null && loadedBundle != null) {
            actors.walkAlongDoorway(matched, loadedBundle);
          } else {
            session.plannedRoomQueue.clear();
          }
        }
      }
    }

    final houseLoopActive =
        session.hasActiveScript ||
        HouseLoopSave.isLoopActiveInFlags(
          session.cachedSave?.worldFlags ?? const {},
        );
    final presentNpcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: host.isA1KidMode,
      lifeStage: host.resolvedLifeStage(),
      worldFlags: host.worldFlags,
      houseLoopActive: houseLoopActive,
    );
    final guestIds = companion.scriptGuestIds;
    final activeCompanion = host.activeCompanionNpc(pack);
    final preloadKey =
        '${snapshot.currentBuildingId}:${layout.id}:${snapshot.timeBlock.name}:${snapshot.learnerLevel.name}:${presentNpcs.map((n) => n.id).join(',')}:${guestIds.join(',')}';
    if (voice.lastPreloadedAudioKey != preloadKey) {
      voice.lastPreloadedAudioKey = preloadKey;
      voice.preloadRoomClips(
        pack: pack,
        layout: layout,
        snapshot: snapshot,
        presentNpcs: presentNpcs,
        activeCompanion: activeCompanion,
      );
    }

    refreshA1UnlockCache();
    renderer.render(
      notifyPaint: notifyPaint,
      deferFrameCallback: deferFrameCallback,
    );
    host.syncPlayTimeVisibility();
  }
}
