// Story #603: Repaso agrees with the Words tab on due-today words (including
// words scheduled later on the same local calendar date), never invents 10
// unseen course words when a learner has met 0 servable words, and labels
// non-due sessions as extra practice.
import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/src/logic/due_today.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/review_session.dart';
import 'package:feature_review/src/wording.dart';
import 'package:feature_review/src/ui/repaso_screen.dart';
import 'package:feature_review/src/ui/review_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/lab.dart';
import 'support/recording_store.dart';
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

final int _middayNow = DateTime(2026, 11, 20, 12, 0).millisecondsSinceEpoch;
const int _minute = 60 * 1000;

String _wordsJson(
  List<Map<String, dynamic>> recs, {
  Iterable<String> finishedStories = const [],
}) => jsonEncode({
  'palabras': {for (final r in recs) r['w'] as String: r},
  'dias': {},
  'cuentos': {
    for (final s in finishedStories) s: {'n': 1, 'primera': _middayNow - kDay},
  },
  'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
  'minutos': 0,
  'v': 1,
});

Map<String, dynamic> _earWord(
  String word, {
  required int etapa,
  required num due,
  int aparcada = 0,
  int fallos = 0,
  int ultima = 0,
  int n = 1,
  int bien = 0,
}) => {
  'w': word,
  'primera': _middayNow - kDay,
  'oida': 1,
  'ear': {
    'etapa': etapa,
    'paso': 1,
    'seguidas': 0,
    'fallos': fallos,
    'gap': 1,
    'due': due,
    'aciertos': <int>[],
    'ultima': ultima,
    'aparcada': aparcada,
    'marca': 0,
    'n': n,
    'bien': bien,
  },
  'mouth': skillJson(),
};

Future<
  ({
    GlobalKey<RepasoScreenState> key,
    VirtualTime vt,
    RecordingStore store,
    FakeNavigator nav,
  })
>
_openRepaso(
  WidgetTester t, {
  required String json,
  required int now,
  RepasoData? data,
  ReviewOptions options = const ReviewOptions(),
}) async {
  setPhone(t, 390, 844, 3);
  final vt = VirtualTime(settler: t.idle)..now = now;
  final store = RecordingStore(vt, clock: FakeClock(now), json: json);
  final clips = ScriptedClips(vt);
  final nav = FakeNavigator();
  final services = fakeServices(
    progress: store,
    course: RepasoTestCourse(data: data),
    clips: clips,
    clock: vt,
    rng: FakeRng(3),
    nav: nav,
    reduceMotion: true,
  );
  final key = GlobalKey<RepasoScreenState>();
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: coquiTheme(),
      home: RepasoScreen(
        key: key,
        services: services,
        data: data ?? realRepaso,
        options: options,
        wait: vt.wait,
        imageProvider: (_) => dotPicture,
      ),
    ),
  );
  await vt.settle();
  await t.pump(const Duration(milliseconds: 50));
  return (key: key, vt: vt, store: store, nav: nav);
}

Future<
  ({
    GlobalKey<ReviewScreenState> key,
    VirtualTime vt,
    RecordingStore store,
    FakeNavigator nav,
  })
>
_openLegacyReview(
  WidgetTester t, {
  required String json,
  required int now,
  ReviewOptions options = const ReviewOptions(),
}) async {
  setPhone(t, 390, 844, 3);
  final vt = VirtualTime(settler: t.idle)..now = now;
  final store = RecordingStore(vt, clock: FakeClock(now), json: json);
  final clips = ScriptedClips(vt);
  final nav = FakeNavigator();
  final services = fakeServices(
    progress: store,
    course: course,
    clips: clips,
    clock: vt,
    rng: FakeRng(1),
    nav: nav,
    reduceMotion: true,
  );
  final key = GlobalKey<ReviewScreenState>();
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: coquiTheme(),
      home: ReviewScreen(
        key: key,
        services: services,
        options: options,
        wait: vt.wait,
      ),
    ),
  );
  await vt.settle();
  await t.pump(const Duration(milliseconds: 50));
  return (key: key, vt: vt, store: store, nav: nav);
}

