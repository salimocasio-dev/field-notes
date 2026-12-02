// The level check screen on the fakes: one test for each thing historia/tools/nivel_check.py looks at (the items
// asked, the result, the card on the end screen, the records), the old script's name for it in the test's name;
// and the module's two routes.
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/feature_review.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/level_check.dart';
import 'package:feature_review/src/ui/level_check_screen.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/review_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/fixture_catalog.dart';
import 'support/lab.dart';
import 'support/recording_store.dart';

void main() {
  Future<Lab> open(
    WidgetTester t, {
    LevelOptions o = const LevelOptions(),
  }) async {
    setPhone(t, 412, 915, 2.625);
    final lab = Lab(t, db: dbJson([]));
    await lab.openLevel(options: o);
    return lab;
  }

  Future<Lab> played(
    WidgetTester t,
    bool Function(int story, int k) right, {
    LevelOptions o = const LevelOptions(),
  }) async {
    final lab = await open(t, o: o);
    await lab.start();
    await lab.driveLevel(right);
    expect(lab.lv.screen, LessonScreen.end);
    return lab;
  }

  group('nivel_check', () {
    testWidgets(
      'nivel_check: the start screen says Level check and how long: 16 pictures · about 3 min, 16 segments',
      (t) async {
        await open(t);
        expect(find.text('Level check'), findsOneWidget);
        expect(find.text('16 pictures · about 3 min'), findsOneWidget);
        expect(
          t.widget<NocheDashes>(find.byType(NocheDashes)).states.length,
          16,
        );
        expect(find.byType(NochePlayDisc), findsOneWidget);
      },
    );

    testWidgets(
      'nivel_check: all right: the items asked go up the list by 4 (PASO) from the first',
      (t) async {
        final lab = await played(t, (s, k) => true);
        final idx = [for (final a in lab.lv.answers) a.i];
        expect(lab.lv.upStep, 4);
        expect(idx.take(11).toList(), [
          0,
          4,
          8,
          12,
          16,
          20,
          24,
          28,
          32,
          36,
          40,
        ]);
        expect(lab.lv.answers.every((a) => a.ok), isTrue);
      },
    );

    testWidgets(
      'nivel_check: all right: it stops when the last two items are right (before 16 items), the result is the first 35 stories',
      (t) async {
        final lab = await played(t, (s, k) => true);
        expect(lab.lv.answers.length, lessThan(16));
        expect(lab.lv.result!.frontier, 35);
      },
    );

    testWidgets(
      'nivel_check: four pictures to an item, one of them the one that fits; a touch shows a white ring on the touched one only (no right or wrong)',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.ready);
        expect(lab.choices.length, 4);
        expect(lab.lv.panels!.where((p) => p.right).length, 1);
        await lab.touchPicture(2);
        await lab.advance(100);
        expect(
          [for (final c in lab.choices) c.ring],
          [
            ChoiceRing.none,
            ChoiceRing.none,
            ChoiceRing.selected,
            ChoiceRing.none,
          ],
        );
        expect(
          lab.choices.any((c) => c.check || c.dim != ChoiceDim.none),
          isFalse,
        );
      },
    );

    testWidgets(
      'the four cells ask for pictures of 96 x 106, animated, the refs coqui_ui makes for the item (PictureRef.ofLevel)',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.ready);
        final panels = lab.lv.panels!;
        expect(panels.length, 4);
        final asked = [
          for (final a in lab.pictures.asked)
            if (panels.any((p) => identical(p.ref, a.ref))) a,
        ];
        expect(asked.length, 4, reason: 'one picture for each cell');
        for (final a in asked) {
          expect((a.width, a.height, a.animated), (96, 106, true));
        }
        final byWord = {for (final p in course.pairs) p.word: p};
        for (final p in panels) {
          // `nivel.<word>.<index>`: the item and the picture of it the cell shows
          final parts = p.ref.name!.split('.');
          expect(parts.first, 'nivel');
          final item = course.levelItems.firstWhere((q) => q.word == parts[1]);
          expect(
            p.ref,
            PictureRef.ofLevel(item, int.parse(parts[2]), pairs: byWord),
          );
        }
        // the four are the four pictures of one item, each once
        expect({for (final p in panels) p.ref.name!.split('.')[1]}.length, 1);
        expect(
          [for (final p in panels) int.parse(p.ref.name!.split('.')[2])]
            ..sort(),
          [0, 1, 2, 3],
        );
        // the pictures of the item that can come next were made ready the same way
        expect(lab.pictures.warmed, isNotEmpty);
        expect(
          lab.pictures.warmed.every((r) => r.name!.startsWith('nivel.')),
          isTrue,
        );
      },
    );

    testWidgets('nivel_check: touches before the sentence ends do not count', (
      t,
    ) async {
      final lab = await open(t);
      await lab.start();
      await lab.until(() => lab.lv.panels != null);
      await lab.touchPicture(0);
      await lab.touchPicture(3);
      expect(lab.lv.answers, isEmpty);
      expect(lab.choices.every((c) => c.ring == ChoiceRing.none), isTrue);
    });

    testWidgets(
      'nivel_check: right on the items of stories up to 11: the card says You already understand the first 11 stories., button To the map',
      (t) async {
        await played(t, (s, k) => s <= 11);
        expect(find.text('Level check done'), findsOneWidget);
        expect(
          find.text('You already understand the first 11 stories.'),
          findsOneWidget,
        );
        expect(find.text('To the map'), findsOneWidget);
      },
    );

    testWidgets(
      'nivel_check: right on story 1 only on real course places at beginning (1/4 could be guessing)',
      (t) async {
        final lab = await played(t, (s, k) => s <= 1);
        expect(lab.lv.result!.frontier, 0);
        expect(find.text('You start at the beginning.'), findsOneWidget);
        expect(lab.lv.result!.stories, isEmpty);
        expect(lab.lv.result!.words, isEmpty);
        expect(lab.store.words, isEmpty);
      },
    );

    testWidgets(
      'nivel_check: right on story 1 only (4/4): one story, singular',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final base = readFixture('course.json');
        final firstTen = [
          for (var i = 0; i < 10; i++)
            {
              ...(base['levelItems'] as List)[i] as Map<String, dynamic>,
              's': i < 4 ? 1 : 2,
            },
        ];
        final synthetic = FixtureCatalog({...base, 'levelItems': firstTen});
        final vt = VirtualTime(settler: t.idle);
        final store = RecordingStore(
          vt,
          clock: FakeClock(kNow),
          json: dbJson([]),
        );
        final clips = ScriptedClips(vt);
        final services = fakeServices(
          progress: store,
          course: synthetic,
          clips: clips,
          clock: vt,
          rng: FakeRng(1),
          nav: FakeNavigator(),
          pictures: FakePictureSource(),
        );
        final key = GlobalKey<LevelCheckScreenState>();
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: LevelCheckScreen(key: key, services: services, wait: vt.wait),
          ),
        );
        await vt.settle();
        await t.pump();
        await t.tap(find.byType(NochePlayDisc));
        await vt.settle();
        await t.pump();

        var acted = -1;
        for (
          var i = 0;
          i < 200000 && key.currentState!.session.screen != LessonScreen.end;
          i++
        ) {
          final lv = key.currentState!.session;
          final ps = lv.panels;
          if (ps != null && lv.ready && acted != lv.index) {
            acted = lv.index;
            final r = ps.indexWhere((p) => p.right);
            lv.touch((lv.currentStory ?? 0) <= 1 ? r : (r + 1) % 4);
          }
          if (!vt.fireNext()) break;
          await vt.settle();
        }
        await t.pump(const Duration(milliseconds: 400));

        final lv = key.currentState!.session;
        expect(lv.screen, LessonScreen.end);
        expect(lv.result!.frontier, 1);
        expect(
          find.text('You already understand the first 1 story.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'nivel_check: wrong every time: it stops after three misses and says You start at the beginning.',
      (t) async {
        final lab = await played(t, (s, k) => false);
        expect(lab.lv.answers.length, 3);
        expect(find.text('You start at the beginning.'), findsOneWidget);
        expect(lab.lv.result!.frontier, 0);
      },
    );

    testWidgets(
      'nivel_check: the button is NochePrimaryButton, and leads to the map',
      (t) async {
        final lab = await played(t, (s, k) => s <= 11);
        expect(find.byType(NochePrimaryButton), findsOneWidget);
        await t.tap(find.text('To the map'));
        await t.pump();
        expect(lab.nav.last, const TabRoute('map'));
      },
    );

    testWidgets(
      "nivel_check: records: the words of the first 11 stories are presumed (ear stage 3), those stories count as played",
      (t) async {
        final lab = await played(t, (s, k) => s <= 11);
        final r = lab.lv.result!;
        expect(r.stories.length, 11);
        expect(r.words, isNotEmpty);
        for (final w in r.words) {
          expect(lab.store.word(w)!.ear.etapa, 3);
          expect(lab.store.word(w)!.ear.presunta, 1);
        }
        for (final id in r.stories) {
          expect(lab.store.played(id), isTrue);
        }
        expect(lab.store.levelResult!['historias'], 11);
        final presume = lab.store.calls
            .where((c) => c['op'] == 'presume')
            .toList();
        expect(presume.length, 1);
      },
    );

    testWidgets(
      'nivel_check: wrong every time: no word is presumed, no story counted (PAL.presume with nothing)',
      (t) async {
        final lab = await played(t, (s, k) => false);
        expect(lab.store.words, isEmpty);
        expect(lab.store.levelResult!['historias'], 0);
      },
    );

    testWidgets(
      'nivel_check: todo=1: every item of the list is asked, in order (52), 52 segments',
      (t) async {
        final lab = await played(
          t,
          (s, k) => true,
          o: const LevelOptions(all: true),
        );
        expect(lab.lv.answers.length, 52);
        expect([
          for (final a in lab.lv.answers) a.i,
        ], List<int>.generate(52, (i) => i));
        expect(
          t.widget<NocheDashes>(find.byType(NocheDashes)).states.length,
          52,
        );
      },
    );

    testWidgets(
      'nivel_check: the close X goes back to where it was opened from',
      (t) async {
        final lab = await open(t);
        await t.tap(find.byType(NocheLessonCloseButton));
        await t.pump();
        expect(lab.nav.backs, 1);
      },
    );

    testWidgets('nivel_check: no page errors', (t) async {
      await played(t, (s, k) => s <= 6);
      expect(t.takeException(), isNull);
    });
  });

  group('the module', () {
    const module = ReviewModule();

    testWidgets(
      'answers ReviewRoute and LevelCheckRoute, has no tab, and is nobody else\'s',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final l = Lab(t, db: dbJson([]));
        expect(module.id, 'review');
        expect(module.tab(l.services), isNull);
        expect(
          module.screenFor(const ReviewRoute(), l.services),
          isA<ReviewScreen>(),
        );
        expect(
          module.screenFor(const ReviewRoute(practice: true), l.services),
          isA<ReviewScreen>(),
        );
        expect(
          module.screenFor(const LevelCheckRoute(), l.services),
          isA<LevelCheckScreen>(),
        );
        expect(module.screenFor(const TabRoute('words'), l.services), isNull);
        expect(module.screenFor(const StoryRoute('x'), l.services), isNull);
      },
    );

    testWidgets(
      'Repaso: the X goes to Palabras (cual.js: SALIDA) and stops the sound; the disc wakes the audio',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final d = dueRecs(3, kNow);
        final l = Lab(t, db: dbJson(d.recs));
        await l.openReview();
        await l.start();
        await l.until(() => l.s.speaking > 0);
        await t.tap(find.byType(NocheLessonCloseButton));
        await t.pump();
        expect(l.nav.last, const TabRoute('words'));
        expect(l.clips.stops, isNotEmpty);
      },
    );

    testWidgets('the sound button mutes and unmutes the clip player', (
      t,
    ) async {
      setPhone(t, 412, 915, 2.625);
      final l = Lab(t, db: dbJson([]));
      await l.openReview();
      expect(l.clips.muted, isFalse);
      await t.tap(find.byType(NocheLessonSoundButton));
      await t.pump();
      expect(l.clips.muted, isTrue);
      await t.tap(find.byType(NocheLessonSoundButton));
      await t.pump();
      expect(l.clips.muted, isFalse);
    });

    testWidgets(
      'the next ask\'s pictures are made ready while a sentence plays (PictureSource.warm)',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final d = dueRecs(3, kNow);
        final l = Lab(t, db: dbJson(d.recs));
        await l.openReview();
        await l.start();
        await l.until(() => l.s.speaking > 0);
        expect(l.pictures.warmed.length, 2);
      },
    );
  });

  group('level check replay', () {
    const replayKey = Key('level-check-replay-button');

    testWidgets(
      'replay button is absent on start and end screens and present during active questions',
      (t) async {
        final lab = await open(t);
        expect(find.byKey(replayKey), findsNothing);
        expect(find.byType(NocheRoundSpeaker), findsNothing);
        expect(find.bySemanticsLabel('Hear it again'), findsNothing);

        await lab.start();
        await lab.until(() => lab.lv.panels != null);
        expect(find.byKey(replayKey), findsOneWidget);
        expect(find.byType(NocheRoundSpeaker), findsOneWidget);
        expect(find.bySemanticsLabel('Hear it again'), findsOneWidget);

        await lab.driveLevel((s, k) => false);
        expect(lab.lv.screen, LessonScreen.end);
        expect(find.byKey(replayKey), findsNothing);
        expect(find.byType(NocheRoundSpeaker), findsNothing);
        expect(find.bySemanticsLabel('Hear it again'), findsNothing);
      },
    );

    testWidgets(
      'tapping replay after sentence ends and caption clears replays clip, shows caption, increments replayCount, and tracks sentencePlaying',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.ready);

        expect(lab.clips.plays.length, 1);
        final clipId = lab.clips.plays.single['id'] as String;

        await lab.advance(1800);
        expect(lab.lv.caption, isEmpty);
        expect(lab.lv.sentencePlaying, isFalse);
        expect(lab.lv.replayCount, 0);

        await t.tap(find.byKey(replayKey));
        await lab.settle();

        expect(lab.clips.plays.length, 2);
        expect(lab.clips.plays.last['id'], clipId);
        expect(lab.lv.caption, isNotEmpty);
        expect(lab.lv.replayCount, 1);
        expect(lab.lv.sentencePlaying, isTrue);

        await lab.until(() => !lab.lv.sentencePlaying);
        expect(lab.lv.sentencePlaying, isFalse);
      },
    );

    testWidgets(
      'tapping replay multiple times stops any in-flight replay and resets the 9-second auto-replay timer',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.ready);
        expect(lab.clips.plays.length, 1);

        // Wait 5 s into the 9 s auto-replay window, then tap replay rapidly 3 times.
        await lab.advance(5000);
        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.clips.plays.length, 2);
        expect(lab.lv.replayCount, 1);
        expect(lab.lv.sentencePlaying, isTrue);

        await lab.advance(200);
        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.clips.stops.length, 1);
        expect(lab.clips.plays.length, 3);
        expect(lab.lv.replayCount, 2);
        expect(lab.lv.sentencePlaying, isTrue);

        await lab.advance(200);
        final lastTapAt = lab.vt.now;
        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.clips.stops.length, 2);
        expect(lab.clips.plays.length, 4);
        expect(lab.lv.replayCount, 3);
        expect(lab.lv.sentencePlaying, isTrue);

        await lab.until(() => !lab.lv.sentencePlaying);
        expect(lab.lv.sentencePlaying, isFalse);

        // Advance past the original 9 s mark (4000 ms after last tap) and up to 8500 ms after last tap:
        // auto-replay must NOT fire before 9000 ms from lastTapAt.
        await lab.advance(lastTapAt + 8500 - lab.vt.now);
        expect(lab.clips.plays.length, 4);
        expect(lab.lv.replayCount, 3);

        // Cross the 9000 ms mark from lastTapAt: auto-replay fires.
        await lab.advance(600);
        expect(lab.clips.plays.length, 5);
        expect(lab.lv.replayCount, 4);
      },
    );

    testWidgets(
      'tapping replay before the initial sentence ends does nothing',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.panels != null && lab.lv.sentencePlaying);

        expect(lab.lv.ready, isFalse);
        expect(lab.clips.plays.length, 1);

        await t.tap(find.byKey(replayKey));
        await lab.settle();

        expect(lab.clips.plays.length, 1);
        expect(lab.clips.stops, isEmpty);
        expect(lab.lv.replayCount, 0);
        expect(lab.lv.ready, isFalse);

        await lab.touchPicture(0);
        expect(lab.lv.answers, isEmpty);
        expect(lab.choices.every((c) => c.ring == ChoiceRing.none), isTrue);
      },
    );

    testWidgets(
      'answering while a manual replay is playing stops the replay and resets replayCount on the next question',
      (t) async {
        final lab = await open(t);
        await lab.start();
        await lab.until(() => lab.lv.ready);
        final firstClip = lab.clips.plays.single['id'] as String;

        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.lv.sentencePlaying, isTrue);
        expect(lab.lv.replayCount, 1);
        expect(lab.clips.plays.length, 2);

        await lab.advance(100);
        await lab.touchPicture(0);

        expect(lab.clips.stops, isNotEmpty);
        expect(lab.clips.stops.last['id'], firstClip);

        await lab.until(() => lab.lv.ready && lab.lv.index == 1);
        expect(lab.lv.replayCount, 0);
        final secondClip = lab.clips.plays.last['id'] as String;
        expect(secondClip, isNot(firstClip));

        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.clips.plays.last['id'], secondClip);
        expect(lab.lv.replayCount, 1);
        expect(lab.lv.sentencePlaying, isTrue);
      },
    );

    testWidgets(
      'top-right NocheLessonSoundButton toggles mute independently of the replay button',
      (t) async {
        final lab = await open(t);
        expect(lab.clips.muted, isFalse);

        await t.tap(find.byType(NocheLessonSoundButton));
        await t.pump();
        expect(lab.clips.muted, isTrue);

        await lab.start();
        await lab.until(() => lab.lv.ready);
        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.lv.replayCount, 1);
        expect(lab.clips.plays.length, 2);
        expect(lab.clips.muted, isTrue);

        await t.tap(find.byType(NocheLessonSoundButton));
        await t.pump();
        expect(lab.clips.muted, isFalse);
        expect(lab.lv.replayCount, 1);
      },
    );

    testWidgets(
      'silent mode replay re-shows caption, increments replayCount, and clears sentencePlaying when done',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final lab = Lab(t, db: dbJson([]), silent: true);
        await lab.openLevel();
        await lab.start();
        await lab.until(() => lab.lv.ready);
        expect(lab.clips.plays, isEmpty);

        await lab.advance(1800);
        expect(lab.lv.caption, isEmpty);

        await t.tap(find.byKey(replayKey));
        await lab.settle();
        expect(lab.lv.replayCount, 1);
        expect(lab.lv.sentencePlaying, isTrue);
        expect(lab.lv.caption, isNotEmpty);

        await lab.until(() => !lab.lv.sentencePlaying);
        expect(lab.lv.sentencePlaying, isFalse);
        expect(lab.clips.plays, isEmpty);
      },
    );

    for (final spec in const [
      (name: 'portrait phone', width: 412.0, height: 915.0, dpr: 2.625),
      (name: 'laptop', width: 1280.0, height: 800.0, dpr: 1.0),
      (name: 'landscape phone', width: 844.0, height: 390.0, dpr: 2.0),
    ]) {
      testWidgets(
        '${spec.name} (${spec.width.toInt()}x${spec.height.toInt()} @${spec.dpr}x): replay button is inside viewport and does not overlap choices',
        (t) async {
          setPhone(t, spec.width, spec.height, spec.dpr);
          final lab = Lab(t, db: dbJson([]));
          await lab.openLevel();
          await lab.start();
          await lab.until(() => lab.lv.ready);

          final replayFinder = find.byKey(replayKey);
          expect(replayFinder, findsOneWidget);
          final replayRect = t.getRect(replayFinder);
          expect(replayRect.left, greaterThanOrEqualTo(-0.5));
          expect(replayRect.top, greaterThanOrEqualTo(-0.5));
          expect(replayRect.right, lessThanOrEqualTo(spec.width + 0.5));
          expect(replayRect.bottom, lessThanOrEqualTo(spec.height + 0.5));

          final choiceFinder = find.byType(NochePictureChoice);
          expect(choiceFinder, findsNWidgets(4));
          for (var i = 0; i < 4; i++) {
            expect(
              replayRect.overlaps(t.getRect(choiceFinder.at(i))),
              isFalse,
              reason: 'replay button overlaps choice $i on ${spec.name}',
            );
          }

          expect(t.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'interrupted replay does not clear replacement replay caption',
      (t) async {
        final vt = VirtualTime(settler: t.idle);
        final clips = _SlowClips(vt, clipMs: 2500);
        final store = RecordingStore(
          vt,
          clock: FakeClock(kNow),
          json: dbJson([]),
        );
        final session = LevelCheckSession(
          rng: FakeRng(1),
          clock: vt,
          course: course,
          progress: store,
          clips: clips,
          wait: vt.wait,
        );
        addTearDown(session.dispose);

        session.prepare();
        unawaited(session.run());
        await vt.runUntil(() => session.ready);

        // Start replay 1 (2500 ms).
        session.replay();
        await vt.settle();
        expect(session.sentencePlaying, isTrue);
        expect(session.caption, isNotEmpty);

        // Interrupt clip 1 after 200 ms with replay 2 (2500 ms).
        await vt.advance(200);
        session.replay();
        await vt.settle();
        expect(clips.stops.length, 1);
        expect(session.sentencePlaying, isTrue);
        expect(session.caption, isNotEmpty);

        // Advance past clip 1's would-be 1700 ms _borra timer while clip 2 has 700 ms left.
        await vt.advance(1800);
        expect(session.sentencePlaying, isTrue);
        expect(session.caption, isNotEmpty);

        // Finish clip 2 and advance past its 1700 ms _borra timer.
        await vt.runUntil(() => !session.sentencePlaying);
        expect(session.sentencePlaying, isFalse);
        await vt.advance(1800);
        expect(session.caption, isEmpty);
      },
    );

    testWidgets('silent mode replay is cancelled immediately when answering', (
      t,
    ) async {
      setPhone(t, 412, 915, 2.625);
      final lab = Lab(t, db: dbJson([]), silent: true);
      await lab.openLevel();
      await lab.start();
      await lab.until(() => lab.lv.ready);

      await lab.advance(1800);
      expect(lab.lv.caption, isEmpty);

      await t.tap(find.byKey(replayKey));
      await lab.settle();
      expect(lab.lv.sentencePlaying, isTrue);
      expect(lab.lv.speaking, 1);

      await lab.advance(100);
      expect(lab.lv.sentencePlaying, isTrue);
      expect(lab.lv.speaking, 1);

      await lab.touchPicture(0);
      expect(lab.lv.sentencePlaying, isFalse);
      expect(lab.lv.speaking, 0);
    });
  });
}

class _ActiveSlowClip {
  _ActiveSlowClip(this.id, this.done);
  final String id;
  final Completer<bool> done;
  bool over = false;
}

class _SlowClips extends ScriptedClips {
  _SlowClips(super.vt, {required this.clipMs});

  final int clipMs;
  final List<_ActiveSlowClip> _active = [];

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    plays.add({'t': vt.now, 'id': clipId});
    final live = _ActiveSlowClip(clipId, Completer<bool>());
    _active.add(live);
    vt.wait(Duration(milliseconds: clipMs)).then((_) {
      if (live.over) return;
      live.over = true;
      _active.remove(live);
      live.done.complete(true);
    });
    return live.done.future;
  }

  @override
  Future<void> stop() async {
    for (final l in [..._active]) {
      l.over = true;
      _active.remove(l);
      stops.add({'t': vt.now, 'id': l.id});
      l.done.complete(false);
    }
  }
}
