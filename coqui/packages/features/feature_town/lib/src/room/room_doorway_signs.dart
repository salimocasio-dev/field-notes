import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

/// Where the stage sits on screen, as the doorway signs need it.
@immutable
class RoomDoorwayViewport {
  const RoomDoorwayViewport({
    required this.availW,
    required this.availH,
    required this.displayW,
    required this.displayH,
    required this.panX,
    required this.topClearY,
    required this.bottomOverlayClearY,
    required this.cam,
  });

  final double availW;
  final double availH;
  final double displayW;
  final double displayH;
  final double panX;

  /// Screen height taken by the top HUD.
  final double topClearY;
  final double bottomOverlayClearY;

  /// Camera `[x, y, w, h]` in picture px.
  final List<int> cam;
}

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
    this.hideTownMapDoorways = false,
    this.characterRects = const [],
  });

  static const List<TownDoorwayDirection> _compass = [
    TownDoorwayDirection.north,
    TownDoorwayDirection.east,
    TownDoorwayDirection.south,
    TownDoorwayDirection.west,
  ];

  /// Rotates world doorway [direction] into screen-relative placement for [corner].
  static TownDoorwayDirection screenDirectionForCorner(
    TownDoorwayDirection direction,
    TownRoomCorner corner,
  ) {
    final idx = direction == TownDoorwayDirection.exit
        ? 2
        : _compass.indexOf(direction);
    return _compass[((idx - corner.index) % 4 + 4) % 4];
  }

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

  /// Whether the pills that go to the Town Map are left out.
  final bool hideTownMapDoorways;

  /// Where the people stand, in the stage's own pixels. A pill never covers
  /// one: it moves up to rest on the person's head, or is left out when that
  /// would reach the HUD.
  final List<Rect> characterRects;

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
    final hudTopClear = math.max(
      visTop + 4.0,
      viewport.topClearY - stageOffsetY,
    );
    final bottomClear = math.max(
      hudTopClear + 24.0,
      math.min(
        visBottom,
        (availH - viewport.bottomOverlayClearY) - stageOffsetY,
      ),
    );
    final camW = cam[2] > 0 ? cam[2].toDouble() : 1.0;
    final camH = cam[3] > 0 ? cam[3].toDouble() : 1.0;
    final maxSignTop = math.max(hudTopClear, bottomClear - 24.0);

    final westSigns = <({TownRoomDoorway doorway, double top, double sx0})>[];
    final eastSigns = <({TownRoomDoorway doorway, double top, double sx1})>[];
    final centerSigns = <({TownRoomDoorway doorway, double top, double cx})>[];

    for (final d in bundle.layout.doorways) {
      if (!RoomWalkStep.isActionableDoorway(d, canOpenMap: canOpenMap) ||
          hiddenDoorwayIds.contains(d.id) ||
          (hideTownMapDoorways &&
              d.targetKind == TownDoorwayTargetKind.townMap)) {
        continue;
      }
      final r = bundle.doorwayRect(d, corner: corner, block: block);
      final sx0 = (r.x - cam[0]) * displayW / camW;
      final sy0 = (r.y - cam[1]) * displayH / camH;
      final sw = r.w * displayW / camW;
      final sh = r.h * displayH / camH;
      final screenDir = bundle.is3dRoom
          ? screenDirectionForCorner(d.direction, corner)
          : d.direction;
      switch (screenDir) {
        case TownDoorwayDirection.west:
          final top = (sy0 + sh * 0.5 - 12.0).clamp(hudTopClear, maxSignTop);
          westSigns.add((doorway: d, top: top, sx0: sx0));
        case TownDoorwayDirection.east:
          final top = (sy0 + sh * 0.5 - 12.0).clamp(hudTopClear, maxSignTop);
          eastSigns.add((doorway: d, top: top, sx1: sx0 + sw));
        case TownDoorwayDirection.north:
          final top = (sy0 + sh * 0.14).clamp(hudTopClear, maxSignTop);
          centerSigns.add((doorway: d, top: top, cx: sx0 + sw * 0.5));
        case TownDoorwayDirection.south || TownDoorwayDirection.exit:
          final top = (sy0 + 2.0).clamp(hudTopClear, maxSignTop);
          centerSigns.add((doorway: d, top: top, cx: sx0 + sw * 0.5));
      }
    }

    westSigns.sort((a, b) => a.top.compareTo(b.top));
    eastSigns.sort((a, b) => a.top.compareTo(b.top));
    final westTops = RoomDoorwayLayout.deoverlapTops(
      [for (final s in westSigns) s.top],
      minTop: hudTopClear,
      maxTop: maxSignTop,
    );
    final eastTops = RoomDoorwayLayout.deoverlapTops(
      [for (final s in eastSigns) s.top],
      minTop: hudTopClear,
      maxTop: maxSignTop,
    );

    Widget buildSignChild(TownRoomDoorway doorway) => IgnorePointer(
      ignoring: ignoreTaps,
      child: TownDoorwaySign(
        key: TownRoomKeys.doorwaySignKey(doorway.id),
        doorway: doorway,
        pack: pack,
        dir: dir,
        locale: locale,
        isGuided: guidedDoorwayId == doorway.id,
        onTap: () => onTapDoorway(doorway),
      ),
    );

    final boxes = RoomDoorwayLayout.place(
      centers: centerSigns,
      wests: westSigns,
      easts: eastSigns,
      westTops: westTops,
      eastTops: eastTops,
      visLeft: visLeft,
      visRight: visRight,
      displayW: displayW,
      minTop: hudTopClear,
      rects: characterRects,
      widthOf: (d) =>
          RoomDoorwayLayout.pillWidth(TownDoorwaySign.resolveLabel(d, pack)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ...under,
        for (final box in boxes)
          PositionedDirectional(
            start: box.left,
            top: box.top,
            width: RoomDoorwayLayout.pillBoxW,
            child: Align(
              alignment: box.align,
              child: buildSignChild(box.doorway),
            ),
          ),
      ],
    );
  }
}
