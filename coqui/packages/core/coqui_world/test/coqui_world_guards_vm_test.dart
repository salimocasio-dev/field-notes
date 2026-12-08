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
      'addMinutes',
    ];

    final arabicScriptRe = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');
    final languageCodeBranchRe = RegExp(r'language\.code\s*[!=]=');

    for (final file in dartFiles) {
      final source = file.readAsStringSync();
      for (final pattern in forbidden) {
        expect(
          source.contains(pattern),
          isFalse,
          reason: '${file.path} must not contain "$pattern"',
        );
      }
      expect(
        arabicScriptRe.hasMatch(source),
        isFalse,
        reason: '${file.path} must not contain Arabic script characters',
      );
      expect(
        languageCodeBranchRe.hasMatch(source),
        isFalse,
        reason: '${file.path} must not branch on language.code',
      );
      if (file.uri.pathSegments.last != 'utc_day.dart') {
        expect(
          source.contains('utcDayKey('),
          isFalse,
          reason: '${file.path} must use TownCalendar instead of utcDayKey(',
        );
      }
    }
  });
}
