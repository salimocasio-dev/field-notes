import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/town_3d_room_prewarm.dart';
import 'package:material_ui/material_ui.dart';

/// The stage of the room screen: the picture, what is live on it, and where
/// its taps go.
Widget buildRoomStage({
  required RoomScreenParts parts,
  required RoomStageScene scene,
  required RoomStageGeometry geometry,
  required double Function(double maxPanX) panXFor,
  required bool reduceMotion,
  required bool canOpenMap,
}) {
  final renderer = parts.renderer;
  return RoomStageView(
    scene: scene,
    geometry: geometry,
    picture: RoomStagePicture(
      repaint: renderer.repaint,
      cornerFadeOpacity: parts.corner.fadeOpacity,
      reduceMotion: reduceMotion,
      frame3d: () => renderer.frame3d,
      prewarmEntries: (live) => collectTown3dRoomPrewarmEntries(renderer, live),
    ),
    live: RoomStageLive(
      frame: () => renderer.frame,
      cam: () => renderer.cam,
      corner: () => renderer.frame3d?.bake.corner ?? parts.camera.corner,
      panX: panXFor,
      npcHitRects: () => renderer.npcHitRects,
      playerRect: () => renderer.playerHitRect,
      needBadge: () => renderer.needBadge,
      hideTownMapDoorways: () {
        final quests = parts.session.activeScript?.quests;
        return quests != null && quests.isNotEmpty && !quests.first.isDone;
      },
      hiddenDoorwayIds: () =>
          parts.session.activeScript?.hiddenDoorwayIds ?? const <String>{},
      guidedDoorwayId: () => parts.companion.guidedDoorwayId,
      doorMode: () =>
          parts.session.activeScript?.doorMode ??
          (parts.companion.guidedDoorwayId != null
              ? HouseDoorMode.guided
              : HouseDoorMode.quiet),
      playerWorldPos: () {
        final space = scene.bundle.scene3d.roomFloorSpace;
        return space.toWorld(parts.actors.playerX, parts.actors.playerY);
      },
      excludedTouchAreaIds: () =>
          RoomTouchFeedback.excludedTouchAreaIdsForScript(
            parts.session.activeScript,
          ),
      propStates: () {
        final rendered = renderer.frame3d;
        if (identical(rendered?.scene3d, scene.bundle.scene3d)) {
          return rendered!.propStates;
        }
        final script = parts.session.activeScript;
        if (script != null) return script.propStates;
        return HouseFloorPlanGraph.isHouseRoom(scene.bundle.layout.id)
            ? parts.session.houseProps.propStates
            : const <String, String>{};
      },
      scriptTargets: () => parts.session.activeScript?.targets,
      hideDoorTags: () =>
          parts.session.floorPlanOpen &&
          HouseFloorPlanGraph.isHouseRoom(scene.bundle.layout.id) &&
          !scene.isListeningPrompt,
      tappedDoorwayId: () => parts.session.tappedDoorwayId,
      lockedDoorwayId: () => parts.session.lockedDoorwayId,
      suppressedDoorwayIds: () => {
        ...parts.session.entrySuppressedDoorwayIds,
        ...parts.actors.disarmedDoorwayIds,
      },
    ),
    taps: RoomStageTaps(
      onPointerDownPixel: parts.stageTaps.handlePointerDownPixel,
      onGestureTap: () => parts.stageTaps.finishPointerTap(
        onAccepted: parts.titles.noteStageTap,
      ),
      cancelGestureTap: parts.stageTaps.cancelPointerTap,
      validateGestureTap: parts.stageTaps.validatePointerTap,
      onRoomTap: (tap) {
        parts.stageTaps.cancelPointerTap();
        parts.titles.noteStageTap();
        parts.stageTaps.handleRoomTap(tap, scene.bundle);
      },
    ),
    canOpenMap: canOpenMap,
    sleepTransitionActive: parts.session.sleepTransitionActive,
  );
}
