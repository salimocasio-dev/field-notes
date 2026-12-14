import 'dart:ui' show Offset;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Resolves a stage pixel against the live room and describes the state a
/// captured result depends on. Camera motion alone does not change identity.
final class RoomStageHitTest {
  RoomStageHitTest(this.host, this.session, this.actors, this.liveFrame3d);

  final RoomScreenHost host;
  final RoomSession session;
  final RoomActorsController actors;
  final Town3dFrameState? Function() liveFrame3d;

  RoomTap _classifyPixel(
    int dx,
    int dy,
    TownSnapshot snapshot,
    TownPack pack,
    TownRoomVisualBundle bundle, {
    String? overlayNpcId,
    TownPoint? picturePoint,
  }) {
    final frame = host.currentFrame;
    final rendered = liveFrame3d();
    final live = identical(rendered?.scene3d, bundle.scene3d) ? rendered : null;
    final cam = live?.cam ?? host.currentCamera;
    final point =
        picturePoint ??
        RoomTapRouter.toPicture(
          bundle,
          cam,
          dx,
          dy,
          frameW: frame.w,
          frameH: frame.h,
        );
    final prompt = host.effectiveActivePrompt;
    final script = session.activeScript;
    final effectiveHeld = _heldFor(script, pack, bundle);
    return RoomTapRouter.classify(
      bundle: bundle,
      dx: dx,
      dy: dy,
      cam: cam,
      frameW: frame.w,
      frameH: frame.h,
      corner: live?.bake.corner ?? host.activeRoomCorner,
      block: live?.bake.block ?? snapshot.timeBlock,
      picturePoint: point,
      windowGuestHit: live?.windowGuestHit,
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
          live?.propStates ??
          script?.propStates ??
          (HouseFloorPlanGraph.isHouseRoom(bundle.layout.id)
              ? session.houseProps.propStates
              : const {}),
      priorityHighlightTargetId: script?.highlightTargetId,
      overlayNpcId: overlayNpcId,
      priorityPoint: _cuePropPoint(point, bundle, script, live),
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

  HeldItemView? _heldFor(
    RoomScript? script,
    TownPack pack,
    TownRoomVisualBundle bundle,
  ) => RoomHeldItemBridge.resolveHeldView(
    script: script,
    save: session.cachedSave,
    pack: pack,
    roomId: bundle.layout.id,
  );

  TownPoint? _cuePropPoint(
    TownPoint point,
    TownRoomVisualBundle bundle,
    RoomScript? script,
    Town3dFrameState? live,
  ) {
    if (script == null ||
        script.isCheckStepActive ||
        script.roomId != bundle.layout.id) {
      return null;
    }
    final cue = script.activeNeedCue;
    final id = cue?.targetId;
    if (id == null ||
        script.highlightTargetId != id ||
        script.targets[id]?.kind != RoomTargetKind.prop) {
      return null;
    }
    final rendered = live?.feedback.activeNeedCueBubble?.cue;
    if (live == null ||
        !identical(live.scene3d, bundle.scene3d) ||
        rendered?.targetId != id ||
        rendered?.icon != cue!.icon) {
      return null;
    }
    final rect = Town3dCanvasFeedback.activeNeedCueRect(live)!;
    if (!Town3dBubbles.thoughtCloudContains(rect, Offset(point.x, point.y))) {
      return null;
    }
    final scene = bundle.scene3d;
    final prop = TownNpcPoses.rect3d(
      scene,
      live.bake,
      id,
      propStates: live.propStates,
    );
    return prop == null
        ? null
        : (x: prop.x + prop.w / 2, y: prop.y + prop.h / 2);
  }

  (RoomTap, TownRoomVisualBundle)? classify(
    int dx,
    int dy, {
    String? overlayNpcId,
    TownPoint? picturePoint,
  }) {
    if (session.replayStarting) return null;
    final s = host.snapshot;
    final p = host.services.townPack;
    final b = host.currentVisualBundle;
    if (s == null || p == null || b == null) return null;
    return (
      _classifyPixel(
        dx,
        dy,
        s,
        p,
        b,
        overlayNpcId: overlayNpcId,
        picturePoint: picturePoint,
      ),
      b,
    );
  }

  Object identity(RoomTap tap, TownRoomVisualBundle bundle) {
    final script = session.activeScript;
    final cue = script?.activeNeedCue;
    final pack = host.services.townPack;
    final held = pack == null ? null : _heldFor(script, pack, bundle);
    final corner = host.activeRoomCorner;
    final snapshot = host.snapshot;
    final block = snapshot?.timeBlock;
    final target = tap is RoomTapBound
        ? script?.targets[tap.touchAreaId]
        : null;
    final propStates = script?.propStates ?? session.houseProps.propStates;
    final propId = switch (tap) {
      RoomTapBound(:final touchAreaId) => touchAreaId,
      RoomTapProp(:final area) => area.id,
      _ => null,
    };
    return (
      script: script,
      layout: snapshot?.currentRoomId,
      scriptRoom: script?.roomId,
      step: script is FamilyHouseScript ? script.currentStep : null,
      highlight: script?.highlightTargetId,
      cue: (cue?.targetId, cue?.icon),
      held: (
        held?.id,
        held?.itemId,
        held?.liquidId,
        held?.poursLeft,
        held?.canDrink,
        held?.canConsume,
      ),
      prompt: host.effectiveActivePrompt,
      corner: corner,
      block: block,
      binding: (target?.id, target?.kind, target?.standSpotId),
      propState: (propStates[propId], propStates[target?.id]),
      hitId: propId == null || block == null
          ? null
          : TownNpcPoses.find3dHitTarget(
              bundle.scene3d,
              bundle.scene3d.bakeFor(block, corner),
              propId,
              propStates: propStates,
            )?.id,
      visible: switch (tap) {
        RoomTapNpc(:final npcId) => host.npcHitRects.containsKey(npcId),
        RoomTapDoor(:final doorway) =>
          script?.hiddenDoorwayIds.contains(doorway.id) != true,
        RoomTapHomeItem(:final itemId) =>
          snapshot?.homeItemStates[itemId] == true,
        _ => true,
      },
    );
  }
}
