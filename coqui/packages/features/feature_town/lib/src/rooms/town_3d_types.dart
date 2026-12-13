import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_floor_navigation.dart'
    show TownObstacleRect;
import 'package:feature_town/src/rooms/town_3d_projection.dart';
import 'package:feature_town/src/town_room_art.dart';

/// The four orthogonal isometric diorama corners a 3D room can be viewed from.
enum TownRoomCorner {
  /// Camera at +X, +Y looking into the North (-Y) and West (-X) walls.
  se(0.0),

  /// Camera at -X, +Y looking into the North (-Y) and East (+X) walls.
  sw(math.pi / 2),

  /// Camera at -X, -Y looking into the South (+Y) and East (+X) walls.
  nw(math.pi),

  /// Camera at +X, -Y looking into the South (+Y) and West (-X) walls.
  ne(3 * math.pi / 2);

  const TownRoomCorner(this.yaw);

  /// Camera rotation in radians passed to [Town3dProjection].
  final double yaw;

  /// Returns the corner rotated by [delta] quarter-turns.
  TownRoomCorner rotated(int delta) =>
      TownRoomCorner.values[((index + delta) % 4 + 4) % 4];
}

/// Bidirectional mapping between canonical 2D floor layout coordinates and 3D world meters.
final class Town3dFloorSpace {
  const Town3dFloorSpace({
    required this.minLx,
    required this.maxLx,
    required this.minLy,
    required this.maxLy,
    required this.minWx,
    required this.maxWx,
    required this.minWy,
    required this.maxWy,
  });

  final double minLx, maxLx, minLy, maxLy;
  final double minWx, maxWx, minWy, maxWy;

  /// Converts canonical layout floor coordinates `(lx, ly)` to world meters `(x, y)`.
  ({double x, double y}) toWorld(double lx, double ly) {
    final tx = (lx - minLx) / (maxLx - minLx);
    final ty = (ly - minLy) / (maxLy - minLy);
    return (x: minWx + tx * (maxWx - minWx), y: minWy + ty * (maxWy - minWy));
  }

  /// Converts world meters `(wx, wy)` back to canonical layout floor coordinates `(x, y)`.
  ({double x, double y}) toLayout(double wx, double wy) {
    final tx = (wx - minWx) / (maxWx - minWx);
    final ty = (wy - minWy) / (maxWy - minWy);
    return (x: minLx + tx * (maxLx - minLx), y: minLy + ty * (maxLy - minLy));
  }

  /// Builds a canonical-floor [TownObstacleRect] from 3D world-space bounds.
  TownObstacleRect obstacleRect(
    double minX,
    double minY,
    double maxX,
    double maxY,
    String id,
  ) {
    final tl = toLayout(minX, minY);
    final br = toLayout(maxX, maxY);
    return TownObstacleRect(
      left: math.min(tl.x, br.x),
      top: math.min(tl.y, br.y),
      right: math.max(tl.x, br.x),
      bottom: math.max(tl.y, br.y),
      id: id,
    );
  }
}

/// Interactive 3D bounding-box hit target in a baked corner view.
final class Town3dHitTarget {
  Town3dHitTarget({
    required this.id,
    required this.box,
    required this.worldCenter,
    this.touchAreaId,
    this.itemId,
    this.doorwayId,
    this.standPoint,
    double smallThreshold = 22.0,
  }) : isSmall =
           math.max(box.maxX - box.minX, box.maxY - box.minY) < smallThreshold;

  final String id;
  final String? touchAreaId;
  final String? itemId;
  final String? doorwayId;
  final Town3dProjectedBox box;
  final Town3dWorldPoint worldCenter;
  final TownPoint? standPoint;
  final bool isSmall;

  /// Clamped picture-space bounding rectangle covering [box] inside `[picW] x [picH]`.
  TownPicRect screenRect(int picW, int picH) {
    final maxW = math.max(1.0, picW.toDouble());
    final maxH = math.max(1.0, picH.toDouble());
    final x0 = box.minX.clamp(0.0, math.max(0.0, maxW - 1.0)).toDouble();
    final y0 = box.minY.clamp(0.0, math.max(0.0, maxH - 1.0)).toDouble();
    final x1 = box.maxX.clamp(x0 + 1.0, maxW).toDouble();
    final y1 = box.maxY.clamp(y0 + 1.0, maxH).toDouble();
    return (x: x0, y: y0, w: math.max(1.0, x1 - x0), h: math.max(1.0, y1 - y0));
  }
}
