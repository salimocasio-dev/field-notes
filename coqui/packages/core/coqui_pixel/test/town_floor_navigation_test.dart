import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

TownRoomLayout _layout({List<TownPoint> polygon = const []}) => TownRoomLayout(
  id: 'room',
  buildingId: 'house',
  level: CefrLevel.a1,
  sizeW: 100,
  sizeH: 100,
  walkablePolygon: polygon,
);

const _table = TownObstacleRect(
  id: 'table',
  left: 40,
  top: 40,
  right: 60,
  bottom: 60,
);

// Independent separating axis test: the segment normal provides the third
// axis alongside the two rectangle axes. Touching a closed edge is a hit.
bool _intersects(TownPoint a, TownPoint b, TownObstacleRect rect) {
  if (math.max(a.x, b.x) < rect.left ||
      math.min(a.x, b.x) > rect.right ||
      math.max(a.y, b.y) < rect.top ||
      math.min(a.y, b.y) > rect.bottom) {
    return false;
  }
  double side(double x, double y) =>
      (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
  final corners = [
    side(rect.left, rect.top),
    side(rect.right, rect.top),
    side(rect.left, rect.bottom),
    side(rect.right, rect.bottom),
  ];
  return !corners.every((s) => s > 0) && !corners.every((s) => s < 0);
}

void _expectClear(List<TownPoint> path, List<TownObstacleRect> obstacles) {
  for (var i = 1; i < path.length; i++) {
    for (final obstacle in obstacles) {
      final from = path[i - 1];
      final to = path[i];
      expect(
        _intersects(from, to, obstacle),
        isFalse,
        reason: '$from to $to intersects footprint ${obstacle.id}',
      );
    }
  }
}

final class _CountingRuntime extends TownRoomRuntime {
  _CountingRuntime() : super(layout: _layout(), obstacles: const [_table]);
  var searches = 0;

  @override
  List<TownPoint> findPath(TownPoint start, TownPoint goal) {
    searches++;
    return super.findPath(start, goal);
  }
}

void main() {
  test('footprints are frozen and include their edges and corners', () {
    final source = [_table];
    final runtime = TownRoomRuntime(layout: _layout(), obstacles: source);
    source.clear();
    expect(runtime.obstacles.single.id, 'table');
    expect(runtime.obstacles.clear, throwsUnsupportedError);
    expect(runtime.isWalkable(40, 50), isFalse);
    expect(runtime.isWalkable(40, 40), isFalse);
    expect(runtime.isWalkable(39.999, 50), isTrue);
    expect(runtime.isSegmentWalkable((x: 10, y: 40), (x: 90, y: 40)), isFalse);
    expect(runtime.isSegmentWalkable((x: 30, y: 50), (x: 50, y: 30)), isFalse);
    expect(runtime.isSegmentWalkable((x: 0, y: 0), (x: 100, y: 0)), isTrue);
  });

  test(
    'routes around a table with exact off-grid endpoints and direct sight',
    () {
      final runtime = TownRoomRuntime(
        layout: _layout(),
        obstacles: const [_table],
      );
      const a = (x: 12.75, y: 51.25);
      const b = (x: 88.625, y: 48.125);
      final route = runtime.findPath(a, b);
      expect(route.first, a);
      expect(route.last, b);
      expect(route.length, greaterThan(2));
      for (final point in route.skip(1).take(route.length - 2)) {
        expect((point.y - 50).abs(), closeTo(10, 0.001));
      }
      _expectClear(route, runtime.obstacles);
      expect(runtime.findPath(a, b), route);
      expect(
        TownRoomRuntime(
          layout: _layout(),
          obstacles: const [_table],
        ).findPath(a, b),
        route,
      );
      const visible = (x: 23.125, y: 77.875);
      expect(runtime.findPath(a, visible), [a, visible]);
    },
  );

  test('routes through clutter without crossing a very thin cabinet', () {
    const obstacles = [
      TownObstacleRect(id: 'counter', left: 20, top: 0, right: 30, bottom: 67),
      TownObstacleRect(id: 'island', left: 42, top: 45, right: 55, bottom: 100),
      TownObstacleRect(
        id: 'thin cabinet',
        left: 68.50000001,
        top: 0,
        right: 68.50000002,
        bottom: 77,
      ),
      TownObstacleRect(id: 'chair', left: 78, top: 78, right: 96, bottom: 96),
    ];
    final runtime = TownRoomRuntime(layout: _layout(), obstacles: obstacles);
    expect(runtime.isSegmentWalkable((x: 60, y: 60), (x: 90, y: 60)), isFalse);
    const a = (x: 10.0, y: 35.0);
    const b = (x: 97.75, y: 19.25);
    final route = runtime.findPath(a, b);
    expect(route.first, a);
    expect(route.last, b);
    expect(route.length, greaterThan(4));
    _expectClear(route, obstacles);
    final reversed = TownRoomRuntime(
      layout: _layout(),
      obstacles: obstacles.reversed.toList(),
    );
    expect(reversed.findPath(a, b), route);
  });

  test('a passage narrower than the projection clearance stays open', () {
    const obstacles = [
      TownObstacleRect(left: 40, top: 0, right: 60, bottom: 49.99999),
      TownObstacleRect(left: 40, top: 50.00001, right: 60, bottom: 100),
    ];
    final runtime = TownRoomRuntime(layout: _layout(), obstacles: obstacles);
    const a = (x: 25.75, y: 10.25);
    const b = (x: 75.75, y: 90.25);
    final route = runtime.findPath(a, b);
    expect(route.first, a);
    expect(route.last, b);
    _expectClear(route, obstacles);
    final projection = runtime.clampToWalkable(50, 49.98);
    expect(projection.x, closeTo(50, 0.0001));
    expect(projection.y, inExclusiveRange(49.99999, 50.00001));
  });

  test('projection uses the nearest exposed edge and overlapping corner', () {
    final runtime = TownRoomRuntime(
      layout: _layout(),
      obstacles: const [_table],
    );
    final edge = runtime.clampToWalkable(59, 52);
    expect(edge.x, inExclusiveRange(60, 60.001));
    expect(edge.y, closeTo(52, 0.0001));
    expect(runtime.clampToWalkable(edge.x, edge.y), edge);

    const cross = [
      TownObstacleRect(left: 10, top: 40, right: 90, bottom: 60),
      TownObstacleRect(left: 40, top: 10, right: 60, bottom: 90),
    ];
    final overlap = TownRoomRuntime(layout: _layout(), obstacles: cross);
    final corner = overlap.clampToWalkable(49, 48);
    expect(corner.x, inExclusiveRange(39.999, 40));
    expect(corner.y, inExclusiveRange(39.999, 40));
    _expectClear([corner, corner], cross);
    final reversed = TownRoomRuntime(
      layout: _layout(),
      obstacles: cross.reversed.toList(),
    );
    expect(reversed.clampToWalkable(50, 50), overlap.clampToWalkable(50, 50));
  });

  test('projection considers an intersection with a sloped wall', () {
    final runtime = TownRoomRuntime(
      layout: _layout(
        polygon: const [(x: 0, y: 0), (x: 100, y: 0), (x: 0, y: 100)],
      ),
      obstacles: const [
        TownObstacleRect(left: 40, top: 0, right: 90, bottom: 100),
      ],
    );
    final point = runtime.clampToWalkable(75, 75);
    expect(point.x, inExclusiveRange(39.999, 40));
    expect(point.y, closeTo(60, 0.0001));
    expect(point.x + point.y, lessThanOrEqualTo(100.00000001));
  });

  test('a disconnected goal stops at the closest reachable point off grid', () {
    const obstacles = [
      TownObstacleRect(left: 50.125, top: 0, right: 50.125, bottom: 100),
    ];
    final runtime = TownRoomRuntime(layout: _layout(), obstacles: obstacles);
    const a = (x: 19.125, y: 27.75);
    const b = (x: 80.25, y: 62.625);
    final route = runtime.findPath(a, b);
    expect(route.first, a);
    expect(route.last.x, inExclusiveRange(50.124, 50.125));
    expect(route.last.y, closeTo(b.y, 0.0001));
    _expectClear(route, obstacles);
    expect(runtime.findPath(a, b), route);
  });

  test(
    'smoothing respects a concave floor and preserves the empty-obstacle API',
    () {
      const notch = [
        (x: 0.0, y: 0.0),
        (x: 100.0, y: 0.0),
        (x: 100.0, y: 100.0),
        (x: 65.0, y: 100.0),
        (x: 65.0, y: 30.0),
        (x: 35.0, y: 30.0),
        (x: 35.0, y: 100.0),
        (x: 0.0, y: 100.0),
      ];
      const obstacles = [
        TownObstacleRect(left: 45, top: 0, right: 55, bottom: 24),
      ];
      const a = (x: 15.125, y: 75.0);
      const b = (x: 85.375, y: 80.0);
      final layout = _layout(polygon: notch);
      final route = TownRoomRuntime(
        layout: layout,
        obstacles: obstacles,
      ).findPath(a, b);
      expect(route.first, a);
      expect(route.last, b);
      _expectClear(route, obstacles);
      _expectClear(route, const [
        TownObstacleRect(
          left: 35.000001,
          top: 30.000001,
          right: 64.999999,
          bottom: 100,
        ),
      ]);
      final legacy = TownRoomRuntime(layout: layout);
      final empty = TownRoomRuntime(layout: layout, obstacles: []);
      expect(legacy.findPath(a, b), [
        a,
        (x: 35.0, y: 30.0),
        (x: 65.0, y: 30.0),
        b,
      ]);
      expect(empty.findPath(a, b), legacy.findPath(a, b));
      expect(empty.moveTowards(a, b, 25), legacy.moveTowards(a, b, 25));
    },
  );

  test(
    'stand spots use the front or a reachable side when the front is blocked',
    () {
      final runtime = TownRoomRuntime(
        layout: _layout(),
        obstacles: const [_table],
      );
      final front = runtime.standSpotForObstacle(_table)!;
      expect(front.y, inExclusiveRange(60, 60.001));
      expect(front.x, closeTo(50, 0.0001));

      const wall = TownObstacleRect(left: 55, top: 0, right: 65, bottom: 100);
      const frontBlock = TownObstacleRect(
        left: 20,
        top: 55,
        right: 70,
        bottom: 70,
      );
      const from = (x: 20.0, y: 32.0);
      final obstructed = TownRoomRuntime(
        layout: _layout(),
        obstacles: const [_table, wall, frontBlock],
      );
      final side = obstructed.standSpotForObstacle(_table, from: from)!;
      expect(side.x, inExclusiveRange(39.999, 40));
      final route = obstructed.findPath(from, side);
      expect(route.last, side);
      _expectClear(route, obstructed.obstacles);

      const displayCase = TownObstacleRect(
        left: 65,
        top: 30,
        right: 80,
        bottom: 60,
      );
      expect(obstructed.standSpotForObstacle(displayCase, from: from), isNull);
      expect(
        runtime.standSpotForObstacle(_table, from: (x: 50, y: 50)),
        isNull,
      );
    },
  );

  test('a segment crossing two decimal notch vertices stays blocked', () {
    final runtime = TownRoomRuntime(
      layout: _layout(
        polygon: const [
          (x: 0.1, y: 0.6),
          (x: 90.1, y: 20.6),
          (x: 100.1, y: 100.6),
          (x: 68.6, y: 93.6),
          (x: 39.1, y: 32.6),
          (x: 28.6, y: 18.6),
          (x: 21.1, y: 28.6),
          (x: 19.1, y: 82.6),
          (x: 10.1, y: 80.6),
        ],
      ),
      obstacles: const [TownObstacleRect(left: 6, top: 5, right: 8, bottom: 7)],
    );
    const a = (x: 7.6, y: 25.6);
    const b = (x: 88.6, y: 43.6);
    // The chord leaves the floor between (21.1, 28.6) and (39.1, 32.6).
    expect(runtime.isWalkable(30.1, 30.6), isFalse);
    expect(runtime.isSegmentWalkable(a, b), isFalse);
    expect(runtime.isSegmentWalkable(b, a), isFalse);
  });

  test('a fully covered floor has explicit behavior', () {
    const cover = TownObstacleRect(left: 0, top: 0, right: 100, bottom: 100);
    final runtime = TownRoomRuntime(
      layout: _layout(),
      obstacles: const [cover],
    );
    const a = (x: 5.0, y: 5.0);
    const b = (x: 80.0, y: 80.0);
    expect(runtime.isWalkable(a.x, a.y), isFalse);
    expect(() => runtime.clampToWalkable(a.x, a.y), throwsStateError);
    expect(runtime.findPath(a, b), isEmpty);
    expect(runtime.standSpotForObstacle(cover), isNull);
    expect(runtime.moveTowards(a, b, 4.5), a);
  });

  test('two interleaved movers reuse their routes and each step is safe', () {
    final runtime = _CountingRuntime();
    const aGoal = (x: 90.0, y: 50.0);
    const bGoal = (x: 5.0, y: 51.0);
    var a = (x: 5.0, y: 50.0);
    var b = (x: 90.0, y: 51.0);
    for (var tick = 0; tick < 45; tick++) {
      final nextA = runtime.moveTowards(a, aGoal, 4.5);
      final nextB = runtime.moveTowards(b, bGoal, 4.2);
      _expectClear([a, nextA], runtime.obstacles);
      _expectClear([b, nextB], runtime.obstacles);
      expect(
        math.sqrt(math.pow(a.x - nextA.x, 2) + math.pow(a.y - nextA.y, 2)),
        lessThanOrEqualTo(4.500000001),
      );
      a = nextA;
      b = nextB;
    }
    expect(a, aGoal);
    expect(b, bGoal);
    expect(runtime.searches, 2);
  });
}
