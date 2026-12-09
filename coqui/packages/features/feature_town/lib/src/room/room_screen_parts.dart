import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_bundle_loader.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_corner_switch.dart';
import 'package:feature_town/src/room/room_frame_renderer.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_mama_beats.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_post_teacher_beat.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_prop_taps.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_stage_taps.dart';
import 'package:feature_town/src/room/room_surface_tray.dart';
import 'package:feature_town/src/room/room_teacher_answers.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/room/room_teacher_guidance.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:feature_town/src/room/room_visit_sync.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Everything one room screen is made of, built once and wired together here.
final class RoomScreenParts {
  RoomScreenParts({
    required this.host,
    required this.lifeStage,
    required this.roomCache,
    required this.onFrameRendered,
  });

  final RoomScreenHost host;

  /// Values of the screen's configuration, read when they are needed.
  final String? Function() lifeStage;
  final TownRoomVisualCache? Function() roomCache;
  final void Function(Uint32List pixels)? Function() onFrameRendered;

  /// State the controllers share.
  final RoomSession session = RoomSession();
  final RoomPromptController prompts = RoomPromptController();
  final RoomCameraController camera = RoomCameraController();

  /// The companion's movement.
  final RoomNpcRoutine npc = RoomNpcRoutine();

  /// The kid: where they stand, their walk, doorways, and tap dispatch.
  late final RoomActorsController actors = RoomActorsController(
    camera: camera,
    host: _actorsHost(),
  );

  late final RoomSpeechTurn speech = RoomSpeechTurn(
    host,
    session,
    onActInRoom: (act, {bool sparkle = false}) =>
        bridge.actInRoom(act, sparkle: sparkle),
    onSuspendIdle: () => idleNudge.cancel(),
    onResumeIdle: () => idleNudge.reset(),
    onLocalA1Outcome: ({required pack, required targetId, required outcome}) =>
        answers.applyLocalA1SpeechOutcome(
          pack: pack,
          targetId: targetId,
          outcome: outcome,
        ),
  );
  late final RoomIdleNudge idleNudge = RoomIdleNudge(host, session);
  late final RoomTeacherFlow teacher = RoomTeacherFlow(
    host,
    session,
    idleNudge,
  );
  late final RoomTeacherGuidance guidance = RoomTeacherGuidance(
    host,
    session,
    teacher,
    idleNudge,
    speech,
  );
  late final RoomMamaBeats mamaBeats = RoomMamaBeats(host, session, teacher);
  late final RoomTeacherAnswers answers = RoomTeacherAnswers(
    host,
    session,
    teacher,
    RoomPostTeacherBeat(host, session),
    idleNudge,
  );
  late final RoomWordMeaning wordMeaning = RoomWordMeaning(
    host,
    session,
    onOpened: () => titles.freezeFold(),
    onClosed: () => titles.resumeFold(),
  );
  late final RoomVoiceLines voice = RoomVoiceLines(host, session, wordMeaning);
  late final RoomScriptBridge bridge = RoomScriptBridge(
    host,
    session,
    voice: voice,
    wordMeaning: wordMeaning,
    idleNudge: idleNudge,
    npc: npc,
    actors: actors,
    titles: () => titles,
    softOutlines: () => softOutlines,
  );
  late final RoomSurfaceTray tray = RoomSurfaceTray(host, session, bridge);
  late final RoomPropTaps propTaps = RoomPropTaps(
    host,
    session,
    bridge: bridge,
    wordMeaning: wordMeaning,
    answers: answers,
    teacher: teacher,
    idleNudge: idleNudge,
    onSleepAtHome: () => homeActions.handleSleepAtHome(),
  );
  late final RoomHomeActions homeActions = RoomHomeActions(
    host,
    session,
    voice: voice,
    wordMeaning: wordMeaning,
    speech: speech,
    idleNudge: idleNudge,
    propTaps: propTaps,
    onDispatchTapNpc: (npcId, {required canSetState}) =>
        stageTaps.dispatchTapNpc(npcId, canSetState: canSetState),
  );
  late final RoomStageTapHandler stageTaps = RoomStageTapHandler(
    host,
    session,
    bridge: bridge,
    homeActions: homeActions,
    wordMeaning: wordMeaning,
    idleNudge: idleNudge,
    mamaBeats: mamaBeats,
    npc: npc,
    actors: actors,
  );
  late final RoomCompanionSync companion = RoomCompanionSync(
    host,
    session,
    actors: actors,
    npc: npc,
    bridge: bridge,
    lifeStage: lifeStage,
  );
  late final RoomTitleCaption titles = RoomTitleCaption(host, session);
  late final RoomFrameRenderer renderer = RoomFrameRenderer(
    host,
    session,
    camera: camera,
    actors: actors,
    npc: npc,
    companion: companion,
    ppEngine: () => loader.ppEngine,
    spritePack: () => loader.spritePack,
    angledSpritePack: () => loader.angledSpritePack,
    onFrameRendered: onFrameRendered,
  );
  late final RoomCornerSwitch corner = RoomCornerSwitch(
    host,
    camera: camera,
    renderer: renderer,
  );
  late final RoomBundleLoader loader = RoomBundleLoader(
    host,
    session,
    actors: actors,
    camera: camera,
    npc: npc,
    corner: corner,
    renderer: renderer,
    companion: companion,
    roomCache: roomCache,
    onPacksArrived: () => visit.reloadBundleKeepingPlayer(),
  );
  late final RoomSoftOutlineTracker softOutlines = RoomSoftOutlineTracker(
    host,
    session,
  );
  late final RoomVisitSync visit = RoomVisitSync(
    host,
    session,
    actors: actors,
    camera: camera,
    npc: npc,
    speech: speech,
    voice: voice,
    wordMeaning: wordMeaning,
    idleNudge: idleNudge,
    guidance: guidance,
    bridge: bridge,
    homeActions: homeActions,
    companion: companion,
    titles: titles,
    renderer: renderer,
    loader: loader,
    softOutlines: softOutlines,
  );

