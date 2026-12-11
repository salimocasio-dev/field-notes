import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_mama_beats.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_teacher_guidance.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Taps on the room itself: a person, the floor or a pixel of the picture, and
/// what the companion does once the kid is sent somewhere.
final class RoomStageTapHandler {
  RoomStageTapHandler(
    this.host,
    this.session, {
    required this.bridge,
    required this.homeActions,
    required this.wordMeaning,
    required this.idleNudge,
    required this.mamaBeats,
    required this.npc,
    required this.actors,
    this.speech,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomScriptBridge bridge;
  final RoomHomeActions homeActions;
  final RoomWordMeaning wordMeaning;
  final RoomIdleNudge idleNudge;
  final RoomMamaBeats mamaBeats;
  final RoomNpcRoutine npc;
  final RoomActorsController actors;
  final RoomSpeechTurn Function()? speech;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void handleTapNpc(String npcId) => dispatchTapNpc(npcId, canSetState: true);

  static const Map<String, String> _familyNpcItemIds = {
    'papa': 'item_dad',
    'abuelo': 'item_grandparent',
    'abuela': 'item_grandparent',
    'hermana': 'item_sister',
    'hermano': 'item_brother',
  };

  void dispatchTapNpc(String npcId, {required bool canSetState}) {
    if (session.replayStarting) return;
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null) return;
    if (session.hasActiveScript) {
      final hadSpeechPrompt = session.activeScript?.speechPrompt != null;
      session.lastDialogueSpeakerId = npcId;
      bridge.actInRoom((h) => h.tapNpc(npcId), canSetState: canSetState);
      if (hadSpeechPrompt && session.activeScript?.speechPrompt == null) {
        speech?.call().cancel();
        session.micState = NocheMicState.ready;
      }
      return;
    }
    idleNudge.reset();

    wordMeaning.clearSelectedWordMeaning();
    session.lastTappedClosetProp = false;
    session.lastTappedBedTouchAreaId = null;
    session.freeTapLabel = null;
    session.lastDialogueSpeakerId = npcId;
    if (RoomHeldItemBridge.tryGiveHeldBananaToNpcWithoutScript(
      bridge: bridge,
      npcId: npcId,
      canSetState: canSetState,
    )) {
      return;
    }

    final companionId = host.activeCompanionId;
    if (companionId != null && npcId == companionId && pack != null) {
      npc.target = null;
      final companion = pack.npcs[companionId];
      final activePrompt = host.effectiveActivePrompt;
      if (activePrompt != null) {
        host.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
        _sayPromptClip(pack, activePrompt);
        session.lockedInteractionHint = null;
        _render(canSetState);
        return;
      }

      final event = engine.dispatch(TapPerson(npcId));
      final enginePrompt = engine.state.activePrompt;
      if (enginePrompt != null) {
        _sayPromptClip(pack, enginePrompt);
        host.snapshot = engine.state;
        _prompts.guidanceBeat = null;
        session.dialogueText = enginePrompt.text;
        session.speechFeedbackText = null;
        session.heldCorrectionItemId = null;
        session.companionWarmActive = false;
        session.companionPokeText = null;
        _render(canSetState);
        return;
      }

      host.snapshot = engine.state;
      if (companion != null) {
        mamaBeats.advanceMamaTeacherBeat(
          pack,
          companion,
          event: event,
          canSetState: canSetState,
        );
        return;
      }
    }

    final existingEnginePrompt = engine.state.activePrompt;
    if (existingEnginePrompt != null &&
        (existingEnginePrompt.speakerId == null ||
            existingEnginePrompt.speakerId == npcId)) {
      session.lockedInteractionHint = null;
      homeActions.handleRepeat();
      _render(canSetState);
      return;
    }

    final event = engine.dispatch(TapPerson(npcId));
    String? line;
    String? clipId;

    if (event is TownDialogueEvent) {
      line = event.text;
      clipId = event.clipId;
    } else {
      final prompt = engine.state.activePrompt;
      if (prompt != null) {
        line = prompt.text;
        clipId = prompt.clipId;
      }
    }

    if (pack != null) {
      final npc = pack.npcs[npcId];
      if (host.isA1KidMode &&
          npc != null &&
          RoomTeacherGuidance.familyRoles.contains(npc.role)) {
        _markItemMetForRecheck(pack.items['phrase_hello']);
        final familyItemId = _familyNpcItemIds[npc.id];
        if (familyItemId != null) {
          _markItemMetForRecheck(pack.items[familyItemId]);
        }
      }
      if (npc != null &&
          ((line == null || line.isEmpty) ||
              (clipId == null || clipId.isEmpty))) {
        final greetRule = TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: npc,
          timeBlock: engine.state.timeBlock,
          buildingId: engine.state.currentBuildingId,
          roomId: _bundle?.layout.id,
          learnerLevel: engine.state.learnerLevel,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: TownA1Teacher.activeA1StageOrder(
            pack: pack,
            progress: host.services.progress,
          ),
        );
        if (greetRule != null) {
          if (line == null || line.isEmpty) line = greetRule.template;
          if (clipId == null || clipId.isEmpty) clipId = greetRule.clipId;
        }
      }
    }

    final active = engine.state.activePrompt;
    final item = active?.dueWordId == null
        ? null
        : pack?.items[active!.dueWordId!];
    host.sayClip(
      clipId ?? active?.clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(active, item),
    );

    host.snapshot = engine.state;
    session.dialogueText = line;
    session.speechFeedbackText = null;
    session.heldCorrectionItemId = null;
    session.companionWarmActive = false;
    session.companionPokeText = null;
    session.lockedInteractionHint = null;
    _render(canSetState);
  }

