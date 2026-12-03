import 'dart:convert';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> _sampleTestJson({
  String id = 'check_sample_form1',
  String kind = 'levelCheck',
  String languageCode = 'zz',
  String? stage,
  bool requiresAudioCheck = true,
  bool includeDuplicatePaper = false,
  bool includeDuplicateTask = false,
  bool includeDuplicateItem = false,
  String? extraTaskClipId,
  String? passageClipId,
  String? itemClipId,
  String? optionClipId,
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
      'maxPoints': 250,
      'tasks': [
        {
          'id': 'reading_t1',
          'number': 1,
          'kind': 'threeOptions',
          'targetLevel': 'a1',
          'title': 'Reading task 1',
          'instructions': 'Choose the best option.',
          'items': [
            {
              'id': 'r1_q1',
              'prompt': 'Question 1',
              'options': [
                {'id': 'a', 'label': 'A', 'text': 'Option A'},
                {'id': 'b', 'label': 'B', 'text': 'Option B'},
                {'id': 'c', 'label': 'C', 'text': 'Option C'},
              ],
              'answerKey': {'correctOptionId': 'a'},
            },
            if (includeDuplicateItem)
              {
                'id': 'r1_q1',
                'prompt': 'Duplicate Question 1',
                'options': [
                  {'id': 'a', 'label': 'A', 'text': 'Option A'},
                  {'id': 'b', 'label': 'B', 'text': 'Option B'},
                  {'id': 'c', 'label': 'C', 'text': 'Option C'},
                ],
                'answerKey': {'correctOptionId': 'a'},
              },
          ],
        },
        if (includeDuplicateTask)
          {
            'id': 'reading_t1',
            'number': 2,
            'kind': 'threeOptions',
            'targetLevel': 'a2',
            'title': 'Duplicate reading task',
            'instructions': 'Choose.',
            'items': const [],
          },
      ],
    },
    if (includeDuplicatePaper)
      {
        'id': '${id}_reading',
        'skill': 'writing',
        'timeLimitSeconds': 1800,
        'maxPoints': 250,
        'tasks': const [],
      },
    {
      'id': '${id}_listening',
      'skill': 'listening',
      'timeLimitSeconds': 1800,
      'maxPoints': 250,
      'requiresAudioCheck': requiresAudioCheck,
      'tasks': [
        {
          'id': 'listening_t1',
          'number': 1,
          'kind': 'threeOptions',
          'targetLevel': 'a1',
          'title': 'Listening task 1',
          'instructions': 'Listen and choose.',
          'clipId': extraTaskClipId ?? 'clip_l1',
          'maxPlays': 2,
          'passages': [
            {'id': 'lp1', 'title': 'Stimulus', 'clipId': ?passageClipId},
          ],
          'items': [
            {
              'id': 'l1_q1',
              'prompt': 'Listening question 1',
              'clipId': ?itemClipId,
              'options': [
                {
                  'id': 'a',
                  'label': 'A',
                  'text': 'One',
                  'clipId': ?optionClipId,
                },
                {'id': 'b', 'label': 'B', 'text': 'Two'},
                {'id': 'c', 'label': 'C', 'text': 'Three'},
              ],
              'answerKey': {'correctOptionId': 'b'},
            },
          ],
        },
        {
          'id': 'listening_t2',
          'number': 2,
          'kind': 'threeOptions',
          'targetLevel': 'a2',
          'title': 'Listening task 2',
          'instructions': 'Listen and choose.',
          'clipId': 'clip_l2',
          'maxPlays': 2,
          'items': [
            {
              'id': 'l2_q1',
              'prompt': 'Listening question 2',
              'options': [
                {'id': 'a', 'label': 'A', 'text': 'One'},
                {'id': 'b', 'label': 'B', 'text': 'Two'},
                {'id': 'c', 'label': 'C', 'text': 'Three'},
              ],
              'answerKey': {'correctOptionId': 'c'},
            },
          ],
        },
      ],
    },
  ],
};

