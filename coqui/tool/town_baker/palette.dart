import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'png_codec.dart';
import 'skeleton.dart';

enum AssetCategory {
  body('body'),
  hair('hair'),
  accessory('accessory'),
  vehicle('vehicle'),
  animal('animal'),
  prop('prop'),
  exterior('exterior');

  const AssetCategory(this.id);
  final String id;
}

enum BoneRegion {
  none,
  head,
  hand,
  torso,
  upperArm,
  lowerArm,
  hips,
  upperLeg,
  lowerLeg,
  foot,
}

enum PaletteBand {
  transparent,
  outline,
  skin,
  hair,
  primary,
  accent,
  glassesLens,
  helmetVisor,
  fixed,
}

class PaletteIndices {
  static const int transparent = 0;
  static const int outline = 1;
  static const int skinStart = 2;
  static const int hairStart = 6;
  static const int primaryStart = 10;
  static const int accentStart = 14;
  static const int glassesLensBase = 18;
  static const int glassesLensGlint = 19;
  static const int helmetVisorBase = 20;
  static const int helmetVisorGlint = 21;
  static const int fixedStart = 22;
  static const int fixedEnd = 255;
}

class PalettePreset {
  const PalettePreset({
    required this.name,
    required this.skinRamp,
    required this.hairRamp,
    required this.primaryRamp,
    required this.accentRamp,
  });

  final String name;
  final List<int> skinRamp;
  final List<int> hairRamp;
  final List<int> primaryRamp;
  final List<int> accentRamp;
}

List<int> rampFromBaseRgb(int r, int g, int b) {
  int scale(double f, [int bias = 0]) => (r * f + bias).round().clamp(0, 255);
  int scaleG(double f, [int bias = 0]) => (g * f + bias).round().clamp(0, 255);
  int scaleB(double f, [int bias = 0]) => (b * f + bias).round().clamp(0, 255);

  return [
    rgba(scale(0.56), scaleG(0.52), scaleB(0.58)),
    rgba(scale(0.76), scaleG(0.73), scaleB(0.77)),
    rgba(r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255)),
    rgba(scale(1.08, 12), scaleG(1.08, 12), scaleB(1.06, 10)),
  ];
}

class TownPalettes {
  static final int outlineColor = rgba(28, 24, 38, 255);
  static final int glassesLensBaseColor = rgba(175, 220, 245, 110);
  static final int glassesLensGlintColor = rgba(235, 248, 255, 185);
  static final int helmetVisorBaseColor = rgba(45, 60, 85, 145);
  static final int helmetVisorGlintColor = rgba(135, 165, 205, 210);

  static final Map<String, List<int>> skinRamps = {
    'skin_light': rampFromBaseRgb(242, 205, 180),
    'skin_warm': rampFromBaseRgb(224, 174, 134),
    'skin_tan': rampFromBaseRgb(196, 140, 98),
    'skin_brown': rampFromBaseRgb(148, 94, 60),
    'skin_deep': rampFromBaseRgb(96, 58, 40),
  };

  static final Map<String, List<int>> hairRamps = {
    'hair_espresso': rampFromBaseRgb(56, 38, 30),
    'hair_black': rampFromBaseRgb(34, 32, 42),
    'hair_chestnut': rampFromBaseRgb(118, 66, 40),
    'hair_auburn': rampFromBaseRgb(164, 72, 44),
    'hair_blonde': rampFromBaseRgb(218, 178, 96),
  };

  static final Map<String, List<int>> primaryRamps = {
    'shirt_teal': rampFromBaseRgb(44, 152, 156),
    'shirt_coral': rampFromBaseRgb(222, 92, 78),
    'shirt_gold': rampFromBaseRgb(226, 176, 52),
    'shirt_indigo': rampFromBaseRgb(74, 92, 178),
    'shirt_sage': rampFromBaseRgb(96, 156, 104),
  };

