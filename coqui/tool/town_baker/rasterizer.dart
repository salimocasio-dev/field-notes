import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';
import 'palette.dart';
import 'skeleton.dart';
import 'smooth_sampling.dart';
import 'smooth_outfit.dart';

enum BakeDirection {
  front('front', 0.0),
  right('right', 90.0),
  back('back', 180.0),
  left('left', 270.0),
  frontRight('front_right', 45.0),
  backRight('back_right', 135.0),
  backLeft('back_left', 225.0),
  frontLeft('front_left', 315.0);

  const BakeDirection(this.id, this.yawDegrees);

  final String id;
  final double yawDegrees;

  static const cardinals = [front, right, back, left];
  static const diagonalYaws = [frontRight, backRight, backLeft, frontLeft];
  static final _diagonal = math.sqrt(0.5);
  static const eightYaws = [
    front,
    frontRight,
    right,
    backRight,
    back,
    backLeft,
    left,
    frontLeft,
  ];

  BakeDirection get opposite => switch (this) {
    BakeDirection.front => BakeDirection.back,
    BakeDirection.right => BakeDirection.left,
    BakeDirection.back => BakeDirection.front,
    BakeDirection.left => BakeDirection.right,
    BakeDirection.frontRight => BakeDirection.backLeft,
    BakeDirection.backRight => BakeDirection.frontLeft,
    BakeDirection.backLeft => BakeDirection.frontRight,
    BakeDirection.frontLeft => BakeDirection.backRight,
  };

  Vec3 rotate(Vec3 d) => switch (this) {
    BakeDirection.front => d,
    BakeDirection.right => Vec3(d.z, d.y, -d.x),
    BakeDirection.back => Vec3(-d.x, d.y, -d.z),
    BakeDirection.left => Vec3(-d.z, d.y, d.x),
    BakeDirection.frontRight => Vec3(
      (d.x + d.z) * _diagonal,
      d.y,
      (d.z - d.x) * _diagonal,
    ),
    BakeDirection.backRight => Vec3(
      (d.z - d.x) * _diagonal,
      d.y,
      (-d.x - d.z) * _diagonal,
    ),
    BakeDirection.backLeft => Vec3(
      (-d.x - d.z) * _diagonal,
      d.y,
      (d.x - d.z) * _diagonal,
    ),
    BakeDirection.frontLeft => Vec3(
      (d.x - d.z) * _diagonal,
      d.y,
      (d.x + d.z) * _diagonal,
    ),
  };

  static BakeDirection parse(String name) {
    final lower = name.trim().toLowerCase();
    for (final d in values) {
      if (d.id == lower) return d;
    }
    throw ArgumentError('Unknown direction: $name');
  }
}

class PixelPoint {
  const PixelPoint(this.x, this.y);

  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
    'x': double.parse(x.toStringAsFixed(2)),
    'y': double.parse(y.toStringAsFixed(2)),
  };
}

class PixelRect {
  const PixelRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  Map<String, dynamic> toJson() => {
    'height': height,
    'width': width,
    'x': x,
    'y': y,
  };
}

class FrameAnchors {
  const FrameAnchors({
    required this.feet,
    required this.head,
    required this.headRadiusPx,
    required this.handLeft,
    required this.handRight,
    required this.bbox2d,
  });

  final PixelPoint feet;
  final PixelPoint head;
  final double headRadiusPx;
  final PixelPoint handLeft;
  final PixelPoint handRight;
  final PixelRect bbox2d;

  Map<String, dynamic> toJson() => {
    'bbox2d': bbox2d.toJson(),
    'feet': feet.toJson(),
    'handLeft': handLeft.toJson(),
    'handRight': handRight.toJson(),
    'head': head.toJson(),
    'headRadiusPx': double.parse(headRadiusPx.toStringAsFixed(2)),
  };
}

class OrthoCamera {
  const OrthoCamera({
    required this.cellWidth,
    required this.cellHeight,
    required this.pixelsPerMeter,
    required this.worldOriginX,
    required this.worldOriginZ,
    required this.groundWorldY,
    required this.groundPixelY,
    this.tilted = false,
  });

  final int cellWidth;
  final int cellHeight;
  final double pixelsPerMeter;
  final double worldOriginX;
  final double worldOriginZ;
  final double groundWorldY;
  final double groundPixelY;
  final bool tilted;

  // The old CPU pixel engine's corner camera.
  static const pitchDegrees = 30;
  static const _pitchSin = 0.5;
  static final _pitchCos = math.sqrt(3) / 2;

