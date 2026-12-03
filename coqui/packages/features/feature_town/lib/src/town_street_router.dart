import 'dart:collection';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/town_room_art.dart';

/// Travel mode shown on the Town Map street polyline during transit.
enum TownTravelMode { walk, ride, drive }

/// Continuous polyline path across one or more Town streets.
final class TownRoutePath {
  TownRoutePath({
    required List<String> streetIds,
    required List<String> nodeIds,
    required List<TownPoint> waypoints,
    required this.totalLength,
    required this.mode,
  }) : streetIds = List.unmodifiable(streetIds),
       nodeIds = List.unmodifiable(nodeIds),
       waypoints = List.unmodifiable(waypoints);

  final List<String> streetIds;
  final List<String> nodeIds;
  final List<TownPoint> waypoints;
  final double totalLength;
  final TownTravelMode mode;

  /// Samples a point along [waypoints] by normalized arc-length `t` (`0..1`).
  TownPoint sampleAt(double t) {
    if (waypoints.isEmpty) return const (x: 0.0, y: 0.0);
    if (waypoints.length == 1 || totalLength <= 1e-6) return waypoints.first;
    final clampedT = t.clamp(0.0, 1.0);
    if (clampedT <= 0.0) return waypoints.first;
    if (clampedT >= 1.0) return waypoints.last;

    var remaining = clampedT * totalLength;
    for (var i = 0; i < waypoints.length - 1; i++) {
      final a = waypoints[i];
      final b = waypoints[i + 1];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final segLen = math.sqrt(dx * dx + dy * dy);
      if (segLen <= 1e-6) continue;
      if (remaining <= segLen) {
        final f = remaining / segLen;
        return (x: a.x + dx * f, y: a.y + dy * f);
      }
      remaining -= segLen;
    }
    return waypoints.last;
  }

  /// Cardinal travel facing at normalized arc-length `t` (`0..1`).
  CreatorDirection directionAt(double t) {
    if (waypoints.length < 2 || totalLength <= 1e-6) {
      return CreatorDirection.front;
    }
    final clampedT = t.clamp(0.0, 1.0);
    var remaining = clampedT * totalLength;
    var segIndex = waypoints.length - 2;
    for (var i = 0; i < waypoints.length - 1; i++) {
      final a = waypoints[i];
      final b = waypoints[i + 1];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final segLen = math.sqrt(dx * dx + dy * dy);
      if (segLen <= 1e-6) continue;
      if (remaining <= segLen) {
        segIndex = i;
        break;
      }
      remaining -= segLen;
    }
    final a = waypoints[segIndex];
    final b = waypoints[segIndex + 1];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    if (dx.abs() >= dy.abs()) {
      return dx >= 0 ? CreatorDirection.right : CreatorDirection.left;
    }
    return dy >= 0 ? CreatorDirection.front : CreatorDirection.back;
  }
}

/// Pure-Dart street pathfinder and travel-mode selector for [TownLayout].
abstract final class TownStreetRouter {
  /// Computes the deterministic shortest street path (BFS over streets sorted
  /// by `id`, matching `TownWorldEngine._shortestStreetPath`) from [fromNodeId]
  /// to [toNodeId].
  static TownRoutePath shortestPath(
    TownLayout layout,
    String fromNodeId,
    String toNodeId, {
    CefrLevel learnerLevel = CefrLevel.a1,
    List<String> gearIds = const [],
  }) {
    final fromNode = layout.nodeById(fromNodeId);
    final toNode = layout.nodeById(toNodeId);
    final fromPt = fromNode != null
        ? (x: fromNode.x, y: fromNode.y)
        : const (x: 0.0, y: 0.0);
    final toPt = toNode != null
        ? (x: toNode.x, y: toNode.y)
        : const (x: 0.0, y: 0.0);

    if (fromNodeId == toNodeId) {
      return TownRoutePath(
        streetIds: const [],
        nodeIds: [fromNodeId],
        waypoints: [fromPt],
        totalLength: 0.0,
        mode: _selectMode(
          streetCount: 0,
          totalLength: 0.0,
          learnerLevel: learnerLevel,
          gearIds: gearIds,
        ),
      );
    }

    final sortedStreets = [...layout.streets]
      ..sort((a, b) => a.id.compareTo(b.id));
    final streetById = <String, TownStreet>{
      for (final s in sortedStreets) s.id: s,
    };
    final adj = <String, List<({String toNodeId, String streetId})>>{};
    for (final street in sortedStreets) {
      adj.putIfAbsent(street.fromNodeId, () => []).add((
        toNodeId: street.toNodeId,
        streetId: street.id,
      ));
      adj.putIfAbsent(street.toNodeId, () => []).add((
        toNodeId: street.fromNodeId,
        streetId: street.id,
      ));
    }

    final visited = <String>{fromNodeId};
    final parentNode = <String, String>{};
    final parentStreet = <String, String>{};
    final queue = ListQueue<String>()..add(fromNodeId);

    var found = false;
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final neighbors = adj[current];
      if (neighbors == null) continue;
      for (final edge in neighbors) {
        if (visited.contains(edge.toNodeId)) continue;
        visited.add(edge.toNodeId);
        parentNode[edge.toNodeId] = current;
        parentStreet[edge.toNodeId] = edge.streetId;
        if (edge.toNodeId == toNodeId) {
          found = true;
          break;
        }
        queue.add(edge.toNodeId);
      }
      if (found) break;
    }

