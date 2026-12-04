import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/story_end.dart';
import 'package:feature_story/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_harness.dart';

class _SpyLocalDayProgressStore extends FakeProgressStore {
  _SpyLocalDayProgressStore({
    super.clock,
    this.utcOffset,
    Map<String, double> seededMinutesByDay = const {},
  }) : _minutesByDay = Map<String, double>.from(seededMinutesByDay);

  final Duration? utcOffset;
  final Map<String, double> _minutesByDay;
  final List<DateTime> queriedDays = <DateTime>[];

  static String _dayKey(DateTime day) {
    final y = day.year.toString().padLeft(4, '0');
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  void addMinutes(double m) {
    if (utcOffset case final offset?) {
      final localDay = localDayAt(clock.nowMs(), utcOffset: offset);
      final key = _dayKey(localDay);
      _minutesByDay[key] = (_minutesByDay[key] ?? 0) + m;
      return;
    }
    super.addMinutes(m);
  }

  @override
  double minutesOn(DateTime day) {
    queriedDays.add(day);
    if (utcOffset != null) {
      return _minutesByDay[_dayKey(day)] ?? 0;
    }
    return super.minutesOn(day);
  }
}

void main() {
  test('localDayAt and buildStoryEndSummary read local civil date west of UTC (Puerto Rico 8:30 pm)', () async {
    const puertoRicoOffset = Duration(hours: -4);
    final instant = DateTime.utc(2026, 3, 3, 0, 30);
    final clock = FakeClock(instant.millisecondsSinceEpoch);
    final course = FakeCourseCatalog();
    await course.load();
    final story = await course.story('la-lluvia');
    final progress = _SpyLocalDayProgressStore(
      clock: clock,
      utcOffset: puertoRicoOffset,
      seededMinutesByDay: const {'2026-03-02': 14.0, '2026-03-03': 99.0},
    );

    final resolvedDay = localDayAt(clock.nowMs(), utcOffset: puertoRicoOffset);
    expect(resolvedDay, DateTime.utc(2026, 3, 2));
    expect(resolvedDay.isUtc, isTrue);

    final summary = buildStoryEndSummary(
      storyId: 'la-lluvia',
      story: story,
      foot: const StoryFoot(next: true, again: true, home: false, map: true),
      listen: false,
      course: course,
      progress: progress,
      clock: clock,
      knownBefore: const {},
      beforeMinutes: 0,
      utcOffset: puertoRicoOffset,
    );

    expect(progress.queriedDays, [DateTime.utc(2026, 3, 2)]);
    expect(progress.queriedDays.single.isUtc, isTrue);
    expect(summary.afterMinutes, 14.0);
  });

  test(
    'buildStoryEndSummary reads local civil date east of UTC (UTC+9 1:30 am)',
    () async {
      const tokyoOffset = Duration(hours: 9);
      final instant = DateTime.utc(2026, 3, 2, 16, 30);
      final clock = FakeClock(instant.millisecondsSinceEpoch);
      final course = FakeCourseCatalog();
      await course.load();
      final story = await course.story('la-lluvia');
      final progress = _SpyLocalDayProgressStore(
        clock: clock,
        utcOffset: tokyoOffset,
        seededMinutesByDay: const {'2026-03-02': 99.0, '2026-03-03': 8.5},
      );

      final summary = buildStoryEndSummary(
        storyId: 'la-lluvia',
        story: story,
        foot: const StoryFoot(next: true, again: true, home: false, map: true),
        listen: false,
        course: course,
        progress: progress,
        clock: clock,
        knownBefore: const {},
        beforeMinutes: 0,
        utcOffset: tokyoOffset,
      );

      expect(progress.queriedDays, [DateTime.utc(2026, 3, 3)]);
      expect(progress.queriedDays.single.isUtc, isTrue);
      expect(summary.afterMinutes, 8.5);
    },
  );

  test('default utcOffset null follows device local calendar for localDayAt and buildStoryEndSummary', () async {
    final course = FakeCourseCatalog();
    await course.load();
    final story = await course.story('la-lluvia');

    for (final instant in [
      DateTime.utc(2026, 3, 3, 0, 30),
      DateTime.utc(2026, 3, 2, 23, 30),
    ]) {
      final nowMs = instant.millisecondsSinceEpoch;
      final expectedLocal = DateTime.fromMillisecondsSinceEpoch(nowMs);
      final expectedDay = DateTime.utc(
        expectedLocal.year,
        expectedLocal.month,
        expectedLocal.day,
      );

      final day = localDayAt(nowMs);
      expect(day, expectedDay);
      expect(day.isUtc, isTrue);

      final clock = FakeClock(nowMs);
      final progress = _SpyLocalDayProgressStore(clock: clock);
      progress.addMinutes(7.5);

      final summary = buildStoryEndSummary(
        storyId: 'la-lluvia',
        story: story,
        foot: const StoryFoot(next: true, again: true, home: false, map: true),
        listen: false,
        course: course,
        progress: progress,
        clock: clock,
        knownBefore: const {},
        beforeMinutes: 0,
      );

      expect(progress.queriedDays, [expectedDay]);
      expect(progress.queriedDays.single.isUtc, isTrue);
      expect(summary.afterMinutes, 7.5);
    }
  });

  testWidgets(
    'StoryScreen reads before and after minutes on local civil date across UTC boundary (Puerto Rico 8:30 pm)',
    (tester) async {
      const puertoRicoOffset = Duration(hours: -4);
      final clock = FakeClock(
        DateTime.utc(2026, 3, 3, 0, 30).millisecondsSinceEpoch,
      );
      final progress = _SpyLocalDayProgressStore(
        clock: clock,
        utcOffset: puertoRicoOffset,
        seededMinutesByDay: const {'2026-03-02': 12.0, '2026-03-03': 25.0},
      );

      final s = await openScreen(
        tester,
        clock: clock,
        progress: progress,
        utcOffset: puertoRicoOffset,
        habla: 0,
      );
      await tester.tap(find.byKey(const Key('story-start-disc')));
      await s.answerUntil(
        () => s.runner.view.screen == StoryScreenState.end,
        what: 'the end screen',
      );
      await tester.pump();

      expect(progress.queriedDays.length, greaterThanOrEqualTo(2));
      for (final day in progress.queriedDays) {
        expect(day, DateTime.utc(2026, 3, 2));
        expect(day.isUtc, isTrue);
      }

      final panel = tester.widget<StoryEndPanel>(find.byType(StoryEndPanel));
      final summary = panel.summary;
      expect(summary.beforeMinutes, 12.0);
      expect(summary.afterMinutes, greaterThan(12.0));
      expect(
        summary.afterMinutes,
        progress.minutesOn(DateTime.utc(2026, 3, 2)),
      );
      expect(summary.afterMinutes, lessThan(25.0));

      expect(
        find.text(StoryWording.minutesOfGoal(summary.afterMinutes.round(), 30)),
        findsOneWidget,
      );
      expect(find.text(StoryWording.minutesOfGoal(25, 30)), findsNothing);
    },
  );

  testWidgets(
    'StoryScreen default utcOffset null queries device local date and reflects FakeProgressStore minutes',
    (tester) async {
      final clock = FakeClock(
        DateTime.utc(2026, 3, 3, 0, 30).millisecondsSinceEpoch,
      );
      final expectedLocal = DateTime.fromMillisecondsSinceEpoch(clock.nowMs());
      final expectedDay = DateTime.utc(
        expectedLocal.year,
        expectedLocal.month,
        expectedLocal.day,
      );
      final progress = _SpyLocalDayProgressStore(clock: clock);
      progress.addMinutes(10.0);

      final s = await openScreen(
        tester,
        clock: clock,
        progress: progress,
        habla: 0,
      );
      await tester.tap(find.byKey(const Key('story-start-disc')));
      await s.answerUntil(
        () => s.runner.view.screen == StoryScreenState.end,
        what: 'the end screen',
      );
      await tester.pump();

      expect(progress.queriedDays, isNotEmpty);
      for (final day in progress.queriedDays) {
        expect(day, expectedDay);
        expect(day.isUtc, isTrue);
      }

      final panel = tester.widget<StoryEndPanel>(find.byType(StoryEndPanel));
      expect(panel.summary.beforeMinutes, 10.0);
      expect(panel.summary.afterMinutes, greaterThan(10.0));
    },
  );
}
