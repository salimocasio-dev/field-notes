@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('coqui_world/lib/ obeys static purity and dependency guards', () {
    final libDir = Directory('lib').existsSync()
        ? Directory('lib')
        : Directory('packages/core/coqui_world/lib');
    expect(libDir.existsSync(), isTrue);

    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(dartFiles, isNotEmpty);

    const forbidden = [
      'DateTime.now',
      'dart:math',
      'Random(',
      'package:coqui_progress',
      'package:flutter',
      'print(',
      'Color(0x',
      'fontFamily:',
      'fontSize:',
    ];

    for (final file in dartFiles) {
      final source = file.readAsStringSync();
      for (final pattern in forbidden) {
        expect(
          source.contains(pattern),
          isFalse,
          reason: '${file.path} must not contain "$pattern"',
        );
      }
    }
  });
}
