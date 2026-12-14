import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart' show CharacterDirection8;
import 'package:feature_town/src/creator_sprite_pack.dart';

/// Cached head, eye, and torso anchor metrics inspected from a [CreatorSpriteCell].
final class HeadFaceMetrics {
  const HeadFaceMetrics({
    required this.headTopY,
    required this.eyeY,
    required this.eyeCenterX,
    required this.leftEyeX,
    required this.rightEyeX,
    required this.leftEyeOuterX,
    required this.rightEyeOuterX,
    required this.hasDetectedEyes,
    required this.torsoTopY,
    required this.torsoBotY,
  });

  final int headTopY;
  final double eyeY;
  final double eyeCenterX;
  final double leftEyeX;
  final double rightEyeX;
  final double leftEyeOuterX;
  final double rightEyeOuterX;
  final bool hasDetectedEyes;
  final int torsoTopY;
  final int torsoBotY;
}

/// Non-transparent content bounds of a gear [CreatorSpriteCell].
typedef GearContentBounds = ({int minX, int maxX, int minY, int maxY});

/// Bounding box of translucent lens interior pixels in a glasses [CreatorSpriteCell].
typedef LensOpeningBounds = ({
  int minX,
  int maxX,
  int minY,
  int maxY,
  bool hasLensPixels,
});

const int _eyelashColor = 0xEB26181C;
const int _catchlightColor = 0xD0FFF8F2;
const int _cheekBlushColor = 0x587E6EE4;
const int _lipTintColor = 0x916C62C4;

const Set<String> _unisexTopBodyIds = {
  'body_child',
  'body_toddler',
  'body_casual_tee',
  'body_kid_hoodie',
  'body_hoodie',
  'body_work_shirt',
  'body_cardigan',
};

final Expando<List<HeadFaceMetrics?>> _faceMetricsCache =
    Expando<List<HeadFaceMetrics?>>('headFaceMetrics');

final Expando<GearContentBounds> _gearBoundsCache = Expando<GearContentBounds>(
  'gearContentBounds',
);

final Expando<LensOpeningBounds> _lensBoundsCache = Expando<LensOpeningBounds>(
  'lensOpeningBounds',
);

