import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Offset;

import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_3d_canvas_engine.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_ops.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_3d_portraits.dart';
import 'package:feature_town/src/rooms/town_3d_projection.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';

/// Shared GPU-vector 3D room rendering, continuous shading, and prop placement helpers.
abstract final class TownRoom3dRenderer {
  static final Map<String, ({Sprite sprite, int anchorX, int anchorY})>
  _pointPropSpriteCache = {};

  /// Continuous cool-to-warm shaded packed `0xFFBBGGRR` color.
  static int shade(
    Town3dCanvasEngine e,
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) => e.projection.shadeRgb(c, base, a, b, grain);

  /// Continuous cool-to-warm shaded Flutter [Color].
  static Color shadeColor(
    Town3dCanvasEngine e,
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) => e.projection.shadeColor(c, base, a, b, grain);

  /// Emits a high-res angled prop sprite at world `([wx], [wy], [floorZ])`
  /// with optional floor or elevated-surface contact shadow.
  static void drawAngledProp(
    Town3dCanvasEngine e,
    TownAngledPropSprite prop,
    double wx,
    double wy,
    double floorZ, {
    bool castShadow = true,
    double shadowRadius = 0.16,
    double depthBias = 0.08,
    String? cacheKey,
  }) {
    final p = e.project(wx, wy, floorZ);
    final c = e.projection.toCameraSpace(wx, wy, floorZ);

    if (castShadow) {
      if (floorZ <= 0.01) {
        e.castShadow(wx, wy, 0.0, shadowRadius);
      } else {
        final rx = math.max(8.0, prop.sprite.w * 0.42);
        final ry = math.max(4.0, rx * 0.44);
        e.addOp(
          Town3dShadowOvalOp(
            layer: Town3dDrawLayer.interior,
            minCx: c.cx - 0.12,
            maxCx: c.cx + 0.12,
            minCy: c.cy - 0.12,
            maxCy: c.cy + 0.12,
            minZ: floorZ,
            maxZ: floorZ + 0.001,
            minSx: p.sx - rx,
            maxSx: p.sx + rx,
            minSy: p.sy - ry,
            maxSy: p.sy + ry,
            sortDepth: p.d,
            order: e.nextOrder(),
            center: Offset(p.sx, p.sy),
            rx: rx,
            ry: ry,
            strength: 0.22,
          ),
        );
      }
    }

    final dstW = prop.sprite.w.toDouble();
    final dstH = prop.sprite.h.toDouble();
    final ax = prop.anchorX.toDouble();
    final ay = prop.anchorY.toDouble();
    final halfSpan = math.max(0.12, shadowRadius * 0.5);
    e.addOp(
      Town3dSpriteOp(
        layer: Town3dDrawLayer.interior,
        minCx: c.cx - halfSpan,
        maxCx: c.cx + halfSpan,
        minCy: c.cy - halfSpan,
        maxCy: c.cy + halfSpan,
        minZ: floorZ + 0.002,
        maxZ: floorZ + math.max(0.25, dstH / e.S),
        minSx: p.sx - ax,
        maxSx: p.sx - ax + dstW,
        minSy: p.sy - ay,
        maxSy: p.sy - ay + dstH,
        sortDepth: p.d + depthBias,
        order: e.nextOrder(),
        cacheKey: cacheKey ?? 'angled|${spritePixelHash(prop.sprite)}',
        sprite: prop.sprite,
        sx: p.sx,
        sy: p.sy,
        anchorX: ax,
        anchorY: ay,
        dstW: dstW,
        dstH: dstH,
      ),
    );
  }

