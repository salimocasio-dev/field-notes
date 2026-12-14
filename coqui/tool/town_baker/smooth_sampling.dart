import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';
import 'palette.dart';

bool supportedSsaa(int factor) => factor == 2 || factor == 4;

const smoothFixedBand = 0;
const smoothSkinBand = 1;
const smoothHairBand = 2;
const smoothPrimaryBand = 3;
const smoothAccentBand = 4;

int smoothBandId(PaletteBand band) => switch (band) {
  PaletteBand.skin => smoothSkinBand,
  PaletteBand.hair => smoothHairBand,
  PaletteBand.primary => smoothPrimaryBand,
  PaletteBand.accent => smoothAccentBand,
  _ => smoothFixedBand,
};

/// Sample repeated GLB UVs with bilinear filtering around texel centers.
(double, double, double, double) sampleSmoothMaterial(
  GlbMaterial material,
  double u,
  double v,
) {
  final tex = material.baseColorTexture;
  final f = material.baseColorFactor;
  if (tex == null) return (255 * f.x, 255 * f.y, 255 * f.z, 255 * f.w);

  final x = (u - u.floorToDouble()) * tex.width - 0.5;
  final y = (v - v.floorToDouble()) * tex.height - 0.5;
  final x0 = x.floor();
  final y0 = y.floor();
  final tx = x - x0;
  final ty = y - y0;
  final row0 = (y0 % tex.height) * tex.width;
  final row1 = ((y0 + 1) % tex.height) * tex.width;
  final col0 = x0 % tex.width;
  final col1 = (x0 + 1) % tex.width;
  final i00 = (row0 + col0) * 4;
  final i10 = (row0 + col1) * 4;
  final i01 = (row1 + col0) * 4;
  final i11 = (row1 + col1) * 4;
  final bytes = tex.rgba;
  double channel(int c) {
    final top = bytes[i00 + c] + (bytes[i10 + c] - bytes[i00 + c]) * tx;
    final bottom = bytes[i01 + c] + (bytes[i11 + c] - bytes[i01 + c]) * tx;
    return top + (bottom - top) * ty;
  }

  return (
    channel(0) * f.x,
    channel(1) * f.y,
    channel(2) * f.z,
    channel(3) * f.w,
  );
}

final Vec3 _keyLight = const Vec3(-0.35, 0.72, 0.60).normalized();

/// Half-Lambert plus ground bounce and a soft rim in camera space.
double smoothLightMultiplier(Vec3 normal, Vec3 worldUpInView) {
  final halfLambert = 0.5 + 0.5 * normal.dot(_keyLight).clamp(-1.0, 1.0);
  final groundBounce = 0.10 * math.max(0.0, -normal.dot(worldUpInView));
  final rim = 1.0 - normal.z.abs().clamp(0.0, 1.0);
  return 0.34 +
      0.86 * halfLambert * halfLambert +
      groundBounce +
      0.08 * rim * rim;
}

typedef _Fragment = ({
  double depth,
  int r,
  int g,
  int b,
  double alpha,
  int band,
  double light,
});

/// Nearest opaque fragment and the translucent fragments in front of it, per
/// sample. Translucent fragments are sorted front to back, independently of
/// primitive order.
class SmoothSampleBuffer {
  SmoothSampleBuffer(this.width, this.height, this.factor, {required this.mask})
    : _depth = Float64List(width * height * factor * factor),
      _colors = Uint8List(width * height * factor * factor * 3),
      _bands = mask ? Uint8List(width * height * factor * factor) : null,
      _light = mask ? Float32List(width * height * factor * factor) : null {
    _depth.fillRange(0, _depth.length, -double.infinity);
  }

  final int width;
  final int height;
  final int factor;
  final bool mask;
  int get sampleWidth => width * factor;
  int get sampleHeight => height * factor;

  final Float64List _depth;
  final Uint8List _colors;
  final Uint8List? _bands;
  final Float32List? _light;
  final _blends = <int, List<_Fragment>>{};

  bool couldBeVisible(int index, double depth) => depth > _depth[index];

  void write(
    int index, {
    required double depth,
    required int r,
    required int g,
    required int b,
    required double alpha,
    required int band,
    required double light,
  }) {
    if (alpha >= 1) {
      _depth[index] = depth;
      final i = index * 3;
      _colors[i] = r;
      _colors[i + 1] = g;
      _colors[i + 2] = b;
      _bands?[index] = band;
      _light?[index] = light;
      return;
    }

    final list = _blends.putIfAbsent(index, () => []);
    var i = 0;
    while (i < list.length && list[i].depth > depth + 1e-9) {
      i++;
    }
    // Adjacent triangles can hit the same sample along their shared edge.
    if (i < list.length && (list[i].depth - depth).abs() <= 1e-9) return;
    list.insert(i, (
      depth: depth,
      r: r,
      g: g,
      b: b,
      alpha: alpha,
      band: band,
      light: light,
    ));
  }

  /// Resolve coverage in premultiplied form, then write straight RGBA.
  ({Uint8List rgba, Uint8List? maskRgba}) resolve() {
    final rgba = Uint8List(width * height * 4);
    final maskRgba = mask ? Uint8List(rgba.length) : null;
    final bandWeights = Float64List(smoothAccentBand + 1);
    final bandLights = Float64List(smoothAccentBand + 1);
    final samples = factor * factor;

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        var a = 0.0, r = 0.0, g = 0.0, b = 0.0;
        if (mask) {
          bandWeights.fillRange(0, bandWeights.length, 0);
          bandLights.fillRange(0, bandLights.length, 0);
        }
        for (var sy = 0; sy < factor; sy++) {
          final row = (y * factor + sy) * sampleWidth + x * factor;
          for (var sx = 0; sx < factor; sx++) {
            final s = row + sx;
            final opaqueDepth = _depth[s];
            var remaining = 1.0;
            final blends = _blends[s];
            if (blends != null) {
              for (final f in blends) {
                if (f.depth <= opaqueDepth) break;
                final weight = remaining * f.alpha;
                remaining -= weight;
                a += weight;
                r += weight * f.r;
                g += weight * f.g;
                b += weight * f.b;
                if (mask) {
                  bandWeights[f.band] += weight;
                  bandLights[f.band] += weight * f.light;
                }
              }
            }
            if (opaqueDepth == -double.infinity) continue;
            a += remaining;
            final i = s * 3;
            r += remaining * _colors[i];
            g += remaining * _colors[i + 1];
            b += remaining * _colors[i + 2];
            if (mask) {
              final band = _bands![s];
              bandWeights[band] += remaining;
              bandLights[band] += remaining * _light![s];
            }
          }
        }

        final i = (y * width + x) * 4;
        final alpha = (a * 255 / samples).round().clamp(0, 255);
        if (alpha > 0) {
          rgba[i] = (r / a).round().clamp(0, 255);
          rgba[i + 1] = (g / a).round().clamp(0, 255);
          rgba[i + 2] = (b / a).round().clamp(0, 255);
          rgba[i + 3] = alpha;
        }
        if (maskRgba != null) {
          var band = smoothFixedBand;
          if (alpha > 0) {
            for (var c = 1; c < bandWeights.length; c++) {
              if (bandWeights[c] > bandWeights[band]) band = c;
            }
          }
          maskRgba[i] = band;
          if (band != smoothFixedBand) {
            final average = bandLights[band] / bandWeights[band];
            maskRgba[i + 1] = (average * 127.5).round().clamp(0, 255);
          }
          maskRgba[i + 3] = 255;
        }
      }
    }
    return (rgba: rgba, maskRgba: maskRgba);
  }
}