  TownPoint? _npcStandSpot(String npcId) {
    final bundle = loader.bundle;
    if (bundle == null || !bundle.is3dRoom) return null;
    final scene3d = bundle.scene3d!;
    final script = session.roomHost?.script;
    final guest = script?.npcs[npcId];
    if (guest?.location == 'at_window' && scene3d.windowOpening != null) {
      final sw = scene3d.windowOpening!.standWorld;
      final pt = scene3d.roomFloorSpace.toLayout(sw.x, sw.y);
      return bundle.runtime.clampToWalkable(pt.x, pt.y);
    }
    if (guest?.seatId != null) {
      final seat = scene3d.seatById(guest!.seatId!);
      if (seat != null) {
        return bundle.runtime.clampToWalkable(
          seat.standPoint.x,
          seat.standPoint.y,
        );
      }
    }
    if (npcId == host.activeCompanionId && npc.position != null) {
      return _standBesideNpc(bundle, npc.position!, targetNpcId: npcId);
    }
    final npcData = host.services.townPack?.npcs[npcId];
    if (npcData != null) {
      final spot = Town3dStagePainter.resolveNpcSpot(
        npc: npcData,
        layout: bundle.layout,
        scene3d: scene3d,
        guest: guest,
        effectiveCompanionId: host.activeCompanionId,
      );
      if (spot != null) {
        return _standBesideNpc(bundle, spot, targetNpcId: npcId);
      }
    }
    return null;
  }

  /// Picks a walkable spot beside [npcSpot] so the player does not walk onto a
  /// standing NPC's coordinates and trigger anti-overlap teleportation.
  TownPoint _standBesideNpc(
    TownRoomVisualBundle bundle,
    TownPoint npcSpot, {
    required String targetNpcId,
  }) {
    final anchor = bundle.runtime.clampToWalkable(npcSpot.x, npcSpot.y);
    final block = host.snapshot?.timeBlock ?? TownTimeBlock.morning;
    final corner = camera.corner;
    final scene3d = bundle.scene3d;
    final packNpcs = host.services.townPack?.npcs;
    final scriptNpcs = session.roomHost?.script.npcs;
    final activeCompanionId = host.activeCompanionId;

    final avoidAnchors = <TownPoint>[anchor];
    final seenIds = <String>{targetNpcId};
    final candidateIds = <String>{
      if (activeCompanionId != null && npc.position != null) activeCompanionId,
      ...?scriptNpcs?.keys,
      ...renderer.npcHitRects.keys,
    };
    for (final otherId in candidateIds) {
      if (!seenIds.add(otherId)) continue;
      final otherGuest = scriptNpcs?[otherId];
      if (otherGuest != null &&
          (!otherGuest.visible || otherGuest.location == 'at_window')) {
        continue;
      }
      final TownPoint? rawSpot;
      if (otherId == activeCompanionId && npc.position != null) {
        rawSpot = npc.position;
      } else {
        final otherNpc = packNpcs?[otherId];
        if (otherNpc == null) continue;
        final isScriptVisibleGuest =
            otherGuest != null &&
            otherGuest.visible &&
            otherGuest.location != 'at_window';
        if (!isScriptVisibleGuest &&
            !renderer.npcHitRects.containsKey(otherId)) {
          continue;
        }
        rawSpot = Town3dStagePainter.resolveNpcSpot(
          npc: otherNpc,
          layout: bundle.layout,
          scene3d: scene3d,
          guest: otherGuest,
          effectiveCompanionId: activeCompanionId,
        );
      }
      if (rawSpot != null) {
        avoidAnchors.add(bundle.runtime.clampToWalkable(rawSpot.x, rawSpot.y));
      }
    }

    final avoidProj = [
      for (final p in avoidAnchors)
        bundle.projectFloorPoint(p.x, p.y, corner: corner, block: block),
    ];

    const offsets = <(double, double)>[
      (0, 32),
      (-36, 16),
      (36, 16),
      (-38, 0),
      (38, 0),
      (-36, -18),
      (36, -18),
      (0, -32),
      (0, 44),
      (-48, 20),
      (48, 20),
      (-48, 0),
      (48, 0),
    ];

    final player = actors.playerPos;
    TownPoint? bestBoth;
    var bestBothDistSq = double.infinity;
    TownPoint? bestFloorOnly;
    var bestFloorDistSq = double.infinity;

    for (final (ox, oy) in offsets) {
      final cand = bundle.runtime.clampToWalkable(anchor.x + ox, anchor.y + oy);
      var floorClear = true;
      for (final p in avoidAnchors) {
        final dx = cand.x - p.x;
        final dy = cand.y - p.y;
        if (dx * dx + dy * dy < 28.0 * 28.0 ||
            (dy.abs() < 18.0 && dx.abs() < 34.0)) {
          floorClear = false;
          break;
        }
      }
      if (!floorClear) continue;

      final pdx = cand.x - player.x;
      final pdy = cand.y - player.y;
      final distSq = pdx * pdx + pdy * pdy;

      final candProj = bundle.projectFloorPoint(
        cand.x,
        cand.y,
        corner: corner,
        block: block,
      );
      final screenClear = avoidProj.every(
        (ap) =>
            (candProj.x - ap.x).abs() >= 96.0 ||
            (candProj.y - ap.y).abs() >= 110.0,
      );
      if (screenClear && distSq < bestBothDistSq) {
        bestBothDistSq = distSq;
        bestBoth = cand;
      }
      if (distSq < bestFloorDistSq) {
        bestFloorDistSq = distSq;
        bestFloorOnly = cand;
      }
    }

    return bestBoth ?? bestFloorOnly ?? anchor;
  }

