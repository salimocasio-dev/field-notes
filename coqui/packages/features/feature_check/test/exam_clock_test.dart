import 'exam_support.dart';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/ui/exam_result_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/fake_stage_exam.dart';

void main() {
  group('time ends', () {
    testWidgets('reading ends by itself, answers count, an open sheet closes', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-1');
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-2');
      await secs(tester, rig, 600);
      expect(find.text('34:00'), findsNothing);
      expect(find.text('35:00'), findsOneWidget);
      await tap(tester, 'check-runner-close');
      expect(find.text('Leave the exam?'), findsOneWidget);
      await secs(tester, rig, 2100);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Leave the exam?'), findsNothing);
      expect(find.text('Time is up.'), findsOneWidget);
      expect(
        find.text(
          'The 45 minutes for Reading are over. What you answered counts.',
        ),
        findsOneWidget,
      );
      expect(find.text('You answered 2 of 25 questions.'), findsOneWidget);
      expect(find.text('Next paper: Listening'), findsOneWidget);
    });

    testWidgets('writing ends by itself with what is in the field', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: {CheckSkill.reading, CheckSkill.listening});
      await mount(tester, rig);
      await start(tester);
      await tester.enterText(key('exam-input-w1-f1'), 'Elena');
      await secs(tester, rig, 1499);
      expect(find.text('Time is up.'), findsNothing);
      await secs(tester, rig, 1);
      expect(find.text('Time is up.'), findsOneWidget);
      final s = rig.store.session(rig.test.id)!.paper(CheckSkill.writing);
      expect(s.timedOut, isTrue);
      expect(s.answers['w1-f1'], 'Elena');
    });

    testWidgets('time that ended while away counts as soon as it is opened', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-1');
      await leave(tester);
      expect(find.text('Continue: Reading'), findsOneWidget);
      expect(find.text('45 min left'), findsOneWidget);
      await unmount(tester);
      rig.clock.advance(const Duration(minutes: 50));
      await mount(tester, rig);
      expect(find.text('Time is up'), findsOneWidget);
      await start(tester);
      expect(find.text('Time is up.'), findsOneWidget);
      expect(find.text('You answered 1 of 25 questions.'), findsOneWidget);
    });

    testWidgets(
      'the clock keeps running away, and a clock set back is no help',
      (tester) async {
        final rig = Rig();
        await mount(tester, rig);
        await start(tester);
        await secs(tester, rig, 100);
        expect(find.text('43:20'), findsOneWidget);
        await leave(tester);
        // away for five minutes: the clock ran
        rig.clock.advance(const Duration(minutes: 5));
        await start(tester);
        expect(find.text('38:20'), findsOneWidget);
        await leave(tester);
        await unmount(tester);
        // the phone's clock set back by an hour gives nothing back
        rig.clock.advance(const Duration(hours: -1));
        await mount(tester, rig);
        await start(tester);
        expect(find.text('38:20'), findsOneWidget);
        await secs(tester, rig, 5);
        expect(find.text('38:20'), findsOneWidget);
      },
    );

    testWidgets('speaking: the time ends it even while nothing is heard', (
      tester,
    ) async {
      final rig = Rig(speech: speechScript([]));
      seed(
        rig,
        finished: {
          CheckSkill.reading,
          CheckSkill.listening,
          CheckSkill.writing,
        },
      );
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking', wait: Duration.zero);
      await secs(tester, rig, 600);
      expect(find.text('Time is up.'), findsOneWidget);
      expect(rig.store.latestResult(CheckLevel.a1)!.speaking.points, 0);
    });
  });

  group('the session', () {
    testWidgets('leaving and coming back keeps answers, task and page', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-1');
      await tap(tester, 'exam-next');
      await leave(tester);
      expect(find.text('Continue: Reading'), findsOneWidget);
      for (var round = 0; round < 2; round++) {
        await start(tester);
        expect(find.text('Task 1 of 4'), findsOneWidget);
        expect(find.text('QUESTION 2 OF 5'), findsOneWidget);
        await tap(tester, 'exam-back');
        expect(find.text('QUESTION 1 OF 5'), findsOneWidget);
        await tap(tester, 'exam-next');
        if (round == 0) {
          await unmount(tester);
          await mount(tester, rig);
        }
      }
      final s = rig.store.session(rig.test.id)!.paper(CheckSkill.reading);
      expect(s.answers['r1-q1'], 'b');
      expect(s.taskIndex, 0);
      expect(s.pageIndex, 2);
    });

    testWidgets('a level check in progress is untouched by the exam', (
      tester,
    ) async {
      final progress = ExamProgressStore();
      final inProgress = SkillCheckInProgress(
        skill: CheckSkill.reading,
        testId: 'level',
        taskIndex: 1,
        itemIndex: 2,
        answers: const {'a': 'b'},
        elapsedSeconds: 30,
        startedAtMs: 1,
        updatedAtMs: 2,
      );
      progress.saveSkillCheckInProgress(inProgress);
      final rig = Rig(progress: progress);
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-1');
      await leave(tester);
      expect(progress.skillCheckInProgress(CheckSkill.reading), inProgress);
      expect(progress.inProgress, hasLength(1));
      expect(
        rig.storage.values.keys.every((k) => k.startsWith('stage_exam_')),
        isTrue,
      );
    });
  });

  group('layout at 360 x 640', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets('every screen of the fake, text scale $scale', (
        tester,
      ) async {
        final rig = fullRig();
        await mount(tester, rig, scale: scale);
        inView(tester, ['exam-entrance-primary']);
        await playAll(
          tester,
          rig,
          reading: 4,
          onPage: () => inView(tester, [
            'exam-back',
            'exam-next',
            'exam-dock',
            'exam-writing-dock',
            'exam-talk-dock',
            'exam-start-speaking',
            'check-sound-start',
          ]),
        );
        inView(tester, ['exam-result-back']);
        await tap(tester, 'exam-result-back');
        inView(tester, ['exam-entrance-primary']);
      });
    }

    for (final gone in [700, 1300]) {
      testWidgets(
        'the exam page counts the talk from the end of the prep ($gone s)',
        (tester) async {
          final rig = Rig();
          final now = rig.clock.nowMs();
          seed(
            rig,
            finished: {
              CheckSkill.reading,
              CheckSkill.listening,
              CheckSkill.writing,
            },
            papers: {
              CheckSkill.speaking: ExamPaperSession(
                prepStartedAtMs: now - gone * 1000,
              ),
            },
          );
          await mount(tester, rig);
          expect(
            find.text(gone == 700 ? '9 min left' : 'Time is up'),
            findsOneWidget,
          );
          expect(find.text('0 min left'), findsNothing);
        },
      );
    }

    testWidgets('the last stage has one Back on its points', (tester) async {
      final c2 = buildFakeStageExam(stage: CheckLevel.c2);
      final result = buildStageExamResult(
        c2,
        finishedSession(c2, reading: 25, listening: 25),
        Language.spanish,
        1,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ExamResultScreen(
            result: result,
            nav: FakeNavigator(),
            onBackToExam: () {},
            retakeAtMs: null,
            nowMs: 0,
          ),
        ),
      );
      await tap(tester, 'exam-result-points');
      expect(key('exam-points-primary'), findsOneWidget);
      expect(key('exam-points-back'), findsNothing);
      expect(find.text('Back'), findsOneWidget);
    });

    testWidgets('a pass and its points fit', (tester) async {
      final rig = fullRig();
      await mount(tester, rig, scale: 1.3);
      await playAll(tester, rig);
      inView(tester, ['exam-result-start-next', 'exam-result-points']);
      await tap(tester, 'exam-result-points');
      inView(tester, ['exam-points-primary', 'exam-points-back']);
    });

    testWidgets('writing with a 260 px keyboard up', (tester) async {
      final rig = Rig();
      seed(rig, finished: {CheckSkill.reading, CheckSkill.listening});
      await mount(tester, rig, keyboard: 260, scale: 1.3);
      await start(tester);
      for (final task in rig.test.paperFor(CheckSkill.writing)!.tasks) {
        for (final item in task.scoredItems) {
          await tester.ensureVisible(key('exam-input-${item.id}'));
          await tester.tap(key('exam-input-${item.id}'), warnIfMissed: false);
          await tester.enterText(key('exam-input-${item.id}'), 'word');
          await tester.pump();
          inView(tester, [
            'exam-back',
            'exam-next',
            'exam-input-${item.id}',
          ], height: 640 - 260);
          expect(
            tester.getRect(key('exam-input-${item.id}')).height,
            greaterThan(20),
          );
        }
        await tap(tester, 'exam-next');
      }
    });
  });
}
