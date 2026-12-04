import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all activity writers use local dates across midnight', () {
    final beforeMidnight = DateTime(2026, 5, 1, 23, 59);
    final afterMidnight = DateTime(2026, 5, 2, 0, 1);
    final sameEvening = DateTime(2026, 5, 2, 23, 59);
    final nextEvening = DateTime(2026, 5, 3, 23, 59);
    final clock = FakeClock(beforeMidnight.millisecondsSinceEpoch);
    final store = FakeProgressStore(
      clock: clock,
      json: '{"dias":{"2026-05-01":false,"2026-05-02":0,"2026-05-03":""}}',
    );

    final story = StoryResult(id: 's1');
    store.storyFinished(story);
    expect(store.raw['dias'], {
      '2026-05-01': 1,
      '2026-05-02': 0,
      '2026-05-03': '',
    });
    expect(store.story('s1')?.primera, clock.now);
    expect(store.story('s1')?.ultima, clock.now);
    store.storyFinished(story);
    store.addMinutes(2.5);

    clock.now = sameEvening.millisecondsSinceEpoch;
    store.presume([], [], []);
    expect(store.levelResult?['t'], clock.now);
    expect(store.raw['dias'], {
      '2026-05-01': 2,
      '2026-05-02': 1,
      '2026-05-03': '',
    });
    store.addMinutes(4);

    clock.now = nextEvening.millisecondsSinceEpoch;
    store.addMinutes(6);
    expect(store.raw['dias'], {
      '2026-05-01': 2,
      '2026-05-02': 1,
      '2026-05-03': 1,
    });
    expect(store.minutes, 12.5);

    // Both local instants and explicitly UTC date labels keep their fields.
    expect(store.minutesOn(beforeMidnight), 2.5);
    expect(store.minutesOn(afterMidnight), 4);
    expect(store.minutesOn(nextEvening), 6);
    expect(store.minutesOn(DateTime.utc(2026, 5, 1)), 2.5);
    expect(store.minutesOn(DateTime.utc(2026, 5, 2)), 4);
    expect(store.minutesOn(DateTime.utc(2026, 5, 3)), 6);
    expect(store.minutesOn(DateTime.utc(2026, 5, 4)), 0);
  });

  test('morning streak carries across DST and stops at the first gap', () {
    // In New York, subtracting 24 hours from March 9 at 00:30 would
    // land on March 7 and skip the spring-forward date, March 8.
    final clock = FakeClock(DateTime(2026, 3, 9, 0, 30).millisecondsSinceEpoch);
    final store = FakeProgressStore(
      clock: clock,
      json:
          '{"dias":{"2026-03-05":1,"2026-03-06":"",'
          '"2026-03-07":2,"2026-03-08":true,"2026-03-09":false}}',
    );

    expect(store.streak, 2);
    store.addMinutes(1);
    expect(store.streak, 3);

    clock.now = DateTime(2026, 3, 10, 0, 30).millisecondsSinceEpoch;
    expect(store.streak, 3);

    clock.now = DateTime(2026, 3, 11, 0, 30).millisecondsSinceEpoch;
    expect(store.streak, 0);
    store.addMinutes(1);
    expect(store.streak, 1);
  });

  test(
    'storyFinished handles non-numeric truthy dias values without throwing',
    () {
      final day1 = DateTime(2026, 6, 1, 12, 0);
      final day2 = DateTime(2026, 6, 2, 12, 0);
      final clock = FakeClock(day1.millisecondsSinceEpoch);
      final store = FakeProgressStore(
        clock: clock,
        json: '{"dias":{"2026-06-01":true,"2026-06-02":"yes"}}',
      );

      store.storyFinished(StoryResult(id: 's1'));
      expect(store.raw['dias']?['2026-06-01'], 2);

      clock.now = day2.millisecondsSinceEpoch;
      store.storyFinished(StoryResult(id: 's2'));
      expect(store.raw['dias']?['2026-06-02'], 2);
    },
  );
}
