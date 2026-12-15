import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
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

/// One doorway tag's positioned slot in stage LTR coordinates.
typedef DoorwayTagSlot = ({
  TownRoomDoorway doorway,
  NocheTagState state,
  NocheTagGrow growToward,
  double slotLeft,
  double slotTop,
  double slotWidth,
});

/// Input anchor for one doorway tag before de-overlap and direction choice.
typedef DoorwayTagAnchor = ({
  TownRoomDoorway doorway,
  Offset threshold,
  NocheTagState state,
  TownDoorwayDirection screenDir,
  double openChipWidth,
});

enum _OpenDir { right, left, center }

/// Pure threshold-centred placement and entry-suppression helpers for doorway
/// [NocheTag]s.
abstract final class RoomDoorwayLayout {
  static const double _minTouchPitch = NocheSize.touch + NocheSize.grid;
  static const int _maxChipWidthCacheEntries = 256;
  static final Map<(String, String), double> _chipWidthCache = {};

  static const List<double> _propUpwardNudgeOffsets = [
    -16.0,
    -24.0,
    -32.0,
    -40.0,
    -48.0,
    -56.0,
    -64.0,
    -72.0,
  ];
  static const List<double> _propDownwardNudgeOffsets = [
    16.0,
    24.0,
    32.0,
    40.0,
    48.0,
    56.0,
    64.0,
  ];
  static const List<double> _xSearchOffsets = [
    0,
    -16,
    16,
    -32,
    32,
    -48,
    48,
    -72,
    72,
    -96,
    96,
    -128,
    128,
  ];
  static const List<double> _ySearchOffsets = [
    0,
    -16,
    -24,
    -32,
    -40,
    -48,
    -56,
    -64,
    -72,
    -96,
    -128,
    16,
    24,
    32,
    48,
    72,
    96,
    128,
  ];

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

  /// World-space threshold point (in meters) for [doorway] in [bundle].
  static TownPoint thresholdWorld(
    TownRoomVisualBundle bundle,
    TownRoomDoorway doorway,
  ) {
    final scene = bundle.scene3d;
    if (scene is Town3dSpecRoomScene) {
      for (final specDoor in scene.spec.doorways) {
        if (specDoor.id == doorway.id) {
          return specDoor.thresholdWorld;
        }
      }
    }
    final th = bundle.doorwayThresholdPoint(doorway);
    return scene.roomFloorSpace.toWorld(th.x, th.y);
  }

  /// Records any doorways within 1.5 m of the kid's entry spawn so they stay
  /// at `rest` until the kid leaves their 1.5 m circle once.
  static void initEntrySuppression(
    RoomSession session,
    TownRoomVisualBundle bundle,
    TownPoint playerLayoutPos,
  ) {
    session.tappedDoorwayId = null;
    session.clearLockedDoorway();
    session.entrySuppressedDoorwayIds.clear();
    final pw = bundle.scene3d.roomFloorSpace.toWorld(
      playerLayoutPos.x,
      playerLayoutPos.y,
    );
    const maxSq =
        HouseDoorGuide.quietFullStrengthMeters *
        HouseDoorGuide.quietFullStrengthMeters;
    for (final d in bundle.layout.doorways) {
      final tw = thresholdWorld(bundle, d);
      final dx = pw.x - tw.x;
      final dy = pw.y - tw.y;
      if (dx * dx + dy * dy <= maxSq) {
        session.entrySuppressedDoorwayIds.add(d.id);
      }
    }
  }

  /// Removes any entry-suppressed doorway once the kid walks outside its 1.5 m
  /// threshold circle.
  static void updateEntrySuppression(
    RoomSession session,
    TownRoomVisualBundle bundle,
    TownPoint playerLayoutPos,
  ) {
    if (session.entrySuppressedDoorwayIds.isEmpty) return;
    final pw = bundle.scene3d.roomFloorSpace.toWorld(
      playerLayoutPos.x,
      playerLayoutPos.y,
    );
    const maxSq =
        HouseDoorGuide.quietFullStrengthMeters *
        HouseDoorGuide.quietFullStrengthMeters;
    session.entrySuppressedDoorwayIds.removeWhere((id) {
      for (final d in bundle.layout.doorways) {
        if (d.id != id) continue;
        final tw = thresholdWorld(bundle, d);
        final dx = pw.x - tw.x;
        final dy = pw.y - tw.y;
        return dx * dx + dy * dy > maxSq;
      }
      return true;
    });
  }

