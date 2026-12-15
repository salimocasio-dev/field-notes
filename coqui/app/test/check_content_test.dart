// The level check's and the stage exam's content as the app hands it to CheckModule: only the papers that can be played
// now, read from the repository's own files, with no audio asked for.
import 'dart:convert';

import 'package:app/src/check_content.dart';
import 'package:app/src/content.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart' show ClipLookup;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

CheckPaper _paper(
  String id,
  CheckSkill skill, {
  bool audioCheck = false,
  List<CheckTask> tasks = const [],
}) => CheckPaper(
  id: id,
  skill: skill,
  timeLimitSeconds: 60,
  maxPoints: 10,
  requiresAudioCheck: audioCheck,
  tasks: tasks,
);

CheckTask _task({
  String? clipId,
  List<CheckPassage> passages = const [],
  List<CheckOption> sharedOptions = const [],
  List<CheckItem> items = const [],
}) => CheckTask(
  id: 't',
  number: 1,
  kind: CheckTaskKind.threeOptions,
  title: 'Task',
  instructions: 'Do it.',
  clipId: clipId,
  passages: passages,
  sharedOptions: sharedOptions,
  items: items,
);

CheckTest _test(List<CheckPaper> papers) =>
    CheckTest(id: 'x', kind: CheckKind.levelCheck, papers: papers);

List<String> _ids(CheckTest t) => [for (final p in t.papers) p.id];

String _read(String path) => repoFile('content/$path');

/// The repository's scripts file [path] with its "recorded" set to [recorded].
String _withRecorded(String path, bool recorded) => jsonEncode({
  ...jsonDecode(_read(path)) as Map<String, dynamic>,
  'recorded': recorded,
});