  static OrthoCamera forCharacter({
    required Bbox3d idleBbox,
    required int cellWidth,
    required int cellHeight,
  }) {
    final h = math.max(0.2, idleBbox.size.y);
    final w = math.max(0.35, math.max(idleBbox.size.x, idleBbox.size.z));
    final usableH = math.max(8.0, cellHeight - 6.0);
    final usableW = math.max(8.0, cellWidth - 6.0);
    final ppm = math.min(usableH / h, usableW / (w * 0.85));
    return OrthoCamera(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      pixelsPerMeter: ppm,
      worldOriginX: idleBbox.center.x,
      worldOriginZ: idleBbox.center.z,
      groundWorldY: idleBbox.min.y,
      groundPixelY: cellHeight - 3.0,
    );
  }

  /// Fits the same origin and scale for every yaw, with room for the outline.
  static OrthoCamera forTiltedBounds({
    required Bbox3d bbox,
    required Vec3 origin,
    required int cellWidth,
    required int cellHeight,
    double maxPixelsPerMeter = double.infinity,
  }) => fitBounds(
    bbox: bbox,
    origin: origin,
    cellWidth: cellWidth,
    cellHeight: cellHeight,
    tilted: true,
    maxPixelsPerMeter: maxPixelsPerMeter,
  );

  static OrthoCamera fitBounds({
    required Bbox3d bbox,
    required Vec3 origin,
    required int cellWidth,
    required int cellHeight,
    required bool tilted,
    double maxPixelsPerMeter = double.infinity,
  }) {
    OrthoCamera camera(double ppm, double pixelY) => OrthoCamera(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      pixelsPerMeter: ppm,
      worldOriginX: origin.x,
      worldOriginZ: origin.z,
      groundWorldY: origin.y,
      groundPixelY: pixelY,
      tilted: tilted,
    );
    final unit = camera(1, 0);
    var halfWidth = 0.0;
    var minY = double.infinity;
    var maxY = -double.infinity;
    for (final dir in BakeDirection.eightYaws) {
      for (final x in [bbox.min.x, bbox.max.x]) {
        for (final y in [bbox.min.y, bbox.max.y]) {
          for (final z in [bbox.min.z, bbox.max.z]) {
            final v = unit.worldToView(Vec3(x, y, z), dir);
            halfWidth = math.max(halfWidth, v.x.abs());
            minY = math.min(minY, v.y);
            maxY = math.max(maxY, v.y);
          }
        }
      }
    }
    final ppm = math.min(
      maxPixelsPerMeter,
      math.min(
        math.max(1, cellWidth - 6) / math.max(0.05, 2 * halfWidth),
        math.max(1, cellHeight - 6) / math.max(0.05, maxY - minY),
      ),
    );
    return camera(ppm, cellHeight * 0.5 + (maxY + minY) * 0.5 * ppm);
  }

  static OrthoCamera forStaticBounds({
    required Bbox3d bbox,
    required int cellWidth,
    required int cellHeight,
  }) {
    final h = math.max(0.05, bbox.size.y);
    final horiz = math.max(0.05, math.max(bbox.size.x, bbox.size.z));
    final usableH = math.max(8.0, cellHeight - 6.0);
    final usableW = math.max(8.0, cellWidth - 6.0);
    final ppm = math.min(usableH / h, usableW / horiz);
    return OrthoCamera(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      pixelsPerMeter: ppm,
      worldOriginX: bbox.center.x,
      worldOriginZ: bbox.center.z,
      groundWorldY: bbox.min.y,
      groundPixelY: cellHeight - 3.0,
    );
  }

  static OrthoCamera forHeadMount({
    required Bbox3d bbox,
    required double targetHeadRadiusPx,
    required double sourceInnerRadius,
    required int cellWidth,
    required int cellHeight,
    Vec3? headCenterOverride,
  }) {
    final origin = headCenterOverride ?? bbox.center;
    final ppmFromHead = targetHeadRadiusPx / math.max(0.02, sourceInnerRadius);
    final halfX = math.max(
      (bbox.max.x - origin.x).abs(),
      (origin.x - bbox.min.x).abs(),
    );
    final halfZ = math.max(
      (bbox.max.z - origin.z).abs(),
      (origin.z - bbox.min.z).abs(),
    );
    final halfHoriz = math.max(0.025, math.max(halfX, halfZ));
    final usableW = math.max(8.0, cellWidth - 6.0);
    final groundPixelY = cellHeight - 3.0;
    final headPixelY = groundPixelY - cellHeight * 0.48;
    final upY = math.max(0.025, bbox.max.y - origin.y);
    final downY = math.max(0.025, origin.y - bbox.min.y);
    final roomUp = math.max(4.0, headPixelY - 3.0);
    final roomDown = math.max(4.0, groundPixelY - headPixelY);
    final maxAllowedPpm = math.min(
      math.min(roomUp / upY, roomDown / downY),
      (usableW * 0.5) / halfHoriz,
    );
    final ppm = math.min(ppmFromHead, maxAllowedPpm);
    return OrthoCamera(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      pixelsPerMeter: ppm,
      worldOriginX: origin.x,
      worldOriginZ: origin.z,
      groundWorldY: origin.y - (cellHeight * 0.48) / ppm,
      groundPixelY: groundPixelY,
    );
  }

