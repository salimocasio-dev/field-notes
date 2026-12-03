import 'dart:convert';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'support.dart';

const _examId = 'exam_sample_a1_form1';
const _testFile = 'zz/stage_exam_a1_form1.json';
const _scriptsFile = 'zz/stage_exam_a1_form1_scripts.json';
const _manifestFile = 'zz/stage_exam_a1_form1_audio_manifest.json';

Map<String, Object?> _sampleExamJson({
  String id = _examId,
  String kind = 'stageExam',
  String languageCode = 'zz',
  String? stage = 'a1',
  bool listeningAudioCheck = true,
  bool speakingAudioCheck = true,
  String? sharedPicture = 'word_assets/casa.png',
  String? itemPicture = 'word_assets/gato.png',
  String? optionPicture = 'word_assets/perro.png',
  String? passagePicture = 'word_assets/sol.png',
}) => {
  'id': id,
  'kind': kind,
  'languageCode': languageCode,
  'stage': ?stage,
  'papers': [
    {
      'id': '${id}_reading',
      'skill': 'reading',
      'timeLimitSeconds': 1800,
      'maxPoints': 25,
      'tasks': [
        {
          'id': 'reading_t1',
          'number': 1,
          'kind': 'threeOptions',
          'targetLevel': 'a1',
          'title': 'Reading task 1',
          'instructions': 'Choose the best option.',
          'sharedOptions': [
            {'id': 's1', 'label': 'A', 'picture': ?sharedPicture},
          ],
          'items': [
            {
              'id': 'r1_q1',
              'prompt': 'Question 1',
              'picture': ?itemPicture,
              'options': [
                {'id': 'a', 'label': 'A', 'picture': ?optionPicture},
                {'id': 'b', 'label': 'B', 'text': 'Option B'},
                {'id': 'c', 'label': 'C', 'text': 'Option C'},
              ],
              'answerKey': {'correctOptionId': 'a'},
            },
          ],
        },
      ],
    },
    {
      'id': '${id}_listening',
      'skill': 'listening',
      'timeLimitSeconds': 1800,
      'maxPoints': 25,
      'requiresAudioCheck': listeningAudioCheck,
      'tasks': [
        {
          'id': 'listening_t1',
          'number': 1,
          'kind': 'threeOptions',
          'targetLevel': 'a1',
          'title': 'Listening task 1',
          'instructions': 'Listen and choose.',
          'clipId': 'clip_l1',
          'maxPlays': 2,
          'items': [
            {
              'id': 'l1_q1',
              'prompt': 'Listening question 1',
              'options': [
                {'id': 'a', 'label': 'A', 'text': 'One'},
                {'id': 'b', 'label': 'B', 'text': 'Two'},
                {'id': 'c', 'label': 'C', 'text': 'Three'},
              ],
              'answerKey': {'correctOptionId': 'b'},
            },
          ],
        },
      ],
    },
    {
      'id': '${id}_speaking',
      'skill': 'speaking',
      'timeLimitSeconds': 600,
      'maxPoints': 25,
      'requiresAudioCheck': speakingAudioCheck,
      'tasks': [
        {
          'id': 'speaking_t1',
          'number': 1,
          'kind': 'spokenAnswer',
          'targetLevel': 'a1',
          'title': 'Speaking task 1',
          'instructions': 'Answer the examiner.',
          'passages': [
            {
              'id': 'sp1',
              'title': 'Card 1',
              'clipId': 'clip_s1',
              'picture': ?passagePicture,
            },
            {'id': 'sp2', 'title': 'Card 2', 'clipId': 'clip_s2'},
          ],
          'items': [
            {
              'id': 's1_q1',
              'prompt': 'Answer.',
              'selectCount': 0,
              'answerKey': {
                'requiredPoints': ['Answer the questions'],
                'sampleAnswers': ['A sample answer'],
              },
              'points': 5,
            },
          ],
        },
      ],
    },
  ],
};

