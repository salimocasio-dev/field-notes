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

    test(
      'no recordings yet: reading and writing only, no sound test',
      () async {
        final asked = <String>[];
        final c = await loadCheckContent((path) {
          asked.add(path);
          return fetch(path);
        }, 'es');
        expect(skills(c.levelCheck!), [CheckSkill.reading, CheckSkill.writing]);
        expect(skills(c.stageExams[CheckLevel.a1]!), [
          CheckSkill.reading,
          CheckSkill.writing,
        ]);
        expect(c.stageExams.keys, [CheckLevel.a1]);
        expect(c.clips, isEmpty);
        expect(c.soundTestClipId, isNull);
        expect(c.stageExamSoundTestClipId, isNull);
        expect(asked.every((p) => p.startsWith('check/es/')), isTrue);
        expect(asked.every((p) => p.endsWith('.json')), isTrue);
      },
    );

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
