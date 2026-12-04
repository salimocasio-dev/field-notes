import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/fake_stage_exam.dart';

/// A progress store that also keeps stage-exam results ([CheckProgressStore]).
class ExamProgressStore extends FakeProgressStore
    implements CheckProgressStore {
  final List<StageExamResult> saved = [];
  final Map<CheckSkill, SkillCheckInProgress> inProgress = {};

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults => const {};
  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) => null;
  @override
  void saveSkillCheckResult(SkillCheckResult result) {}
  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      inProgress[skill];
  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) =>
      inProgress[progress.skill] = progress;
  @override
  void clearSkillCheckInProgress(CheckSkill skill) => inProgress.remove(skill);
  @override
  List<StageExamResult> get stageExamResults => List.unmodifiable(saved);
  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) =>
      saved.where((r) => r.stage == stage).lastOrNull;
  @override
  bool stageExamPassed(CheckLevel stage) =>
      saved.any((r) => r.stage == stage && r.passed);
  @override
  void saveStageExamResult(StageExamResult result) => saved.add(result);
}

/// Answers the first [count] scored questions of [paper] correctly.
Map<String, Object?> correctAnswers(CheckPaper paper, int count) {
  final out = <String, Object?>{};
  var n = 0;
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      if (n++ < count) out[item.id] = item.answerKey.correctOptionId;
    }
  }
  return out;
}

/// The first sample answer of every scored item of [paper].
Map<String, Object?> sampleTexts(CheckPaper paper, {int sample = 0}) => {
  for (final task in paper.tasks)
    for (final item in task.scoredItems)
      item.id:
          item.answerKey.sampleAnswers[sample.clamp(
            0,
            item.answerKey.sampleAnswers.length - 1,
          )],
};

/// A finished sitting: [reading] and [listening] correct answers, and the
/// sample texts for writing and speaking (or nothing).
ExamSession finishedSession(
  CheckTest test, {
  required int reading,
  required int listening,
  bool writing = true,
  bool speaking = true,
}) {
  final w = test.paperFor(CheckSkill.writing)!;
  final s = test.paperFor(CheckSkill.speaking)!;
  final choices = {
    for (final t in s.tasks)
      if ((t.choosePromptCount ?? 0) > 0) t.id: t.passages.first.id,
  };
  Map<String, Object?> pick(CheckPaper p, bool on) => on ? sampleTexts(p) : {};
  final papers = {
    CheckSkill.reading: ExamPaperSession(
      finishedAtMs: 1,
      answers: correctAnswers(test.paperFor(CheckSkill.reading)!, reading),
    ),
    CheckSkill.listening: ExamPaperSession(
      finishedAtMs: 1,
      answers: correctAnswers(test.paperFor(CheckSkill.listening)!, listening),
    ),
    CheckSkill.writing: ExamPaperSession(
      finishedAtMs: 1,
      answers: pick(w, writing),
    ),
    CheckSkill.speaking: ExamPaperSession(
      finishedAtMs: 1,
      choices: choices,
      answers: pick(s, speaking),
    ),
  };
  return ExamSession(testId: test.id, startedAtMs: 0, papers: papers);
}

/// A controller over the fake exam on a fake clock.
({
  ExamController controller,
  StageExamStore store,
  FakeClock clock,
  Services services,
  FakeKeyValueStore storage,
})
examRig({CheckTest? test, ProgressStore? progress}) {
  final clock = FakeClock();
  final storage = FakeKeyValueStore();
  final services = fakeServices(
    clock: clock,
    progress: progress,
    storage: (_) => storage,
  );
  final t = test ?? buildFakeStageExam();
  final store = StageExamStore(
    progress: services.progress,
    storage: storage,
    languageCode: t.languageCode,
  );
  return (
    controller: ExamController(test: t, services: services, store: store),
    store: store,
    clock: clock,
    services: services,
    storage: storage,
  );
}

/// The real A1 form, read from the repo's `content/` folder.
CheckTest loadRealStageExam() {
  var dir = Directory.current;
  while (!File('${dir.path}/content/check/es/stage_exam_a1_form1.json')
      .existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repo root not found');
    dir = parent;
  }
  final raw = File('${dir.path}/content/check/es/stage_exam_a1_form1.json');
  return CheckTest.fromJson(
    jsonDecode(raw.readAsStringSync()) as Map<String, dynamic>,
  );
}

/// Points of [skill] in a result built from [session].
int pointsOf(CheckTest test, ExamSession session, CheckSkill skill) =>
    buildStageExamResult(
      test,
      session,
      Language.spanish,
      0,
    ).paperFor(skill).points.round();

final Uint8List examPng = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);

