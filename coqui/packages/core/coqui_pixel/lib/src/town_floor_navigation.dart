part of 'town_room_runtime.dart';

/// Solid, axis-aligned furniture footprint in room picture coordinates.
/// Its edges and corners block the actor's foot anchor, including footprints
/// with zero width or height.
final class TownObstacleRect {
  const TownObstacleRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.id,
  }) : assert(left <= right),
       assert(top <= bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;
  final String? id;

  bool _sameBounds(TownObstacleRect other) =>
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom;

  bool _contains(TownPoint p) =>
      p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  bool _intersects(TownPoint a, TownPoint b) {
    var enter = 0.0;
    var exit = 1.0;
    // Clip the segment's parameter interval against both closed slabs.
    final dx = b.x - a.x;
    if (dx == 0) {
      if (a.x < left || a.x > right) return false;
    } else {
      final tLeft = (left - a.x) / dx;
      final tRight = (right - a.x) / dx;
      enter = math.max(enter, math.min(tLeft, tRight));
      exit = math.min(exit, math.max(tLeft, tRight));
    }
    final dy = b.y - a.y;
    if (dy == 0) {
      if (a.y < top || a.y > bottom) return false;
    } else {
      final tTop = (top - a.y) / dy;
      final tBottom = (bottom - a.y) / dy;
      enter = math.max(enter, math.min(tTop, tBottom));
      exit = math.min(exit, math.max(tTop, tBottom));
    }
    return enter <= exit;
  }

  List<_FloorEdge> _edges() {
    final tl = (x: left, y: top);
    final tr = (x: right, y: top);
    final br = (x: right, y: bottom);
    final bl = (x: left, y: bottom);
    return [
      _FloorEdge(tl, tr),
      _FloorEdge(tr, br),
      _FloorEdge(bl, br),
      _FloorEdge(tl, bl),
    ];
  }
}

final class _FloorEdge {
  _FloorEdge(this.a, this.b);

  final TownPoint a;
  final TownPoint b;

  double get minX => math.min(a.x, b.x);
  double get maxX => math.max(a.x, b.x);
  bool coversX(double x) => x >= minX && x <= maxX;

  double yAt(double x) {
    if (x == a.x) return a.y;
    if (x == b.x) return b.y;
    return a.y + (x - a.x) * (b.y - a.y) / (b.x - a.x);
  }

  double xAt(double y) {
    if (y == a.y) return a.x;
    if (y == b.y) return b.x;
    return a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y);
  }

  TownPoint project(TownPoint p) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final lengthSq = dx * dx + dy * dy;
    if (lengthSq == 0) return a;
    final t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSq;
    if (t <= 0) return a;
    if (t >= 1) return b;
    return (x: a.x + dx * t, y: a.y + dy * t);
  }
}

double _distanceSq(TownPoint a, TownPoint b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  return dx * dx + dy * dy;
}

bool _closer(TownPoint p, TownPoint? best, TownPoint aim) {
  if (best == null) return true;
  final distance = _distanceSq(p, aim);
  final bestDistance = _distanceSq(best, aim);
  if (distance != bestDistance) return distance < bestDistance;
  if (p.x != best.x) return p.x < best.x;
  return p.y < best.y;
}

// A free trapezoid between two columns of the floor grid. Its closure also
// describes the exact boundary to project onto, even between grid nodes.
final class _FloorCell {
  _FloorCell(this.left, this.right, this.top, this.bottom, this.node)
    : edges = [
        _FloorEdge((x: left, y: top.yAt(left)), (x: right, y: top.yAt(right))),
        _FloorEdge(
          (x: left, y: bottom.yAt(left)),
          (x: right, y: bottom.yAt(right)),
        ),
        _FloorEdge((x: left, y: top.yAt(left)), (x: left, y: bottom.yAt(left))),
        _FloorEdge(
          (x: right, y: top.yAt(right)),
          (x: right, y: bottom.yAt(right)),
        ),
      ];

  final double left;
  final double right;
  final _FloorEdge top;
  final _FloorEdge bottom;
  final int node;
  final List<_FloorEdge> edges;

  bool contains(TownPoint p) =>
      p.x >= left &&
      p.x <= right &&
      p.y >= top.yAt(p.x) &&
      p.y <= bottom.yAt(p.x);

  TownPoint project(TownPoint aim) {
    if (contains(aim)) return aim;
    var best = edges.first.project(aim);
    for (var i = 1; i < edges.length; i++) {
      final candidate = edges[i].project(aim);
      if (_closer(candidate, best, aim)) best = candidate;
    }
    return best;
  }

