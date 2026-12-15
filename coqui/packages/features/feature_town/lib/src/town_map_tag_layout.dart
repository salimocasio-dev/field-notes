import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Input building metadata for two-pass Town Map overlay placement.
typedef MapBuildingLayoutInput = ({
  String buildingId,
  Rect footprint,
  double chipWidth,
  bool isOpen,
  bool isCurrent,
  bool hasNeed,
  bool hasPlan,
  bool showLockedTag,
});

/// Placed need badge, plan mark, and tag coordinates in map-stage pixels.
typedef MapBuildingLayoutResult = ({
  Rect? needBadgeRect,
  Rect? planRect,
  Rect? tagChipRect,
});

/// Pure two-pass de-overlapped placement for Town Map need badges, plan
/// indicators, and [NocheTag] place names.
abstract final class TownMapTagLayout {
  static const double planSize = 20.0;
  static const double _clearance = NocheSize.grid;

  /// Measures the exact chip width (32 px pill inside [NocheTag]) for a map
  /// place name, either text-only (open) or with a padlock icon (locked).
  static double measureChipWidth(
    String label, {
    required String script,
    required Locale locale,
    required TextDirection textDirection,
    required bool locked,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: NocheType.forScript(NocheType.buttonStrong, script),
      ),
      maxLines: 1,
      textDirection: textDirection,
      locale: locale,
    )..layout();
    final pad = locked ? 44.0 : 24.0;
    return (painter.width.ceilToDouble() + pad)
        .clamp(NocheSize.chipHeight, NocheTag.maxChipWidth)
        .toDouble();
  }

  /// Places need badges and plan marks in pass 1, then places open + revealed
  /// locked tags (current place first) in pass 2 with >= 8 px clearance.
  static Map<String, MapBuildingLayoutResult> place({
    required List<MapBuildingLayoutInput> items,
    required double minX,
    required double maxX,
    required double minY,
    required double maxY,
    required TextDirection dir,
  }) {
    final safeMaxX = math.max(minX + NocheSize.touch, maxX);
    final safeMaxY = math.max(minY + NocheSize.touch, maxY);

    double clampX(double x, double w) {
      final hi = math.max(minX, safeMaxX - w);
      return x.clamp(minX, hi).toDouble();
    }

    double clampY(double y, double h) {
      final hi = math.max(minY, safeMaxY - h);
      return y.clamp(minY, hi).toDouble();
    }

    final needRects = <String, Rect>{};
    final planRects = <String, Rect>{};
    final obstacles = <Rect>[];

    // Pass 1: place all open buildings' need badges and plan marks.
    for (final item in items) {
      if (!item.isOpen) continue;
      final fp = item.footprint;
      if (item.hasNeed) {
        final r = Rect.fromLTWH(
          clampX(fp.right - 24.0, NocheSize.touch),
          clampY(fp.top - 16.0, NocheSize.touch),
          NocheSize.touch,
          NocheSize.touch,
        );
        needRects[item.buildingId] = r;
        obstacles.add(r);
      }
      if (item.hasPlan) {
        final r = Rect.fromLTWH(
          clampX(fp.left - 4.0, planSize),
          clampY(fp.top - 4.0, planSize),
          planSize,
          planSize,
        );
        planRects[item.buildingId] = r;
        obstacles.add(r);
      }
    }

    // Pass 2: place tags for open places (current place first) + any active
    // temporary locked tag.
    final tagItems = [
      for (final item in items)
        if (item.isOpen || item.showLockedTag) item,
    ];
    tagItems.sort((a, b) {
      if (a.isCurrent != b.isCurrent) return a.isCurrent ? -1 : 1;
      if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
      return 0;
    });

    bool isClear(Rect candidate) {
      for (final o in obstacles) {
        if (o.inflate(_clearance).overlaps(candidate)) return false;
      }
      return true;
    }

    double overlapArea(Rect candidate) {
      var area = 0.0;
      for (final o in obstacles) {
        final padded = o.inflate(_clearance);
        if (padded.overlaps(candidate)) {
          final inter = padded.intersect(candidate);
          area += inter.width * inter.height;
        }
      }
      return area;
    }

    final tagRects = <String, Rect>{};
    for (final item in tagItems) {
      final fp = item.footprint;
      final w = math.min(item.chipWidth, safeMaxX - minX);
      const h = NocheSize.chipHeight;
      final underX = fp.center.dx - w * 0.5;
      final underY = fp.bottom + 4.0;
      final aboveY = fp.top - 4.0 - h;
      final endX = dir == TextDirection.ltr
          ? fp.right + 4.0
          : fp.left - 4.0 - w;
      final startX = dir == TextDirection.ltr
          ? fp.left - 4.0 - w
          : fp.right + 4.0;
      final midY = fp.center.dy - h * 0.5;

      Rect cand(double x, double y) =>
          Rect.fromLTWH(clampX(x, w), clampY(y, h), w, h);

      Rect? tryHorizontalSlide(double baseX, double y) {
        final center = cand(baseX, y);
        if (isClear(center)) return center;
        final maxSlide = w * 0.5;
        for (var dx = 4.0; dx <= maxSlide + 0.01; dx += 4.0) {
          final right = cand(baseX + dx, y);
          if (isClear(right)) return right;
          final left = cand(baseX - dx, y);
          if (isClear(left)) return left;
        }
        return null;
      }

      Rect? tryVerticalSlide(double x, double baseY) {
        final center = cand(x, baseY);
        if (isClear(center)) return center;
        for (final dy in const [-12.0, 12.0, -24.0, 24.0]) {
          final c = cand(x, baseY + dy);
          if (isClear(c)) return c;
        }
        return null;
      }

      Rect? picked =
          tryHorizontalSlide(underX, underY) ??
          tryHorizontalSlide(underX, aboveY) ??
          tryVerticalSlide(endX, midY) ??
          tryVerticalSlide(startX, midY);

      if (picked == null) {
        final ideal = cand(underX, underY).center;
        var bestOverlap = double.infinity;
        var bestDistSq = double.infinity;
        final xs = <double>{
          clampX(underX, w),
          clampX(endX, w),
          clampX(startX, w),
          for (final o in obstacles) ...[
            clampX(o.left - _clearance - w, w),
            clampX(o.right + _clearance, w),
          ],
          for (var x = minX; x <= safeMaxX - w + 0.01; x += 16.0) clampX(x, w),
        };
        final ys = <double>{
          clampY(underY, h),
          clampY(aboveY, h),
          clampY(midY, h),
          for (final o in obstacles) ...[
            clampY(o.top - _clearance - h, h),
            clampY(o.bottom + _clearance, h),
          ],
          for (var y = minY; y <= safeMaxY - h + 0.01; y += 14.0) clampY(y, h),
        };
        for (final y in ys) {
          for (final x in xs) {
            final c = Rect.fromLTWH(x, y, w, h);
            final ov = overlapArea(c);
            final d2 = (c.center - ideal).distanceSquared;
            if (ov < bestOverlap || (ov == bestOverlap && d2 < bestDistSq)) {
              bestOverlap = ov;
              bestDistSq = d2;
              picked = c;
            }
          }
        }
      }

      final chosen = picked ?? cand(underX, underY);
      tagRects[item.buildingId] = chosen;
      obstacles.add(chosen);
    }

    return {
      for (final item in items)
        item.buildingId: (
          needBadgeRect: needRects[item.buildingId],
          planRect: planRects[item.buildingId],
          tagChipRect: tagRects[item.buildingId],
        ),
    };
  }
}
