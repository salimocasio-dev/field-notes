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
    testWidgets('renders all 4 skills, coming-soon sheet, and skip link', (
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
      expect(find.text(CheckWording.comingSoon), findsNWidgets(2));
      expect(find.text(CheckWording.startWith('reading')), findsOneWidget);
      expect(
        find.text(CheckWording.skipNewToLanguage('Spanish')),
        findsOneWidget,
      );

      // Tapping Writing opens coming-soon sheet cleanly without crashing.
      await tester.tap(find.byKey(const Key('skill-card-writing')));
      await tester.pumpAndSettle();
      expect(
        find.text(CheckWording.skillComingSoonTitle('Writing')),
        findsOneWidget,
      );
      await tester.tap(find.text(CheckWording.gotIt));
      await tester.pumpAndSettle();

      // Skip link calls nav.back().
      await tester.tap(find.text(CheckWording.skipNewToLanguage('Spanish')));
      await tester.pump();
      expect(nav.backs, 1);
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
}