  Vec3 worldToView(Vec3 p, BakeDirection dir, {double yShift = 0.0}) {
    final dx = p.x - worldOriginX;
    final dy = p.y - (groundWorldY - yShift);
    final dz = p.z - worldOriginZ;
    return dirToView(Vec3(dx, dy, dz), dir);
  }

  Vec3 dirToView(Vec3 d, BakeDirection dir) {
    final v = dir.rotate(d);
    if (!tilted) return v;
    return Vec3(
      v.x,
      v.y * _pitchCos - v.z * _pitchSin,
      v.z * _pitchCos + v.y * _pitchSin,
    );
  }

  // Hair splits on the yaw-relative plane through the head. Camera tilt changes
  // its projection and occlusion, but does not change which side of it is hair.
  double yawDepth(Vec3 view) =>
      tilted ? view.z * _pitchCos - view.y * _pitchSin : view.z;

  PixelPoint projectView(Vec3 v) {
    final sx = cellWidth * 0.5 + v.x * pixelsPerMeter;
    final sy = groundPixelY - v.y * pixelsPerMeter;
    return PixelPoint(sx, sy);
  }
}

class RawCellBuffer {
  RawCellBuffer(this.width, this.height)
    : bands = List<PaletteBand>.filled(width * height, PaletteBand.transparent),
      shadeLevels = Uint8List(width * height),
      r = Uint8List(width * height),
      g = Uint8List(width * height),
      b = Uint8List(width * height),
      a = Uint8List(width * height),
      zBuf = Float32List(width * height);

  final int width;
  final int height;
  final List<PaletteBand> bands;
  final Uint8List shadeLevels;
  final Uint8List r;
  final Uint8List g;
  final Uint8List b;
  final Uint8List a;
  final Float32List zBuf;

  void clear() {
    bands.fillRange(0, bands.length, PaletteBand.transparent);
    shadeLevels.fillRange(0, shadeLevels.length, 0);
    r.fillRange(0, r.length, 0);
    g.fillRange(0, g.length, 0);
    b.fillRange(0, b.length, 0);
    a.fillRange(0, a.length, 0);
    zBuf.fillRange(0, zBuf.length, -double.infinity);
  }
}

enum HairLayerFilter { all, backOnly, frontOnly }

class HairMountAnalysis {
  const HairMountAnalysis({
    required this.headCenter,
    required this.sourceInnerRadius,
    required this.flipYaw180,
    required this.frontSplitViewZ,
  });

  final Vec3 headCenter;
  final double sourceInnerRadius;
  final bool flipYaw180;
  final double frontSplitViewZ;
}

