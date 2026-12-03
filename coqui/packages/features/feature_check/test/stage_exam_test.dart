import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/fake_stage_exam.dart';
import 'exam_support.dart';

final Uint8List _png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);

/// A clip player whose first plays fail.
class _FlakyClips extends FakeClipPlayer {
  _FlakyClips(this.failFirst);
  int failFirst;
  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    played.add(clipId);
    if (failFirst > 0) {
      failFirst--;
      return false;
    }
    return true;
  }
}

/// A listener whose turns of quiet last [quiet] on the exam's clock.
class _SlowQuiet implements SpeechListener {
  _SlowQuiet(this.clock, this.words, this.quiet);
  final FakeClock clock;
  final List<String> words;
  final Duration quiet;
  int turns = 0;
  @override
  Future<bool> available() async => true;
  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final n = turns++;
    final fake = FakeSpeechListener.scripted([
      if (n < words.length)
        SpeechResult(alternatives: [words[n]])
      else
        SpeechResult(error: 'no-speech'),
    ], instant: true);
    if (n >= words.length) clock.advance(quiet);
    return fake.listen(locale: locale, limit: limit);
  }
}

/// A listener that hears the next word of a queue, else nothing.
class _Queue implements SpeechListener {
  _Queue(this.words);
  final List<String> words;
  @override
  Future<bool> available() async => true;
  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) => FakeSpeechListener.scripted([
    words.isEmpty
        ? SpeechResult(error: 'no-speech')
        : SpeechResult(alternatives: [words.removeAt(0)]),
  ], instant: true).listen(locale: locale, limit: limit);
}

class Rig {
  Rig({
    this.exam,
    ProgressStore? progress,
    FakeClipPlayer? clips,
    SpeechListener? speech,
    FakeKeyValueStore? storage,
    FakeClock? clock,
  }) : clock = clock ?? FakeClock(),
       nav = FakeNavigator(),
       storage = storage ?? FakeKeyValueStore() {
    this.progress = progress ?? ExamProgressStore();
    this.clips = clips ?? FakeClipPlayer();
    this.speech = speech ?? FakeSpeechListener(isAvailable: true);
    services = fakeServices(
      clock: this.clock,
      nav: nav,
      progress: this.progress,
      clips: this.clips,
      speech: this.speech,
      storage: (_) => this.storage,
    );
  }

  final CheckTest? exam;
  final FakeClock clock;
  final FakeNavigator nav;
  final FakeKeyValueStore storage;
  late final ProgressStore progress;
  late final FakeClipPlayer clips;
  late final SpeechListener speech;
  late final Services services;

  CheckTest get test => exam ?? buildFakeStageExam();
  StageExamStore get store => StageExamStore(
    progress: progress,
    storage: storage,
    languageCode: test.languageCode,
  );
}

/// A scripted speech listener: the microphone test, then each answer followed
/// by six quiet turns.
FakeSpeechListener speechScript(List<String> answers) =>
    FakeSpeechListener.scripted([
      SpeechResult(alternatives: ['hello']),
      for (final a in answers) ...[
        SpeechResult(alternatives: [a]),
        for (var i = 0; i < 6; i++) SpeechResult(error: 'no-speech'),
      ],
    ], instant: true);

Future<void> mount(
  WidgetTester tester,
  Rig rig, {
  Size size = const Size(360, 640),
  double dpr = 1,
  double scale = 1,
  double keyboard = 0,
  CheckTest? exam,
  bool brokenPictures = false,
}) async {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard * dpr);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
  final t = exam ?? rig.test;
  await tester.pumpWidget(
    FeatureDevApp(
      module: CheckModule(
        stageExams: {CheckLevel.a1: t},
        imageProvider: (_) =>
            brokenPictures ? NetworkImage('nowhere') : MemoryImage(_png),
      ),
      services: rig.services,
      route: const StageExamRoute(CheckLevel.a1),
    ),
  );
  await tester.pump();
}

/// Closes the exam, as when the app is shut, so it can be opened again.
Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

Finder key(String k) => find.byKey(Key(k));

Future<void> tap(
  WidgetTester tester,
  String k, {
  Duration wait = const Duration(milliseconds: 700),
}) async {
  await tester.ensureVisible(key(k));
  await tester.tap(key(k));
  await tester.pump();
  await tester.pump(wait);
}

/// Moves the exam's clock and the tester's timers by [d] together.
Future<void> elapse(WidgetTester tester, Rig rig, Duration d) async {
  rig.clock.advance(d);
  await tester.pump(d);
}

Future<void> secs(WidgetTester tester, Rig rig, int s) =>
    elapse(tester, rig, Duration(seconds: s));

Future<void> start(WidgetTester tester) => tap(tester, 'exam-entrance-primary');

