import 'dart:io';

import 'exam_support.dart';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('writing', () {
    final before = {CheckSkill.reading, CheckSkill.listening};

    testWidgets('the form, live counts, accents that keep the focus', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      expect(find.text('A1 EXAM · WRITING'), findsOneWidget);
      expect(find.text('Cooking classes at the plaza school'), findsOneWidget);
      for (final id in ['w1-f1', 'w1-a1']) {
        final field = tester.widget<TextField>(key('exam-input-$id'));
        expect(field.autocorrect, isFalse);
        expect(field.enableSuggestions, isFalse);
      }
      // two short fields to a row
      expect(
        tester.getTopLeft(key('exam-input-w1-f1')).dy,
        tester.getTopLeft(key('exam-input-w1-f2')).dy,
      );
      await tester.ensureVisible(key('exam-input-w1-a1'));
      await tester.enterText(key('exam-input-w1-a1'), 'I like rice and beans');
      await tester.pump();
      expect(find.text('5 words'), findsOneWidget);
      expect(find.text('5 to 10 words'), findsWidgets);
      expect(
        rig.store
            .session(rig.test.id)!
            .paper(CheckSkill.writing)
            .answers['w1-a1'],
        'I like rice and beans',
      );
      await tester.ensureVisible(key('exam-input-w1-a2'));
      await tester.tap(key('exam-input-w1-a2'));
      await tester.pump();
      await tester.tap(key('writing-accent-á'));
      await tester.pump();
      expect(
        tester.widget<TextField>(key('exam-input-w1-a2')).controller!.text,
        'á',
      );
      expect(
        tester.widget<TextField>(key('exam-input-w1-a2')).focusNode!.hasFocus,
        isTrue,
      );
    });

    testWidgets('the message task, then Finish paper asks with the counts', (
      tester,
    ) async {
      final rig = Rig();
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      expect(find.text('Task 2 of 2'), findsOneWidget);
      expect(find.text('ask which drink Tito wants'), findsOneWidget);
      await tester.enterText(key('exam-input-w2-q1'), 'one two three');
      await tester.pump();
      expect(find.text('3 words'), findsOneWidget);
      expect(find.text('30 to 40 words'), findsOneWidget);
      await tap(tester, 'exam-back');
      expect(find.text('Task 1 of 2'), findsOneWidget);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-next');
      expect(find.text('Finish Writing?'), findsOneWidget);
      expect(find.textContaining('Task 2: 3 words.'), findsOneWidget);
      await tap(tester, 'exam-finish-confirm');
      expect(find.text('Writing is finished.'), findsOneWidget);
      expect(find.text('Next paper: Speaking'), findsOneWidget);
      expect(find.textContaining('questions'), findsNothing);
    });
  });

  group('speaking', () {
    testWidgets('no microphone: a screen, and the other papers are kept', (
      tester,
    ) async {
      final speech = FakeSpeechListener(results: ['hello'], isAvailable: false);
      final rig = Rig(speech: speech);
      await openSpeaking(tester, rig);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(ExamWording.micNeededBody), findsOneWidget);
      expect(find.text('Check microphone again'), findsOneWidget);
      expect(find.text('Back to the exam page'), findsOneWidget);
      expect(key('exam-prep'), findsNothing);
      speech.isAvailable = true;
      await tap(tester, 'exam-mic-retry');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Sound and recording test'), findsWidgets);
      await tap(tester, 'exam-mic-continue');
      expect(find.text('Prepare tasks 1 and 2'), findsOneWidget);
    });

    testWidgets('prepare: cards, three points, notes, then Start speaking', (
      tester,
    ) async {
      final rig = Rig(speech: speechScript([]));
      await openSpeaking(tester, rig);
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, 'exam-mic-continue');
      expect(find.text('10:00'), findsOneWidget);
      expect(
        find.textContaining('You have 10 minutes to prepare tasks 1 and 2.'),
        findsOneWidget,
      );
      expect(find.textContaining('Task 3 is not prepared.'), findsOneWidget);
      expect(
        find.text('Choose three options for task 2 first.'),
        findsOneWidget,
      );
      expect(
        tester.widget<NochePrimaryButton>(key('exam-start-speaking')).onPressed,
        isNull,
      );
      await tap(tester, 'exam-card-s2c2');
      await tap(tester, 'exam-point-0');
      await tap(tester, 'exam-point-1');
      expect(find.text('2 of 3 chosen'), findsOneWidget);
      expect(
        find.text('Choose three options for task 2 first.'),
        findsOneWidget,
      );
      await tap(tester, 'exam-point-4');
      expect(find.text('3 of 3 chosen'), findsOneWidget);
      expect(find.text('Choose three options for task 2 first.'), findsNothing);
      await tester.enterText(key('exam-notes'), 'my notes');
      expect(
        rig.store.session(rig.test.id)!.paper(CheckSkill.speaking).notes,
        'my notes',
      );
      expect(
        tester.widget<NochePrimaryButton>(key('exam-start-speaking')).onPressed,
        isNotNull,
      );
    });

    testWidgets('when the preparation ends, choices are filled and it starts', (
      tester,
    ) async {
      final rig = Rig(speech: speechScript([]));
      await openSpeaking(tester, rig);
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, 'exam-mic-continue');
      await secs(tester, rig, 599);
      expect(key('exam-prep'), findsOneWidget);
      await secs(tester, rig, 1);
      expect(key('exam-talk'), findsOneWidget);
      final s = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
      expect(s.choices['s2'], 's2c1');
      expect(s.options['s2'], [0, 1, 2]);
      expect(s.startedAtMs, rig.clock.nowMs());
    });

    testWidgets('the talk: no finish button, the examiner moves on', (
      tester,
    ) async {
      final rig = Rig(
        speech: speechScript([
          'hello I am Elena and I live in Ponce',
          'I like rice',
          'my father cooks',
          'what food do you like',
        ]),
      );
      await startTalk(tester, rig, card: 1);
      expect(find.text('A1 EXAM · SPEAKING'), findsOneWidget);
      expect(find.text('Task 1 of 3'), findsOneWidget);
      expect(find.text('Listening to you'), findsOneWidget);
      expect(find.text('Talk about yourself.'), findsOneWidget);
      expect(find.byType(NochePrimaryButton), findsNothing);
      expect(find.byType(NocheOutlineButton), findsNothing);
      expect(
        find.textContaining(
          RegExp('finish|said it|done', caseSensitive: false),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text('Task 2 of 3'), findsOneWidget);
      expect(find.text('Card 2: my weekend'), findsOneWidget);
      expect(find.text('when you get up on Saturday'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text('Task 3 of 3'), findsOneWidget);
      // the chosen card picks the examiner's passage
      expect(rig.clips.played, ['fake-exam-s3-2']);
      expect(find.text(ExamWording.questionsAreHeard), findsOneWidget);
      expect(find.text('Do you like the park?'), findsNothing);
      await untilEnd(tester);
      expect(find.text('Speaking is finished.'), findsOneWidget);
      expect(find.text('See your result'), findsOneWidget);
      final saved = rig.store.session(rig.test.id) ?? rig.store.results;
      expect(saved, isNotNull);
    });

    testWidgets('a clip that does not play shows the questions in writing', (
      tester,
    ) async {
      final rig = Rig(
        speech: speechScript(['hello I am Elena', 'I like rice', '']),
      );
      rig.clips.failing = {'fake-exam-s3-1'};
      await startTalk(tester, rig);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Task 3 of 3'), findsOneWidget);
      expect(find.text(ExamWording.recordingDidNotPlay), findsOneWidget);
      expect(find.text('Who cooks at your house?'), findsOneWidget);
      expect(find.text('What drink do you like?'), findsOneWidget);
    });

    testWidgets(
      'a microphone that fails mid-talk shows the screen, Check again resumes',
      (tester) async {
        final speech = FakeSpeechListener.scripted([
          SpeechResult(alternatives: ['hello']),
          SpeechResult(error: 'not-allowed'),
        ], instant: true);
        final rig = Rig(speech: speech);
        await startTalk(tester, rig);
        await tester.pump(const Duration(milliseconds: 100));
        expect(key('exam-mic-out'), findsOneWidget);
        await secs(tester, rig, 30);
        expect(find.text('Check microphone again'), findsOneWidget);
        expect(find.text('9:30'), findsOneWidget);
        await tap(tester, 'exam-mic-retry', wait: Duration.zero);
        await tester.pump(const Duration(milliseconds: 100));
        expect(key('exam-talk'), findsOneWidget);
        expect(find.text('Task 1 of 3'), findsOneWidget);
      },
    );

    testWidgets('the examiner can be heard once more while nothing is heard', (
      tester,
    ) async {
      final rig = Rig(
        speech: speechScript(['hello I am Elena', 'I like rice']),
      );
      await startTalk(tester, rig);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Task 3 of 3'), findsOneWidget);
      expect(rig.clips.played, ['fake-exam-s3-1']);
      expect(key('exam-hear-again'), findsOneWidget);
      await tap(tester, 'exam-hear-again', wait: Duration.zero);
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.clips.played, ['fake-exam-s3-1', 'fake-exam-s3-1']);
      expect(key('exam-hear-again'), findsNothing);
    });

    testWidgets(
      'an answer cut by leaving keeps what was heard and adds to it',
      (tester) async {
        final words = ['hello', 'one two'];
        final speech = RealisticListener(
          (n, limit) => words.isEmpty ? null : words.removeAt(0),
          instant: true,
        );
        final rig = Rig(speech: speech);
        await startTalk(tester, rig);
        await tester.pump(const Duration(milliseconds: 100));
        await tap(
          tester,
          'check-runner-close',
          wait: const Duration(milliseconds: 450),
        );
        await tap(tester, 'exam-leave-confirm', wait: Duration.zero);
        final cut = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
        expect(cut.answers['s1-q1'], 'one two');
        words.add('three four');
        await start(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Task 1 of 3'), findsOneWidget);
        final more = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
        expect(more.answers['s1-q1'], 'one two three four');
      },
    );

    testWidgets('the last words count when the time of an answer ends', (
      tester,
    ) async {
      final sample = firstSpeakingSample();
      final speech = RealisticListener(
        (n, limit) => n == 0
            ? 'hello'
            : (limit < const Duration(seconds: 10) ? sample : null),
      );
      final rig = Rig(speech: speech);
      await startTalk(tester, rig);
      for (var i = 0; i < 126; i++) {
        await secs(tester, rig, 1);
      }
      // the turn running when the time ended was capped to the time left
      expect(speech.limits.any((l) => l < const Duration(seconds: 10)), isTrue);
      expect(find.text('Task 2 of 3'), findsOneWidget);
      final saved = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
      expect(saved.answers['s1-q1'], sample);
    });

    testWidgets('the last words count when the time of the paper ends', (
      tester,
    ) async {
      final sample = firstSpeakingSample();
      final speech = RealisticListener(
        (n, limit) => limit < const Duration(seconds: 10) ? sample : null,
        instantFirst: false,
      );
      final rig = Rig(speech: speech);
      seedTalk(rig, agoMs: 595000);
      await mount(tester, rig);
      await start(tester);
      for (var i = 0; i < 9; i++) {
        await secs(tester, rig, 1);
      }
      expect(find.text('Time is up.'), findsOneWidget);
      expect(speech.limits.first, const Duration(seconds: 5));
      expect(
        rig.store.latestResult(CheckLevel.a1)!.speaking.points,
        greaterThan(0),
      );
    });

    testWidgets(
      'leaving mid-answer keeps the time spent, only the rest is left',
      (tester) async {
        final rig = Rig(speech: FakeSpeechListener.scripted([], instant: true));
        seedTalk(
          rig,
          taskIndex: 2,
          stepIndex: 1,
          plays: const {'s3c1': 1},
          spentMs: const {'s3-answer': 100000},
        );
        await mount(tester, rig);
        await start(tester);
        expect(find.text('0:00 · up to 2:20'), findsOneWidget);
        await secs(tester, rig, 30);
        await leave(tester);
        final cut = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
        expect(cut.spentMs['s3-ask'], 30000);
        await start(tester);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('0:30 · up to 2:20'), findsOneWidget);
        await secs(tester, rig, 100);
        expect(find.text('Speaking is finished.'), findsNothing);
        await secs(tester, rig, 11);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Speaking is finished.'), findsOneWidget);
      },
    );

    testWidgets('leaving stops the examiner recording', (tester) async {
      final rig = Rig(speech: FakeSpeechListener.scripted([], instant: true));
      seedTalk(rig, taskIndex: 2);
      await mount(tester, rig);
      await start(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.clips.played, ['fake-exam-s3-1']);
      final stops = rig.clips.stops;
      await leave(tester);
      expect(rig.clips.stops, greaterThan(stops));
    });

    testWidgets('nothing heard: the answer never ends by quiet', (
      tester,
    ) async {
      final rig = Rig(speech: speechScript([]));
      await startTalk(tester, rig);
      await secs(tester, rig, 60);
      expect(find.text('Task 1 of 3'), findsOneWidget);
      expect(find.text(ExamWording.nothingHeardYet), findsOneWidget);
      // at the end of the time for the answer, the examiner goes on
      await secs(tester, rig, 61);
      expect(find.text('Task 2 of 3'), findsOneWidget);
    });

    testWidgets('eight seconds of quiet by the clock end an answer', (
      tester,
    ) async {
      final clock = FakeClock();
      final said = ['hello', 'I talk about me'];
      final speech = RealisticListener(
        (n, limit) => n < said.length ? said[n] : null,
        instant: true,
        // each quiet turn lasts four seconds on the exam's clock
        onTurn: (n, words) {
          if (words == null) clock.advance(const Duration(seconds: 4));
        },
      );
      final rig = Rig(speech: speech, clock: clock);
      await startTalk(tester, rig);
      expect(find.text('Task 1 of 3'), findsOneWidget);
      for (
        var i = 0;
        i < 30 && find.text('Task 2 of 3').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Task 2 of 3'), findsOneWidget);
      // the mic test, the words, then two quiet turns of four seconds
      expect(speech.calls, lessThanOrEqualTo(5));
    });

    testWidgets('the last answer ending closes an open leave sheet', (
      tester,
    ) async {
      final rig = fullRig();
      await startTalk(tester, rig);
      await tap(
        tester,
        'check-runner-close',
        wait: const Duration(milliseconds: 450),
      );
      expect(find.text('Leave the exam?'), findsOneWidget);
      await untilEnd(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Leave the exam?'), findsNothing);
      expect(find.text('Speaking is finished.'), findsOneWidget);
    });

    testWidgets('the time of the paper ends it, and speech heard counts', (
      tester,
    ) async {
      final rig = Rig(
        speech: speechScript(['hello I am Elena and I live in Ponce']),
      );
      await startTalk(tester, rig);
      await tester.pump(const Duration(seconds: 3));
      await secs(tester, rig, 600);
      expect(find.text('Time is up.'), findsOneWidget);
      expect(
        find.text(
          'The 10 minutes for Speaking are over. What you answered counts.',
        ),
        findsOneWidget,
      );
      final results = rig.store.results;
      expect(results, hasLength(1));
      expect(results.single.speaking.points, greaterThan(0));
    });
  });

  group('passing and not yet', () {
    for (final plain in [false, true]) {
      testWidgets(
        'a pass opens A2 (${plain ? 'plain progress store' : 'with exam results'})',
        (tester) async {
          final progress = plain ? FakeProgressStore() : ExamProgressStore();
          final rig = fullRig(progress: progress);
          await mount(tester, rig);
          await playAll(tester, rig);
          expect(find.text('You passed the A1 exam.'), findsOneWidget);
          expect(
            find.text('A2 is open. Time to move into your own place.'),
            findsOneWidget,
          );
          expect(find.text('A1 EXAM · PASSED'), findsOneWidget);
          expect(progress.a1Done, isTrue);
          expect(progress.cefrLevel, 'A2');
          expect(rig.store.results, hasLength(1));
          if (!plain) {
            expect((progress as ExamProgressStore).saved, hasLength(1));
          }
          expect(rig.storage.values['stage_exam_session_${rig.test.id}'], '');
          await tap(tester, 'exam-result-points');
          expect(find.text('Your points'), findsOneWidget);
          expect(
            find.text('Both groups are at 30 or more, so you passed.'),
            findsOneWidget,
          );
          expect(find.text(' of 50'), findsNWidgets(2));
          await tap(tester, 'exam-points-primary');
          expect(rig.nav.last, const TabRoute('town'));
          await unmount(tester);
          await mount(tester, rig);
          expect(find.text('See your result'), findsOneWidget);
        },
      );
    }

    testWidgets('not yet names the group, by how much, and what to practise', (
      tester,
    ) async {
      final progress = ExamProgressStore();
      final rig = fullRig(progress: progress);
      await mount(tester, rig);
      await playAll(tester, rig, reading: 4);
      expect(find.text('Not yet'), findsOneWidget);
      expect(
        find.text(
          'Reading + Writing got 29 of 50. The line is 30, so you are 1 point short.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Listening + Speaking passed, but both groups must pass in the same sitting.',
        ),
        findsOneWidget,
      );
      expect(find.text('4 points under'), findsNothing);
      expect(find.text('1 point under'), findsOneWidget);
      expect(find.text('Passed, 20 over'), findsOneWidget);
      expect(find.text('You can take it again in 7 days.'), findsOneWidget);
      expect(progress.a1Done, isFalse);
      expect(progress.cefrLevel, 'A1');
      expect(progress.saved, hasLength(1));
      // Reading is the weakest, then Writing
      expect(find.text('Reading: 4 of 25'), findsOneWidget);
      expect(find.text('Writing: 25 of 25'), findsNothing);
      expect(find.text('Listening: 25 of 25'), findsNothing);
      await tap(tester, 'exam-practise-reading');
      expect(rig.nav.last, const TabRoute('library'));
      await tap(tester, 'exam-result-back');
      expect(find.text('Not open yet'), findsOneWidget);
      expect(find.text('You can take it again in 7 days.'), findsOneWidget);
    });

    testWidgets(
      'both groups short: a line for each, practice opens each place',
      (tester) async {
        final progress = ExamProgressStore();
        final rig = fullRig(progress: progress);
        await mount(tester, rig);
        await playAll(tester, rig, reading: 0, listening: 0);
        expect(
          find.text(
            'Reading + Writing got 25 of 50. The line is 30, so you are 5 points short.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Listening + Speaking got 25 of 50. The line is 30, so you are 5 points short.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('both groups must pass'), findsNothing);
        // only the papers under half of the line are listed
        expect(key('exam-practise-speaking'), findsNothing);
        await tap(tester, 'exam-practise-listening');
        expect(rig.nav.last, const TabRoute('library'));
      },
    );

    testWidgets(
      'every paper under half of the line is listed, with its place',
      (tester) async {
        final rig = Rig();
        seedResult(rig, writing: false, speaking: false);
        await mount(tester, rig);
        await tap(tester, 'exam-entrance-last');
        final routes = {
          'reading': const TabRoute('library'),
          'listening': const TabRoute('library'),
          'writing': const ReviewRoute(),
          'speaking': const TabRoute('speak'),
        };
        for (final e in routes.entries) {
          await tap(tester, 'exam-practise-${e.key}');
          expect(rig.nav.last, e.value);
        }
        expect(find.text('Build sentences in Repaso'), findsOneWidget);
      },
    );

    for (final days in [5, 7]) {
      testWidgets('the result says the real time left, day $days', (
        tester,
      ) async {
        final rig = Rig();
        seedResult(rig);
        rig.clock.advance(Duration(days: days));
        await mount(tester, rig);
        await tap(tester, 'exam-entrance-last');
        expect(
          find.text(
            days == 5
                ? 'You can take it again in 2 days.'
                : 'You can take it again now.',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('a new Services with the same stores keeps the open paper', (
      tester,
    ) async {
      final rig = Rig();
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-opt-1');
      final fresh = fakeServices(
        clock: rig.clock,
        nav: rig.nav,
        progress: rig.progress,
        clips: rig.clips,
        speech: rig.speech,
        storage: (_) => rig.storage,
      );
      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(
            stageExams: {CheckLevel.a1: rig.test},
            imageProvider: (_) => MemoryImage(examPng),
          ),
          services: fresh,
          route: const StageExamRoute(CheckLevel.a1),
        ),
      );
      await tester.pump();
      expect(find.text('QUESTION 1 OF 5'), findsOneWidget);
      final reading = rig.test.paperFor(CheckSkill.reading)!;
      var pages = 0;
      for (final task in reading.tasks) {
        pages += task.items.length;
      }
      for (var i = 0; i < pages - 2; i++) {
        await tap(tester, 'exam-next');
        if (key('exam-next-task-confirm').evaluate().isNotEmpty) {
          await tap(tester, 'exam-next-task-confirm');
        }
      }
      await tap(tester, 'exam-next');
      await tap(tester, 'exam-finish-confirm');
      expect(find.text('You answered 1 of 25 questions.'), findsOneWidget);
      expect(find.text('Next paper: Listening'), findsOneWidget);
      await tap(tester, 'exam-end-rest');
      expect(find.text('Continue: Listening'), findsOneWidget);
    });

    testWidgets('exactly seven days opens the retake', (tester) async {
      final rig = Rig();
      seedResult(rig);
      rig.clock.advance(
        const Duration(days: 7) - const Duration(milliseconds: 1),
      );
      await mount(tester, rig);
      expect(find.text('Not open yet'), findsOneWidget);
      await unmount(tester);
      rig.clock.advance(const Duration(milliseconds: 1));
      await mount(tester, rig);
      expect(find.text('Start: Reading'), findsOneWidget);
    });
  });

  group('the real A1 form', () {
    testWidgets('opens every page of every paper at 360 x 640', (tester) async {
      final real = loadRealStageExam();
      final rig = fullRig(exam: real);
      await mount(tester, rig);
      await playAll(
        tester,
        rig,
        onPage: () => inView(tester, ['exam-back', 'exam-next', 'exam-dock']),
      );
      expect(find.text('You passed the A1 exam.'), findsOneWidget);
      final result = rig.store.latestResult(CheckLevel.a1)!;
      expect(result.reading.points, 25);
      expect(result.listening.points, 25);
      expect(result.writing.points, greaterThanOrEqualTo(20));
      expect(result.speaking.points, greaterThanOrEqualTo(20));
    });
  });

  test('the word the exam replaced is nowhere in lib/ or tool/', () {
    final word = RegExp(r'\bfort\b', caseSensitive: false);
    for (final dir in ['lib', 'tool']) {
      for (final f in Directory(dir).listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          expect(word.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
        }
      }
    }
  });
}