  void _sayPromptClip(TownPack pack, TownActivePrompt prompt) {
    final targetItem = prompt.dueWordId != null
        ? pack.items[prompt.dueWordId!]
        : null;
    host.sayClip(
      prompt.clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        prompt,
        targetItem,
      ),
    );
  }

  void _render(bool canSetState) =>
      canSetState ? host.update(host.render) : host.render(notifyPaint: false);

  void _markItemMetForRecheck(TownItem? item) {
    if (item == null ||
        TownA1Layer.isItemMetInProgress(host.services.progress, item)) {
      return;
    }
    final metKey = TownA1Layer.recordItemMetInProgress(
      host.services.progress,
      item,
    );
    if (metKey != null) {
      _prompts.sessionRecheckIds.add(metKey);
    }
  }

  /// The kid has been sent to [dest]: the companion reacts.
  void onPlayerMoved(TownPoint dest) {
    session.activePlayerSeatId = null;
    session.houseProps.standUpFromBedroomBed();
    session.manualPanX = 0.0;
    session.hasManualPan = false;
    final bundle = _bundle;
    if (bundle == null) return;
    final npcPos = npc.position;
    if (host.isA1KidMode &&
        _prompts.beckoningActive &&
        _prompts.comeCueIntroduced &&
        npcPos != null) {
      final cdx = dest.x - npcPos.x;
      final cdy = dest.y - npcPos.y;
      if (cdx * cdx + cdy * cdy <= 36.0 * 36.0) {
        _markItemMetForRecheck(host.services.townPack?.items['verb_come_imp']);
        _prompts.beckoningActive = false;
        _prompts.comeCueIntroduced = false;
      }
    }

    final hasGuidedTarget =
        _prompts.guidanceBeat?.targetItemId != null ||
        _prompts.guidanceBeat?.targetDoorwayId != null ||
        session.heldCorrectionItemId != null ||
        _prompts.beckoningActive;
    if (host.isA1KidMode && host.activeCompanionId != null) {
      npc.followKid(
        bundle,
        dest,
        actors.playerDirection,
        hasScript: session.hasActiveScript,
        guided: hasGuidedTarget,
        reduceMotion: host.services.reduceMotion,
      );
    }
  }

  RoomTap _classifyPixel(
    int dx,
    int dy,
    TownSnapshot snapshot,
    TownPack pack,
    TownRoomVisualBundle bundle,
  ) {
    final prompt = host.effectiveActivePrompt;
    final script = session.activeScript;
    final effectiveHeld = RoomHeldItemBridge.resolveHeldView(
      script: script,
      save: session.cachedSave,
      pack: pack,
      roomId: bundle.layout.id,
    );
    return RoomTapRouter.classify(
      bundle: bundle,
      dx: dx,
      dy: dy,
      cam: host.currentCamera,
      frameW: host.currentFrame.w,
      frameH: host.currentFrame.h,
      corner: host.activeRoomCorner,
      block: snapshot.timeBlock,
      npcDrawn: host.npcDrawn,
      npcHitRects: host.npcHitRects,
      listeningOptionIds: prompt?.kind == TownPromptKind.listening
          ? {for (final opt in prompt!.options) opt.itemId ?? opt.id}
          : null,
      targets: script?.targets,
      holdingThing: effectiveHeld != null,
      kidPos: actors.playerPos,
      isHome: host.isHomeBuilding(snapshot, pack),
      homeItemStates: snapshot.homeItemStates,
      excludedTouchAreaIds: RoomTouchFeedback.excludedTouchAreaIdsForScript(
        script,
      ),
      surfacePropIds: script?.surfacePropIds ?? const {},
      propStates:
          script?.propStates ??
          (HouseFloorPlanGraph.isHouseRoom(bundle.layout.id)
              ? session.houseProps.propStates
              : const {}),
      priorityHighlightTargetId: script?.highlightTargetId,
      preferSelfTap: RoomHeldItemBridge.preferSelfTapForHeldItem(
        script: script,
        held: effectiveHeld,
        pack: pack,
        snapshot: snapshot,
        layout: bundle.layout,
        isA1KidMode: host.isA1KidMode,
        lifeStage: host.resolvedLifeStage(),
        worldFlags: host.worldFlags,
      ),
    );
  }

  (RoomTap, TownRoomVisualBundle)? _classifyReadyTap(int dx, int dy) {
    if (session.replayStarting) return null;
    final s = _snapshot;
    final p = host.services.townPack;
    final b = _bundle;
    if (s == null || p == null || b == null) return null;
    return (_classifyPixel(dx, dy, s, p, b), b);
  }

  void _applyTouchDown(RoomTap t, int dx, int dy, TownRoomVisualBundle b) =>
      RoomTouchFeedback.applyTouchDownFeedback(
        host: host,
        session: session,
        tap: t,
        dx: dx,
        dy: dy,
        bundle: b,
      );

  void handlePointerDownPixel(int dx, int dy) {
    if (_classifyReadyTap(dx, dy) case (final tap, final bundle)?) {
      _applyTouchDown(tap, dx, dy, bundle);
    }
  }

  void handleTapPixel(int dx, int dy) {
    if (_classifyReadyTap(dx, dy) case (final tap, final bundle)?) {
      if (!session.tapAckPlayedOnDown) _applyTouchDown(tap, dx, dy, bundle);
      handleRoomTap(tap, bundle);
    }
  }

  void handleRoomTap(RoomTap tap, TownRoomVisualBundle bundle) {
    if (session.replayStarting) return;
    session.plannedRoomQueue.clear();
    session.floorPlanOpen = false;
    idleNudge.recordUserTap();
    try {
      actors.dispatch(tap, bundle);
    } finally {
      session.tapAckPlayedOnDown = false;
    }
  }

  void handleFloorTap({required bool is3d, required VoidCallback walk}) {
    if (session.hasActiveScript && session.activeScript?.speechPrompt != null) {
      speech?.call().cancel();
      session.micState = NocheMicState.ready;
      bridge.actInRoom((h) => h.walkAway(), sparkle: false);
    }
    host.update(() {
      wordMeaning.clearSelectedWordMeaning();
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
      walk();
      host.render();
    });
  }
}