Future<void> answerItem(WidgetTester tester, CheckTask task, CheckItem item) {
  final options = item.options.isNotEmpty ? item.options : task.sharedOptions;
  final i = options.indexWhere((o) => o.id == item.answerKey.correctOptionId);
  final matches =
      task.kind == CheckTaskKind.match || task.kind == CheckTaskKind.optionBank;
  return tap(
    tester,
    matches
        ? 'exam-letter-${options[i].id}'
        : (options[i].picture != null ? 'exam-pic-$i' : 'exam-opt-$i'),
  );
}

/// Goes through every page of a reading or listening paper, answering the
/// first [correct] questions right, and finishes the paper.
Future<void> playObjective(
  WidgetTester tester,
  CheckPaper paper, {
  int correct = 1000,
  VoidCallback? onPage,
}) async {
  var n = 0;
  for (var t = 0; t < paper.tasks.length; t++) {
    final task = paper.tasks[t];
    for (final item in task.items) {
      if (!item.isExample && n++ < correct) {
        await answerItem(tester, task, item);
      }
      onPage?.call();
      await tap(tester, 'exam-next');
    }
    if (key('exam-next-task-confirm').evaluate().isNotEmpty) {
      await tap(tester, 'exam-next-task-confirm');
    }
  }
  await tap(tester, 'exam-finish-confirm');
}

Future<void> playWriting(
  WidgetTester tester,
  CheckPaper paper, {
  VoidCallback? onPage,
}) async {
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      await tester.ensureVisible(key('exam-input-${item.id}'));
      await tester.enterText(
        key('exam-input-${item.id}'),
        item.answerKey.sampleAnswers.first,
      );
    }
    onPage?.call();
    await tap(tester, 'exam-next');
  }
  await tap(tester, 'exam-finish-confirm');
}