Map<String, Object?> _sampleScriptsJson({String testId = _examId}) => {
  'schemaVersion': 1,
  'testId': testId,
  'languageCode': 'zz',
  'dialect': 'zz-AA',
  'recorded': false,
  'clips': [
    {
      'clipId': 'clip_sound_test',
      'taskId': null,
      'level': 'sound_test',
      'title': 'Sound check',
      'estimatedDurationSeconds': 3,
      'speakers': [
        {'id': 'announcer', 'name': 'Announcer'},
      ],
      'spokenText': 'This is a sound test.',
    },
    {
      'clipId': 'clip_l1',
      'taskId': 'listening_t1',
      'level': 'a1',
      'title': 'Clip one',
      'estimatedDurationSeconds': 45,
      'speakers': [
        {'id': 'speaker_a', 'name': 'Speaker A'},
      ],
      'spokenText': 'Line one spoken text.',
    },
    {
      'clipId': 'clip_s1',
      'taskId': 'speaking_t1',
      'level': 'a1',
      'title': 'Examiner card one',
      'estimatedDurationSeconds': 20,
      'speakers': [
        {'id': 'examiner', 'name': 'Examiner'},
      ],
      'spokenText': 'Examiner questions one.',
    },
    {
      'clipId': 'clip_s2',
      'taskId': 'speaking_t1',
      'level': 'a1',
      'title': 'Examiner card two',
      'estimatedDurationSeconds': 20,
      'speakers': [
        {'id': 'examiner', 'name': 'Examiner'},
      ],
      'spokenText': 'Examiner questions two.',
    },
  ],
};

Map<String, Object?> _manifestJson({
  String testId = _examId,
  Set<String> unrecorded = const {},
}) => {
  'testId': testId,
  'languageCode': 'zz',
  'dialect': 'zz-BB',
  'recorded': true,
  'clips': [
    for (final id in ['clip_sound_test', 'clip_l1', 'clip_s1', 'clip_s2'])
      if (unrecorded.contains(id))
        {'clipId': id, 'recorded': false}
      else
        {'clipId': id, 'path': 'audio/$id.mp3', 'durationMs': 5000},
  ],
};

Future<LevelCheckValidationException> _expectFailure(
  Future<Object?> future,
) async {
  try {
    await future;
    fail('Expected LevelCheckValidationException, but load succeeded.');
  } on LevelCheckValidationException catch (e) {
    return e;
  }
}

