@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/languages_data.dart';
import 'package:feature_profile/src/me_data.dart';
import 'package:feature_profile/src/motion.dart';
import 'package:feature_profile/src/study_bar_chart.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/town_place_progress.dart';
import 'package:feature_profile/src/yo_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart';
import 'support/harness.dart';

/// Monday 23 Nov 2026 12:00 UTC -> prior 6 days are T, W, T, F, S, S, Today
/// (matching the weekday sequence on `docs/proyecto/noche/Noche-Yo.dc.html`).
final int _boardMondayUtcMs = DateTime.utc(
  2026,
  11,
  23,
  12,
).millisecondsSinceEpoch;

class _TenPlaceCourse extends FakeCourseCatalog {
  _TenPlaceCourse({required super.language, super.fetch})
    : _places = DevCourse().places;

  final List<Place> _places;

  @override
  List<Place> get places => _places;
}

class _CustomPlacesCourse extends FakeCourseCatalog {
  _CustomPlacesCourse(this._places);

  final List<Place> _places;

  @override
  List<Place> get places => _places;
}

class _CustomLanguageProgressStore extends FakeProgressStore {
  _CustomLanguageProgressStore({
    super.clock,
    super.json,
    super.streakFreezes,
    this.customStageMax = 4,
    this.minutesOnOverride,
  });

  final int customStageMax;
  final double Function(DateTime day)? minutesOnOverride;

  @override
  int get stageMax => customStageMax;

  @override
  double minutesOn(DateTime day) =>
      minutesOnOverride?.call(day) ?? super.minutesOn(day);
}

class _CheckOnlyProgressStore implements ProgressStore, CheckProgressStore {
  _CheckOnlyProgressStore({FakeProgressStore? inner})
    : _inner = inner ?? FakeProgressStore(clock: FakeClock(_boardMondayUtcMs));

  final FakeProgressStore _inner;

  @override
  Stream<void> get changes => _inner.changes;
  @override
  Map<String, dynamic> get raw => _inner.raw;
  @override
  Iterable<WordRecord> get words => _inner.words;
  @override
  WordRecord? word(String w) => _inner.word(w);
  @override
  StoryRecord? story(String id) => _inner.story(id);
  @override
  bool played(String id) => _inner.played(id);
  @override
  List<String> due(Skill skill, {int? at}) => _inner.due(skill, at: at);
  @override
  WordRecord heard(String w) => _inner.heard(w);
  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => _inner.answer(w, skill, ok: ok, ms: ms, intro: intro);
  @override
  void storyFinished(StoryResult r) => _inner.storyFinished(r);
  @override
  void presume(List<String> words, List<String> stories, List<Object?> log) =>
      _inner.presume(words, stories, log);
  @override
  void listened(String id) => _inner.listened(id);
  @override
  bool hasRead(String id) => _inner.hasRead(id);
  @override
  void markRead(String id) => _inner.markRead(id);
  @override
  void addMinutes(double m) => _inner.addMinutes(m);
  @override
  double get minutes => _inner.minutes;
  @override
  int get streak => _inner.streak;
  @override
  bool openForSpeaking(String w) => _inner.openForSpeaking(w);
  @override
  Object? setting(String key) => _inner.setting(key);
  @override
  void setSetting(String key, Object value) => _inner.setSetting(key, value);
  @override
  List<String> get added => _inner.added;
  @override
  void add(String wordOrGoal) => _inner.add(wordOrGoal);
  @override
  Map<String, dynamic>? get levelResult => _inner.levelResult;
  @override
  String export() => _inner.export();
  @override
  void import(String json) => _inner.import(json);
  @override
  void reset() => _inner.reset();

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      _inner.skillCheckResults;
  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) =>
      _inner.skillCheckResult(skill);
  @override
  void saveSkillCheckResult(SkillCheckResult result) =>
      _inner.saveSkillCheckResult(result);
  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      _inner.skillCheckInProgress(skill);
  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) =>
      _inner.saveSkillCheckInProgress(progress);
  @override
  void clearSkillCheckInProgress(CheckSkill skill) =>
      _inner.clearSkillCheckInProgress(skill);
  @override
  List<StageExamResult> get stageExamResults => _inner.stageExamResults;
  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) =>
      _inner.latestStageExamResult(stage);
  @override
  bool stageExamPassed(CheckLevel stage) => _inner.stageExamPassed(stage);
  @override
  void saveStageExamResult(StageExamResult result) =>
      _inner.saveStageExamResult(result);
}

/// Seeds a learner matching the shape of `Noche-Yo.dc.html`:
/// 212 total minutes, 6-day streak, 7 days of minutes `[28, 35, 30, 41, 36, 30, 12]`,
/// goal 30, 2 places done (currently on place 3, La cocina), 96 words heard
/// (41 Listening good, 17 Speaking good).
DevFixture _weekLearnerFixture({int? nowMs}) {
  final clockMs = nowMs ?? _boardMondayUtcMs;
  final todayLocal = DateTime.fromMillisecondsSinceEpoch(clockMs);
  final daily = <int>[28, 35, 30, 41, 36, 30, 12];
  final minutosDia = <String, num>{};
  final dias = <String, int>{};
  for (var i = 0; i < daily.length; i++) {
    final offset = daily.length - 1 - i;
    final day = DateTime.utc(
      todayLocal.year,
      todayLocal.month,
      todayLocal.day - offset,
    );
    final key = civilIsoDay(day);
    minutosDia[key] = daily[i];
    // 6-day streak ending today (offsets 0..5).
    if (offset < 6) dias[key] = 1;
  }

  final rawJson = jsonEncode({
    'palabras': <String, dynamic>{},
    'dias': dias,
    'cuentos': <String, dynamic>{},
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
    'minutos': 212,
    'minutosDia': minutosDia,
    'v': 1,
  });

  final f = fixture(json: rawJson, nowMs: clockMs);
  // Finish first 2 places so current place is place 3 (La cocina).
  for (final place in f.services.course.places.take(2)) {
    for (final storyId in place.stories) {
      f.progress.storyFinished(StoryResult(id: storyId));
    }
  }
  // Seed 96 words: 41 listening good (etapa 4), 17 speaking good (etapa 4).
  for (var i = 0; i < 96; i++) {
    f.progress.put(
      WordRecord(
        w: 'palabra_$i',
        primera: clockMs,
        oida: 3,
        ear: SkillRecord(etapa: i < 41 ? 4 : 2),
        mouth: SkillRecord(etapa: i < 17 ? 4 : (i < 40 ? 2 : 0)),
      ),
    );
  }
  return f;
}

void _setPhone(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double dpr = 3.0,
}) {
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

Future<void> _pumpMeWithChrome(
  WidgetTester tester, {
  required Services services,
  Size size = const Size(390, 844),
  double dpr = 3.0,
  TextDirection textDirection = TextDirection.ltr,
  double Function(DateTime day)? minutesOn,
  int? stageMax,
  String? level,
  Key? boundaryKey,
}) async {
  _setPhone(tester, size: size, dpr: dpr);
  final lang = services.course.language;
  Widget content = Stack(
    fit: StackFit.expand,
    children: [
      YoScreen(
        services: services,
        minutesOn: minutesOn,
        stageMax: stageMax,
        level: level,
      ),
      Align(
        alignment: AlignmentDirectional.bottomCenter,
        child: NocheTabBar(
          selectedId: NocheTabs.me,
          tabNames: lang.tabNames,
          script: lang.script,
          languageCode: lang.code,
          respectSafeArea: false,
          onTap: (_) {},
        ),
      ),
    ],
  );
  if (boundaryKey != null) {
    content = RepaintBoundary(key: boundaryKey, child: content);
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: coquiTheme(),
      home: Directionality(
        textDirection: textDirection,
        child: Scaffold(backgroundColor: NocheColors.ground, body: content),
      ),
    ),
  );
  await settle(tester);
}