  /// Measures the exact open chip width (32 px pill inside [NocheTag]) for
  /// [label] with an icon.
  static double measureChipWidth(
    String label, {
    required String script,
    required Locale locale,
    required TextDirection textDirection,
  }) {
    final key = (label, script);
    final cached = _chipWidthCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: NocheType.forScript(NocheType.buttonStrong, script),
      ),
      maxLines: 1,
      textDirection: textDirection,
      locale: locale,
    )..layout();
    final width = (painter.width.ceilToDouble() + 44.0)
        .clamp(NocheSize.chipHeight, NocheTag.maxChipWidth)
        .toDouble();
    if (_chipWidthCache.length >= _maxChipWidthCacheEntries) {
      _chipWidthCache.clear();
    }
    _chipWidthCache[key] = width;
    return width;
  }

  /// Places threshold-centred doorway tags so every 48x48 touch box stays
  /// inside the visible safe area with >= 8 px between pairs, nudging
  /// vertically along the door panel only when a rect in [propCenters]
  /// overlaps the resting threshold touch box, and every open (`named`/`next`)
  /// chip opens toward the room's inside without covering any rect in
  /// [characterRects], [avoidRects], or [propCenters], or leaving the safe area.
  static List<DoorwayTagSlot> placeDoorTags({
    required List<DoorwayTagAnchor> anchors,
    required double visLeft,
    required double visRight,
    required double visTop,
    required double visBottom,
    required double hudTopClear,
    required double bottomClear,
    required TextDirection dir,
    required List<Rect> characterRects,
    List<Rect> avoidRects = const [],
    List<Rect> propCenters = const [],
  }) {
    if (anchors.isEmpty) return const [];
    final safeLeft = visLeft + NocheSize.grid;
    final safeRight = math.max(
      safeLeft + NocheSize.touch,
      visRight - NocheSize.grid,
    );
    final safeTop = math.max(visTop + NocheSize.grid, hudTopClear);
    final safeBottom = math.max(
      safeTop + NocheSize.touch,
      math.min(visBottom - NocheSize.grid, bottomClear),
    );
    final minCx = safeLeft + NocheTag.iconCentreInset;
    final maxCx = math.max(minCx, safeRight - NocheTag.iconCentreInset);
    final minCy = safeTop + NocheTag.iconCentreInset;
    final maxCy = math.max(minCy, safeBottom - NocheTag.iconCentreInset);

    final n = anchors.length;
    final cx = List<double>.generate(
      n,
      (i) => anchors[i].threshold.dx.clamp(minCx, maxCx).toDouble(),
    );
    final cy = List<double>.generate(
      n,
      (i) => anchors[i].threshold.dy.clamp(minCy, maxCy).toDouble(),
    );

    bool boxesTooClose(double ax, double ay, double bx, double by) =>
        (ax - bx).abs() < _minTouchPitch && (ay - by).abs() < _minTouchPitch;

    double rectOverlapArea(Rect rect, List<Rect> rects) {
      var area = 0.0;
      for (final r in rects) {
        if (rect.overlaps(r)) {
          final inter = rect.intersect(r);
          area += inter.width * inter.height;
        }
      }
      return area;
    }

    double propCenterOverlapAt(double tx, double ty) {
      if (propCenters.isEmpty) return 0.0;
      return rectOverlapArea(
        Rect.fromCenter(
          center: Offset(tx, ty),
          width: NocheSize.touch,
          height: NocheSize.touch,
        ),
        propCenters,
      );
    }

    double resolvePropNudgedY(
      double x,
      double baseY, {
      bool Function(double candY)? extraClear,
    }) {
      if (propCenters.isEmpty) return baseY;
      final baseOverlap = propCenterOverlapAt(x, baseY);
      if (baseOverlap == 0.0 && (extraClear == null || extraClear(baseY))) {
        return baseY;
      }
      var bestY = baseY;
      var bestOverlap = baseOverlap;
      for (final dy in _propUpwardNudgeOffsets) {
        final candY = (baseY + dy).clamp(minCy, maxCy).toDouble();
        if (extraClear != null && !extraClear(candY)) continue;
        final overlap = propCenterOverlapAt(x, candY);
        if (overlap == 0.0) return candY;
        if (overlap < bestOverlap) {
          bestOverlap = overlap;
          bestY = candY;
        }
      }
      for (final dy in _propDownwardNudgeOffsets) {
        final candY = (baseY + dy).clamp(minCy, maxCy).toDouble();
        if (extraClear != null && !extraClear(candY)) continue;
        final overlap = propCenterOverlapAt(x, candY);
        if (overlap == 0.0) return candY;
        if (overlap < bestOverlap) {
          bestOverlap = overlap;
          bestY = candY;
        }
      }
      return bestY;
    }

    // Before pair separation and expanded chip placement, nudge any doorway
    // whose resting 48x48 touch box overlaps a prop center strictly upward
    // along the door panel (dx = 0). Unobstructed thresholds stay at dy = 0.
    if (propCenters.isNotEmpty) {
      for (var i = 0; i < n; i++) {
        cy[i] = resolvePropNudgedY(cx[i], cy[i]);
      }
    }

    void pushPair(int i, int j, {required bool vertical}) {
      if (vertical) {
        final dy = cy[j] - cy[i];
        final sign = dy == 0.0 ? (i < j ? 1.0 : -1.0) : (dy > 0 ? 1.0 : -1.0);
        final need = _minTouchPitch - dy.abs() + 0.01;
        var ni = (cy[i] - sign * need * 0.5).clamp(minCy, maxCy).toDouble();
        var nj = (cy[j] + sign * need * 0.5).clamp(minCy, maxCy).toDouble();
        if ((nj - ni).abs() < _minTouchPitch) {
          if ((ni - minCy).abs() < 0.01 || (ni - maxCy).abs() < 0.01) {
            nj = (ni + sign * _minTouchPitch).clamp(minCy, maxCy).toDouble();
          } else {
            ni = (nj - sign * _minTouchPitch).clamp(minCy, maxCy).toDouble();
          }
        }
        cy[i] = ni;
        cy[j] = nj;
      } else {
        final dx = cx[j] - cx[i];
        final sign = dx == 0.0 ? (i < j ? 1.0 : -1.0) : (dx > 0 ? 1.0 : -1.0);
        final need = _minTouchPitch - dx.abs() + 0.01;
        var ni = (cx[i] - sign * need * 0.5).clamp(minCx, maxCx).toDouble();
        var nj = (cx[j] + sign * need * 0.5).clamp(minCx, maxCx).toDouble();
        if ((nj - ni).abs() < _minTouchPitch) {
          if ((ni - minCx).abs() < 0.01 || (ni - maxCx).abs() < 0.01) {
            nj = (ni + sign * _minTouchPitch).clamp(minCx, maxCx).toDouble();
          } else {
            ni = (nj - sign * _minTouchPitch).clamp(minCx, maxCx).toDouble();
          }
        }
        cx[i] = ni;
        cx[j] = nj;
      }
    }

    for (var pass = 0; pass < 24; pass++) {
      var changed = false;
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          if (!boxesTooClose(cx[i], cy[i], cx[j], cy[j])) continue;
          changed = true;
          final iSide =
              anchors[i].screenDir == TownDoorwayDirection.west ||
              anchors[i].screenDir == TownDoorwayDirection.east;
          final jSide =
              anchors[j].screenDir == TownDoorwayDirection.west ||
              anchors[j].screenDir == TownDoorwayDirection.east;
          final vertical = (iSide && jSide)
              ? true
              : (!iSide && !jSide)
              ? false
              : (_minTouchPitch - (cy[j] - cy[i]).abs()) <=
                    (_minTouchPitch - (cx[j] - cx[i]).abs());
          pushPair(i, j, vertical: vertical);
        }
      }
      if (!changed) break;
    }

    // Fallback grid search if any pair still collides after 1D wall-sliding.
    for (var i = 1; i < n; i++) {
      var collides = false;
      for (var k = 0; k < i; k++) {
        if (boxesTooClose(cx[i], cy[i], cx[k], cy[k])) {
          collides = true;
          break;
        }
      }
      if (!collides) continue;
      double bestX = cx[i];
      double bestY = cy[i];
      var bestProp = double.infinity;
      var bestDistSq = double.infinity;
      for (var y = minCy; y <= maxCy + 0.01; y += 16.0) {
        final cyCand = y.clamp(minCy, maxCy).toDouble();
        for (var x = minCx; x <= maxCx + 0.01; x += 16.0) {
          final cxCand = x.clamp(minCx, maxCx).toDouble();
          var ok = true;
          for (var k = 0; k < i; k++) {
            if (boxesTooClose(cxCand, cyCand, cx[k], cy[k])) {
              ok = false;
              break;
            }
          }
          if (!ok) continue;
          final propArea = propCenterOverlapAt(cxCand, cyCand);
          final d2 =
              (cxCand - cx[i]) * (cxCand - cx[i]) +
              (cyCand - cy[i]) * (cyCand - cy[i]);
          if (propArea < bestProp ||
              (propArea == bestProp && d2 < bestDistSq)) {
            bestProp = propArea;
            bestDistSq = d2;
            bestX = cxCand;
            bestY = cyCand;
          }
        }
      }
      cx[i] = bestX;
      cy[i] = bestY;
    }

    bool clearsOthersAt(int selfIdx, double tx, double ty) {
      for (var k = 0; k < n; k++) {
        if (k == selfIdx) continue;
        if (boxesTooClose(tx, ty, cx[k], cy[k])) return false;
      }
      return true;
    }

    // If pair separation pushed a doorway onto a prop center, nudge it clear
    // vertically while staying separated from all other doorways.
    if (propCenters.isNotEmpty) {
      for (var i = 0; i < n; i++) {
        if (propCenterOverlapAt(cx[i], cy[i]) > 0.0) {
          cy[i] = resolvePropNudgedY(
            cx[i],
            cy[i],
            extraClear: (candY) => clearsOthersAt(i, cx[i], candY),
          );
        }
      }
    }

    NocheTagGrow growFor(_OpenDir openDir) => switch (openDir) {
      _OpenDir.right =>
        dir == TextDirection.ltr ? NocheTagGrow.end : NocheTagGrow.start,
      _OpenDir.left =>
        dir == TextDirection.ltr ? NocheTagGrow.start : NocheTagGrow.end,
      _OpenDir.center => NocheTagGrow.center,
    };

    final otherDoorRects = List<Rect>.generate(
      n,
      (i) => Rect.fromCenter(
        center: Offset(cx[i], cy[i]),
        width: NocheSize.touch,
        height: NocheSize.touch,
      ),
    );

    ({
      double touchLeft,
      double touchRight,
      Rect touchRect,
      Rect chipRect,
      bool fitsSafe,
      double charOverlap,
      double doorOverlap,
      double propOverlap,
    })
    evalCandidate(
      int selfIdx,
      _OpenDir openDir,
      double x,
      double y,
      double chipW,
    ) {
      final double chipLeft;
      final double touchLeft;
      final double touchRight;
      switch (openDir) {
        case _OpenDir.right:
          chipLeft = x - 16.0;
          touchLeft = x - NocheTag.iconCentreInset;
          touchRight = chipLeft + chipW + NocheTag.touchInset;
        case _OpenDir.left:
          final chipRight = x + 16.0;
          chipLeft = chipRight - chipW;
          touchRight = x + NocheTag.iconCentreInset;
          touchLeft = chipLeft - NocheTag.touchInset;
        case _OpenDir.center:
          chipLeft = x - chipW * 0.5;
          touchLeft = chipLeft - NocheTag.touchInset;
          touchRight = chipLeft + chipW + NocheTag.touchInset;
      }
      final chipRight = chipLeft + chipW;
      final chipRect = Rect.fromLTWH(
        chipLeft,
        y - NocheSize.chipHeight * 0.5,
        chipW,
        NocheSize.chipHeight,
      );
      final touchRect = Rect.fromLTWH(
        touchLeft,
        y - NocheTag.iconCentreInset,
        touchRight - touchLeft,
        NocheSize.touch,
      );
      final fitsSafe =
          chipLeft >= safeLeft &&
          chipRight <= safeRight &&
          chipRect.top >= safeTop &&
          chipRect.bottom <= safeBottom &&
          touchLeft >= visLeft &&
          touchRight <= visRight;
      final charOverlap = rectOverlapArea(chipRect, characterRects);
      var doorOverlap = 0.0;
      for (var k = 0; k < n; k++) {
        if (k == selfIdx) continue;
        final other = otherDoorRects[k];
        if (touchRect.overlaps(other)) {
          final inter = touchRect.intersect(other);
          doorOverlap += inter.width * inter.height;
        }
      }
      final propOverlap =
          rectOverlapArea(chipRect, avoidRects) +
          rectOverlapArea(touchRect, propCenters);
      return (
        touchLeft: touchLeft,
        touchRight: touchRight,
        touchRect: touchRect,
        chipRect: chipRect,
        fitsSafe: fitsSafe,
        charOverlap: charOverlap,
        doorOverlap: doorOverlap,
        propOverlap: propOverlap,
      );
    }

    final stageCenterX = (visLeft + visRight) * 0.5;
    final placedByIndex = List<DoorwayTagSlot?>.filled(n, null);

    List<_OpenDir> preferredOrder(double x) => x <= stageCenterX
        ? const [_OpenDir.right, _OpenDir.left, _OpenDir.center]
        : const [_OpenDir.left, _OpenDir.right, _OpenDir.center];

    double charDiscOverlapAt(double tx, double ty) {
      if (characterRects.isEmpty) return 0.0;
      return rectOverlapArea(
        Rect.fromCenter(
          center: Offset(tx, ty),
          width: NocheSize.chipHeight + 4.0,
          height: NocheSize.chipHeight + 4.0,
        ),
        characterRects,
      );
    }

    // Pass 1: place resting and locked doorway discs directly on their
    // projected thresholds (clamped to safeArea and wall-slid only from other
    // doorway touch boxes), nudging clear only when a character silhouette
    // overlaps the resting disc.
    for (var i = 0; i < n; i++) {
      final a = anchors[i];
      if (a.state != NocheTagState.rest && a.state != NocheTagState.locked) {
        continue;
      }
      if (characterRects.isNotEmpty && charDiscOverlapAt(cx[i], cy[i]) > 0.0) {
        final baseX = cx[i];
        final baseY = cy[i];
        var bestX = baseX;
        var bestY = baseY;
        var foundUpwardClean = false;
        var bestUpwardDist = double.infinity;

        final exactTopCandidates = <double>[
          for (final r in characterRects)
            r.top - NocheSize.chipHeight * 0.5 - 4.0,
        ];
        final upwardYs = <double>[
          ...exactTopCandidates,
          for (final step in const [
            -24.0,
            -36.0,
            -48.0,
            -64.0,
            -80.0,
            -96.0,
            -112.0,
            -128.0,
          ])
            baseY + step,
        ];
        for (final rawY in upwardYs) {
          final ty = rawY.clamp(minCy, maxCy).toDouble();
          if (ty > baseY + 0.01) continue;
          if (!clearsOthersAt(i, baseX, ty)) continue;
          if (charDiscOverlapAt(baseX, ty) == 0.0 &&
              propCenterOverlapAt(baseX, ty) == 0.0) {
            final dist = (ty - baseY).abs();
            if (!foundUpwardClean || dist < bestUpwardDist) {
              foundUpwardClean = true;
              bestUpwardDist = dist;
              bestX = baseX;
              bestY = ty;
            }
          }
        }

        if (!foundUpwardClean) {
          var bestChar = charDiscOverlapAt(baseX, baseY);
          var bestProp = propCenterOverlapAt(baseX, baseY);
          var bestDownward = false;
          var bestDistSq = 0.0;
          final allYs = <double>[
            for (final dy in const [
              0.0,
              -24.0,
              -40.0,
              -56.0,
              -72.0,
              24.0,
              40.0,
              56.0,
            ])
              baseY + dy,
            ...exactTopCandidates,
          ];
          for (final dx in const [0.0, -32.0, 32.0, -48.0, 48.0, -64.0, 64.0]) {
            final tx = (baseX + dx).clamp(minCx, maxCx).toDouble();
            for (final rawY in allYs) {
              final ty = rawY.clamp(minCy, maxCy).toDouble();
              if (!clearsOthersAt(i, tx, ty)) continue;
              final charOv = charDiscOverlapAt(tx, ty);
              final propOv = propCenterOverlapAt(tx, ty);
              final downward = ty > baseY + 0.01;
              final distSq =
                  (tx - baseX) * (tx - baseX) + (ty - baseY) * (ty - baseY);
              final better =
                  charOv < bestChar ||
                  (charOv == bestChar && propOv < bestProp) ||
                  (charOv == bestChar &&
                      propOv == bestProp &&
                      !downward &&
                      bestDownward) ||
                  (charOv == bestChar &&
                      propOv == bestProp &&
                      downward == bestDownward &&
                      distSq < bestDistSq);
              if (better) {
                bestChar = charOv;
                bestProp = propOv;
                bestDownward = downward;
                bestDistSq = distSq;
                bestX = tx;
                bestY = ty;
              }
            }
          }
        }

        cx[i] = bestX;
        cy[i] = bestY;
        otherDoorRects[i] = Rect.fromCenter(
          center: Offset(bestX, bestY),
          width: NocheSize.touch,
          height: NocheSize.touch,
        );
      }

      final order = preferredOrder(cx[i]);
      var chosenDir = order.first;
      var foundClean = false;
      for (final d in order) {
        final m = evalCandidate(i, d, cx[i], cy[i], a.openChipWidth);
        if (m.fitsSafe && m.doorOverlap == 0.0) {
          chosenDir = d;
          foundClean = true;
          break;
        }
      }
      if (!foundClean) {
        for (final d in order) {
          if (evalCandidate(i, d, cx[i], cy[i], a.openChipWidth).fitsSafe) {
            chosenDir = d;
            break;
          }
        }
      }
      placedByIndex[i] = (
        doorway: a.doorway,
        state: a.state,
        growToward: growFor(chosenDir),
        slotLeft: cx[i] - NocheTag.iconCentreInset,
        slotTop: cy[i] - NocheTag.iconCentreInset,
        slotWidth: NocheSize.touch,
      );
    }

    // Pass 2: place expanded (`next` first, then `named`) doorway chips so they
    // stay inside safeArea and avoid characters, props, and all other doorway
    // touch/chip rects.
    final openIndices = [
      for (var i = 0; i < n; i++)
        if (anchors[i].state == NocheTagState.next) i,
      for (var i = 0; i < n; i++)
        if (anchors[i].state == NocheTagState.named) i,
    ];
    for (final i in openIndices) {
      final a = anchors[i];
      final order = preferredOrder(cx[i]);
      _OpenDir? pickedDir;
      var pickedX = cx[i];
      var pickedY = cy[i];

      for (final d in order) {
        final m = evalCandidate(i, d, cx[i], cy[i], a.openChipWidth);
        if (m.fitsSafe &&
            m.charOverlap == 0.0 &&
            m.doorOverlap == 0.0 &&
            m.propOverlap == 0.0) {
          pickedDir = d;
          break;
        }
      }

      if (pickedDir == null) {
        var bestChar = double.infinity;
        var bestDoor = double.infinity;
        var bestProp = double.infinity;
        var bestDownward = true;
        var bestDistSq = double.infinity;
        void tryPoint(double tx, double ty) {
          final x = tx.clamp(minCx, maxCx).toDouble();
          final y = ty.clamp(minCy, maxCy).toDouble();
          if (!clearsOthersAt(i, x, y)) return;
          final isDownward = y > cy[i] + 0.01;
          final distSq = (x - cx[i]) * (x - cx[i]) + (y - cy[i]) * (y - cy[i]);
          for (final d in order) {
            final m = evalCandidate(i, d, x, y, a.openChipWidth);
            if (!m.fitsSafe) continue;
            if (m.charOverlap < bestChar ||
                (m.charOverlap == bestChar && m.doorOverlap < bestDoor) ||
                (m.charOverlap == bestChar &&
                    m.doorOverlap == bestDoor &&
                    m.propOverlap < bestProp) ||
                (m.charOverlap == bestChar &&
                    m.doorOverlap == bestDoor &&
                    m.propOverlap == bestProp &&
                    (!isDownward && bestDownward)) ||
                (m.charOverlap == bestChar &&
                    m.doorOverlap == bestDoor &&
                    m.propOverlap == bestProp &&
                    isDownward == bestDownward &&
                    distSq < bestDistSq)) {
              bestChar = m.charOverlap;
              bestDoor = m.doorOverlap;
              bestProp = m.propOverlap;
              bestDownward = isDownward;
              bestDistSq = distSq;
              pickedDir = d;
              pickedX = x;
              pickedY = y;
            }
          }
        }

        for (final dy in _ySearchOffsets) {
          for (final dx in _xSearchOffsets) {
            tryPoint(cx[i] + dx, cy[i] + dy);
          }
        }
        if (bestChar > 0.0 || bestDoor > 0.0 || bestProp > 0.0) {
          for (var y = minCy; y <= maxCy + 0.01; y += 20.0) {
            for (var x = minCx; x <= maxCx + 0.01; x += 24.0) {
              tryPoint(x, y);
            }
          }
        }
      }

      final finalDir = pickedDir ?? order.first;
      final finalEval = evalCandidate(
        i,
        finalDir,
        pickedX,
        pickedY,
        a.openChipWidth,
      );
      cx[i] = pickedX;
      cy[i] = pickedY;
      otherDoorRects[i] = finalEval.touchRect;
      placedByIndex[i] = (
        doorway: a.doorway,
        state: a.state,
        growToward: growFor(finalDir),
        slotLeft: finalEval.touchLeft,
        slotTop: pickedY - NocheTag.iconCentreInset,
        slotWidth: math.max(
          NocheSize.touch,
          finalEval.touchRight - finalEval.touchLeft,
        ),
      );
    }

    return List<DoorwayTagSlot>.generate(n, (i) => placedByIndex[i]!);
  }

  /// Collects ephemeral feedback bubble rects (`avoidRects`) and foreground
  /// interactive prop center boxes (`propCenters`) in stage coordinates.
  static ({List<Rect> avoidRects, List<Rect> propCenters})
  collectStageObstacles({
    required TownRoomVisualBundle bundle,
    required Town3dFrameState? rendered,
    required Set<String> excludedTouchAreaIds,
    required Rect Function(TownPicRect rect) onStage,
  }) {
    if (rendered == null) {
      return (avoidRects: const [], propCenters: const []);
    }
    final avoidRects = <Rect>[
      for (final r in Town3dCanvasFeedback.bubbleRects(rendered))
        onStage((x: r.left, y: r.top, w: r.width, h: r.height)),
    ];
    final propCenters = <Rect>[];
    for (final hit in bundle.scene3d.resolveHitTargets(
      rendered.bake,
      propStates: rendered.propStates,
    )) {
      if (hit.doorwayId != null ||
          hit.touchAreaId == null ||
          hit.itemId == 'item_door' ||
          hit.itemId == 'item_house' ||
          excludedTouchAreaIds.contains(hit.touchAreaId)) {
        continue;
      }
      final box = onStage(
        hit.screenRect(rendered.bake.width, rendered.bake.height),
      );
      propCenters.add(
        Rect.fromCenter(
          center: box.center,
          width: math.min(box.width, 32.0),
          height: math.min(box.height, 28.0),
        ),
      );
    }
    return (avoidRects: avoidRects, propCenters: propCenters);
  }

  /// Screen offset of [doorway]'s threshold relative to stage top-left.
  static Offset thresholdOffset({
    required RoomDoorwayViewport viewport,
    required TownRoomVisualBundle bundle,
    required TownRoomDoorway doorway,
    required TownRoomCorner corner,
    required TownTimeBlock block,
  }) {
    final RoomDoorwayViewport(:displayW, :displayH, :cam) = viewport;
    if (bundle.is3dRoom) {
      return projectRoomDoorwayThreshold(
        bundle: bundle,
        doorway: doorway,
        corner: corner,
        block: block,
        cam: cam,
        displayW: displayW,
        displayH: displayH,
      );
    }
    final r = bundle.doorwayRect(doorway, corner: corner, block: block);
    final camW = cam[2] > 0 ? cam[2].toDouble() : 1.0;
    final camH = cam[3] > 0 ? cam[3].toDouble() : 1.0;
    return Offset(
      (r.x + r.w * 0.5 - cam[0]) * displayW / camW,
      (r.y + r.h * 0.5 - cam[1]) * displayH / camH,
    );
  }

  /// Resolves doorway tag states and non-overlapping screen slots for a room.
  static List<DoorwayTagSlot> resolveRoomSlots({
    required RoomDoorwayViewport viewport,
    required TownRoomVisualBundle bundle,
    required TownPack pack,
    required Locale locale,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required bool canOpenMap,
    required Set<String> hiddenDoorwayIds,
    required String? guidedDoorwayId,
    required bool isHouse,
    required HouseDoorMode doorMode,
    required bool hideTownMapDoorways,
    required TownPoint? playerWorldPos,
    required String? tappedDoorwayId,
    required String? lockedDoorwayId,
    required Set<String> suppressedDoorwayIds,
    required List<Rect> characterRects,
    List<Rect> avoidRects = const [],
    List<Rect> propCenters = const [],
    required String Function(TownRoomDoorway doorway) labelFor,
  }) {
    final RoomDoorwayViewport(:availW, :availH, :displayW, :displayH) =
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
      hudTopClear + NocheSize.touch,
      math.min(
        visBottom,
        (availH - viewport.bottomOverlayClearY) - stageOffsetY,
      ),
    );
    final visibleDoorways = [
      for (final d in bundle.layout.doorways)
        if (RoomWalkStep.isActionableDoorway(d, canOpenMap: canOpenMap) &&
            !hiddenDoorwayIds.contains(d.id) &&
            !(hideTownMapDoorways &&
                d.targetKind == TownDoorwayTargetKind.townMap))
          d,
    ];
    final activeGuidedId =
        (guidedDoorwayId != null &&
            (!isHouse || doorMode == HouseDoorMode.guided))
        ? guidedDoorwayId
        : null;
    String? nearDoorwayId;
    final hasNonGuidedTapped =
        tappedDoorwayId != null &&
        tappedDoorwayId != activeGuidedId &&
        visibleDoorways.any((d) => d.id == tappedDoorwayId);
    if (!hasNonGuidedTapped && playerWorldPos != null) {
      var bestDistSq =
          HouseDoorGuide.quietFullStrengthMeters *
          HouseDoorGuide.quietFullStrengthMeters;
      for (final d in visibleDoorways) {
        if (d.id == activeGuidedId || suppressedDoorwayIds.contains(d.id)) {
          continue;
        }
        final tw = thresholdWorld(bundle, d);
        final dx = playerWorldPos.x - tw.x;
        final dy = playerWorldPos.y - tw.y;
        final distSq = dx * dx + dy * dy;
        if (distSq <= bestDistSq) {
          bestDistSq = distSq;
          nearDoorwayId = d.id;
        }
      }
    }
    NocheTagState stateFor(TownRoomDoorway d) {
      if (d.id == lockedDoorwayId && hiddenDoorwayIds.contains(d.id)) {
        return NocheTagState.locked;
      }
      if (d.id == activeGuidedId) return NocheTagState.next;
      if (hasNonGuidedTapped && d.id == tappedDoorwayId) {
        return NocheTagState.named;
      }
      if (d.id == nearDoorwayId) return NocheTagState.named;
      return NocheTagState.rest;
    }

    final activeLockedDoor = lockedDoorwayId == null
        ? null
        : bundle.layout.doorways
              .where(
                (d) =>
                    d.id == lockedDoorwayId &&
                    hiddenDoorwayIds.contains(d.id) &&
                    !visibleDoorways.contains(d),
              )
              .firstOrNull;
    final anchors = <DoorwayTagAnchor>[
      for (final d in [...visibleDoorways, ?activeLockedDoor])
        () {
          final st = stateFor(d);
          final screenDir = bundle.is3dRoom
              ? screenDirectionForCorner(d.direction, corner)
              : d.direction;
          final chipW = st == NocheTagState.locked
              ? NocheSize.chipHeight
              : measureChipWidth(
                  labelFor(d),
                  script: pack.language.script,
                  locale: locale,
                  textDirection: dir,
                );
          return (
            doorway: d,
            threshold: thresholdOffset(
              viewport: viewport,
              bundle: bundle,
              doorway: d,
              corner: corner,
              block: block,
            ),
            state: st,
            screenDir: screenDir,
            openChipWidth: chipW,
          );
        }(),
    ];
    return placeDoorTags(
      anchors: anchors,
      visLeft: visLeft,
      visRight: visRight,
      visTop: visTop,
      visBottom: visBottom,
      hudTopClear: hudTopClear,
      bottomClear: bottomClear,
      dir: dir,
      characterRects: characterRects,
      avoidRects: avoidRects,
      propCenters: propCenters,
    );
  }
}
