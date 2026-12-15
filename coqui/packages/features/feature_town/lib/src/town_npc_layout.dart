import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// A frame's floor reservations and projected silhouettes, independent of
/// the order in which gestures are painted.
class TownNpcLayout {
  TownNpcLayout(this.bundle, this.bake3d, TownPoint player)
    : placedActors = [player];
  final TownRoomVisualBundle bundle;
  final Town3dCornerBake? bake3d;
  final List<TownPoint> placedActors;
  final placedHitRects = <TownPicRect>[];
  final spots = <String, TownPoint>{};
  final bodies = <String, TownPicRect>{};

  /// Project the pillow end and bed centre through the selected camera.
  static bool headOnLeft(Town3dCornerBake bake, Town3dSeatSpec seat) =>
      bake.projectWorld(seat.wx, seat.wy - .6, seat.seatZ).x <
      bake.projectWorld(seat.wx, seat.wy, seat.seatZ).x;

  /// Whether two floor points stand far enough apart that their bodies do
  /// not stack on screen.
  static bool floorSeparated(TownPoint a, TownPoint b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    if (dx * dx + dy * dy < 28.0 * 28.0) return false;
    if (dy.abs() < 18.0 && dx.abs() < 34.0) return false;
    return true;
  }

  /// Floor offsets, nearest first, tried when an actor must stand aside.
  static const separationOffsets = <(double, double)>[
    (38, 0),
    (-38, 0),
    (46, 0),
    (-46, 0),
    (38, 22),
    (-38, 22),
    (38, -22),
    (-38, -22),
    (0, 30),
    (0, -30),
    (56, 0),
    (-56, 0),
    (44, 32),
    (-44, 32),
    (44, -32),
    (-44, -32),
    (70, 0),
    (-70, 0),
    (0, 44),
    (0, -44),
  ];

  TownPoint reserve(
    TownPoint initialSpot,
    double hitW,
    double hitH, {
    required bool fixed,
  }) {
    TownPicRect hitRectFor(double cx, double cy, double w, double h) => (
      x: (cx - w / 2).clamp(0.0, bundle.pictureW - w),
      y: (cy - h + 2).clamp(0.0, bundle.pictureH - h),
      w: w,
      h: h,
    );
    bool rectsOverlap(TownPicRect a, TownPicRect b) =>
        a.x < b.x + b.w &&
        a.x + a.w > b.x &&
        a.y < b.y + b.h &&
        a.y + a.h > b.y;

    bool isSpotSeparated(double cx, double cy, double w, double h) {
      for (final other in placedActors) {
        if (!floorSeparated((x: cx, y: cy), other)) return false;
      }
      final candPos = bake3d?.projectFloor(cx, cy);
      final candRect = hitRectFor(candPos?.x ?? cx, candPos?.y ?? cy, w, h);
      for (final r in placedHitRects) {
        if (rectsOverlap(candRect, r)) return false;
      }
      return true;
    }

    var spot = initialSpot;
    if (!fixed && !isSpotSeparated(spot.x, spot.y, hitW, hitH)) {
      ({double x, double y})? bestSpot;
      var bestDistSq = double.infinity;
      for (final offset in separationOffsets) {
        final cand = bundle.runtime.clampToWalkable(
          initialSpot.x + offset.$1,
          initialSpot.y + offset.$2,
        );
        if (!bundle.runtime.isSegmentWalkable(initialSpot, cand)) continue;
        if (bundle.is3dRoom && bundle.scene3d.isDisfavoredApproachPoint(cand)) {
          continue;
        }
        if (!isSpotSeparated(cand.x, cand.y, hitW, hitH)) continue;
        final dx = cand.x - initialSpot.x;
        final dy = cand.y - initialSpot.y;
        final distSq = dx * dx + dy * dy;
        if (distSq < bestDistSq) {
          bestDistSq = distSq;
          bestSpot = cand;
        }
      }
      if (bestSpot != null) {
        spot = bestSpot;
      }
    }

    return spot;
  }
}