void main() {
  group('me_data unit tests', () {
    test(
      'builds 7-day rolling local bars with weekday initials and Today last',
      () {
        final f = _weekLearnerFixture();
        final data = buildMeViewData(services: f.services);
        expect(data.totalMinutes, 212);
        expect(data.streak, 6);
        expect(data.streakLabel, '6 days');
        expect(data.goalMinutes, 30);
        expect(data.selectedMinutePill, 30);
        expect(data.weekBars.map((b) => b.label).toList(), [
          'T',
          'W',
          'T',
          'F',
          'S',
          'S',
          'Today',
        ]);
        expect(data.weekBars.map((b) => b.roundedMinutes).toList(), [
          28,
          35,
          30,
          41,
          36,
          30,
          12,
        ]);
        expect(data.weekBars.last.isToday, isTrue);
        expect(
          data.weekChartSemanticLabel,
          'Minutes studied in the last 7 days: 28, 35, 30, 41, 36, 30, and 12 so far today. Your goal is 30 min a day.',
        );
        expect(data.currentPlace?.n, 3);
        expect(data.currentPlace?.name, 'La cocina');
        expect(data.placeTotal, 10);
        expect(data.placeDashes, [
          NocheDashState.done,
          NocheDashState.done,
          NocheDashState.current,
          NocheDashState.notYet,
          NocheDashState.notYet,
          NocheDashState.notYet,
          NocheDashState.notYet,
          NocheDashState.notYet,
          NocheDashState.notYet,
          NocheDashState.notYet,
        ]);
        expect(
          data.placeDashesSemanticLabel,
          'Places: 2 done, on place 3, 7 to go',
        );
        expect(data.totalWords, 96);
        expect(data.listeningGood, 41);
        expect(data.speakingGood, 17);
        expect(data.tracksReading, isFalse);
      },
    );

    test('resolveLevel reads progress.cefrLevel including a1Done upgrade', () {
      final a1Done = fixture(
        json: jsonEncode({
          'nivel': {'a1Done': 1},
        }),
      );
      expect(resolveLevel(a1Done.progress), 'A2');
      final data = buildMeViewData(services: a1Done.services);
      expect(data.level, 'A2');
      expect(data.tracksReading, isTrue);
      expect(resolveLevel(a1Done.progress, 'B1'), 'B1');
    });

    test('respects custom stageMax, minutesOn callback, and level', () {
      final f = _weekLearnerFixture();
      final data = buildMeViewData(
        services: f.services,
        stageMax: 5,
        minutesOn: (_) => 15,
        level: 'A2',
      );
      // At stageMax = 5, words at etapa 4 are not good yet.
      expect(data.listeningGood, 0);
      expect(data.speakingGood, 0);
      expect(data.weekBars.every((b) => b.roundedMinutes == 15), isTrue);
      expect(data.level, 'A2');
      expect(data.tracksReading, isTrue);
    });

    test(
      'all places done marks every built place done with zero current dashes',
      () {
        final clock = FakeClock(_boardMondayUtcMs);
        final course = _CustomPlacesCourse([
          Place(id: 'p1', n: 1, name: 'Uno', en: 'One', stories: const ['s1']),
          Place(id: 'p2', n: 2, name: 'Dos', en: 'Two', stories: const ['s2']),
        ]);
        final progress = FakeProgressStore(clock: clock);
        progress.storyFinished(StoryResult(id: 's1'));
        progress.storyFinished(StoryResult(id: 's2'));
        final services = fakeServices(
          progress: progress,
          course: course,
          clock: clock,
        );
        final data = buildMeViewData(services: services);
        expect(data.placeDashes, [NocheDashState.done, NocheDashState.done]);
        expect(data.placeDashesSemanticLabel, 'Places: 2 done, 0 to go');
      },
    );

    test('empty-story places are skipped as current and stay notYet; header and orange dash agree', () {
      final clock = FakeClock(_boardMondayUtcMs);
      final course = _CustomPlacesCourse([
        Place(id: 'p1', n: 1, name: 'Uno', en: 'One', stories: const ['s1']),
        Place(id: 'p2', n: 2, name: 'Empty', en: 'Empty', stories: const []),
        Place(id: 'p3', n: 3, name: 'Tres', en: 'Three', stories: const ['s3']),
      ]);
      final progress = FakeProgressStore(clock: clock);
      progress.storyFinished(StoryResult(id: 's1'));
      final services = fakeServices(
        progress: progress,
        course: course,
        clock: clock,
      );
      final data = buildMeViewData(services: services);
      expect(data.currentPlace?.n, 3);
      expect(data.placeDashes, [
        NocheDashState.done,
        NocheDashState.notYet,
        NocheDashState.current,
      ]);
      expect(
        data.placeDashesSemanticLabel,
        'Places: 1 done, on place 3, 1 to go',
      );

      // When all built places are done and trailing places are empty (like seed 'todo'),
      // completed places remain done and empty places remain notYet with no current dash.
      final todoFixture = fixture(seed: 'todo', nowMs: _boardMondayUtcMs);
      final todoData = buildMeViewData(services: todoFixture.services);
      expect(
        todoData.placeDashes.where((s) => s == NocheDashState.current),
        isEmpty,
      );
      expect(
        todoData.placeDashes.where((s) => s == NocheDashState.done),
        hasLength(3),
      );
      expect(todoData.placeDashesSemanticLabel, 'Places: 3 done, 7 to go');
    });

    test('7-day rolling window advances on local midnight boundaries', () {
      final beforeMidnight = DateTime(
        2026,
        11,
        23,
        23,
        30,
      ).millisecondsSinceEpoch;
      final afterMidnight = DateTime(
        2026,
        11,
        24,
        0,
        30,
      ).millisecondsSinceEpoch;

      final fBefore = fixture(seed: 'vacio', nowMs: beforeMidnight);
      final beforeData = buildMeViewData(services: fBefore.services);
      expect(beforeData.weekBars.map((b) => b.label).toList(), [
        'T',
        'W',
        'T',
        'F',
        'S',
        'S',
        'Today',
      ]);
      expect(civilIsoDay(beforeData.weekBars.last.day), '2026-11-23');

      final fAfter = fixture(seed: 'vacio', nowMs: afterMidnight);
      final afterData = buildMeViewData(services: fAfter.services);
      expect(afterData.weekBars.map((b) => b.label).toList(), [
        'W',
        'T',
        'F',
        'S',
        'S',
        'M',
        'Today',
      ]);
      expect(civilIsoDay(afterData.weekBars.last.day), '2026-11-24');
    });

    test('reads multi-day minutes from LanguageProgressStore.minutesOn without raw minutosDia', () {
      final clock = FakeClock(
        DateTime.utc(2026, 11, 20, 12).millisecondsSinceEpoch,
      );
      final progress = FakeProgressStore(clock: clock);
      progress.addMinutes(18);
      clock.advance(const Duration(days: 2));
      progress.addMinutes(25.5);
      clock.advance(const Duration(days: 1));
      progress.addMinutes(12);

      expect(progress.raw['minutosDia'], isNull);

      final services = fakeServices(progress: progress, clock: clock);
      final data = buildMeViewData(services: services);
      expect(data.weekBars.map((b) => b.minutes).toList(), [
        0,
        0,
        0,
        18,
        0,
        25.5,
        12,
      ]);
      expect(data.weekBars.map((b) => b.roundedMinutes).toList(), [
        0,
        0,
        0,
        18,
        0,
        26,
        12,
      ]);
      expect(
        data.weekChartSemanticLabel,
        'Minutes studied in the last 7 days: 0, 0, 0, 18, 0, 26, and 12 so far today. Your goal is 30 min a day.',
      );
    });

    test('readMinutesOn prefers positive finite store minutesOn over raw minutosDia and falls back otherwise', () {
      final dayWithBoth = DateTime.utc(2026, 11, 23);
      final dayZero = DateTime.utc(2026, 11, 22);
      final dayNegative = DateTime.utc(2026, 11, 21);
      final dayNan = DateTime.utc(2026, 11, 20);
      final dayInf = DateTime.utc(2026, 11, 19);
      final dayMissing = DateTime.utc(2026, 11, 18);

      final rawJson = jsonEncode({
        'minutosDia': {
          civilIsoDay(dayWithBoth): 99,
          civilIsoDay(dayZero): 14,
          civilIsoDay(dayNegative): 21.5,
          civilIsoDay(dayNan): 7,
          civilIsoDay(dayInf): 11,
        },
      });

      final progress = _CustomLanguageProgressStore(
        clock: FakeClock(_boardMondayUtcMs),
        json: rawJson,
        minutesOnOverride: (day) => switch (civilIsoDay(day)) {
          '2026-11-23' => 42.5,
          '2026-11-22' => 0,
          '2026-11-21' => -5,
          '2026-11-20' => double.nan,
          '2026-11-19' => double.infinity,
          _ => 0,
        },
      );

      expect(readMinutesOn(progress, dayWithBoth), 42.5);
      expect(readMinutesOn(progress, dayZero), 14);
      expect(readMinutesOn(progress, dayNegative), 21.5);
      expect(readMinutesOn(progress, dayNan), 7);
      expect(readMinutesOn(progress, dayInf), 11);
      expect(readMinutesOn(progress, dayMissing), 0);
    });

    test('buildMeViewData flows store stageMax and still allows explicit overrides', () {
      final clock = FakeClock(_boardMondayUtcMs);
      final progress = _CustomLanguageProgressStore(
        clock: clock,
        streakFreezes: 2,
        customStageMax: 5,
      );
      progress.put(
        WordRecord(
          w: 'uno',
          primera: _boardMondayUtcMs,
          ear: SkillRecord(etapa: 4),
        ),
      );
      progress.put(
        WordRecord(
          w: 'dos',
          primera: _boardMondayUtcMs,
          ear: SkillRecord(etapa: 4),
        ),
      );
      progress.put(
        WordRecord(
          w: 'tres',
          primera: _boardMondayUtcMs,
          ear: SkillRecord(etapa: 5),
          mouth: SkillRecord(etapa: 5),
        ),
      );

      final services = fakeServices(progress: progress, clock: clock);
      final fromStore = buildMeViewData(services: services);
      expect(fromStore.stageMax, 5);
      expect(fromStore.listeningGood, 1);
      expect(fromStore.speakingGood, 1);

      final overridden = buildMeViewData(services: services, stageMax: 4);
      expect(overridden.stageMax, 4);
      expect(overridden.listeningGood, 3);
      expect(overridden.speakingGood, 1);
    });

    MeViewData buildViaStoreMinutesOn({
      required int nowMs,
      required Map<String, double> minutesByDay,
      Duration? utcOffset,
    }) {
      final queriedDays = <DateTime>[];
      final clock = FakeClock(nowMs);
      final progress = _CustomLanguageProgressStore(
        clock: clock,
        minutesOnOverride: (day) {
          queriedDays.add(day);
          expect(day.isUtc, isTrue);
          expect(day.hour, 0);
          expect(day.minute, 0);
          expect(day.second, 0);
          expect(day.millisecond, 0);
          expect(day.microsecond, 0);
          return minutesByDay[civilIsoDay(day)] ?? 0;
        },
      );
      expect(progress.raw['minutosDia'], isNull);
      final data = buildMeViewData(
        services: fakeServices(progress: progress, clock: clock),
        utcOffset: utcOffset,
      );
      expect(queriedDays, data.weekBars.map((b) => b.day).toList());
      return data;
    }

    MeViewData buildViaRawMinutosDia({
      required int nowMs,
      required Map<String, double> minutesByDay,
      Duration? utcOffset,
    }) {
      final clock = FakeClock(nowMs);
      final progress = FakeProgressStore(
        clock: clock,
        json: jsonEncode({'minutosDia': minutesByDay}),
      );
      for (final key in minutesByDay.keys) {
        final parts = key.split('-').map(int.parse).toList();
        expect(
          progress.minutesOn(DateTime.utc(parts[0], parts[1], parts[2])),
          0,
        );
      }
      return buildMeViewData(
        services: fakeServices(progress: progress, clock: clock),
        utcOffset: utcOffset,
      );
    }

    test(
      'evening west of UTC uses local calendar day instead of tomorrow UTC',
      () {
        final nowMs = DateTime.utc(2026, 3, 3, 1, 0).millisecondsSinceEpoch;
        const offset = Duration(hours: -4);
        const seeded = <String, double>{
          '2026-02-24': 5,
          '2026-03-01': 9,
          '2026-03-02': 14,
          '2026-03-03': 27,
        };
        const expectedDates = [
          '2026-02-24',
          '2026-02-25',
          '2026-02-26',
          '2026-02-27',
          '2026-02-28',
          '2026-03-01',
          '2026-03-02',
        ];
        const expectedLabels = ['T', 'W', 'T', 'F', 'S', 'S', 'Today'];
        const expectedMinutes = <double>[5, 0, 0, 0, 0, 9, 14];

        for (final data in [
          buildViaStoreMinutesOn(
            nowMs: nowMs,
            minutesByDay: seeded,
            utcOffset: offset,
          ),
          buildViaRawMinutosDia(
            nowMs: nowMs,
            minutesByDay: seeded,
            utcOffset: offset,
          ),
        ]) {
          expect(
            data.weekBars.map((b) => civilIsoDay(b.day)).toList(),
            expectedDates,
          );
          expect(data.weekBars.map((b) => b.label).toList(), expectedLabels);
          expect(civilIsoDay(data.weekBars.last.day), '2026-03-02');
          expect(data.weekBars.last.isToday, isTrue);
          expect(data.weekBars.last.minutes, 14);
          expect(data.weekBars.map((b) => b.minutes).toList(), expectedMinutes);
        }
      },
    );

    test('just after midnight east of UTC uses local calendar day instead of yesterday UTC', () {
      final nowMs = DateTime.utc(2026, 3, 2, 15, 30).millisecondsSinceEpoch;
      const offset = Duration(hours: 9);
      const seeded = <String, double>{
        '2026-02-25': 6,
        '2026-03-02': 19,
        '2026-03-03': 8,
      };
      const expectedDates = [
        '2026-02-25',
        '2026-02-26',
        '2026-02-27',
        '2026-02-28',
        '2026-03-01',
        '2026-03-02',
        '2026-03-03',
      ];
      const expectedLabels = ['W', 'T', 'F', 'S', 'S', 'M', 'Today'];
      const expectedMinutes = <double>[6, 0, 0, 0, 0, 19, 8];

      for (final data in [
        buildViaStoreMinutesOn(
          nowMs: nowMs,
          minutesByDay: seeded,
          utcOffset: offset,
        ),
        buildViaRawMinutosDia(
          nowMs: nowMs,
          minutesByDay: seeded,
          utcOffset: offset,
        ),
      ]) {
        expect(
          data.weekBars.map((b) => civilIsoDay(b.day)).toList(),
          expectedDates,
        );
        expect(data.weekBars.map((b) => b.label).toList(), expectedLabels);
        expect(civilIsoDay(data.weekBars.last.day), '2026-03-03');
        expect(data.weekBars.last.isToday, isTrue);
        expect(data.weekBars.last.minutes, 8);
        expect(data.weekBars[5].minutes, 19);
        expect(data.weekBars.map((b) => b.minutes).toList(), expectedMinutes);
      }
    });

    test('steps across spring-forward and fall-back DST transitions without skipping or duplicating days', () {
      const dstCases = [
        (
          year: 2026,
          month: 3,
          day: 9,
          expectedDates: [
            '2026-03-03',
            '2026-03-04',
            '2026-03-05',
            '2026-03-06',
            '2026-03-07',
            '2026-03-08',
            '2026-03-09',
          ],
          expectedMinutes: <double>[11, 12, 13, 14, 15, 16, 17],
        ),
        (
          year: 2026,
          month: 11,
          day: 2,
          expectedDates: [
            '2026-10-27',
            '2026-10-28',
            '2026-10-29',
            '2026-10-30',
            '2026-10-31',
            '2026-11-01',
            '2026-11-02',
          ],
          expectedMinutes: <double>[21, 22, 23, 24, 25, 26, 27],
        ),
      ];

      for (final c in dstCases) {
        final nowMs = DateTime(
          c.year,
          c.month,
          c.day,
          0,
          30,
        ).millisecondsSinceEpoch;
        final seeded = <String, double>{
          for (var i = 0; i < c.expectedDates.length; i++)
            c.expectedDates[i]: c.expectedMinutes[i],
        };
        for (final data in [
          buildViaStoreMinutesOn(nowMs: nowMs, minutesByDay: seeded),
          buildViaRawMinutosDia(nowMs: nowMs, minutesByDay: seeded),
        ]) {
          expect(
            data.weekBars.map((b) => civilIsoDay(b.day)).toList(),
            c.expectedDates,
          );
          expect(
            data.weekBars.map((b) => b.minutes).toList(),
            c.expectedMinutes,
          );
          expect(data.weekBars.last.isToday, isTrue);
        }
      }
    });

    test('default local path follows device local calendar and readMinutesOn normalizes local and UTC days', () {
      for (final instant in [
        DateTime.utc(2026, 3, 3, 1, 0),
        DateTime.utc(2026, 3, 2, 15, 30),
      ]) {
        final nowMs = instant.millisecondsSinceEpoch;
        final expectedLocal = DateTime.fromMillisecondsSinceEpoch(nowMs);
        final prevKey = civilIsoDay(
          DateTime.utc(
            expectedLocal.year,
            expectedLocal.month,
            expectedLocal.day - 1,
          ),
        );
        final todayKey = civilIsoDay(expectedLocal);
        final nextKey = civilIsoDay(
          DateTime.utc(
            expectedLocal.year,
            expectedLocal.month,
            expectedLocal.day + 1,
          ),
        );
        final seeded = <String, double>{prevKey: 31, todayKey: 42, nextKey: 53};
        for (final data in [
          buildViaStoreMinutesOn(nowMs: nowMs, minutesByDay: seeded),
          buildViaRawMinutosDia(nowMs: nowMs, minutesByDay: seeded),
        ]) {
          expect(civilIsoDay(data.weekBars.last.day), todayKey);
          expect(data.weekBars.last.minutes, 42);
          expect(data.weekBars[5].minutes, 31);
        }
      }

      // Verify readMinutesOn normalizes both local and UTC DateTimes to DateTime.utc(y, m, d).
      final queriedStoreDays = <DateTime>[];
      final storeProgress = _CustomLanguageProgressStore(
        clock: FakeClock(_boardMondayUtcMs),
        minutesOnOverride: (day) {
          queriedStoreDays.add(day);
          return civilIsoDay(day) == '2026-03-02' ? 18.5 : 0;
        },
      );
      final localEvening = DateTime(2026, 3, 2, 21, 30);
      final utcLabel = DateTime.utc(2026, 3, 2);
      expect(readMinutesOn(storeProgress, localEvening), 18.5);
      expect(readMinutesOn(storeProgress, utcLabel), 18.5);
      expect(queriedStoreDays, [utcLabel, utcLabel]);
      expect(queriedStoreDays.every((d) => d.isUtc), isTrue);

      final fallbackProgress = FakeProgressStore(
        clock: FakeClock(_boardMondayUtcMs),
        json: jsonEncode({
          'minutosDia': {'2026-03-02': 24.5},
        }),
      );
      expect(readMinutesOn(fallbackProgress, localEvening), 24.5);
      expect(readMinutesOn(fallbackProgress, utcLabel), 24.5);
    });

    test('isCountedWord excludes unverified markMet (etapa 0) records and counts etapa >= 1', () {
      expect(
        isCountedWord(
          WordRecord(
            w: 'puerta',
            primera: _boardMondayUtcMs,
            ear: SkillRecord(etapa: 0),
            mouth: SkillRecord(etapa: 0),
          ),
        ),
        isFalse,
      );
      expect(
        isCountedWord(
          WordRecord(
            w: 'puerta',
            primera: _boardMondayUtcMs,
            ear: SkillRecord(etapa: 0),
            mouth: SkillRecord(etapa: 0),
            read: SkillRecord(etapa: 0),
          ),
        ),
        isFalse,
      );
      expect(
        isCountedWord(
          WordRecord.fromJson({
            'w': 'puerta',
            'primera': _boardMondayUtcMs,
            'oida': 0,
            'ear': {'etapa': 0},
            'mouth': {'etapa': 0},
            'met': true,
            'recheck': true,
          }),
        ),
        isFalse,
      );

      expect(
        isCountedWord(
          WordRecord(
            w: 'hola',
            primera: _boardMondayUtcMs,
            oida: 1,
            ear: SkillRecord(etapa: 1),
          ),
        ),
        isTrue,
      );
      expect(
        isCountedWord(
          WordRecord(
            w: 'casa',
            primera: _boardMondayUtcMs,
            ear: SkillRecord(etapa: 2),
          ),
        ),
        isTrue,
      );
      expect(
        isCountedWord(
          WordRecord(
            w: 'mesa',
            primera: _boardMondayUtcMs,
            mouth: SkillRecord(etapa: 2),
          ),
        ),
        isTrue,
      );
      expect(
        isCountedWord(
          WordRecord(
            w: 'libro',
            primera: _boardMondayUtcMs,
            read: SkillRecord(etapa: 2),
          ),
        ),
        isTrue,
      );
    });

    test('buildMeViewData excludes markMet-only words from totalWords and fractions until delayed check passes', () {
      final clock = FakeClock(_boardMondayUtcMs);
      final progress = FakeProgressStore(
        clock: clock,
        json: jsonEncode({
          'palabras': {
            'puerta': {
              'w': 'puerta',
              'primera': _boardMondayUtcMs,
              'oida': 0,
              'ear': {'etapa': 0},
              'mouth': {'etapa': 0},
              'met': true,
              'recheck': true,
            },
          },
        }),
      );
      progress.put(
        WordRecord(
          w: 'casa',
          primera: _boardMondayUtcMs,
          oida: 3,
          ear: SkillRecord(etapa: 4),
          mouth: SkillRecord(etapa: 4),
        ),
      );

      final services = fakeServices(progress: progress, clock: clock);
      final before = buildMeViewData(services: services);
      expect(before.totalWords, 1);
      expect(before.listeningGood, 1);
      expect(before.speakingGood, 1);
      expect(before.listeningFraction, 1.0);
      expect(before.speakingFraction, 1.0);

      final earAfter = progress.answer('puerta', Skill.ear, ok: true);
      expect(earAfter.etapa, 2);

      final after = buildMeViewData(services: services);
      expect(after.totalWords, 2);
      expect(after.listeningGood, 1);
      expect(after.speakingGood, 1);
      expect(after.listeningFraction, 0.5);
      expect(after.speakingFraction, 0.5);
    });

    test('levelCheckHelpText and MeViewData.levelCheckHelp cover all 4-skill and legacy states', () {
      final fresh = fixture(seed: 'vacio', nowMs: _boardMondayUtcMs);
      expect(
        levelCheckHelpText(fresh.progress, resolvedLevel: 'A1'),
        '$yoLevelCheckHelp $yoLevelCheckNotDone',
      );
      expect(
        buildMeViewData(services: fresh.services).levelCheckHelp,
        '$yoLevelCheckHelp $yoLevelCheckNotDone',
      );

      // Blank testId checkpoint is ignored.
      fresh.progress.saveSkillCheckInProgress(
        SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: '   ',
          taskIndex: 0,
          startedAtMs: _boardMondayUtcMs,
          updatedAtMs: _boardMondayUtcMs,
        ),
      );
      expect(
        levelCheckHelpText(fresh.progress, resolvedLevel: 'A1'),
        '$yoLevelCheckHelp $yoLevelCheckNotDone',
      );

      // Non-blank in-progress checkpoint shows In progress.
      fresh.progress.saveSkillCheckInProgress(
        SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 'siele-reading-1',
          taskIndex: 1,
          startedAtMs: _boardMondayUtcMs,
          updatedAtMs: _boardMondayUtcMs,
        ),
      );
      expect(
        buildMeViewData(services: fresh.services).levelCheckHelp,
        '$yoLevelCheckHelp $yoLevelCheckInProgress',
      );

      // Partial completion: 1, 2, 3 of 4.
      final skills = [
        (CheckSkill.reading, 120, CheckLevel.b1),
        (CheckSkill.listening, 70, CheckLevel.a2),
        (CheckSkill.writing, 40, CheckLevel.a1),
      ];
      for (var i = 0; i < skills.length; i++) {
        final (skill, points, level) = skills[i];
        fresh.progress.saveSkillCheckResult(
          SkillCheckResult(
            skill: skill,
            points: points,
            level: level,
            completedAtMs: _boardMondayUtcMs,
          ),
        );
        expect(
          buildMeViewData(services: fresh.services).levelCheckHelp,
          '$yoLevelCheckHelp ${i + 1} of 4 skills done.',
        );
      }

      // All 4 done -> placed CEFR level.
      fresh.progress.saveSkillCheckResult(
        SkillCheckResult(
          skill: CheckSkill.speaking,
          points: 45,
          level: CheckLevel.a1,
          completedAtMs: _boardMondayUtcMs,
        ),
      );
      expect(
        buildMeViewData(services: fresh.services).levelCheckHelp,
        '$yoLevelCheckHelp Level: A2.',
      );

      // Non-downgrade when existing CEFR is higher than 4-skill placement.
      expect(
        levelCheckHelpText(fresh.progress, resolvedLevel: 'B1'),
        '$yoLevelCheckHelp Level: B1.',
      );
      expect(
        buildMeViewData(services: fresh.services, level: 'B1').levelCheckHelp,
        '$yoLevelCheckHelp Level: B1.',
      );

      // Custom ProgressStore implementing CheckProgressStore without LevelProgressStore.
      final checkOnly = _CheckOnlyProgressStore();
      expect(checkOnly, isNot(isA<LevelProgressStore>()));
      checkOnly.saveSkillCheckResult(
        SkillCheckResult(
          skill: CheckSkill.reading,
          points: 120,
          level: CheckLevel.b1,
          completedAtMs: _boardMondayUtcMs,
        ),
      );
      final checkOnlyServices = fakeServices(
        progress: checkOnly,
        clock: FakeClock(_boardMondayUtcMs),
      );
      expect(
        buildMeViewData(services: checkOnlyServices).levelCheckHelp,
        '$yoLevelCheckHelp 1 of 4 skills done.',
      );
      checkOnly.saveSkillCheckResult(
        SkillCheckResult(
          skill: CheckSkill.listening,
          points: 70,
          level: CheckLevel.a2,
          completedAtMs: _boardMondayUtcMs,
        ),
      );
      checkOnly.saveSkillCheckResult(
        SkillCheckResult(
          skill: CheckSkill.writing,
          points: 40,
          level: CheckLevel.a1,
          completedAtMs: _boardMondayUtcMs,
        ),
      );
      checkOnly.saveSkillCheckResult(
        SkillCheckResult(
          skill: CheckSkill.speaking,
          points: 45,
          level: CheckLevel.a1,
          completedAtMs: _boardMondayUtcMs,
        ),
      );
      expect(
        buildMeViewData(services: checkOnlyServices).levelCheckHelp,
        '$yoLevelCheckHelp Level: A2.',
      );

      // Legacy historias shows CEFR level, never story count.
      final legacy = fixture(
        nowMs: _boardMondayUtcMs,
        json: jsonEncode({
          'nivel': {
            't': _boardMondayUtcMs,
            'log': <Object?>[],
            'historias': 3,
            'cefr': 'A2',
          },
        }),
      );
      final legacyHelp = buildMeViewData(services: legacy.services)
          .levelCheckHelp;
      expect(legacyHelp, '$yoLevelCheckHelp Level: A2.');
      expect(legacyHelp, isNot(contains('stories')));
      expect(legacyHelp, isNot(contains('3')));
    });
  });

  group('N4.7 Me screen widget behaviour', () {
    testWidgets(
      'at A2 and above, Reading shows "Open now." without a fake progress count',
      (tester) async {
        final f = _weekLearnerFixture();
        await _pumpMeWithChrome(tester, services: f.services, level: 'A2');

        expect(find.text('A2 · place 3 of 10'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-reading')),
            matching: find.text('Open now.'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-reading')),
            matching: find.byType(NocheProgressBar),
          ),
          findsNothing,
        );
      },
    );
    testWidgets(
      'new learner hides streak, freeze line, Plans row, and Open every place; shows minutes studied, min pills, and A1 place 1',
      (tester) async {
        final f = fixture(seed: 'vacio', nowMs: _boardMondayUtcMs);
        await _pumpMeWithChrome(tester, services: f.services);

        expect(find.text('Me'), findsOneWidget);
        expect(find.text('How Coquí works'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
          '0',
        );
        expect(find.text('minutes studied'), findsOneWidget);
        expect(find.text('minutes listened'), findsNothing);
        expect(find.text('all languages'), findsOneWidget);
        expect(find.byKey(const Key('me-streak')), findsNothing);
        expect(find.byKey(const Key('me-streak-freezes')), findsNothing);
        expect(find.textContaining('freeze'), findsNothing);

        expect(find.text('Spanish'), findsOneWidget);
        expect(find.text('A1 · place 1 of 10'), findsOneWidget);
        expect(find.text('La casa'), findsOneWidget);
        expect(find.text('0 of 0 good'), findsNWidgets(2));
        expect(find.text('Reading'), findsOneWidget);
        expect(find.text('Open now. Counts from A2.'), findsOneWidget);

        expect(find.text('MINUTES A DAY'), findsOneWidget);
        for (final label in const ['15 min', '30 min', '60 min', '120 min']) {
          expect(
            find.descendant(
              of: find.byKey(const Key('yo-minutes-segmented')),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }
        expect(find.byKey(const Key('yo-minutes-help')), findsOneWidget);
        expect(find.text(yoPlanSized), findsOneWidget);

        expect(find.byKey(const Key('me-plan-row')), findsNothing);
        expect(find.text('Your plan'), findsNothing);
        expect(find.text('Course + Calls'), findsNothing);
        expect(find.text('Manage ›'), findsNothing);
        expect(find.byKey(const Key('yo-todo')), findsNothing);
        expect(find.text('Open every place'), findsNothing);
      },
    );

    testWidgets(
      'week learner shows streak, 7-day chart with goal, and never shows freeze, Plans, or Open every place',
      (tester) async {
        final f = _weekLearnerFixture();
        await _pumpMeWithChrome(tester, services: f.services);

        expect(
          tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
          '212',
        );
        expect(find.byKey(const Key('me-streak')), findsOneWidget);
        expect(find.text('6 days'), findsOneWidget);
        expect(find.byKey(const Key('me-streak-freezes')), findsNothing);
        expect(find.textContaining('freeze'), findsNothing);
        expect(find.byKey(const Key('me-plan-row')), findsNothing);
        expect(find.byKey(const Key('yo-todo')), findsNothing);

        final chart = tester.widget<MeStudyBarChart>(
          find.byKey(const Key('me-week-chart')),
        );
        expect(chart.items, hasLength(7));
        expect(chart.items.last.label, 'Today');
        expect(chart.items.last.highlighted, isTrue);
        expect(chart.goal, 30);

        expect(find.text('A1 · place 3 of 10'), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
        expect(find.text('41 of 96 good'), findsOneWidget);
        expect(find.text('17 of 96 good'), findsOneWidget);
      },
    );

    testWidgets(
      'language chip routes to LanguagesRoute and Me hides Plans row',
      (tester) async {
        final f = _weekLearnerFixture();
        await _pumpMeWithChrome(tester, services: f.services);

        expect(find.byKey(const Key('me-plan-row')), findsNothing);
        expect(find.text('Your plan'), findsNothing);

        await tester.tap(find.byKey(const Key('me-language-chip')));
        await settle(tester);
        expect(f.nav.routes, [const LanguagesRoute()]);
        expect(f.haptics.ticks, 1);
      },
    );

    testWidgets(
      'every interactive control meets the 48x48 touch target minimum',
      (tester) async {
        final f = _weekLearnerFixture();
        await pumpYo(tester, f);

        for (final key in const [
          Key('yo-how-it-works'),
          Key('me-language-chip'),
          Key('yo-habla'),
          Key('yo-level-check'),
          Key('about-row'),
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(
            size.height,
            greaterThanOrEqualTo(NocheSize.touch),
            reason: '$key height ${size.height} < ${NocheSize.touch}',
          );
          expect(
            size.width,
            greaterThanOrEqualTo(NocheSize.touch),
            reason: '$key width ${size.width} < ${NocheSize.touch}',
          );
        }

        for (final m in const ['15 min', '30 min', '60 min', '120 min']) {
          final segOption = find.descendant(
            of: find.byKey(const Key('yo-minutes-segmented')),
            matching: find.text(m),
          );
          final gesture = find.ancestor(
            of: segOption,
            matching: find.byType(GestureDetector),
          );
          final size = tester.getSize(gesture.first);
          expect(
            size.height,
            greaterThanOrEqualTo(NocheSize.touch),
            reason:
                'Minutes pill $m height ${size.height} < ${NocheSize.touch}',
          );
        }
      },
    );

    testWidgets('renders cleanly in both phone sizes and mirrors in RTL', (
      tester,
    ) async {
      for (final size in const [Size(390, 844), Size(412, 915)]) {
        final f = _weekLearnerFixture();
        await _pumpMeWithChrome(tester, services: f.services, size: size);
        expect(tester.takeException(), isNull);
        expect(find.text('Me'), findsOneWidget);
        expect(find.text('Speak in stories'), findsOneWidget);
        expect(find.text('Your plan'), findsNothing);
      }

      // RTL mirroring with Arabic test course.
      final clock = FakeClock(_boardMondayUtcMs);
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final arStore = FakeProgressStore(clock: clock);
      arStore.addMinutes(45);
      final services = fakeServices(
        progress: arStore,
        course: arCourse,
        clock: clock,
      );
      await _pumpMeWithChrome(
        tester,
        services: services,
        textDirection: TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      // In RTL, the start-aligned "Me" header sits to the right of the end-aligned pill.
      final titleRect = tester.getRect(find.text('Me'));
      final pillRect = tester.getRect(find.byKey(const Key('yo-how-it-works')));
      expect(titleRect.center.dx, greaterThan(pillRect.center.dx));
    });

    testWidgets(
      'YoScreen renders store-supplied minutesOn bars and stageMax without overrides and never shows streakFreezes',
      (tester) async {
        final clock = FakeClock(
          DateTime.utc(2026, 11, 20, 12).millisecondsSinceEpoch,
        );
        final progress = _CustomLanguageProgressStore(
          clock: clock,
          streakFreezes: 2,
          customStageMax: 5,
        );
        progress.addMinutes(18);
        clock.advance(const Duration(days: 2));
        progress.addMinutes(25.5);
        clock.advance(const Duration(days: 1));
        progress.addMinutes(12);

        progress.put(
          WordRecord(
            w: 'uno',
            primera: clock.nowMs(),
            ear: SkillRecord(etapa: 4),
          ),
        );
        progress.put(
          WordRecord(
            w: 'dos',
            primera: clock.nowMs(),
            ear: SkillRecord(etapa: 4),
          ),
        );
        progress.put(
          WordRecord(
            w: 'tres',
            primera: clock.nowMs(),
            ear: SkillRecord(etapa: 5),
            mouth: SkillRecord(etapa: 5),
          ),
        );

        expect(progress.raw['minutosDia'], isNull);

        final services = fakeServices(progress: progress, clock: clock);
        await _pumpMeWithChrome(tester, services: services);

        final chart = tester.widget<MeStudyBarChart>(
          find.byKey(const Key('me-week-chart')),
        );
        expect(chart.items, hasLength(7));
        expect(chart.items.map((item) => item.value).toList(), [
          0,
          0,
          0,
          18,
          0,
          25.5,
          12,
        ]);

        expect(find.byKey(const Key('me-streak-freezes')), findsNothing);
        expect(find.textContaining('freeze'), findsNothing);
        expect(find.text('1 of 3 good'), findsNWidgets(2));
      },
    );

    testWidgets(
      'YoScreen excludes markMet-only words from skill counts and live-updates when delayed check passes',
      (tester) async {
        final f = fixture(
          nowMs: _boardMondayUtcMs,
          json: jsonEncode({
            'palabras': {
              'puerta': {
                'w': 'puerta',
                'primera': _boardMondayUtcMs,
                'oida': 0,
                'ear': {'etapa': 0},
                'mouth': {'etapa': 0},
                'met': true,
                'recheck': true,
              },
            },
          }),
        );
        await _pumpMeWithChrome(tester, services: f.services);

        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-listening')),
            matching: find.text('0 of 0 good'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-speaking')),
            matching: find.text('0 of 0 good'),
          ),
          findsOneWidget,
        );

        final earAfter = f.progress.answer('puerta', Skill.ear, ok: true);
        expect(earAfter.etapa, 2);
        await settle(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-listening')),
            matching: find.text('0 of 1 good'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('me-skill-speaking')),
            matching: find.text('0 of 1 good'),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('N8.16 Me tab motion', () {
    Future<void> pumpMeRaw(
      WidgetTester tester, {
      required Services services,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
    }) async {
      _setPhone(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: coquiTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: disableAnimations),
              child: Directionality(
                textDirection: textDirection,
                child: Scaffold(
                  backgroundColor: NocheColors.ground,
                  body: YoScreen(services: services),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final weekTargetHeights = <double>[
      for (final v in const [28, 35, 30, 41, 36, 30, 12])
        MeStudyBarChart.defaultMinBarHeight +
            (v / 41) * (64.0 - MeStudyBarChart.defaultMinBarHeight),
    ];

    double barHeightFraction(WidgetTester tester, int index) {
      final finder = find.byKey(ValueKey('me_study_bar_$index'));
      if (finder.evaluate().isEmpty) return 0.0;
      return tester.getSize(finder).height / weekTargetHeights[index];
    }

    double skillBarWidthFactor(WidgetTester tester, String key) {
      final box = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      return box.widthFactor!;
    }

    testWidgets(
      'minutes bar chart grows after rowsAfter and Listening/Speaking bars grow from zero in settle after 180 ms delay',
      (tester) async {
        final f = _weekLearnerFixture();
        await pumpMeRaw(tester, services: f.services);

        // At t = 0: chart bars and skill bars are all at zero.
        for (var i = 0; i < 7; i++) {
          expect(barHeightFraction(tester, i), 0.0);
        }
        expect(skillBarWidthFactor(tester, 'me-skill-listening'), 0.0);
        expect(skillBarWidthFactor(tester, 'me-skill-speaking'), 0.0);

        // At t = 120 ms (rowsAfter): skill bars are still zero.
        await tester.pump(NocheMotion.rowsAfter);
        expect(skillBarWidthFactor(tester, 'me-skill-listening'), 0.0);
        expect(skillBarWidthFactor(tester, 'me-skill-speaking'), 0.0);

        // At t = 180 ms (meSkillBarsDelay): chart bar 0 has started growing,
        // while Listening and Speaking are just starting (still 0).
        await tester.pump(
          ProfileMotion.meSkillBarsDelay - NocheMotion.rowsAfter,
        );
        expect(barHeightFraction(tester, 0), greaterThan(0.0));
        expect(skillBarWidthFactor(tester, 'me-skill-listening'), 0.0);
        expect(skillBarWidthFactor(tester, 'me-skill-speaking'), 0.0);

        // Midpoint of skill bar settle (t = 180 ms + settle / 2):
        // chart bars are growing staggered (bars 4..6 share index 4 start),
        // and skill bars are strictly between 0 and target on enter curve.
        await tester.pump(NocheMotion.settle ~/ 2);
        final bar0Mid = barHeightFraction(tester, 0);
        final bar4Mid = barHeightFraction(tester, 4);
        final bar5Mid = barHeightFraction(tester, 5);
        final bar6Mid = barHeightFraction(tester, 6);
        expect(bar0Mid, greaterThan(bar4Mid));
        expect(bar4Mid, greaterThan(0.0));
        expect(bar5Mid, closeTo(bar4Mid, 0.001));
        expect(bar6Mid, closeTo(bar4Mid, 0.001));

        final expectedMidCurve = NocheMotion.enter.transform(0.5);
        expect(
          skillBarWidthFactor(tester, 'me-skill-listening'),
          closeTo((41 / 96) * expectedMidCurve, 0.005),
        );
        expect(
          skillBarWidthFactor(tester, 'me-skill-speaking'),
          closeTo((17 / 96) * expectedMidCurve, 0.005),
        );

        // End: all chart bars at 1.0 and skill bars at final targets.
        await tester.pump(NocheMotion.settle);
        for (var i = 0; i < 7; i++) {
          expect(barHeightFraction(tester, i), closeTo(1.0, 0.001));
        }
        expect(
          skillBarWidthFactor(tester, 'me-skill-listening'),
          closeTo(41 / 96, 0.001),
        );
        expect(
          skillBarWidthFactor(tester, 'me-skill-speaking'),
          closeTo(17 / 96, 0.001),
        );
      },
    );

    testWidgets(
      'under reduced motion, chart bars and skill bars start at final values without growing',
      (tester) async {
        final f = _weekLearnerFixture();
        await pumpMeRaw(tester, services: f.services, disableAnimations: true);

        for (var i = 0; i < 7; i++) {
          expect(barHeightFraction(tester, i), closeTo(1.0, 0.001));
        }
        expect(
          skillBarWidthFactor(tester, 'me-skill-listening'),
          closeTo(41 / 96, 0.001),
        );
        expect(
          skillBarWidthFactor(tester, 'me-skill-speaking'),
          closeTo(17 / 96, 0.001),
        );
      },
    );

    testWidgets(
      'in Arabic RTL course, number-leading labels stay LTR via NocheLtr',
      (tester) async {
        final f = _weekLearnerFixture();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        final services = fakeServices(
          progress: f.progress,
          course: arCourse,
          clock: f.clock,
          nav: f.nav,
          haptics: f.haptics,
        );
        await pumpMeRaw(
          tester,
          services: services,
          textDirection: TextDirection.rtl,
        );
        await tester.pump(NocheMotion.settle + ProfileMotion.meSkillBarsDelay);

        expect(tester.takeException(), isNull);
        expect(
          Directionality.of(tester.element(find.byKey(const Key('me-scroll')))),
          TextDirection.rtl,
        );

        for (final ltrText in const [
          '212',
          '6 days',
          '41 of 96 good',
          '17 of 96 good',
          'A1 · place 3 of 10',
        ]) {
          expect(
            Directionality.of(tester.element(find.text(ltrText))),
            TextDirection.ltr,
            reason: '$ltrText should stay LTR via NocheLtr in RTL',
          );
        }
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('build-number'))),
          ),
          TextDirection.ltr,
          reason: 'build-number should stay LTR via NocheLtr in RTL',
        );
      },
    );
  });

  group('#1494 short study bar and Town Map alignment', () {
    FakeTownPack buildSpanishTownPack({String code = 'es-PR'}) {
      final lang = Language(
        code: code,
        englishName: Language.spanish.englishName,
        nativeName: Language.spanish.nativeName,
        recognitionLocale: Language.spanish.recognitionLocale,
        direction: Language.spanish.direction,
        script: Language.spanish.script,
        partnerName: Language.spanish.partnerName,
        callAgentId: Language.spanish.callAgentId,
        micWords: Language.spanish.micWords,
        tabNames: Language.spanish.tabNames,
        a11yWords: Language.spanish.a11yWords,
      );
      const specs = [
        (id: 'home', level: CefrLevel.a2, sign: 'Apartamento 2B — Casa'),
        (id: 'grocery_store', level: CefrLevel.a1, sign: 'El colmado'),
        (id: 'town_square', level: CefrLevel.a1, sign: 'La plaza'),
        (id: 'diner', level: CefrLevel.a1, sign: 'La fonda'),
        (id: 'clothing_shop', level: CefrLevel.a2, sign: 'La tienda de ropa'),
        (id: 'bus_stop', level: CefrLevel.a2, sign: 'La parada'),
        (id: 'garage', level: CefrLevel.b1, sign: 'El taller'),
        (id: 'bank', level: CefrLevel.b1, sign: 'El banco'),
        (id: 'clinic', level: CefrLevel.b1, sign: 'La clínica'),
        (id: 'pharmacy', level: CefrLevel.b1, sign: 'La farmacia'),
        (id: 'workplace', level: CefrLevel.b2, sign: 'La oficina'),
        (id: 'family_house', level: CefrLevel.a1, sign: 'Casa de la Familia'),
        (id: 'town_park', level: CefrLevel.a1, sign: 'El parque'),
        (id: 'town_beach', level: CefrLevel.a2, sign: 'La playa'),
        (id: retiredTownBuildingId, level: CefrLevel.b2, sign: 'El fuerte'),
      ];
      return FakeTownPack(
        language: lang,
        layout: TownLayout(
          nodes: [
            for (var i = 0; i < specs.length; i++)
              TownNode(id: 'node_${specs[i].id}', x: 40.0 + i * 20.0, y: 120.0),
          ],
          buildings: [
            for (final s in specs)
              TownBuilding(
                id: s.id,
                nodeId: 'node_${s.id}',
                lockedUntilLevel: s.level,
                entryRoomId: '${s.id}_room',
              ),
          ],
        ),
        rooms: {
          for (final s in specs)
            '${s.id}_room': TownRoomLayout(
              id: '${s.id}_room',
              buildingId: s.id,
              level: s.level,
              sizeW: 216,
              sizeH: 384,
            ),
        },
        signs: {for (final s in specs) 'sign_${s.id}': s.sign},
      );
    }

    Services servicesWithDaily({
      required List<double> dailyMinutes,
      required int goalMinutes,
      TownPack? townPack,
      TownEngine? townEngine,
      bool a1Done = false,
    }) {
      final todayLocal = DateTime.fromMillisecondsSinceEpoch(_boardMondayUtcMs);
      final minutosDia = <String, num>{};
      for (var i = 0; i < dailyMinutes.length; i++) {
        final offset = dailyMinutes.length - 1 - i;
        final day = DateTime.utc(
          todayLocal.year,
          todayLocal.month,
          todayLocal.day - offset,
        );
        minutosDia[civilIsoDay(day)] = dailyMinutes[i];
      }
      final rawJson = jsonEncode({
        'palabras': <String, dynamic>{},
        'dias': <String, int>{},
        'cuentos': <String, dynamic>{},
        'ajustes': {'min': goalMinutes, 'todo': 0, 'bienvenida': 1, 'habla': 1},
        'minutos': dailyMinutes.fold<double>(0, (a, b) => a + b),
        'minutosDia': minutosDia,
        if (a1Done) 'nivel': {'a1Done': 1, 'cefr': 'A2'},
        'v': 1,
      });
      final base = fixture(json: rawJson, nowMs: _boardMondayUtcMs);
      return fakeServices(
        progress: base.progress,
        course: base.services.course,
        clock: base.clock,
        nav: base.nav,
        haptics: base.haptics,
        townPack: townPack,
        townEngine: townEngine,
      );
    }

    void expectTopRoundedFlatBottom(WidgetTester tester, int index) {
      final barFinder = find.byKey(ValueKey<String>('me_study_bar_$index'));
      expect(barFinder, findsOneWidget);
      final container = tester.widget<Container>(barFinder);
      final decoration = container.decoration! as BoxDecoration;
      final radius = decoration.borderRadius! as BorderRadius;
      expect(radius, const BorderRadius.vertical(top: Radius.circular(8)));
      expect(radius.topLeft, const Radius.circular(8));
      expect(radius.topRight, const Radius.circular(8));
      expect(radius.bottomLeft, Radius.zero);
      expect(radius.bottomRight, Radius.zero);
    }

    testWidgets(
      'short study bars render >= 12 px height with top-only rounded corners and flat bottom',
      (tester) async {
        final cases = [
          (daily: <double>[0, 0, 0, 0, 0, 0, 12], goal: 120),
          (daily: <double>[0, 180, 0, 0, 0, 0, 12], goal: 30),
          (daily: <double>[0, 0, 0, 0, 0, 0, 2], goal: 30),
        ];

        for (final c in cases) {
          final services = servicesWithDaily(
            dailyMinutes: c.daily,
            goalMinutes: c.goal,
          );
          await _pumpMeWithChrome(tester, services: services);
          await tester.pump(
            NocheMotion.rowsAfter +
                NocheMotion.stagger * 4 +
                NocheMotion.settle,
          );

          expect(
            find.byKey(const ValueKey<String>('me_study_bar_0')),
            findsNothing,
          );
          expectTopRoundedFlatBottom(tester, 6);
          final size = tester.getSize(
            find.byKey(const ValueKey<String>('me_study_bar_6')),
          );
          expect(
            size.height,
            greaterThanOrEqualTo(MeStudyBarChart.defaultMinBarHeight),
          );
        }
      },
    );

    testWidgets(
      'short study bar preserves top-only rounded corners mid-animation and under reduced motion',
      (tester) async {
        final services = servicesWithDaily(
          dailyMinutes: const [0, 0, 0, 0, 0, 0, 12],
          goalMinutes: 120,
        );

        Future<void> pumpChart({required bool disableAnimations}) async {
          _setPhone(tester);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: disableAnimations),
                  child: Scaffold(
                    backgroundColor: NocheColors.ground,
                    body: YoScreen(services: services),
                  ),
                ),
              ),
            ),
          );
        }

        final target12on120 =
            MeStudyBarChart.defaultMinBarHeight +
            (12 / 120) * (64.0 - MeStudyBarChart.defaultMinBarHeight);

        // Mid-animation (normal motion): corners remain top-rounded, flat bottom.
        await pumpChart(disableAnimations: false);
        await tester.pump(NocheMotion.rowsAfter + NocheMotion.settle ~/ 2);
        expectTopRoundedFlatBottom(tester, 6);
        final midSize = tester.getSize(
          find.byKey(const ValueKey<String>('me_study_bar_6')),
        );
        expect(midSize.height, greaterThan(0));
        expect(midSize.height, lessThan(target12on120));

        await tester.pump(NocheMotion.settle);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('me_study_bar_6')))
              .height,
          closeTo(target12on120, 0.001),
        );

        // Reduced motion: starts immediately at target height (>= 12.0 px) with top-only radius.
        await pumpChart(disableAnimations: true);
        expectTopRoundedFlatBottom(tester, 6);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('me_study_bar_6')))
              .height,
          closeTo(target12on120, 0.001),
        );
      },
    );

    testWidgets(
      'short 12-min bar on 180-min scale sits strictly below 30-min goal line while goal/above bars reach it',
      (tester) async {
        final services = servicesWithDaily(
          dailyMinutes: const [0, 180, 0, 0, 30, 0, 12],
          goalMinutes: 30,
        );
        await _pumpMeWithChrome(tester, services: services);
        await tester.pump(
          NocheMotion.rowsAfter + NocheMotion.stagger * 4 + NocheMotion.settle,
        );

        final goalLine = find.byKey(const Key('me_study_goal_line'));
        final maxBar = find.byKey(const ValueKey<String>('me_study_bar_1'));
        final goalBar = find.byKey(const ValueKey<String>('me_study_bar_4'));
        final shortBar = find.byKey(const ValueKey<String>('me_study_bar_6'));
        expect(goalLine, findsOneWidget);
        expect(maxBar, findsOneWidget);
        expect(goalBar, findsOneWidget);
        expect(shortBar, findsOneWidget);

        expect(
          tester.getSize(shortBar).height,
          greaterThanOrEqualTo(MeStudyBarChart.defaultMinBarHeight),
        );
        expect(
          tester.getTopLeft(shortBar).dy,
          greaterThan(tester.getTopLeft(goalLine).dy),
        );
        expect(
          tester.getTopLeft(goalBar).dy,
          closeTo(tester.getBottomLeft(goalLine).dy, 0.01),
        );
        expect(
          tester.getTopLeft(maxBar).dy,
          lessThan(tester.getTopLeft(goalLine).dy),
        );
      },
    );

    testWidgets(
      'YoScreen study chart and cards render without overflow at 1.5x and 2.0x text scaling',
      (tester) async {
        final services = servicesWithDaily(
          dailyMinutes: const [0, 28, 0, 41, 0, 15, 12],
          goalMinutes: 30,
        );
        for (final scale in const [1.5, 2.0]) {
          _setPhone(tester);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    backgroundColor: NocheColors.ground,
                    body: YoScreen(services: services),
                  ),
                ),
              ),
            ),
          );
          await settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'YoScreen overflowed at ${scale}x text scale',
          );
        }
      },
    );

    testWidgets(
      'YoScreen preserves 48dp header touch target and >=64px skill bar width at 2.0x text scaling',
      (tester) async {
        Future<void> pumpScaledYo({
          required Services services,
          required Size size,
        }) async {
          _setPhone(tester, size: size);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: Scaffold(
                    backgroundColor: NocheColors.ground,
                    body: YoScreen(services: services),
                  ),
                ),
              ),
            ),
          );
          await settle(tester);
        }

        // 1. Narrow 320px viewport at 2.0x text scale: header pill wraps cleanly
        // without shrinking below NocheSize.touch (48dp).
        final narrowServices = servicesWithDaily(
          dailyMinutes: const [0, 28, 0, 41, 0, 15, 12],
          goalMinutes: 30,
        );
        await pumpScaledYo(
          services: narrowServices,
          size: const Size(320, 844),
        );
        expect(tester.takeException(), isNull);
        final narrowPillRect = tester.getRect(
          find.byKey(const Key('yo-how-it-works')),
        );
        expect(
          narrowPillRect.bottom - narrowPillRect.top,
          greaterThanOrEqualTo(NocheSize.touch),
        );
        expect(narrowPillRect.width, greaterThanOrEqualTo(NocheSize.touch));

        // 2. 360px viewport at 2.0x text scale with large word counts
        // ('123 of 456 good'): skill progress bars keep >= 64px width and > 0 height.
        final wordFix = fixture(nowMs: _boardMondayUtcMs);
        for (var i = 0; i < 456; i++) {
          wordFix.progress.put(
            WordRecord(
              w: 'palabra_$i',
              primera: _boardMondayUtcMs,
              oida: 3,
              ear: SkillRecord(etapa: i < 123 ? 4 : 2),
              mouth: SkillRecord(etapa: i < 123 ? 4 : 2),
            ),
          );
        }
        await pumpScaledYo(
          services: wordFix.services,
          size: const Size(360, 844),
        );
        expect(tester.takeException(), isNull);

        final pillRect = tester.getRect(
          find.byKey(const Key('yo-how-it-works')),
        );
        expect(
          pillRect.bottom - pillRect.top,
          greaterThanOrEqualTo(NocheSize.touch),
        );

        for (final key in const [
          Key('me-skill-listening'),
          Key('me-skill-speaking'),
        ]) {
          final rowFinder = find.byKey(key);
          expect(
            find.descendant(
              of: rowFinder,
              matching: find.text('123 of 456 good'),
            ),
            findsOneWidget,
          );
          final barFinder = find.descendant(
            of: rowFinder,
            matching: find.byType(NocheProgressBar),
          );
          expect(barFinder, findsOneWidget);
          final barRect = tester.getRect(barFinder);
          expect(barRect.right - barRect.left, greaterThanOrEqualTo(64.0));
          expect(barRect.bottom - barRect.top, greaterThan(0));
        }
      },
    );

    testWidgets(
      'YoScreen Level check, About, and build-number use NocheType tokens and render without overflow at 2.0x text scaling',
      (tester) async {
        final services = servicesWithDaily(
          dailyMinutes: const [0, 28, 0, 41, 0, 15, 12],
          goalMinutes: 30,
        );
        final expectedHelp = '$yoLevelCheckHelp $yoLevelCheckNotDone';

        for (final size in const [
          Size(320, 844),
          Size(390, 844),
          Size(412, 915),
        ]) {
          _setPhone(tester, size: size);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: Scaffold(
                    backgroundColor: NocheColors.ground,
                    body: YoScreen(services: services),
                  ),
                ),
              ),
            ),
          );
          await settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason:
                'YoScreen initial render overflowed at $size with 2.0x scale',
          );

          final levelCheckFinder = find.text(yoLevelCheck);
          await tester.ensureVisible(levelCheckFinder);
          await settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'YoScreen overflowed scrolling to Level check at $size',
          );
          final levelCheckText = tester.widget<Text>(levelCheckFinder);
          expect(levelCheckText.style?.fontSize, NocheType.rowTitle.fontSize);
          expect(levelCheckText.style?.color, NocheColors.text);

          final helpFinder = find.text(expectedHelp);
          await tester.ensureVisible(helpFinder);
          await settle(tester);
          final helpText = tester.widget<Text>(helpFinder);
          expect(helpText.style?.fontSize, NocheType.bodySmall.fontSize);
          expect(helpText.style?.color, NocheColors.label);

          final aboutFinder = find.descendant(
            of: find.byKey(const Key('about-row')),
            matching: find.text(aboutRow),
          );
          await tester.ensureVisible(aboutFinder);
          await settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'YoScreen overflowed scrolling to About row at $size',
          );
          final aboutText = tester.widget<Text>(aboutFinder);
          expect(aboutText.style?.fontSize, NocheType.rowTitle.fontSize);
          expect(aboutText.style?.color, NocheColors.text);

          final buildFinder = find.byKey(const Key('build-number'));
          await tester.ensureVisible(buildFinder);
          await settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'YoScreen overflowed scrolling to build-number at $size',
          );
          final buildText = tester.widget<Text>(buildFinder);
          expect(buildText.style?.fontSize, NocheType.tabLabel.fontSize);
          expect(buildText.style?.color, NocheColors.label);
        }
      },
    );

    testWidgets(
      'YoScreen aligns place count, place name, and dashes with active Town buildings and live-updates from TownEngine',
      (tester) async {
        final townPack = buildSpanishTownPack();
        final townEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {'family_house'},
          ),
        );
        addTearDown(townEngine.dispose);

        final services = servicesWithDaily(
          dailyMinutes: const [28, 35, 30, 41, 36, 30, 12],
          goalMinutes: 120,
          townPack: townPack,
          townEngine: townEngine,
        );
        await _pumpMeWithChrome(tester, services: services);

        expect(find.text('A1 · place 1 of 14'), findsOneWidget);
        expect(find.text('Casa de la Familia'), findsOneWidget);
        expect(find.text('A1 · place 1 of 10'), findsNothing);
        expect(find.text('La casa'), findsNothing);

        var dashes = tester.widget<NocheDashes>(
          find.byKey(const Key('me-place-dashes')),
        );
        expect(dashes.states, hasLength(14));
        expect(dashes.states.first, NocheDashState.current);
        expect(
          dashes.states.skip(1).every((s) => s == NocheDashState.notYet),
          isTrue,
        );

        // Emit snapshot moving to grocery_store with family_house + grocery_store unlocked.
        townEngine.emitSnapshot(
          TownSnapshot(
            currentBuildingId: 'grocery_store',
            currentRoomId: 'grocery_store_room',
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
        );
        await settle(tester);

        expect(find.text('A1 · place 2 of 14'), findsOneWidget);
        expect(find.text('El colmado'), findsOneWidget);
        dashes = tester.widget<NocheDashes>(
          find.byKey(const Key('me-place-dashes')),
        );
        expect(dashes.states, hasLength(14));
        expect(dashes.states[0], NocheDashState.done);
        expect(dashes.states[1], NocheDashState.current);
        expect(
          dashes.states.skip(2).every((s) => s == NocheDashState.notYet),
          isTrue,
        );
      },
    );

    testWidgets(
      'YoScreen shows A2 learner at home as place 1 of 14 and renders 14 dashes cleanly on both phone sizes and RTL',
      (tester) async {
        final townPack = buildSpanishTownPack();
        final townEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a2,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {'family_house', 'home'},
          ),
        );
        addTearDown(townEngine.dispose);

        final services = servicesWithDaily(
          dailyMinutes: const [0, 0, 0, 0, 0, 0, 12],
          goalMinutes: 120,
          townPack: townPack,
          townEngine: townEngine,
          a1Done: true,
        );

        for (final size in const [Size(390, 844), Size(412, 915)]) {
          await _pumpMeWithChrome(tester, services: services, size: size);
          expect(tester.takeException(), isNull);
          expect(find.text('A2 · place 1 of 14'), findsOneWidget);
          expect(find.text('Apartamento 2B — Casa'), findsOneWidget);
          expectTopRoundedFlatBottom(tester, 6);
        }

        // RTL with 14 Town dashes and a 12-min short bar.
        await _pumpMeWithChrome(
          tester,
          services: services,
          textDirection: TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('A2 · place 1 of 14'), findsOneWidget);
        expectTopRoundedFlatBottom(tester, 6);
      },
    );

    test('ServicesLanguagesSource aligns placeTotal and placeNumber with 14-building TownPack', () {
      final townPack = buildSpanishTownPack();
      final townEngine = FakeTownEngine(
        initialState: TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_room',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 20,
          appearance: FakeTownPack.defaultPlayerAppearance,
          unlockedBuildingIds: const {'family_house'},
        ),
      );
      addTearDown(townEngine.dispose);

      final services = servicesWithDaily(
        dailyMinutes: const [0, 0, 0, 0, 0, 0, 12],
        goalMinutes: 120,
        townPack: townPack,
        townEngine: townEngine,
      );
      final source = ServicesLanguagesSource(services);
      final entries = source.entries;
      expect(entries, hasLength(1));
      expect(entries.first.placeTotal, 14);
      expect(entries.first.placeNumber, 1);
      expect(entries.first.currentPlaceName, 'Casa de la Familia');
      expect(
        entries.first.summaryLine,
        'A1 · place 1 of 14 · Casa de la Familia',
      );
    });

    testWidgets(
      'multiple unlocked Town buildings report open/locked semantics instead of done',
      (tester) async {
        final townPack = buildSpanishTownPack();
        final townEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {
              'family_house',
              'grocery_store',
              'town_square',
            },
          ),
        );
        addTearDown(townEngine.dispose);

        final services = servicesWithDaily(
          dailyMinutes: const [0, 0, 0, 0, 0, 0, 12],
          goalMinutes: 30,
          townPack: townPack,
          townEngine: townEngine,
        );
        final data = buildMeViewData(services: services);
        expect(
          data.placeDashesSemanticLabel,
          'Places: 3 of 14 open, on place 1, 11 locked',
        );
        expect(data.placeDashesSemanticLabel, isNot(contains('done')));

        await _pumpMeWithChrome(tester, services: services);
        final dashes = tester.widget<NocheDashes>(
          find.byKey(const Key('me-place-dashes')),
        );
        expect(
          dashes.semanticLabel,
          'Places: 3 of 14 open, on place 1, 11 locked',
        );
      },
    );

    test(
      'cross-language townPack (French) falls back to Spanish course.places',
      () {
        final frenchPack = buildSpanishTownPack(code: 'fr-FR');
        final townEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'grocery_store',
            currentRoomId: 'grocery_store_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
        );
        addTearDown(townEngine.dispose);

        final services = servicesWithDaily(
          dailyMinutes: const [0, 0, 0, 0, 0, 0, 12],
          goalMinutes: 30,
          townPack: frenchPack,
          townEngine: townEngine,
        );
        final data = buildMeViewData(services: services);
        expect(data.placeTotal, 10);
        expect(data.currentPlace?.n, 1);
        expect(data.currentPlace?.name, 'La casa');
      },
    );
  });

  if (Platform.environment['COQUI_CAPTURE_SHOTS'] == '1') {
    testWidgets('capture N4.7 Part 1.6 screenshots', (tester) async {
      for (final entry in nocheFontFiles.entries) {
        for (final prefix in ['', 'packages/coqui_ui/']) {
          final loader = FontLoader('$prefix${entry.key}');
          for (final path in entry.value.values) {
            loader.addFont(
              Future.value(
                ByteData.sublistView(
                  File('../../core/coqui_ui/$path').readAsBytesSync(),
                ),
              ),
            );
          }
          await loader.load();
        }
      }

      final dir = Directory('test/screenshots')..createSync(recursive: true);

      for (final screen in [
        (tag: '390x844', size: const Size(390, 844), dpr: 3.0),
        (tag: '412x915', size: const Size(412, 915), dpr: 2.625),
      ]) {
        for (final variant in const ['new_learner', 'week_minutes']) {
          final f = variant == 'new_learner'
              ? fixture(seed: 'vacio', nowMs: _boardMondayUtcMs)
              : _weekLearnerFixture();
          final boundaryKey = GlobalKey();
          await _pumpMeWithChrome(
            tester,
            services: f.services,
            size: screen.size,
            dpr: screen.dpr,
            boundaryKey: boundaryKey,
          );

          final bytes = await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: screen.dpr);
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            return byteData!.buffer.asUint8List();
          });
          File('${dir.path}/me_${variant}_${screen.tag}.png')
              .writeAsBytesSync(bytes!);

          if (variant == 'week_minutes' && screen.tag == '390x844') {
            await tester.drag(
              find.byKey(const Key('me-scroll')),
              const Offset(0, -500),
            );
            await settle(tester);
            final scrolledBytes = await tester.runAsync(() async {
              final boundary =
                  boundaryKey.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: screen.dpr);
              final byteData = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              image.dispose();
              return byteData!.buffer.asUint8List();
            });
            File('${dir.path}/me_scrolled_${screen.tag}.png')
                .writeAsBytesSync(scrolledBytes!);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    });
  }
}
