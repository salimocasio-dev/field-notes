// Tests for tool/contracts/make_fixtures.mjs and sync with speech_eval/normalizer.dart.
//
// Run at coqui/: dart test tool/test/make_fixtures_test.dart

import 'dart:io';

import 'package:test/test.dart';

Directory _findCoquiDir() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/tool/contracts/make_fixtures.mjs').existsSync()) {
      return dir;
    }
    final nested = Directory('${dir.path}/coqui');
    if (File('${nested.path}/tool/contracts/make_fixtures.mjs').existsSync()) {
      return nested;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate coqui/ directory from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

Map<String, String> _parseDartStringMap(String source, String mapName) {
  final mapStart = source.indexOf('$mapName = {');
  if (mapStart < 0) {
    throw FormatException('Could not find map $mapName');
  }
  final braceStart = source.indexOf('{', mapStart);
  final mapEnd = source.indexOf('\n};', braceStart);
  if (mapEnd < 0) {
    throw FormatException('Could not find end of map $mapName');
  }
  final body = source.substring(braceStart + 1, mapEnd);
  final entryPattern = RegExp(
    r"^\s*'([^']*)':\s*'([^']*)',\s*$",
    multiLine: true,
  );
  final entries = <String, String>{};
  for (final match in entryPattern.allMatches(body)) {
    entries[match.group(1)!] = match.group(2)!;
  }
  if (entries.isEmpty) {
    throw FormatException('Parsed zero entries for $mapName');
  }
  return entries;
}

void main() {
  final coquiDir = _findCoquiDir();

  group('make_fixtures.mjs', () {
    test('generates normalize_table.dart matching coqui_contracts byte-for-byte and speech_eval/normalizer.dart', () {
      final tmp = Directory.systemTemp.createTempSync('coqui_make_fixtures_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final result = Process.runSync(
        'node',
        ['tool/contracts/make_fixtures.mjs', '--out', tmp.path],
        workingDirectory: coquiDir.path,
        environment: {'TZ': 'UTC'},
      );
      expect(
        result.exitCode,
        0,
        reason: 'stdout:\n${result.stdout}\nstderr:\n${result.stderr}',
      );

      final generatedTableFile = File(
        '${tmp.path}/lib/src/normalize_table.dart',
      );
      expect(generatedTableFile.existsSync(), isTrue);
      final generatedTable = generatedTableFile.readAsStringSync();
      expect(generatedTable, contains("'oe': '\\u{152}\\u{153}',"));

      final committedTableFile = File(
        '${coquiDir.path}/packages/core/coqui_contracts/lib/src/normalize_table.dart',
      );
      expect(committedTableFile.existsSync(), isTrue);
      expect(generatedTable, committedTableFile.readAsStringSync());

      final generatedFixturesFile = File(
        '${tmp.path}/test/fixtures/old_code.dart',
      );
      expect(generatedFixturesFile.existsSync(), isTrue);
      expect(generatedFixturesFile.readAsStringSync(), isNotEmpty);

      final normalizerSource = File(
        '${coquiDir.path}/tool/speech_eval/normalizer.dart',
      ).readAsStringSync();
      final generatedMap = _parseDartStringMap(
        generatedTable,
        'normalizeTable',
      );
      final speechEvalMap = _parseDartStringMap(
        normalizerSource,
        '_latinNormalizeTable',
      );
      expect(speechEvalMap, equals(generatedMap));
    });

    test('exits non-zero with stderr on invalid CLI arguments', () {
      for (final args in [
        ['tool/contracts/make_fixtures.mjs', '--out'],
        ['tool/contracts/make_fixtures.mjs', '--out', ''],
        ['tool/contracts/make_fixtures.mjs', '--bogus'],
      ]) {
        final result = Process.runSync(
          'node',
          args,
          workingDirectory: coquiDir.path,
          environment: {'TZ': 'UTC'},
        );
        expect(result.exitCode, isNot(0), reason: 'args: $args');
        expect(
          (result.stderr as String).trim(),
          isNotEmpty,
          reason: 'args: $args',
        );
      }
    });
  });
}
