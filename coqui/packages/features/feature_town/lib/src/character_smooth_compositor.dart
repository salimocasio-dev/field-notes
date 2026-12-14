import 'dart:math' as math;
import 'dart:typed_data';

import 'package:feature_town/src/character_face_styling.dart';
import 'package:material_ui/material_ui.dart' show Color;

/// 8-bit RGB target color for band recoloring in v2 smooth sprite cells.
typedef SmoothRgb = ({int r, int g, int b});

/// Smooth mask band ids (`R` channel of `band_light_rgba8` masks).
const int smoothSkinBand = 1;
const int smoothHairBand = 2;
const int smoothPrimaryBand = 3;
const int smoothAccentBand = 4;

/// Extracts clamped 8-bit RGB channels from a Flutter [Color].
SmoothRgb smoothRgbFromColor(Color color) => (
  r: (color.r * 255).round().clamp(0, 255),
  g: (color.g * 255).round().clamp(0, 255),
  b: (color.b * 255).round().clamp(0, 255),
);

/// Recolors a v2 smooth `0xAABBGGRR` cell buffer using its `band_light_rgba8`
/// mask (`R = band 0..4`, `G = lighting 0..255 -> 2.0 * G / 255.0`).
///
/// Uncustomized bands and band `0` keep the original baked color pixel. When
/// [translucentGlass] is true (for round/rect glasses), already-translucent
/// baked lens pixels (`alpha < 220`) are preserved and any opaque bright fixed
/// lens pixel (`band == 0 && alpha >= 220 && r,g,b >= 70`) is tinted to cool
/// translucent glass (`alpha = 72`). When [splitOverallsDenim] is true, blue
/// denim pixels (`b > r + 12`) in [smoothPrimaryBand] are routed to
/// [smoothAccentBand] (`accent` / Bottom swatch) while warm shirt pixels remain
/// in [smoothPrimaryBand] (`primary` / Top swatch).
Uint32List recolorSmoothCell({
  required Uint32List colorPixels,
  required Uint8List maskRgba,
  SmoothRgb? skin,
  SmoothRgb? hair,
  SmoothRgb? primary,
  SmoothRgb? accent,
  bool translucentGlass = false,
  bool splitOverallsDenim = false,
}) {
  final count = colorPixels.length;
  final out = Uint32List(count);
  final maxMask = maskRgba.length ~/ 4;
  final len = math.min(count, maxMask);

  for (var i = 0; i < len; i++) {
    final colorPx = colorPixels[i];
    final a = (colorPx >>> 24) & 0xFF;
    if (a == 0) continue;

    final maskBase = i * 4;
    var band = maskRgba[maskBase];

    if (splitOverallsDenim && band == smoothPrimaryBand) {
      final r = colorPx & 0xFF;
      final b = (colorPx >>> 16) & 0xFF;
      if (b > r + 12) {
        band = smoothAccentBand;
      }
    }

    if (translucentGlass && band == 0) {
      if (a < 220) {
        out[i] = colorPx;
        continue;
      }
      final r = colorPx & 0xFF;
      final g = (colorPx >>> 8) & 0xFF;
      final b = (colorPx >>> 16) & 0xFF;
      if (r >= 70 && g >= 70 && b >= 70) {
        final nr = (r * 0.85).round().clamp(0, 255);
        final ng = (g * 0.92).round().clamp(0, 255);
        final nb = math.min(255, (b * 1.08 + 16).round());
        out[i] = ((72 << 24) | (nb << 16) | (ng << 8) | nr) & 0xFFFFFFFF;
        continue;
      }
    }

    final SmoothRgb? target = switch (band) {
      smoothSkinBand => skin,
      smoothHairBand => hair,
      smoothPrimaryBand => primary,
      smoothAccentBand => accent,
      _ => null,
    };
    if (target == null) {
      out[i] = colorPx;
      continue;
    }

    final light = (2.0 * maskRgba[maskBase + 1]) / 255.0;
    final nr = (target.r * light).round().clamp(0, 255);
    final ng = (target.g * light).round().clamp(0, 255);
    final nb = (target.b * light).round().clamp(0, 255);
    out[i] = ((a << 24) | (nb << 16) | (ng << 8) | nr) & 0xFFFFFFFF;
  }
  return out;
}

