import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';
import 'palette.dart';
import 'skeleton.dart';

enum BakeDirection {
  front('front', 0.0),
  right('right', 90.0),
  back('back', 180.0),
  left('left', 270.0);

  const BakeDirection(this.id, this.yawDegrees);

  final String id;
  final double yawDegrees;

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
  });

  final int cellWidth;
  final int cellHeight;
  final double pixelsPerMeter;
  final double worldOriginX;
  final double worldOriginZ;
  final double groundWorldY;
  final double groundPixelY;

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
  }) {
    final ppmFromHead = targetHeadRadiusPx / math.max(0.02, sourceInnerRadius);
    final usableH = math.max(8.0, cellHeight - 6.0);
    final usableW = math.max(8.0, cellWidth - 6.0);
    final maxAllowedPpm = math.min(
      usableH / math.max(0.05, bbox.size.y),
      usableW / math.max(0.05, math.max(bbox.size.x, bbox.size.z)),
    );
    final ppm = math.min(ppmFromHead, maxAllowedPpm);
    return OrthoCamera(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      pixelsPerMeter: ppm,
      worldOriginX: bbox.center.x,
      worldOriginZ: bbox.center.z,
      groundWorldY: bbox.center.y - (cellHeight * 0.48) / ppm,
      groundPixelY: cellHeight - 3.0,
    );
  }

  Vec3 worldToView(Vec3 p, BakeDirection dir, {double yShift = 0.0}) {
    final dx = p.x - worldOriginX;
    final dy = p.y - (groundWorldY - yShift);
    final dz = p.z - worldOriginZ;
    return switch (dir) {
      BakeDirection.front => Vec3(dx, dy, dz),
      BakeDirection.right => Vec3(dz, dy, -dx),
      BakeDirection.back => Vec3(-dx, dy, -dz),
      BakeDirection.left => Vec3(-dz, dy, dx),
    };
  }

  Vec3 dirToView(Vec3 d, BakeDirection dir) {
    return switch (dir) {
      BakeDirection.front => d,
      BakeDirection.right => Vec3(d.z, d.y, -d.x),
      BakeDirection.back => Vec3(-d.x, d.y, -d.z),
      BakeDirection.left => Vec3(-d.z, d.y, d.x),
    };
  }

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
  }) {
    outBuffer.clear();
    final w = outBuffer.width;
    final h = outBuffer.height;
    final headCenterView = camera.worldToView(
      pose.metrics.headCenter,
      direction,
      yShift: yShift,
    );
    final splitZ = hairSplitViewZ ?? headCenterView.z;

    for (final prim in pose.primitives) {
      final mat = model.materials[prim.materialIndex];
      final tex = mat.baseColorTexture;
      final factor = mat.baseColorFactor;
      final pos = prim.positions;
      final norm = prim.normals;
      final uvs = prim.texCoords;
      final indices = prim.indices;
      final domBones = prim.dominantBoneNames;

      final vCount = pos.length ~/ 3;
      final vx = Float64List(vCount);
      final vy = Float64List(vCount);
      final vz = Float64List(vCount);
      final vnx = Float64List(vCount);
      final vny = Float64List(vCount);
      final vnz = Float64List(vCount);

      for (var i = 0; i < vCount; i++) {
        final b = i * 3;
        final vp = camera.worldToView(
          Vec3(pos[b], pos[b + 1], pos[b + 2]),
          direction,
          yShift: yShift,
        );
        final pp = camera.projectView(vp);
        vx[i] = pp.x;
        vy[i] = pp.y;
        vz[i] = vp.z;
        if (norm != null) {
          final vn = camera.dirToView(
            Vec3(norm[b], norm[b + 1], norm[b + 2]),
            direction,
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
            direction,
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
            if (hairFilter == HairLayerFilter.backOnly && z >= splitZ) {
              continue;
            }
            if (hairFilter == HairLayerFilter.frontOnly && z < splitZ) {
              continue;
            }

            final pixIdx = py * w + px;
            if (z <= outBuffer.zBuf[pixIdx]) continue;

            // Sample texel color.
            var cr = (factor.x * 255).round().clamp(0, 255);
            var cg = (factor.y * 255).round().clamp(0, 255);
            var cb = (factor.z * 255).round().clamp(0, 255);
            var ca = (factor.w * 255).round().clamp(0, 255);

            if (tex != null) {
              final u = w0 * u0 + w1 * u1 + w2 * u2;
              final vt = w0 * v0 + w1 * v1 + w2 * v2;
              final uw = u - u.floorToDouble();
              final vw = vt - vt.floorToDouble();
              final tx = (uw * (tex.width - 1)).round().clamp(0, tex.width - 1);
              final ty = (vw * (tex.height - 1)).round().clamp(
                0,
                tex.height - 1,
              );
              final ti = (ty * tex.width + tx) * 4;
              cr = (tex.rgba[ti] * factor.x).round().clamp(0, 255);
              cg = (tex.rgba[ti + 1] * factor.y).round().clamp(0, 255);
              cb = (tex.rgba[ti + 2] * factor.z).round().clamp(0, 255);
              ca = (tex.rgba[ti + 3] * factor.w).round().clamp(0, 255);
            }

            if (mat.alphaMode == 'MASK') {
              if (ca < (mat.alphaCutoff * 255).round()) continue;
            } else if (mat.alphaMode == 'BLEND') {
              if (ca < 8) continue;
            } else {
              if (ca < 128) continue;
            }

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

            final ndotl = nVec.dot(_viewLightDir);
            final shade = quantizeCelShade(ndotl);

            final domBone = (w0 >= w1 && w0 >= w2) ? b0 : (w1 >= w2 ? b1 : b2);

            final modelZ =
                w0 * pos[i0 * 3 + 2] +
                w1 * pos[i1 * 3 + 2] +
                w2 * pos[i2 * 3 + 2];

            final band = classifier.classifyBand(
              r: cr,
              g: cg,
              b: cb,
              a: ca,
              material: mat,
              boneRegion: domBone,
              modelZ: modelZ,
            );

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
              quantizer.recordRgb(fr, fg, fb);
            }

            outBuffer.zBuf[pixIdx] = z;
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
        direction,
        yShift: yShift,
      ),
    );
    final headPt = camera.projectView(headCenterView);
    final lHandPt = camera.projectView(
      camera.worldToView(m.leftHand, direction, yShift: yShift),
    );
    final rHandPt = camera.projectView(
      camera.worldToView(m.rightHand, direction, yShift: yShift),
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

  /// Finalizes [raw] into palette indices 0..255 with a 1-px dark outline pass.
  static RasterizedCell finalizeCell({
    required RawCellBuffer raw,
    required FixedPaletteLookup lookup,
    required FrameAnchors preAnchors,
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

    // 1-px dark pixel outline pass on transparent pixels 4-connected to > 1.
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