/// Computes and caches the bounding box of visible pixels in [cell].
GearContentBounds gearContentBounds(CreatorSpriteCell cell, int w, int h) {
  final cached = _gearBoundsCache[cell];
  if (cached != null) return cached;
  final smoothPixels = cell.isSmooth ? cell.smoothColorPixels : null;
  final indices = cell.indices;
  var minX = w;
  var maxX = -1;
  var minY = h;
  var maxY = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final visible = smoothPixels != null
          ? ((smoothPixels[row + x] >>> 24) & 0xFF) >= 16
          : indices[row + x] != 0;
      if (!visible) continue;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  final GearContentBounds bounds;
  if (maxX < 0 || maxY < 0) {
    final cx = cell.headX.round().clamp(0, w - 1);
    final cy = cell.headY.round().clamp(0, h - 1);
    bounds = (minX: cx, maxX: cx, minY: cy, maxY: cy);
  } else {
    bounds = (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }
  _gearBoundsCache[cell] = bounds;
  return bounds;
}

/// Computes and caches the bounding box of translucent lens interior pixels
/// in a glasses [cell].
LensOpeningBounds lensOpeningBounds(
  CreatorSpriteCell cell,
  Uint32List rawPalette,
  int w,
  int h,
) {
  final cached = _lensBoundsCache[cell];
  if (cached != null) return cached;
  final smoothPixels = cell.isSmooth ? cell.smoothColorPixels : null;
  final smoothMask = cell.isSmooth ? cell.smoothMaskRgba : null;
  final indices = cell.indices;
  var minX = w;
  var maxX = -1;
  var minY = h;
  var maxY = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final offset = row + x;
      final bool isLens;
      if (smoothPixels != null && smoothMask != null) {
        final maskBand = smoothMask[offset * 4];
        if (maskBand != 0) continue;
        final col = smoothPixels[offset];
        final a = (col >>> 24) & 0xFF;
        if (a == 0) continue;
        final r = col & 0xFF;
        final g = (col >>> 8) & 0xFF;
        final b = (col >>> 16) & 0xFF;
        isLens = a < 240 || (r >= 80 && g >= 80 && b >= 80);
      } else {
        final idx = indices[offset];
        if (idx < 22 || idx >= rawPalette.length) continue;
        final col = rawPalette[idx];
        final a = (col >>> 24) & 0xFF;
        if (a == 0) continue;
        final r = col & 0xFF;
        final g = (col >>> 8) & 0xFF;
        final b = (col >>> 16) & 0xFF;
        isLens = r >= 80 && g >= 80 && b >= 80;
      }
      if (isLens) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  final LensOpeningBounds bounds = (maxX < 0 || maxY < 0)
      ? (minX: 0, maxX: 0, minY: 0, maxY: 0, hasLensPixels: false)
      : (minX: minX, maxX: maxX, minY: minY, maxY: maxY, hasLensPixels: true);
  _lensBoundsCache[cell] = bounds;
  return bounds;
}

/// Inspects and caches head-top, eye, and torso boundaries for [cell] in [direction].
HeadFaceMetrics faceMetricsForCell(
  CreatorSpriteCell cell,
  Uint32List basePalette,
  int w,
  int h, {
  CharacterDirection8 direction = CharacterDirection8.front,
}) {
  final dirCache = _faceMetricsCache[cell] ??= List<HeadFaceMetrics?>.filled(
    CharacterDirection8.values.length,
    null,
  );
  final cached = dirCache[direction.index];
  if (cached != null) return cached;

  final isSmooth = cell.isSmooth;
  final smoothPixels = isSmooth ? cell.smoothColorPixels : null;
  final smoothMask = isSmooth ? cell.smoothMaskRgba : null;
  final indices = cell.indices;

  bool isSkin(int offset) {
    if (smoothPixels != null && smoothMask != null) {
      return smoothMask[offset * 4] == 1 &&
          ((smoothPixels[offset] >>> 24) & 0xFF) > 128;
    }
    final idx = indices[offset];
    return idx >= 2 && idx <= 5;
  }

  bool isEyeCandidate(int offset) {
    if (smoothPixels != null && smoothMask != null) {
      if (smoothMask[offset * 4] == 1) return false;
      final col = smoothPixels[offset];
      final a = (col >>> 24) & 0xFF;
      final red = col & 0xFF;
      final green = (col >>> 8) & 0xFF;
      final blue = (col >>> 16) & 0xFF;
      return a > 200 && red < 65 && green < 65 && blue < 65;
    }
    final idx = indices[offset];
    if (idx == 0 || (idx >= 2 && idx <= 5) || idx >= basePalette.length) {
      return false;
    }
    final col = basePalette[idx];
    final a = (col >>> 24) & 0xFF;
    final red = col & 0xFF;
    final green = (col >>> 8) & 0xFF;
    final blue = (col >>> 16) & 0xFF;
    return a > 200 && red < 65 && green < 65 && blue < 65;
  }

  bool isTorsoPrimary(int offset) {
    if (smoothPixels != null && smoothMask != null) {
      return smoothMask[offset * 4] == 3 &&
          ((smoothPixels[offset] >>> 24) & 0xFF) > 128;
    }
    final idx = indices[offset];
    return idx >= 10 && idx <= 13;
  }

  final r = math.max(1.0, cell.headRadiusPx);
  final hx = cell.headX;
  final hy = cell.headY;

  final topScanStart = math.max(0, (hy - 1.6 * r).floor());
  final topScanEnd = math.min(h - 1, (hy + 1.25 * r).ceil());
  final leftScanStart = math.max(0, (hx - 1.3 * r).floor());
  final rightScanEnd = math.min(w - 1, (hx + 1.3 * r).ceil());

  int? detectedHeadTop;
  for (var y = topScanStart; y <= topScanEnd; y++) {
    final row = y * w;
    for (var x = leftScanStart; x <= rightScanEnd; x++) {
      if (isSkin(row + x)) {
        detectedHeadTop = y;
        break;
      }
    }
    if (detectedHeadTop != null) break;
  }
  final headTopY = detectedHeadTop ?? (hy - r).round().clamp(0, h - 1);

  final eyeScanStart = math.max(0, (headTopY + 0.45 * r).floor());
  final eyeScanEnd = direction == CharacterDirection8.front
      ? math.min(
          h - 1,
          math.min((hy + 0.65 * r).ceil(), (headTopY + 1.85 * r).ceil()),
        )
      : math.min(h - 1, (hy + 0.85 * r).ceil());
  final detectedPixels = <({int x, int y})>[];

  final maxDy = w <= 64 ? 3 : 5;
  bool hasSkinVertical(int x, int y, int dir) {
    for (var dy = 1; dy <= maxDy; dy++) {
      final ny = y + dir * dy;
      if (ny < 0 || ny >= h) break;
      if (isSkin(ny * w + x)) return true;
    }
    return false;
  }

  bool acceptEyeX(int x) => switch (direction) {
    CharacterDirection8.right => x >= hx,
    CharacterDirection8.left => x <= hx,
    CharacterDirection8.frontRight => x >= hx - 0.15 * r && x <= hx + 0.80 * r,
    CharacterDirection8.frontLeft => x <= hx + 0.15 * r && x >= hx - 0.80 * r,
    CharacterDirection8.front => true,
    CharacterDirection8.back ||
    CharacterDirection8.backLeft ||
    CharacterDirection8.backRight => false,
  };

  if (!direction.isRearFacing) {
    final inset = w <= 64 ? 1 : 2;
    for (var y = eyeScanStart; y <= eyeScanEnd; y++) {
      final row = y * w;
      var minSkinX = w;
      var maxSkinX = -1;
      for (var x = 0; x < w; x++) {
        if (isSkin(row + x)) {
          if (x < minSkinX) minSkinX = x;
          if (x > maxSkinX) maxSkinX = x;
        }
      }
      if (maxSkinX - minSkinX < 4) continue;
      for (var x = minSkinX + inset; x <= maxSkinX - inset; x++) {
        if (!acceptEyeX(x)) continue;
        if (!isEyeCandidate(row + x)) continue;
        if (!hasSkinVertical(x, y, -1) || !hasSkinVertical(x, y, 1)) continue;
        detectedPixels.add((x: x, y: y));
      }
    }
  }

  var filteredPixels = detectedPixels;
  if (direction == CharacterDirection8.front &&
      w > 64 &&
      detectedPixels.length > 2) {
    // Group candidates by row and select the densest 4-row band (tie-breaking
    // downward because pupils sit below eyebrows).
    final byY = <int, List<int>>{};
    for (final pt in detectedPixels) {
      (byY[pt.y] ??= []).add(pt.x);
    }
    const bandHeight = 4;
    var bestStartY = detectedPixels.first.y;
    var bestCount = -1;
    for (var y = eyeScanStart; y <= eyeScanEnd; y++) {
      var count = 0;
      for (var yy = y; yy < y + bandHeight; yy++) {
        count += byY[yy]?.length ?? 0;
      }
      if (count >= bestCount && count > 0) {
        bestCount = count;
        bestStartY = y;
      }
    }
    filteredPixels = [
      for (final pt in detectedPixels)
        if (pt.y >= bestStartY && pt.y < bestStartY + bandHeight) pt,
    ];
  }

  var eyeSumX = 0;
  var eyeSumY = 0;
  var eyeCount = 0;
  var leftSumX = 0;
  var leftCount = 0;
  var rightSumX = 0;
  var rightCount = 0;
  var leftOuter = w.toDouble();
  var rightOuter = -1.0;

  for (final p in filteredPixels) {
    eyeSumX += p.x;
    eyeSumY += p.y;
    eyeCount++;
    final isLeftSide = direction == CharacterDirection8.left
        ? p.x <= hx
        : (direction == CharacterDirection8.right ? false : p.x < hx);
    if (isLeftSide) {
      leftSumX += p.x;
      leftCount++;
      if (p.x < leftOuter) leftOuter = p.x.toDouble();
    } else {
      rightSumX += p.x;
      rightCount++;
      if (p.x > rightOuter) rightOuter = p.x.toDouble();
    }
  }

  final hasDetectedEyes = eyeCount > 0;
  final eyeY = hasDetectedEyes ? eyeSumY / eyeCount : hy + 0.42 * r;
  final fallbackEyeCenterX = switch (direction) {
    CharacterDirection8.right => hx + 0.65 * r,
    CharacterDirection8.left => hx - 0.65 * r,
    CharacterDirection8.frontRight => hx + 0.40 * r,
    CharacterDirection8.frontLeft => hx - 0.40 * r,
    _ => hx,
  };
  final double leftEyeX;
  final double rightEyeX;
  final double eyeCenterX;
  if (direction == CharacterDirection8.front) {
    if (leftCount > 0 && rightCount > 0) {
      leftEyeX = leftSumX / leftCount;
      rightEyeX = rightSumX / rightCount;
      eyeCenterX = (leftEyeX + rightEyeX) * 0.5;
    } else if (leftCount > 0) {
      leftEyeX = leftSumX / leftCount;
      rightEyeX = 2 * hx - leftEyeX;
      eyeCenterX = hx;
    } else if (rightCount > 0) {
      rightEyeX = rightSumX / rightCount;
      leftEyeX = 2 * hx - rightEyeX;
      eyeCenterX = hx;
    } else {
      leftEyeX = hx - 0.32 * r;
      rightEyeX = hx + 0.32 * r;
      eyeCenterX = fallbackEyeCenterX;
    }
  } else {
    eyeCenterX = hasDetectedEyes ? eyeSumX / eyeCount : fallbackEyeCenterX;
    leftEyeX = leftCount > 0 ? leftSumX / leftCount : hx - 0.32 * r;
    rightEyeX = rightCount > 0 ? rightSumX / rightCount : hx + 0.32 * r;
  }
  final leftEyeOuterX = leftCount > 0
      ? leftOuter
      : leftEyeX - math.max(1.0, 0.12 * r);
  final rightEyeOuterX = rightCount > 0
      ? rightOuter
      : rightEyeX + math.max(1.0, 0.12 * r);

  var torsoTop = h;
  var torsoBot = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      if (isTorsoPrimary(row + x)) {
        if (y < torsoTop) torsoTop = y;
        if (y > torsoBot) torsoBot = y;
        break;
      }
    }
  }
  final resolvedTorsoTop = torsoBot >= 0
      ? torsoTop
      : (hy + r).round().clamp(0, h - 1);
  final resolvedTorsoBot = torsoBot >= 0
      ? torsoBot
      : (resolvedTorsoTop + (2.0 * r).round()).clamp(0, h - 1);

  final metrics = HeadFaceMetrics(
    headTopY: headTopY,
    eyeY: eyeY,
    eyeCenterX: eyeCenterX,
    leftEyeX: leftEyeX,
    rightEyeX: rightEyeX,
    leftEyeOuterX: leftEyeOuterX,
    rightEyeOuterX: rightEyeOuterX,
    hasDetectedEyes: hasDetectedEyes,
    torsoTopY: resolvedTorsoTop,
    torsoBotY: resolvedTorsoBot,
  );
  dirCache[direction.index] = metrics;
  return metrics;
}