void main() {
  group('playablePapersOnly', () {
    test('a paper that names a missing clip is dropped, wherever it is', () {
      final places = <CheckTask>[
        _task(clipId: 'gone'),
        _task(
          passages: [CheckPassage(id: 'p', clipId: 'gone')],
        ),
        _task(
          sharedOptions: [CheckOption(id: 'o', clipId: 'gone')],
        ),
        _task(
          items: [
            CheckItem(
              id: 'i',
              prompt: 'q',
              clipId: 'gone',
              answerKey: CheckAnswerKey(),
            ),
          ],
        ),
      ];
      for (final task in places) {
        final out = playablePapersOnly(
          _test([
            _paper('a', CheckSkill.listening, tasks: [task]),
            _paper('b', CheckSkill.reading),
          ]),
          missingClipIds: {'gone'},
          soundTestClipId: null,
        );
        expect(_ids(out), ['b']);
      }
    });

    test('a clip that is not missing keeps its paper', () {
      final out = playablePapersOnly(
        _test([
          _paper('a', CheckSkill.listening, tasks: [_task(clipId: 'here')]),
        ]),
        missingClipIds: {'other'},
        soundTestClipId: null,
      );
      expect(_ids(out), ['a']);
    });

    test('a paper that needs the sound test needs a playable one', () {
      CheckTest make() => _test([
        _paper('a', CheckSkill.listening, audioCheck: true),
        _paper('b', CheckSkill.reading),
      ]);
      expect(
        _ids(
          playablePapersOnly(make(), missingClipIds: {}, soundTestClipId: null),
        ),
        ['b'],
      );
      expect(
        _ids(
          playablePapersOnly(
            make(),
            missingClipIds: {'tone'},
            soundTestClipId: 'tone',
          ),
        ),
        ['b'],
      );
      expect(
        _ids(
          playablePapersOnly(
            make(),
            missingClipIds: {},
            soundTestClipId: 'tone',
          ),
        ),
        ['a', 'b'],
      );
    });

    test('a paper with no clips stays, and the order is kept', () {
      final out = playablePapersOnly(
        _test([
          _paper('w', CheckSkill.writing),
          _paper('x', CheckSkill.listening, tasks: [_task(clipId: 'gone')]),
          _paper('r', CheckSkill.reading),
        ]),
        missingClipIds: {'gone'},
        soundTestClipId: null,
      );
      expect(_ids(out), ['w', 'r']);
      expect(out.id, 'x');
      expect(out.kind, CheckKind.levelCheck);
    });
  });

  group('loadCheckContent, on the repository files', () {
    Future<String> fetch(String path) async => _read(path);

    List<CheckSkill> skills(CheckTest t) => [for (final p in t.papers) p.skill];

    // each test's recordings land on their own: its scripts' `"recorded"` says which of the two it is now
    bool recorded(String scripts) =>
        (jsonDecode(_read(scripts)) as Map<String, dynamic>)['recorded'] ==
        true;

    test('the papers and sound tests follow what is recorded (no recordings: reading and writing only)', () async {
      final levelCheckRecorded = recorded(
        'check/es/level_check_form1_scripts.json',
      );
      final stageExamA1Recorded = recorded(
        'check/es/stage_exam_a1_form1_scripts.json',
      );
      final asked = <String>[];
      final c = await loadCheckContent((path) {
        asked.add(path);
        return fetch(path);
      }, 'es');
      const all = [
        CheckSkill.reading,
        CheckSkill.listening,
        CheckSkill.writing,
        CheckSkill.speaking,
      ];
      const silent = [CheckSkill.reading, CheckSkill.writing];
      expect(c.stageExams.keys, [CheckLevel.a1]);

      if (levelCheckRecorded) {
        expect(skills(c.levelCheck!), all);
        expect(c.clips, isNotEmpty);
        expect(c.soundTestClipId, 'lc_es_sound_test');
      } else {
        expect(skills(c.levelCheck!), silent);
        expect(c.soundTestClipId, isNull);
      }

      if (stageExamA1Recorded) {
        expect(skills(c.stageExams[CheckLevel.a1]!), all);
        expect(c.clips, isNotEmpty);
        expect(c.stageExamSoundTestClipId, isNotNull);
      } else {
        expect(skills(c.stageExams[CheckLevel.a1]!), silent);
        expect(c.stageExamSoundTestClipId, isNull);
      }

      if (!levelCheckRecorded && !stageExamA1Recorded) {
        expect(c.clips, isEmpty);
      }
      expect(asked.every((p) => p.startsWith('check/es/')), isTrue);
      expect(asked.every((p) => p.endsWith('.json')), isTrue);
    });

    test('no split fetch: no check content', () async {
      final c = await loadCheckContent(null, 'es');
      expect(c.levelCheck, isNull);
      expect(c.stageExams, isEmpty);
      expect(c.soundTestClipId, isNull);
      expect(c.stageExamSoundTestClipId, isNull);
    });

    test('a file that fails leaves only its own test out', () async {
      final noExam = await loadCheckContent((path) {
        if (path.contains('stage_exam')) throw StateError('404 $path');
        return fetch(path);
      }, 'es');
      expect(noExam.levelCheck, isNotNull);
      expect(noExam.stageExams, isEmpty);

      final noLevel = await loadCheckContent((path) {
        if (path.contains('level_check_form1.json')) {
          throw StateError('404 $path');
        }
        return fetch(path);
      }, 'es');
      expect(noLevel.levelCheck, isNull);
      expect(noLevel.stageExams.keys, [CheckLevel.a1]);

      final nothing = await loadCheckContent(
        (path) => throw StateError('offline'),
        'es',
      );
      expect(nothing.levelCheck, isNull);
      expect(nothing.stageExams, isEmpty);
    });
  });

  group('the audio manifests are asked for only when there may be one', () {
    const levelScripts = 'check/es/level_check_form1_scripts.json';
    const examScripts = 'check/es/stage_exam_a1_form1_scripts.json';
    const levelManifest = 'check/es/audio_manifest.json';
    const examManifest = 'check/es/stage_exam_a1_form1_audio_manifest.json';

    Future<List<String>> askedWith(String? Function(String path) read) async {
      final asked = <String>[];
      final c = await loadCheckContent((path) async {
        asked.add(path);
        final text = read(path);
        if (text == null) throw StateError('404 $path');
        return text;
      }, 'es');
      expect(c.levelCheck, isNotNull);
      expect(c.stageExams.keys, [CheckLevel.a1]);
      return asked;
    }

    int times(List<String> asked, String path) =>
        asked.where((p) => p == path).length;

    test('no required test files: nothing else is asked for', () async {
      final asked = <String>[];
      final c = await loadCheckContent((path) async {
        asked.add(path);
        throw StateError('404 $path');
      }, 'es');
      expect(c.levelCheck, isNull);
      expect(c.stageExams, isEmpty);
      expect(
        asked,
        unorderedEquals([
          'check/es/level_check_form1.json',
          'check/es/stage_exam_a1_form1.json',
        ]),
      );
    });

    test('a language with no check content asks for no file', () async {
      for (final code in ['fr', 'ar', 'it']) {
        final asked = <String>[];
        final c = await loadCheckContent((path) async {
          asked.add(path);
          return _read(path);
        }, code);
        expect(c.levelCheck, isNull, reason: code);
        expect(c.stageExams, isEmpty, reason: code);
        expect(c.clips, isEmpty, reason: code);
        expect(asked, isEmpty, reason: code);
      }
    });

    test('recorded false: no manifest is asked for', () async {
      final asked = await askedWith(
        (path) => path.endsWith('_scripts.json')
            ? _withRecorded(path, false)
            : _read(path),
      );
      expect(times(asked, levelManifest), 0);
      expect(times(asked, examManifest), 0);
      expect(times(asked, levelScripts), 1);
      expect(times(asked, examScripts), 1);
      expect(asked.toSet().length, asked.length, reason: '$asked');
    });

    test('recorded true: the manifests are asked for, once each', () async {
      final asked = await askedWith((path) {
        if (path == levelManifest || path == examManifest) return null;
        return path.endsWith('_scripts.json')
            ? _withRecorded(path, true)
            : _read(path);
      });
      expect(times(asked, levelManifest), 1);
      expect(times(asked, examManifest), 1);
      expect(times(asked, levelScripts), 1);
      expect(times(asked, examScripts), 1);
    });

    test('no scripts file: the manifests are asked for', () async {
      final asked = await askedWith((path) {
        if (path.endsWith('_scripts.json') ||
            path.endsWith('audio_manifest.json')) {
          return null;
        }
        return _read(path);
      });
      expect(times(asked, levelManifest), 1);
      expect(times(asked, examManifest), 1);
    });

    test('scripts that do not say: the manifests are asked for', () async {
      for (final scripts in ['{', '[]', '{}']) {
        final asked = <String>[];
        await loadCheckContent((path) async {
          asked.add(path);
          if (path.endsWith('_scripts.json')) return scripts;
          if (path.endsWith('audio_manifest.json')) {
            throw StateError('404 $path');
          }
          return _read(path);
        }, 'es');
        expect(times(asked, levelManifest), 1, reason: scripts);
        expect(times(asked, examManifest), 1, reason: scripts);
      }
    });
  });

  group('recorded check clips reach the app\'s clip player', () {
    const prefix = '../content/check/es/';
    Future<String> repoFetch(String path) async => _read(path);

    /// Every clip the level check needs, the sound test included: what a full audio manifest would name.
    Future<(LoadedLevelCheck, List<String>)> needed() async {
      final r = await LevelCheckLoader(repoFetch, basePath: 'check').load('es');
      return (r, {...r.requiredClipIds, ?r.soundTestClipId}.toList()..sort());
    }

    Future<CheckContent> loadWithManifest(List<String> ids) async {
      final manifest = jsonEncode({
        'testId': 'siele_es_form1',
        'languageCode': 'es',
        'recorded': true,
        'clips': [
          for (final (i, id) in ids.indexed)
            {
              'clipId': id,
              'audioPath': 'audio/$id.mp3',
              'startMs': i * 1000,
              'endMs': i * 1000 + 800,
            },
        ],
      });
      return loadCheckContent((path) async {
        if (path == 'check/es/audio_manifest.json') return manifest;
        // the repository's scripts still say "recorded": false, which leaves
        // the manifest unasked: these are the recorded ones
        if (path == 'check/es/level_check_form1_scripts.json') {
          return _withRecorded(path, true);
        }
        return _read(path);
      }, 'es');
    }

    test(
      'a recorded listening clip is kept with a url in the check folder',
      () async {
        final (r, ids) = await needed();
        expect(ids.length, greaterThan(1));
        final c = await loadWithManifest(ids);
        final skills = [for (final p in c.levelCheck!.papers) p.skill];
        expect(skills, contains(CheckSkill.listening));

        final id = r.test
            .paperFor(CheckSkill.listening)!
            .tasks
            .map((t) => t.clipId)
            .whereType<String>()
            .firstWhere(ids.contains);
        final i = ids.indexOf(id);
        final info = courseThenCheckClips((_) => null, c)(id)!;
        expect(info.startMs, i * 1000);
        expect(info.endMs, i * 1000 + 800);
        expect(info.url, '${checkClipUrlPrefix('es')}audio/$id.mp3');

        ClipLookup? captured;
        ScopedClipPlayer(
          scope: 'es',
          clipInfo: courseThenCheckClips((_) => null, c),
          create: (lookup) {
            captured = lookup;
            return FakeClipPlayer();
          },
        );
        expect(captured!('es::$id')!.url, info.url);
        expect(captured!('fr::$id'), isNull);

        final appBase = Uri.parse('https://example.org/field-notes/app/');
        expect(
          contentBaseOf(appBase).resolve(info.url),
          splitContentBaseOf(appBase).resolve('check/es/audio/$id.mp3'),
        );
        expect(checkClipUrlPrefix('es'), prefix);
      },
    );

    test('the course clip wins over a check clip of the same id', () async {
      final (_, ids) = await needed();
      final c = await loadWithManifest(ids);
      final mine = ClipInfo(
        id: ids.first,
        who: 'x',
        text: 't',
        startMs: 5,
        endMs: 6,
        url: 'course.mp3',
      );
      final look = courseThenCheckClips(
        (id) => id == ids.first ? mine : null,
        c,
      );
      expect(look(ids.first), same(mine));
      expect(look(ids.last)?.url, startsWith(prefix));
      expect(look('unknown'), isNull);
    });
  });
}