Future<void> untilEnd(WidgetTester tester, {int limit = 60}) async {
  for (var i = 0; i < limit && key('exam-end-title').evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> prepSpeaking(WidgetTester tester, Rig rig, {int card = 0}) async {
  final choose = rig.test
      .paperFor(CheckSkill.speaking)!
      .tasks
      .firstWhere((t) => (t.choosePromptCount ?? 0) > 0);
  await tester.pump(const Duration(seconds: 1));
  await tap(tester, 'exam-mic-continue');
  await tap(tester, 'exam-card-${choose.passages[card].id}');
  for (var i = 0; i < 3; i++) {
    await tap(tester, 'exam-point-$i');
  }
}

/// Plays the whole sitting through the widgets and stops on the result.
Future<void> playAll(
  WidgetTester tester,
  Rig rig, {
  int reading = 25,
  int listening = 25,
  VoidCallback? onPage,
}) async {
  final t = rig.test;
  await start(tester);
  await playObjective(
    tester,
    t.paperFor(CheckSkill.reading)!,
    correct: reading,
    onPage: onPage,
  );
  await tap(tester, 'exam-end-primary');
  await tap(tester, 'check-sound-start');
  onPage?.call();
  await playObjective(
    tester,
    t.paperFor(CheckSkill.listening)!,
    correct: listening,
    onPage: onPage,
  );
  await tap(tester, 'exam-end-primary');
  await playWriting(tester, t.paperFor(CheckSkill.writing)!, onPage: onPage);
  await tap(tester, 'exam-end-primary');
  await prepSpeaking(tester, rig);
  onPage?.call();
  await tap(tester, 'exam-start-speaking', wait: Duration.zero);
  onPage?.call();
  await untilEnd(tester);
  await tap(tester, 'exam-end-primary');
}

Rig fullRig({ProgressStore? progress, CheckTest? exam}) {
  final speaking = (exam ?? buildFakeStageExam()).paperFor(
    CheckSkill.speaking,
  )!;
  return Rig(
    exam: exam,
    progress: progress,
    speech: speechScript([
      for (final t in speaking.tasks)
        for (final i in t.scoredItems) i.answerKey.sampleAnswers.first,
    ]),
  );
}

/// The exam page, the footers and the dock of the current screen are all in
/// the 360 x 640 window.
void inView(WidgetTester tester, List<String> keys, {double height = 640}) {
  for (final k in keys) {
    if (key(k).evaluate().isEmpty) continue;
    final r = tester.getRect(key(k));
    expect(r.top, greaterThanOrEqualTo(0), reason: k);
    expect(r.bottom, lessThanOrEqualTo(height), reason: k);
    expect(r.left, greaterThanOrEqualTo(0), reason: k);
    expect(r.right, lessThanOrEqualTo(360), reason: k);
  }
}

/// Writes a saved sitting: [finished] papers are done, [papers] are as given.
void seed(
  Rig rig, {
  Set<CheckSkill> finished = const {},
  Map<CheckSkill, ExamPaperSession> papers = const {},
}) {
  final now = rig.clock.nowMs();
  rig.store.saveSession(
    ExamSession(
      testId: rig.test.id,
      startedAtMs: now,
      papers: {
        for (final s in finished)
          s: ExamPaperSession(startedAtMs: now, finishedAtMs: now),
        ...papers,
      },
    ),
  );
}

Future<void> leave(WidgetTester tester) async {
  await tap(tester, 'check-runner-close');
  await tap(tester, 'exam-leave-confirm');
}

int playsOf(Rig rig, String clip) =>
    rig.clips.played.where((c) => c == clip).length;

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
      final fail = buildStageExamResult(
        exam,
        finishedSession(
          exam,
          reading: 0,
          listening: 0,
          writing: false,
          speaking: false,
        ),
        Language.spanish,
        rig.clock.nowMs(),
      );
      (rig.progress as ExamProgressStore).saved.add(fail);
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
      (rig.progress as ExamProgressStore).saved.add(
        buildStageExamResult(
          exam,
          finishedSession(exam, reading: 25, listening: 25),
          Language.spanish,
          rig.clock.nowMs(),
        ),
      );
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
      final rig = Rig(clips: _FlakyClips(1));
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
      await mount(tester, rig);
      await start(tester);
      await tap(tester, 'check-sound-start', wait: Duration.zero);
      expect(find.bySemanticsLabel('Picture A'), findsOneWidget);
      expect(find.bySemanticsLabel('Picture C'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('word_assets|png')), findsNothing);
      handle.dispose();
    });
  });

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
    final before = {
      CheckSkill.reading,
      CheckSkill.listening,
      CheckSkill.writing,
    };

    testWidgets('no microphone: a screen, and the other papers are kept', (
      tester,
    ) async {
      final speech = FakeSpeechListener(results: ['hello'], isAvailable: false);
      final rig = Rig(speech: speech);
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig, card: 1);
      await tap(tester, 'exam-start-speaking', wait: Duration.zero);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking');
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
        seed(rig, finished: before);
        await mount(tester, rig);
        await start(tester);
        await prepSpeaking(tester, rig);
        await tap(tester, 'exam-start-speaking', wait: Duration.zero);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking', wait: Duration.zero);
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
        final speech = _Queue(['hello', 'one two']);
        final rig = Rig(speech: speech);
        seed(rig, finished: before);
        await mount(tester, rig);
        await start(tester);
        await prepSpeaking(tester, rig);
        await tap(tester, 'exam-start-speaking', wait: Duration.zero);
        await tester.pump(const Duration(milliseconds: 100));
        await tap(
          tester,
          'check-runner-close',
          wait: const Duration(milliseconds: 450),
        );
        await tap(tester, 'exam-leave-confirm', wait: Duration.zero);
        final cut = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
        expect(cut.answers['s1-q1'], 'one two');
        speech.words.add('three four');
        await start(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Task 1 of 3'), findsOneWidget);
        final more = rig.store.session(rig.test.id)!.paper(CheckSkill.speaking);
        expect(more.answers['s1-q1'], 'one two three four');
      },
    );

    testWidgets('nothing heard: the answer never ends by quiet', (
      tester,
    ) async {
      final rig = Rig(speech: speechScript([]));
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking');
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
      final speech = _SlowQuiet(clock, [
        'hello',
        'I talk about me',
      ], const Duration(seconds: 4));
      final rig = Rig(speech: speech, clock: clock);
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking', wait: Duration.zero);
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
      expect(speech.turns, lessThanOrEqualTo(5));
    });

    testWidgets('the last answer ending closes an open leave sheet', (
      tester,
    ) async {
      final rig = fullRig();
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking', wait: Duration.zero);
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
      seed(rig, finished: before);
      await mount(tester, rig);
      await start(tester);
      await prepSpeaking(tester, rig);
      await tap(tester, 'exam-start-speaking');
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
        (rig.progress as ExamProgressStore).saved.add(
          buildStageExamResult(
            exam,
            finishedSession(
              exam,
              reading: 0,
              listening: 0,
              writing: false,
              speaking: false,
            ),
            Language.spanish,
            rig.clock.nowMs(),
          ),
        );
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
        (rig.progress as ExamProgressStore).saved.add(
          buildStageExamResult(
            exam,
            finishedSession(exam, reading: 0, listening: 0),
            Language.spanish,
            rig.clock.nowMs(),
          ),
        );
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
            imageProvider: (_) => MemoryImage(_png),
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
      final fail = buildStageExamResult(
        exam,
        finishedSession(exam, reading: 0, listening: 0),
        Language.spanish,
        rig.clock.nowMs(),
      );
      (rig.progress as ExamProgressStore).saved.add(fail);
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
