import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_level_check.dart';

class _TestCheckProgressStore extends FakeProgressStore
    implements CheckProgressStore {
  _TestCheckProgressStore();

  final Map<CheckSkill, SkillCheckResult> _results = {};
  final Map<CheckSkill, SkillCheckInProgress> _inProgress = {};
  final List<StageExamResult> _stageExams = [];
  int saveResultCalls = 0;

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      Map.unmodifiable(_results);

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) => _results[skill];

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
    saveResultCalls++;
    _results[result.skill] = result;
  }

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      _inProgress[skill];

  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    _inProgress[progress.skill] = progress;
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    _inProgress.remove(skill);
  }

  @override
  List<StageExamResult> get stageExamResults => List.unmodifiable(_stageExams);

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) => null;

  @override
  bool stageExamPassed(CheckLevel stage) => false;

  @override
  void saveStageExamResult(StageExamResult result) => _stageExams.add(result);
}

class _PendingPreloadClipPlayer extends FakeClipPlayer {
  _PendingPreloadClipPlayer({required this.onPreload});

  final Future<List<String>> Function(List<String> clipIds) onPreload;

  @override
  Future<List<String>> preload(Iterable<String> clipIds) {
    final ids = clipIds.toList();
    preloaded.addAll(ids);
    return onPreload(ids);
  }
}

class _ScriptedTurnSpeechListener implements SpeechListener {
  _ScriptedTurnSpeechListener(this._turns);

  final List<SpeechTurn Function(Duration limit)> _turns;
  int _index = 0;

  @override
  Future<bool> available() async => true;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final factory = _turns[_index++];
    return factory(limit);
  }
}

class _ImmediateSpeechTurn implements SpeechTurn {
  _ImmediateSpeechTurn(SpeechResult result) {
    Timer(const Duration(milliseconds: 50), () {
      if (!_speechEnd.isCompleted) _speechEnd.complete();
      if (!_result.isCompleted) _result.complete(result);
    });
  }

  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) {
      _result.complete(SpeechResult(error: 'aborted'));
    }
  }
}

class _CancelDeliveredSpeechTurn implements SpeechTurn {
  _CancelDeliveredSpeechTurn(this._resultOnCancel);

  final SpeechResult _resultOnCancel;
  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) _result.complete(_resultOnCancel);
  }
}

class _PostLimitSpeechTurn implements SpeechTurn {
  _PostLimitSpeechTurn(Duration delay, SpeechResult result) {
    _timer = Timer(delay, () {
      if (!_speechEnd.isCompleted) _speechEnd.complete();
      if (!_result.isCompleted) _result.complete(result);
    });
  }

  late final Timer _timer;
  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() {
    _timer.cancel();
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) {
      _result.complete(SpeechResult(error: 'aborted'));
    }
  }
}