/// Converts opaque bright lens entries (`idx >= 22`, `r,g,b >= 70`) into cool translucent glass.
Uint32List translucentGlassPalette(Uint32List basePalette) {
  final out = Uint32List.fromList(basePalette);
  for (var i = 22; i < out.length; i++) {
    final col = out[i];
    final a = (col >>> 24) & 0xFF;
    if (a == 0) continue;
    final r = col & 0xFF;
    final g = (col >>> 8) & 0xFF;
    final b = (col >>> 16) & 0xFF;
    if (r >= 70 && g >= 70 && b >= 70) {
      final nr = (r * 0.85).round().clamp(0, 255);
      final ng = (g * 0.92).round().clamp(0, 255);
      final nb = math.min(255, (b * 1.08 + 16).round());
      out[i] = (72 << 24) | (nb << 16) | (ng << 8) | nr;
    }
  }
  return out;
}

/// Replaces 1 px bright white shoe sole halo pixels below saturated sneakers with dark outline.
void cleanShoeWhiteHalo(
  Uint32List dst,
  Uint8List indices,
  Uint32List basePalette,
  Uint32List bodyPalette,
  int w,
  int h, {
  CreatorSpriteCell? bodyCell,
}) {
  if (bodyCell != null && bodyCell.isSmooth) return;
  if (bodyPalette.length <= 1) return;
  final startY = (h * 0.78).floor().clamp(0, h);
  final outlineColor = bodyPalette[1];
  for (var y = startY; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final idx = indices[row + x];
      if (idx < 22 || idx >= basePalette.length) continue;
      final col = basePalette[idx];
      final r = col & 0xFF;
      final g = (col >>> 8) & 0xFF;
      final b = (col >>> 16) & 0xFF;
      if (r < 210 || g < 210 || b < 210) continue;

      final belowEdge =
          y + 1 >= h ||
          indices[(y + 1) * w + x] == 0 ||
          indices[(y + 1) * w + x] == 1;
      final leftEdge =
          x - 1 < 0 || indices[row + x - 1] == 0 || indices[row + x - 1] == 1;
      final rightEdge =
          x + 1 >= w || indices[row + x + 1] == 0 || indices[row + x + 1] == 1;
      if (!belowEdge && !leftEdge && !rightEdge) continue;

      var aboveSaturated = false;
      for (var dy = 1; dy <= 5 && !aboveSaturated; dy++) {
        if (y - dy < 0) break;
        for (var dx = -1; dx <= 1; dx++) {
          final ax = x + dx;
          if (ax < 0 || ax >= w) continue;
          final aboveIdx = indices[(y - dy) * w + ax];
          if (aboveIdx == 0 || aboveIdx >= basePalette.length) continue;
          final ac = basePalette[aboveIdx];
          final ar = ac & 0xFF;
          final ag = (ac >>> 8) & 0xFF;
          final ab = (ac >>> 16) & 0xFF;
          final maxCh = math.max(ar, math.max(ag, ab));
          final minCh = math.min(ar, math.min(ag, ab));
          if (maxCh - minCh > 45) {
            aboveSaturated = true;
            break;
          }
        }
      }
      if (aboveSaturated) {
        dst[row + x] = outlineColor;
      }
    }
  }
}

