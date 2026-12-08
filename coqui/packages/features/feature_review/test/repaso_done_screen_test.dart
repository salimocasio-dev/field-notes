import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/due_today.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_options.dart'
    show ReviewOptions;
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/repaso_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/lab.dart' show contrast;
import 'support/recording_store.dart';
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

const int _minMs = 60 * 1000;
const int _dayMs = 24 * 60 * 60 * 1000;

/// Store that allows tests to simulate how the real scheduler updates `due` and
/// `aparcada` when a word is answered wrong during a Repaso session.
class _ScheduledStore extends RecordingStore {
  _ScheduledStore(super.vt, {required super.clock, super.json, this.onAnswer});

  final void Function(String word, SkillRecord ear, bool ok, bool intro)?
  onAnswer;

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    super.answer(w, skill, ok: ok, ms: ms, intro: intro);
    if (skill == Skill.ear && onAnswer != null) {
      final full = word(w)!;
      onAnswer!(w, full.ear, ok, intro);
      put(full);
    }
    return word(w)!.of(skill);
  }
}

/// Opens [RepasoScreen] on a controlled clock/store/catalog and drives it to
/// the Done screen.
class _DoneHarness {
  _DoneHarness(
    this.t, {
    required int nowMs,
    String? json,
    RepasoData? data,
    this.options = const ReviewOptions(),
    void Function(String word, SkillRecord ear, bool ok, bool intro)? onAnswer,
  }) : vt = VirtualTime(settler: t.idle)..now = nowMs,
       data = data ?? realRepaso {
    store = _ScheduledStore(
      vt,
      clock: vt,
      json: json ?? seedJson('curso'),
      onAnswer: onAnswer,
    );
    clips = ScriptedClips(vt);
    services = fakeServices(
      progress: store,
      course: RepasoTestCourse(data: this.data),
      clips: clips,
      clock: vt,
      rng: FakeRng(3),
      nav: FakeNavigator(),
      speech: FakeSpeechListener(isAvailable: false, instant: true),
      reduceMotion: true,
    );
  }

  final WidgetTester t;
  final RepasoData data;
  final ReviewOptions options;
  final VirtualTime vt;
  late final _ScheduledStore store;
  late final ScriptedClips clips;
  late final Services services;
  final GlobalKey<RepasoScreenState> key = GlobalKey();

  RepasoSession get s => key.currentState!.session;

