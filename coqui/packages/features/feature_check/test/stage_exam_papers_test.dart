import 'exam_support.dart';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/fake_stage_exam.dart';

void main() {
  final exam = buildFakeStageExam();

  group('the exam page', () {
    testWidgets('shows the stage, the papers and the pass rule from the test', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      expect(find.text('A1 exam'), findsOneWidget);
      expect(find.text('Now · A1'), findsOneWidget);
      expect(find.text('Opens · A2'), findsOneWidget);
      expect(find.text('A kid, with Mamá'), findsOneWidget);
      expect(find.text('Your own place'), findsWidgets);
      expect(
        find.text('Pass it and move into your own place.'),
        findsOneWidget,
      );
      expect(find.text('FOUR PAPERS · 25 POINTS EACH'), findsOneWidget);
      expect(find.text('Group 1 · 50 points'), findsOneWidget);
      expect(find.text('Group 2 · 50 points'), findsOneWidget);
      expect(find.text('4 tasks · 25 questions'), findsNWidgets(2));
      expect(find.text('2 tasks'), findsOneWidget);
      expect(find.text('3 tasks'), findsOneWidget);
      expect(find.text('45 min'), findsOneWidget);
      expect(find.text('10 min'), findsOneWidget);
      expect(find.text('+ 10 to prepare'), findsOneWidget);
      expect(find.textContaining('30 of the 50 points'), findsOneWidget);
      expect(find.textContaining('its clock does not stop'), findsOneWidget);
      expect(find.text('Start: Reading'), findsOneWidget);
      expect(
        find.text('Order: Reading, Listening, Writing, Speaking.'),
        findsOneWidget,
      );
      expect(find.text('See your last result'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('back from the exam page is nav.back', (tester) async {
      final rig = Rig();
      await mount(tester, rig);
      await tap(tester, 'exam-entrance-back');
      expect(rig.nav.backs, 1);
    });

    testWidgets('not ready: no test, a missing paper, a paper with no tasks', (
      tester,
    ) async {
      final lacking = CheckTest(
        id: 'x',
        kind: CheckKind.stageExam,
        stage: CheckLevel.a1,
        papers: [exam.paperFor(CheckSkill.reading)!],
      );
      final noTasks = CheckTest(
        id: 'y',
        kind: CheckKind.stageExam,
        stage: CheckLevel.a1,
        papers: [
          for (final p in exam.papers)
            p.skill == CheckSkill.speaking
                ? CheckPaper(
                    id: p.id,
                    skill: p.skill,
                    timeLimitSeconds: 60,
                    maxPoints: 25,
                  )
                : p,
        ],
      );
      for (final t in [null, lacking, noTasks]) {
        final rig = Rig();
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(stageExams: {CheckLevel.a1: ?t}),
            services: rig.services,
            route: const StageExamRoute(CheckLevel.a1),
          ),
        );
        await tester.pump();
        expect(
          find.text('The A1 exam is not ready for this course yet.'),
          findsOneWidget,
        );
        await tap(tester, 'check-unavailable-back');
        expect(rig.nav.backs, 1);
      }
    });

    testWidgets('a result that did not pass closes it for seven days', (
      tester,
    ) async {
      final rig = Rig();
      seedResult(rig, writing: false, speaking: false);
      await mount(tester, rig);
      expect(find.text('Not open yet'), findsOneWidget);
      expect(find.text('You can take it again in 7 days.'), findsOneWidget);
      expect(find.text('See your last result'), findsOneWidget);
      await tester.tap(key('exam-entrance-primary'), warnIfMissed: false);
      await tester.pump();
      expect(key('exam-end-title'), findsNothing);

      await unmount(tester);
      rig.clock.advance(const Duration(days: 6, hours: 23, minutes: 59));
      await mount(tester, rig);
      expect(find.text('You can take it again tomorrow.'), findsOneWidget);

      await unmount(tester);
      rig.clock.advance(const Duration(minutes: 1));
      await mount(tester, rig);
      expect(find.text('Start: Reading'), findsOneWidget);
      expect(find.text('See your last result'), findsOneWidget);
      await tap(tester, 'exam-entrance-last');
      expect(find.text('Not yet'), findsOneWidget);
    });

    testWidgets('a pass shows See your result', (tester) async {
      final rig = Rig();
      seedResult(rig, reading: 25, listening: 25);
      await mount(tester, rig);
      expect(find.text('See your result'), findsOneWidget);
      await tap(tester, 'exam-entrance-primary');
      expect(find.text('You passed the A1 exam.'), findsOneWidget);
    });
  });

  group('reading', () {
    testWidgets('example first, options in the content order, no feedback', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      expect(find.text('A1 EXAM · READING'), findsOneWidget);
      expect(find.text('Task 1 of 4'), findsOneWidget);
      expect(find.text('45:00'), findsOneWidget);
      expect(
        find.text('EXAMPLE · ALREADY ANSWERED · NOT SCORED'),
        findsOneWidget,
      );
      expect(find.text('Answer r1-ex B'), findsOneWidget);
      // the example is not tappable
      await tester.tap(key('exam-opt-0'), warnIfMissed: false);
      await tester.pump();
      expect(
        rig.store.session(exam.id)?.paper(CheckSkill.reading).answers['r1-ex'],
        isNull,
      );
      await tap(tester, 'exam-next');
      expect(find.text('QUESTION 1 OF 5'), findsOneWidget);
      final texts = [
        for (var i = 0; i < 3; i++)
          tester
              .widget<Text>(
                find
                    .descendant(
                      of: key('exam-opt-$i'),
                      matching: find.byType(Text),
                    )
                    .last,
              )
              .data,
      ];
      expect(texts, ['Answer r1-q1 A', 'Answer r1-q1 B', 'Answer r1-q1 C']);
      await tap(tester, 'exam-opt-1');
      expect(
        rig.store.session(exam.id)!.paper(CheckSkill.reading).answers['r1-q1'],
        'b',
      );
      expect(find.textContaining('right'), findsNothing);
      expect(find.textContaining('wrong'), findsNothing);
    });

    testWidgets(
      'match: cards are the passages, letters answer, example marked',
      (tester) async {
        final rig = Rig();
        await mount(tester, rig);
        await start(tester);
        for (var i = 0; i < 6; i++) {
          await tap(tester, 'exam-next');
        }
        expect(find.text('Task 2 of 4'), findsOneWidget);
        expect(find.text('Place A'), findsOneWidget);
        expect(find.text('A. Place A'), findsNothing);
        expect(find.text('A is used in the example.'), findsOneWidget);
        await tap(tester, 'exam-next');
        expect(find.text('QUESTION 1 OF 6'), findsOneWidget);
        // the example letter is disabled
        await tester.tap(key('exam-letter-A'), warnIfMissed: false);
        await tester.pump();
        expect(
          rig.store
              .session(exam.id)
              ?.paper(CheckSkill.reading)
              .answers['r2-q1'],
          isNull,
        );
        await tap(tester, 'exam-card-C');
        expect(
          rig.store
              .session(exam.id)!
              .paper(CheckSkill.reading)
              .answers['r2-q1'],
          'C',
        );
        await tap(tester, 'exam-letter-D');
        expect(
          rig.store
              .session(exam.id)!
              .paper(CheckSkill.reading)
              .answers['r2-q1'],
          'D',
        );
      },
    );

    testWidgets('without going back, Back stops at a task and Next task asks', (
      tester,
    ) async {
      final strict = CheckTest(
        id: 'strict',
        kind: CheckKind.stageExam,
        languageCode: 'en',
        stage: CheckLevel.a1,
        papers: [
          for (final p in exam.papers)
            p.skill == CheckSkill.reading
                ? CheckPaper(
                    id: p.id,
                    skill: p.skill,
                    timeLimitSeconds: p.timeLimitSeconds,
                    maxPoints: 25,
                    tasks: p.tasks,
                  )
                : p,
        ],
      );
      final rig = Rig(exam: strict);
      await mount(tester, rig);
      await start(tester);
      Finder back() =>
          find.descendant(of: key('exam-back'), matching: find.byType(Opacity));
      expect(tester.widget<Opacity>(back()).opacity, 0.5);
      for (var i = 0; i < 5; i++) {
        await tap(tester, 'exam-next');
      }
      expect(find.text('Next task'), findsOneWidget);
      await tap(tester, 'exam-next');
      expect(find.text('Go to the next task?'), findsOneWidget);
      expect(
        find.text("You answered 0 of 5. You can't come back to this task."),
        findsOneWidget,
      );
      await tap(tester, 'exam-next-task-confirm');
      expect(find.text('Task 2 of 4'), findsOneWidget);
      expect(tester.widget<Opacity>(back()).opacity, 0.5);
    });

    testWidgets('finishing asks first and ends the paper', (tester) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      await playObjective(
        tester,
        exam.paperFor(CheckSkill.reading)!,
        correct: 3,
      );
      expect(find.text('Reading is finished.'), findsOneWidget);
      expect(find.text('You answered 3 of 25 questions.'), findsOneWidget);
      expect(
        find.text(
          'Nothing shows right or wrong until the whole exam is finished.',
        ),
        findsOneWidget,
      );
      expect(find.text('Next paper: Listening'), findsOneWidget);
      expect(find.text('Rest, and go on later'), findsOneWidget);
      await tap(tester, 'exam-end-rest');
      expect(find.text('Finished'), findsOneWidget);
      expect(find.text('Continue: Listening'), findsOneWidget);
    });

    testWidgets('the finish sheet says how many were answered', (tester) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      final reading = exam.paperFor(CheckSkill.reading)!;
      for (final task in reading.tasks) {
        for (var i = 0; i < task.items.length; i++) {
          await tap(tester, 'exam-next');
        }
      }
      expect(find.text('Finish Reading?'), findsOneWidget);
      expect(
        find.text(
          "You answered 0 of 25. You can't change your answers after this.",
        ),
        findsOneWidget,
      );
    });
  });

  group('listening', () {
    final reading = {CheckSkill.reading};

    testWidgets('a sound test first, and the clock starts after it', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: reading);
      await mount(tester, rig);
      expect(find.text('Continue: Listening'), findsOneWidget);
      await start(tester);
      expect(find.text('Sound test'), findsWidgets);
      expect(find.text('25:00'), findsOneWidget);
      await secs(tester, rig, 90);
      expect(find.text('25:00'), findsOneWidget);
      await tap(tester, 'check-sound-start');
      await secs(tester, rig, 60);
      expect(find.text('24:00'), findsOneWidget);
    });

    testWidgets('each clip plays exactly twice, one clip for each page', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: reading);
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await secs(tester, rig, 2);
      expect(rig.clips.played, ['fake-exam-l1-ex']);
      await secs(tester, rig, 3);
      expect(rig.clips.played, ['fake-exam-l1-ex', 'fake-exam-l1-ex']);
      await secs(tester, rig, 30);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 2);
      await tap(tester, 'exam-next', wait: Duration.zero);
      await secs(tester, rig, 30);
      expect(playsOf(rig, 'fake-exam-l1-q1'), 2);
      expect(rig.clips.played, hasLength(4));
      // no pause and no replay button
      expect(find.byIcon(Icons.replay), findsNothing);
      expect(find.textContaining('Replay'), findsNothing);
    });

    testWidgets('going away and back never buys a play', (tester) async {
      final rig = Rig();
      seed(rig, finished: reading);
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await secs(tester, rig, 2);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 1);
      await leave(tester);
      expect(find.text('Continue: Listening'), findsOneWidget);
      await start(tester);
      expect(find.text('Sound test'), findsNothing);
      await secs(tester, rig, 3);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 2);
      await leave(tester);
      await start(tester);
      await secs(tester, rig, 30);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 2);
      // a page whose plays are used does not play again when it is come back to
      await tap(tester, 'exam-next', wait: Duration.zero);
      await secs(tester, rig, 30);
      await tap(tester, 'exam-back', wait: Duration.zero);
      await secs(tester, rig, 30);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 2);
      final saved = rig.store.session(rig.test.id)!.paper(CheckSkill.listening);
      expect(saved.plays['l1-ex'], 2);
      expect(saved.plays['l1-q1'], 2);
    });

    testWidgets('a clip that fails to load gives the play back', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: reading);
      await mount(tester, rig);
      rig.clips.failing = {'fake-exam-l1-ex'};
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await secs(tester, rig, 2);
      expect(find.text(CheckWording.audioFailedTitle), findsOneWidget);
      expect(
        rig.store
                .session(rig.test.id)!
                .paper(CheckSkill.listening)
                .plays['l1-ex'] ??
            0,
        0,
      );
      rig.clips.failing = {};
      await tap(tester, 'check-audio-retry', wait: Duration.zero);
      await secs(tester, rig, 2);
      await secs(tester, rig, 3);
      expect(playsOf(rig, 'fake-exam-l1-ex'), 2);
    });

    testWidgets('a clip that fails to play gives that play back', (
      tester,
    ) async {
      final rig = Rig(clips: FlakyClips(1));
      seed(rig, finished: reading);
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await secs(tester, rig, 2);
      expect(find.text(CheckWording.audioFailedTitle), findsOneWidget);
      expect(
        rig.store
            .session(rig.test.id)!
            .paper(CheckSkill.listening)
            .plays['l1-ex'],
        0,
      );
      await tap(tester, 'check-audio-retry', wait: Duration.zero);
      await secs(tester, rig, 6);
      expect(
        rig.store
            .session(rig.test.id)!
            .paper(CheckSkill.listening)
            .plays['l1-ex'],
        2,
      );
    });

    testWidgets('a task clip plays for the task, not for each page', (
      tester,
    ) async {
      final rig = Rig();
      final now = rig.clock.nowMs();
      seed(
        rig,
        finished: reading,
        papers: {
          CheckSkill.listening: ExamPaperSession(
            startedAtMs: now,
            taskIndex: 2,
          ),
        },
      );
      await mount(tester, rig);
      await start(tester);
      await secs(tester, rig, 2);
      await tap(tester, 'exam-next', wait: Duration.zero);
      await tap(tester, 'exam-next', wait: Duration.zero);
      await secs(tester, rig, 3);
      await tap(tester, 'exam-next', wait: Duration.zero);
      await secs(tester, rig, 30);
      expect(rig.clips.played, ['fake-exam-l3', 'fake-exam-l3']);
    });

    testWidgets('the sentences task waits its thirty seconds to read', (
      tester,
    ) async {
      final rig = Rig();
      seed(
        rig,
        finished: reading,
        papers: {
          CheckSkill.listening: ExamPaperSession(
            startedAtMs: rig.clock.nowMs(),
            taskIndex: 3,
          ),
        },
      );
      await mount(tester, rig);
      await start(tester);
      await secs(tester, rig, 29);
      expect(rig.clips.played, isEmpty);
      await secs(tester, rig, 1);
      expect(rig.clips.played, ['fake-exam-l4']);
    });

    testWidgets('a picture that does not load says so, the letter still taps', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: reading);
      await mount(tester, rig, brokenPictures: true);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Picture not loaded'), findsNWidgets(3));
      await tap(tester, 'exam-next', wait: Duration.zero);
      await tap(tester, 'exam-pic-1', wait: Duration.zero);
      final s = rig.store.session(rig.test.id)!.paper(CheckSkill.listening);
      expect(s.answers['l1-q1'], 'b');
    });

    testWidgets('pictures say "Picture A", never the file name', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = Rig();
      seed(rig, finished: reading);
      final paths = <String>[];
      final urls = <String>[];
      await mount(tester, rig, dpr: 2, imagePaths: paths, imageUrls: urls);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      expect(find.bySemanticsLabel('Picture A'), findsOneWidget);
      expect(find.bySemanticsLabel('Picture C'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('word_assets|png')), findsNothing);
      final options = rig.test
          .paperFor(CheckSkill.listening)!
          .tasks
          .first
          .items
          .first
          .options;
      final expectedPaths = options.map((option) => option.picture!).toSet();
      expect(paths.toSet(), expectedPaths);
      expect(urls.toSet(), {
        for (final p in expectedPaths) 'example.test/check/$p',
      });
      final images = tester.widgetList<Image>(find.byType(Image));
      expect(images, hasLength(3));
      // The example answer's thicker border leaves less room for its picture.
      expect(images.map((image) => image.width), unorderedEquals([88, 90, 90]));
      for (final image in images) {
        expect(image.filterQuality, FilterQuality.medium);
        expect(image.isAntiAlias, isTrue);
        expect(image.height, image.width);
      }
      handle.dispose();
    });
  });

  group('fractional widths', () {
    for (final w in [360.0, 392.7, 411.4]) {
      testWidgets('the letter grid keeps 5 in a row at $w', (tester) async {
        final rig = Rig();
        await mount(tester, rig, size: Size(w, 800));
        await start(tester);
        for (var i = 0; i < 7; i++) {
          await tap(tester, 'exam-next');
        }
        final top = tester.getTopLeft(key('exam-letter-A')).dy;
        expect(tester.getTopLeft(key('exam-letter-E')).dy, top);
        expect(tester.getTopLeft(key('exam-letter-F')).dy, greaterThan(top));
      });
    }

    testWidgets('a picture option without a picture shows its text', (
      tester,
    ) async {
      final json = exam.toJson();
      final opt =
          (json['papers'][1]['tasks'][0]['items'][1]['options'] as List).last
              as Map;
      opt
        ..remove('picture')
        ..['text'] = 'no picture here';
      final rig = Rig(exam: CheckTest.fromJson(json));
      seed(rig, finished: {CheckSkill.reading});
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      await tap(tester, 'exam-next', wait: Duration.zero);
      expect(find.text('no picture here'), findsOneWidget);
    });
  });
}