  _FloorEdge? alongSide(TownObstacleRect rect, _ObstacleSide side) {
    if (side == _ObstacleSide.left || side == _ObstacleSide.right) {
      final x = side == _ObstacleSide.left ? rect.left : rect.right;
      if (x < left || x > right) return null;
      final start = math.max(top.yAt(x), rect.top);
      final end = math.min(bottom.yAt(x), rect.bottom);
      if (start >= end) return null;
      return _FloorEdge((x: x, y: start), (x: x, y: end));
    }
    final y = side == _ObstacleSide.front ? rect.bottom : rect.top;
    // Intersect the horizontal side with the cell's four edges.
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    for (final edge in edges) {
      if (y < math.min(edge.a.y, edge.b.y) ||
          y > math.max(edge.a.y, edge.b.y)) {
        continue;
      }
      if (edge.a.y == edge.b.y) {
        minX = math.min(minX, edge.minX);
        maxX = math.max(maxX, edge.maxX);
      } else {
        final x = edge.xAt(y);
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
      }
    }
    final start = math.max(minX, rect.left);
    final end = math.min(maxX, rect.right);
    if (start >= end) return null;
    return _FloorEdge((x: start, y: y), (x: end, y: y));
  }
}

enum _ObstacleSide {
  front,
  left,
  right,
  back;

  bool faces(TownObstacleRect rect, TownPoint p) => switch (this) {
    front => p.y > rect.bottom,
    left => p.x < rect.left,
    right => p.x > rect.right,
    back => p.y < rect.top,
  };
}

final class _FloorGrid {
  final nodes = <TownPoint>[];
  final neighbors = <List<int>>[];
  final cells = <_FloorCell>[];

  int add(TownPoint point) {
    final index = nodes.length;
    nodes.add(point);
    neighbors.add([]);
    return index;
  }

  void link(int a, int b) {
    neighbors[a].add(b);
    neighbors[b].add(a);
  }
}

final class _TownFloorNavigation {
  _TownFloorNavigation(List<TownPoint> polygon, this.obstacles)
    : floorEdges = [
        for (var i = 0; i < polygon.length; i++)
          _FloorEdge(polygon[i], polygon[(i + 1) % polygon.length]),
      ];

  // Move an otherwise optimal projection off a solid boundary by at most a
  // ten-thousandth of a picture pixel. Shorten that offset in narrow passages.
  static const _clearance = 0.0001;

  final List<_FloorEdge> floorEdges;
  final List<TownObstacleRect> obstacles;
  late final _FloorGrid grid = _buildGrid();