  Future<void> open({
    double w = 390,
    double h = 844,
    double dpr = 3,
    double text = 1,
  }) async {
    t.view.devicePixelRatio = dpr;
    t.view.physicalSize = Size(w * dpr, h * dpr);
    addTearDown(t.view.reset);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: coquiTheme(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: RepasoScreen(
              key: key,
              services: services,
              data: data,
              wait: vt.wait,
              options: options,
              imageProvider: (_) => dotPicture,
            ),
          ),
        ),
      ),
    );
    await settle();
  }

  Future<void> settle() async {
    await vt.settle();
    await t.pump(const Duration(milliseconds: 200));
    expect(t.takeException(), isNull);
  }

  bool _needsMe(QueueEntry? acted) =>
      s.canNext ||
      s.choices.any((c) => c.sign) ||
      s.mic == MicState.ready ||
      (s.yourTurn && !identical(acted, s.entry));

  Future<void> _touchChoice(GameItem it, int k) async {
    final finder = (it is HearItem || it is MeaningItem)
        ? find.byType(LocalNocheWordTile).at(k)
        : find.byType(LocalNochePictureChoice).at(k);
    await t.ensureVisible(finder);
    await t.tap(finder);
  }

  Future<void> playToEnd({
    bool Function(GameItem item, int scoredIndex)? shouldMiss,
  }) async {
    await t.tap(find.byType(NochePlayDisc));
    await settle();
    QueueEntry? acted;
    var scoredIdx = 0;
    for (var g = 0; g < 3000 && s.screen != LessonScreen.end; g++) {
      await vt.runUntil(() => s.screen == LessonScreen.end || _needsMe(acted));
      await t.pump(const Duration(milliseconds: 200));
      expect(t.takeException(), isNull);
      if (s.screen == LessonScreen.end) break;
      final it = s.item!;
      if (s.canNext) {
        await t.tap(find.text(RepasoStrings.next));
      } else if (s.choices.any((c) => c.sign)) {
        final k = s.choices.indexWhere((c) => c.sign);
        await _touchChoice(it, k);
      } else if (s.yourTurn && !identical(acted, s.entry)) {
        acted = s.entry;
        final miss =
            !s.again &&
            it.scored &&
            (shouldMiss?.call(it, scoredIdx++) ?? false);
        switch (it) {
          case CualItem() || HearItem() || MeaningItem() || WhereItem():
            final r = s.choices.indexWhere((c) => c.right);
            final pick = miss ? (r == 0 ? 1 : 0) : r;
            await _touchChoice(it, pick);
          case BuildItem():
            for (final tok in it.order) {
              final k = s.choices.indexWhere((c) => !c.done && c.label == tok);
              final tile = find
                  .descendant(
                    of: find.byType(LocalNocheTileTray).last,
                    matching: find.byType(LocalNocheWordTile),
                  )
                  .at(k);
              await t.ensureVisible(tile);
              await t.tap(tile);
              await settle();
            }
          case MatchItem():
            for (var i = 0; i < it.words.length; i++) {
              await t.ensureVisible(find.byType(LocalNocheSpeakerTile).at(i));
              await t.tap(find.byType(LocalNocheSpeakerTile).at(i));
              await settle();
              final word = find
                  .descendant(
                    of: find.byType(Row),
                    matching: find.byType(LocalNocheWordTile),
                  )
                  .at(it.wordOrder.indexOf(i));
              await t.ensureVisible(word);
              await t.tap(word);
              await settle();
            }
          case SayItem():
            break;
        }
      }
      await settle();
    }
    expect(s.screen, LessonScreen.end);
  }
}

/// Builds a minimal progress JSON with given words and finished stories.
String _jsonWith({
  required int nowMs,
  required Map<String, ({int n, int stage, int due, int aparcada})> words,
  List<String> stories = const ['s1'],
}) {
  return jsonEncode({
    'palabras': {
      for (final e in words.entries)
        e.key: {
          'w': e.key,
          'primera': nowMs - _dayMs,
          'oida': 1,
          'ear': {
            'etapa': e.value.stage,
            'paso': 1,
            'seguidas': 0,
            'fallos': 0,
            'gap': 1,
            'due': e.value.due,
            'aciertos': <int>[],
            'ultima': nowMs - _dayMs,
            'aparcada': e.value.aparcada,
            'marca': 0,
            'n': e.value.n,
            'bien': e.value.n,
          },
          'mouth': {
            'etapa': 0,
            'paso': 1,
            'seguidas': 0,
            'fallos': 0,
            'gap': 0,
            'due': 0,
            'aciertos': <int>[],
            'ultima': 0,
            'aparcada': 0,
            'marca': 0,
            'n': 0,
            'bien': 0,
          },
        },
    },
    'dias': <String, dynamic>{},
    'cuentos': {
      for (final s in stories) s: {'n': 1, 'primera': nowMs - _dayMs},
    },
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 0},
    'minutos': 0,
    'v': 1,
  });
}

