import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/reading_passage_view.dart';
import 'package:feature_check/src/ui/skill_runner_screen.dart'
    show CheckOptionTile;
import 'package:feature_check/src/wording.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'exam_support.dart' show examPng;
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

class _PendingSoundTestClipPlayer extends FakeClipPlayer {
  final calls = <String>[];
  final playback = <Completer<bool>>[];

  @override
  Future<void> unlock() async {
    calls.add('unlock');
    await super.unlock();
  }

  @override
  Future<List<String>> preload(Iterable<String> clipIds) {
    calls.add('preload');
    return super.preload(clipIds);
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    calls.add('play');
    played.add(clipId);
    final pending = Completer<bool>();
    playback.add(pending);
    return pending.future;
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
  }) => _turns[_index++](limit);
}

class _FakeSpeechTurn implements SpeechTurn {
  _FakeSpeechTurn({
    Duration? delay,
    SpeechResult? result,
    this.resultOnCancel,
  }) {
    if (delay != null && result != null) {
      _timer = Timer(delay, () {
        if (!_speechEnd.isCompleted) _speechEnd.complete();
        if (!_result.isCompleted) _result.complete(result);
      });
    }
  }

  Timer? _timer;
  final SpeechResult? resultOnCancel;
  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() {
    _timer?.cancel();
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) {
      _result.complete(resultOnCancel ?? SpeechResult(error: 'aborted'));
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

Future<void> _pumpLevelCheck(
  WidgetTester tester,
  Services services,
  CheckTest testModel, {
  String? soundTestClipId,
  CheckImageUrl imageUrl = defaultCheckImageUrl,
  CheckImageProvider imageProvider = networkCheckImage,
}) {
  return tester.pumpWidget(
    FeatureDevApp(
      module: CheckModule(
        levelCheck: testModel,
        soundTestClipId: soundTestClipId,
        imageUrl: imageUrl,
        imageProvider: imageProvider,
      ),
      services: services,
      route: const LevelCheckRoute(),
    ),
  );
}

Future<void> _openSkillCard(
  WidgetTester tester,
  CheckSkill skill, {
  bool settle = true,
}) async {
  final card = find.byKey(Key('skill-card-${skill.name}'));
  await tester.ensureVisible(card);
  await tester.tap(card);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _leaveRunnerViaSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('check-runner-close')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('check-leave-confirm')));
  await tester.pumpAndSettle();
}

