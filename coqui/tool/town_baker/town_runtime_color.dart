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

  // The compositor supplies every body and hair swatch, but reads eye
  // candidates and the overalls' denim split from the original pixels.
  final overalls = id == 'body_kid_overalls';
  for (var i = 0; i < rgba.length; i += 4) {
    final band = mask[i];
    if (band == smoothFixedBand) continue;
    final sum = rgba[i] + rgba[i + 1] + rgba[i + 2];
    // The glasses check includes pupils that SSAA assigned to the skin
    // band (notably the hoodie's right eye). Retain their exact RGB.
    if (band == smoothSkinBand && sum < 160) continue;
    final dark = rgba[i] < 65 && rgba[i + 1] < 65 && rgba[i + 2] < 65;
    final denim =
        overalls && band == smoothPrimaryBand && rgba[i + 2] > rgba[i] + 12;
    // Keep the per-channel 65 cutoff and the glasses check's sum < 360.
    // Skin at or above 160 must stay excluded, even for (64, 64, 64).
    final neutral = switch (band) {
      smoothSkinBand => 128,
      _ when dark => 32,
      _ when sum < 360 => 96,
      _ => 128,
    };
    rgba[i] = rgba[i + 1] = neutral;
    rgba[i + 2] = denim ? neutral + 16 : neutral;
  }
}
