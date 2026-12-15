import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const assetFiles = [
    'assets/creator_smooth_angled_manifest.json',
    'assets/creator_smooth_angled_sprites.bin',
    'assets/town_world_smooth_angled_manifest.json',
    'assets/town_world_smooth_angled_sprites.bin',
  ];

  // Permanent 14 MB combined disk-size guard (14 * 1000 * 1000 = 14,000,000 bytes).
  const maxCombinedBytes = 14 * 1000 * 1000;

  test('smooth sprite manifests + .bin packs stay within 14 MB and carry v2 tight-crop metadata', () {
    var totalBytes = 0;
    for (final path in assetFiles) {
      final f = File(path);
      expect(f.existsSync(), isTrue, reason: 'Missing smooth asset: $path');
      totalBytes += f.lengthSync();
    }
    expect(
      totalBytes,
      lessThanOrEqualTo(maxCombinedBytes),
      reason:
          'Combined smooth assets weigh $totalBytes bytes (> $maxCombinedBytes)',
    );

    final creatorManifest = jsonDecode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(creatorManifest['version'], 2);
    expect(creatorManifest['encoding'], 'rgba_png');

    final bodies = creatorManifest['bodies'] as Map<String, dynamic>;
    final firstBody = bodies.values.first as Map<String, dynamic>;
    final firstPose =
        (firstBody['poses'] as Map<String, dynamic>).values.first
            as Map<String, dynamic>;
    final firstCell =
        (firstPose.values.firstWhere((v) => v is List) as List<dynamic>).first
            as Map<String, dynamic>;
    for (final k in const ['cropX', 'cropY', 'cropWidth', 'cropHeight']) {
      expect(
        firstCell.containsKey(k),
        isTrue,
        reason: 'creator cell missing $k',
      );
    }

    final worldManifest = jsonDecode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(worldManifest['version'], 2);
    expect(worldManifest['encoding'], 'rgba_png');

    final sprites = worldManifest['sprites'] as Map<String, dynamic>;
    final firstWorld = sprites.values.first as Map<String, dynamic>;
    final worldPose =
        (firstWorld['poses'] as Map<String, dynamic>).values.first
            as Map<String, dynamic>;
    final worldDirs = worldPose['directions'] as Map<String, dynamic>;
    final firstWorldCell =
        (worldDirs.values.first as List<dynamic>).first as Map<String, dynamic>;
    for (final k in const ['cropX', 'cropY', 'cropWidth', 'cropHeight']) {
      expect(
        firstWorldCell.containsKey(k),
        isTrue,
        reason: 'world cell missing $k',
      );
    }
  });
}