/// Applies male/female facial and unisex-garment styling after body blitting.
void applySexAppearance({
  required Uint32List dst,
  required Uint8List headIndices,
  required Uint8List torsoIndices,
  required int w,
  required int h,
  required CharacterSex sex,
  required String bodyId,
  required bool isRear,
  required bool isFrontOrThreeQuarter,
  required bool isProfileLeft,
  required bool isProfileRight,
  required HeadFaceMetrics face,
  required Uint32List skinRamp,
  required Uint32List hairRamp,
  required Uint32List bodyPalette,
  required double headX,
  required double headRadiusPx,
  CreatorSpriteCell? headCell,
  CreatorSpriteCell? torsoCell,
}) {
  final isLarge = w >= 100;
  final r = math.max(1.0, headRadiusPx);
  final headSmoothPx = headCell != null && headCell.isSmooth
      ? headCell.smoothColorPixels
      : null;
  final headSmoothMask = headCell != null && headCell.isSmooth
      ? headCell.smoothMaskRgba
      : null;
  final torsoSmoothPx = torsoCell != null && torsoCell.isSmooth
      ? torsoCell.smoothColorPixels
      : null;
  final torsoSmoothMask = torsoCell != null && torsoCell.isSmooth
      ? torsoCell.smoothMaskRgba
      : null;

  void blendOnNonZero(int px, int py, int color) {
    if (px < 0 || px >= w || py < 0 || py >= h) return;
    final i = py * w + px;
    if (headSmoothPx != null) {
      if (((headSmoothPx[i] >>> 24) & 0xFF) < 16) return;
    } else if (headIndices[i] == 0) {
      return;
    }
    blendPixelOver(dst, i, color);
  }

  void blendOnSkin(int px, int py, int color) {
    if (px < 0 || px >= w || py < 0 || py >= h) return;
    final i = py * w + px;
    if (headSmoothPx != null && headSmoothMask != null) {
      if (headSmoothMask[i * 4] != 1 ||
          ((headSmoothPx[i] >>> 24) & 0xFF) <= 128) {
        return;
      }
    } else {
      final idx = headIndices[i];
      if (idx < 2 || idx > 5) return;
    }
    blendPixelOver(dst, i, color);
  }

  bool isTorsoPrimary(int i) {
    if (torsoSmoothPx != null && torsoSmoothMask != null) {
      return torsoSmoothMask[i * 4] == 3 &&
          ((torsoSmoothPx[i] >>> 24) & 0xFF) > 128;
    }
    final idx = torsoIndices[i];
    return idx >= 10 && idx <= 13;
  }

  if (sex == CharacterSex.male) {
    if (!isRear) {
      final browY = (face.eyeY - 0.20 * r).round();
      final halfW = isLarge ? (0.14 * r).round().clamp(1, 3) : 1;
      final browColor = hairRamp[0];
      if (!isProfileRight) {
        final lx = face.leftEyeX.round();
        for (var dx = -halfW; dx <= halfW; dx++) {
          blendOnSkin(lx + dx, browY, browColor);
        }
      }
      if (!isProfileLeft) {
        final rx = face.rightEyeX.round();
        for (var dx = -halfW; dx <= halfW; dx++) {
          blendOnSkin(rx + dx, browY, browColor);
        }
      }
    }
    return;
  }

  if (!isRear) {
    final ey = face.eyeY.round();
    if (!isProfileRight) {
      final ox = face.leftEyeOuterX.round();
      if (isLarge) {
        blendOnNonZero(ox - 1, ey - 1, _eyelashColor);
        blendOnNonZero(ox - 2, ey - 2, _eyelashColor);
        blendOnNonZero(ox - 1, ey, _eyelashColor);
        if (face.hasDetectedEyes) {
          blendOnNonZero(face.leftEyeX.round(), ey - 1, _catchlightColor);
        }
      } else {
        blendOnNonZero(ox - 1, ey - 1, _eyelashColor);
        blendOnNonZero(ox - 2, ey - 1, _eyelashColor);
        blendOnNonZero(ox - 1, ey, _eyelashColor);
      }
    }
    if (!isProfileLeft) {
      final ox = face.rightEyeOuterX.round();
      if (isLarge) {
        blendOnNonZero(ox + 1, ey - 1, _eyelashColor);
        blendOnNonZero(ox + 2, ey - 2, _eyelashColor);
        blendOnNonZero(ox + 1, ey, _eyelashColor);
        if (face.hasDetectedEyes) {
          blendOnNonZero(face.rightEyeX.round(), ey - 1, _catchlightColor);
        }
      } else {
        blendOnNonZero(ox + 1, ey - 1, _eyelashColor);
        blendOnNonZero(ox + 2, ey - 1, _eyelashColor);
        blendOnNonZero(ox + 1, ey, _eyelashColor);
      }
    }

    final blushDy = (isLarge ? 0.24 * r : 0.22 * r);
    final blushDx = (isLarge ? 0.16 * r : 0.12 * r);
    final blushR = isLarge ? math.max(1.5, 0.14 * r) : 1.25;
    final blushRadCeil = blushR.ceil();
    void drawBlush(double cx, double cy) {
      for (var dy = -blushRadCeil; dy <= blushRadCeil; dy++) {
        for (var dx = -blushRadCeil; dx <= blushRadCeil; dx++) {
          if (dx * dx + dy * dy <= blushR * blushR + 0.25) {
            blendOnSkin((cx + dx).round(), (cy + dy).round(), _cheekBlushColor);
          }
        }
      }
    }

    if (!isProfileRight) {
      drawBlush(face.leftEyeX - blushDx, face.eyeY + blushDy);
    }
    if (!isProfileLeft) {
      drawBlush(face.rightEyeX + blushDx, face.eyeY + blushDy);
    }

    if (isFrontOrThreeQuarter) {
      final mouthX = ((face.leftEyeX + face.rightEyeX) * 0.5).round();
      final mouthY = math.max(
        ey + (isLarge ? 2 : 1),
        (face.eyeY + 0.36 * r).round(),
      );
      final mouthHalfW = isLarge ? (0.14 * r).round().clamp(1, 3) : 1;
      for (var dx = -mouthHalfW; dx <= mouthHalfW; dx++) {
        blendOnSkin(mouthX + dx, mouthY, _lipTintColor);
      }
    }
  }

  if (!_unisexTopBodyIds.contains(bodyId)) return;
  if (isFrontOrThreeQuarter) {
    final cx = headX.round();
    const scoopRows = 3;
    const maxHalfW = 3;
    for (var dy = 0; dy < scoopRows; dy++) {
      final y = face.torsoTopY + dy;
      if (y < 0 || y >= h) continue;
      final row = y * w;
      final hw = maxHalfW - dy;
      final color = dy == scoopRows - 1 ? skinRamp[1] : skinRamp[2];
      for (var dx = -hw; dx <= hw; dx++) {
        final x = cx + dx;
        if (x < 0 || x >= w) continue;
        if (isTorsoPrimary(row + x)) {
          dst[row + x] = color;
        }
      }
    }
  }

  final torsoH = face.torsoBotY - face.torsoTopY;
  final isSmoothTorso = torsoSmoothPx != null && torsoSmoothMask != null;
  if (torsoH < (isLarge ? 10 : 4) ||
      (!isSmoothTorso && bodyPalette.length <= 1)) {
    return;
  }
  final waistY0 = face.torsoTopY + (torsoH * 0.28).round();
  final waistY1 = face.torsoTopY + (torsoH * 0.72).round();
  final minSpanW = isLarge ? 12 : 5;
  final outlineColor = isSmoothTorso ? 0 : bodyPalette[1];
  final centerX = headX.round().clamp(0, w - 1);

  for (var y = waistY0; y <= waistY1; y++) {
    if (y < 0 || y >= h) continue;
    final row = y * w;
    var anchorX = -1;
    if (isTorsoPrimary(row + centerX)) {
      anchorX = centerX;
    } else {
      for (var d = 1; d <= (isLarge ? 8 : 3); d++) {
        if (centerX - d >= 0 && isTorsoPrimary(row + centerX - d)) {
          anchorX = centerX - d;
          break;
        }
        if (centerX + d < w && isTorsoPrimary(row + centerX + d)) {
          anchorX = centerX + d;
          break;
        }
      }
    }
    if (anchorX < 0) continue;

    var spanL = anchorX;
    while (spanL > 0 && isTorsoPrimary(row + spanL - 1)) {
      spanL--;
    }
    var spanR = anchorX;
    while (spanR < w - 1 && isTorsoPrimary(row + spanR + 1)) {
      spanR++;
    }
    if (spanR - spanL + 1 < minSpanW) continue;

    if (isSmoothTorso) {
      if (spanL >= 2 &&
          (torsoSmoothPx[row + spanL - 2] >>> 24) <= 16 &&
          ((torsoSmoothPx[row + spanL - 1] >>> 24) <= 128 ||
              torsoSmoothMask[(row + spanL - 1) * 4] == 3)) {
        dst[row + spanL - 1] = 0;
        dst[row + spanL] = 0;
        if (isLarge) dst[row + spanL + 1] = 0;
      }
      if (spanR <= w - 3 &&
          (torsoSmoothPx[row + spanR + 2] >>> 24) <= 16 &&
          ((torsoSmoothPx[row + spanR + 1] >>> 24) <= 128 ||
              torsoSmoothMask[(row + spanR + 1) * 4] == 3)) {
        dst[row + spanR + 1] = 0;
        dst[row + spanR] = 0;
        if (isLarge) dst[row + spanR - 1] = 0;
      }
    } else {
      if (spanL >= 2 &&
          torsoIndices[row + spanL - 1] == 1 &&
          torsoIndices[row + spanL - 2] == 0) {
        dst[row + spanL - 1] = 0;
        if (isLarge) {
          dst[row + spanL] = 0;
          dst[row + spanL + 1] = outlineColor;
        } else {
          dst[row + spanL] = outlineColor;
        }
      }
      if (spanR <= w - 3 &&
          torsoIndices[row + spanR + 1] == 1 &&
          torsoIndices[row + spanR + 2] == 0) {
        dst[row + spanR + 1] = 0;
        if (isLarge) {
          dst[row + spanR] = 0;
          dst[row + spanR - 1] = outlineColor;
        } else {
          dst[row + spanR] = outlineColor;
        }
      }
    }
  }
}