  static final Map<String, List<int>> accentRamps = {
    'accent_navy': rampFromBaseRgb(44, 60, 96),
    'accent_charcoal': rampFromBaseRgb(64, 68, 82),
    'accent_khaki': rampFromBaseRgb(176, 152, 110),
    'accent_plum': rampFromBaseRgb(116, 60, 102),
    'accent_olive': rampFromBaseRgb(92, 108, 68),
  };

  static final List<PalettePreset> curatedPresets = [
    PalettePreset(
      name: 'default_caribbean',
      skinRamp: skinRamps['skin_tan']!,
      hairRamp: hairRamps['hair_espresso']!,
      primaryRamp: primaryRamps['shirt_teal']!,
      accentRamp: accentRamps['accent_navy']!,
    ),
    PalettePreset(
      name: 'coral_breeze',
      skinRamp: skinRamps['skin_warm']!,
      hairRamp: hairRamps['hair_black']!,
      primaryRamp: primaryRamps['shirt_coral']!,
      accentRamp: accentRamps['accent_khaki']!,
    ),
    PalettePreset(
      name: 'sun_gold',
      skinRamp: skinRamps['skin_brown']!,
      hairRamp: hairRamps['hair_chestnut']!,
      primaryRamp: primaryRamps['shirt_gold']!,
      accentRamp: accentRamps['accent_charcoal']!,
    ),
    PalettePreset(
      name: 'plaza_indigo',
      skinRamp: skinRamps['skin_deep']!,
      hairRamp: hairRamps['hair_auburn']!,
      primaryRamp: primaryRamps['shirt_indigo']!,
      accentRamp: accentRamps['accent_olive']!,
    ),
    PalettePreset(
      name: 'palm_sage',
      skinRamp: skinRamps['skin_light']!,
      hairRamp: hairRamps['hair_blonde']!,
      primaryRamp: primaryRamps['shirt_sage']!,
      accentRamp: accentRamps['accent_plum']!,
    ),
  ];

  static List<int> buildBasePalette({
    List<int>? skinRamp,
    List<int>? hairRamp,
    List<int>? primaryRamp,
    List<int>? accentRamp,
  }) {
    final pal = List<int>.filled(256, rgba(0, 0, 0, 255));
    pal[PaletteIndices.transparent] = rgba(0, 0, 0, 0);
    pal[PaletteIndices.outline] = outlineColor;
    final s = skinRamp ?? skinRamps['skin_tan']!;
    final h = hairRamp ?? hairRamps['hair_espresso']!;
    final p = primaryRamp ?? primaryRamps['shirt_teal']!;
    final a = accentRamp ?? accentRamps['accent_navy']!;
    for (var i = 0; i < 4; i++) {
      pal[PaletteIndices.skinStart + i] = s[i];
      pal[PaletteIndices.hairStart + i] = h[i];
      pal[PaletteIndices.primaryStart + i] = p[i];
      pal[PaletteIndices.accentStart + i] = a[i];
    }
    pal[PaletteIndices.glassesLensBase] = glassesLensBaseColor;
    pal[PaletteIndices.glassesLensGlint] = glassesLensGlintColor;
    pal[PaletteIndices.helmetVisorBase] = helmetVisorBaseColor;
    pal[PaletteIndices.helmetVisorGlint] = helmetVisorGlintColor;
    return pal;
  }
}

List<int> applyPaletteSwap(
  List<int> paletteRgba, {
  List<int>? skinRamp,
  List<int>? hairRamp,
  List<int>? primaryRamp,
  List<int>? accentRamp,
}) {
  final out = List<int>.from(paletteRgba);
  while (out.length < 256) {
    out.add(rgba(0, 0, 0, 255));
  }
  if (skinRamp != null && skinRamp.length >= 4) {
    for (var i = 0; i < 4; i++) {
      out[PaletteIndices.skinStart + i] = skinRamp[i];
    }
  }
  if (hairRamp != null && hairRamp.length >= 4) {
    for (var i = 0; i < 4; i++) {
      out[PaletteIndices.hairStart + i] = hairRamp[i];
    }
  }
  if (primaryRamp != null && primaryRamp.length >= 4) {
    for (var i = 0; i < 4; i++) {
      out[PaletteIndices.primaryStart + i] = primaryRamp[i];
    }
  }
  if (accentRamp != null && accentRamp.length >= 4) {
    for (var i = 0; i < 4; i++) {
      out[PaletteIndices.accentStart + i] = accentRamp[i];
    }
  }
  return out;
}

