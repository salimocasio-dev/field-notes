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
  static const _fortNode = 'node_town_fort';
  static final _layouts = Expando<TownLayout>();

  /// Older packs still include the retired fort. Share one immutable graph
  /// for the map, pins and travel without changing the pack used by saves.
  static TownLayout mapLayout(TownLayout source) {
    final cached = _layouts[source];
    if (cached != null) return cached;
    final fort = source.buildingById('town_fort');
    if (fort == null && source.nodeById(_fortNode) == null) return source;
    final removed = {_fortNode, ?fort?.nodeId};
    return _layouts[source] = TownLayout(
      buildings: [
        for (final b in source.buildings)
          if (b.id != 'town_fort') b,
      ],
      nodes: [
        for (final n in source.nodes)
          if (!removed.contains(n.id)) n,
      ],
      streets: [
        for (final street in source.streets)
          if (!removed.contains(street.fromNodeId) &&
              !removed.contains(street.toNodeId))
            street,
      ],
    );
  }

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
    layout = mapLayout(layout);
    // Don't draw the disconnected-node straight-line fallback to a retired lot.
    if (fromNodeId == _fortNode || toNodeId == _fortNode) {
      return TownRoutePath(
        streetIds: const [],
        nodeIds: const [],
        waypoints: const [],
        totalLength: 0,
        mode: TownTravelMode.walk,
      );
    }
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