/// A clip player whose first plays fail.
class FlakyClips extends FakeClipPlayer {
  FlakyClips(this.failFirst);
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
  List<String>? imagePaths,
  List<String>? imageUrls,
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
        imageUrl: (path) {
          imagePaths?.add(path);
          return 'example.test/check/$path';
        },
        imageProvider: (url) {
          imageUrls?.add(url);
          return brokenPictures
              ? NetworkImage('nowhere')
              : MemoryImage(examPng);
        },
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

/// A listener like the real one: a turn gives its result [late] after its
/// limit, and `cancel()` gives 'aborted' at once and loses what was heard.
class RealisticListener implements SpeechListener {
  RealisticListener(
    this.wordsFor, {
    this.late = const Duration(milliseconds: 1500),
    this.instantFirst = true,
    this.instant = false,
    this.onTurn,
  });

  /// The words turn [n] hears (null: nothing), given its limit.
  final String? Function(int n, Duration limit) wordsFor;
  final Duration late;

  /// Whether the first turn (the microphone test) answers at once.
  final bool instantFirst;

  /// Every result at once (like the scripted fake), not after the limit.
  final bool instant;

  /// Called as each turn starts, with its words (null: a quiet turn).
  final void Function(int n, String? words)? onTurn;
  int calls = 0;
  final List<Duration> limits = [];

  @override
  Future<bool> available() async => true;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final n = calls++;
    limits.add(limit);
    final words = wordsFor(n, limit);
    onTurn?.call(n, words);
    return _RealisticTurn(
      instant || (n == 0 && instantFirst) ? Duration.zero : limit + late,
      words,
    );
  }
}

class _RealisticTurn implements SpeechTurn {
  _RealisticTurn(Duration after, String? words) {
    _timer = Timer(after, () {
      _done(
        words == null
            ? SpeechResult(error: 'no-speech')
            : SpeechResult(alternatives: [words]),
      );
    });
  }

  late final Timer _timer;
  final Completer<SpeechResult> _result = Completer();

  void _done(SpeechResult r) {
    if (!_result.isCompleted) _result.complete(r);
  }

  @override
  Future<SpeechResult> get result => _result.future;
  @override
  Future<void> get speechEnd => _result.future.then((_) {});
  @override
  void cancel() {
    _timer.cancel();
    _done(SpeechResult(error: 'aborted'));
  }
}

/// The first sample answer of the first speaking question of the fake exam.
String firstSpeakingSample() => buildFakeStageExam()
    .paperFor(CheckSkill.speaking)!
    .tasks
    .first
    .items
    .first
    .answerKey
    .sampleAnswers
    .first;

/// A saved sitting with three papers done and the talk begun [agoMs] ago.
void seedTalk(
  Rig rig, {
  int agoMs = 0,
  int taskIndex = 0,
  int stepIndex = 0,
  Map<String, int> plays = const {},
  Map<String, int> spentMs = const {},
}) {
  final now = rig.clock.nowMs();
  seed(
    rig,
    finished: {CheckSkill.reading, CheckSkill.listening, CheckSkill.writing},
    papers: {
      CheckSkill.speaking: ExamPaperSession(
        startedAtMs: now - agoMs,
        prepStartedAtMs: now - agoMs - 600000,
        taskIndex: taskIndex,
        stepIndex: stepIndex,
        choices: const {'s2': 's2c1'},
        options: const {
          's2': [0, 1, 2],
        },
        plays: plays,
        spentMs: spentMs,
      ),
    },
  );
}

/// A result of a finished sitting kept by the progress store, made now.
void seedResult(
  Rig rig, {
  int reading = 0,
  int listening = 0,
  bool writing = true,
  bool speaking = true,
}) {
  (rig.progress as ExamProgressStore).saved.add(
    buildStageExamResult(
      rig.test,
      finishedSession(
        rig.test,
        reading: reading,
        listening: listening,
        writing: writing,
        speaking: speaking,
      ),
      Language.spanish,
      rig.clock.nowMs(),
    ),
  );
}

/// Opens the exam page on a sitting with three papers done, and starts speaking.
Future<void> openSpeaking(WidgetTester tester, Rig rig) async {
  seed(
    rig,
    finished: {CheckSkill.reading, CheckSkill.listening, CheckSkill.writing},
  );
  await mount(tester, rig);
  await start(tester);
}

/// Goes through the microphone test and the preparation to the talk.
Future<void> startTalk(WidgetTester tester, Rig rig, {int card = 0}) async {
  await openSpeaking(tester, rig);
  await prepSpeaking(tester, rig, card: card);
  await tap(tester, 'exam-start-speaking', wait: Duration.zero);
}