HairMountAnalysis analyzeHairMount(EvaluatedPose restPose) {
  final bbox = restPose.metrics.bbox3d;
  final sizeX = math.max(1e-4, bbox.size.x);
  final sizeZ = math.max(1e-4, bbox.size.z);
  final cx = bbox.center.x;
  final sourceInnerRadius = math.max(0.03, 0.39 * sizeX);
  final isElongatedZ = sizeZ > sizeX * 1.12;
  final capDepth = isElongatedZ ? math.min(sizeZ, sizeX * 0.95) : sizeZ;

  final zLoPlus = bbox.max.z - capDepth;
  final zHiPlus = bbox.max.z;
  final zPlus = bbox.max.z - 0.5 * capDepth;

  final zLoMinus = bbox.min.z;
  final zHiMinus = bbox.min.z + capDepth;
  final zMinus = bbox.min.z + 0.5 * capDepth;

  (double, double) capYBounds(double zLo, double zHi) {
    if (!isElongatedZ) return (bbox.min.y, bbox.max.y);
    var minY = double.infinity;
    var maxY = -double.infinity;
    for (final prim in restPose.primitives) {
      final pos = prim.positions;
      final vCount = pos.length ~/ 3;
      for (var v = 0; v < vCount; v++) {
        final z = pos[v * 3 + 2];
        if (z >= zLo && z <= zHi) {
          final y = pos[v * 3 + 1];
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (!minY.isFinite) return (bbox.min.y, bbox.max.y);
    return (minY, maxY);
  }

  final yBoundsPlus = capYBounds(zLoPlus, zHiPlus);
  final yBoundsMinus = capYBounds(zLoMinus, zHiMinus);

  ({int plusCount, int minusCount, List<double> hitZs}) probeFaceCavity(
    double splitZ,
    double capMinY,
    double capMaxY,
  ) {
    const nx = 9;
    const ny = 7;
    final gridMinX = cx - 0.20 * sizeX;
    final gridMaxX = cx + 0.20 * sizeX;
    final capSizeY = math.max(1e-4, capMaxY - capMinY);
    final gridMinY = capMinY + 0.16 * capSizeY;
    final gridMaxY = capMinY + 0.50 * capSizeY;

    final pxs = List<double>.generate(
      nx,
      (ix) => gridMinX + (ix / (nx - 1)) * (gridMaxX - gridMinX),
    );
    final pys = List<double>.generate(
      ny,
      (iy) => gridMinY + (iy / (ny - 1)) * (gridMaxY - gridMinY),
    );

    final hasPlus = List<bool>.filled(nx * ny, false);
    final hasMinus = List<bool>.filled(nx * ny, false);
    final hitZs = <double>[];

    for (final prim in restPose.primitives) {
      final pos = prim.positions;
      final indices = prim.indices;
      for (var t = 0; t + 2 < indices.length; t += 3) {
        final i0 = indices[t];
        final i1 = indices[t + 1];
        final i2 = indices[t + 2];

        final x0 = pos[i0 * 3], y0 = pos[i0 * 3 + 1], z0 = pos[i0 * 3 + 2];
        final x1 = pos[i1 * 3], y1 = pos[i1 * 3 + 1], z1 = pos[i1 * 3 + 2];
        final x2 = pos[i2 * 3], y2 = pos[i2 * 3 + 1], z2 = pos[i2 * 3 + 2];

        final area = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0);
        if (area.abs() < 1e-10) continue;

        final triMinX = math.min(x0, math.min(x1, x2));
        final triMaxX = math.max(x0, math.max(x1, x2));
        final triMinY = math.min(y0, math.min(y1, y2));
        final triMaxY = math.max(y0, math.max(y1, y2));

        if (triMaxX < gridMinX - 1e-4 ||
            triMinX > gridMaxX + 1e-4 ||
            triMaxY < gridMinY - 1e-4 ||
            triMinY > gridMaxY + 1e-4) {
          continue;
        }

        for (var iy = 0; iy < ny; iy++) {
          final py = pys[iy];
          if (py < triMinY - 1e-4 || py > triMaxY + 1e-4) continue;
          for (var ix = 0; ix < nx; ix++) {
            final px = pxs[ix];
            if (px < triMinX - 1e-4 || px > triMaxX + 1e-4) continue;
            final w0 = ((x1 - px) * (y2 - py) - (y1 - py) * (x2 - px)) / area;
            final w1 = ((x2 - px) * (y0 - py) - (y2 - py) * (x0 - px)) / area;
            final w2 = 1.0 - w0 - w1;
            if (w0 < -1e-3 || w1 < -1e-3 || w2 < -1e-3) continue;

            final pz = w0 * z0 + w1 * z1 + w2 * z2;
            final pIdx = iy * nx + ix;
            if (pz >= splitZ) {
              hasPlus[pIdx] = true;
            } else {
              hasMinus[pIdx] = true;
            }
            hitZs.add(pz);
          }
        }
      }
    }

    var plusCount = 0;
    var minusCount = 0;
    for (var i = 0; i < nx * ny; i++) {
      if (hasPlus[i]) plusCount++;
      if (hasMinus[i]) minusCount++;
    }
    return (plusCount: plusCount, minusCount: minusCount, hitZs: hitZs);
  }

  final resPlus = probeFaceCavity(zPlus, yBoundsPlus.$1, yBoundsPlus.$2);
  final resMinus = probeFaceCavity(zMinus, yBoundsMinus.$1, yBoundsMinus.$2);

  final openPlus = resPlus.minusCount - resPlus.plusCount;
  final openMinus = resMinus.plusCount - resMinus.minusCount;

  var latSumZ = 0.0;
  var latCount = 0;
  for (final prim in restPose.primitives) {
    final pos = prim.positions;
    final vCount = pos.length ~/ 3;
    for (var v = 0; v < vCount; v++) {
      final x = pos[v * 3];
      if ((x - cx).abs() >= 0.32 * sizeX) {
        latSumZ += pos[v * 3 + 2];
        latCount++;
      }
    }
  }
  final latCenterZ = latCount > 0 ? latSumZ / latCount : bbox.center.z;

  final bool flipYaw180;
  if (openMinus > openPlus + 6) {
    flipYaw180 = true;
  } else if (openPlus > openMinus + 6) {
    flipYaw180 = false;
  } else if (isElongatedZ && latCenterZ < bbox.center.z - 0.05 * sizeZ) {
    flipYaw180 = true;
  } else {
    flipYaw180 = false;
  }

  final capCenterZ = flipYaw180 ? zMinus : zPlus;
  final selMinY = flipYaw180 ? yBoundsMinus.$1 : yBoundsPlus.$1;
  final selMaxY = flipYaw180 ? yBoundsMinus.$2 : yBoundsPlus.$2;
  final capCenterY = isElongatedZ ? 0.5 * (selMinY + selMaxY) : bbox.center.y;
  final headCenter = Vec3(cx, capCenterY, capCenterZ);

  final selectedHits = flipYaw180 ? resMinus.hitZs : resPlus.hitZs;
  var maxBackWallVz = 0.0;
  var foundBackWall = false;
  for (final pz in selectedHits) {
    final vz = flipYaw180 ? (capCenterZ - pz) : (pz - capCenterZ);
    if (vz >= 0.0 && vz <= 0.22 * capDepth) {
      if (!foundBackWall || vz > maxBackWallVz) {
        maxBackWallVz = vz;
        foundBackWall = true;
      }
    }
  }
  final frontSplitViewZ = foundBackWall
      ? math.min(0.24 * capDepth, maxBackWallVz + 0.02 * capDepth)
      : 0.0;

  return HairMountAnalysis(
    headCenter: headCenter,
    sourceInnerRadius: sourceInnerRadius,
    flipYaw180: flipYaw180,
    frontSplitViewZ: frontSplitViewZ,
  );
}

final Vec3 _viewLightDir = const Vec3(-0.35, 0.72, 0.60).normalized();

int quantizeCelShade(double ndotl) {
  if (ndotl < 0.10) return 0;
  if (ndotl < 0.38) return 1;
  if (ndotl < 0.72) return 2;
  return 3;
}

class RasterizedCell {
  const RasterizedCell({required this.indices, required this.anchors});

  final Uint8List indices;
  final FrameAnchors anchors;
}

/// Visible output-space bounds and pixel count from straight RGBA.
({PixelRect rect, int count}) rgbaBounds(Uint8List rgba, int width) {
  var minX = width, minY = rgba.length ~/ (width * 4);
  var maxX = -1, maxY = -1, count = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i + 3] == 0) continue;
    final pixel = i ~/ 4;
    final x = pixel % width, y = pixel ~/ width;
    minX = math.min(minX, x);
    minY = math.min(minY, y);
    maxX = math.max(maxX, x);
    maxY = math.max(maxY, y);
    count++;
  }
  return (
    rect: count == 0
        ? const PixelRect(x: 0, y: 0, width: 0, height: 0)
        : PixelRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1,
          ),
    count: count,
  );
}