  /// Smooth GPU cylinder renderer with shaded oval top and 3-stop side gradient.
  static void drawFastDrum(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    double cx,
    double cy,
    double z0,
    double z1,
    double r,
    List<num> color,
  ) {
    final top = e.project(cx, cy, z1);
    final bot = e.project(cx, cy, z0);
    final rx = r * e.S;
    final ry = r * e.S * e.SIN;
    if (rx < 0.25) return;

    final topColor = e.projection.shadeColor(color, 3.0, 0, 0, 0.0);
    final sideColors = [
      e.projection.shadeColor(color, 3.25, 0, 0, 0.0),
      e.projection.shadeColor(color, 2.35, 0, 0, 0.0),
      e.projection.shadeColor(color, 1.35, 0, 0, 0.0),
    ];

    final cam = e.projection.toCameraSpace(cx, cy, (z0 + z1) * 0.5);
    final minY = math.min(top.sy - ry, bot.sy - ry);
    final maxY = math.max(top.sy + ry, bot.sy + ry);

    e.addOp(
      Town3dDrumOp(
        layer: Town3dDrawLayer.interior,
        minCx: cam.cx - r,
        maxCx: cam.cx + r,
        minCy: cam.cy - r,
        maxCy: cam.cy + r,
        minZ: math.min(z0, z1),
        maxZ: math.max(z0, z1),
        minSx: top.sx - rx,
        maxSx: top.sx + rx,
        minSy: minY,
        maxSy: maxY,
        sortDepth: (top.d + bot.d) * 0.5,
        order: e.nextOrder(),
        topCenter: Offset(top.sx, top.sy),
        botCenter: Offset(bot.sx, bot.sy),
        rx: rx,
        ry: ry,
        topColor: topColor,
        sideGradientColors: sideColors,
      ),
    );
  }