Map<String, Object?> _sampleScriptsJson({
  String testId = 'check_sample_form1',
  String languageCode = 'zz',
  String dialect = 'zz-AA',
  bool recorded = false,
  List<Map<String, Object?>>? clips,
}) => {
  'schemaVersion': 1,
  'testId': testId,
  'languageCode': languageCode,
  'dialect': dialect,
  'recorded': recorded,
  'clips':
      clips ??
      [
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
            {'id': 'speaker_b', 'name': 'Speaker B'},
          ],
          'spokenText': 'Line one spoken text.',
        },
        {
          'clipId': 'clip_l2',
          'taskId': 'listening_t2',
          'level': 'a2',
          'title': 'Clip two',
          'estimatedDurationSeconds': 60,
          'speakers': [
            {'id': 'speaker_c', 'name': 'Speaker C'},
          ],
          'spokenText': 'Line two spoken text.',
        },
      ],
};

Future<LevelCheckValidationException> _expectValidationFailure(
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
  group('LevelCheckLoader', () {
    test('loads valid test + unrecorded scripts', () async {
      final files = Files({
        'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
        'zz/level_check_form1_scripts.json': jsonEncode(_sampleScriptsJson()),
      });

      final loaded = await LevelCheckLoader(files.call).load('zz');

      expect(loaded.languageCode, 'zz');
      expect(loaded.form, 'form1');
      expect(loaded.dialect, 'zz-AA');
      expect(loaded.test.id, 'check_sample_form1');
      expect(loaded.soundTestClipId, 'clip_sound_test');
      expect(loaded.clips.keys, ['clip_sound_test', 'clip_l1', 'clip_l2']);
      expect(loaded.requiredClipIds, ['clip_sound_test', 'clip_l1', 'clip_l2']);
      expect(loaded.missingRecordedClipIds, [
        'clip_sound_test',
        'clip_l1',
        'clip_l2',
      ]);
      expect(loaded.allListeningAudioRecorded, isFalse);

      final soundClip = loaded.clip('clip_sound_test')!;
      expect(soundClip.isSoundTest, isTrue);
      expect(soundClip.isRecorded, isFalse);
      expect(soundClip.audioPath, isNull);
      expect(soundClip.speakerId, 'announcer');
      expect(soundClip.estimatedDurationSeconds, 3);
      expect(loaded.clipInfo('clip_sound_test'), isNull);

      final clip1 = loaded.clip('clip_l1')!;
      expect(clip1.taskId, 'listening_t1');
      expect(clip1.speakerId, 'speaker_a');
      expect(clip1.isRecorded, isFalse);
      expect(loaded.clipInfo('clip_l1'), isNull);
    });

    test(
      'loads test + scripts + recorded manifest (clips list form)',
      () async {
        final files = Files({
          'content/check/zz/level_check_form1.json': jsonEncode(
            _sampleTestJson(),
          ),
          'content/check/zz/level_check_form1_scripts.json': jsonEncode(
            _sampleScriptsJson(),
          ),
          'content/check/zz/audio_manifest.json': jsonEncode({
            'testId': 'check_sample_form1',
            'languageCode': 'zz-AA',
            'dialect': 'zz-BB',
            'recorded': true,
            'clips': [
              {
                'clipId': 'clip_sound_test',
                'path': 'audio/clip_sound_test.mp3',
                'voiceId': 'voice_announcer',
                'durationMs': 3200,
                'metadata': {'provider': 'stub'},
              },
              {
                'clipId': 'clip_l1',
                'path': 'audio/clip_l1.mp3',
                'voiceId': 'voice_a',
                'startMs': 100,
                'endMs': 45100,
              },
              {
                'clipId': 'clip_l2',
                'path': 'audio/clip_l2.mp3',
                'voiceId': 'voice_c',
                'durationMs': 61500,
              },
            ],
          }),
        });

        final loaded = await LevelCheckLoader(
          files.call,
          basePath: '/content/check/',
        ).load('zz');

        expect(loaded.dialect, 'zz-BB');
        expect(loaded.allListeningAudioRecorded, isTrue);
        expect(loaded.missingRecordedClipIds, isEmpty);

        final soundInfo = loaded.clipInfo(
          'clip_sound_test',
          urlPrefix: 'content/check/zz/',
        )!;
        expect(soundInfo.id, 'clip_sound_test');
        expect(soundInfo.who, 'announcer');
        expect(soundInfo.text, 'This is a sound test.');
        expect(soundInfo.startMs, 0);
        expect(soundInfo.endMs, 3200);
        expect(soundInfo.url, 'content/check/zz/audio/clip_sound_test.mp3');

        final clip1Info = loaded.clipInfo(
          'clip_l1',
          urlPrefix: 'content/check/zz',
        )!;
        expect(clip1Info.startMs, 100);
        expect(clip1Info.endMs, 45100);
        expect(clip1Info.url, 'content/check/zz/audio/clip_l1.mp3');

        final clip2Info = loaded.clipInfo(
          'clip_l2',
          urlPrefix: 'content/check/zz',
        )!;
        expect(clip2Info.startMs, 0);
        expect(clip2Info.endMs, 61500);
        expect(clip2Info.url, 'content/check/zz/audio/clip_l2.mp3');
        expect(loaded.clip('clip_sound_test')!.metadata['provider'], 'stub');
      },
    );

    test(
      'supports top-level list and map audio_manifest.json formats',
      () async {
        final listManifestFiles = Files({
          'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
          'zz/level_check_form1_scripts.json': jsonEncode(_sampleScriptsJson()),
          'zz/audio_manifest.json': jsonEncode([
            {
              'id': 'clip_sound_test',
              'audioPath': 'audio/st.mp3',
              'durationMs': 2500,
            },
            {'clipId': 'clip_l1', 'path': 'audio/l1.mp3', 'endMs': 45000},
            {'clipId': 'clip_l2', 'path': 'audio/l2.mp3', 'durationMs': 60000},
          ]),
        });
        final loadedList = await LevelCheckLoader(listManifestFiles.call)
            .load('zz');
        expect(loadedList.allListeningAudioRecorded, isTrue);
        expect(
          loadedList.clipInfo('clip_sound_test', urlPrefix: 'base')!.url,
          'base/audio/st.mp3',
        );

        final mapManifestFiles = Files({
          'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
          'zz/level_check_form1_scripts.json': jsonEncode(_sampleScriptsJson()),
          'zz/audio_manifest.json': jsonEncode({
            'clip_sound_test': {'path': 'audio/st.mp3', 'durationMs': 2500},
            'clip_l1': {'path': 'audio/l1.mp3', 'endMs': 45000},
            'clip_l2': {'path': 'audio/l2.mp3', 'durationMs': 60000},
          }),
        });
        final loadedMap = await LevelCheckLoader(mapManifestFiles.call)
            .load('zz');
        expect(loadedMap.allListeningAudioRecorded, isTrue);
        expect(loadedMap.clipInfo('clip_l1')!.url, 'audio/l1.mp3');

        final wrappedMapManifestFiles = Files({
          'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
          'zz/level_check_form1_scripts.json': jsonEncode(_sampleScriptsJson()),
          'zz/audio_manifest.json': jsonEncode({
            'clips': {
              'clip_sound_test': {'path': 'audio/st.mp3', 'durationMs': 2500},
              'clip_l1': {'path': 'audio/l1.mp3', 'endMs': 45000},
              'clip_l2': {'path': 'audio/l2.mp3', 'durationMs': 60000},
            },
          }),
        });
        final loadedWrappedMap = await LevelCheckLoader(
          wrappedMapManifestFiles.call,
        ).load('zz');
        expect(loadedWrappedMap.allListeningAudioRecorded, isTrue);
      },
    );

    test('handles unrecorded cost-estimate manifest (approvalRequired: true, ttsCallsExecuted: 0)', () async {
      final files = Files({
        'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
        'zz/audio_manifest.json': jsonEncode({
          'testId': 'check_sample_form1',
          'languageCode': 'zz',
          'approvalRequired': true,
          'ttsCallsExecuted': 0,
          'clips': [
            {
              'clipId': 'clip_sound_test',
              'isSoundTest': true,
              'speakerId': 'announcer',
            },
            {'clipId': 'clip_l1', 'taskId': 'listening_t1'},
            {'clipId': 'clip_l2', 'taskId': 'listening_t2'},
          ],
        }),
      });

      final loaded = await LevelCheckLoader(files.call).load('zz');

      expect(loaded.soundTestClipId, 'clip_sound_test');
      expect(loaded.allListeningAudioRecorded, isFalse);
      expect(loaded.missingRecordedClipIds, [
        'clip_sound_test',
        'clip_l1',
        'clip_l2',
      ]);
      expect(loaded.clip('clip_l1')!.isRecorded, isFalse);
      expect(loaded.clipInfo('clip_l1'), isNull);
    });

    test('supports manifest-only and test-only fallback modes', () async {
      final manifestOnly = Files({
        'zz/level_check_form2.json': jsonEncode(
          _sampleTestJson(id: 'check_sample_form2'),
        ),
        'zz/custom/manifest.json': jsonEncode({
          'testId': 'check_sample_form2',
          'clips': [
            {
              'clipId': 'zz_sound_test',
              'path': 'audio/st.mp3',
              'speakerId': 'host',
              'text': 'Sound test line',
              'estimatedDurationSeconds': 2,
              'durationMs': 2500,
            },
            {
              'clipId': 'clip_l1',
              'taskId': 'listening_t1',
              'path': 'audio/l1.mp3',
              'durationMs': 15000,
            },
            {
              'clipId': 'clip_l2',
              'taskId': 'listening_t2',
              'path': 'audio/l2.mp3',
              'endMs': 20000,
            },
          ],
        }),
      });

      final loadedManifestOnly = await LevelCheckLoader(manifestOnly.call)
          .load('zz', form: 'form2', audioManifestFile: 'custom/manifest.json');
      expect(loadedManifestOnly.form, 'form2');
      expect(loadedManifestOnly.soundTestClipId, 'zz_sound_test');
      expect(loadedManifestOnly.allListeningAudioRecorded, isTrue);
      expect(loadedManifestOnly.clipInfo('zz_sound_test')!.endMs, 2500);

      final testOnly = Files({
        'zz/level_check_form1.json': jsonEncode(
          _sampleTestJson(
            passageClipId: 'clip_passage',
            itemClipId: 'clip_item',
            optionClipId: 'clip_option',
          ),
        ),
      });
      final loadedTestOnly = await LevelCheckLoader(testOnly.call).load('zz');
      expect(loadedTestOnly.soundTestClipId, isNull);
      expect(loadedTestOnly.requiredClipIds, [
        'clip_l1',
        'clip_passage',
        'clip_item',
        'clip_option',
        'clip_l2',
      ]);
      expect(loadedTestOnly.missingRecordedClipIds, [
        'clip_l1',
        'clip_passage',
        'clip_item',
        'clip_option',
        'clip_l2',
      ]);
      expect(loadedTestOnly.allListeningAudioRecorded, isFalse);
      expect(loadedTestOnly.clip('clip_passage')!.taskId, 'listening_t1');
    });

    test('validates unsafe segments and manifest paths', () async {
      final loader = LevelCheckLoader(Files(const {}).call);

      final badLang = await _expectValidationFailure(loader.load('../es'));
      expect(badLang.issues.map((i) => i.code), ['invalid_language_code']);
      expect(badLang.source, '../es');
      expect(badLang.offset, isNull);

      final badForm = await _expectValidationFailure(
        loader.load('zz', form: 'form1/bad'),
      );
      expect(badForm.issues.map((i) => i.code), ['invalid_form']);

      final badManifest = await _expectValidationFailure(
        loader.load('zz', audioManifestFile: '/abs/manifest.json'),
      );
      expect(badManifest.issues.map((i) => i.code), [
        'invalid_audio_manifest_file',
      ]);
    });

    test(
      'reports missing test file, invalid json, and invalid CheckTest',
      () async {
        final missing = await _expectValidationFailure(
          LevelCheckLoader(Files(const {}).call).load('zz'),
        );
        expect(missing.issues.map((i) => i.code), ['missing_file']);

        final badJson = await _expectValidationFailure(
          LevelCheckLoader(
            Files({'zz/level_check_form1.json': '{not json'}).call,
          ).load('zz'),
        );
        expect(badJson.issues.map((i) => i.code), ['invalid_json']);

        final nonObjectJson = await _expectValidationFailure(
          LevelCheckLoader(Files({'zz/level_check_form1.json': '[]'}).call)
              .load('zz'),
        );
        expect(nonObjectJson.issues.map((i) => i.code), ['invalid_json']);

        final badTest = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode({'id': 123}),
            }).call,
          ).load('zz'),
        );
        expect(badTest.issues.map((i) => i.code), ['invalid_test']);
      },
    );

    test('validates semantic CheckTest constraints', () async {
      final badSemantics = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(
              _sampleTestJson(
                kind: 'stageExam',
                stage: 'a1',
                languageCode: 'yy',
                includeDuplicatePaper: true,
                includeDuplicateTask: true,
                includeDuplicateItem: true,
                extraTaskClipId: '   ',
              ),
            ),
          }).call,
        ).load('zz'),
      );

      final codes = badSemantics.issues.map((i) => i.code).toSet();
      expect(codes, {
        'invalid_kind',
        'invalid_stage',
        'language_mismatch',
        'duplicate_id',
        'invalid_clip_id',
      });
    });

    test('validates scripts and manifest cross-reference errors', () async {
      final mismatch = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
            'zz/level_check_form1_scripts.json': jsonEncode(
              _sampleScriptsJson(
                testId: 'wrong_test',
                languageCode: 'yy',
                clips: [
                  {'clipId': 'clip_l1', 'taskId': 'no_such_task'},
                  {'clipId': 'clip_l2', 'taskId': 'listening_t1'},
                ],
              ),
            ),
          }).call,
        ).load('zz'),
      );
      expect(mismatch.issues.map((i) => i.code).toSet(), {
        'test_id_mismatch',
        'language_mismatch',
        'unknown_task_id',
        'task_clip_mismatch',
        'missing_listening_clip',
      });

      final dupSoundTest = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
            'zz/level_check_form1_scripts.json': jsonEncode(
              _sampleScriptsJson(
                clips: [
                  {'clipId': 'st_one', 'level': 'sound_test'},
                  {'clipId': 'st_two', 'level': 'sound_test'},
                  {'clipId': 'clip_l1', 'taskId': 'listening_t1'},
                  {'clipId': 'clip_l2', 'taskId': 'listening_t2'},
                ],
              ),
            ),
          }).call,
        ).load('zz'),
      );
      expect(
        dupSoundTest.issues.map((i) => i.code),
        contains('duplicate_sound_test'),
      );

      final badScriptsShape = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
            'zz/level_check_form1_scripts.json': jsonEncode({
              'clips': 'not_a_list',
            }),
          }).call,
        ).load('zz'),
      );
      expect(badScriptsShape.issues.map((i) => i.code), ['invalid_scripts']);

      final badManifestBounds = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
            'zz/audio_manifest.json': jsonEncode([
              {
                'clipId': 'clip_l1',
                'path': 'audio/l1.mp3',
                'startMs': 500,
                'endMs': 200,
              },
              {'clipId': 'clip_l2', 'recorded': true},
            ]),
          }).call,
        ).load('zz'),
      );
      expect(badManifestBounds.issues.map((i) => i.code).toSet(), {
        'invalid_audio_manifest',
        'missing_listening_clip',
      });
    });

    test(
      'supports value equality, hashCode, toString, and immutability',
      () async {
        final files = Files({
          'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
          'zz/level_check_form1_scripts.json': jsonEncode(_sampleScriptsJson()),
          'zz/audio_manifest.json': jsonEncode({
            'clips': [
              {
                'clipId': 'clip_sound_test',
                'path': 'audio/st.mp3',
                'durationMs': 3000,
                'metadata': {
                  'nested': {'a': 1},
                },
              },
              {'clipId': 'clip_l1', 'path': 'audio/l1.mp3', 'endMs': 45000},
              {
                'clipId': 'clip_l2',
                'path': 'audio/l2.mp3',
                'durationMs': 60000,
              },
            ],
          }),
        });

        final a = await LevelCheckLoader(files.call).load('zz');
        final b = await LevelCheckLoader(files.call).load('zz');

        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a.toString(), contains('check_sample_form1'));

        final clipA = a.clip('clip_sound_test')!;
        final clipB = b.clip('clip_sound_test')!;
        expect(clipA, clipB);
        expect(clipA.hashCode, clipB.hashCode);
        expect(
          clipA.toString(),
          'CheckAudioClip(clip_sound_test, recorded: true)',
        );

        expect(() => a.requiredClipIds.add('x'), throwsUnsupportedError);
        expect(() => a.missingRecordedClipIds.add('x'), throwsUnsupportedError);
        expect(() => a.clips['x'] = clipA, throwsUnsupportedError);
        expect(() => clipA.metadata['x'] = 1, throwsUnsupportedError);
        expect(
          () => (clipA.metadata['nested'] as Map)['a'] = 2,
          throwsUnsupportedError,
        );

        const issue = LevelCheckValidationIssue(
          code: 'c',
          path: 'p',
          message: 'm',
        );
        expect(issue.toString(), '[c] p: m');
        expect(
          LevelCheckValidationException('zz', const [issue]).toString(),
          'LevelCheckValidationException(zz): [c] p: m',
        );
      },
    );

    test(
      'requires explicit usable timing (endMs > startMs) on recorded clips',
      () async {
        final missingTiming = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
              'zz/level_check_form1_scripts.json': jsonEncode(
                _sampleScriptsJson(),
              ),
              'zz/audio_manifest.json': jsonEncode({
                'clips': [
                  {
                    'clipId': 'clip_sound_test',
                    'path': 'audio/st.mp3',
                    'durationMs': 2500,
                  },
                  {'clipId': 'clip_l1', 'path': 'audio/l1.mp3'},
                  {'clipId': 'clip_l2', 'path': 'audio/l2.mp3', 'endMs': 5000},
                ],
              }),
            }).call,
          ).load('zz'),
        );
        expect(missingTiming.issues.map((i) => i.code), [
          'invalid_audio_manifest',
        ]);

        final zeroDuration = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
              'zz/level_check_form1_scripts.json': jsonEncode(
                _sampleScriptsJson(),
              ),
              'zz/audio_manifest.json': jsonEncode({
                'clips': [
                  {
                    'clipId': 'clip_sound_test',
                    'isSoundTest': true,
                    'path': 'audio/st.mp3',
                    'durationMs': 0,
                  },
                  {
                    'clipId': 'clip_l1',
                    'path': 'audio/l1.mp3',
                    'durationMs': 5000,
                  },
                  {'clipId': 'clip_l2', 'path': 'audio/l2.mp3', 'endMs': 5000},
                ],
              }),
            }).call,
          ).load('zz'),
        );
        expect(zeroDuration.issues.map((i) => i.code), [
          'invalid_audio_manifest',
        ]);

        final equalEndAndStart = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
              'zz/level_check_form1_scripts.json': jsonEncode(
                _sampleScriptsJson(),
              ),
              'zz/audio_manifest.json': jsonEncode({
                'clips': [
                  {
                    'clipId': 'clip_sound_test',
                    'isSoundTest': true,
                    'path': 'audio/st.mp3',
                    'durationMs': 2500,
                  },
                  {
                    'clipId': 'clip_l1',
                    'path': 'audio/l1.mp3',
                    'startMs': 250,
                    'endMs': 250,
                  },
                  {'clipId': 'clip_l2', 'path': 'audio/l2.mp3', 'endMs': 5000},
                ],
              }),
            }).call,
          ).load('zz'),
        );
        expect(equalEndAndStart.issues.map((i) => i.code), [
          'invalid_audio_manifest',
        ]);

        final recordedScriptsMissingTiming = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
              'zz/level_check_form1_scripts.json': jsonEncode(
                _sampleScriptsJson(
                  recorded: true,
                  clips: [
                    {
                      'clipId': 'clip_sound_test',
                      'level': 'sound_test',
                      'audioPath': 'audio/st.mp3',
                      'durationMs': 3000,
                    },
                    {
                      'clipId': 'clip_l1',
                      'taskId': 'listening_t1',
                      'audioPath': 'audio/l1.mp3',
                      'estimatedDurationSeconds': 45,
                    },
                    {
                      'clipId': 'clip_l2',
                      'taskId': 'listening_t2',
                      'audioPath': 'audio/l2.mp3',
                      'endMs': 12000,
                    },
                  ],
                ),
              ),
            }).call,
          ).load('zz'),
        );
        expect(recordedScriptsMissingTiming.issues.map((i) => i.code).toSet(), {
          'invalid_scripts',
          'missing_listening_clip',
        });

        final directMissingEnd = CheckAudioClip(
          clipId: 'clip_a',
          audioPath: 'audio/a.mp3',
          estimatedDurationSeconds: 10,
          isRecorded: true,
        );
        expect(directMissingEnd.toClipInfo(), isNull);

        final directZeroLength = CheckAudioClip(
          clipId: 'clip_b',
          audioPath: 'audio/b.mp3',
          startMs: 100,
          endMs: 100,
          isRecorded: true,
        );
        expect(directZeroLength.toClipInfo(), isNull);

        final directPlayable = CheckAudioClip(
          clipId: 'clip_c',
          audioPath: '/audio/c.mp3',
          startMs: 50,
          endMs: 1550,
          isRecorded: true,
        );
        final joinedInfo = directPlayable.toClipInfo(
          urlPrefix: 'content/check/zz/',
        )!;
        expect(joinedInfo.startMs, 50);
        expect(joinedInfo.endMs, 1550);
        expect(joinedInfo.url, 'content/check/zz/audio/c.mp3');

        final testObj = CheckTest.fromJson(
          _sampleTestJson(requiresAudioCheck: false),
        );
        final unreadyLoaded = LoadedLevelCheck(
          languageCode: 'zz',
          form: 'form1',
          test: testObj,
          clips: {'clip_a': directMissingEnd},
          requiredClipIds: const ['clip_a'],
        );
        expect(unreadyLoaded.allListeningAudioRecorded, isFalse);
      },
    );

    test('rejects unsafe audio paths in audio manifest and scripts', () async {
      for (final unsafePath in [
        'https://evil.example/a.mp3',
        '/abs/a.mp3',
        '../escape.mp3',
      ]) {
        final failure = await _expectValidationFailure(
          LevelCheckLoader(
            Files({
              'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
              'zz/level_check_form1_scripts.json': jsonEncode(
                _sampleScriptsJson(),
              ),
              'zz/audio_manifest.json': jsonEncode({
                'clips': [
                  {
                    'clipId': 'clip_sound_test',
                    'isSoundTest': true,
                    'path': 'audio/st.mp3',
                    'durationMs': 2500,
                  },
                  {'clipId': 'clip_l1', 'path': unsafePath, 'durationMs': 5000},
                  {
                    'clipId': 'clip_l2',
                    'path': 'audio/l2.mp3',
                    'durationMs': 5000,
                  },
                ],
              }),
            }).call,
          ).load('zz'),
        );
        expect(failure.issues.map((i) => i.code), [
          'invalid_audio_manifest',
        ], reason: 'Expected invalid_audio_manifest for $unsafePath');
      }

      final unsafeScriptsPath = await _expectValidationFailure(
        LevelCheckLoader(
          Files({
            'zz/level_check_form1.json': jsonEncode(_sampleTestJson()),
            'zz/level_check_form1_scripts.json': jsonEncode(
              _sampleScriptsJson(
                clips: [
                  {
                    'clipId': 'clip_sound_test',
                    'level': 'sound_test',
                    'audioPath': '../escape.mp3',
                  },
                  {'clipId': 'clip_l1', 'taskId': 'listening_t1'},
                  {'clipId': 'clip_l2', 'taskId': 'listening_t2'},
                ],
              ),
            ),
          }).call,
        ).load('zz'),
      );
      expect(unsafeScriptsPath.issues.map((i) => i.code), ['invalid_scripts']);
    });
  });
}
