import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'progress.dart';
import 'storage.dart';
import 'support.dart';
import 'town.dart';

const _baseline = '330a65b0c90b77f86a3a235dc95c5155fbd0ab05';
const _timeZone = 'America/New_York';

void main() {
  final outputDirectory = Platform.environment['COQUI_PARITY_CAPTURE_DIR'];
  setUpAll(() {
    expect(Platform.environment['TZ'], _timeZone);
    expect(DateTime(2026, 1, 1).timeZoneOffset.inHours, -5);
    expect(DateTime(2026, 7, 1).timeZoneOffset.inHours, -4);
    expect(outputDirectory, isNotNull);
    expect(Directory(outputDirectory!).existsSync(), isTrue);
  });

  void capture(String name, Future<List<Json>> Function() generate) {
    test(name, () async {
      final scenarios = await generate();
      final fixture = {
        'version': 1,
        'baseline': _baseline,
        'timeZone': _timeZone,
        'seed': seed,
        'name': name,
        'scenarios': scenarios,
      };
      final content = const JsonEncoder.withIndent('  ').convert(fixture);
      File('$outputDirectory/$name.json').writeAsStringSync('$content\n');
    });
  }

  capture('palabras_scheduler', () async => schedulerScenarios());
  capture('study_calendar', () async => calendarScenarios());
  capture('placement_spread', () async => placementScenarios());
  capture('word_keys', () async => wordKeyScenarios());
  capture('rng', () async => rngScenarios());
  capture('town_engine_state', () async => townStreakScenarios());
  capture('town_a1', () async => townA1Scenarios(await loadBaselineTownPack()));
  capture(
    'town_graduation',
    () async => townGraduationScenarios(await loadBaselineTownPack()),
  );
  capture('progress_backup', storageScenarios);
}
