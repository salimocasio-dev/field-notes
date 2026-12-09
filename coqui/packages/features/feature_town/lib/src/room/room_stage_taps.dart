import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_mama_beats.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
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

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void handleTapNpc(String npcId) {
    dispatchTapNpc(npcId, canSetState: true);
  }

  static const Map<String, String> _familyNpcItemIds = {
    'papa': 'item_dad',
    'abuelo': 'item_grandparent',
    'abuela': 'item_grandparent',
    'hermana': 'item_sister',
    'hermano': 'item_brother',
  };

  void dispatchTapNpc(String npcId, {required bool canSetState}) {
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null) return;
    if (session.roomHost != null) {
      session.lastDialogueSpeakerId = npcId;
      bridge.actInRoom((h) => h.tapNpc(npcId), canSetState: canSetState);
      return;
    }
    idleNudge.reset();

    wordMeaning.clearSelectedWordMeaning();
    session.lastTappedClosetProp = false;
    session.lastTappedBedTouchAreaId = null;
    session.freeTapLabel = null;
    session.lastDialogueSpeakerId = npcId;

    final companionId = host.activeCompanionId;
    if (companionId != null && npcId == companionId && pack != null) {
      npc.target = null;
      final companion = pack.npcs[companionId];
      final activePrompt = host.effectiveActivePrompt;
      if (activePrompt != null) {
        host.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
        final targetItem = activePrompt.dueWordId != null
            ? pack.items[activePrompt.dueWordId!]
            : null;
        host.sayClip(
          activePrompt.clipId,
          fallbackClipId: RoomPromptController.promptFallbackClipId(
            activePrompt,
            targetItem,
          ),
        );
        session.lockedInteractionHint = null;
        if (canSetState) {
          host.update(() => host.render());
        } else {
          host.render(notifyPaint: false);
        }
        return;
      }

      final event = engine.dispatch(TapPerson(npcId));
      final enginePrompt = engine.state.activePrompt;
      if (enginePrompt != null) {
        final targetItem = enginePrompt.dueWordId != null
            ? pack.items[enginePrompt.dueWordId!]
            : null;
        host.sayClip(
          enginePrompt.clipId,
          fallbackClipId: RoomPromptController.promptFallbackClipId(
            enginePrompt,
            targetItem,
          ),
        );
        host.snapshot = engine.state;
        _prompts.guidanceBeat = null;
        session.dialogueText = enginePrompt.text;
        session.speechFeedbackText = null;
        session.heldCorrectionItemId = null;
        session.companionWarmActive = false;
        session.companionPokeText = null;
        if (canSetState) {
          host.update(() => host.render());
        } else {
          host.render(notifyPaint: false);
        }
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
      if (canSetState) {
        host.update(() => host.render());
      } else {
        host.render(notifyPaint: false);
      }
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
        final helloItem = pack.items['phrase_hello'];
        if (helloItem != null &&
            !TownA1Layer.isItemMetInProgress(
              host.services.progress,
              helloItem,
            )) {
          TownA1Layer.recordWordMetInProgress(
            host.services.progress,
            'phrase_hello',
          );
          _prompts.sessionRecheckIds.add('phrase_hello');
        }
        final familyItemId = _familyNpcItemIds[npc.id];
        if (familyItemId != null) {
          final familyItem = pack.items[familyItemId];
          if (familyItem != null &&
              !TownA1Layer.isItemMetInProgress(
                host.services.progress,
                familyItem,
              )) {
            TownA1Layer.recordWordMetInProgress(
              host.services.progress,
              familyItemId,
            );
            _prompts.sessionRecheckIds.add(familyItemId);
          }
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

    final activePrompt = engine.state.activePrompt;
    final targetItem = (activePrompt?.dueWordId != null && pack != null)
        ? pack.items[activePrompt!.dueWordId!]
        : null;
    host.sayClip(
      clipId ?? activePrompt?.clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        activePrompt,
        targetItem,
      ),
    );

    host.snapshot = engine.state;
    session.dialogueText = line;
    session.speechFeedbackText = null;
    session.heldCorrectionItemId = null;
    session.companionWarmActive = false;
    session.companionPokeText = null;
    session.lockedInteractionHint = null;
    if (canSetState) {
      host.update(() {
        host.render();
      });
    } else {
      host.render(notifyPaint: false);
    }
  }

  /// The kid has been sent to [dest]: the companion reacts.
  void onPlayerMoved(TownPoint dest) {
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
        final pack = host.services.townPack;
        final comeItem = pack?.items['verb_come_imp'];
        if (comeItem != null &&
            !TownA1Layer.isItemMetInProgress(
              host.services.progress,
              comeItem,
            )) {
          TownA1Layer.recordWordMetInProgress(
            host.services.progress,
            'verb_come_imp',
          );
          _prompts.sessionRecheckIds.add('verb_come_imp');
        }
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
        hasScript: session.roomHost != null,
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
    final script = session.roomHost?.script;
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
      listeningOptionIds:
          prompt != null && prompt.kind == TownPromptKind.listening
          ? {for (final opt in prompt.options) (opt.itemId ?? opt.id)}
          : null,
      targets: script?.targets,
      holdingThing: script?.heldItem != null,
      kidPos: actors.playerPos,
      isHome: host.isHomeBuilding(snapshot, pack),
      homeItemStates: snapshot.homeItemStates,
      excludedTouchAreaIds: RoomTouchFeedback.excludedTouchAreaIdsForScript(
        script,
      ),
      surfacePropIds: script?.surfacePropIds ?? const {},
    );
  }

  /// Immediate (<100ms) visual + audio + haptic feedback on finger-down.
  void handlePointerDownPixel(int dx, int dy) {
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    final tap = _classifyPixel(dx, dy, snapshot, pack, bundle);
    RoomTouchFeedback.applyTouchDownFeedback(
      host: host,
      session: session,
      tap: tap,
      dx: dx,
      dy: dy,
      bundle: bundle,
    );
  }

  void handleTapPixel(int dx, int dy) {
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    final tap = _classifyPixel(dx, dy, snapshot, pack, bundle);
    if (!session.tapAckPlayedOnDown) {
      RoomTouchFeedback.applyTouchDownFeedback(
        host: host,
        session: session,
        tap: tap,
        dx: dx,
        dy: dy,
        bundle: bundle,
      );
    }
    handleRoomTap(tap, bundle);
  }

  void handleRoomTap(RoomTap tap, TownRoomVisualBundle bundle) {
    idleNudge.recordUserTap();
    try {
      actors.dispatch(tap, bundle);
    } finally {
      session.tapAckPlayedOnDown = false;
    }
  }

  void handleFloorTap({required bool is3d, required VoidCallback walk}) {
    host.update(() {
      wordMeaning.clearSelectedWordMeaning();
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
      walk();
      host.render();
    });
  }
}
