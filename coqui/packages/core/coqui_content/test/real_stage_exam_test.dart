@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'real_check_audio.dart';

/// Repository root, found from where the tests run (the package folder, `coqui/`, or the repo root).
final Directory _repoRoot = () {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/content/check/es/stage_exam_a1_form1.json')
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'no content/check/es/stage_exam_a1_form1.json above ${Directory.current.path}',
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

void main() {
  group('real content/check/es/ stage exam A1', () {
    late final LoadedStageExam loaded;
    late final bool recorded;
    final checkDirectory = Directory('${_repoRoot.path}/content/check/es');

    setUpAll(() async {
      recorded = scriptsAreRecorded(
        checkDirectory,
        'stage_exam_a1_form1_scripts.json',
      );
      final loader = LevelCheckLoader(_fetch, basePath: 'content/check');
      try {
        loaded = await loader.loadStageExam('es');
      } on LevelCheckValidationException catch (e) {
        fail(
          'LevelCheckLoader.loadStageExam failed with ${e.issues.length} issue(s):\n'
          '${e.issues.join('\n')}',
        );
      }
    });

    test('loads dele_es_a1_form1 cleanly with lossless JSON round-trip', () {
      expect(loaded.languageCode, 'es');
      expect(loaded.stage, CheckLevel.a1);
      expect(loaded.form, 'form1');
      expect(loaded.dialect, 'es-PR');
      expect(loaded.test.id, 'dele_es_a1_form1');
      expect(loaded.test.kind, CheckKind.stageExam);
      expect(loaded.test.stage, CheckLevel.a1);
      expect(loaded.test.languageCode, 'es');

      final roundTripped = CheckTest.fromJson(
        jsonDecode(jsonEncode(loaded.test.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped, loaded.test);
    });

    test('has the four papers with the expected structure', () {
      expect(loaded.test.papers, hasLength(4));
      expect(loaded.test.paperFor(CheckSkill.reading)!.scoredItemCount, 25);
      expect(loaded.test.paperFor(CheckSkill.listening)!.scoredItemCount, 25);
      expect(loaded.test.paperFor(CheckSkill.speaking)!.tasks, hasLength(3));
      expect(loaded.test.paperFor(CheckSkill.writing), isNotNull);
    });

    test('resolves all 17 clips and checks their recording status', () {
      const expectedIds = [
        'dele_es_a1_sound_test',
        'dele_es_a1_f1_l1_ex0',
        'dele_es_a1_f1_l1_q1',
        'dele_es_a1_f1_l1_q2',
        'dele_es_a1_f1_l1_q3',
        'dele_es_a1_f1_l1_q4',
        'dele_es_a1_f1_l1_q5',
        'dele_es_a1_f1_l2_ex0',
        'dele_es_a1_f1_l2_q1',
        'dele_es_a1_f1_l2_q2',
        'dele_es_a1_f1_l2_q3',
        'dele_es_a1_f1_l2_q4',
        'dele_es_a1_f1_l2_q5',
        'dele_es_a1_f1_l3',
        'dele_es_a1_f1_l4',
        'dele_es_a1_f1_s3_c1',
        'dele_es_a1_f1_s3_c2',
      ];

      expect(loaded.soundTestClipId, 'dele_es_a1_sound_test');
      expect(loaded.clips.keys, expectedIds);
      expect(loaded.requiredClipIds, expectedIds);
      if (recorded) {
        final manifest = File(
          '${checkDirectory.path}/stage_exam_a1_form1_audio_manifest.json',
        );
        expect(manifest.existsSync(), isTrue, reason: manifest.path);
      }
      expect(loaded.missingRecordedClipIds, recorded ? isEmpty : expectedIds);
      expect(loaded.allAudioRecorded, recorded);

      for (final id in expectedIds) {
        final clip = loaded.clip(id);
        expect(clip, isNotNull, reason: id);
        expectCheckClipAudio(
          clip!,
          loaded.clipInfo(id),
          recorded: recorded,
          checkDirectory: checkDirectory,
        );
      }
    });

    test('resolves exactly 28 distinct pictures that exist on disk', () {
      expect(loaded.picturePaths, hasLength(28));
      for (final entry in loaded.picturePaths.entries) {
        expect(entry.value, 'libros/${entry.key}');
        expect(loaded.picturePath(entry.key), entry.value);
        final file = File('${_repoRoot.path}/historia/${entry.value}');
        expect(file.existsSync(), isTrue, reason: file.path);
      }
    });
  });
}