  RoomActorsHost _actorsHost() => RoomActorsHost(
    reduceMotion: () => host.services.reduceMotion,
    canOpenMap: () => host.onOpenMap != null,
    timeBlock: () => host.snapshot?.timeBlock ?? TownTimeBlock.morning,
    isScriptDoorway: (id) => bridge.doorTargetTouchId(id) != null,
    spotById: (id) => loader.bundle?.scene3d?.roomSafeSpots[id],
    npcStandSpot: _npcStandSpot,
    walkBeforeNpcAct: () => session.roomHost != null,
    turnCorner: (next) => corner.triggerCornerSwitch(next),
    requestRender: () => host.update(() => host.render()),
    onTapAck: () {
      if (!session.tapAckPlayedOnDown) {
        host.services.clips.tone(392.0, dur: 0.05, wave: 'sine', vol: 0.02);
      }
    },
    onPlayerMoved: (dest) => stageTaps.onPlayerMoved(dest),
    onPropTap: (id, itemId) =>
        propTaps.handleTouchAreaOrItemTap(touchAreaId: id, itemId: itemId),
    onNpcTap: (id) => stageTaps.handleTapNpc(id),
    onScriptAct: (tap) => bridge.handleRoomPlayAct(tap),
    onDrinkHeld: () {
      if (session.roomHost != null) {
        bridge.actInRoom((h) => h.tapSelf(), sparkle: true);
        return;
      }
      final pack = host.services.townPack;
      final roomId = loader.bundle?.layout.id;
      if (pack != null && roomId != null) {
        if (propTaps.handleSelfTapWithoutScript(pack: pack, roomId: roomId)) {
          return;
        }
        RoomHeldItemBridge.drinkHeldWithoutScript(
          bridge: bridge,
          pack: pack,
          roomId: roomId,
        );
      }
    },
    onFloorTap: ({required is3d, required walk}) =>
        stageTaps.handleFloorTap(is3d: is3d, walk: walk),
    onDoorwayActivated: () {
      wordMeaning.clearSelectedWordMeaning();
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
    },
    onScriptDoorReached: (door, {required react}) {
      final roomBefore = loader.currentRoomId;
      session.didTriggerRoomTransition = false;
      bridge.actInRoom(
        (h) => h.tapDoor(door.id),
        sparkle: react,
        sparkleAt: bridge.doorTargetTouchId(door.id),
      );
      final engineRoom = host.services.townEngine?.state.currentRoomId;
      final enteredRoom =
          session.didTriggerRoomTransition ||
          (engineRoom != null && engineRoom != roomBefore);
      session.didTriggerRoomTransition = false;
      if (!enteredRoom) {
        session.plannedRoomQueue.clear();
      }
    },
    onEnterDoorway: (door) => bridge.enterDoorway(door),
    openTrayFor: (tap) => tray.openFor(tap),
  );

  /// Lets go of everything, in this order. The screen's ticker goes just
  /// before the picture it repaints.
  void dispose({required VoidCallback disposeTicker}) {
    voice.audio.dispose();
    idleNudge.cancel();
    bridge.cancelQuestToast();
    homeActions.cancelSleepTransition();
    titles.cancelTimers();
    corner.cancel();
    speech.cancel();
    visit.cancelSubscriptions();
    softOutlines.dispose();
    session.dispose();
    session.roomHost?.dispose();
    wordMeaning.selectedWordMeaningNotifier.dispose();
    disposeTicker();
    renderer.dispose();
  }
}
