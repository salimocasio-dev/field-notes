import 'dart:io';
import 'dart:typed_data';

import 'package:feature_town/src/town_sprite.dart';
import 'package:flutter_test/flutter_test.dart';

Directory _resolvePackageRoot() {
  if (File('pubspec.yaml').existsSync() && Directory('lib').existsSync()) {
    return Directory.current;
  }
  final nested = Directory('packages/features/feature_town');
  if (nested.existsSync()) return nested;
  fail(
    'Could not locate feature_town package root from ${Directory.current.path}',
  );
}

void main() {
  test('feature_town pubspec.yaml and lib/ contain zero legacy pixel-pipeline references', () {
    final root = _resolvePackageRoot();
    final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('coqui_pixel'), isFalse);

    const forbidden = <String>[
      'coqui_pixel',
      'PpEngine',
      'PixelView(',
      'FilterQuality.none',
      'scaleNearest',
      'bayerAt',
    ];

    final libDir = Directory('${root.path}/lib');
    final dartFiles =
        libDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    expect(dartFiles, isNotEmpty);
    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      for (final needle in forbidden) {
        expect(
          content.contains(needle),
          isFalse,
          reason: '${file.path} must not contain "$needle"',
        );
      }
    }
  });

  test(
    'premultiplyRgbaBytes converts alpha=0, alpha=255, and translucent RGBA',
    () {
      final px = Uint32List.fromList([0x00ABCDEF, 0xFF123456, 0x99E0ECF3]);
      final out = premultiplyRgbaBytes(px, 3, 1);
      expect(out, [
        // alpha = 0 -> zeroed RGB + 0 alpha
        0, 0, 0, 0,
        // alpha = 255 -> exact R, G, B, 255
        0x56, 0x34, 0x12, 255,
        // 0x99E0ECF3 (a=153, r=243, g=236, b=224)
        146, 142, 134, 153,
      ]);
    },
  );
}
