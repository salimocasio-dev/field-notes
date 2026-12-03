// Tests for tool/town_baker/missing_assets.dart: the audit names the bodies
// that were really baked (page 34 section 4.1), not invented ones.
//
// Run at coqui/: dart test tool/test

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../town_baker/missing_assets.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('missing_assets_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, dynamic> audit(List<String> files) {
    for (final f in files) {
      File('${dir.path}/$f').writeAsBytesSync(const []);
    }
    return auditMissingAssets(dir);
  }

  Map<String, dynamic> kidWave(Map<String, dynamic> report) =>
      (report['missingWaves'] as List).cast<Map<String, dynamic>>().firstWhere(
        (w) => w['waveId'] == 'kid_toddler_bodies',
      );

  String statusOf(Map<String, dynamic> wave, String id) =>
      (wave['items'] as List).cast<Map<String, dynamic>>().firstWhere(
            (i) => i['id'] == id,
          )['status']
          as String;

  test(
    'body_toddler_rigged.glb and body_kid_hoodie_rigged.glb count as present',
    () {
      final wave = kidWave(
        audit(['body_toddler_rigged.glb', 'body_kid_hoodie_rigged.glb']),
      );
      expect(statusOf(wave, 'body_toddler'), 'present');
      expect(statusOf(wave, 'body_kid_hoodie'), 'present');
    },
  );

  test('without those files they are missing', () {
    final wave = kidWave(audit(['body_kid_overalls_rigged.glb']));
    expect(statusOf(wave, 'body_toddler'), 'missing');
    expect(statusOf(wave, 'body_kid_hoodie'), 'missing');
    expect(statusOf(wave, 'body_kid_overalls'), 'present');
  });

  test('the two invented ids appear nowhere in the report', () {
    final text = jsonEncode(
      audit(['body_toddler_rigged.glb', 'body_kid_hoodie_rigged.glb']),
    );
    expect(text, isNot(contains('body_toddler_romper')));
    expect(text, isNot(contains('body_kid_pajamas')));
    expect(jsonEncode(auditMissingAssets(null)), isNot(contains('pajamas')));
  });
}