    if (!found) {
      final fallbackPoints = <TownPoint>[fromPt, toPt];
      final fallbackLen = _polylineLength(fallbackPoints);
      return TownRoutePath(
        streetIds: const [],
        nodeIds: [fromNodeId, toNodeId],
        waypoints: fallbackPoints,
        totalLength: fallbackLen,
        mode: _selectMode(
          streetCount: 0,
          totalLength: fallbackLen,
          learnerLevel: learnerLevel,
          gearIds: gearIds,
        ),
      );
    }

    final revStreets = <String>[];
    final revNodes = <String>[toNodeId];
    var cursor = toNodeId;
    while (cursor != fromNodeId) {
      revStreets.add(parentStreet[cursor]!);
      cursor = parentNode[cursor]!;
      revNodes.add(cursor);
    }
    final streetIds = revStreets.reversed.toList();
    final nodeIds = revNodes.reversed.toList();

    final waypoints = <TownPoint>[];
    void appendPoint(TownPoint pt) {
      if (waypoints.isEmpty) {
        waypoints.add(pt);
        return;
      }
      final prev = waypoints.last;
      if ((prev.x - pt.x).abs() > 1e-6 || (prev.y - pt.y).abs() > 1e-6) {
        waypoints.add(pt);
      }
    }

    appendPoint(fromPt);
    for (var i = 0; i < streetIds.length; i++) {
      final street = streetById[streetIds[i]]!;
      final segFromId = nodeIds[i];
      final segToId = nodeIds[i + 1];
      final forward = street.fromNodeId == segFromId;
      final mids = forward ? street.waypoints : street.waypoints.reversed;
      for (final wp in mids) {
        appendPoint(wp);
      }
      final segToNode = layout.nodeById(segToId);
      if (segToNode != null) {
        appendPoint((x: segToNode.x, y: segToNode.y));
      }
    }
    if (waypoints.length == 1 &&
        ((fromPt.x - toPt.x).abs() > 1e-6 ||
            (fromPt.y - toPt.y).abs() > 1e-6)) {
      appendPoint(toPt);
    }

    final totalLength = _polylineLength(waypoints);
    return TownRoutePath(
      streetIds: streetIds,
      nodeIds: nodeIds,
      waypoints: waypoints,
      totalLength: totalLength,
      mode: _selectMode(
        streetCount: streetIds.length,
        totalLength: totalLength,
        learnerLevel: learnerLevel,
        gearIds: gearIds,
      ),
    );
  }

  static TownTravelMode _selectMode({
    required int streetCount,
    required double totalLength,
    required CefrLevel learnerLevel,
    required List<String> gearIds,
  }) {
    if (streetCount >= 2 || totalLength >= 120) {
      return TownTravelMode.drive;
    }
    if (gearIds.any(
      (g) => g.contains('bike') || g.contains('moto') || g.contains('helmet'),
    )) {
      return TownTravelMode.ride;
    }
    return TownTravelMode.walk;
  }

  static double _polylineLength(List<TownPoint> pts) {
    var sum = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      final dx = pts[i + 1].x - pts[i].x;
      final dy = pts[i + 1].y - pts[i].y;
      sum += math.sqrt(dx * dx + dy * dy);
    }
    return sum;
  }
}