Uint8List materializeIndexedRgba(Uint8List indices, List<int> paletteRgba) {
  final out = Uint8List(indices.length * 4);
  for (var i = 0; i < indices.length; i++) {
    final idx = indices[i];
    final c = idx < paletteRgba.length ? paletteRgba[idx] : 0;
    final o = i * 4;
    out[o] = rgbaR(c);
    out[o + 1] = rgbaG(c);
    out[o + 2] = rgbaB(c);
    out[o + 3] = rgbaA(c);
  }
  return out;
}

BoneRegion boneRegionFromName(String lowerBoneName) {
  if (lowerBoneName.isEmpty) return BoneRegion.none;
  if (lowerBoneName == 'head' ||
      lowerBoneName == 'head_end' ||
      lowerBoneName == 'headfront' ||
      lowerBoneName == 'neck') {
    return BoneRegion.head;
  }
  if (lowerBoneName == 'lefthand' || lowerBoneName == 'righthand') {
    return BoneRegion.hand;
  }
  if (lowerBoneName == 'leftfoot' ||
      lowerBoneName == 'rightfoot' ||
      lowerBoneName == 'lefttoebase' ||
      lowerBoneName == 'righttoebase') {
    return BoneRegion.foot;
  }
  if (lowerBoneName.contains('forearm')) {
    return BoneRegion.lowerArm;
  }
  if (lowerBoneName.contains('shoulder') || lowerBoneName.contains('arm')) {
    return BoneRegion.upperArm;
  }
  if (lowerBoneName.contains('spine') || lowerBoneName.contains('chest')) {
    return BoneRegion.torso;
  }
  if (lowerBoneName == 'hips') {
    return BoneRegion.hips;
  }
  if (lowerBoneName == 'leftupleg' || lowerBoneName == 'rightupleg') {
    return BoneRegion.upperLeg;
  }
  if (lowerBoneName == 'leftleg' || lowerBoneName == 'rightleg') {
    return BoneRegion.lowerLeg;
  }
  return BoneRegion.none;
}

class BodyColorProfile {
  const BodyColorProfile({
    required this.skinRgb,
    required this.primaryRgb,
    required this.accentRgb,
    required this.skinRamp,
    required this.primaryRamp,
    required this.accentRamp,
  });

  final List<int> skinRgb;
  final List<int> primaryRgb;
  final List<int> accentRgb;
  final List<int> skinRamp;
  final List<int> primaryRamp;
  final List<int> accentRamp;
}

// Preserve fractional alpha through the glTF cutoff and RGB through lighting.
// Only the color classifier and palette calibration need rounded bytes.
typedef MaterialSample = (double, double, double, double);

extension MaterialSampleBytes on MaterialSample {
  (int, int, int, int) get bytes => (
    $1.round().clamp(0, 255),
    $2.round().clamp(0, 255),
    $3.round().clamp(0, 255),
    $4.round().clamp(0, 255),
  );
}