  bool _onFloor(TownPoint p) {
    var inside = false;
    for (final edge in floorEdges) {
      final a = edge.a;
      final b = edge.b;
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lengthSq = dx * dx + dy * dy;
      final t = lengthSq == 0
          ? 0.0
          : (((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSq).clamp(0.0, 1.0);
      final ex = p.x - (a.x + t * dx);
      final ey = p.y - (a.y + t * dy);
      if (ex * ex + ey * ey <= 1e-24) return true;
      if ((a.y > p.y) != (b.y > p.y) && p.x < edge.xAt(p.y)) {
        inside = !inside;
      }
    }
    return inside;
  }

  bool contains(TownPoint p) {
    for (final obstacle in obstacles) {
      if (obstacle._contains(p)) return false;
    }
    return _onFloor(p);
  }

  bool hasSight(TownPoint a, TownPoint b) {
    for (final obstacle in obstacles) {
      if (obstacle._intersects(a, b)) return false;
    }
    if (!_onFloor(a) || !_onFloor(b)) return false;
    if (a == b) return true;

    // The floor status can only change at a polygon edge intersection.
    // Check each intervening interval, including at concave vertex touches.
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final cuts = <double>[0, 1];
    for (final edge in floorEdges) {
      final ex = edge.b.x - edge.a.x;
      final ey = edge.b.y - edge.a.y;
      final ax = edge.a.x - a.x;
      final ay = edge.a.y - a.y;
      final cross = dx * ey - dy * ex;
      if (cross != 0) {
        final t = (ax * ey - ay * ex) / cross;
        // Split at the edge's supporting line. Testing the edge parameter
        // against [0, 1] can discard both incident edges at a rounded vertex.
        // Extra cuts only subdivide intervals whose floor status is constant.
        if (t > 0 && t < 1) cuts.add(t);
      } else if (ax * dy == ay * dx) {
        final horizontal = dx.abs() >= dy.abs();
        final t0 = horizontal ? ax / dx : ay / dy;
        final t1 = horizontal ? (edge.b.x - a.x) / dx : (edge.b.y - a.y) / dy;
        if (t0 > 0 && t0 < 1) cuts.add(t0);
        if (t1 > 0 && t1 < 1) cuts.add(t1);
      }
    }
    cuts.sort();
    for (var i = 1; i < cuts.length; i++) {
      final middle = (cuts[i - 1] + cuts[i]) / 2;
      if (!_onFloor((x: a.x + dx * middle, y: a.y + dy * middle))) {
        return false;
      }
    }
    return true;
  }

  _FloorGrid _buildGrid() {
    final result = _FloorGrid();
    final edges = [
      ...floorEdges,
      for (final rect in obstacles) ...rect._edges(),
    ];
    // Between consecutive columns, floor and footprint edges cannot change
    // their vertical order. Split at the sloped wall crossings as well.
    final xEvents = {for (final edge in floorEdges) edge.a.x};
    for (final rect in obstacles) {
      xEvents.addAll([rect.left, rect.right]);
      for (final edge in floorEdges) {
        if (edge.a.y == edge.b.y) continue;
        for (final y in [rect.top, rect.bottom]) {
          if (y <= math.min(edge.a.y, edge.b.y) ||
              y >= math.max(edge.a.y, edge.b.y)) {
            continue;
          }
          final x = edge.xAt(y);
          if (x > rect.left && x < rect.right) xEvents.add(x);
        }
      }
    }
    final columns = xEvents.toList()..sort();

    List<int> portals(double x) {
      final ys = <double>{};
      for (final edge in edges) {
        if (!edge.coversX(x)) continue;
        ys.add(edge.yAt(x));
        if (edge.minX == edge.maxX) ys.add(edge.b.y);
      }
      final levels = ys.toList()..sort();
      final indices = <int>[];
      void add(double y) {
        final point = (x: x, y: y);
        if (!contains(point)) return;
        final idx = result.add(point);
        if (indices.isNotEmpty && hasSight(result.nodes[indices.last], point)) {
          result.link(indices.last, idx);
        }
        indices.add(idx);
      }

      for (var i = 0; i < levels.length; i++) {
        if (i > 0) {
          final low = levels[i - 1];
          final high = levels[i];
          final offset = math.min(_clearance, (high - low) / 4);
          add(low + offset);
          add((low + high) / 2);
          add(high - offset);
        }
        add(levels[i]);
      }
      return indices;
    }

    var leftPortals = portals(columns.first);
    for (var i = 1; i < columns.length; i++) {
      final left = columns[i - 1];
      final right = columns[i];
      final rightPortals = portals(right);
      final x = (left + right) / 2;
      // Edge order is constant inside each slab. The midpoint row samples
      // every free interval, including passages thinner than one pixel.
      final tracks = [
        for (final edge in edges)
          if (x > edge.minX && x < edge.maxX) (edge: edge, y: edge.yAt(x)),
      ];
      mergeSort(tracks, compare: (a, b) => a.y.compareTo(b.y));

      for (var row = 1; row < tracks.length; row++) {
        final top = tracks[row - 1];
        final bottom = tracks[row];
        if (top.y == bottom.y) continue;
        final center = (x: x, y: (top.y + bottom.y) / 2);
        if (!contains(center)) continue;
        final index = result.add(center);
        final cell = _FloorCell(left, right, top.edge, bottom.edge, index);
        result.cells.add(cell);
        final leftNodes = leftPortals
            .where((portal) => cell.contains(result.nodes[portal]))
            .toList(growable: false);
        final rightNodes = rightPortals
            .where((portal) => cell.contains(result.nodes[portal]))
            .toList(growable: false);
        for (final portal in [...leftNodes, ...rightNodes]) {
          if (hasSight(center, result.nodes[portal])) {
            result.link(index, portal);
          }
        }
        for (final a in leftNodes) {
          for (final b in rightNodes) {
            if (hasSight(result.nodes[a], result.nodes[b])) result.link(a, b);
          }
        }
      }
      leftPortals = rightPortals;
    }
    return result;
  }

  TownPoint _nudgeIntoCell(TownPoint p, _FloorCell cell) {
    final inside = grid.nodes[cell.node];
    if (hasSight(p, inside)) return p;
    final dx = inside.x - p.x;
    final dy = inside.y - p.y;
    final t = math.min(0.5, _clearance / math.sqrt(dx * dx + dy * dy));
    final point = (x: p.x + dx * t, y: p.y + dy * t);
    return hasSight(point, inside) ? point : inside;
  }

  ({TownPoint point, int node})? _nearest(TownPoint aim, List<int>? parents) {
    TownPoint? best;
    var node = -1;
    for (final cell in grid.cells) {
      if (parents != null && parents[cell.node] < 0) continue;
      final projection = cell.project(aim);
      if (best != null &&
          _distanceSq(projection, aim) > _distanceSq(best, aim)) {
        continue;
      }
      final candidate = _nudgeIntoCell(projection, cell);
      if (_closer(candidate, best, aim)) {
        best = candidate;
        node = cell.node;
      }
    }
    if (best == null) return null;
    return (point: best, node: node);
  }

  TownPoint? clamp(TownPoint p) => contains(p) ? p : _nearest(p, null)?.point;

  TownPoint? standSpot(TownObstacleRect obstacle, TownPoint? from) {
    if (from != null && !contains(from)) return null;
    final parents = from == null ? null : _search(from, null);
    final aim =
        from ?? (x: (obstacle.left + obstacle.right) / 2, y: obstacle.bottom);
    TownPoint? best;
    for (final side in _ObstacleSide.values) {
      for (final cell in grid.cells) {
        if (parents != null && parents[cell.node] < 0) continue;
        if (!side.faces(obstacle, grid.nodes[cell.node])) continue;
        final span = cell.alongSide(obstacle, side);
        if (span == null) continue;
        final point = _nudgeIntoCell(span.project(aim), cell);
        if (_closer(point, best, aim)) best = point;
      }
      if (side == _ObstacleSide.front && best != null) return best;
    }
    return best;
  }

  List<TownPoint> findPath(TownPoint start, TownPoint goal) {
    final s = clamp(start);
    if (s == null) return [];
    final g = clamp(goal);
    if (g == null) return [s];
    if (hasSight(s, g)) return [s, g];

    final parents = _search(s, g);
    final end = grid.nodes.length + 1;
    final TownPoint target;
    int previous;
    if (parents[end] >= 0) {
      previous = parents[end];
      target = g;
    } else {
      final closest = _nearest(goal, parents);
      if (closest == null || !_closer(closest.point, s, goal)) return [s];
      previous = closest.node;
      target = closest.point;
    }

    final reversed = [target];
    while (previous < grid.nodes.length) {
      reversed.add(grid.nodes[previous]);
      previous = parents[previous];
    }
    reversed.add(s);

    final path = [s];
    for (var i = reversed.length - 1; i > 0;) {
      var next = 0;
      while (next < i - 1 && !hasSight(reversed[i], reversed[next])) {
        next++;
      }
      path.add(reversed[next]);
      i = next;
    }
    return path;
  }

  List<int> _search(TownPoint start, TownPoint? goal) {
    final startIndex = grid.nodes.length;
    final goalIndex = startIndex + 1;
    final parents = List<int>.filled(goalIndex + 1, -1);
    final costs = List<double>.filled(goalIndex + 1, double.infinity);
    final queue = HeapPriorityQueue<({int node, double cost, double estimate})>(
      (a, b) {
        final byEstimate = a.estimate.compareTo(b.estimate);
        return byEstimate == 0 ? a.node.compareTo(b.node) : byEstimate;
      },
    );

    void relax(int from, int to, TownPoint a, TownPoint b) {
      final cost = costs[from] + math.sqrt(_distanceSq(a, b));
      if (cost >= costs[to]) return;
      costs[to] = cost;
      parents[to] = from;
      final heuristic = goal == null ? 0.0 : math.sqrt(_distanceSq(b, goal));
      queue.add((node: to, cost: cost, estimate: cost + heuristic));
    }

    costs[startIndex] = 0;
    // Connect the exact off-grid start. Connecting by sight also covers starts
    // lying on a cell edge or polygon vertex.
    for (var i = 0; i < startIndex; i++) {
      final point = grid.nodes[i];
      if (hasSight(start, point)) relax(startIndex, i, start, point);
    }
    while (queue.isNotEmpty) {
      final next = queue.removeFirst();
      final node = next.node;
      if (node == goalIndex) break;
      if (next.cost != costs[node]) continue;
      final point = grid.nodes[node];
      if (goal != null && hasSight(point, goal)) {
        relax(node, goalIndex, point, goal);
      }
      for (final neighbor in grid.neighbors[node]) {
        relax(node, neighbor, point, grid.nodes[neighbor]);
      }
    }
    return parents;
  }
}

// A cursor over one actor's route. The two live movers can interleave their
// ticks without either rebuilding the other's path.
final class _TownRoute {
  _TownRoute(TownPoint start, this.target, this.path)
    : position = path.isEmpty ? start : path.first;

  TownPoint position;
  final TownPoint target;
  final List<TownPoint> path;
  var _next = 1;

  bool matches(TownPoint current, TownPoint goal) =>
      position == current && target == goal;

  TownPoint advance(double maxStep) {
    if (_next >= path.length) return position;
    final next = path[_next];
    final length = math.sqrt(_distanceSq(position, next));
    if (length <= maxStep) {
      position = next;
      _next++;
    } else {
      final t = maxStep / length;
      position = (
        x: position.x + (next.x - position.x) * t,
        y: position.y + (next.y - position.y) * t,
      );
    }
    return position;
  }
}