class OrthoPixelRasterizer {
  /// Rasterizes an evaluated pose into [outBuffer], recording fixed colors into [quantizer].
  static FrameAnchors rasterizePose({
    required GlbModel model,
    required EvaluatedPose pose,
    required OrthoCamera camera,
    required BakeDirection direction,
    required PixelClassifier classifier,
    required RawCellBuffer outBuffer,
    required FixedPaletteQuantizer quantizer,
    double yShift = 0.0,
    HairLayerFilter hairFilter = HairLayerFilter.all,
    double? hairSplitViewZ,
    Vec3? headCenterOverride,
    bool flipYaw180 = false,
  }) {
    outBuffer.clear();
    return _rasterizePose(
      model: model,
      pose: pose,
      camera: camera,
      direction: direction,
      classifier: classifier,
      outBuffer: outBuffer,
      quantizer: quantizer,
      yShift: yShift,
      hairFilter: hairFilter,
      hairSplitViewZ: hairSplitViewZ,
      headCenterOverride: headCenterOverride,
      flipYaw180: flipYaw180,
    );
  }

  static ({Uint8List rgba, Uint8List? maskRgba, FrameAnchors anchors})
  rasterizeSmoothPose({
    required GlbModel model,
    required EvaluatedPose pose,
    required OrthoCamera camera,
    required BakeDirection direction,
    required PixelClassifier classifier,
    required int factor,
    required bool mask,
    double yShift = 0.0,
    HairLayerFilter hairFilter = HairLayerFilter.all,
    double? hairSplitViewZ,
    Vec3? headCenterOverride,
    bool flipYaw180 = false,
  }) {
    if (!supportedSsaa(factor)) {
      throw ArgumentError.value(factor, 'factor', 'Expected 2 or 4');
    }
    final samples = SmoothSampleBuffer(
      camera.cellWidth,
      camera.cellHeight,
      factor,
      mask: mask,
    );
    final projected = _rasterizePose(
      model: model,
      pose: pose,
      camera: camera,
      direction: direction,
      classifier: classifier,
      smooth: samples,
      yShift: yShift,
      hairFilter: hairFilter,
      hairSplitViewZ: hairSplitViewZ,
      headCenterOverride: headCenterOverride,
      flipYaw180: flipYaw180,
    );
    final result = samples.resolve();
    final visible = rgbaBounds(result.rgba, camera.cellWidth);
    return (
      rgba: result.rgba,
      maskRgba: result.maskRgba,
      anchors: FrameAnchors(
        feet: projected.feet,
        head: projected.head,
        headRadiusPx: projected.headRadiusPx,
        handLeft: projected.handLeft,
        handRight: projected.handRight,
        bbox2d: visible.rect,
      ),
    );
  }