Future<void> _tapKey(
  WidgetTester tester,
  String key, {
  bool settle = false,
}) async {
  await tester.tap(find.byKey(Key(key)));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void _setCompactViewport(WidgetTester tester) {
  _setViewport(tester, const Size(360, 640));
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _passSpeakingMicTest(
  WidgetTester tester, {
  Duration micWait = const Duration(milliseconds: 500),
}) async {
  await _openSkillCard(tester, CheckSkill.speaking, settle: false);
  await tester.pump(micWait);
  await tester.pump();
  await _tapKey(tester, 'speaking-test-start');
}

Future<void> _answerSpeakingAudioQuestions(
  WidgetTester tester,
  int count, {
  Duration recordWait = const Duration(milliseconds: 500),
  bool expectRetryOnFirst = false,
}) async {
  for (var q = 0; q < count; q++) {
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    await _tapKey(tester, 'speaking-answer-now');
    await tester.pump(recordWait);
    await tester.pump();
    if (expectRetryOnFirst && q == 0) {
      expect(find.byKey(const Key('speaking-retry-mic')), findsOneWidget);
    }
    await _tapKey(tester, 'speaking-finish-answer');
  }
}

Future<void> _tapCorrectOptionForItem(
  WidgetTester tester,
  CheckItem item,
) async {
  final dock = find.byKey(const Key('check-question-dock'));
  final answerKey = item.answerKey;
  final ids = answerKey.isMultiSelect
      ? answerKey.correctOptionIds
      : [answerKey.correctOptionId];
  for (final id in ids) {
    final target = find.descendant(
      of: dock,
      matching: find.byWidgetPredicate(
        (widget) => widget is CheckOptionTile && widget.option.id == id,
      ),
    );
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
  }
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
            await _tapCorrectOptionForItem(tester, scored[i]);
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
        final paths = <String>[];
        final urls = <String>[];
        final testModel = buildPictureAndExampleCheckTest();

        await _pumpLevelCheck(
          tester,
          fakeServices(progress: progress),
          testModel,
          imageUrl: (path) {
            paths.add(path);
            return 'example.test/level/$path';
          },
          imageProvider: (url) {
            urls.add(url);
            return MemoryImage(examPng);
          },
        );

        await tester.tap(find.byKey(const Key('check-start-primary')));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.exampleLabel.toUpperCase()),
          findsOneWidget,
        );
        expect(find.text(ExamWording.pictureNotLoaded), findsNWidgets(2));
        expect(
          tester.widget<Image>(find.byType(Image)).image,
          MemoryImage(examPng),
        );
        expect(paths.toSet(), {'word_assets/cafe.png'});
        expect(urls.toSet(), {'example.test/level/word_assets/cafe.png'});

        final task = testModel.paperFor(CheckSkill.reading)!.tasks.first;
        await _tapCorrectOptionForItem(tester, task.scoredItems[0]);
        paths.clear();
        urls.clear();
        await tester.tap(find.byKey(const Key('check-next-item')));
        await tester.pump();
        expect(find.text(ExamWording.pictureNotLoaded), findsNWidgets(3));
        expect(find.byType(Image), findsNothing);
        expect(paths, isEmpty);
        expect(urls, isEmpty);
        await _tapCorrectOptionForItem(tester, task.scoredItems[1]);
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
        await _tapCorrectOptionForItem(tester, t1.scoredItems[0]);
        await tester.tap(find.byKey(const Key('check-next-item')));
        await tester.pump();
        await _tapCorrectOptionForItem(tester, t1.scoredItems[1]);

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
          await _tapCorrectOptionForItem(tester, t1.scoredItems[i]);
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
            await _tapCorrectOptionForItem(tester, scored[i]);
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

  group('Level Check phone and desktop layout', () {
    testWidgets('Reading tabs and passage fit above the phone question dock', (
      tester,
    ) async {
      _setViewport(tester, const Size(390, 844));
      final form = loadRealSpanishLevelCheck();
      final task = form.paperFor(CheckSkill.reading)!.tasks.first;
      final passage = task.passages.first;
      await _pumpLevelCheck(tester, fakeServices(), form);
      await _openSkillCard(tester, CheckSkill.reading);

      final label = find.text(passage.title!);
      final tab = find.ancestor(of: label, matching: find.byType(Pressable));
      final tabRect = tester.getRect(tab);
      final labelRender = tester.renderObject<RenderParagraph>(label);
      final labelBoxes = labelRender.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: passage.title!.length),
      );
      expect(labelRender.didExceedMaxLines, isFalse);
      expect(labelBoxes, hasLength(1));
      expect(
        labelRender.localToGlobal(labelBoxes.single.toRect().topLeft).dx,
        greaterThanOrEqualTo(tabRect.left),
      );
      expect(
        labelRender.localToGlobal(labelBoxes.single.toRect().bottomRight).dx,
        lessThanOrEqualTo(tabRect.right),
      );
      expect(tabRect.height, NocheSize.touch);
      final tabs = tester.widget<NocheSegmented<int>>(
        find.byType(NocheSegmented<int>),
      );
      expect(tabs.role, NocheSegmentedRole.tabList);
      expect(tabs.selected, 0);

      final scrollView = find.descendant(
        of: find.byType(ReadingPassageView),
        matching: find.byType(SingleChildScrollView),
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: scrollView, matching: find.byType(Scrollable)),
      );
      final viewport = tester.getRect(scrollView);
      final dock = find.byKey(const Key('check-question-dock'));
      final fade = find.byKey(const Key('check-reading-passage-fade'));
      expect(viewport.bottom, lessThan(tester.getTopLeft(dock).dy));
      expect(scroll.position.extentAfter, greaterThan(0));
      final decoration = tester.widget<DecoratedBox>(fade).decoration;
      final gradient = (decoration as BoxDecoration).gradient!;
      expect(gradient.colors.last, NocheColors.ground);
      expect(tester.getBottomLeft(fade).dy, viewport.bottom);
      await tester.dragFrom(
        viewport.bottomCenter - const Offset(0, 4),
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(fade, findsNothing);

      final passageRender = tester.renderObject<RenderParagraph>(
        find.text(passage.text!),
      );
      final lastLine = passageRender
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: passage.text!.length),
          )
          .last
          .toRect();
      expect(
        passageRender.localToGlobal(lastLine.topLeft).dy,
        greaterThan(viewport.top),
      );
      expect(
        passageRender.localToGlobal(lastLine.bottomRight).dy,
        lessThan(viewport.bottom - 32),
      );

      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(fade, findsOneWidget);
      tester.view.physicalSize = const Size(1280, 1200);
      await tester.pumpAndSettle();
      expect(scroll.position.maxScrollExtent, 0);
      expect(fade, findsNothing);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(fade, findsOneWidget);
      final other = task.passages[1];
      await tester.tap(find.text(other.title!));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('check-passage-${other.id}')), findsOneWidget);
      expect(find.byKey(Key('check-passage-${passage.id}')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Writing choices and actions stay usable on a phone', (
      tester,
    ) async {
      _setViewport(tester, const Size(390, 844));
      final form = loadRealSpanishLevelCheck();
      final task = form.paperFor(CheckSkill.writing)!.tasks[1];
      await _pumpLevelCheck(tester, fakeServices(), form);
      await _openSkillCard(tester, CheckSkill.writing);

      final next = find.byKey(const Key('writing-next-task'));
      final finish = find.byKey(const Key('writing-finish'));
      final count = find.byKey(const Key('writing-word-count'));
      final dock = find.byKey(const Key('writing-dock'));
      final editor = find.byKey(const Key('writing-input'));
      Container actionBox(Finder action) => tester.widget<Container>(
        find.descendant(of: action, matching: find.byType(Container)).first,
      );
      void expectAction(Finder action, String label, {required bool primary}) {
        final decoration = actionBox(action).decoration! as BoxDecoration;
        expect(
          decoration.color,
          primary ? NocheColors.next : NocheColors.ground,
        );
        expect(
          decoration.border,
          primary ? isNull : Border.all(color: NocheColors.line),
        );
        expect(
          tester.widget<Text>(find.text(label)).style!.color,
          primary ? NocheColors.onAccent : NocheColors.text,
        );
      }

      expectAction(next, CheckWording.goToTask(2), primary: true);
      expectAction(finish, CheckWording.finishWriting, primary: false);
      final chevron = tester.widget<NocheIcon>(
        find.descendant(of: next, matching: find.byType(NocheIcon)),
      );
      expect(chevron.data, CheckIcons.chevronForward);
      expect(chevron.color, NocheColors.onAccent);
      await tester.enterText(editor, 'Draft');
      final focus = tester.widget<TextField>(editor).focusNode!;
      expect(focus.hasFocus, isTrue);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      expect(next, findsNothing);
      expectAction(finish, CheckWording.finishWriting, primary: true);

      final scrollView = find.byType(SingleChildScrollView);
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      final instruction = tester.getRect(find.text(task.instructions));
      final viewport = tester.getRect(scrollView);
      expect(instruction.top, greaterThanOrEqualTo(viewport.top));
      expect(instruction.bottom, lessThanOrEqualTo(viewport.bottom));
      expect(scroll.position.maxScrollExtent, 0);
      expect(find.byKey(const Key('writing-accent-á')), findsNothing);
      final finishRect = tester.getRect(finish);
      expect(finishRect.bottom, lessThanOrEqualTo(844));
      expect(count.hitTestable(), findsOneWidget);
      final choice = find.byKey(const Key('writing-choice-1'));
      for (var i = 0; i < task.passages.length; i++) {
        final option = find.byKey(Key('writing-choice-$i'));
        final rect = tester.getRect(option);
        final headline = find.text(task.passages[i].title!);
        expect(option.hitTestable(), findsOneWidget);
        expect(rect.top, greaterThan(instruction.bottom));
        expect(rect.bottom, lessThan(tester.getTopLeft(dock).dy));
        expect(tester.getRect(headline).bottom, lessThan(rect.bottom));
        expect(
          tester.renderObject<RenderParagraph>(headline).didExceedMaxLines,
          isFalse,
        );
        expect(find.text(task.passages[i].text!), findsNothing);
      }
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(find.text(CheckWording.confirmFinishWritingTitle), findsOneWidget);
      await tester.tap(find.text(CheckWording.keepWriting));
      await tester.pumpAndSettle();

      // Tap near the lower edge to exercise the part previously clipped.
      await tester.tapAt(
        tester.getRect(choice).bottomCenter - const Offset(0, 4),
      );
      await tester.pumpAndSettle();
      expect(find.text(CheckWording.selectedPromptChoice(2)), findsOneWidget);
      expect(find.text(task.passages[1].text!), findsOneWidget);
      expect(find.byKey(const Key('writing-accent-á')), findsOneWidget);
      expect(scroll.position.pixels, 0);
      final countAfterChoice = tester.getRect(count);
      final dockAfterChoice = tester.getRect(dock);
      expect(tester.getRect(finish), finishRect);
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.drag(scrollView, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      expect(tester.getRect(count), countAfterChoice);
      expect(tester.getRect(finish), finishRect);
      expect(tester.getRect(dock), dockAfterChoice);
      expect(finish.hitTestable(), findsOneWidget);

      final change = find.byKey(const Key('writing-change-choice'));
      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, 0);
      expect(tester.getRect(finish), finishRect);
      expect(choice.hitTestable(), findsOneWidget);
      await _tapKey(tester, 'writing-choice-0', settle: true);
      expect(find.text(CheckWording.selectedPromptChoice(1)), findsOneWidget);
      expect(find.text(task.passages[0].text!), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hub, Reading and Writing contents are centered on desktop', (
      tester,
    ) async {
      _setViewport(tester, const Size(1280, 800));
      final form = loadRealSpanishLevelCheck();
      await _pumpLevelCheck(tester, fakeServices(), form);
      await tester.pumpAndSettle();

      void expectCentered(Finder finder, {double width = 688}) {
        final rect = tester.getRect(finder);
        expect(rect.center.dx, 640);
        expect(rect.width, width);
      }

      expectCentered(find.byKey(const Key('skill-card-reading')));
      expectCentered(find.byKey(const Key('check-start-primary')));
      final hubBack = find.byKey(const Key('check-start-back'));
      expect(tester.getTopLeft(hubBack).dx, 284);

      await _openSkillCard(tester, CheckSkill.reading);
      final passage = form
          .paperFor(CheckSkill.reading)!
          .tasks
          .first
          .passages
          .first;
      expectCentered(find.byKey(Key('check-passage-${passage.id}')));
      expectCentered(find.byKey(const Key('check-question-dock')), width: 720);
      final runnerClose = find.byKey(const Key('check-runner-close'));
      expect(tester.getTopLeft(runnerClose).dx, 284);
      await _leaveRunnerViaSheet(tester);

      await _openSkillCard(tester, CheckSkill.writing);
      expectCentered(find.byKey(const Key('writing-task-switcher')));
      expectCentered(find.byKey(const Key('writing-input')));
      expectCentered(find.byKey(const Key('writing-dock')), width: 720);
      expect(tester.getTopLeft(runnerClose).dx, 284);
      expect(tester.takeException(), isNull);
    });
  });

  group('Level Check scroll and editor regressions', () {
    final passageScroll = find.descendant(
      of: find.byType(ReadingPassageView),
      matching: find.byType(SingleChildScrollView),
    );
    final dock = find.byKey(const Key('check-question-dock'));
    final optionScroll = find.descendant(
      of: dock,
      matching: find.byType(SingleChildScrollView),
    );

    ScrollPosition position(WidgetTester tester, Finder view) => tester
        .state<ScrollableState>(
          find.descendant(of: view, matching: find.byType(Scrollable)).first,
        )
        .position;

    Future<void> scrollToEnd(WidgetTester tester, Finder view) async {
      final scroll = position(tester, view);
      expect(scroll.maxScrollExtent, greaterThan(0));
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(scroll.extentAfter, 0);
    }

    Finder option(int index) => find.byKey(Key('check-opt-$index'));

    void expectOption(WidgetTester tester, int index) {
      final tile = option(index);
      final letter = String.fromCharCode(65 + index);
      final viewport = tester.getRect(optionScroll);
      final rect = tester.getRect(tile);
      expect(rect.top, greaterThanOrEqualTo(viewport.top));
      expect(rect.bottom, lessThan(viewport.bottom));
      expect(tile.hitTestable(at: const Alignment(0, 0.85)), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.text(letter)),
        findsOneWidget,
      );
    }

    Future<_TestCheckProgressStore> openReading(
      WidgetTester tester,
      CheckTest form,
      int taskIndex, {
      int itemIndex = 0,
    }) async {
      final progress = _TestCheckProgressStore()
        ..saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: form.id,
            taskIndex: taskIndex,
            itemIndex: itemIndex,
            answers: const {},
            elapsedSeconds: 0,
            startedAtMs: 0,
            updatedAtMs: 0,
          ),
        );
      await _pumpLevelCheck(tester, fakeServices(progress: progress), form);
      await _openSkillCard(tester, CheckSkill.reading);
      return progress;
    }

    for (final optionCount in [3, 4]) {
      testWidgets('phone Reading Task 1 reaches all $optionCount options', (
        tester,
      ) async {
        _setViewport(tester, const Size(390, 844));
        var form = loadRealSpanishLevelCheck();
        final realTask = form.paperFor(CheckSkill.reading)!.tasks.first;
        const emailIndex = 3;
        final item = realTask.scoredItems[emailIndex];
        if (optionCount == 4) {
          final fixtureItem = {
            ...item.toJson(),
            'options': [
              for (final option in item.options) option.toJson(),
              const CheckOption(
                id: 'extra',
                text:
                    'The sender is confirming a change to the original '
                    'plans and asking for a reply before the end of the day.',
              ).toJson(),
            ],
          };
          final task = CheckTask.fromJson({
            ...realTask.toJson(),
            'items': [
              for (final (index, item) in realTask.scoredItems.indexed)
                index == emailIndex ? fixtureItem : item.toJson(),
            ],
          });
          form = CheckTest(
            id: form.id,
            kind: form.kind,
            languageCode: form.languageCode,
            papers: [
              CheckPaper(
                id: 'four-option-reading',
                skill: CheckSkill.reading,
                timeLimitSeconds: 600,
                maxPoints: sieleMaxSkillPoints,
                tasks: [task],
              ),
            ],
          );
        }
        final progress = await openReading(
          tester,
          form,
          0,
          itemIndex: emailIndex,
        );
        final passage = find.byKey(Key('check-passage-${item.passageId}'));
        final next = find.byKey(const Key('check-next-item'));
        final footerRect = tester.getRect(next);
        await scrollToEnd(tester, passageScroll);
        expect(
          tester.getRect(passage).bottom,
          lessThan(tester.getRect(dock).top),
        );
        expect(position(tester, optionScroll).pixels, 0);

        await tester.ensureVisible(option(2));
        await tester.pumpAndSettle();
        expectOption(tester, 2);
        final options = position(tester, optionScroll);
        if (options.maxScrollExtent > 0) {
          await scrollToEnd(tester, optionScroll);
        }
        if (optionCount == 4) expectOption(tester, 3);
        await tester.tapAt(
          tester.getRect(option(optionCount - 1)).bottomCenter -
              const Offset(0, 3),
        );
        await tester.pumpAndSettle();
        expect(
          progress.skillCheckInProgress(CheckSkill.reading)!.answers,
          contains(item.id),
        );
        expect(tester.getRect(next), footerRect);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(position(tester, passageScroll).pixels, 0);
        expect(position(tester, optionScroll).pixels, 0);
      });
    }

    testWidgets('desktop Reading Task 2 clears the final passage line', (
      tester,
    ) async {
      _setViewport(tester, const Size(1280, 800));
      final form = loadRealSpanishLevelCheck();
      final task = form.paperFor(CheckSkill.reading)!.tasks[1];
      await openReading(tester, form, 1);

      final viewport = tester.getRect(passageScroll);
      final dockRect = tester.getRect(dock);
      expect(viewport.right, lessThan(dockRect.left));
      expect(viewport.top, dockRect.top);
      expect(viewport.bottom, dockRect.bottom);
      expect(viewport.width, dockRect.width);
      expect((viewport.left + dockRect.right) / 2, 640);
      expect(position(tester, optionScroll).pixels, 0);
      await scrollToEnd(tester, passageScroll);
      final lastParagraph = task.passages.single.text!.trim().split('\n').last;
      final render = tester.renderObject<RenderParagraph>(
        find.text(lastParagraph),
      );
      final lastLine = render
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: lastParagraph.length),
          )
          .last
          .toRect();
      expect(
        render.localToGlobal(lastLine.topLeft).dy,
        greaterThan(viewport.top),
      );
      expect(
        render.localToGlobal(lastLine.bottomRight).dy,
        lessThan(viewport.bottom - 32),
      );
      expect(position(tester, optionScroll).pixels, 0);
      expect(
        find.byKey(const Key('check-next-item')).hitTestable(),
        findsOneWidget,
      );
    });

    for (final size in [const Size(1280, 800), const Size(390, 844)]) {
      testWidgets(
        'Reading Task 4 and Task 5 transition at ${size.width.toInt()}px',
        (tester) async {
          _setViewport(tester, size);
          final form = loadRealSpanishLevelCheck();
          final task = form.paperFor(CheckSkill.reading)!.tasks[3];
          final progress = await openReading(tester, form, 3);
          final next = find.byKey(const Key('check-next-item'));
          final desktop = size.width == 1280;
          if (desktop) {
            final thumb = find.byKey(const ValueKey('noche_segmented_thumb'));
            for (final index in [1, 0, 1, 0]) {
              final label = find.text(task.passages[index].title!);
              await tester.tap(label);
              await tester.pump();
              final tab = find.ancestor(
                of: label,
                matching: find.byType(Pressable),
              );
              expect(tester.getRect(thumb), tester.getRect(tab));
              expect(
                tester.widget<Text>(label).style!.color,
                NocheColors.ground,
              );
              expect(
                find.byKey(Key('check-passage-${task.passages[index].id}')),
                findsOneWidget,
              );
              expect(position(tester, passageScroll).pixels, 0);
            }
            for (var i = 0; i < 5; i++) {
              expectOption(tester, i);
            }
          } else {
            await scrollToEnd(tester, optionScroll);
            expect(position(tester, passageScroll).pixels, 0);
            expectOption(tester, 4);
          }
          final footerRect = tester.getRect(next);
          await tester.tapAt(
            tester.getRect(option(4)).bottomCenter - const Offset(0, 3),
          );
          await tester.pumpAndSettle();
          expect(find.text('1 · E'), findsOneWidget);
          expect(tester.getRect(option(4)).bottom, lessThan(footerRect.top));
          expect(tester.getRect(next), footerRect);

          for (final (index, item) in task.scoredItems.indexed) {
            await _tapCorrectOptionForItem(tester, item);
            if (index < task.scoredItems.length - 1) {
              await _tapKey(tester, 'check-next-item', settle: true);
              expect(position(tester, optionScroll).pixels, 0);
            }
          }
          await scrollToEnd(tester, passageScroll);
          if (desktop) expectOption(tester, 4);
          await _finishCurrentTaskViaSheet(tester);
          expect(find.text(CheckWording.taskFinished(4)), findsOneWidget);
          await _tapKey(tester, 'check-jump-start', settle: true);
          expect(position(tester, passageScroll).pixels, 0);
          expect(position(tester, optionScroll).pixels, 0);
          expect(
            progress.skillCheckInProgress(CheckSkill.reading)!.taskIndex,
            4,
          );
          for (var i = 0; i < 3; i++) {
            expect(
              find.descendant(
                of: option(i),
                matching: find.text(String.fromCharCode(65 + i)),
              ),
              findsOneWidget,
            );
          }

          void expectGapVisible(int gap) {
            final chip = find.byKey(Key('check-gap-$gap'));
            final viewport = tester.getRect(passageScroll);
            final rect = tester.getRect(chip);
            expect(
              rect.top,
              greaterThanOrEqualTo(viewport.top),
              reason: 'gap $gap',
            );
            expect(
              rect.bottom,
              lessThanOrEqualTo(viewport.bottom - 24),
              reason: 'gap $gap',
            );
            expect(chip.hitTestable(), findsOneWidget);
          }

          for (var gap = 2; gap <= 12; gap++) {
            await _tapKey(tester, 'check-next-item', settle: true);
            if (gap >= 10) expectGapVisible(gap);
          }
          position(tester, passageScroll).jumpTo(0);
          await tester.pump(const Duration(seconds: 1));
          expect(position(tester, passageScroll).pixels, 0);
          await _tapKey(tester, 'check-prev-item', settle: true);
          expectGapVisible(11);
          await _tapKey(tester, 'check-prev-item', settle: true);
          expectGapVisible(10);
          await _tapKey(tester, 'check-next-item', settle: true);
          await _tapKey(tester, 'check-next-item', settle: true);
          await tester.tap(option(0).hitTestable());
          await tester.pumpAndSettle();
          expectGapVisible(12);

          await _leaveRunnerViaSheet(tester);
          await _openSkillCard(tester, CheckSkill.reading);
          expect(
            progress.skillCheckInProgress(CheckSkill.reading)!.itemIndex,
            11,
          );
          expectGapVisible(12);
        },
      );
    }

    for (final taskIndex in [0, 1]) {
      testWidgets(
        'Writing Task ${taskIndex + 1} releases its focused editor on route removal',
        (tester) async {
          _setViewport(tester, const Size(390, 844));
          final form = loadRealSpanishLevelCheck();
          final task = form.paperFor(CheckSkill.writing)!.tasks[taskIndex];
          final progress = _TestCheckProgressStore();
          final module = CheckModule(levelCheck: form);
          final services = fakeServices(progress: progress);
          final nav = GlobalKey<NavigatorState>();
          // Like the app route, this runner has no resizing Scaffold ancestor.
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: nav,
              home: const SizedBox.expand(),
              routes: {
                '/nivel': (_) =>
                    module.screenFor(const LevelCheckRoute(), services)!,
              },
            ),
          );
          unawaited(nav.currentState!.pushNamed('/nivel'));
          await tester.pumpAndSettle();
          await _openSkillCard(tester, CheckSkill.writing);

          final editor = find.byType(TextField, skipOffstage: false);
          final editable = find.byType(EditableText, skipOffstage: false);
          final scrollView = find.byKey(const Key('writing-scroll'));
          final submit = find.byKey(const Key('writing-finish'));
          final draft = List.generate(
            30,
            (i) => 'Draft line ${i + 1}',
          ).join('\n');
          if (taskIndex == 1) {
            await tester.enterText(editor, 'Draft for Task 1');
            final taskOne = tester.state<EditableTextState>(editable);
            const selection = TextSelection(baseOffset: 1, extentOffset: 5);
            taskOne.widget.controller.selection = selection;
            await _tapKey(tester, 'writing-next-task', settle: true);
            expect(taskOne.mounted, isFalse);
            expect(editor, findsNothing);
            expect(tester.testTextInput.hasAnyClients, isFalse);
            await tester.tap(find.text(CheckWording.taskLabel(1)));
            await tester.pumpAndSettle();
            final restored = tester.widget<TextField>(editor).controller!;
            expect(restored.text, 'Draft for Task 1');
            expect(restored.selection, selection);
            await _tapKey(tester, 'writing-next-task', settle: true);
            await _tapKey(tester, 'writing-choice-1', settle: true);
          }
          expect(editor, findsOneWidget);
          expect(editable, findsOneWidget);
          expect(position(tester, scrollView).pixels, 0);
          expect(
            tester.getRect(find.text(task.instructions)).top,
            greaterThanOrEqualTo(tester.getRect(scrollView).top),
          );
          await scrollToEnd(tester, scrollView);
          final height = tester.getSize(editor).height;
          final editorBottom = tester.getRect(editor).bottom;
          expect(
            editorBottom + 32,
            lessThanOrEqualTo(tester.getRect(scrollView).bottom),
          );
          expect(editorBottom, lessThan(tester.getRect(submit).top));
          await tester.enterText(editor, draft);
          await tester.pumpAndSettle();
          expect(tester.getSize(editor).height, lessThanOrEqualTo(height + 64));
          final editorScroll = tester.state<ScrollableState>(
            find.descendant(of: editor, matching: find.byType(Scrollable)),
          );
          expect(editorScroll.position.maxScrollExtent, greaterThan(0));
          expect(tester.testTextInput.hasAnyClients, isTrue);
          expect(
            tester.testTextInput.setClientArgs,
            isNot(contains('autofill')),
          );

          tester.view.viewInsets = const FakeViewPadding(bottom: 290);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          final dockRect = tester.getRect(
            find.byKey(const Key('writing-dock')),
          );
          expect(dockRect.bottom, 844 - 290);
          await scrollToEnd(tester, scrollView);
          expect(editor.hitTestable(), findsOneWidget);
          expect(
            tester.getRect(editor).bottom + 32,
            lessThanOrEqualTo(tester.getRect(scrollView).bottom),
          );
          expect(submit.hitTestable(), findsOneWidget);
          expect(tester.testTextInput.hasAnyClients, isTrue);

          nav.currentState!.pop();
          await tester.pumpAndSettle();
          expect(editor, findsNothing);
          expect(editable, findsNothing);
          expect(tester.testTextInput.hasAnyClients, isFalse);
          expect(
            progress.skillCheckInProgress(CheckSkill.writing)!.answers,
            containsPair(task.scoredItems.first.id, draft),
          );
        },
      );
    }

    testWidgets(
      'phone Your level scrolls Speaking clear of the pinned action',
      (tester) async {
        _setViewport(tester, const Size(390, 844));
        final progress = _TestCheckProgressStore();
        for (final skill in [
          CheckSkill.listening,
          CheckSkill.writing,
          CheckSkill.speaking,
        ]) {
          progress.saveSkillCheckResult(
            SkillCheckResult.fromSielePoints(
              skill: skill,
              points: 145,
              completedAtMs: 1,
            ),
          );
        }
        await _pumpLevelCheck(
          tester,
          fakeServices(progress: progress),
          loadRealSpanishLevelCheck(),
        );
        await _openSkillCard(tester, CheckSkill.speaking);
        final scroll = find.byKey(const Key('check-results-scroll'));
        final back = find.byKey(const Key('check-result-back-skills'));
        final speaking = find.byKey(const Key('check-result-row-speaking'));
        final footer = tester.getRect(back);
        await scrollToEnd(tester, scroll);
        final row = tester.getRect(speaking);
        final viewport = tester.getRect(scroll);
        expect(row.top, greaterThan(viewport.top));
        expect(row.bottom + 48, lessThan(viewport.bottom));
        expect(speaking.hitTestable(), findsOneWidget);
        expect(tester.getRect(back), footer);
        expect(back.hitTestable(), findsOneWidget);
      },
    );
  });

  group('Writing runner', () {
    testWidgets(
      'live word count, accent keys, task switching, choice reset, leave/resume, and finish save Writing result',
      (tester) async {
        final progress = _TestCheckProgressStore();
        await _pumpLevelCheck(
          tester,
          fakeServices(progress: progress),
          buildTestLevelCheck(),
        );
        await _openSkillCard(tester, CheckSkill.writing);

        expect(find.text(CheckWording.taskOf(1, 2)), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('writing-word-count'))).data,
          '0',
        );

        const task1Draft =
            'Hello Daniel! Welcome to the building. I live upstairs near the '
            'bakery and can recommend the corner cafe across from the park '
            'for warm soup and fresh bread on weekends.';
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          task1Draft,
        );
        await tester.pump();

        expect(
          int.parse(
            tester
                .widget<Text>(find.byKey(const Key('writing-word-count')))
                .data!,
          ),
          30,
        );

        await _tapKey(tester, 'writing-accent-á');
        String currentInput() => tester
            .widget<TextField>(find.byKey(const Key('writing-input')))
            .controller!
            .text;
        expect(currentInput().endsWith('á'), isTrue);

        // Switch to Task 2, test prompt choice reset, then draft Task 2.
        await _tapKey(tester, 'writing-next-task', settle: true);
        expect(find.text(CheckWording.taskOf(2, 2)), findsOneWidget);
        expect(find.byKey(const Key('writing-choice-0')), findsOneWidget);
        expect(find.byKey(const Key('writing-choice-1')), findsOneWidget);

        await _tapKey(tester, 'writing-choice-0', settle: true);
        expect(find.byKey(const Key('writing-change-choice')), findsOneWidget);
        await _tapKey(tester, 'writing-change-choice', settle: true);
        expect(find.byKey(const Key('writing-choice-1')), findsOneWidget);
        await _tapKey(tester, 'writing-choice-1', settle: true);

        const task2Draft =
            'Testing a shorter workweek helps employees balance family duties '
            'and rest while maintaining steady output when teams coordinate clear '
            'schedules across office and neighborhood businesses.';
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          task2Draft,
        );
        await tester.pump();

        // Switch back to Task 1, leave mid-skill, and resume.
        await tester.tap(find.text(CheckWording.taskLabel(1)));
        await tester.pumpAndSettle();
        expect(currentInput(), '$task1Draftá');

        await _leaveRunnerViaSheet(tester);
        expect(progress.skillCheckInProgress(CheckSkill.writing), isNotNull);

        await _openSkillCard(tester, CheckSkill.writing);
        expect(currentInput(), '$task1Draftá');

        // Finish Writing via confirm sheet and check task word summaries.
        await _tapKey(tester, 'writing-finish', settle: true);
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

        await _tapKey(tester, 'writing-finish-confirm', settle: true);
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
      _setCompactViewport(tester);
      await _pumpLevelCheck(tester, fakeServices(), buildTestLevelCheck());
      await _openSkillCard(tester, CheckSkill.writing);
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

    Future<void> chooseAndRecord(
      WidgetTester tester,
      int choiceIdx, {
      bool hasPrep = false,
      int audioQuestions = 0,
    }) async {
      await _tapKey(tester, 'speaking-choice-$choiceIdx');
      await _tapKey(tester, 'speaking-choice-continue');
      if (hasPrep) await _tapKey(tester, 'speaking-prep-continue');
      if (audioQuestions > 0) {
        await _answerSpeakingAudioQuestions(tester, audioQuestions);
      } else {
        await tester.pump(const Duration(milliseconds: 500));
        await _tapKey(tester, 'speaking-finish-answer');
      }
    }

    testWidgets('plays the sound-test clip once before each microphone test', (
      tester,
    ) async {
      final clips = _PendingSoundTestClipPlayer();
      final speech = FakeSpeechListener(
        results: ['none', 'hello'],
        instant: true,
      );
      final progress = _TestCheckProgressStore();
      await _pumpLevelCheck(
        tester,
        fakeServices(clips: clips, speech: speech, progress: progress),
        _buildSingleRecordSpeakingTest(),
        soundTestClipId: 'mic-check',
      );
      await _openSkillCard(tester, CheckSkill.speaking, settle: false);
      await tester.pump();
      expect(clips.calls, ['unlock', 'preload', 'play']);
      expect(find.text(CheckWording.speakingTestStatusPlaying), findsOneWidget);
      expect(find.byKey(const Key('speaking-test-finish-rec')), findsNothing);
      expect(find.byKey(const Key('speaking-test-start')), findsNothing);
      expect(speech.listens, isEmpty);
      expect(progress.saveResultCalls, 0);

      clips.playback.single.complete(true);
      await tester.pumpAndSettle();
      expect(speech.listens, hasLength(1));
      await _tapKey(tester, 'speaking-test-redo');
      expect(clips.calls, [
        'unlock',
        'preload',
        'play',
        'unlock',
        'preload',
        'play',
      ]);
      expect(speech.listens, hasLength(1));
      expect(find.text(CheckWording.speakingTestStatusPlaying), findsOneWidget);
      clips.playback.last.complete(true);
      await tester.pumpAndSettle();
      expect(clips.played, ['mic-check', 'mic-check']);
      expect(speech.listens, hasLength(2));
      expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);
      expect(progress.saveResultCalls, 0);
    });

    testWidgets(
      'leaving during sound-test preload prevents playback and listening',
      (tester) async {
        final preload = Completer<List<String>>();
        final clips = _PendingPreloadClipPlayer(
          onPreload: (_) => preload.future,
        );
        final speech = FakeSpeechListener(instant: true);
        await _pumpLevelCheck(
          tester,
          fakeServices(clips: clips, speech: speech),
          _buildSingleRecordSpeakingTest(),
          soundTestClipId: 'mic-check',
        );
        await _openSkillCard(tester, CheckSkill.speaking, settle: false);
        await tester.pump();
        expect(clips.preloaded, ['mic-check']);
        await _tapKey(tester, 'check-runner-close', settle: true);
        preload.complete([]);
        await tester.pumpAndSettle();
        expect(clips.played, isEmpty);
        expect(speech.listens, isEmpty);
      },
    );

    testWidgets(
      'disposing during sound-test playback stops it without listening',
      (tester) async {
        final clips = _PendingSoundTestClipPlayer();
        final speech = FakeSpeechListener(instant: true);
        await _pumpLevelCheck(
          tester,
          fakeServices(clips: clips, speech: speech),
          _buildSingleRecordSpeakingTest(),
          soundTestClipId: 'mic-check',
        );
        await _openSkillCard(tester, CheckSkill.speaking, settle: false);
        await tester.pump();
        expect(clips.played, ['mic-check']);
        final stops = clips.stops;
        await tester.pumpWidget(const SizedBox());
        expect(clips.stops, greaterThan(stops));
        clips.playback.single.complete(false);
        await tester.pumpAndSettle();
        expect(speech.listens, isEmpty);
      },
    );

    testWidgets('unavailable sound-test audio still allows a mic test', (
      tester,
    ) async {
      final clips = FakeClipPlayer()..failing = {'mic-check'};
      final speech = FakeSpeechListener(results: ['hello'], instant: true);
      await _pumpLevelCheck(
        tester,
        fakeServices(clips: clips, speech: speech),
        _buildSingleRecordSpeakingTest(),
        soundTestClipId: 'mic-check',
      );
      await _openSkillCard(tester, CheckSkill.speaking);
      expect(clips.preloaded, ['mic-check']);
      expect(clips.played, isEmpty);
      expect(speech.listens, hasLength(1));
      expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);
    });

    testWidgets(
      'level-check choice and context cards render only valid dedicated pictures',
      (tester) async {
        final real = loadRealSpanishLevelCheck()
            .paperFor(CheckSkill.speaking)!
            .tasks[1];
        final option = real.passages.first;
        final test = CheckTest(
          id: 'picture-check',
          kind: CheckKind.levelCheck,
          languageCode: 'es',
          papers: [
            CheckPaper(
              id: 'pictures',
              skill: CheckSkill.speaking,
              timeLimitSeconds: 600,
              maxPoints: sieleMaxSkillPoints,
              tasks: [
                CheckTask(
                  id: real.id,
                  number: 1,
                  kind: real.kind,
                  targetLevel: real.targetLevel,
                  title: real.title,
                  instructions: real.instructions,
                  prepSeconds: real.prepSeconds,
                  choosePromptCount: 1,
                  passages: [
                    CheckPassage(
                      id: option.id,
                      title: option.title,
                      text: option.text,
                      picture: '  ${option.picture}  ',
                    ),
                    CheckPassage(
                      id: 'invalid',
                      title: 'Invalid picture',
                      picture: 'word_assets/../book.png',
                    ),
                  ],
                  items: real.scoredItems,
                ),
              ],
            ),
          ],
        );
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final paths = <String>[];
        final urls = <String>[];
        final clips = FakeClipPlayer();
        final progress = _TestCheckProgressStore()
          ..saveSkillCheckInProgress(
            SkillCheckInProgress(
              skill: CheckSkill.speaking,
              testId: test.id,
              taskIndex: 0,
              itemIndex: 0,
              answers: const {},
              elapsedSeconds: 0,
              startedAtMs: 0,
              updatedAtMs: 0,
            ),
          );
        await _pumpLevelCheck(
          tester,
          fakeServices(progress: progress, clips: clips),
          test,
          soundTestClipId: 'mic-check',
          imageUrl: (path) {
            paths.add(path);
            return 'example.test/level/$path';
          },
          imageProvider: (url) {
            urls.add(url);
            return MemoryImage(examPng);
          },
        );
        await _openSkillCard(tester, CheckSkill.speaking);
        expect(clips.unlocked, isFalse);
        expect(clips.preloaded, isEmpty);
        expect(find.text(ExamWording.pictureNotLoaded), findsOneWidget);
        final choiceImage = tester.widget<Image>(find.byType(Image));
        expect(choiceImage.filterQuality, FilterQuality.medium);
        expect(choiceImage.isAntiAlias, isTrue);
        expect(choiceImage.width, 130);
        expect(choiceImage.height, 130);
        expect(paths.toSet(), {option.picture});
        expect(urls.toSet(), {'example.test/level/${option.picture}'});

        paths.clear();
        urls.clear();
        await _tapKey(tester, 'speaking-choice-0');
        await _tapKey(tester, 'speaking-choice-continue');
        final contextImage = tester.widget<Image>(find.byType(Image));
        expect(contextImage.filterQuality, FilterQuality.medium);
        expect(contextImage.isAntiAlias, isTrue);
        expect(contextImage.width, 160);
        expect(contextImage.height, 160);
        expect(paths.toSet(), {option.picture});
        expect(urls.toSet(), {'example.test/level/${option.picture}'});
      },
    );

    testWidgets(
      'echoing chosen scenarios stops Speaking and saves a low score',
      (tester) async {
        final test = loadRealSpanishLevelCheck();
        final paper = test.paperFor(CheckSkill.speaking)!;
        final task = paper.tasks[2];
        final transcripts = [
          task.scoredItems.first.options.first.text!,
          task.scoredItems.last.options.last.text!,
        ];
        final speech = FakeSpeechListener(results: transcripts);
        final progress = _TestCheckProgressStore()
          ..saveSkillCheckInProgress(
            SkillCheckInProgress(
              skill: CheckSkill.speaking,
              testId: test.id,
              taskIndex: 2,
              itemIndex: 0,
              answers: const {},
              elapsedSeconds: 0,
              startedAtMs: 0,
              updatedAtMs: 0,
            ),
          );
        await _pumpLevelCheck(
          tester,
          fakeServices(progress: progress, speech: speech),
          test,
        );
        await _openSkillCard(tester, CheckSkill.speaking);
        for (final choice in [0, 1]) {
          await _tapKey(tester, 'speaking-choice-$choice');
          await _tapKey(tester, 'speaking-choice-continue');
          await tester.pump(const Duration(milliseconds: 500));
          await _tapKey(tester, 'speaking-finish-answer');
        }
        await tester.pumpAndSettle();
        expect(
          find.text(CheckWording.enoughSkillTitle('speaking')),
          findsOneWidget,
        );
        expect(speech.listens, hasLength(2));
        expect(progress.saveResultCalls, 1);
        final result = progress.skillCheckResult(CheckSkill.speaking)!;
        expect(result.level, CheckLevel.belowA1);
        final echoWeight = task.scoredItems.fold<num>(
          0,
          (sum, item) => sum + item.points,
        );
        final paperWeight = paper.tasks
            .expand((task) => task.scoredItems)
            .fold<num>(0, (sum, item) => sum + item.points);
        expect(
          result.points,
          (0.05 * echoWeight / paperWeight * paper.maxPoints).round(),
        );
      },
    );

    testWidgets(
      'unavailable mic shows clear gate without bypass, retries when available, and other 3 skills still work',
      (tester) async {
        final speech = FakeSpeechListener(isAvailable: false, instant: true);
        final services = fakeServices(
          progress: _TestCheckProgressStore(),
          speech: speech,
          clips: FakeClipPlayer(),
        );

        await _pumpLevelCheck(tester, services, buildTestLevelCheck());
        await _openSkillCard(tester, CheckSkill.speaking);

        expect(
          find.byKey(const Key('speaking-mic-unavailable')),
          findsOneWidget,
        );
        expect(find.text(CheckWording.micNeededTitle), findsOneWidget);
        expectNoSelfReportButton();

        // Return to Level Check and confirm Writing still launches normally.
        await _tapKey(tester, 'speaking-mic-back', settle: true);
        await _openSkillCard(tester, CheckSkill.writing);
        expect(find.byKey(const Key('writing-input')), findsOneWidget);

        // Leave Writing, re-enter Speaking while mic is still off, then flip mic on.
        await _leaveRunnerViaSheet(tester);
        await _openSkillCard(tester, CheckSkill.speaking);
        expect(
          find.byKey(const Key('speaking-mic-unavailable')),
          findsOneWidget,
        );

        speech.isAvailable = true;
        speech.results.add('hello testing microphone');
        await _tapKey(tester, 'speaking-mic-retry', settle: true);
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

        await _pumpLevelCheck(tester, services, buildTestLevelCheck());
        await _passSpeakingMicTest(tester);

        await _answerSpeakingAudioQuestions(tester, 4);
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);

        await _leaveRunnerViaSheet(tester);
        expect(
          progress.skillCheckInProgress(CheckSkill.speaking)?.taskIndex,
          1,
        );

        // Resume Speaking -> skips mic test and lands directly on Task 2.
        await _openSkillCard(tester, CheckSkill.speaking);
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
        await _pumpLevelCheck(
          tester,
          fakeServices(speech: speech),
          buildTestLevelCheck(),
        );
        await _openSkillCard(tester, CheckSkill.speaking, settle: false);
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
            'My name is Elena and I live near the sunny coast with family',
            'On weekends I visit my grandparents, cook lunch, and walk outdoors',
            'My apartment has two sunny bedrooms, a kitchen, and a quiet balcony',
            'Last Sunday I met old friends at the bakery and read a novel',
            'In this cafe scene two friends sit by a window sharing coffee, '
                'smiling comfortably while talking about weekend plans together',
            'Hi Marco, thank you for inviting me on Saturday evening. Sadly I '
                'must work late, so could we meet Sunday morning for breakfast?',
            'Hello, I bought these running shoes yesterday with the receipt, and '
                'they feel too narrow. Could I exchange them for a larger size?',
            'Families move to inland towns because remote work lets them keep '
                'office salaries while enjoying cleaner air and affordable homes',
            'Living in a small village lowers housing expenses, though families '
                'must plan carefully around fewer clinics and limited bus service',
            'Local councils can balance growth by funding neighborhood schools and '
                'small shops so longtime residents benefit alongside newcomers',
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
        final progress = _TestCheckProgressStore();
        final services = fakeServices(
          progress: progress,
          speech: speech,
          clips: FakeClipPlayer(),
        );

        await _pumpLevelCheck(tester, services, buildTestLevelCheck());
        await _openSkillCard(tester, CheckSkill.speaking, settle: false);
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.byKey(const Key('speaking-test-start')), findsNothing);
        expect(find.byKey(const Key('speaking-test-redo')), findsOneWidget);
        expectNoSelfReportButton();

        // Retry mic test -> hears speech -> Start speaking becomes available.
        await _tapKey(tester, 'speaking-test-redo');
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('speaking-test-start')), findsOneWidget);

        await _tapKey(tester, 'speaking-test-start');
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(CheckWording.endOfQuestion), findsOneWidget);
        expect(find.text(CheckWording.hearOnceMore), findsOneWidget);

        // Hear Q1 once more -> becomes "Heard twice" and disabled after 2 plays.
        await _tapKey(tester, 'speaking-hear-again');
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(CheckWording.heardTwice), findsOneWidget);

        // Answer Q1..Q4 in Task 1.
        for (var q = 0; q < 4; q++) {
          await _tapKey(tester, 'speaking-answer-now');
          await tester.pump(const Duration(milliseconds: 500));
          await _tapKey(tester, 'speaking-finish-answer');
          if (q < 3) await tester.pump(const Duration(milliseconds: 150));
        }

        // Tasks 2..5
        expect(find.text(CheckWording.taskOf(2, 5)), findsOneWidget);
        await chooseAndRecord(tester, 0, hasPrep: true);

        expect(find.text(CheckWording.taskOf(3, 5)), findsOneWidget);
        for (var rp = 0; rp < 2; rp++) {
          await chooseAndRecord(tester, rp);
        }

        expect(find.text(CheckWording.taskOf(4, 5)), findsOneWidget);
        await chooseAndRecord(tester, 0, hasPrep: true, audioQuestions: 3);

        expect(find.text(CheckWording.taskOf(5, 5)), findsOneWidget);
        await chooseAndRecord(tester, 1);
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

        await _pumpLevelCheck(tester, services, buildTestLevelCheck());
        await _passSpeakingMicTest(tester);
        await _answerSpeakingAudioQuestions(
          tester,
          4,
          recordWait: const Duration(milliseconds: 550),
          expectRetryOnFirst: true,
        );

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
      _setCompactViewport(tester);
      final speech = FakeSpeechListener(
        results: ['hello testing', 'my name is ana and i live in a quiet town'],
      );
      await _pumpLevelCheck(
        tester,
        fakeServices(speech: speech, clips: FakeClipPlayer()),
        buildTestLevelCheck(),
      );

      await _openSkillCard(tester, CheckSkill.speaking, settle: false);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const Key('speaking-test-start'))).bottom,
        lessThanOrEqualTo(640),
      );

      await _tapKey(tester, 'speaking-test-start');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await _tapKey(tester, 'speaking-answer-now');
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
          (_) => _FakeSpeechTurn(
            delay: const Duration(milliseconds: 50),
            result: SpeechResult(
              alternatives: ['mic test ok'],
              confidence: 0.9,
            ),
          ),
          (_) => _FakeSpeechTurn(
            resultOnCancel: SpeechResult(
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

        await _pumpLevelCheck(
          tester,
          services,
          _buildSingleRecordSpeakingTest(responseSeconds: 30),
        );
        await _passSpeakingMicTest(
          tester,
          micWait: const Duration(milliseconds: 60),
        );
        expect(find.byKey(const Key('speaking-finish-answer')), findsOneWidget);

        await _tapKey(tester, 'speaking-finish-answer', settle: true);
        expect(
          find.text(CheckWording.allSkillTitle('speaking')),
          findsOneWidget,
        );
        expect(
          progress.skillCheckResult(CheckSkill.speaking)?.points,
          greaterThan(0),
        );
      },
    );

    testWidgets(
      'record timer expiry waits for speechFinishGrace and captures transcript arriving 50ms after limit',
      (tester) async {
        final speech = _ScriptedTurnSpeechListener([
          (_) => _FakeSpeechTurn(
            delay: const Duration(milliseconds: 50),
            result: SpeechResult(
              alternatives: ['mic test ok'],
              confidence: 0.9,
            ),
          ),
          (limit) => _FakeSpeechTurn(
            delay: limit + const Duration(milliseconds: 50),
            result: SpeechResult(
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

        await _pumpLevelCheck(
          tester,
          services,
          _buildSingleRecordSpeakingTest(responseSeconds: 2),
        );
        await _passSpeakingMicTest(
          tester,
          micWait: const Duration(milliseconds: 60),
        );
        expect(find.byKey(const Key('speaking-finish-answer')), findsOneWidget);

        // Expire the 2-second record timer, then advance inside speechFinishGrace.
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(
          find.text(CheckWording.allSkillTitle('speaking')),
          findsOneWidget,
        );
        expect(
          progress.skillCheckResult(CheckSkill.speaking)?.points,
          greaterThan(0),
        );
      },
    );
  });

  group('End-to-end 4-skill placement flow', () {
    Future<void> answerTaskWrongly(WidgetTester tester, CheckTask task) async {
      for (var i = 0; i < task.scoredItems.length; i++) {
        final item = task.scoredItems[i];
        final opts = item.options.isNotEmpty
            ? item.options
            : task.sharedOptions;
        final wrong = opts.firstWhere(
          (o) => o.id != item.answerKey.correctOptionId,
        );
        final target = find.descendant(
          of: find.byKey(const Key('check-question-dock')),
          matching: find.text(wrong.text!),
        );
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pump();
        if (i < task.scoredItems.length - 1) {
          await _tapKey(tester, 'check-next-item');
        }
      }
      await _finishCurrentTaskViaSheet(tester);
      expect(find.byKey(const Key('check-end-primary')), findsOneWidget);
    }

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

        await _pumpLevelCheck(
          tester,
          services,
          testModel,
          soundTestClipId: 'sound-test-clip',
        );

        // 1. Reading: answer all Task 1 items wrongly so it finishes quickly.
        await _tapKey(tester, 'check-start-primary', settle: true);
        await answerTaskWrongly(
          tester,
          testModel.paperFor(CheckSkill.reading)!.tasks.first,
        );

        // 2. Next: Listening (sound test -> Task 1 wrong answers -> stops early).
        await _tapKey(tester, 'check-end-primary');
        await tester.pump();
        await _tapKey(tester, 'check-sound-start');
        await answerTaskWrongly(
          tester,
          testModel.paperFor(CheckSkill.listening)!.tasks.first,
        );

        // 3. Next: Writing.
        await _tapKey(tester, 'check-end-primary', settle: true);
        await tester.enterText(
          find.byKey(const Key('writing-input')),
          'Hello Daniel, welcome! There is a bakery on the corner and a park nearby.',
        );
        await tester.pump();
        await _tapKey(tester, 'writing-finish', settle: true);
        await _tapKey(tester, 'writing-finish-confirm', settle: true);
        expect(find.byKey(const Key('check-end-primary')), findsOneWidget);

        // 4. Next: Speaking (mic test -> Task 1 -> stops early).
        await _tapKey(tester, 'check-end-primary');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await _tapKey(tester, 'speaking-test-start');
        await _answerSpeakingAudioQuestions(
          tester,
          4,
          recordWait: const Duration(milliseconds: 550),
        );
        await tester.pumpAndSettle();

        // All 4 done -> primary CTA is "See your level".
        expect(find.text(CheckWording.seeYourLevel), findsOneWidget);
        await _tapKey(tester, 'check-end-primary', settle: true);

        expect(find.byKey(const Key('check-placement-card')), findsOneWidget);
        for (final skill in CheckSkill.values) {
          expect(
            find.byKey(Key('check-result-row-${skill.name}')),
            findsOneWidget,
          );
        }
        expect(progress.skillCheckResults.length, 4);
      },
    );
  });
}
