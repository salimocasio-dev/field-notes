import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_town/src/room/room_doorway_layout.dart'
    show RoomDoorwayViewport;

/// The layer over the stage that holds [under] and, above it, one sign button
/// per doorway the kid can use.
class RoomDoorwaySigns extends StatelessWidget {
  const RoomDoorwaySigns({
    super.key,
    required this.under,
    required this.viewport,
    required this.bundle,
    required this.pack,
    required this.locale,
    required this.corner,
    required this.block,
    required this.canOpenMap,
    required this.hiddenDoorwayIds,
    required this.guidedDoorwayId,
    required this.ignoreTaps,
    required this.onTapDoorway,
    this.scripted = false,
    this.hideTownMapDoorways = false,
    this.characterRects = const [],
    this.needBadge,
    this.bubbleRects = const [],
    this.propCenters = const [],
    this.doorMode = HouseDoorMode.quiet,
    this.playerWorldPos,
    this.reduceMotion = false,
  });

  /// Rotates world doorway [direction] into screen-relative placement for [corner].
  static TownDoorwayDirection screenDirectionForCorner(
    TownDoorwayDirection direction,
    TownRoomCorner corner,
  ) => RoomDoorwayLayout.screenDirectionForCorner(direction, corner);

  final List<Widget> under;
  final RoomDoorwayViewport viewport;
  final TownRoomVisualBundle bundle;
  final TownPack pack;
  final Locale locale;
  final TownRoomCorner corner;
  final TownTimeBlock block;
  final bool canOpenMap;
  final Set<String> hiddenDoorwayIds;
  final String? guidedDoorwayId;
  final bool ignoreTaps;
  final ValueChanged<TownRoomDoorway> onTapDoorway;
  final HouseDoorMode doorMode;
  final TownPoint? playerWorldPos;
  final bool reduceMotion;

  /// Whether the pills that go to the Town Map are left out.
  final bool scripted;
  final bool hideTownMapDoorways;

  /// Where the people stand, in the stage's own pixels. Non-house rooms move
  /// pills clear of these; house rooms fix 44px plates to door frames.
  final List<Rect> characterRects;
  final Rect? needBadge;
  final List<Rect> bubbleRects;
  final List<Rect> propCenters;

  @override
  Widget build(BuildContext context) {
    final RoomDoorwayViewport(:availW, :availH, :displayW, :displayH, :cam) =
        viewport;
    final dir = pack.language.uiTextDirection;
    final stageOffsetX = (availW - displayW) * 0.5 + viewport.panX;
    final stageOffsetY = (availH - displayH) * 0.5;
    final visLeft = math.max(0.0, -stageOffsetX);
    final visRight = math.min(displayW, availW - stageOffsetX);
    final visTop = math.max(0.0, -stageOffsetY);
    final visBottom = math.min(displayH, availH - stageOffsetY);
    final isHouse = HouseFloorPlan.isHouseRoom(bundle.layout.id);
    final hudTopClear = math.max(
      visTop + 4.0,
      viewport.topClearY - stageOffsetY,
    );
    final bottomClear = math.max(
      hudTopClear + (isHouse ? RoomDoorwayLayout.housePlateH : 24.0),
      math.min(
        visBottom,
        (availH - viewport.bottomOverlayClearY) - stageOffsetY,
      ),
    );
    final plateH = isHouse ? RoomDoorwayLayout.housePlateH : 24.0;
    final maxSignTop = math.max(hudTopClear, bottomClear - plateH);
    final visibleDoorways = [
      for (final d in bundle.layout.doorways)
        if (RoomWalkStep.isActionableDoorway(d, canOpenMap: canOpenMap) &&
            !hiddenDoorwayIds.contains(d.id) &&
            !(hideTownMapDoorways &&
                d.targetKind == TownDoorwayTargetKind.townMap))
          d,
    ];

    Widget buildSignChild(TownRoomDoorway doorway) => IgnorePointer(
      ignoring: ignoreTaps,
      child: TownDoorwaySign(
        key: TownRoomKeys.doorwaySignKey(doorway.id),
        doorway: doorway,
        pack: pack,
        dir: dir,
        locale: locale,
        isGuided: guidedDoorwayId == doorway.id,
        isHousePlate: isHouse,
        opacity: isHouse
            ? RoomDoorwayLayout.housePlateOpacity(
                doorway: doorway,
                bundle: bundle,
                corner: corner,
                block: block,
                doorMode: doorMode,
                guidedDoorwayId: guidedDoorwayId,
                playerWorldPos: playerWorldPos,
              )
            : 1.0,
        reduceMotion: reduceMotion,
        onTap: () => onTapDoorway(doorway),
      ),
    );

    final List<DoorwayPillBox> boxes;
    if (bundle.is3dRoom) {
      boxes = RoomDoorwayLayout.placeAtThresholds(
        anchors: [
          for (final door in visibleDoorways)
            (
              doorway: door,
              center: projectRoomDoorwayThreshold(
                bundle: bundle,
                doorway: door,
                corner: corner,
                block: block,
                cam: cam,
                displayW: displayW,
                displayH: displayH,
              ),
              width: isHouse
                  ? RoomDoorwayLayout.housePlateWidth(
                      TownDoorwaySign.resolveLabel(door, pack),
                    )
                  : RoomDoorwayLayout.pillWidth(
                      TownDoorwaySign.resolveLabel(door, pack),
                    ),
            ),
        ],
        safeArea: Rect.fromLTRB(
          visLeft + 4,
          hudTopClear,
          visRight - 4,
          bottomClear,
        ),
        height: plateH,
        occupied: [
          ...characterRects,
          ...bubbleRects,
          ...propCenters,
          ?needBadge,
        ],
      );
    } else if (isHouse) {
      boxes = RoomDoorwayLayout.buildHouseOverlayBoxes(
        visibleDoorways: visibleDoorways,
        pack: pack,
        bundle: bundle,
        corner: corner,
        block: block,
        displayW: displayW,
        displayH: displayH,
        cam: cam,
        visLeft: visLeft,
        visRight: visRight,
        hudTopClear: hudTopClear,
        maxSignTop: maxSignTop,
        characterRects: characterRects,
        needBadge: needBadge,
      );
    } else {
      boxes = RoomDoorwayLayout.buildFlatOverlayBoxes(
        visibleDoorways: visibleDoorways,
        pack: pack,
        bundle: bundle,
        corner: corner,
        block: block,
        viewport: viewport,
        visLeft: visLeft,
        visRight: visRight,
        hudTopClear: hudTopClear,
        maxSignTop: maxSignTop,
        characterRects: characterRects,
        needBadge: needBadge,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ...under,
        for (final box in boxes)
          PositionedDirectional(
            start: box.left,
            top: box.top,
            width: box.width ?? RoomDoorwayLayout.pillBoxW,
            child: GestureDetector(
              behavior: scripted && isHouse && !ignoreTaps
                  ? HitTestBehavior.opaque
                  : HitTestBehavior.deferToChild,
              excludeFromSemantics: true,
              onTap: scripted && isHouse && !ignoreTaps
                  ? () => onTapDoorway(box.doorway)
                  : null,
              child: Align(
                alignment: box.align,
                child: buildSignChild(box.doorway),
              ),
            ),
          ),
      ],
    );
  }
}