/// Porter-Duff alpha-over blend into `0xAABBGGRR` pixel buffer [dst].
void blendPixelOver(Uint32List dst, int dstIndex, int srcColor) {
  final sa = (srcColor >>> 24) & 0xFF;
  if (sa == 0) return;
  if (sa == 255) {
    dst[dstIndex] = srcColor;
    return;
  }
  final dstColor = dst[dstIndex];
  final da = (dstColor >>> 24) & 0xFF;
  if (da == 0) {
    dst[dstIndex] = srcColor;
    return;
  }

  final sr = srcColor & 0xFF;
  final sg = (srcColor >>> 8) & 0xFF;
  final sb = (srcColor >>> 16) & 0xFF;
  final dr = dstColor & 0xFF;
  final dg = (dstColor >>> 8) & 0xFF;
  final db = (dstColor >>> 16) & 0xFF;

  final invA = 255 - sa;
  final dstWeight = (da * invA + 127) ~/ 255;
  final outA = (sa + dstWeight).clamp(0, 255);
  if (outA == 0) {
    dst[dstIndex] = 0;
    return;
  }

  final outR = ((sr * sa + dr * dstWeight) ~/ outA).clamp(0, 255);
  final outG = ((sg * sa + dg * dstWeight) ~/ outA).clamp(0, 255);
  final outB = ((sb * sa + db * dstWeight) ~/ outA).clamp(0, 255);
  dst[dstIndex] = (outA << 24) | (outB << 16) | (outG << 8) | outR;
}
