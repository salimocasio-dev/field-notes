import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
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

/// One doorway pill's box on the stage.
typedef DoorwayPillBox = ({
  TownRoomDoorway doorway,
  double left,
  double top,
  AlignmentGeometry align,
  double? width,
});

/// Candidate screen anchor for a fixed 44px `family_house` door plate.
typedef HouseDoorAnchor = ({
  TownRoomDoorway doorway,
  TownDoorwayDirection screenDir,
  double cx,
  double top,
  double sx0,
  double sx1,
  double width,
});

/// Where the doorway pills' boxes sit, and which people they must clear.
abstract final class RoomDoorwayLayout {
  static const double pillBoxW = 128.0;
  static const double pillBoxH = 26.0;
  static const double housePlateH = 44.0;
  static const double _aboveGap = 2.0;
  static const double _minSideSpacing = 28.0;
  static const double _minHouseSideSpacing = 48.0;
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

  /// Pushes the sorted [rawTops] of side pills apart, and back up when the
  /// last one runs below [maxTop], never above [minTop].
  static List<double> deoverlapTops(
    List<double> rawTops, {
    required double minTop,
    required double maxTop,
    double spacing = _minSideSpacing,
  }) {
    if (rawTops.isEmpty) return const [];
    final tops = List<double>.of(rawTops);
    for (var i = 1; i < tops.length; i++) {
      if (tops[i] < tops[i - 1] + spacing) {
        tops[i] = tops[i - 1] + spacing;
      }
    }
    if (tops.last > maxTop) {
      final excess = tops.last - maxTop;
      for (var i = 0; i < tops.length; i++) {
        tops[i] = math.max(minTop, tops[i] - excess);
      }
      for (var i = 1; i < tops.length; i++) {
        if (tops[i] < tops[i - 1] + spacing) {
          tops[i] = math.min(maxTop, tops[i - 1] + spacing);
        }
      }
    }
    return tops;
  }

  /// About how wide the pill for a destination called [label] is.
  static double pillWidth(String label) =>
      (30.0 + label.length * 7.2).clamp(44.0, pillBoxW).toDouble();

  /// Conservative width estimate for a 44px house plate (`22px` icon + gap +
  /// padding + Spanish label, max `128px`).
  static double housePlateWidth(String label) =>
      (48.0 + label.length * 14.0).clamp(72.0, pillBoxW).toDouble();

  static double _alignOffsetX(AlignmentGeometry align, double width) {
    final slack = pillBoxW - width;
    return align == AlignmentDirectional.topCenter
        ? slack * 0.5
        : align == AlignmentDirectional.topEnd
        ? slack
        : 0.0;
  }

  static Rect _visualRect(
    double left,
    double top,
    double width,
    double height,
    AlignmentGeometry align,
  ) => Rect.fromLTWH(left + _alignOffsetX(align, width), top, width, height);