/// Porter-Duff alpha-overs [srcPixels] (`0xAABBGGRR`) directly onto [dst] over
/// `[start, pixelCount)`.
void blitRgbaFullCell({
  required Uint32List dst,
  required int pixelCount,
  int start = 0,
  required Uint32List srcPixels,
}) {
  final len = math.min(pixelCount, srcPixels.length);
  for (var i = start; i < len; i++) {
    final px = srcPixels[i];
    if ((px >>> 24) == 0) continue;
    blendPixelOver(dst, i, px);
  }
}

/// Premultiplied bilinear-sampled scaled RGBA compositing aligned at
/// `(sourceX, sourceY) -> (targetX, targetY)`, matching #1479 anti-aliased
/// compositing with optional [minDstY] clipping and [clipOuterHalo].
void compositeScaledRgba({
  required Uint32List dst,
  required int w,
  required int h,
  required Uint32List srcPixels,
  required double targetX,
  required double targetY,
  required double sourceX,
  required double sourceY,
  required double scale,
  int minDstY = 0,
  bool clipOuterHalo = false,
}) {
  if (!scale.isFinite || scale <= 0) return;
  final srcLen = srcPixels.length;

  int sample(int sx, int sy) {
    if (sx < 0 || sx >= w || sy < 0 || sy >= h) return 0;
    final offset = sy * w + sx;
    if (offset >= srcLen) return 0;
    return srcPixels[offset];
  }

  for (var py = math.max(0, minDstY); py < h; py++) {
    final srcY = (py - targetY) / scale + sourceY;
    final y0 = srcY.floor();
    final y1 = y0 + 1;
    if (y1 < 0 || y0 >= h) continue;
    final fy = srcY - y0;
    final invFy = 1.0 - fy;
    final dstRow = py * w;
    for (var px = 0; px < w; px++) {
      final srcX = (px - targetX) / scale + sourceX;
      final x0 = srcX.floor();
      final x1 = x0 + 1;
      if (x1 < 0 || x0 >= w) continue;
      final c00 = sample(x0, y0);
      final c10 = sample(x1, y0);
      final c01 = sample(x0, y1);
      final c11 = sample(x1, y1);
      if (((c00 | c10 | c01 | c11) >>> 24) == 0) continue;
      if (clipOuterHalo && (dst[dstRow + px] >>> 24) == 0) continue;
      if (c00 == c10 && c00 == c01 && c00 == c11) {
        blendPixelOver(dst, dstRow + px, c00);
        continue;
      }
      final fx = srcX - x0;
      final invFx = 1.0 - fx;
      var sumA = 0.0;
      var sumPr = 0.0;
      var sumPg = 0.0;
      var sumPb = 0.0;

      final a00 = (c00 >>> 24) & 0xFF;
      if (a00 != 0) {
        final wa = invFx * invFy * a00;
        sumA += wa;
        sumPr += wa * (c00 & 0xFF);
        sumPg += wa * ((c00 >>> 8) & 0xFF);
        sumPb += wa * ((c00 >>> 16) & 0xFF);
      }
      final a10 = (c10 >>> 24) & 0xFF;
      if (a10 != 0) {
        final wa = fx * invFy * a10;
        sumA += wa;
        sumPr += wa * (c10 & 0xFF);
        sumPg += wa * ((c10 >>> 8) & 0xFF);
        sumPb += wa * ((c10 >>> 16) & 0xFF);
      }
      final a01 = (c01 >>> 24) & 0xFF;
      if (a01 != 0) {
        final wa = invFx * fy * a01;
        sumA += wa;
        sumPr += wa * (c01 & 0xFF);
        sumPg += wa * ((c01 >>> 8) & 0xFF);
        sumPb += wa * ((c01 >>> 16) & 0xFF);
      }
      final a11 = (c11 >>> 24) & 0xFF;
      if (a11 != 0) {
        final wa = fx * fy * a11;
        sumA += wa;
        sumPr += wa * (c11 & 0xFF);
        sumPg += wa * ((c11 >>> 8) & 0xFF);
        sumPb += wa * ((c11 >>> 16) & 0xFF);
      }

      final outA = sumA.round().clamp(0, 255);
      if (outA < 16) continue;
      if (clipOuterHalo && outA < 144 && (dst[dstRow + px] >>> 24) == 0) {
        continue;
      }
      final outR = (sumPr / sumA).round().clamp(0, 255);
      final outG = (sumPg / sumA).round().clamp(0, 255);
      final outB = (sumPb / sumA).round().clamp(0, 255);
      blendPixelOver(
        dst,
        dstRow + px,
        ((outA << 24) | (outB << 16) | (outG << 8) | outR) & 0xFFFFFFFF,
      );
    }
  }
}

