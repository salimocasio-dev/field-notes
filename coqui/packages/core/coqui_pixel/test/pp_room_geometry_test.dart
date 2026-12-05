import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

import 'support/extra_build.dart';

PpEngine _engine(double yaw) =>
    PpEngine(w: 108, h: 104, s: 12, originX: .5, originY: .5, yaw: yaw)
      ..zb.fillRange(0, 108 * 104, -100);

int _index(PpEngine e, Projected p) => p.sy.truncate() * e.W + p.sx.truncate();

void main() {
  test(
    'explicit camera yaw zero preserves existing scene color and depth bits',
    () {
      final original = extraEngine();
      final explicit = PpEngine(
        w: original.W,
        h: original.H,
        s: original.S,
        originY: 10,
        shadowX: .9,
        shadowY: -.1,
        yaw: 0,
      );
      final a = drawExtraScene(original, PpBuild(original)).stages;
      final b = drawExtraScene(explicit, PpBuild(explicit)).stages;
      for (final name in a.keys) {
        expect(b[name]!.pix, a[name]!.pix, reason: name);
        expect(
          b[name]!.zb.buffer.asUint32List(),
          a[name]!.zb.buffer.asUint32List(),
          reason: name,
        );
      }
    },
  );

  for (var turn = 0; turn < 4; turn++) {
    final yaw = turn * math.pi / 2;
    group('camera quarter turn $turn', () {
      test('rotates camera axes and depth and inverts ground projection', () {
        final e = _engine(yaw), base = _engine(0);
        final (cx, cy) = const [(2, 3), (3, -2), (-2, -3), (-3, 2)][turn];
        final expected = base.project(cx, cy, 4);
        final actual = e.project(2, 3, 4);
        expect(actual.sx, closeTo(expected.sx, 1e-10));
        expect(actual.sy, closeTo(expected.sy, 1e-10));
        expect(actual.d, closeTo(expected.d, 1e-10));
        final ground = e.project(2, 3, 0);
        final world = e.unproject(ground.sx, ground.sy);
        expect(world.x, closeTo(2, 1e-10));
        expect(world.y, closeTo(3, 1e-10));
      });

      test('picks the frontmost depth of an angled, zero-thickness wall', () {
        final e = _engine(yaw);
        const angle = .22;
        final halfX = 2 * math.cos(angle), halfY = 2 * math.sin(angle);
        final wall = e.projectBox(
          (x: -2, y: 0, z: 0),
          (x: 2, y: 0, z: 3),
          yaw: angle,
        );
        final front = e.project(halfX, halfY, 3);
        final center = e.project(.4 * halfX, .4 * halfY, 2.1);
        expect(wall.corners, hasLength(8));
        expect(() => wall.corners.clear(), throwsUnsupportedError);
        expect(wall.corners.last, front);
        expect(
          wall.frontDepthAt(center.sx, center.sy),
          closeTo(center.d, 1e-10),
        );
        expect(wall.frontDepthAt(front.sx, front.sy), closeTo(front.d, 1e-10));
        expect(wall.frontDepthAt(wall.maxX + .1, center.sy), isNull);
        // A corner of the screen rectangle can be outside the wall itself.
        final emptyCorners = [
          wall.frontDepthAt(wall.minX, wall.minY),
          wall.frontDepthAt(wall.minX, wall.maxY),
          wall.frontDepthAt(wall.maxX, wall.minY),
          wall.frontDepthAt(wall.maxX, wall.maxY),
        ];
        expect(emptyCorners, contains(isNull));
      });

      test('fast block and sampled boxes expose the camera-facing sides', () {
        final e = _engine(yaw);
        final b = PpBuild(e);
        final outline = e.projectBox((x: -1, y: -1, z: 0), (x: 1, y: 1, z: 2));
        final cameraDepth = outline.frontDepthAt(e.OX, e.OY)!;
        const c = [200, 140, 90];

        b.fastBlock(-1, -1, 0, 1, 1, 2, c);
        final pixel = _index(e, (sx: e.OX, sy: e.OY, d: 0));
        expect(e.zb[pixel], closeTo(cameraDepth, 1e-6));
        for (final draw in [
          () => b.block(-1, -1, 0, 1, 1, 2, c),
          () => e.box(-1, -1, 0, 1, 1, 2, c),
        ]) {
          e.zb.fillRange(0, e.zb.length, -100);
          draw();
          expect(e.zb[pixel], closeTo(cameraDepth, .11));
        }
      });

      test(
        'turnedBox culls sides relative to the camera and honors face colors',
        () {
          final e = _engine(yaw);
          final faces = <String>{};
          const top = 0xff785634;
          PpBuild(e).turnedBox(0, 0, 0, 2, 1, .8, .1, [130, 170, 140], (
            s,
            t,
            z,
            face,
          ) {
            faces.add(face);
            expect(s, inInclusiveRange(-1, 1));
            expect(t, inInclusiveRange(-.8, .8));
            expect(z, inInclusiveRange(0, 2));
            return face == 'top' ? top : 0;
          });
          final visible = const [
            ['front', 'right'],
            ['front', 'left'],
            ['back', 'left'],
            ['back', 'right'],
          ][turn];
          expect(faces, {'top', ...visible});
          expect(e.pix, contains(top));
          expect(e.pix.any((c) => c != 0 && c != top), isTrue);
        },
      );

      test('drum samples a front arc and colors its top disc', () {
        final e = _engine(yaw);
        const r = 1.3, top = 0xff62b410;
        var topSamples = 0;
        PpBuild(e).drum(0, 0, 0, 2, r, [80, 130, 150], (dx, dy) {
          topSamples++;
          expect(dx * dx + dy * dy, lessThanOrEqualTo(r * r));
          return dx > 0 ? top : 0;
        });
        expect(topSamples, greaterThan(0));
        expect(e.pix, contains(top));
        final angle = yaw + math.pi / 4;
        final p = e.project(r * math.cos(angle), r * math.sin(angle), 1);
        final pixel = _index(e, p);
        expect(e.zb[pixel], closeTo(p.d, .09));
        expect(e.pix[pixel], isNot(anyOf(0, top)));
      });
    });
  }

  test(
    'overlapping boxes can swap depth order within the same screen bounds',
    () {
      final e = _engine(0);
      final xWall = e.projectBox((x: 0, y: -2, z: 0), (x: 0, y: 2, z: 3));
      final yWall = e.projectBox((x: -2, y: 0, z: 0), (x: 2, y: 0, z: 3));
      final sy = e.project(0, 0, 1.5).sy;
      for (final offset in [-6.0, 6.0]) {
        final sx = e.OX + offset;
        final xd = xWall.frontDepthAt(sx, sy)!;
        final yd = yWall.frontDepthAt(sx, sy)!;
        expect(xd.compareTo(yd).sign, -offset.sign);
      }
    },
  );

  test('arbitrary yaw and oblique box yaw round-trip a box point', () {
    final e = _engine(.31);
    final box = e.projectBox(
      (x: 0, y: -1, z: 1),
      (x: 4, y: 1, z: 2),
      yaw: math.pi / 2,
    );
    // Local max-x/min-y at z=2 rotates from (4, -1) to (3, 2).
    final corner = e.project(3, 2, 2);
    expect(box.maxDepth, closeTo(corner.d, 1e-10));
    expect(box.frontDepthAt(corner.sx, corner.sy), closeTo(corner.d, 1e-10));
    final center = e.project(2, 0, 2);
    expect(box.frontDepthAt(center.sx, center.sy), closeTo(center.d, 1e-10));
    expect(box.frontDepthAt(box.minX - 1, center.sy), isNull);
    expect(box.frontDepthAt(center.sx, double.nan), isNull);
  });

  test(
    'planeQuad uses pixel centers, transparent holes and strict Float32 depth',
    () {
      final e = _engine(.41), b = PpBuild(e);
      const red = 0xff0000c8, blue = 0xffc80000;
      const plane = [.23, -2, 0], du = [0, 4, 0], dv = [0, 0, 3];
      final hit = e.projectBox((x: .23, y: -2, z: 0), (x: .23, y: 2, z: 3));
      final opaque = _index(e, e.project(.23, -1, 1.5));
      final transparent = _index(e, e.project(.23, 1, 1.5));
      b.planeQuad(plane, du, dv, (a, v) => a < .5 ? red : 0);
      final depth = hit.frontDepthAt(opaque % e.W + .5, opaque ~/ e.W + .5)!;
      expect(e.pix[opaque], red);
      expect(e.zb[opaque], (Float32List(1)..[0] = depth)[0]);
      expect(e.pix[transparent], 0);
      expect(e.zb[transparent], -100);
      b.planeQuad(plane, du, dv, (_, _) => blue);
      expect(e.pix[opaque], red);
      expect(e.pix[transparent], blue);
      expect(e.zb[transparent], greaterThan(-100));
    },
  );

  test('edge-on planeQuad never calls its color callback', () {
    final e = _engine(0);
    PpBuild(e).planeQuad([0, 0, 0], [1, 1, 0], [0, 0, 1], (_, _) {
      fail('edge-on plane');
    });
    expect(e.pix, everyElement(0));
  });
}
