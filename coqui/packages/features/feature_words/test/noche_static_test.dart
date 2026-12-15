@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const libFiles = [
    'lib/feature_words.dart',
    'lib/src/add_box.dart',
    'lib/src/clip_loop.dart',
    'lib/src/module.dart',
    'lib/src/motion.dart',
    'lib/src/text_rules.dart',
    'lib/src/word_lookup.dart',
    'lib/src/word_parts.dart',
    'lib/src/word_sheet.dart',
    'lib/src/wording.dart',
    'lib/src/words_tab.dart',
    'lib/src/words_view.dart',
  ];

  const toolFiles = ['tool/dev_main.dart', 'tool/dev_services.dart'];

  test('no left/right layout APIs in feature_words lib/', () {
    final wordRe = RegExp(r'\b(left|right)\b', caseSensitive: false);
    final apiRe = RegExp(
      r'fromLTRB|topLeft|topRight|centerLeft|centerRight|bottomLeft|bottomRight',
    );
    for (final path in libFiles) {
      // `NocheColors.right` is a token's name (the colour of a thing that
      // went in), not a layout word.
      final code = File(path)
          .readAsLinesSync()
          .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
          .join('\n')
          .replaceAll('NocheColors.right', 'NocheColors.good');
      expect(
        wordRe.allMatches(code),
        isEmpty,
        reason: '$path contains left/right',
      );
      expect(
        apiRe.allMatches(code),
        isEmpty,
        reason: '$path contains non-directional layout API',
      );
    }
  });

  test(
    'no raw hex Color or fontFamily literals in feature_words lib/ or tool/',
    () {
      final colorRe = RegExp(r'Color\s*\(\s*0x');
      final fontRe = RegExp(r'\bfontFamily\b');
      for (final path in [...libFiles, ...toolFiles]) {
        final content = File(path).readAsStringSync();
        expect(
          colorRe.allMatches(content),
          isEmpty,
          reason: '$path contains a raw hex Color literal',
        );
        expect(
          fontRe.allMatches(content),
          isEmpty,
          reason: '$path contains fontFamily',
        );
      }
    },
  );

  test('no package:flutter/material.dart imports in lib/ or tool/', () {
    for (final path in [...libFiles, ...toolFiles]) {
      final content = File(path).readAsStringSync();
      expect(
        content.contains('package:flutter/material.dart'),
        isFalse,
        reason: '$path imports package:flutter/material.dart',
      );
    }
  });

  test('no Spanish UI string literals in feature_words lib/', () {
    final spanishRe = RegExp(
      r'''(['"])([^'"\n]*(?:¿|¡|á|é|í|ó|ú|ñ|Mapa|Palabras|Biblioteca|Hablar|Repaso|Cuál)[^'"\n]*)\1''',
    );
    for (final path in libFiles) {
      final code = File(path)
          .readAsLinesSync()
          .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
          .join('\n');
      expect(
        spanishRe.allMatches(code).map((m) => m.group(0)).toList(),
        isEmpty,
        reason: '$path contains a Spanish string literal',
      );
    }
  });

  test('no raw Duration(, Curves., Cubic(, or stray NocheMotion.ms( in feature_words lib/', () {
    final rawMotionRe = RegExp(r'Duration\s*\(|Curves\.|Cubic\s*\(');
    final msRe = RegExp(r'NocheMotion\.ms\s*\(');
    for (final path in libFiles) {
      final content = File(path).readAsStringSync();
      expect(
        rawMotionRe.allMatches(content),
        isEmpty,
        reason: '$path contains a raw Duration/Curves/Cubic literal',
      );
      if (path != 'lib/src/motion.dart') {
        expect(
          msRe.allMatches(content),
          isEmpty,
          reason: '$path contains NocheMotion.ms( outside lib/src/motion.dart',
        );
      }
    }
  });

  test('no ScenePictures, PictureSource, PictureRef, or nearest-neighbour '
      'FilterQuality in feature_words lib/', () {
    final forbiddenRe = RegExp(
      r'\bservices\.pictures\b|\bPictureSource\b|\bPictureRef\b|'
      r'FilterQuality\.none',
    );
    for (final path in libFiles) {
      final content = File(path).readAsStringSync();
      expect(
        forbiddenRe.allMatches(content),
        isEmpty,
        reason:
            '$path references forbidden ScenePictures or nearest-neighbour '
            'FilterQuality API',
      );
    }
  });

  test('no raw fontSize: overrides anywhere under feature_words lib/', () {
    final fontSizeRe = RegExp(r'\bfontSize\s*:');
    final dartFiles =
        Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(dartFiles, isNotEmpty);
    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      expect(
        fontSizeRe.allMatches(content),
        isEmpty,
        reason: '${file.path} contains a raw fontSize: override',
      );
    }
  });
}