/// Sample repeated GLB UVs with bilinear filtering around texel centers.
MaterialSample sampleSmoothMaterial(GlbMaterial material, double u, double v) {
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

(int, int, int, int) sampleMaterialColor(
  GlbMaterial mat,
  double u,
  double v, {
  bool smooth = false,
}) {
  if (smooth) return sampleSmoothMaterial(mat, u, v).bytes;
  final tex = mat.baseColorTexture;
  final f = mat.baseColorFactor;
  if (tex == null) {
    return (
      (f.x * 255).round().clamp(0, 255),
      (f.y * 255).round().clamp(0, 255),
      (f.z * 255).round().clamp(0, 255),
      (f.w * 255).round().clamp(0, 255),
    );
  }
  final uw = u - u.floorToDouble();
  final vw = v - v.floorToDouble();
  final tx = (uw * (tex.width - 1)).round().clamp(0, tex.width - 1);
  final ty = (vw * (tex.height - 1)).round().clamp(0, tex.height - 1);
  final idx = (ty * tex.width + tx) * 4;
  return (
    (tex.rgba[idx] * f.x).round().clamp(0, 255),
    (tex.rgba[idx + 1] * f.y).round().clamp(0, 255),
    (tex.rgba[idx + 2] * f.z).round().clamp(0, 255),
    (tex.rgba[idx + 3] * f.w).round().clamp(0, 255),
  );
}

bool materialKeepsAlpha(GlbMaterial mat, int alpha) => switch (mat.alphaMode) {
  'MASK' => alpha >= (mat.alphaCutoff * 255).round(),
  'BLEND' => alpha >= 8,
  _ => alpha >= 128,
};

double _luma(int r, int g, int b) => 0.299 * r + 0.587 * g + 0.114 * b;

int _colorDistSq(int r0, int g0, int b0, List<int> rgb) {
  final dr = r0 - rgb[0];
  final dg = g0 - rgb[1];
  final db = b0 - rgb[2];
  return dr * dr + dg * dg + db * db;
}

List<int> _dominantBucketRgb(List<List<int>> samples, List<int> fallback) {
  if (samples.isEmpty) return fallback;
  final counts = <int, int>{};
  final sumR = <int, int>{};
  final sumG = <int, int>{};
  final sumB = <int, int>{};

  for (final s in samples) {
    final kr = s[0] >> 4;
    final kg = s[1] >> 4;
    final kb = s[2] >> 4;
    final key = (kr << 8) | (kg << 4) | kb;
    counts[key] = (counts[key] ?? 0) + 1;
    sumR[key] = (sumR[key] ?? 0) + s[0];
    sumG[key] = (sumG[key] ?? 0) + s[1];
    sumB[key] = (sumB[key] ?? 0) + s[2];
  }

  var bestKey = -1;
  var bestCount = -1;
  final keys = counts.keys.toList()..sort();
  for (final k in keys) {
    final c = counts[k]!;
    if (c > bestCount) {
      bestCount = c;
      bestKey = k;
    }
  }
  if (bestKey < 0 || bestCount <= 0) return fallback;
  return [
    sumR[bestKey]! ~/ bestCount,
    sumG[bestKey]! ~/ bestCount,
    sumB[bestKey]! ~/ bestCount,
  ];
}

BodyColorProfile calibrateBodyColors(
  GlbModel model,
  EvaluatedPose restPose, {
  bool smooth = false,
}) {
  final handSamples = <List<int>>[];
  final headBrightSamples = <List<int>>[];
  final torsoSamples = <List<int>>[];
  final upperArmSamples = <List<int>>[];
  final hipSamples = <List<int>>[];
  final legSamples = <List<int>>[];

  for (final sp in restPose.primitives) {
    final mat = model.materials[sp.materialIndex];
    final uvs = sp.texCoords;
    final vCount = sp.positions.length ~/ 3;
    for (var v = 0; v < vCount; v++) {
      final region = boneRegionFromName(sp.dominantBoneNames[v]);
      final u = uvs != null ? uvs[v * 2] : 0.0;
      final vt = uvs != null ? uvs[v * 2 + 1] : 0.0;
      final (r, g, b, a) = sampleMaterialColor(mat, u, vt, smooth: smooth);
      if (a < 128 && !(smooth && mat.alphaMode == 'OPAQUE')) continue;
      final c = [r, g, b];
      final luma = _luma(c[0], c[1], c[2]);
      if (region == BoneRegion.hand && luma >= 58) {
        handSamples.add(c);
      } else if (region == BoneRegion.head && luma >= 72) {
        headBrightSamples.add(c);
      } else if (region == BoneRegion.torso) {
        torsoSamples.add(c);
      } else if (region == BoneRegion.upperArm) {
        upperArmSamples.add(c);
      } else if (region == BoneRegion.hips) {
        hipSamples.add(c);
      } else if (region == BoneRegion.upperLeg ||
          region == BoneRegion.lowerLeg) {
        legSamples.add(c);
      }
    }
  }

  final skinRgb = _dominantBucketRgb(
    handSamples.isNotEmpty ? handSamples : headBrightSamples,
    const [196, 140, 98],
  );

  final nonSkinTorso = torsoSamples
      .where((c) => _colorDistSq(c[0], c[1], c[2], skinRgb) > 24 * 24)
      .toList();
  final nonSkinUpperArm = upperArmSamples
      .where((c) => _colorDistSq(c[0], c[1], c[2], skinRgb) > 24 * 24)
      .toList();
  final primarySamples = nonSkinTorso.isNotEmpty
      ? nonSkinTorso
      : (torsoSamples.isNotEmpty ? torsoSamples : nonSkinUpperArm);
  final primaryRgb = _dominantBucketRgb(primarySamples, const [44, 152, 156]);

  final legAndHipSamples = <List<int>>[...legSamples, ...hipSamples];
  bool isDistinctFromSkinAndPrimary(List<int> c) =>
      _colorDistSq(c[0], c[1], c[2], skinRgb) > 34 * 34 &&
      _colorDistSq(c[0], c[1], c[2], primaryRgb) > 26 * 26;

  final filteredLegs = legSamples.where(isDistinctFromSkinAndPrimary).toList();
  final filteredLegAndHip = legAndHipSamples
      .where(isDistinctFromSkinAndPrimary)
      .toList();
  final nonSkinLegAndHip = legAndHipSamples
      .where((c) => _colorDistSq(c[0], c[1], c[2], skinRgb) > 34 * 34)
      .toList();
  final accentSamples = filteredLegs.isNotEmpty
      ? filteredLegs
      : (filteredLegAndHip.isNotEmpty
            ? filteredLegAndHip
            : (nonSkinLegAndHip.isNotEmpty
                  ? nonSkinLegAndHip
                  : legAndHipSamples));
  final accentRgb = _dominantBucketRgb(accentSamples, const [44, 60, 96]);

  return BodyColorProfile(
    skinRgb: skinRgb,
    primaryRgb: primaryRgb,
    accentRgb: accentRgb,
    skinRamp: rampFromBaseRgb(skinRgb[0], skinRgb[1], skinRgb[2]),
    primaryRamp: rampFromBaseRgb(primaryRgb[0], primaryRgb[1], primaryRgb[2]),
    accentRamp: rampFromBaseRgb(accentRgb[0], accentRgb[1], accentRgb[2]),
  );
}

class PixelClassifier {
  PixelClassifier({
    required this.category,
    required this.assetId,
    this.bodyProfile,
    this.smoothPrimaryRgb,
    this.maxModelZ = 0.2,
  });

  final AssetCategory category;
  final String assetId;
  final BodyColorProfile? bodyProfile;
  final List<int>? smoothPrimaryRgb;
  final double maxModelZ;

  PaletteBand classifyBand({
    required int r,
    required int g,
    required int b,
    required int a,
    required GlbMaterial material,
    required BoneRegion boneRegion,
    required double modelZ,
  }) {
    final luma = _luma(r, g, b);
    final lowerName = assetId.toLowerCase();
    final matName = material.name.toLowerCase();
    final isBlend =
        material.alphaMode == 'BLEND' ||
        material.baseColorFactor.w < 0.99 ||
        a < 250;

    if (category == AssetCategory.hair) {
      return PaletteBand.hair;
    }

    if (category == AssetCategory.accessory) {
      if (lowerName.contains('glasses') || lowerName.contains('goggle')) {
        if (isBlend ||
            matName.contains('lens') ||
            matName.contains('glass') ||
            (b > r + 15 && luma > 130)) {
          return PaletteBand.glassesLens;
        }
        return PaletteBand.fixed;
      }
      if (lowerName.contains('helmet_moto') || lowerName.contains('helmet')) {
        final maxC = math.max(r, math.max(g, b));
        final minC = math.min(r, math.min(g, b));
        if (isBlend ||
            matName.contains('visor') ||
            matName.contains('glass') ||
            (modelZ > 0.20 * maxModelZ &&
                luma < 120 &&
                (maxC - minC) < 45 &&
                b >= r - 5)) {
          return PaletteBand.helmetVisor;
        }
        return PaletteBand.accent;
      }
      return PaletteBand.accent;
    }

    if (category == AssetCategory.body && bodyProfile != null) {
      final prof = bodyProfile!;
      final skinDistSq = _colorDistSq(r, g, b, prof.skinRgb);
      final primaryDistSq = _colorDistSq(r, g, b, prof.primaryRgb);
      final accentDistSq = _colorDistSq(r, g, b, prof.accentRgb);
      final primaryToSkinDistSq = _colorDistSq(
        prof.primaryRgb[0],
        prof.primaryRgb[1],
        prof.primaryRgb[2],
        prof.skinRgb,
      );

      PaletteBand fallbackPrimaryAccentFixed() {
        if (primaryDistSq < 42 * 42 && primaryDistSq <= accentDistSq) {
          return PaletteBand.primary;
        }
        if (accentDistSq < 42 * 42) {
          return PaletteBand.accent;
        }
        return PaletteBand.fixed;
      }

      switch (boneRegion) {
        case BoneRegion.foot:
          return PaletteBand.fixed;
        case BoneRegion.head:
          if (luma < 58) return PaletteBand.fixed;
          return PaletteBand.skin;
        case BoneRegion.hand:
          if (luma >= 58 && skinDistSq < 80 * 80) {
            return PaletteBand.skin;
          }
          return fallbackPrimaryAccentFixed();
        case BoneRegion.torso:
          if (accentDistSq < primaryDistSq && accentDistSq < 42 * 42) {
            return PaletteBand.accent;
          }
          return PaletteBand.primary;
        case BoneRegion.hips:
          if (primaryDistSq < accentDistSq && primaryDistSq < 46 * 46) {
            return PaletteBand.primary;
          }
          return PaletteBand.accent;
        case BoneRegion.upperArm:
          if (luma >= 58 &&
              r >= b - 12 &&
              skinDistSq < 48 * 48 &&
              skinDistSq < primaryDistSq &&
              skinDistSq < accentDistSq &&
              primaryToSkinDistSq >= 25 * 25) {
            return PaletteBand.skin;
          }
          if (accentDistSq < primaryDistSq && accentDistSq < 42 * 42) {
            return PaletteBand.accent;
          }
          return PaletteBand.primary;
        case BoneRegion.lowerArm:
          if (luma >= 58 &&
              r >= b - 12 &&
              skinDistSq < 52 * 52 &&
              (primaryToSkinDistSq < 25 * 25 || skinDistSq < primaryDistSq) &&
              skinDistSq < accentDistSq) {
            return PaletteBand.skin;
          }
          if (accentDistSq < primaryDistSq && accentDistSq < 42 * 42) {
            return PaletteBand.accent;
          }
          return PaletteBand.primary;
        case BoneRegion.upperLeg:
        case BoneRegion.lowerLeg:
          if (luma >= 58 &&
              r >= b - 12 &&
              skinDistSq < 48 * 48 &&
              skinDistSq < accentDistSq &&
              skinDistSq < primaryDistSq) {
            return PaletteBand.skin;
          }
          if (primaryDistSq < accentDistSq && primaryDistSq < 42 * 42) {
            return PaletteBand.primary;
          }
          return PaletteBand.accent;
        case BoneRegion.none:
          if (luma >= 58 &&
              r >= b - 12 &&
              skinDistSq < 48 * 48 &&
              skinDistSq < primaryDistSq &&
              skinDistSq < accentDistSq) {
            return PaletteBand.skin;
          }
          return fallbackPrimaryAccentFixed();
      }
    }

    return PaletteBand.fixed;
  }
}

/// Deterministic quantizer mapping fixed-band RGB colors into palette indices 22..255.
class FixedPaletteQuantizer {
  final Map<int, int> _bucketCounts = {};
  final Map<int, int> _bucketSumR = {};
  final Map<int, int> _bucketSumG = {};
  final Map<int, int> _bucketSumB = {};

  static int _bucketKey(int r, int g, int b) =>
      ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);

  void recordRgb(int r, int g, int b) {
    final key = _bucketKey(r, g, b);
    _bucketCounts[key] = (_bucketCounts[key] ?? 0) + 1;
    _bucketSumR[key] = (_bucketSumR[key] ?? 0) + r;
    _bucketSumG[key] = (_bucketSumG[key] ?? 0) + g;
    _bucketSumB[key] = (_bucketSumB[key] ?? 0) + b;
  }

  FixedPaletteLookup buildPalette(List<int> basePalette) {
    final pal = List<int>.from(basePalette);
    while (pal.length < 256) {
      pal.add(rgba(0, 0, 0, 255));
    }

    const maxFixed = PaletteIndices.fixedEnd - PaletteIndices.fixedStart + 1;
    final entries = _bucketCounts.keys.toList();
    // Deterministic sort: highest count first, then ascending bucket key.
    entries.sort((a, b) {
      final ca = _bucketCounts[a]!;
      final cb = _bucketCounts[b]!;
      if (cb != ca) return cb.compareTo(ca);
      return a.compareTo(b);
    });

    final chosen = entries.take(maxFixed).toList();
    // Sort chosen deterministically by RGB key so slot ordering is stable.
    chosen.sort();

    final slotColors = <List<int>>[];
    final keyToIndex = <int, int>{};

    for (var i = 0; i < chosen.length; i++) {
      final k = chosen[i];
      final count = _bucketCounts[k]!;
      final r = _bucketSumR[k]! ~/ count;
      final g = _bucketSumG[k]! ~/ count;
      final b = _bucketSumB[k]! ~/ count;
      final idx = PaletteIndices.fixedStart + i;
      pal[idx] = rgba(r, g, b, 255);
      slotColors.add([r, g, b]);
      keyToIndex[k] = idx;
    }

    return FixedPaletteLookup(
      paletteRgba: pal,
      slotColors: slotColors,
      keyToIndex: keyToIndex,
    );
  }
}

class FixedPaletteLookup {
  FixedPaletteLookup({
    required this.paletteRgba,
    required this.slotColors,
    required this.keyToIndex,
  });

  final List<int> paletteRgba;
  final List<List<int>> slotColors;
  final Map<int, int> keyToIndex;

  int indexForRgb(int r, int g, int b) {
    if (slotColors.isEmpty) return PaletteIndices.fixedStart;
    final k = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
    final exact = keyToIndex[k];
    if (exact != null) return exact;

    var bestIdx = PaletteIndices.fixedStart;
    var bestDist = 1 << 30;
    for (var i = 0; i < slotColors.length; i++) {
      final c = slotColors[i];
      final dr = r - c[0];
      final dg = g - c[1];
      final db = b - c[2];
      final d = dr * dr + dg * dg + db * db;
      if (d < bestDist) {
        bestDist = d;
        bestIdx = PaletteIndices.fixedStart + i;
      }
    }
    return bestIdx;
  }
}
