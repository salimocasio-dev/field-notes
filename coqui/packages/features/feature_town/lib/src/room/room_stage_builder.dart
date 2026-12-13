import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The stage of the room screen: the picture, what is live on it, and where
/// its taps go.
Widget buildRoomStage({
  required RoomScreenParts parts,
  required RoomStageScene scene,
  required RoomStageGeometry geometry,
  required double Function(double maxPanX) panXFor,
  required double topHudHeight,
  required bool reduceMotion,
  required bool canOpenMap,
}) {
  final renderer = parts.renderer;
  return RoomStageView(
    scene: scene,
    geometry: geometry,
    picture: RoomStagePicture(
      pixels: renderer.displayPixels,
      frame: renderer.frame,
      cam: renderer.cam,
      repaint: renderer.repaint,
      cornerFadeOpacity: parts.corner.fadeOpacity,
      reduceMotion: reduceMotion,
      frame3d: () => renderer.frame3d,
    ),
    live: RoomStageLive(
      frame: () => renderer.frame,
      cam: () => renderer.cam,
      corner: () => parts.camera.corner,
      panX: panXFor,
      topHudHeight: () => topHudHeight,
      npcHitRects: () => renderer.npcHitRects,
      npcDrawn: (id) => renderer.npcDrawn[id],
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
          parts.session.activeScript?.doorMode ?? HouseDoorMode.quiet,
      playerWorldPos: () {
        final space = scene.bundle.scene3d?.roomFloorSpace;
        if (space == null) return null;
        return space.toWorld(parts.actors.playerX, parts.actors.playerY);
      },
      excludedTouchAreaIds: () =>
          RoomTouchFeedback.excludedTouchAreaIdsForScript(
            parts.session.activeScript,
          ),
      priorityHighlightTargetId: () =>
          parts.session.activeScript?.highlightTargetId,
      propStates: () {
        final script = parts.session.activeScript;
        if (script != null) return script.propStates;
        return HouseFloorPlanGraph.isHouseRoom(scene.bundle.layout.id)
            ? parts.session.houseProps.propStates
            : const <String, String>{};
      },
      scriptTargets: () => parts.session.activeScript?.targets,
    ),
    taps: RoomStageTaps(
      onTapPixel: (dx, dy) {
        parts.titles.noteStageTap();
        parts.stageTaps.handleTapPixel(dx, dy);
      },
      onPointerDownPixel: parts.stageTaps.handlePointerDownPixel,
      onNpcTapDown: (at) => renderer.pendingNpcOverlayTap = at,
      takeNpcTapDown: () {
        final at = renderer.pendingNpcOverlayTap;
        renderer.pendingNpcOverlayTap = null;
        return at;
      },
      onRoomTap: (tap) {
        parts.titles.noteStageTap();
        parts.stageTaps.handleRoomTap(tap, scene.bundle);
      },
    ),
    canOpenMap: canOpenMap,
    sleepTransitionActive: parts.session.sleepTransitionActive,
  );
}