void main() {
  final testCourse = RepasoTestCourse();

  group('1. Brand-new learner (empty store, 0 words met)', () {
    test('RepasoPlanner returns empty words with practice: true, and all: true returns servable course words', () {
      final clock = FakeClock(_middayNow);
      final store = FakeProgressStore(clock: clock, json: _wordsJson([]));
      final planner = RepasoPlanner(
        data: realRepaso,
        progress: store,
        pairs: testCourse.pairs,
        rng: Mulberry32(7),
        clock: clock,
      );

      final normal = planner.sessionWords();
      expect(normal.words, isEmpty);
      expect(normal.practice, isTrue);

      final withAll = planner.sessionWords(all: true);
      expect(withAll.words, isNotEmpty);
      expect(withAll.words.length, lessThanOrEqualTo(repasoCap));
      expect(withAll.practice, isTrue);
    });

    testWidgets(
      'RepasoScreen shows nothing-to-review copy, hides start disc, Add a word navigates to Palabras, and run() is a safe no-op',
      (t) async {
        final host = await _openRepaso(
          t,
          json: _wordsJson([]),
          now: _middayNow,
        );
        final session = host.key.currentState!.session;

        expect(session.words, isEmpty);
        expect(session.queue, isEmpty);
        expect(session.practice, isTrue);
        // this store takes added words: the empty screen offers to add one
        expect(find.text(RepasoStrings.nothingYet), findsOneWidget);
        expect(find.text(RepasoStrings.nothingYetSub), findsOneWidget);
        expect(find.textContaining('10 words'), findsNothing);
        expect(find.byKey(const Key('review-start-disc')), findsNothing);
        expect(
          find.byKey(const Key('review-empty-back-button')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('review-end-action')), findsNothing);
        expect(find.text(RepasoStrings.addWord), findsOneWidget);
        expect(find.text(RepasoStrings.addWordNote), findsOneWidget);

        await session.run();
        await host.vt.settle();
        expect(session.screen, LessonScreen.start);
        expect(session.running, isFalse);
        expect(t.takeException(), isNull);

        await t.tap(find.byKey(const Key('review-empty-back-button')));
        await host.vt.settle();
        expect(host.nav.routes.last, const TabRoute('words'));
      },
    );

    testWidgets(
      'ReviewScreen shows nothing-to-review copy, hides start disc, and Back to Palabras navigates',
      (t) async {
        final host = await _openLegacyReview(
          t,
          json: _wordsJson([]),
          now: _middayNow,
        );
        final session = host.key.currentState!.session;

        expect(session.list, isEmpty);
        expect(session.practice, isTrue);
        expect(find.text(ReviewStrings.nothingToReview), findsOneWidget);
        expect(find.text(ReviewStrings.nothingToReviewSub), findsOneWidget);
        expect(find.textContaining('10 words'), findsNothing);
        expect(find.byKey(const Key('review-start-disc')), findsNothing);
        expect(
          find.byKey(const Key('review-empty-back-button')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('review-end-action')), findsNothing);
        expect(
          find.text(ReviewStrings.backToWords(CoquiLabels.words)),
          findsOneWidget,
        );

        await t.tap(find.byKey(const Key('review-empty-back-button')));
        await host.vt.settle();
        expect(host.nav.routes.last, const TabRoute('words'));
      },
    );
  });

  group('2. Learner with only unservable met words', () {
    test('sessionWords returns empty words with practice: true', () {
      final minimalData = RepasoData(
        sentences: const [],
        words: [
          RepasoWord(word: 'sol', place: '01', scoring: RepasoScoring.queOyes),
        ],
      );
      final clock = FakeClock(_middayNow);
      final store = FakeProgressStore(
        clock: clock,
        json: _wordsJson([
          _earWord('sol', etapa: 1, due: _middayNow + 2 * kDay),
        ]),
      );
      final planner = RepasoPlanner(
        data: minimalData,
        progress: store,
        pairs: const [],
        rng: Mulberry32(7),
        clock: clock,
      );

      expect(planner.servable(minimalData.words.single), isFalse);
      final ws = planner.sessionWords();
      expect(ws.words, isEmpty);
      expect(ws.practice, isTrue);
    });

    test('word with oida: 1 and ear.etapa == 0 (including due later today) is not served in due-today or extra practice', () {
      final stories = {for (final s in realRepaso.sentences) s.story};
      final p = FakeProgressStore(
        clock: FakeClock(_middayNow),
        json: seedJson('curso'),
      );
      final seedPlanner = RepasoPlanner(
        data: realRepaso,
        progress: p,
        pairs: testCourse.pairs,
        rng: Mulberry32(3),
      );
      final pw = pairWords().toSet();
      final servablePairWord = seedPlanner.met
          .firstWhere((w) => seedPlanner.servable(w) && pw.contains(w.word))
          .word;

      for (final due in [
        _middayNow - 10 * _minute,
        _middayNow + 10 * _minute,
      ]) {
        final json = _wordsJson([
          _earWord(servablePairWord, etapa: 0, due: due, n: 0),
        ], finishedStories: stories);
        final clock = FakeClock(_middayNow);
        final store = FakeProgressStore(clock: clock, json: json);
        final planner = RepasoPlanner(
          data: realRepaso,
          progress: store,
          pairs: testCourse.pairs,
          rng: Mulberry32(7),
          clock: clock,
        );

        expect(earWordsDueToday(store, clock: clock), isEmpty);
        expect(
          isEarWordDueToday(store, servablePairWord, clock: clock),
          isFalse,
        );
        expect(planner.isDueToday(servablePairWord), isFalse);
        final planned = planner.sessionWords();
        expect(planned.words, isEmpty);
        expect(planned.practice, isTrue);

        final vt = VirtualTime()..now = _middayNow;
        final session = ReviewSession(
          rng: FakeRng(1),
          clock: vt,
          course: course,
          progress: store,
          clips: ScriptedClips(vt),
          wait: vt.wait,
        );
        session.prepare();
        expect(session.list, isEmpty);
        expect(session.practice, isTrue);
      }
    });
  });

  group('3. Learner with met servable words scheduled tomorrow or later', () {
    late List<String> metWords;
    late String tomorrowJson;

    setUp(() {
      final p = FakeProgressStore(
        clock: FakeClock(_middayNow),
        json: seedJson('curso'),
      );
      final pl = RepasoPlanner(
        data: realRepaso,
        progress: p,
        pairs: testCourse.pairs,
        rng: Mulberry32(3),
      );
      metWords = [
        for (final w in pl.met)
          if (pl.servable(w)) w.word,
      ].take(4).toList();
      expect(metWords, hasLength(4));

      final stories = {for (final s in realRepaso.sentences) s.story};
      tomorrowJson = _wordsJson([
        for (final w in metWords)
          _earWord(w, etapa: 1, due: _middayNow + 2 * kDay),
      ], finishedStories: stories);
    });

    test(
      'RepasoPlanner returns only met servable words with practice: true',
      () {
        final clock = FakeClock(_middayNow);
        final store = FakeProgressStore(clock: clock, json: tomorrowJson);
        final planner = RepasoPlanner(
          data: realRepaso,
          progress: store,
          pairs: testCourse.pairs,
          rng: Mulberry32(5),
          clock: clock,
        );

        final ws = planner.sessionWords();
        expect(ws.practice, isTrue);
        expect(ws.words, hasLength(metWords.length));
        expect({for (final w in ws.words) w.word}, metWords.toSet());
      },
    );

    testWidgets(
      'RepasoScreen labels extra practice, passes intro: true, and ends with Right/Missed',
      (t) async {
        final host = await _openRepaso(t, json: tomorrowJson, now: _middayNow);
        final session = host.key.currentState!.session;

        expect(session.practice, isTrue);
        expect(find.text(ReviewStrings.extraPracticeNotice), findsOneWidget);
        expect(
          find.text(
            ReviewStrings.sessionMeta(
              session.words.length,
              ((session.queue.length * 17 / 60) + .5).floor(),
              practice: true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('review-start-disc')), findsOneWidget);

        await t.tap(find.byKey(const Key('review-start-disc')));
        await host.vt.settle();
        await t.pump(const Duration(milliseconds: 50));

        var missedOnce = false;
        while (session.screen != LessonScreen.end) {
          if (session.yourTurn) {
            final it = session.item!;
            if (it is HearItem) {
              final pick = (!missedOnce && session.answers.isEmpty)
                  ? (it.answer + 1) % it.tiles.length
                  : it.answer;
              if (pick != it.answer) missedOnce = true;
              session.touch(pick);
              await host.vt.settle();
              if (pick != it.answer) {
                await host.vt.runUntil(() => session.choices[it.answer].sign);
                session.touch(it.answer);
                await host.vt.settle();
              }
            } else if (it is MeaningItem) {
              final pick = (!missedOnce && session.answers.isEmpty)
                  ? (it.answer + 1) % it.words.length
                  : it.answer;
              if (pick != it.answer) missedOnce = true;
              session.touch(pick);
              await host.vt.settle();
              if (pick != it.answer) {
                await host.vt.runUntil(() => session.choices[it.answer].sign);
                session.touch(it.answer);
                await host.vt.settle();
              }
            } else if (it is BuildItem) {
              for (final word in it.order) {
                final idx = session.choices.indexWhere(
                  (c) => !c.done && c.label == word,
                );
                session.touch(idx);
              }
              await host.vt.settle();
            } else if (it is MatchItem) {
              for (var s = 0; s < it.words.length; s++) {
                session.touchSpeaker(s);
                final idx = it.wordOrder.indexOf(s);
                session.touch(idx);
              }
              await host.vt.settle();
            }
            await host.vt.runUntil(() => session.canNext);
            session.pressNext();
            await host.vt.settle();
          } else {
            if (!host.vt.fireNext()) break;
            await host.vt.settle();
          }
        }

        expect(session.screen, LessonScreen.end);
        final earCalls = host.store.calls
            .where(
              (c) => c['op'] == 'responde' && (c['args'] as List)[1] == 'ear',
            )
            .toList();
        expect(earCalls, hasLength(metWords.length));
        for (final c in earCalls) {
          expect((c['args'] as List)[4], isTrue);
        }
        expect([
          for (final g in session.end!.groups) g.title,
        ], containsAll(['Right', 'Missed']));
        for (final w in metWords) {
          expect(host.store.word(w)!.ear.due, _middayNow + 2 * kDay);
        }
      },
    );

    testWidgets(
      'ReviewScreen shows extraPracticeNotice and Extra practice metadata',
      (t) async {
        final pws = pairWords().take(3).toList();
        final json = _wordsJson([
          for (final w in pws)
            _earWord(w, etapa: 1, due: _middayNow + 2 * kDay),
        ]);
        final host = await _openLegacyReview(t, json: json, now: _middayNow);
        final session = host.key.currentState!.session;

        expect(session.practice, isTrue);
        expect(session.list, hasLength(3));
        expect(find.text(ReviewStrings.extraPracticeNotice), findsOneWidget);
        expect(find.textContaining('Extra practice · 3 words'), findsOneWidget);
        expect(find.byKey(const Key('review-start-disc')), findsOneWidget);
      },
    );
  });

  group('4. Learner with words due later today (same local calendar date)', () {
    late List<String> servableWords;

    setUp(() {
      final p = FakeProgressStore(
        clock: FakeClock(_middayNow),
        json: seedJson('curso'),
      );
      final pl = RepasoPlanner(
        data: realRepaso,
        progress: p,
        pairs: testCourse.pairs,
        rng: Mulberry32(3),
      );
      servableWords = [
        for (final w in pl.met)
          if (pl.servable(w)) w.word,
      ].take(5).toList();
      expect(servableWords, hasLength(5));
    });

    test('due_today helpers and RepasoPlanner include due-later-today words, order due-now before due-later-today, and exclude parked words', () {
      final stories = {for (final s in realRepaso.sentences) s.story};
      final w0 = servableWords[0]; // due now (more overdue)
      final w1 = servableWords[1]; // due now (less overdue)
      final w2 = servableWords[2]; // due later today (+30 min)
      final w3 =
          servableWords[3]; // due later today (+10 min -> should precede w2)
      final w4 =
          servableWords[4]; // due later today (+5 min), but parked -> excluded

      final json = _wordsJson([
        _earWord(w2, etapa: 1, due: _middayNow + 30 * _minute),
        _earWord(w1, etapa: 1, due: _middayNow - 10 * _minute),
        _earWord(
          w4,
          etapa: 1,
          due: _middayNow + 5 * _minute,
          aparcada: _middayNow + kDay,
        ),
        _earWord(w3, etapa: 1, due: _middayNow + 10 * _minute),
        _earWord(w0, etapa: 1, due: _middayNow - 60 * _minute),
      ], finishedStories: stories);

      final clock = FakeClock(_middayNow);
      final store = FakeProgressStore(clock: clock, json: json);
      final planner = RepasoPlanner(
        data: realRepaso,
        progress: store,
        pairs: testCourse.pairs,
        rng: Mulberry32(9),
        clock: clock,
      );

      expect(earWordsDueToday(store, clock: clock), [w0, w1, w3, w2]);
      expect(planner.isDueToday(w3), isTrue);
      expect(planner.isDueToday(w4), isFalse);

      final ws = planner.sessionWords();
      expect(ws.practice, isFalse);
      expect([for (final w in ws.words) w.word], [w0, w1, w3, w2]);
    });

    testWidgets(
      'RepasoScreen treats due-later-today words as real review (no Extra practice copy, intro: false)',
      (t) async {
        final stories = {for (final s in realRepaso.sentences) s.story};
        final w = servableWords.first;
        final json = _wordsJson([
          _earWord(
            w,
            etapa: 1,
            due: _middayNow + 10 * _minute,
            fallos: 1,
            ultima: _middayNow,
          ),
        ], finishedStories: stories);

        final host = await _openRepaso(t, json: json, now: _middayNow);
        final session = host.key.currentState!.session;

        expect(session.practice, isFalse);
        expect([for (final x in session.words) x.word], [w]);
        expect(find.text(ReviewStrings.extraPracticeNotice), findsNothing);
        expect(find.textContaining('Extra practice'), findsNothing);
        expect(find.byKey(const Key('review-start-disc')), findsOneWidget);

        await t.tap(find.byKey(const Key('review-start-disc')));
        await host.vt.settle();
        await host.vt.runUntil(() => session.yourTurn);

        final it = session.item!;
        if (it is HearItem) {
          session.touch(it.answer);
        } else if (it is MeaningItem) {
          session.touch(it.answer);
        }
        await host.vt.runUntil(() => session.canNext);
        session.pressNext();
        await host.vt.runUntil(() => session.screen == LessonScreen.end);

        final earCalls = host.store.calls
            .where(
              (c) => c['op'] == 'responde' && (c['args'] as List)[1] == 'ear',
            )
            .toList();
        expect(earCalls, hasLength(1));
        expect((earCalls.single['args'] as List)[4], isFalse);
      },
    );

    test('ReviewSession (non-cualJsCompat) treats due-later-today pair words as due (practice: false, intro: false)', () async {
      final w = pairWords().first;
      final json = _wordsJson([
        _earWord(
          w,
          etapa: 1,
          due: _middayNow + 10 * _minute,
          fallos: 1,
          ultima: _middayNow,
        ),
      ]);
      final vt = VirtualTime()..now = _middayNow;
      final store = RecordingStore(
        vt,
        clock: FakeClock(_middayNow),
        json: json,
      );
      final clips = ScriptedClips(vt);
      final session = ReviewSession(
        rng: FakeRng(1),
        clock: vt,
        course: course,
        progress: store,
        clips: clips,
        wait: vt.wait,
      );

      session.prepare();
      expect(session.practice, isFalse);
      expect([for (final p in session.list) p.word], [w]);
      expect(
        session.screenLines,
        isNot(contains(ReviewStrings.extraPracticeNotice)),
      );

      unawaited(session.run());
      await vt.runUntil(() => session.ready);
      final rightIdx = session.panels!.indexWhere((p) => p.right);
      session.touch(rightIdx);
      await vt.runUntil(() => session.screen == LessonScreen.end);

      final earCalls = store.calls
          .where(
            (c) => c['op'] == 'responde' && (c['args'] as List)[1] == 'ear',
          )
          .toList();
      expect(earCalls, hasLength(1));
      expect((earCalls.single['args'] as List)[4], isFalse);
    });
  });
}