/// Projects arbitrary [TownLayout] world coordinates into a pixel-art canvas
/// with a sky band and clean perimeter margins.
final class TownLayoutProjection {
  factory TownLayoutProjection.fromLayout(
    TownLayout layout, {
    required int canvasW,
    required int canvasH,
    int? skyHeight,
    double padX = 24.0,
    double padTop = 34.0,
    double padBottom = 24.0,
  }) {
    final resolvedSkyH = skyHeight ?? (canvasH * 0.20).round();
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;

    void include(double x, double y) {
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    for (final n in layout.nodes) {
      include(n.x, n.y);
    }
    for (final s in layout.streets) {
      for (final wp in s.waypoints) {
        include(wp.x, wp.y);
      }
    }

    if (!minX.isFinite || !minY.isFinite) {
      minX = 0;
      maxX = 100;
      minY = 0;
      maxY = 100;
    }

    final spanX = maxX - minX;
    final spanY = maxY - minY;
    final groundTop = resolvedSkyH + padTop;
    final availW = math.max(16.0, canvasW - padX * 2);
    final availH = math.max(16.0, canvasH - groundTop - padBottom);

    final double scaleX;
    final double scaleY;
    if (spanX > 1e-6 && spanY > 1e-6) {
      final baseX = availW / spanX;
      final baseY = availH / spanY;
      scaleX = math.min(baseX, baseY * 1.35);
      scaleY = math.min(baseY, scaleX * 1.65);
    } else if (spanX > 1e-6) {
      scaleX = scaleY = availW / spanX;
    } else if (spanY > 1e-6) {
      scaleX = scaleY = availH / spanY;
    } else {
      scaleX = scaleY = 1.0;
    }
    final scale = math.min(scaleX, scaleY);

    final projW = spanX * scaleX;
    final projH = spanY * scaleY;
    final offsetX = padX + (availW - projW) * 0.5;
    final offsetY = groundTop + (availH - projH) * 0.5;

    return TownLayoutProjection._(
      canvasW: canvasW,
      canvasH: canvasH,
      skyHeight: resolvedSkyH,
      minX: minX,
      minY: minY,
      scale: scale,
      scaleX: scaleX,
      scaleY: scaleY,
      offsetX: offsetX,
      offsetY: offsetY,
    );
  }

  const TownLayoutProjection._({
    required this.canvasW,
    required this.canvasH,
    required this.skyHeight,
    required this.minX,
    required this.minY,
    required this.scale,
    required this.scaleX,
    required this.scaleY,
    required this.offsetX,
    required this.offsetY,
  });

  final int canvasW;
  final int canvasH;
  final int skyHeight;
  final double minX;
  final double minY;
  final double scale;
  final double scaleX;
  final double scaleY;
  final double offsetX;
  final double offsetY;

  /// Projects a layout-space point [pt] into pixel-canvas coordinates.
  TownPoint layoutToCanvas(TownPoint pt) => (
    x: offsetX + (pt.x - minX) * scaleX,
    y: offsetY + (pt.y - minY) * scaleY,
  );

  /// Clamped pixel-canvas footprint rectangle for building [b] in [layout].
  TownPicRect buildingRect(TownBuilding b, TownLayout layout) {
    final node = layout.nodeById(b.nodeId);
    final center = layoutToCanvas(
      node != null ? (x: node.x, y: node.y) : const (x: 0.0, y: 0.0),
    );
    final maxW = math.max(1.0, canvasW - 8.0);
    final maxH = math.max(1.0, canvasH - 8.0);
    final w = TownRoomArt.clampDouble(36.0, math.min(24.0, maxW), maxW);
    final h = TownRoomArt.clampDouble(34.0, math.min(22.0, maxH), maxH);
    final x = TownRoomArt.clampDouble(
      center.x - w * 0.5,
      4.0,
      canvasW - w - 4.0,
    );
    final y = TownRoomArt.clampDouble(
      center.y - h + 6.0,
      math.max(4.0, skyHeight - 10.0),
      canvasH - h - 4.0,
    );
    return (x: x, y: y, w: w, h: h);
  }
}
