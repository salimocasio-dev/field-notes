@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// Repository root, found from where the tests run (the package folder, `coqui/`, or the repo root).
final Directory _repoRoot = () {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/content/check/es/level_check_form1.json')
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'no content/check/es/level_check_form1.json above ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}();

Future<String> _fetch(String path) async {
  final file = File('${_repoRoot.path}/$path');
  if (!file.existsSync()) {
    throw FileSystemException('File not found', file.path);
  }
  return file.readAsString();
}

int _scoredQuestionCount(CheckPaper paper) => paper.tasks.fold<int>(
  0,
  (sum, task) =>
      sum + task.scoredItems.fold<int>(0, (s, item) => s + item.selectCount),
);

int _scoredPointsTotal(CheckPaper paper) => paper.tasks.fold<int>(
  0,
  (sum, task) =>
      sum + task.scoredItems.fold<int>(0, (s, item) => s + item.points.toInt()),
);

void main() {
  group('real content/check/es/ level check', () {
    late final LoadedLevelCheck loaded;

    setUpAll(() async {
      final loader = LevelCheckLoader(_fetch, basePath: 'content/check');
      try {
        loaded = await loader.load('es');
      } on LevelCheckValidationException catch (e) {
        fail(
          'LevelCheckLoader failed with ${e.issues.length} issue(s):\n'
          '${e.issues.join('\n')}',
        );
      }
    });

    test('loads siele_es_form1 cleanly with lossless JSON round-trip', () {
      expect(loaded.languageCode, 'es');
      expect(loaded.form, 'form1');
      expect(loaded.dialect, 'es-PR');
      expect(loaded.test.id, 'siele_es_form1');
      expect(loaded.test.kind, CheckKind.levelCheck);
      expect(loaded.test.languageCode, 'es');
      expect(loaded.test.stage, isNull);

      final roundTripped = CheckTest.fromJson(
        jsonDecode(jsonEncode(loaded.test.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped, loaded.test);
    });

    test('has expected reading and listening paper structure', () {
      final reading = loaded.test.paperFor(CheckSkill.reading);
      expect(reading, isNotNull);
      expect(reading!.tasks.length, 5);
      expect(_scoredQuestionCount(reading), 38);
      expect(_scoredPointsTotal(reading), 38);
      expect(reading.timeLimitSeconds, 3600);

      final listening = loaded.test.paperFor(CheckSkill.listening);
      expect(listening, isNotNull);
      expect(listening!.tasks.length, 6);
      expect(_scoredQuestionCount(listening), 38);
      expect(_scoredPointsTotal(listening), 38);
      expect(listening.timeLimitSeconds, 3300);
      expect(listening.requiresAudioCheck, isTrue);
      for (final task in listening.tasks) {
        expect(task.maxPlays, 2, reason: task.id);
      }
    });

    test('resolves the sound test and listening scripts first, all clips unrecorded, without audio manifest', () {
      const expectedIds = [
        'lc_es_sound_test',
        'lc_es_f1_l1',
        'lc_es_f1_l2',
        'lc_es_f1_l3',
        'lc_es_f1_l4',
        'lc_es_f1_l5',
        'lc_es_f1_l6',
      ];

      expect(loaded.soundTestClipId, 'lc_es_sound_test');
      expect(loaded.clips.keys.take(7), expectedIds);
      expect(loaded.requiredClipIds.take(7), expectedIds);
      expect(loaded.requiredClipIds.toSet(), loaded.clips.keys.toSet());
      expect(loaded.missingRecordedClipIds, loaded.requiredClipIds);
      expect(loaded.allListeningAudioRecorded, isFalse);

      for (final id in loaded.clips.keys) {
        final clip = loaded.clip(id);
        expect(clip, isNotNull, reason: id);
        expect(clip!.title, isNotEmpty, reason: id);
        expect(clip.spokenText, isNotEmpty, reason: id);
        expect(clip.speakerId, isNotEmpty, reason: id);
        expect(clip.estimatedDurationSeconds, greaterThan(0), reason: id);
        expect(clip.isRecorded, isFalse, reason: id);
        expect(clip.audioPath, isNull, reason: id);
        expect(loaded.clipInfo(id), isNull, reason: id);
      }
    });
  });
}
