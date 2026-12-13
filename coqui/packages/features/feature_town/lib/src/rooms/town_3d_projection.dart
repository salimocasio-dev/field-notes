// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:math' as math;
import 'dart:ui' show Color;

/// Projected screen coordinates `(sx, sy)` and isometric depth `d` of a 3D world point.
typedef Town3dProjected = ({double sx, double sy, double d});

/// Unprojected ground coordinates `(x, y)` at `z = 0` under a screen position.
typedef Town3dUnprojected = ({double x, double y});

/// 3D world-space point `(x, y, z)` in meters.
typedef Town3dWorldPoint = ({double x, double y, double z});

/// Projected corners, screen bounds, and exact 3D slab ray-intersection for a box.
final class Town3dProjectedBox {
  Town3dProjectedBox._(List<Town3dProjected> corners, this._depthAt)
    : corners = List.unmodifiable(corners),
      minX = corners.map((p) => p.sx).reduce(math.min),
      maxX = corners.map((p) => p.sx).reduce(math.max),
      minY = corners.map((p) => p.sy).reduce(math.min),
      maxY = corners.map((p) => p.sy).reduce(math.max),
      minDepth = corners.map((p) => p.d).reduce(math.min),
      maxDepth = corners.map((p) => p.d).reduce(math.max);

  final List<Town3dProjected> corners;
  final double minX, maxX, minY, maxY, minDepth, maxDepth;
  final double? Function(double, double) _depthAt;

  /// Depth of the frontmost intersection of the screen ray with this box.
  /// Null means the ray misses the box. For overlapping hits, larger wins.
  double? frontDepthAt(double sx, double sy) {
    if (!sx.isFinite ||
        !sy.isFinite ||
        sx < minX ||
        sx > maxX ||
        sy < minY ||
        sy > maxY) {
      return null;
    }
    return _depthAt(sx, sy);
  }
}

/// Pure-Dart isometric camera projection, hit-testing, and smooth continuous
/// shading for Town 3D rooms (zero pixel-buffer allocation).
final class Town3dProjection {
  Town3dProjection({
    required int w,
    required int h,
    required double s,
    double originX = 0.0,
    double originY = 0.0,
    double shadowX = 1.3,
    double shadowY = -0.12,
    this.yaw = 0.0,
  }) : W = w,
       H = h,
       S = s,
       OX = w / 2 + originX,
       OY = h / 2 + originY,
       SHADOW_X = shadowX,
       SHADOW_Y = shadowY;

  final int W, H;
  final double S;
  final double SIN = 0.5;
  final double COS = math.sqrt(3) / 2;
  final double R2 = math.sqrt2;
  final double OX, OY;
  final double SHADOW_X, SHADOW_Y;

  /// Camera rotation in radians about `+Z`.
  final double yaw;
  late final double _yawCos = math.cos(yaw);
  late final double _yawSin = math.sin(yaw);

  static const List<num> _cool = [46, 38, 84];
  static const List<num> _warm = [255, 232, 180];

  /// Transforms world coordinates `(wx, wy, wz)` into camera-aligned space
  /// where `+cx`, `+cy`, `+cz` all advance toward the viewer.
  ({double cx, double cy, double cz}) toCameraSpace(
    double wx,
    double wy,
    double wz,
  ) {
    if (yaw == 0.0) return (cx: wx, cy: wy, cz: wz);
    return (
      cx: wx * _yawCos + wy * _yawSin,
      cy: wy * _yawCos - wx * _yawSin,
      cz: wz,
    );
  }

  /// Projects a 3D world point `(x, y, z)` to picture coordinates and depth.
  Town3dProjected project(num x, num y, num z) {
    var wx = x.toDouble();
    var wy = y.toDouble();
    if (yaw != 0.0) {
      final cameraX = wx * _yawCos + wy * _yawSin;
      wy = wy * _yawCos - wx * _yawSin;
      wx = cameraX;
    }
    final u = (wx - wy) / R2;
    final v = (wx + wy) / R2;
    return (
      sx: OX + u * S,
      sy: OY + (v * SIN - z * COS) * S,
      d: v * COS + z * SIN,
    );
  }