CheckTest _buildSingleRecordSpeakingTest({int responseSeconds = 30}) {
  return CheckTest(
    id: 'single-speaking-race-v1',
    kind: CheckKind.levelCheck,
    languageCode: 'en',
    papers: [
      CheckPaper(
        id: 'sp-race',
        skill: CheckSkill.speaking,
        timeLimitSeconds: 600,
        maxPoints: sieleMaxSkillPoints,
        tasks: [
          CheckTask(
            id: 'sr1',
            number: 1,
            kind: CheckTaskKind.spokenAnswer,
            targetLevel: CheckLevel.a1,
            responseSeconds: responseSeconds,
            title: 'Introduce yourself',
            instructions: 'Answer clearly.',
            items: [
              CheckItem(
                id: 'sr1-i1',
                prompt: 'What is your name and where are you from?',
                answerKey: CheckAnswerKey(
                  minWords: 8,
                  sampleAnswers: const [
                    'My name is Elena and I live in a quiet coastal town with my family.',
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

Future<void> _tapCorrectOptionForItem(
  WidgetTester tester,
  CheckTask task,
  CheckItem item,
) async {
  final dock = find.byKey(const Key('check-question-dock'));
  final opts = item.options.isNotEmpty ? item.options : task.sharedOptions;
  if (item.answerKey.isMultiSelect) {
    for (final id in item.answerKey.correctOptionIds) {
      final opt = opts.firstWhere((o) => o.id == id);
      final text = opt.text ?? opt.label ?? '';
      final target = find.descendant(of: dock, matching: find.text(text));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pump();
    }
    return;
  }
  final correct = opts.firstWhere(
    (o) => o.id == item.answerKey.correctOptionId,
  );
  final text = correct.text ?? correct.label ?? '';
  final target = find.descendant(of: dock, matching: find.text(text));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
}

Future<void> _finishCurrentTaskViaSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('check-finish-task')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('check-finish-confirm')));
  await tester.pumpAndSettle();
}

void _expectNoRightWrongFeedback() {
  expect(find.textContaining('Correct'), findsNothing);
  expect(find.textContaining('Wrong'), findsNothing);
  expect(find.textContaining('Incorrect'), findsNothing);
}

void main() {
  group('CheckModule wiring & unavailable state', () {
    testWidgets(
      'CheckModule exposes id, null tab, and unavailable view when test is null',
      (tester) async {
        const module = CheckModule();
        final nav = FakeNavigator();
        final services = fakeServices(nav: nav);

        expect(module.id, 'check');
        expect(module.tab(services), isNull);
        expect(module.screenFor(const TabRoute('map'), services), isNull);

        await tester.pumpWidget(
          FeatureDevApp(
            module: module,
            services: services,
            route: const LevelCheckRoute(),
          ),
        );
        expect(find.text(CheckWording.testNotReady), findsOneWidget);
        await tester.tap(find.byKey(const Key('check-unavailable-back')));
        await tester.pump();
        expect(nav.backs, 1);
      },
    );
  });

  group('Start screen', () {
    testWidgets('renders all 4 available skills on full test and skip link', (
      tester,
    ) async {
      final nav = FakeNavigator();
      final services = fakeServices(nav: nav);
      final testModel = buildTestLevelCheck();

      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(levelCheck: testModel),
          services: services,
          route: const LevelCheckRoute(),
        ),
      );

      expect(find.text(CheckWording.levelCheckTitle), findsOneWidget);
      expect(
        find.text(CheckWording.skillName(CheckSkill.reading)),
        findsOneWidget,
      );
      expect(
        find.text(CheckWording.skillName(CheckSkill.listening)),
        findsOneWidget,
      );
      expect(
        find.text(CheckWording.skillName(CheckSkill.writing)),
        findsOneWidget,
      );
      expect(
        find.text(CheckWording.skillName(CheckSkill.speaking)),
        findsOneWidget,
      );
      expect(find.text(CheckWording.comingSoon), findsNothing);
      expect(find.text(CheckWording.notStarted), findsNWidgets(4));
      expect(find.text(CheckWording.startWith('reading')), findsOneWidget);
      expect(
        find.text(CheckWording.skipNewToLanguage('Spanish')),
        findsOneWidget,
      );

      // Skip link calls nav.back().
      await tester.tap(find.text(CheckWording.skipNewToLanguage('Spanish')));
      await tester.pump();
      expect(nav.backs, 1);
    });

    testWidgets('partial test shows coming-soon sheet for unavailable skills', (
      tester,
    ) async {
      final nav = FakeNavigator();
      final services = fakeServices(nav: nav);
      final partial = buildReadingAndListeningOnlyCheckTest();

      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(levelCheck: partial),
          services: services,
          route: const LevelCheckRoute(),
        ),
      );

      expect(find.text(CheckWording.comingSoon), findsNWidgets(2));

      await tester.ensureVisible(find.byKey(const Key('skill-card-writing')));
      await tester.tap(find.byKey(const Key('skill-card-writing')));
      await tester.pumpAndSettle();
      expect(
        find.text(CheckWording.skillComingSoonTitle('Writing')),
        findsOneWidget,
      );
      await tester.tap(find.text(CheckWording.gotIt));
      await tester.pumpAndSettle();
    });
  });

  group('Reading runner & all task kinds', () {
    testWidgets(
      'completes all 5 Reading tasks (threeOptions, match, fillGap) with zero right/wrong feedback',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final services = fakeServices(progress: progress);
        final testModel = buildTestLevelCheck();
        final reading = testModel.paperFor(CheckSkill.reading)!;

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        for (var tIdx = 0; tIdx < reading.tasks.length; tIdx++) {
          final task = reading.tasks[tIdx];
          final scored = task.scoredItems;
          expect(
            find.text(CheckWording.taskOf(tIdx + 1, reading.tasks.length)),
            findsOneWidget,
          );

          // Verify gap-chip tapping and passage-tab switching in Task 4 (fillGap)
          // and passage-tab switching in Task 3 (match).
          if (task.kind == CheckTaskKind.match && task.passages.length > 1) {
            await tester.tap(find.text(task.passages[1].title!));
            await tester.pumpAndSettle();
            expect(
              find.byKey(Key('check-passage-${task.passages[1].id}')),
              findsOneWidget,
            );
          }
          if (task.kind == CheckTaskKind.fillGap && task.passages.length > 1) {
            await tester.tap(find.text(task.passages[1].title!));
            await tester.pumpAndSettle();
            expect(
              find.text(CheckWording.gapOf(5, 8).toUpperCase()),
              findsOneWidget,
            );
            await tester.tap(find.text(task.passages[0].title!));
            await tester.pumpAndSettle();
            final gap2 = find.byKey(const Key('check-gap-2'));
            await tester.ensureVisible(gap2);
            await tester.tap(gap2);
            await tester.pump();
            expect(
              find.text(CheckWording.gapOf(2, 8).toUpperCase()),
              findsOneWidget,
            );
            final gap1 = find.byKey(const Key('check-gap-1'));
            await tester.ensureVisible(gap1);
            await tester.tap(gap1);
            await tester.pump();
            expect(
              find.text(CheckWording.gapOf(1, 8).toUpperCase()),
              findsOneWidget,
            );
          }

          // Exercise Back-one disabled on item 0, then enabled after Next.
          for (var i = 0; i < scored.length; i++) {
            _expectNoRightWrongFeedback();
            await _tapCorrectOptionForItem(tester, task, scored[i]);
            if (i < scored.length - 1) {
              await tester.tap(find.byKey(const Key('check-next-item')));
              await tester.pump();
            }
          }

          if (scored.length > 1) {
            await tester.tap(find.byKey(const Key('check-prev-item')));
            await tester.pump();
            await tester.tap(find.byKey(const Key('check-next-item')));
            await tester.pump();
          }

          await _finishCurrentTaskViaSheet(tester);

          if (tIdx < reading.tasks.length - 1) {
            expect(
              find.text(CheckWording.taskFinished(tIdx + 1)),
              findsOneWidget,
            );
            _expectNoRightWrongFeedback();
            await tester.tap(find.byKey(const Key('check-jump-start')));
            await tester.pumpAndSettle();
          }
        }

        expect(
          find.text(CheckWording.allSkillTitle('reading')),
          findsOneWidget,
        );
        _expectNoRightWrongFeedback();
        final saved = progress.skillCheckResult(CheckSkill.reading);
        expect(saved, isNotNull);
        expect(saved!.points, 250);
        expect(saved.level, CheckLevel.c1);
      },
    );

    testWidgets(
      'renders pictureOptions and isExample without scoring examples',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final pictures = FakePictureSource();
        final testModel = buildPictureAndExampleCheckTest();
        final services = fakeServices(progress: progress, pictures: pictures);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        // Example callout visible, and pictures were requested via PictureSource.
        expect(
          find.text(CheckWording.exampleLabel.toUpperCase()),
          findsOneWidget,
        );
        expect(pictures.shown, isNotEmpty);

        final task = testModel.paperFor(CheckSkill.reading)!.tasks.first;
        await _tapCorrectOptionForItem(tester, task, task.scoredItems[0]);
        await tester.tap(find.byKey(const Key('check-next-item')));
        await tester.pump();
        await _tapCorrectOptionForItem(tester, task, task.scoredItems[1]);
        await _finishCurrentTaskViaSheet(tester);

        expect(progress.skillCheckResult(CheckSkill.reading)?.points, 250);
      },
    );

    testWidgets(
      'leave mid-task and resume keeps saved answers and closed tasks stay closed',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final services = fakeServices(progress: progress);
        final testModel = buildTestLevelCheck();
        final reading = testModel.paperFor(CheckSkill.reading)!;

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        // Answer Task 1 items 1..5, leave mid-way first on item 2 then resume.
        final t1 = reading.tasks[0];
        await _tapCorrectOptionForItem(tester, t1, t1.scoredItems[0]);
        await tester.tap(find.byKey(const Key('check-next-item')));
        await tester.pump();
        await _tapCorrectOptionForItem(tester, t1, t1.scoredItems[1]);

        // Leave via X -> Leave confirmation sheet.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.resumedBanner('reading', 1)),
          findsOneWidget,
        );
        expect(
          find.text(CheckWording.continueSkill('reading')),
          findsOneWidget,
        );

        // Resume -> still on Task 1, item 2, with 2 of 5 answered!
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        expect(
          find.text(CheckWording.questionOf(2, 5).toUpperCase()),
          findsOneWidget,
        );
        expect(find.text(CheckWording.answeredOf(2, 5)), findsOneWidget);

        // Finish Task 1, reach jump screen, then leave from jump screen.
        for (var i = 2; i < t1.scoredItems.length; i++) {
          await tester.tap(find.byKey(const Key('check-next-item')));
          await tester.pump();
          await _tapCorrectOptionForItem(tester, t1, t1.scoredItems[i]);
        }
        await _finishCurrentTaskViaSheet(tester);
        expect(find.text(CheckWording.taskFinished(1)), findsOneWidget);

        await tester.tap(find.byKey(const Key('check-jump-leave')));
        await tester.pumpAndSettle();
        expect(
          find.text(CheckWording.resumedBanner('reading', 2)),
          findsOneWidget,
        );

        // Reopen -> Task 1 stays closed, resumes directly at Task 2 of 5.
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);
      },
    );
  });

  group('Listening sound test, auto 2-play, and multi-select', () {
    testWidgets(
      'plays sound test, auto-plays each task twice with zero replay button, and never replays on resume',
      (tester) async {
        final clips = FakeClipPlayer();
        final progress = _TestCheckProgressStore();
        final testModel = buildTestLevelCheck();
        final listening = testModel.paperFor(CheckSkill.listening)!;
        final services = fakeServices(progress: progress, clips: clips);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(
              levelCheck: testModel,
              soundTestClipId: 'sound-test-clip',
            ),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        // Start Listening directly.
        await tester.ensureVisible(
          find.byKey(const Key('skill-card-listening')),
        );
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();

        expect(find.text(CheckWording.soundTest), findsNWidgets(2));
        expect(clips.unlocked, isTrue);
        expect(clips.played, contains('sound-test-clip'));

        // Can't hear it -> leaves and stops audio.
        await tester.tap(find.byKey(const Key('check-sound-leave')));
        await tester.pumpAndSettle();
        expect(clips.stops, greaterThanOrEqualTo(1));

        // Re-enter Listening and tap "I can hear it: start".
        clips.played.clear();
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byKey(const Key('check-sound-start')));
        await tester.pump();

        // Strictly zero replay button!
        expect(find.textContaining('Replay'), findsNothing);
        expect(find.text(CheckWording.recordingStartsSoon), findsOneWidget);

        // Advance past preRead (2s) -> First play finishes instantaneously on
        // FakeClipPlayer and enters betweenPlays.
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(CheckWording.playingSecondTimeSoon), findsOneWidget);
        expect(clips.played.where((id) => id == 'fake-check-l1').length, 1);

        // Advance past betweenPlays (3s) -> Second play -> End of recording.
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(CheckWording.endOfRecording), findsOneWidget);
        expect(clips.played.where((id) => id == 'fake-check-l1').length, 2);

        // Leave and come back: Task 1 must NOT play a 3rd time!
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));
        expect(clips.played.where((id) => id == 'fake-check-l1').length, 2);
        expect(find.text(CheckWording.endOfRecording), findsOneWidget);

        // Complete Listening tasks 1..6 (including 15-option 2-col and 6-of-12 multi-select).
        for (var tIdx = 0; tIdx < listening.tasks.length; tIdx++) {
          final task = listening.tasks[tIdx];
          final scored = task.scoredItems;
          for (var i = 0; i < scored.length; i++) {
            await _tapCorrectOptionForItem(tester, task, scored[i]);
            if (i < scored.length - 1) {
              await tester.tap(find.byKey(const Key('check-next-item')));
              await tester.pump();
            }
          }
          await _finishCurrentTaskViaSheet(tester);
          if (tIdx < listening.tasks.length - 1) {
            await tester.tap(find.byKey(const Key('check-jump-start')));
            await tester.pump();
          }
        }

        expect(
          find.text(CheckWording.allSkillTitle('listening')),
          findsOneWidget,
        );
        expect(progress.skillCheckResult(CheckSkill.listening)?.points, 250);
      },
    );
  });

  group('Same-spot tapping guardrail', () {
    for (final spot in [0, 1, 2]) {
      testWidgets(
        'tapping spot $spot every time in biased Reading stops at Task 1 with <A1',
        (tester) async {
          final progress = _TestCheckProgressStore();
          final testModel = buildBiasedLevelCheckTest();
          final services = fakeServices(progress: progress);

          await tester.pumpWidget(
            FeatureDevApp(
              module: CheckModule(levelCheck: testModel),
              services: services,
              route: const LevelCheckRoute(),
            ),
          );

          await tester.tap(find.byKey(const Key('check-start-primary')));
          await tester.pumpAndSettle();

          for (var i = 0; i < 5; i++) {
            final optFinder = find.byKey(Key('check-opt-$spot'));
            await tester.ensureVisible(optFinder);
            await tester.tap(optFinder);
            await tester.pump();
            if (i < 4) {
              await tester.tap(find.byKey(const Key('check-next-item')));
              await tester.pump();
            }
          }
          await _finishCurrentTaskViaSheet(tester);

          // Must stop early at Task 1 and never place above A1.
          expect(
            find.text(CheckWording.enoughSkillTitle('reading')),
            findsOneWidget,
          );
          final res = progress.skillCheckResult(CheckSkill.reading)!;
          expect(res.level.index, lessThanOrEqualTo(CheckLevel.a1.index));
          expect(res.points, lessThanOrEqualTo(50));
        },
      );

      testWidgets(
        'tapping spot $spot every time in biased Listening stops at Task 1 with <= A1',
        (tester) async {
          final progress = _TestCheckProgressStore();
          final testModel = buildBiasedLevelCheckTest();
          final services = fakeServices(progress: progress);

          await tester.pumpWidget(
            FeatureDevApp(
              module: CheckModule(levelCheck: testModel),
              services: services,
              route: const LevelCheckRoute(),
            ),
          );

          await tester.tap(find.byKey(const Key('skill-card-listening')));
          await tester.pump();
          await tester.pump();
          await tester.tap(find.byKey(const Key('check-sound-start')));
          await tester.pump();

          for (var i = 0; i < 5; i++) {
            final optFinder = find.byKey(Key('check-opt-$spot'));
            await tester.ensureVisible(optFinder);
            await tester.tap(optFinder);
            await tester.pump();
            if (i < 4) {
              await tester.tap(find.byKey(const Key('check-next-item')));
              await tester.pump();
            }
          }
          await _finishCurrentTaskViaSheet(tester);

          expect(
            find.text(CheckWording.enoughSkillTitle('listening')),
            findsOneWidget,
          );
          final res = progress.skillCheckResult(CheckSkill.listening)!;
          expect(res.level.index, lessThanOrEqualTo(CheckLevel.a1.index));
          expect(res.points, lessThanOrEqualTo(50));
        },
      );
    }
  });

  group('Result screen, placement, and retake protection', () {
    testWidgets('shows partial results when fewer than 4 skills are done', (
      tester,
    ) async {
      final progress = _TestCheckProgressStore();
      progress.saveSkillCheckResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.reading,
          points: 125,
          completedAtMs: 1000,
        ),
      );
      final services = fakeServices(progress: progress);

      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(levelCheck: buildTestLevelCheck()),
          services: services,
          route: const LevelCheckRoute(),
        ),
      );

      await tester.tap(find.byKey(const Key('skill-card-reading')));
      await tester.pumpAndSettle();

      expect(find.text(CheckWording.yourLevel), findsOneWidget);
      expect(find.text(CheckWording.partialSkillsNotice(1)), findsOneWidget);
      expect(find.text(CheckWording.pointsOfMax(125)), findsOneWidget);
      expect(find.text(CheckWording.notFinishedYet), findsNWidgets(3));
      expect(find.text(CheckWording.backToSkills), findsOneWidget);
    });

    testWidgets(
      'shows beginner (<A1) placement at A1 stage and supports back button',
      (tester) async {
        final progress = _TestCheckProgressStore();
        for (final skill in CheckSkill.values) {
          progress.saveSkillCheckResult(
            SkillCheckResult.fromSielePoints(
              skill: skill,
              points: 13,
              completedAtMs: 1000,
            ),
          );
        }
        final services = fakeServices(progress: progress);
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: buildTestLevelCheck()),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.stageTitle(CheckLevel.a1)),
          findsOneWidget,
        );
        expect(
          find.text(CheckWording.stageLifeLine(CheckLevel.a1)),
          findsOneWidget,
        );
        expect(find.text(CheckWording.startInStage('A1')), findsOneWidget);
        expect(find.text('<A1'), findsNWidgets(4));

        await tester.tap(find.byKey(const Key('check-result-back')));
        await tester.pumpAndSettle();
        expect(find.text(CheckWording.allDoneBanner), findsOneWidget);
      },
    );

    testWidgets(
      'shows mixed placement, B2/C1 descriptors, and navigates to Map',
      (tester) async {
        final nav = FakeNavigator();
        final progress = _TestCheckProgressStore();
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.reading,
            points: 225, // C1
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.listening,
            points: 180, // B2
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.writing,
            points: 185, // B2
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.speaking,
            points: 220, // C1
            completedAtMs: 1000,
          ),
        );

        final services = fakeServices(progress: progress, nav: nav);
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: buildTestLevelCheck()),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        // Lowest is B2 -> placement stage is C1 ('The C1/C2 stage').
        expect(
          find.text(CheckWording.stageTitle(CheckLevel.c1)),
          findsOneWidget,
        );
        expect(
          find.text(CheckWording.stageLifeLine(CheckLevel.c1)),
          findsOneWidget,
        );
        expect(
          find.text(
            CheckWording.skillDescriptor(CheckSkill.reading, CheckLevel.c1),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            CheckWording.skillDescriptor(CheckSkill.listening, CheckLevel.b2),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('check-result-start-stage')));
        await tester.pump();
        expect(nav.last, const TabRoute('map'));
      },
    );

    testWidgets(
      'retake never lowers a stored level and displays kept-level message',
      (tester) async {
        final progress = _TestCheckProgressStore();
        for (final skill in CheckSkill.values) {
          progress.saveSkillCheckResult(
            SkillCheckResult.fromSielePoints(
              skill: skill,
              points: skill == CheckSkill.reading ? 130 : 50,
              completedAtMs: 1000,
            ),
          );
        }

        final biased = buildBiasedLevelCheckTest();
        final services = fakeServices(progress: progress);
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: biased),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        // Open result screen, tap "Take a skill again", then retake Reading
        // and tap spot 0 every time so attempt scores lower than B1.
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-result-retake')));
        await tester.pumpAndSettle();

        expect(find.text(CheckWording.retake), findsNWidgets(4));
        await tester.tap(find.byKey(const Key('skill-card-reading')));
        await tester.pumpAndSettle();

        for (var i = 0; i < 5; i++) {
          await tester.tap(find.byKey(const Key('check-opt-0')));
          await tester.pump();
          if (i < 4) {
            await tester.tap(find.byKey(const Key('check-next-item')));
            await tester.pump();
          }
        }
        await _finishCurrentTaskViaSheet(tester);

        await tester.tap(find.byKey(const Key('check-end-primary')));
        await tester.pumpAndSettle();

        // Stored Reading level remains B1 (130 points).
        expect(
          progress.skillCheckResult(CheckSkill.reading)?.level,
          CheckLevel.b1,
        );
        expect(find.text(CheckWording.pointsOfMax(130)), findsOneWidget);
        expect(
          find.textContaining('You keep your B1 from before.'),
          findsOneWidget,
        );
        expect(find.text(CheckWording.notRetakenKept('A1')), findsNWidgets(3));
      },
    );
  });

  group('360x640 viewport layout bounds', () {
    testWidgets(
      'Start, Reading tasks, Listening sound test + 15-option grid, and Result render with zero overflow at 360x640',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final progress = _TestCheckProgressStore();
        final testModel = buildTestLevelCheck();
        final services = fakeServices(progress: progress);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );
        expect(tester.takeException(), isNull);
        final startBtnRect = tester.getRect(
          find.byKey(const Key('check-start-primary')),
        );
        expect(startBtnRect.bottom, lessThanOrEqualTo(640));
        expect(startBtnRect.right, lessThanOrEqualTo(360));

        // Open Reading Task 1.
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byKey(const Key('check-next-item'))).bottom,
          lessThanOrEqualTo(640),
        );

        // Leave and open Listening sound test.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-listening')),
        );
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byKey(const Key('check-sound-start'))).bottom,
          lessThanOrEqualTo(640),
        );

        // Start Listening Task 1 (15-option 2-col grid).
        await tester.tap(find.byKey(const Key('check-sound-start')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byKey(const Key('check-next-item'))).bottom,
          lessThanOrEqualTo(640),
        );

        // Leave Listening, seed all 4 skills, and check Result screen at 360x640.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        progress.clearSkillCheckInProgress(CheckSkill.reading);
        progress.clearSkillCheckInProgress(CheckSkill.listening);
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.reading,
            points: 125,
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.listening,
            points: 79,
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.writing,
            points: 52,
            completedAtMs: 1000,
          ),
        );
        progress.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.speaking,
            points: 58,
            completedAtMs: 1000,
          ),
        );

        // Rebuild widget tree to reflect seeded all-done results cleanly.
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .getRect(find.byKey(const Key('check-result-start-stage')))
              .bottom,
          lessThanOrEqualTo(640),
        );
      },
    );
  });

  group('PR review regression tests', () {
    CheckTest buildShortTimerReadingTest({int timeLimitSeconds = 5}) {
      return CheckTest(
        id: 'short-timer-test',
        kind: CheckKind.levelCheck,
        languageCode: 'en',
        papers: [
          CheckPaper(
            id: 'short-r',
            skill: CheckSkill.reading,
            timeLimitSeconds: timeLimitSeconds,
            maxPoints: sieleMaxSkillPoints,
            tasks: [
              CheckTask(
                id: 'sr1',
                number: 1,
                kind: CheckTaskKind.threeOptions,
                title: 'Short reading',
                instructions: 'Pick an option.',
                passages: [
                  CheckPassage(id: 'sr1-p', title: 'Text', text: 'Sample'),
                ],
                items: [
                  CheckItem(
                    id: 'sr1-i1',
                    passageId: 'sr1-p',
                    prompt: 'Q1',
                    options: const [
                      CheckOption(id: 'a', text: 'Alpha'),
                      CheckOption(id: 'b', text: 'Beta'),
                      CheckOption(id: 'c', text: 'Gamma'),
                    ],
                    answerKey: CheckAnswerKey(correctOptionId: 'a'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    testWidgets(
      'timer expiry dismisses confirm-finish sheet, finishes once, and leaves no stale inProgress',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final testModel = buildShortTimerReadingTest(timeLimitSeconds: 5);
        final services = fakeServices(progress: progress);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('check-opt-0')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('check-finish-task')));
        await tester.pumpAndSettle();
        expect(find.text(CheckWording.confirmFinishTitle), findsOneWidget);

        // Expire the 5-second skill timer while the confirm-finish sheet is open.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(find.text(CheckWording.confirmFinishTitle), findsNothing);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);
        expect(progress.saveResultCalls, 1);
        expect(progress.skillCheckResult(CheckSkill.reading), isNotNull);
        expect(progress.skillCheckInProgress(CheckSkill.reading), isNull);
      },
    );

    testWidgets(
      'timer expiry dismisses leave sheet, finishes once, and leaves no stale inProgress',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final testModel = buildShortTimerReadingTest(timeLimitSeconds: 5);
        final services = fakeServices(progress: progress);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('check-leave-confirm')), findsOneWidget);

        // Expire the 5-second skill timer while the leave sheet is open.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('check-leave-confirm')), findsNothing);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);
        expect(progress.saveResultCalls, 1);
        expect(progress.skillCheckResult(CheckSkill.reading), isNotNull);
        expect(progress.skillCheckInProgress(CheckSkill.reading), isNull);
      },
    );

    testWidgets(
      'failed listening playback shows recovery state without using up plays, then retries cleanly twice',
      (tester) async {
        var allowClipPlay = false;
        final clips = FakeClipPlayer(
          lengthOf: (id) {
            if (id == 'sound-test-clip') return 100;
            return allowClipPlay ? 100 : null;
          },
        );
        final progress = _TestCheckProgressStore();
        final testModel = buildTestLevelCheck();
        final services = fakeServices(progress: progress, clips: clips);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(
              levelCheck: testModel,
              soundTestClipId: 'sound-test-clip',
            ),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-listening')),
        );
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byKey(const Key('check-sound-start')));
        await tester.pump();

        // Advance past preRead (2s) -> play 1 fails because lengthOf returns null.
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(CheckWording.audioFailedTitle), findsOneWidget);
        expect(find.text(CheckWording.audioFailedSub), findsOneWidget);
        expect(find.text(CheckWording.audioTryAgain), findsOneWidget);
        expect(
          progress
              .skillCheckInProgress(CheckSkill.listening)
              ?.answers['_check_audio_plays'],
          isNull,
        );

        // Fix playback and tap "Try again": plays 1 & 2 succeed, no retry/replay after.
        allowClipPlay = true;
        clips.played.clear();
        await tester.tap(find.byKey(const Key('check-audio-retry')));
        await tester.pump();

        await tester.pump(const Duration(seconds: 2));
        expect(find.text(CheckWording.playingSecondTimeSoon), findsOneWidget);
        expect(clips.played.where((id) => id == 'fake-check-l1').length, 1);

        await tester.pump(const Duration(seconds: 3));
        expect(find.text(CheckWording.endOfRecording), findsOneWidget);
        expect(clips.played.where((id) => id == 'fake-check-l1').length, 2);
        expect(find.text(CheckWording.audioTryAgain), findsNothing);
        expect(find.textContaining('Replay'), findsNothing);
      },
    );

    testWidgets(
      'cancelling listening task while preload is pending never calls play after preload completes',
      (tester) async {
        final taskPreloadCompleter = Completer<List<String>>();
        final clips = _PendingPreloadClipPlayer(
          onPreload: (ids) {
            if (ids.contains('sound-test-clip')) {
              return Future.value(const []);
            }
            return taskPreloadCompleter.future;
          },
        );
        final progress = _TestCheckProgressStore();
        final testModel = buildTestLevelCheck();
        final services = fakeServices(progress: progress, clips: clips);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(
              levelCheck: testModel,
              soundTestClipId: 'sound-test-clip',
            ),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-listening')),
        );
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();

        clips.played.clear();
        clips.preloaded.clear();

        await tester.tap(find.byKey(const Key('check-sound-start')));
        await tester.pump();

        // Advance past preRead (2s) so _playTaskClips starts preload and awaits it.
        await tester.pump(const Duration(seconds: 2));
        expect(clips.preloaded, contains('fake-check-l1'));
        expect(clips.played, isEmpty);
        expect(taskPreloadCompleter.isCompleted, isFalse);

        // Leave the listening task while preload() is still pending.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        // Resolve preload() after leaving: play() must never be called.
        taskPreloadCompleter.complete(const []);
        await tester.pump();
        await tester.pumpAndSettle();

        expect(clips.played, isEmpty);
      },
    );

    testWidgets(
      'leaving sound test while preload is pending never calls play after preload completes',
      (tester) async {
        final soundTestPreloadCompleter = Completer<List<String>>();
        final clips = _PendingPreloadClipPlayer(
          onPreload: (_) => soundTestPreloadCompleter.future,
        );
        final progress = _TestCheckProgressStore();
        final testModel = buildTestLevelCheck();
        final services = fakeServices(progress: progress, clips: clips);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(
              levelCheck: testModel,
              soundTestClipId: 'sound-test-clip',
            ),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-listening')),
        );
        await tester.tap(find.byKey(const Key('skill-card-listening')));
        await tester.pump();
        await tester.pump();

        expect(clips.preloaded, contains('sound-test-clip'));
        expect(clips.played, isEmpty);
        expect(soundTestPreloadCompleter.isCompleted, isFalse);

        await tester.tap(find.byKey(const Key('check-sound-leave')));
        await tester.pumpAndSettle();

        soundTestPreloadCompleter.complete(const []);
        await tester.pump();
        await tester.pumpAndSettle();

        expect(clips.played, isEmpty);
      },
    );

    testWidgets(
      'dispose saves Reading progress before first tap and after answering, but never after completion',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final testModel = buildShortTimerReadingTest(timeLimitSeconds: 600);
        final services = fakeServices(progress: progress);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        // Advance timer by 12s without tapping any option, then unmount.
        await tester.pump(const Duration(seconds: 12));
        await tester.pumpWidget(const SizedBox.shrink());

        final savedBeforeTap = progress.skillCheckInProgress(
          CheckSkill.reading,
        );
        expect(savedBeforeTap, isNotNull);
        expect(savedBeforeTap!.elapsedSeconds, greaterThanOrEqualTo(12));

        // Re-mount (resumes session), answer an option, advance 3s, and unmount.
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-opt-0')));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());

        final savedAfterTap = progress.skillCheckInProgress(CheckSkill.reading);
        expect(savedAfterTap, isNotNull);
        expect(savedAfterTap!.answers['sr1-i1'], 'a');
        expect(savedAfterTap.elapsedSeconds, greaterThanOrEqualTo(15));

        // Re-mount, finish Reading cleanly, then unmount -> inProgress must remain null.
        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        await _finishCurrentTaskViaSheet(tester);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(progress.skillCheckInProgress(CheckSkill.reading), isNull);
      },
    );
  });

  group('Writing runner', () {
    testWidgets(
      'live word count, accent keys, task switching, choice reset, leave/resume, and finish save Writing result',
      (tester) async {
        final progress = _TestCheckProgressStore();
        final services = fakeServices(progress: progress);
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(find.byKey(const Key('skill-card-writing')));
        await tester.tap(find.byKey(const Key('skill-card-writing')));
        await tester.pumpAndSettle();

        expect(find.text(CheckWording.taskOf(1, 2)), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('writing-word-count'))).data,
          '0',
        );

        // Type draft and tap accent key to insert at caret.
        const task1Draft =
            'Hello Daniel! Welcome to the building. I live upstairs near the '
            'bakery and can recommend the corner cafe across from the park '
            'for warm soup and fresh bread on weekends.';
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          task1Draft,
        );
        await tester.pump();

        final beforeAccentCount = int.parse(
          tester
              .widget<Text>(find.byKey(const Key('writing-word-count')))
              .data!,
        );
        expect(beforeAccentCount, 30);

        await tester.tap(find.byKey(const Key('writing-accent-á')));
        await tester.pump();
        final inputWidget = tester.widget<TextField>(
          find.byKey(const Key('writing-input')),
        );
        expect(inputWidget.controller!.text.endsWith('á'), isTrue);

        // Switch to Task 2 via "Go to task 2" button.
        await tester.tap(find.byKey(const Key('writing-next-task')));
        await tester.pumpAndSettle();
        expect(find.text(CheckWording.taskOf(2, 2)), findsOneWidget);
        expect(find.byKey(const Key('writing-choice-0')), findsOneWidget);
        expect(find.byKey(const Key('writing-choice-1')), findsOneWidget);

        // Choose prompt 0, then test "Choose the other one" and pick prompt 1.
        await tester.tap(find.byKey(const Key('writing-choice-0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('writing-change-choice')), findsOneWidget);

        await tester.tap(find.byKey(const Key('writing-change-choice')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('writing-choice-1')), findsOneWidget);

        await tester.tap(find.byKey(const Key('writing-choice-1')));
        await tester.pumpAndSettle();

        const task2Draft =
            'Testing a shorter workweek helps employees balance family duties '
            'and rest while maintaining steady output when teams coordinate clear '
            'schedules across office and neighborhood businesses.';
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          task2Draft,
        );
        await tester.pump();

        // Switch back to Task 1 and verify Task 1 draft is preserved.
        await tester.tap(find.text(CheckWording.taskLabel(1)));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('writing-input')))
              .controller!
              .text,
          '$task1Draftá',
        );

        // Leave mid-skill and resume -> restores Task 1 draft and Task 2 choice.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        expect(progress.skillCheckInProgress(CheckSkill.writing), isNotNull);

        await tester.ensureVisible(find.byKey(const Key('skill-card-writing')));
        await tester.tap(find.byKey(const Key('skill-card-writing')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('writing-input')))
              .controller!
              .text,
          '$task1Draftá',
        );

        // Finish Writing via confirm sheet and check task word summaries.
        await tester.tap(find.byKey(const Key('writing-finish')));
        await tester.pumpAndSettle();
        expect(
          find.text(CheckWording.confirmFinishWritingTitle),
          findsOneWidget,
        );
        expect(
          find.textContaining(CheckWording.writingTaskWordSummary(1, 30)),
          findsOneWidget,
        );
        expect(
          find.textContaining(CheckWording.writingTaskWordSummary(2, 25)),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('writing-finish-confirm')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.allSkillTitle('writing')),
          findsOneWidget,
        );
        _expectNoRightWrongFeedback();
        final saved = progress.skillCheckResult(CheckSkill.writing);
        expect(saved, isNotNull);
        expect(saved!.points, greaterThan(0));
        expect(progress.skillCheckInProgress(CheckSkill.writing), isNull);
      },
    );

    testWidgets('Writing renders cleanly at 360x640 with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final services = fakeServices();
      final testModel = buildTestLevelCheck();

      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(levelCheck: testModel),
          services: services,
          route: const LevelCheckRoute(),
        ),
      );

      await tester.ensureVisible(find.byKey(const Key('skill-card-writing')));
      await tester.tap(find.byKey(const Key('skill-card-writing')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const Key('writing-finish'))).bottom,
        lessThanOrEqualTo(640),
      );
    });
  });

  group('Speaking runner', () {
    void expectNoSelfReportButton() {
      expect(find.textContaining('I said it'), findsNothing);
      expect(find.textContaining('Skip speaking'), findsNothing);
    }

    testWidgets(
      'unavailable mic shows clear gate without bypass, retries when available, and other 3 skills still work',
      (tester) async {
        final speech = FakeSpeechListener(isAvailable: false, instant: true);
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('speaking-mic-unavailable')),
          findsOneWidget,
        );
        expect(find.text(CheckWording.micNeededTitle), findsOneWidget);
        expectNoSelfReportButton();

        // Return to Level Check and confirm Writing still launches normally.
        await tester.tap(find.byKey(const Key('speaking-mic-back')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('skill-card-writing')));
        await tester.tap(find.byKey(const Key('skill-card-writing')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('writing-input')), findsOneWidget);

        // Leave Writing, re-enter Speaking while mic is still off, then flip
        // mic on and tap "Check microphone again".
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('speaking-mic-unavailable')),
          findsOneWidget,
        );

        speech.isAvailable = true;
        speech.results.add('hello testing microphone');
        await tester.tap(find.byKey(const Key('speaking-mic-retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);
        expectNoSelfReportButton();
      },
    );

    testWidgets(
      'Speaking leave and resume returns to the same task without re-running mic test',
      (tester) async {
        final speech = FakeSpeechListener(
          results: [
            'mic test ok',
            'My name is Elena and I live near the coast with my family',
            'On weekends I visit my grandparents and walk in the park',
            'My apartment is bright with two bedrooms and a small kitchen',
            'Last Sunday I met friends at the bakery and read a novel',
            'In this photo two friends sit at a cafe table talking happily',
          ],
        );
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();

        // Finish Task 1 cleanly -> advances to Task 2.
        for (var q = 0; q < 4; q++) {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-answer-now')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
        }
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);

        // Leave during Task 2.
        await tester.tap(find.byKey(const Key('check-runner-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('check-leave-confirm')));
        await tester.pumpAndSettle();

        expect(
          progress.skillCheckInProgress(CheckSkill.speaking)?.taskIndex,
          1,
        );

        // Resume Speaking -> skips mic test and lands directly on Task 2.
        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pumpAndSettle();
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);
        expect(find.byKey(const Key('speaking-choice-0')), findsOneWidget);
      },
    );

    testWidgets(
      'runtime mic permission denial (not-allowed) routes cleanly to mic-unavailable gate',
      (tester) async {
        final speech = FakeSpeechListener(
          results: ['error:not-allowed'],
          isAvailable: true,
        );
        final services = fakeServices(speech: speech);
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('speaking-mic-unavailable')),
          findsOneWidget,
        );
        expectNoSelfReportButton();
      },
    );

    testWidgets(
      'mic test blocks on no-speech and completes full 5-task Speaking flow via services.speech',
      (tester) async {
        final speech = FakeSpeechListener(
          results: [
            'none', // mic test attempt 1 -> no-speech
            'testing microphone one two three', // mic test attempt 2 -> heard
            // Task 1 (4 personal questions)
            'My name is Elena and I live near the sunny coast with family',
            'On weekends I visit my grandparents, cook lunch, and walk outdoors',
            'My apartment has two sunny bedrooms, a kitchen, and a quiet balcony',
            'Last Sunday I met old friends at the bakery and read a novel',
            // Task 2 (photo description)
            'In this cafe scene two friends sit by a window sharing coffee, '
                'smiling comfortably while talking about weekend plans together',
            // Task 3 (2 role plays)
            'Hi Marco, thank you for inviting me on Saturday evening. Sadly I '
                'must work late, so could we meet Sunday morning for breakfast?',
            'Hello, I bought these running shoes yesterday with the receipt, and '
                'they feel too narrow. Could I exchange them for a larger size?',
            // Task 4 (3 audio questions)
            'Families move to inland towns because remote work lets them keep '
                'office salaries while enjoying cleaner air and affordable homes',
            'Living in a small village lowers housing expenses, though families '
                'must plan carefully around fewer clinics and limited bus service',
            'Local councils can balance growth by funding neighborhood schools and '
                'small shops so longtime residents benefit alongside newcomers',
            // Task 5 (opinion defense)
            'While banning devices reduces distractions briefly, guided classroom '
                'habits prepare students far better for university research, '
                'critical evaluation, and responsible digital communication across '
                'future workplaces without creating secrecy.',
          ],
          confidences: [
            0.9,
            0.9,
            0.92,
            0.91,
            0.90,
            0.93,
            0.92,
            0.91,
            0.90,
            0.92,
            0.91,
            0.90,
            0.94,
          ],
        );
        final clips = FakeClipPlayer();
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: clips,
        );
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        // Attempt 1 produced no-speech: Start speaking must NOT be available.
        expect(find.byKey(const Key('speaking-test-start')), findsNothing);
        expect(find.byKey(const Key('speaking-test-redo')), findsOneWidget);
        expectNoSelfReportButton();

        // Retry mic test -> hears speech -> Start speaking becomes available.
        await tester.tap(find.byKey(const Key('speaking-test-redo')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);

        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();
        // Task 1 Question 1 plays audio clip (100ms in FakeClipPlayer).
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(CheckWording.endOfQuestion), findsOneWidget);
        expect(find.text(CheckWording.hearOnceMore), findsOneWidget);

        // Hear Q1 once more -> becomes "Heard twice" and disabled after 2 plays.
        await tester.tap(find.byKey(const Key('speaking-hear-again')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(CheckWording.heardTwice), findsOneWidget);

        // Answer Q1..Q4 in Task 1.
        for (var q = 0; q < 4; q++) {
          await tester.tap(find.byKey(const Key('speaking-answer-now')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
          if (q < 3) {
            await tester.pump(const Duration(milliseconds: 150));
          }
        }

        // Task 2: Choose photo 0 + prep + record.
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);
        await tester.tap(find.byKey(const Key('speaking-choice-0')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-choice-continue')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-prep-continue')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const Key('speaking-finish-answer')));
        await tester.pump();

        // Task 3: Two role plays -> choose situation + record each.
        expect(find.text(CheckWording.taskOf(3, 5)), findsOneWidget);
        for (var rp = 0; rp < 2; rp++) {
          await tester.tap(find.byKey(Key('speaking-choice-$rp')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-choice-continue')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
        }

        // Task 4: Choose theme 0 + read text + 3 audio questions.
        expect(find.text(CheckWording.taskOf(4, 5)), findsOneWidget);
        await tester.tap(find.byKey(const Key('speaking-choice-0')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-choice-continue')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-prep-continue')));
        await tester.pump();
        for (var q = 0; q < 3; q++) {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.tap(find.byKey(const Key('speaking-answer-now')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
        }

        // Task 5: Choose statement 1 + record.
        expect(find.text(CheckWording.taskOf(5, 5)), findsOneWidget);
        await tester.tap(find.byKey(const Key('speaking-choice-1')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-choice-continue')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const Key('speaking-finish-answer')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.allSkillTitle('speaking')),
          findsOneWidget,
        );
        _expectNoRightWrongFeedback();
        final saved = progress.skillCheckResult(CheckSkill.speaking);
        expect(saved, isNotNull);
        expect(saved!.level.index, greaterThanOrEqualTo(CheckLevel.b2.index));
        expect(speech.listens.length, 13); // 2 mic tests + 11 task items
        expect(progress.skillCheckInProgress(CheckSkill.speaking), isNull);
      },
    );

    testWidgets(
      'Speaking stops early after weak/silent Task 1 and saves <A1 result',
      (tester) async {
        final speech = FakeSpeechListener(
          results: ['mic test ok', 'none', 'none', 'none', 'none'],
        );
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();

        for (var q = 0; q < 4; q++) {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-answer-now')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 550));
          await tester.pump();
          if (q == 0) {
            expect(find.byKey(const Key('speaking-retry-mic')), findsOneWidget);
          }
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
        }

        await tester.pumpAndSettle();
        expect(
          find.text(CheckWording.enoughSkillTitle('speaking')),
          findsOneWidget,
        );
        final saved = progress.skillCheckResult(CheckSkill.speaking);
        expect(saved, isNotNull);
        expect(saved!.level, CheckLevel.belowA1);
        expect(saved.points, 0);
      },
    );

    testWidgets('Speaking renders cleanly at 360x640 with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final speech = FakeSpeechListener(
        results: ['hello testing', 'my name is ana and i live in a quiet town'],
      );
      final services = fakeServices(speech: speech, clips: FakeClipPlayer());
      final testModel = buildTestLevelCheck();

      await tester.pumpWidget(
        FeatureDevApp(
          module: CheckModule(levelCheck: testModel),
          services: services,
          route: const LevelCheckRoute(),
        ),
      );

      await tester.ensureVisible(find.byKey(const Key('skill-card-speaking')));
      await tester.tap(find.byKey(const Key('skill-card-speaking')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const Key('speaking-test-start'))).bottom,
        lessThanOrEqualTo(640),
      );

      await tester.tap(find.byKey(const Key('speaking-test-start')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('speaking-answer-now')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const Key('speaking-finish-answer'))).bottom,
        lessThanOrEqualTo(640),
      );
    });

    testWidgets(
      'tapping Finish during recording captures transcript delivered on turn.cancel()',
      (tester) async {
        final speech = _ScriptedTurnSpeechListener([
          (_) => _ImmediateSpeechTurn(
            SpeechResult(alternatives: ['mic test ok'], confidence: 0.9),
          ),
          (_) => _CancelDeliveredSpeechTurn(
            SpeechResult(
              alternatives: [
                'My name is Elena and I live in a quiet coastal town with my family',
              ],
              confidence: 0.92,
            ),
          ),
        ]);
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = _buildSingleRecordSpeakingTest(responseSeconds: 30);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump();
        expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);

        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();
        expect(find.byKey(const Key('speaking-finish-answer')), findsOneWidget);

        await tester.tap(find.byKey(const Key('speaking-finish-answer')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.allSkillTitle('speaking')),
          findsOneWidget,
        );
        final saved = progress.skillCheckResult(CheckSkill.speaking);
        expect(saved, isNotNull);
        expect(saved!.points, greaterThan(0));
      },
    );

    testWidgets(
      'record timer expiry waits for speechFinishGrace and captures transcript arriving 50ms after limit',
      (tester) async {
        final speech = _ScriptedTurnSpeechListener([
          (_) => _ImmediateSpeechTurn(
            SpeechResult(alternatives: ['mic test ok'], confidence: 0.9),
          ),
          (limit) => _PostLimitSpeechTurn(
            limit + const Duration(milliseconds: 50),
            SpeechResult(
              alternatives: [
                'My name is Elena and I live in a quiet coastal town with my family',
              ],
              confidence: 0.91,
            ),
          ),
        ]);
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = _buildSingleRecordSpeakingTest(responseSeconds: 2);

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(levelCheck: testModel),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        await tester.ensureVisible(
          find.byKey(const Key('skill-card-speaking')),
        );
        await tester.tap(find.byKey(const Key('skill-card-speaking')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump();

        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();
        expect(find.byKey(const Key('speaking-finish-answer')), findsOneWidget);

        // Expire the 2-second record timer (ticks at 1s and 2s), then advance
        // past the 50ms post-limit speech delivery inside speechFinishGrace.
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.allSkillTitle('speaking')),
          findsOneWidget,
        );
        final saved = progress.skillCheckResult(CheckSkill.speaking);
        expect(saved, isNotNull);
        expect(saved!.points, greaterThan(0));
      },
    );
  });

  group('End-to-end 4-skill placement flow', () {
    testWidgets(
      'completing Reading, Listening, Writing, and Speaking shows all 4 skill levels and combined placement',
      (tester) async {
        final speech = FakeSpeechListener(
          results: ['hello mic test', 'none', 'none', 'none', 'none'],
        );
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );
        final testModel = buildTestLevelCheck();

        await tester.pumpWidget(
          FeatureDevApp(
            module: CheckModule(
              levelCheck: testModel,
              soundTestClipId: 'sound-test-clip',
            ),
            services: services,
            route: const LevelCheckRoute(),
          ),
        );

        // 1. Reading: answer all Task 1 items wrongly so it finishes quickly.
        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();
        final r1 = testModel.paperFor(CheckSkill.reading)!.tasks.first;
        for (var i = 0; i < r1.scoredItems.length; i++) {
          final item = r1.scoredItems[i];
          final wrong = item.options.firstWhere(
            (o) => o.id != item.answerKey.correctOptionId,
          );
          final target = find.descendant(
            of: find.byKey(const Key('check-question-dock')),
            matching: find.text(wrong.text!),
          );
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pump();
          if (i < r1.scoredItems.length - 1) {
            await tester.tap(find.byKey(const Key('check-next-item')));
            await tester.pump();
          }
        }
        await _finishCurrentTaskViaSheet(tester);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);

        // 2. Next: Listening (sound test -> Task 1 wrong answers -> stops early).
        await tester.tap(find.byKey(const Key('check-end-primary')));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byKey(const Key('check-sound-start')));
        await tester.pump();
        final l1 = testModel.paperFor(CheckSkill.listening)!.tasks.first;
        for (var i = 0; i < l1.scoredItems.length; i++) {
          final item = l1.scoredItems[i];
          final wrong = l1.sharedOptions.firstWhere(
            (o) => o.id != item.answerKey.correctOptionId,
          );
          final target = find.descendant(
            of: find.byKey(const Key('check-question-dock')),
            matching: find.text(wrong.text!),
          );
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pump();
          if (i < l1.scoredItems.length - 1) {
            await tester.tap(find.byKey(const Key('check-next-item')));
            await tester.pump();
          }
        }
        await _finishCurrentTaskViaSheet(tester);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);

        // 3. Next: Writing.
        await tester.tap(find.byKey(const Key('check-end-primary')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          'Hello Daniel, welcome! There is a bakery on the corner and a park nearby.',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('writing-finish')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('writing-finish-confirm')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);

        // 4. Next: Speaking (mic test -> Task 1 -> stops early).
        await tester.tap(find.byKey(const Key('check-end-primary')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await tester.tap(find.byKey(const Key('speaking-test-start')));
        await tester.pump();
        for (var q = 0; q < 4; q++) {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-answer-now')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 550));
          await tester.pump();
          await tester.tap(find.byKey(const Key('speaking-finish-answer')));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        // All 4 done -> primary CTA is "See your level".
        expect(find.text(CheckWording.seeYourLevel), findsOneWidget);
        await tester.tap(find.byKey(const Key('check-end-primary')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('check-placement-card')), findsOneWidget);
        expect(
          find.byKey(const Key('check-result-row-reading')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('check-result-row-listening')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('check-result-row-writing')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('check-result-row-speaking')),
          findsOneWidget,
        );
        expect(progress.skillCheckResults.length, 4);
      },
    );
  });
}
