import 'dart:typed_data';

import 'palette.dart';
import 'smooth_sampling.dart';

/// Optional Town-only bake. The packer always preserves the baked bytes.
/// This runs after SSAA so it never changes coverage, band selection or light.
void applyTownRuntimeColor(
  AssetCategory category,
  String id,
  Uint8List rgba,
  Uint8List? mask,
) {
  if (category == AssetCategory.accessory) return;
  if (mask == null) {
    // World textures: the nearest multiple of three differs by at most
    // one 8-bit step, with both endpoints exact and no systematic bias.
    for (var i = 0; i < rgba.length; i += 4) {
      for (var c = i; c < i + 3; c++) {
        rgba[c] = ((rgba[c] + 1) ~/ 3) * 3;
      }
    }
    return;
  }

  // CharacterCompositor supplies every body and hair swatch. The original
  // RGB of tinted samples is discarded, except for two predicates evaluated
  // before recoloring: eye candidates and the overalls' denim split.
  final overalls = id == 'body_kid_overalls';
  for (var i = 0; i < rgba.length; i += 4) {
    final band = mask[i];
    if (band == smoothFixedBand) continue;
    final dark =
        band != smoothSkinBand &&
        rgba[i] < 65 &&
        rgba[i + 1] < 65 &&
        rgba[i + 2] < 65;
    final denim =
        overalls && band == smoothPrimaryBand && rgba[i + 2] > rgba[i] + 12;
    final neutral = dark ? 32 : 128;
    rgba[i] = rgba[i + 1] = neutral;
    rgba[i + 2] = denim ? neutral + 16 : neutral;
  }
}