  /// Smooth GPU sphere centered at `([cx], [cy], [cz])`.
  ///
  /// Uses a pure off-center radial-gradient [Town3dSphereOp] for uniform-hue
  /// spheres and falls back to a crisp cached [Town3dTexturedQuadOp] for
  /// multi-colored or patterned spheres (such as striped balls or sunbeams).
  static void drawFastSphere(
    Town3dCanvasEngine e,
    double cx,
    double cy,
    double cz,
    double r,
    int Function(double nx, double ny, double nz) colorFn,
  ) {
    final p = e.project(cx, cy, cz);
    final rp = math.max(r * e.S, 0.75);
    final cam = e.projection.toCameraSpace(cx, cy, cz);

    const probes = [
      (0.0, 0.0),
      (-0.5, 0.0),
      (0.5, 0.0),
      (0.0, -0.5),
      (0.0, 0.5),
      (-0.5, -0.5),
      (0.5, 0.5),
      (-0.5, 0.5),
      (0.5, -0.5),
      (-0.85, 0.0),
      (0.85, 0.0),
      (0.0, -0.85),
      (0.0, 0.85),
    ];
    final cMid = colorFn(0.0, 0.0, 1.0);
    var uniformOpaque = (cMid >>> 24) == 0xFF;
    if (uniformOpaque) {
      final mr = (cMid & 0xFF).toDouble();
      final mg = ((cMid >> 8) & 0xFF).toDouble();
      final mb = ((cMid >> 16) & 0xFF).toDouble();
      final mSum = math.max(1.0, mr + mg + mb);
      final nr = mr / mSum;
      final ng = mg / mSum;
      final nb = mb / mSum;
      for (final (dx, dy) in probes) {
        final nz = math.sqrt(math.max(0.0, 1.0 - dx * dx - dy * dy));
        final c = colorFn(dx, dy, nz);
        if ((c >>> 24) != 0xFF) {
          uniformOpaque = false;
          break;
        }
        final cr = (c & 0xFF).toDouble();
        final cg = ((c >> 8) & 0xFF).toDouble();
        final cb = ((c >> 16) & 0xFF).toDouble();
        final sum = math.max(1.0, cr + cg + cb);
        if ((cr / sum - nr).abs() > 0.14 ||
            (cg / sum - ng).abs() > 0.14 ||
            (cb / sum - nb).abs() > 0.14) {
          uniformOpaque = false;
          break;
        }
      }
    }

    if (uniformOpaque) {
      final hi = colorFn(-0.45, -0.45, math.sqrt(1.0 - 0.405));
      final lo = colorFn(0.55, 0.55, math.sqrt(1.0 - 0.605));
      e.addOp(
        Town3dSphereOp(
          layer: Town3dDrawLayer.interior,
          minCx: cam.cx - r,
          maxCx: cam.cx + r,
          minCy: cam.cy - r,
          maxCy: cam.cy + r,
          minZ: cz - r,
          maxZ: cz + r,
          minSx: p.sx - rp,
          maxSx: p.sx + rp,
          minSy: p.sy - rp,
          maxSy: p.sy + rp,
          sortDepth: p.d,
          order: e.nextOrder(),
          center: Offset(p.sx, p.sy),
          radius: rp,
          gradientColors: [
            e.projection.colorFromAbgr(hi),
            e.projection.colorFromAbgr(cMid),
            e.projection.colorFromAbgr(lo),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      );
      return;
    }

    final side = (rp * 2.0).ceil().clamp(24, 256);
    final pixels = Uint32List(side * side);
    var anyOpaque = false;
    var h = 0x811c9dc5;
    for (var py = 0; py < side; py++) {
      final dy = ((py + 0.5) / side) * 2.0 - 1.0;
      final dy2 = dy * dy;
      final rowOff = py * side;
      for (var px = 0; px < side; px++) {
        final dx = ((px + 0.5) / side) * 2.0 - 1.0;
        final nn = dx * dx + dy2;
        if (nn > 1.0) continue;
        final nz = math.sqrt(1.0 - nn);
        final c = colorFn(dx, dy, nz);
        pixels[rowOff + px] = c;
        if ((c >>> 24) != 0) anyOpaque = true;
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
      }
    }
    if (!anyOpaque) return;

    final tex = Town3dUvTexture(
      key: 'sph_${side}_${h.toRadixString(16)}',
      width: side,
      height: side,
      pixels: pixels,
    );
    e.addOp(
      Town3dTexturedQuadOp(
        layer: Town3dDrawLayer.interior,
        minCx: cam.cx - r,
        maxCx: cam.cx + r,
        minCy: cam.cy - r,
        maxCy: cam.cy + r,
        minZ: cz - r,
        maxZ: cz + r,
        minSx: p.sx - rp,
        maxSx: p.sx + rp,
        minSy: p.sy - rp,
        maxSy: p.sy + rp,
        sortDepth: p.d,
        order: e.nextOrder(),
        texture: tex,
        s0: Offset(p.sx - rp, p.sy - rp),
        s1: Offset(p.sx + rp, p.sy - rp),
        s2: Offset(p.sx - rp, p.sy + rp),
      ),
    );
  }

  /// Architectural cutaway floor slab sides and outer margin perimeter ring.
  static void drawSlabSides(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b, {
    required double halfW,
    required double halfD,
    required double wallT,
    List<num> frontColor = const [118, 72, 54],
    List<num> sideColor = const [104, 64, 48],
    List<num> marginTone = const [92, 62, 48],
    double slabH = 0.22,
  }) {
    final ow = halfW + wallT;
    final od = halfD + wallT;
    final sz = -slabH;

    void side(
      double nx,
      double ny,
      List<double> o,
      List<double> u,
      List<num> color,
      double base,
    ) {
      if (e.cameraFacing(nx, ny) <= 0) return;
      final p0 = e.project(o[0], o[1], o[2]);
      final p1 = e.project(o[0] + u[0], o[1] + u[1], o[2] + u[2]);
      final p2 = e.project(o[0] + u[0], o[1] + u[1], o[2] + u[2] + slabH);
      final p3 = e.project(o[0], o[1], o[2] + slabH);
      final minSx = math.min(math.min(p0.sx, p1.sx), math.min(p2.sx, p3.sx));
      final maxSx = math.max(math.max(p0.sx, p1.sx), math.max(p2.sx, p3.sx));
      final minSy = math.min(math.min(p0.sy, p1.sy), math.min(p2.sy, p3.sy));
      final maxSy = math.max(math.max(p0.sy, p1.sy), math.max(p2.sy, p3.sy));
      final cBot = e.projection.shadeColor(color, base - 0.15, 0, 0, 0.0);
      final cTop = e.projection.shadeColor(color, base + 0.15, 0, 0, 0.0);
      e.addOp(
        Town3dQuadOp(
          layer: Town3dDrawLayer.slab,
          minCx: -ow,
          maxCx: ow,
          minCy: -od,
          maxCy: od,
          minZ: sz,
          maxZ: 0.0,
          minSx: minSx,
          maxSx: maxSx,
          minSy: minSy,
          maxSy: maxSy,
          sortDepth: (p0.d + p2.d) * 0.5,
          order: e.nextOrder(),
          p0: Offset(p0.sx, p0.sy),
          p1: Offset(p1.sx, p1.sy),
          p2: Offset(p2.sx, p2.sy),
          p3: Offset(p3.sx, p3.sy),
          gradientColors: [cBot, cTop],
          gradStart: Offset(p0.sx, p0.sy),
          gradEnd: Offset(p3.sx, p3.sy),
        ),
      );
    }

    void margin(List<double> o, List<double> u, List<double> v) {
      final col = e.projection.shadeColor(marginTone, 2.2, 0, 0, 0.0);
      final p0 = e.project(o[0], o[1], o[2]);
      final p1 = e.project(o[0] + u[0], o[1] + u[1], o[2] + u[2]);
      final p2 = e.project(
        o[0] + u[0] + v[0],
        o[1] + u[1] + v[1],
        o[2] + u[2] + v[2],
      );
      final p3 = e.project(o[0] + v[0], o[1] + v[1], o[2] + v[2]);
      final minSx = math.min(math.min(p0.sx, p1.sx), math.min(p2.sx, p3.sx));
      final maxSx = math.max(math.max(p0.sx, p1.sx), math.max(p2.sx, p3.sx));
      final minSy = math.min(math.min(p0.sy, p1.sy), math.min(p2.sy, p3.sy));
      final maxSy = math.max(math.max(p0.sy, p1.sy), math.max(p2.sy, p3.sy));
      e.addOp(
        Town3dQuadOp(
          layer: Town3dDrawLayer.slab,
          minCx: -ow,
          maxCx: ow,
          minCy: -od,
          maxCy: od,
          minZ: o[2],
          maxZ: o[2],
          minSx: minSx,
          maxSx: maxSx,
          minSy: minSy,
          maxSy: maxSy,
          sortDepth: (p0.d + p2.d) * 0.5,
          order: e.nextOrder(),
          p0: Offset(p0.sx, p0.sy),
          p1: Offset(p1.sx, p1.sy),
          p2: Offset(p2.sx, p2.sy),
          p3: Offset(p3.sx, p3.sy),
          color: col,
        ),
      );
    }

    side(0, 1, [-ow, od, sz], [ow * 2, 0.0, 0.0], frontColor, 1.8);
    side(0, -1, [-ow, -od, sz], [ow * 2, 0.0, 0.0], frontColor, 1.4);
    side(1, 0, [ow, -od, sz], [0.0, od * 2, 0.0], sideColor, 1.3);
    side(-1, 0, [-ow, -od, sz], [0.0, od * 2, 0.0], sideColor, 1.5);

    margin([-ow, -od, -0.004], [ow * 2, 0.0, 0.0], [0.0, wallT, 0.0]);
    margin([-ow, halfD, -0.004], [ow * 2, 0.0, 0.0], [0.0, wallT, 0.0]);
    margin([-ow, -halfD, -0.004], [wallT, 0.0, 0.0], [0.0, halfD * 2, 0.0]);
    margin([halfW, -halfD, -0.004], [wallT, 0.0, 0.0], [0.0, halfD * 2, 0.0]);
  }

  /// Woven 3D floor threshold mat inside a doorway opening as smooth GPU vectors.
  static void drawDoorwayMat(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b, {
    required double x0,
    required double y0,
    required double x1,
    required double y1,
    List<num> borderRgb = const [142, 88, 56],
    List<num> stripeA = const [198, 120, 78],
    List<num> stripeB = const [218, 152, 98],
  }) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final uBins = math.max(3, (dx * 8.0).round());
    final vBins = math.max(3, (dy * 8.0).round());
    final uBorder = dx >= dy ? 0.06 : 0.14;
    final vBorder = dy >= dx ? 0.06 : 0.12;

    Offset proj(double wx, double wy, double wz) {
      final p = e.project(wx, wy, wz);
      return Offset(p.sx, p.sy);
    }

    final floorCorners = [
      proj(x0, y0, 0.015),
      proj(x1, y0, 0.015),
      proj(x1, y1, 0.015),
      proj(x0, y1, 0.015),
    ];
    final ix0 = x0 + dx * uBorder;
    final ix1 = x1 - dx * uBorder;
    final iy0 = y0 + dy * vBorder;
    final iy1 = y1 - dy * vBorder;
    final overlays = <({List<Offset> corners, Color color})>[
      (
        corners: [
          proj(ix0, iy0, 0.02),
          proj(ix1, iy0, 0.02),
          proj(ix1, iy1, 0.02),
          proj(ix0, iy1, 0.02),
        ],
        color: e.colorFromRgb(stripeA[0], stripeA[1], stripeA[2]),
      ),
    ];
    final colB = e.colorFromRgb(stripeB[0], stripeB[1], stripeB[2]);
    final idw = (ix1 - ix0) / math.max(1, uBins - 2);
    final idh = (iy1 - iy0) / math.max(1, vBins - 2);
    for (var vi = 0; vi < math.max(1, vBins - 2); vi++) {
      for (var ui = 0; ui < math.max(1, uBins - 2); ui++) {
        if ((ui + vi).isEven) continue;
        final sx0 = ix0 + ui * idw;
        final sx1 = sx0 + idw;
        final sy0 = iy0 + vi * idh;
        final sy1 = sy0 + idh;
        overlays.add((
          corners: [
            proj(sx0, sy0, 0.02),
            proj(sx1, sy0, 0.02),
            proj(sx1, sy1, 0.02),
            proj(sx0, sy1, 0.02),
          ],
          color: colB,
        ));
      }
    }

    var minSx = double.infinity;
    var maxSx = double.negativeInfinity;
    var minSy = double.infinity;
    var maxSy = double.negativeInfinity;
    for (final pt in floorCorners) {
      if (pt.dx < minSx) minSx = pt.dx;
      if (pt.dx > maxSx) maxSx = pt.dx;
      if (pt.dy < minSy) minSy = pt.dy;
      if (pt.dy > maxSy) maxSy = pt.dy;
    }
    final camMin = e.projection.toCameraSpace(x0, y0, 0.015);
    final camMax = e.projection.toCameraSpace(x1, y1, 0.02);
    final center = e.project((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0.015);

    e.addOp(
      Town3dTiledFloorOp(
        minCx: math.min(camMin.cx, camMax.cx),
        maxCx: math.max(camMin.cx, camMax.cx),
        minCy: math.min(camMin.cy, camMax.cy),
        maxCy: math.max(camMin.cy, camMax.cy),
        minZ: 0.015,
        maxZ: 0.02,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: center.d,
        order: e.nextOrder(),
        floorCorners: floorCorners,
        baseColor: e.colorFromRgb(borderRgb[0], borderRgb[1], borderRgb[2]),
        overlays: overlays,
      ),
    );
  }

  static TownPointBounds _sliceBounds(
    TownPointProp prop,
    (double, double) xSlice,
  ) {
    final b = prop.bounds;
    final spanX = b.maxX - b.minX;
    if (spanX <= 0) return b;
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = double.negativeInfinity,
        maxY = double.negativeInfinity,
        maxZ = double.negativeInfinity;
    var found = false;
    for (var i = 0; i < prop.pointCount; i++) {
      final p = prop.pointAt(i);
      final frac = (p.x - b.minX) / spanX;
      if (frac < xSlice.$1 || frac > xSlice.$2) continue;
      found = true;
      if (p.x < minX) minX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.z < minZ) minZ = p.z;
      if (p.x > maxX) maxX = p.x;
      if (p.y > maxY) maxY = p.y;
      if (p.z > maxZ) maxZ = p.z;
    }
    return found
        ? (
            minX: minX,
            minY: minY,
            minZ: minZ,
            maxX: maxX,
            maxY: maxY,
            maxZ: maxZ,
          )
        : b;
  }

  /// Computes a projected 3D bounding box matching [prop]'s glTF bounds (or [fallbackSize] when null).
  static Town3dProjectedBox propBox(
    Town3dProjection projection,
    TownPointProp? prop,
    double wx,
    double wy,
    double floorZ, {
    required double scale,
    double yaw = 0,
    ({double w, double d, double h})? fallbackSize,
    (double, double)? xSlice,
  }) {
    final double halfW;
    final double halfD;
    final double h;
    if (prop != null) {
      final b = xSlice != null ? _sliceBounds(prop, xSlice) : prop.bounds;
      halfW = math.max(0.03, (b.maxX - b.minX) * scale * 0.5);
      halfD = math.max(0.03, (b.maxZ - b.minZ) * scale * 0.5);
      h = math.max(0.04, (b.maxY - b.minY) * scale);
    } else {
      final fb = fallbackSize ?? (w: 0.35, d: 0.35, h: 0.35);
      halfW = fb.w * 0.5;
      halfD = fb.d * 0.5;
      h = fb.h;
    }
    return projection.projectBox(
      (x: wx - halfW, y: wy - halfD, z: floorZ),
      (x: wx + halfW, y: wy + halfD, z: floorZ + h),
      yaw: yaw,
    );
  }

  /// Rasterizes [prop] into a compact local cached sprite (when angled prop art
  /// is absent) and emits a [Town3dSpriteOp] + optional shadow.
  static void drawPointPropSolid(
    Town3dCanvasEngine e,
    TownPointProp prop,
    double wx,
    double wy,
    double floorZ, {
    required double scale,
    double yaw = 0,
    bool castShadow = true,
    (double, double)? xSlice,
  }) {
    final subB = xSlice != null ? _sliceBounds(prop, xSlice) : prop.bounds;
    final cacheKey =
        'pt|${prop.assetId}|${prop.pointCount}|${yaw.toStringAsFixed(3)}|${scale.toStringAsFixed(3)}|${e.yaw.toStringAsFixed(3)}|${e.S}|$xSlice';

    var entry = _pointPropSpriteCache[cacheKey];
    if (entry == null) {
      entry = rasterizePointPropSprite(
        e.projection,
        prop,
        subB,
        xSlice: xSlice,
        yaw: yaw,
        scale: scale,
      );
      if (_pointPropSpriteCache.length > 240) {
        _pointPropSpriteCache.clear();
      }
      _pointPropSpriteCache[cacheKey] = entry;
    }

    if (castShadow) {
      final r = math.max(
        0.06,
        math.max(subB.maxX - subB.minX, subB.maxZ - subB.minZ) * scale * 0.45,
      );
      e.castShadow(wx, wy, floorZ, r);
    }

    final p = e.project(wx, wy, floorZ);
    final c = e.projection.toCameraSpace(wx, wy, floorZ);
    final halfW = math.max(0.03, (subB.maxX - subB.minX) * scale * 0.5);
    final halfD = math.max(0.03, (subB.maxZ - subB.minZ) * scale * 0.5);
    final h = math.max(0.04, (subB.maxY - subB.minY) * scale);
    final dstW = entry.sprite.w.toDouble();
    final dstH = entry.sprite.h.toDouble();
    final ax = entry.anchorX.toDouble();
    final ay = entry.anchorY.toDouble();

    e.addOp(
      Town3dSpriteOp(
        layer: Town3dDrawLayer.interior,
        minCx: c.cx - halfW,
        maxCx: c.cx + halfW,
        minCy: c.cy - halfD,
        maxCy: c.cy + halfD,
        minZ: floorZ,
        maxZ: floorZ + h,
        minSx: p.sx - ax,
        maxSx: p.sx - ax + dstW,
        minSy: p.sy - ay,
        maxSy: p.sy - ay + dstH,
        sortDepth: p.d,
        order: e.nextOrder(),
        cacheKey: cacheKey,
        sprite: entry.sprite,
        sx: p.sx,
        sy: p.sy,
        anchorX: ax,
        anchorY: ay,
        dstW: dstW,
        dstH: dstH,
      ),
    );
  }

  /// Forwarding helper to [Town3dPortraits.drawFramedPortrait].
  static void drawFramedPortrait(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b, {
    required String itemId,
    required double cx,
    required double cy,
    required double z0,
    double width = 0.42,
    double height = 0.48,
    double depth = 0.05,
    bool freestanding = false,
    List<num> frameColor = const [122, 82, 48],
  }) => Town3dPortraits.drawFramedPortrait(
    e,
    b,
    itemId: itemId,
    cx: cx,
    cy: cy,
    z0: z0,
    width: width,
    height: height,
    depth: depth,
    freestanding: freestanding,
    frameColor: frameColor,
  );
}
