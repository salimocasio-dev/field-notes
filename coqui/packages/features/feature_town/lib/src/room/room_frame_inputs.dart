import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Inputs that can change between explicit draws, including focus geometry
/// from the last frame. The renderer compares them before composing sprites
/// or resolving room draw ops.
Object roomFrameInputs({
  required RoomScreenHost host,
  required RoomSession session,
  required RoomCameraController camera,
  required RoomActorsController actors,
  required RoomNpcRoutine npc,
  required RoomCompanionSync companion,
  required TownRoomVisualBundle bundle,
  required Map<String, TownPicRect> focusRects,
}) {
  final script = session.activeScript;
  final beat = host.audio.current;
  final guide = companion.guidedTargetItemId;
  final door = companion.guidedDoorwayId;
  final focus =
      focusRects[script?.routesAllDoors == true ? beat?.speakerId : null] ??
      focusRects[guide ?? door];
  return (
    room: (
      bundle,
      host.snapshot,
      host.services.townPack,
      session.cachedSave,
      host.loadedRoomKey,
      host.lockedTouchAreaIds,
      script,
      host.services.reduceMotion,
    ),
    view: (camera.corner, camera.zoom, focus, host.effectiveActivePrompt),
    actors: (
      actors.playerPos,
      actors.playerPose,
      actors.playerDirection,
      actors.playerWorldYaw,
      actors.facePropKey,
      npc.position,
      npc.direction,
      npc.worldYaw,
      session.activePlayerSeatId,
      session.companionWarmActive,
      session.companionIdleWaveActive,
    ),
    feedback: (
      beat,
      guide,
      door,
      session.idleEscalationStage,
      session.checkSoftOutlineVisible,
      session.heldCorrectionItemId,
      session.counterPlacedItemId,
      session.lastReactedTouchAreaId,
      session.sparkleTicks,
      session.tapRingPicPos,
      session.tapRingTicks,
      session.tapRingIsInteractive,
      session.tapBounceTargetId,
      session.tapBounceTicks,
      session.tappedTargetHighlightId,
    ),
  );
}
