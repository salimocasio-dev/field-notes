import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  test(
    'a fixed UTC−4 calendar rolls scheduler days over at local midnight',
    () {
      final beforeUtcMidnight = DateTime.utc(2026, 3, 2, 23, 55);
      final afterUtcMidnight = DateTime.utc(2026, 3, 3, 0, 5);
      final afterLocalMidnight = DateTime.utc(2026, 3, 3, 4, 5);
      final clock = SettableClock(beforeUtcMidnight.millisecondsSinceEpoch);
      final store = PalabrasStore(
        MemoryKeyValueStore(),
        clock,
        utcOffset: const Duration(hours: -4),
      );
      addTearDown(store.dispose);

      final due = DateTime.utc(2026, 3, 3, 8).millisecondsSinceEpoch;
      expect(store.heard('casa').ear.due, due);
      final first = store.answer('agua', Skill.ear, ok: true);
      final word = store.raw['palabras']['agua'] as Map;
      final ear = word['ear'] as Map;
      final successes = ear['aciertos'] as List;
      successes.add(afterUtcMidnight.millisecondsSinceEpoch);
      expect(store.openForSpeaking('agua'), isFalse);

      clock.now = afterUtcMidnight.millisecondsSinceEpoch;
      expect(store.answer('agua', Skill.ear, ok: true).n, first.n);

      clock.now = afterLocalMidnight.millisecondsSinceEpoch;
      expect(store.answer('agua', Skill.ear, ok: true).n, first.n + 1);
      expect(store.openForSpeaking('agua'), isTrue);
    },
  );

  test('shared activity uses the calendar supplied by each store', () {
    final clock = SettableClock(
      DateTime.utc(2026, 3, 3, 2).millisecondsSinceEpoch,
    );
    final kv = MemoryKeyValueStore();
    final stores = ProgressStores(
      kv,
      clock,
      utcOffset: const Duration(hours: -4),
    );
    addTearDown(stores.dispose);
    final fixed = stores.forLanguage(Language.spanish);
    final utc = PalabrasStore(
      kv,
      clock,
      language: Language.spanish,
      utcOffset: Duration.zero,
    );
    addTearDown(utc.dispose);

    fixed.addMinutes(2);
    utc.addMinutes(3);
    final march2 = DateTime.utc(2026, 3, 2);
    final march3 = DateTime.utc(2026, 3, 3);
    expect(fixed.minutesOn(march2), 2);
    expect(utc.minutesOn(march3), 3);
    expect(stores.minutesOn(march2), 2);
    expect(stores.minutesOn(march3), 3);
    expect(fixed.minutes, 5);

    final shared = jsonDecode(kv.data[PalabrasStore.sharedStorageKey]!) as Map;
    expect(shared['minutosDia'], {'2026-03-02': 2, '2026-03-03': 3});
    expect(shared['dias'], {'2026-03-02': 1, '2026-03-03': 1});
    expect(stores.streak, 1);
    expect(utc.streak, 2);
  });

  for (final shared in [false, true]) {
    group(shared ? 'shared progress' : 'standalone progress', () {
      late MemoryKeyValueStore kv;
      late SettableClock clock;
      late PalabrasStore store;
      ProgressStores? collection;

      void at(DateTime day) => clock.now = day.millisecondsSinceEpoch;

      Map state() => shared
          ? jsonDecode(kv.data[PalabrasStore.sharedStorageKey]!) as Map
          : store.raw;

      setUp(() {
        kv = MemoryKeyValueStore();
        clock = SettableClock();
        collection = shared ? ProgressStores(kv, clock) : null;
        store =
            collection?.forLanguage(Language.spanish) ??
            PalabrasStore(kv, clock);
      });

      tearDown(() => shared ? collection!.dispose() : store.dispose());

      test(
        'profile UTC-midnight labels read minutes from adjacent local days',
        () {
          final yesterday = DateTime(2026, 3, 7, 23, 55);
          final today = DateTime(2026, 3, 8, 0, 5);
          at(yesterday);
          store.addMinutes(2);
          at(today);
          store.addMinutes(3);

          // The profile wraps each chart date's fields in DateTime.utc.
          final labels = [DateTime.utc(2026, 3, 7), DateTime.utc(2026, 3, 8)];
          final ProgressStore profileProgress = store;
          expect(labels.map(profileProgress.minutesOn), [2, 3]);
          expect([yesterday, today].map(profileProgress.minutesOn), [2, 3]);
          final ProgressStoreCollection? sharedProgress = collection;
          if (sharedProgress != null) {
            expect(labels.map(sharedProgress.minutesOn), [2, 3]);
            expect([yesterday, today].map(sharedProgress.minutesOn), [2, 3]);
          }
        },
      );

      test('stories, placement and minutes share local date keys and keep the morning streak', () {
        final lateOnFirst = DateTime(2026, 3, 7, 23, 55);
        final earlyOnSecond = DateTime(2026, 3, 8, 0, 5);
        final earlyOnThird = DateTime(2026, 3, 9, 0, 5);

        at(lateOnFirst);
        store.storyFinished(StoryResult(id: 'opening'));
        store.addMinutes(2);
        expect(state()['dias'], {'2026-03-07': 1});

        at(earlyOnSecond);
        final beforeRead = Map<String, String>.of(kv.data);
        final writes = kv.writes;
        expect(store.streak, 1);
        expect(store.minutesOn(earlyOnSecond), 0);
        expect(kv.writes, writes);
        expect(kv.data, beforeRead);
        expect(state()['dias'], {'2026-03-07': 1});

        store.presume([], ['next'], []);
        expect(store.streak, 2);
        store.storyFinished(StoryResult(id: 'next'));
        store.addMinutes(3);
        expect(state()['dias'], {'2026-03-07': 1, '2026-03-08': 2});
        expect(store.minutesOn(DateTime(2026, 3, 7)), 2);
        expect(store.minutesOn(DateTime(2026, 3, 8)), 3);

        at(earlyOnThird);
        expect(store.streak, 2);
        expect(collection?.streak, shared ? 2 : null);
        expect(store.minutesOn(earlyOnThird), 0);

        at(DateTime(2026, 3, 10, 0, 5));
        expect(store.streak, 0);
        store.addMinutes(1);
        expect(store.streak, 1);
      });

      test('the 35-day window prunes by local date across DST', () {
        final oldest = DateTime(2026, 2, 2, 23, 55);
        final retained = DateTime(2026, 2, 3, 23, 55);
        at(oldest);
        store.addMinutes(2);
        at(retained);
        store.addMinutes(3);

        at(DateTime(2026, 3, 8, 0, 5));
        store.addMinutes(4);
        expect(store.minutesOn(oldest), 2);
        at(DateTime(2026, 3, 9, 0, 5));
        store.addMinutes(5);
        expect(store.minutesOn(oldest), 0);
        expect(store.minutesOn(retained), 3);
        expect(store.minutes, 14);
      });
    });
  }

  test('next local review is at 04:00 over spring-forward and fall-back', () {
    final clock = SettableClock();
    final store = PalabrasStore(MemoryKeyValueStore(), clock);
    addTearDown(store.dispose);

    for (final today in [
      DateTime(2026, 3, 7, 23, 55),
      DateTime(2026, 10, 31, 23, 55),
    ]) {
      clock.now = today.millisecondsSinceEpoch;
      final morning = DateTime(today.year, today.month, today.day + 1, 4);
      expect(
        store.heard('word-${today.month}').ear.due,
        morning.millisecondsSinceEpoch,
      );
      store.addMinutes(1);

      clock.now = morning.millisecondsSinceEpoch;
      expect(store.streak, 1);
      store.addMinutes(2);
      expect(store.streak, 2);
    }
  });

  test('historical activity and minute keys keep their stored date labels', () {
    const offset = Duration(hours: -4);
    final clock = SettableClock(
      DateTime.utc(2026, 3, 3, 2).millisecondsSinceEpoch,
    );
    final kv = MemoryKeyValueStore()
      ..data[PalabrasStore.sharedStorageKey] =
          '{"dias":{"2026-03-03":1},"minutos":4,"minutosDia":{"2026-03-03":4}}';
    final stores = ProgressStores(kv, clock, utcOffset: offset);
    addTearDown(stores.dispose);
    final march2 = DateTime.utc(2026, 3, 2);
    final march3 = DateTime.utc(2026, 3, 3);
    final afterLocalMidnight = DateTime.utc(2026, 3, 3, 4);
    expect(stores.streak, 0);
    expect(stores.minutesOn(march2), 0);
    expect(stores.minutesOn(march3), 4);
    expect(kv.writes, 0);

    stores.forLanguage(Language.spanish).addMinutes(1);
    expect(stores.minutesOn(march2), 1);
    expect(stores.minutesOn(march3), 4);
    clock.now = afterLocalMidnight.millisecondsSinceEpoch;
    expect(stores.streak, 2);
  });
}
