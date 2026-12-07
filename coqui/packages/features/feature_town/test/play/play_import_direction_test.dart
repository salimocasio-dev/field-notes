import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _directive = RegExp(
  r'''^\s*(import|export|part)\s+(?:of\s+)?['"]([^'"]+)['"]''',
  multiLine: true,
);

List<File> _dartFiles(String folder) => [
  for (final entry in Directory(folder).listSync(recursive: true))
    if (entry is File && entry.path.endsWith('.dart')) entry,
];

bool _allowedInPlay(String uri) =>
    uri.startsWith('dart:') ||
    uri == 'package:coqui_contracts/coqui_contracts.dart' ||
    uri == 'package:flutter/foundation.dart' ||
    uri == 'package:feature_town/src/town_a1_line_deck.dart' ||
    uri.startsWith('package:feature_town/src/play/');

void main() {
  test('play/ imports only contracts, foundation, the deck and itself', () {
    final files = _dartFiles('lib/src/play');
    expect(files, isNotEmpty, reason: 'run from the package');
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final match in _directive.allMatches(text)) {
        final uri = match.group(2)!;
        expect(match.group(1), isNot('part'), reason: '${file.path}: $uri');
        expect(_allowedInPlay(uri), isTrue, reason: '${file.path}: $uri');
      }
      expect(
        text.contains('ClipPlayer'),
        isFalse,
        reason: '${file.path} plays audio',
      );
    }
  });

  test('lib/ imports nothing under quests/ but the quest sheet', () {
    for (final file in _dartFiles('lib')) {
      for (final match in _directive.allMatches(file.readAsStringSync())) {
        final uri = match.group(2)!;
        if (!uri.contains('quests/')) continue;
        expect(
          uri,
          'package:feature_town/src/quests/town_quest_sheet.dart',
          reason: file.path,
        );
      }
    }
  });

  test('rooms/ imports neither room/ nor play/', () {
    final files = _dartFiles('lib/src/rooms');
    expect(files, isNotEmpty, reason: 'run from the package');
    final banned = RegExp(r'(^|/)(room|play)/');
    for (final file in files) {
      for (final match in _directive.allMatches(file.readAsStringSync())) {
        final uri = match.group(2)!;
        expect(banned.hasMatch(uri), isFalse, reason: '${file.path}: $uri');
      }
    }
  });
}