  static FrameAnchors _rasterizePose({
    required GlbModel model,
    required EvaluatedPose pose,
    required OrthoCamera camera,
    required BakeDirection direction,
    required PixelClassifier classifier,
    RawCellBuffer? outBuffer,
    FixedPaletteQuantizer? quantizer,
    SmoothSampleBuffer? smooth,
    double yShift = 0.0,
    HairLayerFilter hairFilter = HairLayerFilter.all,
    double? hairSplitViewZ,
    Vec3? headCenterOverride,
    bool flipYaw180 = false,
  }) {
    final factor = smooth?.factor ?? 1;
    final w = smooth?.sampleWidth ?? outBuffer!.width;
    final h = smooth?.sampleHeight ?? outBuffer!.height;
    final viewDir = flipYaw180 ? direction.opposite : direction;
    final effectiveHeadCenter = headCenterOverride ?? pose.metrics.headCenter;
    final headCenterView = camera.worldToView(
      effectiveHeadCenter,
      viewDir,
      yShift: yShift,
    );
    final splitZ = hairSplitViewZ ?? camera.yawDepth(headCenterView);
    final worldUp = camera.dirToView(Vec3.unitY, viewDir);

    // A tilted view sees the rear of the crown above the yaw split. Keep
    // those samples in front of the scalp, without moving the lower fringe.
    final shortHair =
        smooth != null &&
        camera.tilted &&
        classifier.assetId == 'hair_short_messy';
    final crownY = camera.projectView(headCenterView).y * factor;
    for (final prim in pose.primitives) {
      final mat = prim is SmoothHem
          ? SmoothHem.material
          : model.materials[prim.materialIndex];
      final pos = prim.positions;
      final norm = prim.normals;
      final uvs = prim.texCoords;
      final indices = prim.indices;
      final domBones = prim.dominantBoneNames;

      final vCount = pos.length ~/ 3;
      final vx = Float64List(vCount);
      final vy = Float64List(vCount);
      final vz = Float64List(vCount);
      final hairDepth = hairFilter == HairLayerFilter.all || !camera.tilted
          ? vz
          : Float64List(vCount);
      final vnx = Float64List(vCount);
      final vny = Float64List(vCount);
      final vnz = Float64List(vCount);

      for (var i = 0; i < vCount; i++) {
        final b = i * 3;
        final vp = camera.worldToView(
          Vec3(pos[b], pos[b + 1], pos[b + 2]),
          viewDir,
          yShift: yShift,
        );
        final pp = camera.projectView(vp);
        vx[i] = pp.x * factor;
        vy[i] = pp.y * factor;
        vz[i] = vp.z;
        if (!identical(hairDepth, vz)) hairDepth[i] = camera.yawDepth(vp);
        if (norm != null) {
          final vn = camera.dirToView(
            Vec3(norm[b], norm[b + 1], norm[b + 2]),
            viewDir,
          );
          vnx[i] = vn.x;
          vny[i] = vn.y;
          vnz[i] = vn.z;
        }
      }

      for (var t = 0; t + 2 < indices.length; t += 3) {
        final i0 = indices[t];
        final i1 = indices[t + 1];
        final i2 = indices[t + 2];

        final x0 = vx[i0], y0 = vy[i0], z0 = vz[i0];
        final x1 = vx[i1], y1 = vy[i1], z1 = vz[i1];
        final x2 = vx[i2], y2 = vy[i2], z2 = vz[i2];

        final area = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0);
        if (area.abs() < 1e-6) continue;
        if (!mat.doubleSided && area > 0) continue;

        final minPx = math
            .max(0, math.min(x0, math.min(x1, x2)).floor())
            .clamp(0, w - 1);
        final maxPx = math
            .min(w - 1, math.max(x0, math.max(x1, x2)).ceil())
            .clamp(0, w - 1);
        final minPy = math
            .max(0, math.min(y0, math.min(y1, y2)).floor())
            .clamp(0, h - 1);
        final maxPy = math
            .min(h - 1, math.max(y0, math.max(y1, y2)).ceil())
            .clamp(0, h - 1);

        Vec3? flatNorm;
        if (norm == null) {
          final p0 = Vec3(pos[i0 * 3], pos[i0 * 3 + 1], pos[i0 * 3 + 2]);
          final p1 = Vec3(pos[i1 * 3], pos[i1 * 3 + 1], pos[i1 * 3 + 2]);
          final p2 = Vec3(pos[i2 * 3], pos[i2 * 3 + 1], pos[i2 * 3 + 2]);
          flatNorm = camera.dirToView(
            (p1 - p0).cross(p2 - p0).normalized(),
            viewDir,
          );
        }

        final u0 = uvs != null ? uvs[i0 * 2] : 0.0;
        final v0 = uvs != null ? uvs[i0 * 2 + 1] : 0.0;
        final u1 = uvs != null ? uvs[i1 * 2] : 0.0;
        final v1 = uvs != null ? uvs[i1 * 2 + 1] : 0.0;
        final u2 = uvs != null ? uvs[i2 * 2] : 0.0;
        final v2 = uvs != null ? uvs[i2 * 2 + 1] : 0.0;

        final b0 = boneRegionFromName(domBones[i0]);
        final b1 = boneRegionFromName(domBones[i1]);
        final b2 = boneRegionFromName(domBones[i2]);

        for (var py = minPy; py <= maxPy; py++) {
          final sy = py + 0.5;
          for (var px = minPx; px <= maxPx; px++) {
            final sx = px + 0.5;
            final w0 = ((x1 - sx) * (y2 - sy) - (y1 - sy) * (x2 - sx)) / area;
            final w1 = ((x2 - sx) * (y0 - sy) - (y2 - sy) * (x0 - sx)) / area;
            final w2 = 1.0 - w0 - w1;
            if (w0 < -1e-3 || w1 < -1e-3 || w2 < -1e-3) continue;

            final z = w0 * z0 + w1 * z1 + w2 * z2;
            if (hairFilter != HairLayerFilter.all) {
              final splitDepth = camera.tilted
                  ? w0 * hairDepth[i0] + w1 * hairDepth[i1] + w2 * hairDepth[i2]
                  : z;
              final front = splitDepth >= splitZ || (shortHair && sy <= crownY);
              if (front == (hairFilter == HairLayerFilter.backOnly)) {
                continue;
              }
            }

            final pixIdx = py * w + px;
            if (smooth != null
                ? !smooth.couldBeVisible(pixIdx, z)
                : z <= outBuffer!.zBuf[pixIdx]) {
              continue;
            }

            final u = w0 * u0 + w1 * u1 + w2 * u2;
            final v = w0 * v0 + w1 * v1 + w2 * v2;
            final texel = smooth == null
                ? null
                : sampleSmoothMaterial(mat, u, v);
            final (cr, cg, cb, ca) =
                texel?.bytes ?? sampleMaterialColor(mat, u, v);
            final coverage = texel == null
                ? (materialKeepsAlpha(mat, ca) ? 1.0 : 0.0)
                : switch (mat.alphaMode) {
                    'MASK' => texel.$4 >= mat.alphaCutoff * 255 ? 1.0 : 0.0,
                    'BLEND' => (texel.$4 / 255).clamp(0.0, 1.0),
                    _ => 1.0,
                  };
            if (coverage <= 0) continue;

            Vec3 nVec;
            if (flatNorm != null) {
              nVec = flatNorm;
            } else {
              nVec = Vec3(
                w0 * vnx[i0] + w1 * vnx[i1] + w2 * vnx[i2],
                w0 * vny[i0] + w1 * vny[i1] + w2 * vny[i2],
                w0 * vnz[i0] + w1 * vnz[i1] + w2 * vnz[i2],
              ).normalized();
            }
            if (mat.doubleSided && nVec.z < 0) {
              nVec = -nVec;
            }

            final domBone = (w0 >= w1 && w0 >= w2) ? b0 : (w1 >= w2 ? b1 : b2);

            final modelZ =
                w0 * pos[i0 * 3 + 2] +
                w1 * pos[i1 * 3 + 2] +
                w2 * pos[i2 * 3 + 2];

            final band = prim is SmoothHem
                ? PaletteBand.primary
                : classifier.classifyBand(
                    r: cr,
                    g: cg,
                    b: cb,
                    a: ca,
                    material: mat,
                    boneRegion: domBone,
                    modelZ: modelZ,
                  );

            if (smooth != null) {
              final light = smoothLightMultiplier(nVec, worldUp);
              final tint = band == PaletteBand.primary
                  ? classifier.smoothPrimaryRgb ??
                        (prim is SmoothHem
                            ? classifier.bodyProfile!.primaryRgb
                            : null)
                  : null;
              smooth.write(
                pixIdx,
                depth: z,
                r: ((tint?[0] ?? texel!.$1) * light).round().clamp(0, 255),
                g: ((tint?[1] ?? texel!.$2) * light).round().clamp(0, 255),
                b: ((tint?[2] ?? texel!.$3) * light).round().clamp(0, 255),
                alpha: coverage,
                band: smoothBandId(band),
                light: light,
              );
              continue;
            }

            final shade = quantizeCelShade(nVec.dot(_viewLightDir));
            // Apply subtle cel-shading modulation to fixed colors.
            var fr = cr;
            var fg = cg;
            var fb = cb;
            if (band == PaletteBand.fixed) {
              const mul = [0.68, 0.84, 1.0, 1.10];
              final m = mul[shade];
              fr = (cr * m).round().clamp(0, 255);
              fg = (cg * m).round().clamp(0, 255);
              fb = (cb * m).round().clamp(0, 255);
              quantizer!.recordRgb(fr, fg, fb);
            }

            outBuffer!.zBuf[pixIdx] = z;
            outBuffer.bands[pixIdx] = band;
            outBuffer.shadeLevels[pixIdx] = shade;
            outBuffer.r[pixIdx] = fr;
            outBuffer.g[pixIdx] = fg;
            outBuffer.b[pixIdx] = fb;
            outBuffer.a[pixIdx] = ca;
          }
        }
      }
    }