/// Blits an unscaled legacy palette-indexed cell buffer into [dst].
void blitIndexedFullCell({
  required Uint32List dst,
  required int pixelCount,
  int start = 0,
  required Uint8List srcIndices,
  required Uint32List srcPalette,
}) {
  final len = math.min(pixelCount, srcIndices.length);
  for (var i = start; i < len; i++) {
    final idx = srcIndices[i];
    if (idx == 0 || idx >= srcPalette.length) continue;
    blendPixelOver(dst, i, srcPalette[idx]);
  }
}

/// Composites a legacy palette-indexed layer around `(sourceX, sourceY)` to
/// `(targetX, targetY)` at [scale], using nearest-neighbor on low-res cells or
/// shared premultiplied bilinear sampling (`compositeScaledRgba`) otherwise.
void compositeScaledIndexed({
  required Uint32List dst,
  required int w,
  required int h,
  required Uint8List srcIndices,
  required Uint32List srcPalette,
  required double targetX,
  required double targetY,
  required double sourceX,
  required double sourceY,
  required double scale,
  int minDstY = 0,
  bool skipOutlineIndex = false,
  bool? bilinear,
  bool clipOuterHalo = false,
}) {
  if (!scale.isFinite || scale <= 0) return;
  final palLen = srcPalette.length;
  final srcLen = srcIndices.length;
  final useBilinear = bilinear ?? (w > 64);

  if (!useBilinear) {
    for (var py = math.max(0, minDstY); py < h; py++) {
      final sy = ((py - targetY) / scale + sourceY).round();
      if (sy < 0 || sy >= h) continue;
      final srcRow = sy * w;
      final dstRow = py * w;
      for (var px = 0; px < w; px++) {
        final sx = ((px - targetX) / scale + sourceX).round();
        if (sx < 0 || sx >= w) continue;
        final offset = srcRow + sx;
        if (offset >= srcLen) continue;
        final idx = srcIndices[offset];
        if (idx == 0 || (skipOutlineIndex && idx == 1) || idx >= palLen) {
          continue;
        }
        blendPixelOver(dst, dstRow + px, srcPalette[idx]);
      }
    }
    return;
  }

  final rgbaPixels = Uint32List(srcLen);
  for (var i = 0; i < srcLen; i++) {
    final idx = srcIndices[i];
    if (idx == 0 || (skipOutlineIndex && idx == 1) || idx >= palLen) continue;
    rgbaPixels[i] = srcPalette[idx];
  }
  compositeScaledRgba(
    dst: dst,
    w: w,
    h: h,
    srcPixels: rgbaPixels,
    targetX: targetX,
    targetY: targetY,
    sourceX: sourceX,
    sourceY: sourceY,
    scale: scale,
    minDstY: minDstY,
    clipOuterHalo: clipOuterHalo,
  );
}
