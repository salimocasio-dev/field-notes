import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:material_ui/material_ui.dart';

/// One doorway pill's box on the stage.
typedef DoorwayPillBox = ({
  TownRoomDoorway doorway,
  double left,
  double top,
  AlignmentGeometry align,
});

/// Where the doorway pills' boxes sit, and which people they must clear.
abstract final class RoomDoorwayLayout {
  static const double pillBoxW = 128.0;
  static const double pillBoxH = 26.0;
  static const double _aboveGap = 2.0;
  static const double _minSideSpacing = 28.0;

  /// Pushes the sorted [rawTops] of side pills apart, and back up when the
  /// last one runs below [maxTop], never above [minTop].
  static List<double> deoverlapTops(
    List<double> rawTops, {
    required double minTop,
    required double maxTop,
  }) {
    if (rawTops.isEmpty) return const [];
    final tops = List<double>.of(rawTops);
    for (var i = 1; i < tops.length; i++) {
      if (tops[i] < tops[i - 1] + _minSideSpacing) {
        tops[i] = tops[i - 1] + _minSideSpacing;
      }
    }
    if (tops.last > maxTop) {
      final excess = tops.last - maxTop;
      for (var i = 0; i < tops.length; i++) {
        tops[i] = math.max(minTop, tops[i] - excess);
      }
      for (var i = 1; i < tops.length; i++) {
        if (tops[i] < tops[i - 1] + _minSideSpacing) {
          tops[i] = math.min(maxTop, tops[i - 1] + _minSideSpacing);
        }
      }
    }
    return tops;
  }

  /// About how wide the pill for a destination called [label] is.
  static double pillWidth(String label) =>
      (30.0 + label.length * 7.2).clamp(44.0, pillBoxW).toDouble();

  /// The top a pill that is [width] wide, in a box starting at [left] and
  /// holding it by [align], may have so it covers no one in [rects]: [top]
  /// when it already does not, else resting on the head of whoever it
  /// covered. Null when that would reach above [minTop].
  static double? clearOfCharacters({
    required double left,
    required double top,
    required double minTop,
    required List<Rect> rects,
    double width = pillBoxW,
    AlignmentGeometry align = AlignmentDirectional.topStart,
  }) {
    final slack = pillBoxW - width;
    final dx = align == AlignmentDirectional.topCenter
        ? slack / 2
        : align == AlignmentDirectional.topEnd
        ? slack
        : 0.0;
    var y = top;
    for (var pass = 0; pass <= rects.length; pass++) {
      final box = Rect.fromLTWH(left + dx, y, width, pillBoxH);
      Rect? hit;
      for (final r in rects) {
        if (box.overlaps(r)) {
          hit = r;
          break;
        }
      }
      if (hit == null) return y;
      y = hit.top - pillBoxH - _aboveGap;
      if (y < minTop) return null;
    }
    return null;
  }

  /// The boxes of the pills at the middle, start and end sides, each moved
  /// clear of [rects]; a pill that cannot be is left out.
  static List<DoorwayPillBox> place({
    required List<({TownRoomDoorway doorway, double top, double cx})> centers,
    required List<({TownRoomDoorway doorway, double top, double sx0})> wests,
    required List<({TownRoomDoorway doorway, double top, double sx1})> easts,
    required List<double> westTops,
    required List<double> eastTops,
    required double visLeft,
    required double visRight,
    required double displayW,
    required double minTop,
    required List<Rect> rects,
    required double Function(TownRoomDoorway doorway) widthOf,
  }) {
    final halfW = pillBoxW * 0.5;
    final raw = <DoorwayPillBox>[
      for (final s in centers)
        (
          doorway: s.doorway,
          left:
              s.cx.clamp(
                visLeft + halfW + 6.0,
                math.max(visLeft + halfW + 6.0, visRight - halfW - 6.0),
              ) -
              halfW,
          top: s.top,
          align: AlignmentDirectional.topCenter,
        ),
      for (var i = 0; i < wests.length; i++)
        (
          doorway: wests[i].doorway,
          left: math
              .max(visLeft + 6.0, wests[i].sx0)
              .clamp(
                visLeft + 6.0,
                math.max(visLeft + 6.0, visRight - pillBoxW - 6.0),
              )
              .toDouble(),
          top: westTops[i],
          align: AlignmentDirectional.topStart,
        ),
      for (var i = 0; i < easts.length; i++)
        (
          doorway: easts[i].doorway,
          left:
              displayW -
              math
                  .max(displayW - visRight + 6.0, displayW - easts[i].sx1)
                  .clamp(
                    displayW - visRight + 6.0,
                    math.max(
                      displayW - visRight + 6.0,
                      displayW - visLeft - pillBoxW - 6.0,
                    ),
                  )
                  .toDouble() -
              pillBoxW,
          top: eastTops[i],
          align: AlignmentDirectional.topEnd,
        ),
    ];
    final placed = <DoorwayPillBox>[];
    for (final box in raw) {
      final top = clearOfCharacters(
        left: box.left,
        top: box.top,
        minTop: minTop,
        rects: rects,
        width: widthOf(box.doorway),
        align: box.align,
      );
      if (top != null) {
        placed.add((
          doorway: box.doorway,
          left: box.left,
          top: top,
          align: box.align,
        ));
      }
    }
    return placed;
  }
}