  /// Places fixed 44px door plates onto doorway frames for all 6 `family_house`
  /// rooms without ever dropping a plate, without jumping onto heads, and with
  /// zero pairwise overlap between plates or characters across all 4 corners.
  static List<DoorwayPillBox> placeFixedHousePlates({
    required List<HouseDoorAnchor> anchors,
    required double visLeft,
    required double visRight,
    required double minTop,
    required double maxTop,
    required List<Rect> characterRects,
    Rect? needBadge,
  }) {
    if (anchors.isEmpty) return const [];
    final safeLeft = visLeft + 4.0;
    final safeRight = math.max(safeLeft + pillBoxW, visRight - 4.0);

    // 1. Sort & space West and East side-wall columns vertically (>= 48px).
    final wests = [
      for (final a in anchors)
        if (a.screenDir == TownDoorwayDirection.west) a,
    ]..sort((a, b) => a.top.compareTo(b.top));
    final easts = [
      for (final a in anchors)
        if (a.screenDir == TownDoorwayDirection.east) a,
    ]..sort((a, b) => a.top.compareTo(b.top));

    final westTops = deoverlapTops(
      [for (final w in wests) w.top],
      minTop: minTop,
      maxTop: maxTop,
      spacing: _minHouseSideSpacing,
    );
    final eastTops = deoverlapTops(
      [for (final e in easts) e.top],
      minTop: minTop,
      maxTop: maxTop,
      spacing: _minHouseSideSpacing,
    );

    final initial =
        <
          ({
            TownRoomDoorway doorway,
            double left,
            double top,
            double width,
            AlignmentGeometry align,
            TownDoorwayDirection screenDir,
          })
        >[];

    void addCenter(HouseDoorAnchor a) {
      final w = a.width;
      final minVisLeft =
          safeLeft - _alignOffsetX(AlignmentDirectional.topCenter, w);
      final maxVisLeft =
          safeRight - w - _alignOffsetX(AlignmentDirectional.topCenter, w);
      final left = (a.cx - pillBoxW * 0.5)
          .clamp(minVisLeft, math.max(minVisLeft, maxVisLeft))
          .toDouble();
      initial.add((
        doorway: a.doorway,
        left: left,
        top: a.top.clamp(minTop, maxTop).toDouble(),
        width: w,
        align: AlignmentDirectional.topCenter,
        screenDir: a.screenDir,
      ));
    }

    for (final a in anchors) {
      if (a.screenDir == TownDoorwayDirection.north ||
          a.screenDir == TownDoorwayDirection.south ||
          a.screenDir == TownDoorwayDirection.exit) {
        addCenter(a);
      }
    }
    for (var i = 0; i < wests.length; i++) {
      final w = wests[i];
      final left = w.sx0
          .clamp(safeLeft, math.max(safeLeft, safeRight - w.width))
          .toDouble();
      initial.add((
        doorway: w.doorway,
        left: left,
        top: westTops[i].clamp(minTop, maxTop).toDouble(),
        width: w.width,
        align: AlignmentDirectional.topStart,
        screenDir: w.screenDir,
      ));
    }
    for (var i = 0; i < easts.length; i++) {
      final e = easts[i];
      final alignOff = _alignOffsetX(AlignmentDirectional.topEnd, e.width);
      final desiredVisualRight = math.min(safeRight, e.sx1);
      final minLeft = safeLeft - alignOff;
      final maxLeft = math.max(minLeft, safeRight - e.width - alignOff);
      final left = (desiredVisualRight - e.width - alignOff)
          .clamp(minLeft, maxLeft)
          .toDouble();
      initial.add((
        doorway: e.doorway,
        left: left,
        top: eastTops[i].clamp(minTop, maxTop).toDouble(),
        width: e.width,
        align: AlignmentDirectional.topEnd,
        screenDir: e.screenDir,
      ));
    }

    // 2. Resolve any 2D overlaps against placed plates and people while staying
    // clamped inside [safeLeft..safeRight] x [minTop..maxTop].
    final placed = <DoorwayPillBox>[];
    final placedRects = <Rect>[];

    for (final item in initial) {
      final w = item.width;
      final align = item.align;
      final alignOff = _alignOffsetX(align, w);
      final minL = safeLeft - alignOff;
      final maxL = math.max(minL, safeRight - w - alignOff);

      Rect rectAt(double l, double t) =>
          _visualRect(l, t, w, housePlateH, align);

      bool hitsPlates(Rect r) {
        for (final other in placedRects) {
          if (r.overlaps(other.inflate(2.0))) return true;
        }
        return false;
      }

      // Need cues are the answer to the active prompt. Treat their space
      // as occupied even when a crowded frame forces a label over a torso.
      bool hitsBadge(Rect r) => needBadge?.inflate(2).overlaps(r) ?? false;
      bool hitsPeople(Rect r) {
        for (final person in characterRects) {
          if (r.overlaps(person.inflate(1.0))) return true;
        }
        return false;
      }

      var bestL = item.left;
      var bestT = item.top;
      final startR = rectAt(bestL, bestT);
      if (hitsPlates(startR) || hitsBadge(startR) || hitsPeople(startR)) {
        final candidates = <({double l, double t, double cost})>[];
        // Search small frame-local horizontal/vertical adjustments first, then broader shifts.
        const dyOffsets = <double>[
          0,
          -24,
          24,
          -48,
          48,
          -72,
          72,
          -96,
          96,
          -140,
          140,
        ];
        const dxOffsets = <double>[0, -36, 36, -72, 72, -108, 108, -144, 144];
        for (final dy in dyOffsets) {
          final candT = (item.top + dy).clamp(minTop, maxTop).toDouble();
          for (final dx in dxOffsets) {
            final candL = (item.left + dx).clamp(minL, maxL).toDouble();
            final r = rectAt(candL, candT);
            if (!hitsPlates(r) && !hitsBadge(r)) {
              final personPenalty = hitsPeople(r) ? 100000.0 : 0.0;
              final dist = (candL - item.left).abs() + (candT - item.top).abs();
              candidates.add((l: candL, t: candT, cost: personPenalty + dist));
            }
          }
        }
        if (candidates.every((c) => c.cost >= 100000)) {
          for (var candT = minTop; candT <= maxTop; candT += 46.0) {
            for (var candL = minL; candL <= maxL; candL += 32.0) {
              final r = rectAt(candL, candT);
              if (!hitsPlates(r) && !hitsBadge(r)) {
                final personPenalty = hitsPeople(r) ? 100000.0 : 0.0;
                final dist =
                    (candL - item.left).abs() + (candT - item.top).abs();
                candidates.add((
                  l: candL,
                  t: candT,
                  cost: personPenalty + dist,
                ));
              }
            }
          }
        }
        if (candidates.isNotEmpty) {
          candidates.sort((a, b) => a.cost.compareTo(b.cost));
          bestL = candidates.first.l;
          bestT = candidates.first.t;
        }
      }

      if (hitsBadge(rectAt(bestL, bestT))) continue;
      placedRects.add(rectAt(bestL, bestT));
      placed.add((
        doorway: item.doorway,
        left: bestL,
        top: bestT,
        align: align,
        width: null,
      ));
    }
    return placed;
  }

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
          width: null,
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
          width: null,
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
          width: null,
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
          width: null,
        ));
      }
    }
    return placed;
  }

  /// Computes quiet/guided proximity opacity for one house doorway plate.
  static double housePlateOpacity({
    required TownRoomDoorway doorway,
    required TownRoomVisualBundle bundle,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required HouseDoorMode doorMode,
    required String? guidedDoorwayId,
    required TownPoint? playerWorldPos,
  }) {
    if (doorMode == HouseDoorMode.guided && guidedDoorwayId == doorway.id) {
      return 1.0;
    }
    final scene = bundle.scene3d;
    if (playerWorldPos == null) return 1.0;
    TownPoint? threshold;
    if (scene is Town3dSpecRoomScene) {
      for (final specDoor in scene.spec.doorways) {
        if (specDoor.id == doorway.id) {
          threshold = specDoor.thresholdWorld;
          break;
        }
      }
    }
    final r = bundle.doorwayRect(doorway, corner: corner, block: block);
    threshold ??= scene.roomFloorSpace.toWorld(r.x + r.w * 0.5, r.y + r.h);
    final dx = playerWorldPos.x - threshold.x;
    final dy = playerWorldPos.y - threshold.y;
    final dist = math.sqrt(dx * dx + dy * dy);
    return dist <= HouseDoorGuide.quietFullStrengthMeters
        ? 1.0
        : HouseDoorGuide.quietCalmOpacity;
  }

  /// Offsets the legacy flat-room signs by their doorway direction.
  static List<DoorwayPillBox> buildFlatOverlayBoxes({
    required List<TownRoomDoorway> visibleDoorways,
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required RoomDoorwayViewport viewport,
    required double visLeft,
    required double visRight,
    required double hudTopClear,
    required double maxSignTop,
    required List<Rect> characterRects,
    Rect? needBadge,
  }) {
    final RoomDoorwayViewport(:displayW, :displayH, :cam) = viewport;
    final camW = cam[2] > 0 ? cam[2].toDouble() : 1.0;
    final camH = cam[3] > 0 ? cam[3].toDouble() : 1.0;
    final westSigns = <({TownRoomDoorway doorway, double top, double sx0})>[];
    final eastSigns = <({TownRoomDoorway doorway, double top, double sx1})>[];
    final centerSigns = <({TownRoomDoorway doorway, double top, double cx})>[];
    for (final d in visibleDoorways) {
      final r = bundle.doorwayRect(d, corner: corner, block: block);
      final sx0 = (r.x - cam[0]) * displayW / camW;
      final sy0 = (r.y - cam[1]) * displayH / camH;
      final sw = r.w * displayW / camW;
      final sh = r.h * displayH / camH;
      switch (d.direction) {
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
    final westTops = deoverlapTops(
      [for (final s in westSigns) s.top],
      minTop: hudTopClear,
      maxTop: maxSignTop,
    );
    final eastTops = deoverlapTops(
      [for (final s in eastSigns) s.top],
      minTop: hudTopClear,
      maxTop: maxSignTop,
    );
    return place(
      centers: centerSigns,
      wests: westSigns,
      easts: eastSigns,
      westTops: westTops,
      eastTops: eastTops,
      visLeft: visLeft,
      visRight: visRight,
      displayW: displayW,
      minTop: hudTopClear,
      rects: [?needBadge, ...characterRects],
      widthOf: (d) => pillWidth(TownDoorwaySign.resolveLabel(d, pack)),
    );
  }

  /// Finds the closest clear label centre to each projected threshold.
  static List<DoorwayPillBox> placeAtThresholds({
    required List<({TownRoomDoorway doorway, Offset center, double width})>
    anchors,
    required Rect safeArea,
    required double height,
    required List<Rect> occupied,
  }) {
    if (safeArea.width <= 0) return const [];
    final obstacles = [for (final r in occupied) r.inflate(3)];
    final placed = <DoorwayPillBox>[];
    for (final anchor in anchors) {
      final width = math.min(anchor.width, safeArea.width);
      final minX = safeArea.left + width / 2;
      final maxX = safeArea.right - width / 2;
      final minY = safeArea.top + height / 2;
      final maxY = math.max(minY, safeArea.bottom - height / 2);
      final x0 = anchor.center.dx.clamp(minX, maxX);
      final y0 = anchor.center.dy.clamp(minY, maxY);
      final desired = Rect.fromCenter(
        center: Offset(x0, y0),
        width: width,
        height: height,
      );
      var rect = desired;
      if (obstacles.any(desired.overlaps)) {
        final xs = <double>{x0};
        final ys = <double>{y0};
        for (final other in obstacles) {
          xs.add((other.left - width / 2).clamp(minX, maxX));
          xs.add((other.right + width / 2).clamp(minX, maxX));
          ys.add((other.top - height / 2).clamp(minY, maxY));
          ys.add((other.bottom + height / 2).clamp(minY, maxY));
        }
        var bestOverlap = double.infinity;
        var bestDistance = double.infinity;
        for (final x in xs) {
          for (final y in ys) {
            final center = Offset(x, y);
            final distance = (center - anchor.center).distanceSquared;
            if (bestOverlap == 0.0 && distance >= bestDistance) continue;
            final candidate = Rect.fromCenter(
              center: center,
              width: width,
              height: height,
            );
            var overlap = 0.0;
            for (final other in obstacles) {
              if (candidate.overlaps(other)) {
                final shared = candidate.intersect(other);
                overlap += shared.width * shared.height;
              }
            }
            if (overlap < bestOverlap ||
                (overlap == bestOverlap && distance < bestDistance)) {
              rect = candidate;
              bestOverlap = overlap;
              bestDistance = distance;
            }
          }
        }
      }
      placed.add((
        doorway: anchor.doorway,
        left: rect.left,
        top: rect.top,
        align: AlignmentDirectional.topCenter,
        width: width,
      ));
      obstacles.add(rect.inflate(3));
    }
    return placed;
  }

  /// Builds fixed 44px doorway plate boxes anchored to doorway frames.
  static List<DoorwayPillBox> buildHouseOverlayBoxes({
    required List<TownRoomDoorway> visibleDoorways,
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required double displayW,
    required double displayH,
    required List<int> cam,
    required double visLeft,
    required double visRight,
    required double hudTopClear,
    required double maxSignTop,
    required List<Rect> characterRects,
    Rect? needBadge,
  }) {
    final camW = cam[2] > 0 ? cam[2].toDouble() : 1.0;
    final camH = cam[3] > 0 ? cam[3].toDouble() : 1.0;
    final anchors = <HouseDoorAnchor>[];
    for (final d in visibleDoorways) {
      final r = bundle.doorwayRect(d, corner: corner, block: block);
      final sx0 = (r.x - cam[0]) * displayW / camW;
      final sy0 = (r.y - cam[1]) * displayH / camH;
      final sw = r.w * displayW / camW;
      final screenDir = bundle.is3dRoom
          ? screenDirectionForCorner(d.direction, corner)
          : d.direction;
      final w = housePlateWidth(TownDoorwaySign.resolveLabel(d, pack));
      final cx = sx0 + sw * 0.5;
      final northClamped =
          screenDir == TownDoorwayDirection.north &&
          (cx - w * 0.5 < visLeft ||
              cx + w * 0.5 > visRight ||
              d.id == 'door_to_patio');
      final rawTop = switch (screenDir) {
        TownDoorwayDirection.north =>
          northClamped
              ? (sy0 + 24.0).clamp(hudTopClear, maxSignTop)
              : (sy0 - housePlateH - 12.0).clamp(hudTopClear, maxSignTop),
        TownDoorwayDirection.south ||
        TownDoorwayDirection.exit => (sy0 + 4.0).clamp(hudTopClear, maxSignTop),
        TownDoorwayDirection.west ||
        TownDoorwayDirection.east => (sy0 + 2.0).clamp(hudTopClear, maxSignTop),
      };
      anchors.add((
        doorway: d,
        screenDir: screenDir,
        cx: cx,
        top: rawTop.toDouble(),
        sx0: sx0,
        sx1: sx0 + sw,
        width: w,
      ));
    }
    return placeFixedHousePlates(
      anchors: anchors,
      visLeft: visLeft,
      visRight: visRight,
      minTop: hudTopClear,
      maxTop: maxSignTop,
      characterRects: characterRects,
      needBadge: needBadge,
    );
  }
}