void main() {
  group('LevelCheckLoader.loadStageExam', () {
    test('loads test + unrecorded scripts incl. speaking clips', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson()),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
      });

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(loaded.languageCode, 'zz');
      expect(loaded.stage, CheckLevel.a1);
      expect(loaded.form, 'form1');
      expect(loaded.dialect, 'zz-AA');
      expect(loaded.test.id, _examId);
      expect(loaded.test.kind, CheckKind.stageExam);
      expect(loaded.soundTestClipId, 'clip_sound_test');
      expect(loaded.clips.keys, [
        'clip_sound_test',
        'clip_l1',
        'clip_s1',
        'clip_s2',
      ]);
      expect(loaded.requiredClipIds, [
        'clip_sound_test',
        'clip_l1',
        'clip_s1',
        'clip_s2',
      ]);
      expect(loaded.missingRecordedClipIds, loaded.requiredClipIds);
      expect(loaded.allAudioRecorded, isFalse);
      expect(loaded.clip('clip_s1')!.taskId, 'speaking_t1');
      expect(loaded.clip('clip_s1')!.speakerId, 'examiner');
      expect(loaded.clip('clip_s1')!.isRecorded, isFalse);
      expect(loaded.clip('nope'), isNull);
      expect(loaded.clipInfo('clip_s1'), isNull);
      expect(loaded.clipInfo('nope'), isNull);
      expect(files.calls.toSet(), {_testFile, _scriptsFile, _manifestFile});
    });

    test('loads a test-only exam (no scripts, no manifest)', () async {
      final files = Files({_testFile: jsonEncode(_sampleExamJson())});

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(loaded.dialect, isNull);
      expect(loaded.soundTestClipId, isNull);
      expect(loaded.requiredClipIds, ['clip_l1', 'clip_s1', 'clip_s2']);
      expect(loaded.missingRecordedClipIds, ['clip_l1', 'clip_s1', 'clip_s2']);
      expect(loaded.clip('clip_s2')!.taskId, 'speaking_t1');
      expect(loaded.allAudioRecorded, isFalse);
    });

    test('a recorded per-form manifest makes the clips playable', () async {
      final files = Files({
        'content/check/$_testFile': jsonEncode(_sampleExamJson()),
        'content/check/$_scriptsFile': jsonEncode(_sampleScriptsJson()),
        'content/check/$_manifestFile': jsonEncode(_manifestJson()),
      });

      final loaded = await LevelCheckLoader(
        files.call,
        basePath: '/content/check/',
      ).loadStageExam('zz');

      expect(loaded.dialect, 'zz-BB');
      expect(loaded.missingRecordedClipIds, isEmpty);
      expect(loaded.allAudioRecorded, isTrue);
      final info = loaded.clipInfo('clip_s1', urlPrefix: 'content/check/zz')!;
      expect(info.who, 'examiner');
      expect(info.text, 'Examiner questions one.');
      expect(info.endMs, 5000);
      expect(info.url, 'content/check/zz/audio/clip_s1.mp3');
    });

    test('one unrecorded speaking clip keeps allAudioRecorded false', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson()),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
        _manifestFile: jsonEncode(_manifestJson(unrecorded: {'clip_s2'})),
      });

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(loaded.missingRecordedClipIds, ['clip_s2']);
      expect(loaded.clipInfo('clip_s1'), isNotNull);
      expect(loaded.clipInfo('clip_s2'), isNull);
      expect(loaded.allAudioRecorded, isFalse);
    });

    test('never fetches the level check audio_manifest.json', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson()),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
        'zz/audio_manifest.json': jsonEncode(
          _manifestJson(testId: 'level_check_sample_form1'),
        ),
      });

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(files.calls, isNot(contains('zz/audio_manifest.json')));
      expect(files.calls, contains(_manifestFile));
      expect(loaded.allAudioRecorded, isFalse);
      expect(loaded.clipInfo('clip_l1'), isNull);
    });

    test('an explicit manifest file is used instead of the default', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson()),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
        'zz/custom/manifest.json': jsonEncode(_manifestJson()),
      });

      final loaded = await LevelCheckLoader(files.call)
          .loadStageExam('zz', audioManifestFile: 'custom/manifest.json');

      expect(files.calls, isNot(contains(_manifestFile)));
      expect(loaded.allAudioRecorded, isTrue);
    });

    test('the sound test is required when only speaking asks for it', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson(listeningAudioCheck: false)),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
        _manifestFile: jsonEncode(
          _manifestJson(unrecorded: {'clip_sound_test'}),
        ),
      });

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(loaded.requiredClipIds.first, 'clip_sound_test');
      expect(loaded.missingRecordedClipIds, ['clip_sound_test']);
      expect(loaded.clipInfo('clip_l1'), isNotNull);
      expect(loaded.allAudioRecorded, isFalse);
    });

    test('the sound test is not required when no paper asks for it', () async {
      final files = Files({
        _testFile: jsonEncode(
          _sampleExamJson(
            listeningAudioCheck: false,
            speakingAudioCheck: false,
          ),
        ),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
        _manifestFile: jsonEncode(
          _manifestJson(unrecorded: {'clip_sound_test'}),
        ),
      });

      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

      expect(loaded.requiredClipIds, ['clip_l1', 'clip_s1', 'clip_s2']);
      expect(loaded.allAudioRecorded, isTrue);
    });

    test('rejects a wrong kind', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson(kind: 'levelCheck', stage: null)),
      });
      final e = await _expectFailure(
        LevelCheckLoader(files.call).loadStageExam('zz'),
      );
      expect(e.issues.map((i) => i.code), contains('invalid_kind'));
      expect(e.issues.first.path, '$_testFile.kind');
    });

    test('rejects a wrong or missing stage', () async {
      final wrong = Files({
        'zz/stage_exam_a2_form1.json': jsonEncode(_sampleExamJson()),
      });
      final e1 = await _expectFailure(
        LevelCheckLoader(wrong.call).loadStageExam('zz', stage: CheckLevel.a2),
      );
      expect(e1.issues.map((i) => i.code), ['invalid_stage']);
      expect(e1.issues.single.path, 'zz/stage_exam_a2_form1.json.stage');

      final missing = Files({
        _testFile: jsonEncode(_sampleExamJson(stage: null)),
      });
      final e2 = await _expectFailure(
        LevelCheckLoader(missing.call).loadStageExam('zz'),
      );
      // The contract itself refuses a stage exam with no stage.
      expect(e2.issues.map((i) => i.code), ['invalid_test']);
    });

    test('rejects a language mismatch', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson(languageCode: 'yy')),
      });
      final e = await _expectFailure(
        LevelCheckLoader(files.call).loadStageExam('zz'),
      );
      expect(e.issues.map((i) => i.code), ['language_mismatch']);
    });

    test('validates unsafe language, form and manifest path', () async {
      final loader = LevelCheckLoader(Files(const {}).call);

      final badLang = await _expectFailure(loader.loadStageExam('../es'));
      expect(badLang.issues.map((i) => i.code), ['invalid_language_code']);
      expect(badLang.source, '../es');

      final badForm = await _expectFailure(
        loader.loadStageExam('zz', form: 'form1/bad'),
      );
      expect(badForm.issues.map((i) => i.code), ['invalid_form']);

      final badManifest = await _expectFailure(
        loader.loadStageExam('zz', audioManifestFile: '/abs/manifest.json'),
      );
      expect(badManifest.issues.map((i) => i.code), [
        'invalid_audio_manifest_file',
      ]);
    });

    test('reports a missing and a malformed test file', () async {
      final missing = await _expectFailure(
        LevelCheckLoader(Files(const {}).call).loadStageExam('zz'),
      );
      expect(missing.issues.map((i) => i.code), ['missing_file']);
      expect(missing.issues.single.path, _testFile);

      final badJson = await _expectFailure(
        LevelCheckLoader(Files({_testFile: '{not json'}).call)
            .loadStageExam('zz'),
      );
      expect(badJson.issues.map((i) => i.code), ['invalid_json']);

      final notObject = await _expectFailure(
        LevelCheckLoader(Files({_testFile: '[]'}).call).loadStageExam('zz'),
      );
      expect(notObject.issues.map((i) => i.code), ['invalid_json']);
    });

    test('load() still rejects a stage exam file', () async {
      final files = Files({
        'zz/level_check_form1.json': jsonEncode(_sampleExamJson()),
      });
      final e = await _expectFailure(LevelCheckLoader(files.call).load('zz'));
      expect(e.issues.map((i) => i.code), ['invalid_kind', 'invalid_stage']);
    });

    test(
      'resolves pictures on shared options, items, options, passages',
      () async {
        final files = Files({_testFile: jsonEncode(_sampleExamJson())});

        final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');

        expect(loaded.picturePaths, {
          'word_assets/casa.png': 'libros/word_assets/casa.png',
          'word_assets/gato.png': 'libros/word_assets/gato.png',
          'word_assets/perro.png': 'libros/word_assets/perro.png',
          'word_assets/sol.png': 'libros/word_assets/sol.png',
        });
        expect(loaded.picturePaths.keys.toList(), [
          'word_assets/casa.png',
          'word_assets/gato.png',
          'word_assets/perro.png',
          'word_assets/sol.png',
        ]);
        expect(
          loaded.picturePath('word_assets/perro.png'),
          'libros/word_assets/perro.png',
        );
        expect(loaded.picturePath(null), isNull);
        expect(loaded.picturePath('word_assets/unknown.png'), isNull);
        // Nothing but the exam's own files is fetched: no PNG and no index.
        expect(files.calls.where((p) => p.contains('word_assets')), isEmpty);
      },
    );

    test('an exam with no pictures has an empty picture map', () async {
      final files = Files({
        _testFile: jsonEncode(
          _sampleExamJson(
            sharedPicture: null,
            itemPicture: null,
            optionPicture: null,
            passagePicture: null,
          ),
        ),
      });
      final loaded = await LevelCheckLoader(files.call).loadStageExam('zz');
      expect(loaded.picturePaths, isEmpty);
    });

    const optionPath =
        '$_testFile.papers[0].tasks[0].items[0].options[0].picture';
    for (final bad in [
      '../x.png',
      'word_assets/../x.png',
      'word_assets/%2e%2e/x.png',
      '/word_assets/x.png',
      'https://e.com/x.png',
      'word_assets\\x.png',
      'img/x.png',
      'libros/word_assets/x.png',
      'word_assets/x.png?v=1',
      ' word_assets/x.png',
      'word_assets/x.png ',
      '',
    ]) {
      test('rejects picture "$bad"', () async {
        final files = Files({
          _testFile: jsonEncode(_sampleExamJson(optionPicture: bad)),
        });
        final e = await _expectFailure(
          LevelCheckLoader(files.call).loadStageExam('zz'),
        );
        expect(e.issues.map((i) => i.code), ['invalid_picture_path']);
        expect(e.issues.single.path, optionPath);
      });
    }

    test('picture issues carry the exact path of each location', () async {
      final files = Files({
        _testFile: jsonEncode(
          _sampleExamJson(
            sharedPicture: 'bad1',
            itemPicture: 'bad2',
            optionPicture: 'bad3',
            passagePicture: 'bad4',
          ),
        ),
      });
      final e = await _expectFailure(
        LevelCheckLoader(files.call).loadStageExam('zz'),
      );
      expect(e.issues.map((i) => i.code).toSet(), {'invalid_picture_path'});
      expect(e.issues.map((i) => i.path), [
        '$_testFile.papers[0].tasks[0].sharedOptions[0].picture',
        '$_testFile.papers[0].tasks[0].items[0].picture',
        '$_testFile.papers[0].tasks[0].items[0].options[0].picture',
        '$_testFile.papers[2].tasks[0].passages[0].picture',
      ]);
    });

    test('is immutable and has value equality', () async {
      final files = Files({
        _testFile: jsonEncode(_sampleExamJson()),
        _scriptsFile: jsonEncode(_sampleScriptsJson()),
      });
      final loader = LevelCheckLoader(files.call);
      final a = await loader.loadStageExam('zz');
      final b = await loader.loadStageExam('zz');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('zz/a1/form1'));
      expect(() => a.clips['x'] = a.clips.values.first, throwsUnsupportedError);
      expect(() => a.requiredClipIds.add('x'), throwsUnsupportedError);
      expect(() => a.missingRecordedClipIds.add('x'), throwsUnsupportedError);
      expect(() => a.picturePaths['x'] = 'y', throwsUnsupportedError);

      final c = LoadedStageExam(
        languageCode: a.languageCode,
        stage: a.stage,
        form: 'form2',
        dialect: a.dialect,
        test: a.test,
        soundTestClipId: a.soundTestClipId,
        clips: a.clips,
        requiredClipIds: a.requiredClipIds,
        missingRecordedClipIds: a.missingRecordedClipIds,
        picturePaths: a.picturePaths,
      );
      expect(a, isNot(c));
    });
  });
}