  /// Unprojects a screen coordinate `(sx, sy)` onto the ground plane `z = 0`.
  Town3dUnprojected unproject(num sx, num sy) {
    final u = (sx - OX) / S;
    final v = (sy - OY) / (S * SIN);
    final x = (u + v) / R2;
    final y = (v - u) / R2;
    if (yaw == 0.0) return (x: x, y: y);
    return (x: x * _yawCos - y * _yawSin, y: x * _yawSin + y * _yawCos);
  }

  /// Facing of a horizontal normal `(nx, ny)` in units of `(nx + ny)` at yaw 0.
  /// Positive values face the camera.
  double cameraFacing(num nx, num ny) => yaw == 0.0
      ? (nx + ny).toDouble()
      : nx * (_yawCos - _yawSin) + ny * (_yawSin + _yawCos);

  /// Projects the eight corners of a box rotated by [yaw] around the center
  /// of its XY footprint, returning a [Town3dProjectedBox] with exact ray-hit.
  Town3dProjectedBox projectBox(
    Town3dWorldPoint min,
    Town3dWorldPoint max, {
    double yaw = 0.0,
  }) {
    if (!min.x.isFinite ||
        !min.y.isFinite ||
        !min.z.isFinite ||
        !max.x.isFinite ||
        !max.y.isFinite ||
        !max.z.isFinite ||
        min.x > max.x ||
        min.y > max.y ||
        min.z > max.z ||
        !yaw.isFinite) {
      throw ArgumentError('Expected finite, ordered box bounds and yaw');
    }
    final cx = (min.x + max.x) / 2;
    final cy = (min.y + max.y) / 2;
    final cos = math.cos(yaw);
    final sin = math.sin(yaw);
    final corners = <Town3dProjected>[];
    for (final x in [min.x, max.x]) {
      for (final y in [min.y, max.y]) {
        for (final z in [min.z, max.z]) {
          corners.add(
            yaw == 0.0
                ? project(x, y, z)
                : project(
                    cx + (x - cx) * cos - (y - cy) * sin,
                    cy + (x - cx) * sin + (y - cy) * cos,
                    z,
                  ),
          );
        }
      }
    }

    final vx = cameraFacing(1, 0) / R2 * COS;
    final vy = cameraFacing(0, 1) / R2 * COS;
    final dx = vx * cos + vy * sin;
    final dy = vy * cos - vx * sin;
    return Town3dProjectedBox._(corners, (sx, sy) {
      final p = unproject(sx, sy);
      final px = p.x - cx;
      final py = p.y - cy;
      var near = double.negativeInfinity;
      var far = double.infinity;
      bool clip(double at, double direction, double low, double high) {
        final tolerance =
            1e-12 * math.max(1.0, math.max(low.abs(), high.abs()));
        if (direction.abs() < 1e-14) {
          return at >= low - tolerance && at <= high + tolerance;
        }
        final a = (low - at) / direction;
        final b = (high - at) / direction;
        near = math.max(near, math.min(a, b));
        far = math.min(far, math.max(a, b));
        return near <= far + tolerance;
      }

      if (!clip(px * cos + py * sin, dx, min.x - cx, max.x - cx) ||
          !clip(py * cos - px * sin, dy, min.y - cy, max.y - cy) ||
          !clip(0, SIN, min.z, max.z)) {
        return null;
      }
      return (sy - OY) / (S * SIN) * COS + far;
    });
  }

  /// Packs `[r, g, b]` into `0xFFBBGGRR` (`rgba8888` in little-endian memory).
  int rgb(num r, num g, num b) {
    final ir = r.truncate().clamp(0, 255);
    final ig = g.truncate().clamp(0, 255);
    final ib = b.truncate().clamp(0, 255);
    return (0xFF000000 | (ib << 16) | (ig << 8) | ir) & 0xFFFFFFFF;
  }