/// Projects arbitrary [TownLayout] world coordinates into a 3D isometric
/// world space with coastal tilt and logical-canvas camera projection.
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
    layout = TownStreetRouter.mapLayout(layout);
    final resolvedSkyH = skyHeight ?? (canvasH * 0.14).round();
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
    final centerX = (minX + maxX) * 0.5;
    final centerY = (minY + maxY) * 0.5;

    return TownLayoutProjection._(
      canvasW: canvasW,
      canvasH: canvasH,
      skyHeight: resolvedSkyH,
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      centerX: centerX,
      centerY: centerY,
      spanX: spanX,
      spanY: spanY,
    );
  }

  const TownLayoutProjection._({
    required this.canvasW,
    required this.canvasH,
    required this.skyHeight,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.centerX,
    required this.centerY,
    required this.spanX,
    required this.spanY,
  });

  static final double _cos30 = math.sqrt(3.0) / 2.0;

  final int canvasW;
  final int canvasH;
  final int skyHeight;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double centerX;
  final double centerY;
  final double spanX;
  final double spanY;

  /// Isometric world-to-logical-canvas scale.
  double get mapScale =>
      math.min(canvasW / 28.0, canvasH / 50.0).clamp(4.0, 12.0);

  /// Alias preserved for callers reading `projection.scale`.
  double get scale => mapScale;

  /// Horizontal origin offset.
  double get originX => 0.0;

  /// Vertical origin offset (`OY = canvasH * 0.54`).
  double get originY => canvasH * 0.04;

  /// Converts isometric `(u, v)` coordinates to world `(x, y)`.
  static ({double x, double y}) uvToWorld(double u, double v) =>
      (x: (v + u) / math.sqrt2, y: (v - u) / math.sqrt2);

  /// Converts world `(x, y)` coordinates to isometric `(u, v)`.
  static ({double u, double v}) worldToUv(double x, double y) =>
      (u: (x - y) / math.sqrt2, v: (x + y) / math.sqrt2);

  /// Maps layout coordinates [pt] into true 3D isometric `(u, v)` and world `(x, y)`.
  ({double x, double y, double u, double v}) layoutToWorld(TownPoint pt) {
    final double u;
    final double v;
    if (spanX > 1e-6 && spanY > 1e-6) {
      final nx = (pt.x - centerX) / spanX;
      final ny = (pt.y - centerY) / spanY;
      final wideSpread = canvasW > canvasH
          ? (canvasW / 260.0).clamp(1.0, 1.85)
          : 1.0;
      u = (ny * 14.8 + nx * 2.5 + 0.2) * wideSpread;
      v = -nx * 50.0 + ny * 9.5 - 1.0;
    } else if (spanX > 1e-6) {
      final nx = (pt.x - centerX) / spanX;
      u = nx * 13.0;
      v = -nx * 14.0;
    } else if (spanY > 1e-6) {
      final ny = (pt.y - centerY) / spanY;
      u = ny * 11.0;
      v = ny * 16.0;
    } else {
      u = 0.0;
      v = 0.0;
    }
    final world = uvToWorld(u, v);
    return (x: world.x, y: world.y, u: u, v: v);
  }

  /// Projects world `(wx, wy, wz)` into logical-canvas `(x, y)`.
  TownPoint projectWorld(double wx, double wy, [double wz = 0.0]) {
    final uv = worldToUv(wx, wy);
    final ox = canvasW * 0.5 + originX;
    final oy = canvasH * 0.5 + originY;
    return (
      x: ox + uv.u * mapScale,
      y: oy + (uv.v * 0.5 - wz * _cos30) * mapScale,
    );
  }

  /// Inverse of [projectWorld] on the ground plane (`wz = 0`).
  ({double x, double y, double u, double v}) unprojectCanvas(
    double sx,
    double sy,
  ) {
    final ox = canvasW * 0.5 + originX;
    final oy = canvasH * 0.5 + originY;
    final u = (sx - ox) / mapScale;
    final v = ((sy - oy) / mapScale) * 2.0;
    final xy = uvToWorld(u, v);
    return (x: xy.x, y: xy.y, u: u, v: v);
  }

  /// Isometric camera depth value for world `(wx, wy, wz)`.
  double worldDepth(double wx, double wy, [double wz = 0.0]) =>
      (wx + wy) / math.sqrt2 * _cos30 + wz * 0.5;

  /// Projects a layout-space point [pt] into pixel-canvas coordinates.
  TownPoint layoutToCanvas(TownPoint pt) {
    final w = layoutToWorld(pt);
    return projectWorld(w.x, w.y, 0.0);
  }

  static const Set<String> _openLandmarks = {
    'town_square',
    'town_park',
    'town_beach',
    'bus_stop',
  };

  /// Returns the 3D lot center `(x, y, u, v)` for building [b], offset north-west
  /// from its street node so streets run cleanly in front of every door.
  ({double x, double y, double u, double v}) buildingLotWorld(
    TownBuilding b,
    TownLayout layout,
  ) {
    final node = layout.nodeById(b.nodeId);
    final nodePt = node != null
        ? (x: node.x, y: node.y)
        : const (x: 0.0, y: 0.0);
    final nw = layoutToWorld(nodePt);
    final isOpenLandmark = _openLandmarks.contains(b.id);
    final du = isOpenLandmark ? 0.0 : -0.35;
    final dv = isOpenLandmark ? -0.6 : -2.2;
    final u = nw.u + du;
    final v = nw.v + dv;
    final xy = uvToWorld(u, v);
    return (x: xy.x, y: xy.y, u: u, v: v);
  }

  /// Clamped pixel-canvas footprint rectangle for building [b] in [layout]
  /// (fallback used before bake).
  TownPicRect buildingRect(TownBuilding b, TownLayout layout) {
    final lot = buildingLotWorld(b, layout);
    final center = projectWorld(lot.x, lot.y, 0.0);
    final maxW = math.max(1.0, canvasW - 8.0);
    final maxH = math.max(1.0, canvasH - 8.0);
    final w = TownRoomArt.clampDouble(30.0, math.min(24.0, maxW), maxW);
    final h = TownRoomArt.clampDouble(28.0, math.min(24.0, maxH), maxH);
    final x = TownRoomArt.clampDouble(
      center.x - w * 0.5,
      4.0,
      canvasW - w - 4.0,
    );
    final y = TownRoomArt.clampDouble(
      center.y - h * 0.65,
      4.0,
      canvasH - h - 4.0,
    );
    return (x: x, y: y, w: w, h: h);
  }
}
