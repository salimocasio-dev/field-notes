import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_runtime.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Projects the same floor threshold used when walking through a doorway.
Offset projectRoomDoorwayThreshold({
  required TownRoomVisualBundle bundle,
  required TownRoomDoorway doorway,
  required TownRoomCorner corner,
  required TownTimeBlock block,
  required List<int> cam,
  required double displayW,
  required double displayH,
}) {
  final floor =
      bundle.scene3d.doorwayThresholdPoint(doorway.id) ??
      bundle.doorwayThresholdPoint(doorway);
  final projected = bundle.projectFloorPoint(
    floor.x,
    floor.y,
    corner: corner,
    block: block,
  );
  return Offset(
    (projected.x - cam[0]) * displayW / cam[2],
    (projected.y - cam[1]) * displayH / cam[3],
  );
}

/// The sign anchors of [bundle] that the camera [cam] shows, in frame px.
List<TownDisplayRect> visibleRoomSigns({
  required TownRoomVisualBundle bundle,
  required List<int> cam,
  required int frameW,
  required int frameH,
}) {
  if (!bundle.is3dRoom) {
    return bundle.runtime.signRects(
      cam,
      frameW: frameW,
      frameH: frameH,
      onlyVisible: true,
    );
  }
  return [
    for (final anchor in bundle.layout.signAnchors)
      () {
        final picScaleX = bundle.pictureW / math.max(1, bundle.layout.sizeW);
        final picScaleY = bundle.pictureH / math.max(1, bundle.layout.sizeH);
        final sx = frameW / cam[2];
        final sy = frameH / cam[3];
        final x = (anchor.x * picScaleX - cam[0]) * sx;
        final y = (anchor.y * picScaleY - cam[1]) * sy;
        final w = anchor.w * picScaleX * sx;
        final h = anchor.h * picScaleY * sy;
        final visible =
            w > 0 &&
            h > 0 &&
            x + w > 0 &&
            x < frameW &&
            y + h > 0 &&
            y < frameH;
        return TownDisplayRect(
          id: anchor.id,
          textKey: anchor.textKey,
          x: x,
          y: y,
          w: w,
          h: h,
          visible: visible,
        );
      }(),
  ].where((r) => r.visible).toList();
}

/// The text signs to draw over the picture. The first worded anchor is left
/// out (the title plate names the room), quest anchors are skipped, and signs
/// under the top HUD are pushed down and stacked.
List<TownSignPlacement> placeRoomSigns({
  required List<TownDisplayRect> visibleSigns,
  required List<TownSignAnchor> anchors,
  required Map<String, String> signs,
  required double topHudClearPicY,
  required int frameH,
  int? frameW,
}) {
  String? promotedSignAnchorId;
  for (final anchor in anchors) {
    if (anchor.textKey.startsWith('quest_')) continue;
    final raw = signs[anchor.textKey]?.trim();
    if (raw != null && raw.isNotEmpty) {
      promotedSignAnchorId = anchor.id;
      break;
    }
  }
  const margin = 8.0;
  double clampW(double rawW) => frameW == null
      ? rawW
      : math.min(rawW, math.max(0.0, frameW - 2 * margin));
  double clampX(double rawX, double w) => frameW == null
      ? rawX
      : rawX.clamp(margin, math.max(margin, frameW - margin - w));

  final rawSigns = <TownSignPlacement>[
    for (final rect in visibleSigns)
      if (rect.id != promotedSignAnchorId &&
          !rect.textKey.startsWith('quest_') &&
          (signs[rect.textKey] ?? '').isNotEmpty)
        () {
          final w = clampW(rect.w);
          return TownSignPlacement(
            id: rect.id,
            text: signs[rect.textKey]!,
            x: clampX(rect.x, w),
            y: rect.y,
            w: w,
            h: rect.h,
          );
        }(),
  ];
  final signPlacements = <TownSignPlacement>[];
  if (topHudClearPicY > 0.0 && rawSigns.isNotEmpty) {
    rawSigns.sort((a, b) => a.y.compareTo(b.y));
    final maxBottomPicY = frameH * 0.42;
    double prevBottom = topHudClearPicY;
    for (final sign in rawSigns) {
      var nextY = sign.y;
      var nextH = sign.h;
      if (nextY < topHudClearPicY) {
        nextH = math.min(sign.h, 16.0);
        nextY = topHudClearPicY;
      }
      if (nextY < prevBottom && signPlacements.isNotEmpty) {
        nextH = math.min(nextH, 16.0);
        nextY = math.min(
          prevBottom + 2.0,
          math.max(topHudClearPicY, maxBottomPicY - nextH),
        );
      }
      prevBottom = math.max(prevBottom, nextY + nextH);
      signPlacements.add(
        TownSignPlacement(
          id: sign.id,
          text: sign.text,
          x: sign.x,
          y: nextY,
          w: sign.w,
          h: nextH,
        ),
      );
    }
  } else {
    signPlacements.addAll(rawSigns);
  }
  return signPlacements;
}
