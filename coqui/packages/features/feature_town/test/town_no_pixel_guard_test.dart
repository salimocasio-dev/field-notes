import 'dart:io';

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
}