    // Project anchors.
    final m = pose.metrics;
    final feetPt = camera.projectView(
      camera.worldToView(
        Vec3(m.bbox3d.center.x, m.feetY, m.bbox3d.center.z),
        viewDir,
        yShift: yShift,
      ),
    );
    final headPt = camera.projectView(headCenterView);
    final lHandPt = camera.projectView(
      camera.worldToView(m.leftHand, viewDir, yShift: yShift),
    );
    final rHandPt = camera.projectView(
      camera.worldToView(m.rightHand, viewDir, yShift: yShift),
    );

    return FrameAnchors(
      feet: feetPt,
      head: headPt,
      headRadiusPx: m.headRadius * camera.pixelsPerMeter,
      handLeft: lHandPt,
      handRight: rHandPt,
      bbox2d: const PixelRect(x: 0, y: 0, width: 0, height: 0),
    );
  }

  /// Finalizes [raw] into palette indices, optionally adding a 1-px outline.
  static RasterizedCell finalizeCell({
    required RawCellBuffer raw,
    required FixedPaletteLookup lookup,
    required FrameAnchors preAnchors,
    bool addOutline = true,
  }) {
    final w = raw.width;
    final h = raw.height;
    final indices = Uint8List(w * h);

    for (var i = 0; i < w * h; i++) {
      final band = raw.bands[i];
      final shade = raw.shadeLevels[i];
      switch (band) {
        case PaletteBand.transparent:
          indices[i] = PaletteIndices.transparent;
        case PaletteBand.outline:
          indices[i] = PaletteIndices.outline;
        case PaletteBand.skin:
          indices[i] = PaletteIndices.skinStart + shade;
        case PaletteBand.hair:
          indices[i] = PaletteIndices.hairStart + shade;
        case PaletteBand.primary:
          indices[i] = PaletteIndices.primaryStart + shade;
        case PaletteBand.accent:
          indices[i] = PaletteIndices.accentStart + shade;
        case PaletteBand.glassesLens:
          indices[i] = shade >= 3
              ? PaletteIndices.glassesLensGlint
              : PaletteIndices.glassesLensBase;
        case PaletteBand.helmetVisor:
          indices[i] = shade >= 3
              ? PaletteIndices.helmetVisorGlint
              : PaletteIndices.helmetVisorBase;
        case PaletteBand.fixed:
          indices[i] = lookup.indexForRgb(raw.r[i], raw.g[i], raw.b[i]);
      }
    }

    if (addOutline) {
      // 1-px dark outline on transparent pixels beside a non-outline pixel.
      final copy = Uint8List.fromList(indices);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final idx = y * w + x;
          if (copy[idx] != 0) continue;
          final touch =
              (x > 0 && copy[idx - 1] > 1) ||
              (x + 1 < w && copy[idx + 1] > 1) ||
              (y > 0 && copy[idx - w] > 1) ||
              (y + 1 < h && copy[idx + w] > 1);
          if (touch) {
            indices[idx] = PaletteIndices.outline;
          }
        }
      }
    }

    var minX = w;
    var minY = h;
    var maxX = -1;
    var maxY = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (indices[y * w + x] != 0) {
          if (x < minX) minX = x;
          if (y < minY) minY = y;
          if (x > maxX) maxX = x;
          if (y > maxY) maxY = y;
        }
      }
    }
    final rect = maxX >= minX
        ? PixelRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1,
          )
        : const PixelRect(x: 0, y: 0, width: 0, height: 0);

    return RasterizedCell(
      indices: indices,
      anchors: FrameAnchors(
        feet: preAnchors.feet,
        head: preAnchors.head,
        headRadiusPx: preAnchors.headRadiusPx,
        handLeft: preAnchors.handLeft,
        handRight: preAnchors.handRight,
        bbox2d: rect,
      ),
    );
  }
}