  /// Converts `[r, g, b]` and optional alpha [a] into a Flutter [Color].
  Color colorFromRgb(num r, num g, num b, [int a = 255]) => Color.fromARGB(
    a.clamp(0, 255),
    r.round().clamp(0, 255),
    g.round().clamp(0, 255),
    b.round().clamp(0, 255),
  );

  /// Converts a packed `0xAABBGGRR` integer into a Flutter [Color].
  Color colorFromAbgr(int abgr, [double? opacity]) {
    final rawA = (abgr >>> 24) & 0xFF;
    final a = opacity == null
        ? rawA
        : (rawA * opacity.clamp(0.0, 1.0)).round().clamp(0, 255);
    return Color.fromARGB(
      a,
      abgr & 0xFF,
      (abgr >> 8) & 0xFF,
      (abgr >> 16) & 0xFF,
    );
  }

  /// Linearly interpolates between [a] and [b] by [t].
  double lerp(num a, num b, num t) => (a + (b - a) * t).toDouble();

  /// Smooth Hermite step on `[0, 1]`.
  double ease(num t) => (t * t * (3 - 2 * t)).toDouble();

  /// Deterministic 2D hash in `[0, 1)`.
  double hash(num x, num y) {
    final s = math.sin(x * 127.1 + y * 311.7) * 43758.5453;
    return s - s.floorToDouble();
  }

  /// Smooth bilinear value noise in `[0, 1)`.
  double noise(num x, num y) {
    final ix = x.floorToDouble();
    final iy = y.floorToDouble();
    final fx = ease(x - ix);
    final fy = ease(y - iy);
    return lerp(
      lerp(hash(ix, iy), hash(ix + 1, iy), fx),
      lerp(hash(ix, iy + 1), hash(ix + 1, iy + 1), fx),
      fy,
    );
  }

  ({double r, double g, double b}) _shadeChannels(
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) {
    final double t;
    if (grain <= 0.0) {
      t = base.clamp(0.0, 4.0);
    } else {
      final hashScale = 0.25 * (grain / 0.35).clamp(0.0, 1.0);
      final delta =
          (noise(a * 3, b * 3) - 0.5) * grain +
          (hash((a * 40).truncate(), (b * 40).truncate()) - 0.5) * hashScale;
      t = (base + delta).clamp(0.0, 4.0);
    }

    (double, double, double) anchor(int idx) {
      final (mul, tint, k) = switch (idx) {
        0 => (0.40, _cool, 0.34),
        1 => (0.62, _cool, 0.18),
        2 => (0.84, _cool, 0.05),
        3 => (1.00, _warm, 0.00),
        _ => (1.10, _warm, 0.22),
      };
      return (
        lerp(c[0] * mul, tint[0], k),
        lerp(c[1] * mul, tint[1], k),
        lerp(c[2] * mul, tint[2], k),
      );
    }

    final idx0 = t.floor().clamp(0, 3);
    final frac = t - idx0;
    final a0 = anchor(idx0);
    if (frac <= 1e-6) return (r: a0.$1, g: a0.$2, b: a0.$3);
    final a1 = anchor(idx0 + 1);
    return (
      r: lerp(a0.$1, a1.$1, frac),
      g: lerp(a0.$2, a1.$2, frac),
      b: lerp(a0.$3, a1.$3, frac),
    );
  }

  /// Continuous cool-to-warm shaded packed `0xFFBBGGRR` color along `[0.0..4.0]`.
  int shadeRgb(
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) {
    final ch = _shadeChannels(c, base, a, b, grain);
    return rgb(ch.r, ch.g, ch.b);
  }

  /// Continuous cool-to-warm shaded Flutter [Color] along `[0.0..4.0]`.
  Color shadeColor(
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) {
    final ch = _shadeChannels(c, base, a, b, grain);
    return colorFromRgb(ch.r, ch.g, ch.b);
  }
}