void main() {
  group('RepasoStrings return phrasing', () {
    test('whenBack handles 0, 1, 2..13 days, and 14+ weeks', () {
      expect(RepasoStrings.whenBack(-2), 'later today');
      expect(RepasoStrings.whenBack(0), 'later today');
      expect(RepasoStrings.whenBack(1), 'tomorrow');
      expect(RepasoStrings.whenBack(2), 'in 2 days');
      expect(RepasoStrings.whenBack(7), 'in 7 days');
      expect(RepasoStrings.whenBack(13), 'in 13 days');
      expect(RepasoStrings.whenBack(14), 'in 2 weeks');
      expect(RepasoStrings.whenBack(17), 'in 2 weeks');
      expect(RepasoStrings.whenBack(18), 'in 3 weeks');
      expect(RepasoStrings.whenBack(21), 'in 3 weeks');
    });

    test(
      'missedComingBack handles empty, singular, plural, dedup, and lists',
      () {
        expect(RepasoStrings.missedComingBack(const [], count: 0), '');
        expect(RepasoStrings.missedComingBack(const [], count: 2), '');

        expect(
          RepasoStrings.missedComingBack([0], count: 1),
          "You'll see this again later today",
        );
        expect(
          RepasoStrings.missedComingBack([1], count: 1),
          "You'll see this again tomorrow",
        );
        expect(
          RepasoStrings.missedComingBack([7], count: 1),
          "You'll see this again in 7 days",
        );
        expect(
          RepasoStrings.missedComingBack([14], count: 1),
          "You'll see this again in 2 weeks",
        );

        expect(
          RepasoStrings.missedComingBack([0, 0], count: 2),
          "You'll see these again later today",
        );
        expect(
          RepasoStrings.missedComingBack([14, 15], count: 2),
          "You'll see these again in 2 weeks",
        );
        expect(
          RepasoStrings.missedComingBack([7, 0], count: 2),
          "You'll see these again later today and in 7 days",
        );
        expect(
          RepasoStrings.missedComingBack([7, 1, 0, 1], count: 4),
          "You'll see these again later today, tomorrow, and in 7 days",
        );
      },
    );
  });

  group('effectiveEarDueMs & daysUntilDue', () {
    final noon = DateTime(2026, 11, 20, 12, 0).millisecondsSinceEpoch;
    final lateNight = DateTime(2026, 11, 20, 23, 55).millisecondsSinceEpoch;

    test('effectiveEarDueMs uses aparcada when parked later than due', () {
      expect(
        effectiveEarDueMs(SkillRecord(due: noon - 1000, aparcada: 0), noon),
        noon - 1000,
      );
      expect(
        effectiveEarDueMs(
          SkillRecord(due: 0, aparcada: noon + 7 * _dayMs),
          noon,
        ),
        noon + 7 * _dayMs,
      );
      expect(
        effectiveEarDueMs(
          SkillRecord(due: double.nan, aparcada: noon + 7 * _dayMs),
          noon,
        ),
        noon + 7 * _dayMs,
      );
      expect(
        effectiveEarDueMs(
          SkillRecord(due: noon + 2 * _dayMs, aparcada: noon + 7 * _dayMs),
          noon,
        ),
        noon + 7 * _dayMs,
      );
      expect(
        effectiveEarDueMs(
          SkillRecord(due: noon + 10 * _dayMs, aparcada: noon + 7 * _dayMs),
          noon,
        ),
        noon + 10 * _dayMs,
      );
    });

    test('daysUntilDue covers unscheduled, overdue, same day, midnight, tomorrow, parked', () {
      expect(daysUntilDue(0, noon), isNull);
      expect(daysUntilDue(double.nan, noon), isNull);
      expect(daysUntilDue(noon - 5000, noon), 0);
      expect(daysUntilDue(noon, noon), 0);
      expect(daysUntilDue(noon + 10 * _minMs, noon), 0);
      expect(daysUntilDue(lateNight + 10 * _minMs, lateNight), 1);
      expect(daysUntilDue(noon + _dayMs, noon), 1);
      expect(
        daysUntilDue(
          effectiveEarDueMs(
            SkillRecord(due: noon - 1000, aparcada: noon + 7 * _dayMs),
            noon,
          ),
          noon,
        ),
        7,
      );
    });
  });

  group('Done screen missed return subtitle', () {
    final noon = DateTime(2026, 11, 20, 12, 0).millisecondsSinceEpoch;
    final lateNight = DateTime(2026, 11, 20, 23, 55).millisecondsSinceEpoch;

    testWidgets(
      'missed word due later today shows "You\'ll see this again later today"',
      (t) async {
        final h = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = noon + 10 * _minMs;
              ear.aparcada = 0;
            }
          },
        );
        await h.open();
        await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

        expect(find.text('Coming back soon'), findsOneWidget);
        expect(find.text("You'll see this again later today"), findsOneWidget);
      },
    );

    testWidgets(
      'missed word due tomorrow (now + 1 day) shows "You\'ll see this again tomorrow"',
      (t) async {
        final h = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = noon + _dayMs;
              ear.aparcada = 0;
            }
          },
        );
        await h.open();
        await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

        expect(find.text('Coming back soon'), findsOneWidget);
        expect(find.text("You'll see this again tomorrow"), findsOneWidget);
      },
    );

    testWidgets(
      'missed word crossing midnight (23:55 + 10 min) shows "You\'ll see this again tomorrow"',
      (t) async {
        final h = _DoneHarness(
          t,
          nowMs: lateNight,
          options: const ReviewOptions(only: ['toca']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = lateNight + 10 * _minMs;
              ear.aparcada = 0;
            }
          },
        );
        await h.open();
        await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

        expect(find.text("You'll see this again tomorrow"), findsOneWidget);
      },
    );

    testWidgets(
      'missed word parked for 7 days shows "You\'ll see this again in 7 days"',
      (t) async {
        final h = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = noon - 1000;
              ear.aparcada = noon + 7 * _dayMs;
            }
          },
        );
        await h.open();
        await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

        expect(find.text("You'll see this again in 7 days"), findsOneWidget);
      },
    );

    testWidgets(
      'multiple missed words with mixed return dates join ascending labels',
      (t) async {
        final h = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca', 'puerta']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              if (word == 'toca') {
                ear.due = noon + 10 * _minMs;
                ear.aparcada = 0;
              } else {
                ear.due = noon - 1000;
                ear.aparcada = noon + 7 * _dayMs;
              }
            }
          },
        );
        await h.open();
        await h.playToEnd(shouldMiss: (it, idx) => true);

        expect(
          find.text("You'll see these again later today and in 7 days"),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'practice session with missed word due tomorrow shows subtitle under Missed and none under Right',
      (t) async {
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final palabras = base['palabras'] as Map<String, dynamic>;
        for (final entry in palabras.values) {
          final ear =
              (entry as Map<String, dynamic>)['ear'] as Map<String, dynamic>;
          ear['due'] = noon + _dayMs;
          ear['aparcada'] = 0;
        }
        final h = _DoneHarness(
          t,
          nowMs: noon,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['toca', 'puerta']),
        );
        await h.open();
        expect(h.s.practice, isTrue);
        await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

        expect(find.text('Missed'), findsOneWidget);
        expect(find.text("You'll see this again tomorrow"), findsOneWidget);
        expect(find.text('Right'), findsOneWidget);
        final rightGroup = h.s.end!.groups.firstWhere(
          (g) => g.title == 'Right',
        );
        expect(rightGroup.sub, '');
      },
    );

    testWidgets(
      'unscheduled missed word (due == 0) falls back in normal mode and hides subtitle in practice mode',
      (t) async {
        // Normal mode fallback -> ReviewStrings.comingBackSub
        final normal = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = 0;
              ear.aparcada = 0;
            }
          },
        );
        await normal.open();
        await normal.playToEnd(shouldMiss: (it, idx) => idx == 0);
        expect(normal.s.practice, isFalse);
        expect(find.text(ReviewStrings.comingBackSub), findsOneWidget);

        // Practice mode fallback -> ''
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final palabras = base['palabras'] as Map<String, dynamic>;
        for (final entry in palabras.values) {
          final ear =
              (entry as Map<String, dynamic>)['ear'] as Map<String, dynamic>;
          ear['due'] = 0;
          ear['aparcada'] = 0;
        }
        final practice = _DoneHarness(
          t,
          nowMs: noon,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['toca']),
        );
        await practice.open();
        await practice.playToEnd(shouldMiss: (it, idx) => idx == 0);
        expect(practice.s.practice, isTrue);
        final missedGroup = practice.s.end!.groups.firstWhere(
          (g) => g.title == ReviewStrings.missedHeading,
        );
        expect(missedGroup.sub, '');
      },
    );

    testWidgets(
      'mixed scheduled and unscheduled (due == 0) missed words fall back rather than overstating dates',
      (t) async {
        // Normal mode fallback -> ReviewStrings.comingBackSub
        final normal = _DoneHarness(
          t,
          nowMs: noon,
          options: const ReviewOptions(only: ['toca', 'puerta']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok && !intro) {
              ear.due = word == 'toca' ? noon + 10 * _minMs : 0;
              ear.aparcada = 0;
            }
          },
        );
        await normal.open();
        await normal.playToEnd(shouldMiss: (it, idx) => true);
        expect(normal.s.practice, isFalse);
        expect(find.text(ReviewStrings.comingBackSub), findsOneWidget);
        // only the scheduled word's own row says when
        expect(find.textContaining('later today'), findsOneWidget);
        expect(find.text(RepasoStrings.back(0)), findsOneWidget);

        // Practice mode fallback -> ''
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final palabras = base['palabras'] as Map<String, dynamic>;
        for (final entry in palabras.values) {
          final ear =
              (entry as Map<String, dynamic>)['ear'] as Map<String, dynamic>;
          ear['due'] = noon + _dayMs;
          ear['aparcada'] = 0;
        }
        final practice = _DoneHarness(
          t,
          nowMs: noon,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['toca', 'puerta']),
          onAnswer: (word, ear, ok, intro) {
            if (!ok) {
              ear.due = word == 'toca' ? noon + _dayMs : 0;
              ear.aparcada = 0;
            }
          },
        );
        await practice.open();
        expect(practice.s.practice, isTrue);
        await practice.playToEnd(shouldMiss: (it, idx) => true);
        final missedGroup = practice.s.end!.groups.firstWhere(
          (g) => g.title == ReviewStrings.missedHeading,
        );
        expect(missedGroup.sub, '');
        // only the scheduled word's own row says when
        expect(find.textContaining('tomorrow'), findsOneWidget);
        expect(find.text(RepasoStrings.back(1)), findsOneWidget);
      },
    );
  });

  group('Done screen MeaningItem example sentences', () {
    testWidgets(
      '"toca" asked via MeaningItem when d-toc-toc is finished shows its finished-story example sentence, preloads it, and tap plays it',
      (t) async {
        // Record d-toc-toc as finished in oidos and set toca.ear.n = 5 (odd -> MeaningItem;
        // answering increments n to 6 -> 6 % 3 == 0 in d-toc-toc sentences -> dt04).
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final oidos =
            (base['oidos'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        oidos['d-toc-toc'] = 1;
        base['oidos'] = oidos;
        final tocaEar =
            ((base['palabras'] as Map<String, dynamic>)['toca']
                    as Map<String, dynamic>)['ear']
                as Map<String, dynamic>;
        tocaEar['n'] = 5;

        final h = _DoneHarness(
          t,
          nowMs: curseNow,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['toca']),
        );
        await h.open();
        await h.playToEnd();

        final playedToca = h.s.played.firstWhere(
          (q) => !q.again && q.item?.word == 'toca',
        );
        expect(playedToca.item, isA<MeaningItem>());

        const expectedSentence = 'Coquí toca la puerta. ¡Toc, toc!';
        final row = h.s.end!.groups.single.rows.single;
        expect(row.word, 'toca');
        expect(row.clip, 'dt04');
        expect(row.text, expectedSentence);
        expect(h.clips.preloaded, contains('dt04'));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('end_word_toca')),
            matching: find.text('toca'),
          ),
          findsOneWidget,
        );
        expect(find.text(expectedSentence), findsOneWidget);

        h.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_toca')));
        await h.settle();
        expect(h.clips.plays.last['id'], 'dt04');

        // Also check cuentos (n: 1, not presumed) with initial ear.n == 1 -> increments to 2 -> 2 % 3 == 2 (dt09).
        final baseCuento =
            jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final cuentos = baseCuento['cuentos'] as Map<String, dynamic>;
        cuentos['d-toc-toc'] = {
          'n': 1,
          'primera': curseNow - _dayMs,
          'ultima': curseNow - _dayMs,
          'perdido': 0,
        };
        final tocaEar2 =
            ((baseCuento['palabras'] as Map<String, dynamic>)['toca']
                    as Map<String, dynamic>)['ear']
                as Map<String, dynamic>;
        tocaEar2['n'] = 1;

        final h2 = _DoneHarness(
          t,
          nowMs: curseNow,
          json: jsonEncode(baseCuento),
          options: const ReviewOptions(only: ['toca']),
        );
        await h2.open();
        await h2.playToEnd();

        final playedToca2 = h2.s.played.firstWhere(
          (q) => !q.again && q.item?.word == 'toca',
        );
        expect(playedToca2.item, isA<MeaningItem>());

        const expectedSentence2 = 'Coquí toca la puerta. ¡Toc, toc, toc!';
        final row2 = h2.s.end!.groups.single.rows.single;
        expect(row2.word, 'toca');
        expect(row2.clip, 'dt09');
        expect(row2.text, expectedSentence2);
        expect(h2.clips.preloaded, contains('dt09'));
        expect(find.text(expectedSentence2), findsOneWidget);

        h2.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_toca')));
        await h2.settle();
        expect(h2.clips.plays.last['id'], 'dt09');
      },
    );

    testWidgets(
      '"toca" asked via MeaningItem when d-toc-toc is unplayed or merely presumed stays single-line and plays solo',
      (t) async {
        // 1. Unmodified curso.json: d-toc-toc (and all other stories with "toca" sentences) is unplayed.
        final unplayed = _DoneHarness(
          t,
          nowMs: curseNow,
          options: const ReviewOptions(only: ['toca']),
        );
        await unplayed.open();
        await unplayed.playToEnd();

        final tocaWord = realRepaso.word('toca')!;
        expect(unplayed.s.planner.exampleSentence(tocaWord), isNull);
        final playedUnplayed = unplayed.s.played.firstWhere(
          (q) => !q.again && q.item?.word == 'toca',
        );
        expect(playedUnplayed.item, isA<MeaningItem>());

        final row1 = unplayed.s.end!.groups.single.rows.single;
        expect(row1.word, 'toca');
        expect(row1.clip, 'w_toca');
        expect(row1.text, 'toca');
        // the word and when it comes back, no sentence line
        expect(
          [
            for (final w in t.widgetList<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('end_word_toca')),
                matching: find.byType(Text),
              ),
            ))
              w.data,
          ],
          ['toca', RepasoStrings.back(row1.days!)],
        );
        expect(
          find.text('Coquí toca la puerta. ¡Toc, toc, toc!'),
          findsNothing,
        );
        expect(find.text('Coquí toca la puerta. ¡Toc, toc!'), findsNothing);

        unplayed.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_toca')));
        await unplayed.settle();
        expect(unplayed.clips.plays.last['id'], 'w_toca');

        // 2. Level-check presumed story (cuentos['d-toc-toc'] = {'n': 1, 'presunto': 1}) does not count as finished.
        final presumedJson =
            jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final cuentos = presumedJson['cuentos'] as Map<String, dynamic>;
        cuentos['d-toc-toc'] = {
          'n': 1,
          'primera': curseNow - _dayMs,
          'ultima': curseNow - _dayMs,
          'perdido': 0,
          'presunto': 1,
        };

        final presumed = _DoneHarness(
          t,
          nowMs: curseNow,
          json: jsonEncode(presumedJson),
          options: const ReviewOptions(only: ['toca']),
        );
        await presumed.open();
        await presumed.playToEnd();

        expect(presumed.s.planner.exampleSentence(tocaWord), isNull);
        final playedPresumed = presumed.s.played.firstWhere(
          (q) => !q.again && q.item?.word == 'toca',
        );
        expect(playedPresumed.item, isA<MeaningItem>());

        final row2 = presumed.s.end!.groups.single.rows.single;
        expect(row2.word, 'toca');
        expect(row2.clip, 'w_toca');
        expect(row2.text, 'toca');
        // the word and when it comes back, no sentence line
        expect(
          [
            for (final w in t.widgetList<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('end_word_toca')),
                matching: find.byType(Text),
              ),
            ))
              w.data,
          ],
          ['toca', RepasoStrings.back(row2.days!)],
        );
        expect(
          find.text('Coquí toca la puerta. ¡Toc, toc, toc!'),
          findsNothing,
        );
        expect(find.text('Coquí toca la puerta. ¡Toc, toc!'), findsNothing);

        presumed.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_toca')));
        await presumed.settle();
        expect(presumed.clips.plays.last['id'], 'w_toca');
      },
    );

    testWidgets(
      '"puerta" asked via MeaningItem when its stories are finished shows Tier 1 sentence and tap plays it',
      (t) async {
        // With no dedicated single-word picture assets, puerta has [hear, meaning].
        // Setting ear.n = 1 (and fallos = 0) makes scoredKind pick GameKind.meaning;
        // answering increments n to 2 -> Tier 1 index 2 ('abre_puerta').
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final puertaEar =
            ((base['palabras'] as Map<String, dynamic>)['puerta']
                    as Map<String, dynamic>)['ear']
                as Map<String, dynamic>;
        puertaEar['n'] = 1;
        puertaEar['fallos'] = 0;

        final h = _DoneHarness(
          t,
          nowMs: curseNow,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['puerta']),
        );
        await h.open();
        await h.playToEnd();

        final playedPuerta = h.s.played.firstWhere(
          (q) => !q.again && q.item?.word == 'puerta',
        );
        expect(playedPuerta.item, isA<MeaningItem>());

        final puertaData = realRepaso.word('puerta')!;
        final expected = h.s.planner.exampleSentence(puertaData)!;
        expect(expected.clip, 'abre_puerta');
        expect(expected.text, 'Abuela abre la puerta.');

        final row = h.s.end!.groups.single.rows.single;
        expect((row.clip, row.text), (expected.clip, expected.text));
        expect(find.text(expected.text), findsOneWidget);

        h.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_puerta')));
        await h.settle();
        expect(h.clips.plays.last['id'], expected.clip);
      },
    );

    testWidgets(
      'MeaningItem whose only sentences contain unmet tracked words stays single-line and plays solo',
      (t) async {
        final customData = RepasoData(
          words: [
            RepasoWord(
              word: 'hola',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: 'w_hola',
              meaning: 'hello',
              sentences: const [0],
            ),
            RepasoWord(
              word: 'uno',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: 'w_uno',
              meaning: 'one',
            ),
            RepasoWord(
              word: 'dos',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: 'w_dos',
              meaning: 'two',
            ),
            RepasoWord(
              word: 'luna',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: 'w_luna',
              meaning: 'moon',
            ),
          ],
          sentences: [
            RepasoSentence(
              clip: 'unmet_line',
              story: 'unplayed-story',
              text: 'Hola luna.',
              tokens: const ['hola', 'luna'],
              forbidden: const ['hola', 'luna'],
              forHearing: true,
              forBuilding: false,
            ),
          ],
        );

        final json = _jsonWith(
          nowMs: curseNow,
          words: {
            'hola': (n: 0, stage: 2, due: curseNow - 1000, aparcada: 0),
            'uno': (n: 0, stage: 2, due: curseNow + _dayMs, aparcada: 0),
            'dos': (n: 0, stage: 2, due: curseNow + _dayMs, aparcada: 0),
          },
        );

        final h = _DoneHarness(
          t,
          nowMs: curseNow,
          data: customData,
          json: json,
          options: const ReviewOptions(only: ['hola']),
        );
        await h.open();
        await h.playToEnd();

        final row = h.s.end!.groups.single.rows.single;
        expect(row.word, 'hola');
        expect(row.clip, 'w_hola');
        expect(row.text, 'hola');
        expect(find.text('Hola luna.'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('end_word_hola')),
            matching: find.text('hola'),
          ),
          findsOneWidget,
        );

        h.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_hola')));
        await h.settle();
        expect(h.clips.plays.last['id'], 'w_hola');
      },
    );

    testWidgets(
      'standalone phrase "¿de qué color?" with no sentences shows single-line and plays solo',
      (t) async {
        final base = jsonDecode(seedJson('curso')) as Map<String, dynamic>;
        final palabras = base['palabras'] as Map<String, dynamic>;
        palabras['¿de qué color?'] = {
          'w': '¿de qué color?',
          'primera': curseNow - _dayMs,
          'oida': 1,
          'ear': {
            'etapa': 2,
            'paso': 1,
            'seguidas': 0,
            'fallos': 0,
            'gap': 1,
            'due': curseNow - 1000,
            'aciertos': <int>[],
            'ultima': curseNow - _dayMs,
            'aparcada': 0,
            'marca': 0,
            'n': 0,
            'bien': 0,
          },
          'mouth': {
            'etapa': 0,
            'paso': 1,
            'seguidas': 0,
            'fallos': 0,
            'gap': 0,
            'due': 0,
            'aciertos': <int>[],
            'ultima': 0,
            'aparcada': 0,
            'marca': 0,
            'n': 0,
            'bien': 0,
          },
        };

        final h = _DoneHarness(
          t,
          nowMs: curseNow,
          json: jsonEncode(base),
          options: const ReviewOptions(only: ['¿de qué color?']),
        );
        await h.open();
        await h.playToEnd();

        final row = h.s.end!.groups.single.rows.single;
        expect(row.word, '¿de qué color?');
        expect(row.clip, 'w_de_que_color');
        expect(row.text, '¿de qué color?');
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('end_word_¿de qué color?')),
            matching: find.text('¿de qué color?'),
          ),
          findsOneWidget,
        );

        h.clips.plays.clear();
        await t.tap(find.byKey(const ValueKey('end_word_¿de qué color?')));
        await h.settle();
        expect(h.clips.plays.last['id'], 'w_de_que_color');
      },
    );
  });

  group('Full curso.json Done screen layout & contrast', () {
    for (final cfg in const [
      (w: 390.0, h: 844.0, dpr: 3.0, text: 1.0),
      (w: 390.0, h: 844.0, dpr: 3.0, text: 1.6),
      (w: 412.0, h: 915.0, dpr: 2.625, text: 1.0),
      (w: 412.0, h: 915.0, dpr: 2.625, text: 1.6),
    ]) {
      testWidgets(
        'all 10 rows have sentences, zero overflow, and >= 4.5 contrast at ${cfg.w.toInt()}x${cfg.h.toInt()} text ${cfg.text}x',
        (t) async {
          if (cfg.w == 390.0 && cfg.text == 1.6) {
            // Use _DoneHarness (which ensures tiles are scrolled into view before tapping)
            // so the full session reaches the Done screen at 390x844 @ 1.6x text scale.
            final h = _DoneHarness(t, nowMs: curseNow);
            await h.open(w: cfg.w, h: cfg.h, dpr: cfg.dpr, text: cfg.text);
            await h.playToEnd(shouldMiss: (it, idx) => idx == 0);

            expect(h.s.screen, LessonScreen.end);
            expect(t.takeException(), isNull);

            final rows = [
              for (final g in h.s.end!.groups)
                for (final r in g.rows) r,
            ];
            expect(rows, hasLength(10));
            for (final r in rows) {
              expect(r.text, isNotEmpty, reason: r.word);
              expect(r.text, isNot(r.word), reason: r.word);
              final played = h.s.played.firstWhere(
                (q) =>
                    !q.again &&
                    q.item?.scored == true &&
                    q.item!.word == r.word,
              );
              if (played.item is MeaningItem) {
                expect(
                  h.s.planner.exampleSentence(realRepaso.word(r.word)!),
                  isNotNull,
                  reason: r.word,
                );
              }
            }

            final missedSub = RepasoStrings.missedComingBack([0], count: 1);
            final subText = t.widget<Text>(find.text(missedSub));
            expect(
              contrast(subText.style!.color!, NocheColors.lessonGround),
              greaterThanOrEqualTo(4.5),
            );
            return;
          }

          final sc = Screen(t);
          await sc.open(w: cfg.w, h: cfg.h, dpr: cfg.dpr, text: cfg.text);
          await sc.play();

          expect(sc.s.screen, LessonScreen.end);
          expect(t.takeException(), isNull);

          final rows = [
            for (final g in sc.s.end!.groups)
              for (final r in g.rows) r,
          ];
          expect(rows, hasLength(10));
          for (final r in rows) {
            expect(r.text, isNotEmpty, reason: r.word);
            expect(r.text, isNot(r.word), reason: r.word);
          }

          final missedSub = RepasoStrings.missedComingBack([0], count: 1);
          final subText = t.widget<Text>(find.text(missedSub));
          expect(
            contrast(subText.style!.color!, NocheColors.lessonGround),
            greaterThanOrEqualTo(4.5),
          );
        },
      );
    }
  });
}
