import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  for (final shared in [false, true]) {
    group(shared ? 'shared progress' : 'legacy progress', () {
      const offset = Duration(hours: -4);
      final firstDay = DateTime.utc(2026, 3, 2);
      final secondDay = DateTime.utc(2026, 3, 3);
      final storageKey = shared
          ? PalabrasStore.sharedStorageKey
          : PalabrasStore.storageKey;
      late MemoryKeyValueStore kv;
      late SettableClock clock;

      ProgressStore open(MemoryKeyValueStore storage) {
        final store = PalabrasStore(
          storage,
          clock,
          language: shared ? Language.spanish : null,
          utcOffset: offset,
        );
        addTearDown(store.dispose);
        return store;
      }

      Map<String, dynamic> saved() =>
          jsonDecode(kv.data[storageKey]!) as Map<String, dynamic>;

      setUp(() {
        kv = MemoryKeyValueStore();
        clock = SettableClock(
          DateTime.utc(2026, 3, 2, 23, 55).millisecondsSinceEpoch,
        );
      });

      test('minutes and streak days follow the study date independently', () {
        final progress = open(kv);
        expect(progress, isA<StreakDayProgressStore>());
        progress.addLearningMinutes(0);
        expect(progress.streak, 0);
        progress.addLearningMinutes(1.25);
        expect(progress.minutes, 1.25);
        expect(progress.minutesOn(firstDay), 1.25);
        expect(progress.minutesOn(secondDay), 0);
        expect(saved()['dias'], isEmpty);

        clock.now = DateTime.utc(2026, 3, 3, 0, 5).millisecondsSinceEpoch;
        progress.addLearningMinutes(0.5);
        expect(progress.minutesOn(firstDay), 1.75);
        expect(progress.minutesOn(secondDay), 0);
        expect(progress.streak, 0);
        progress.recordStreakDay();
        expect(saved()['dias'], {'2026-03-02': 1});
        expect(progress.streak, 1);
        expect(progress.minutes, 1.75);

        clock.now = DateTime.utc(2026, 3, 3, 4, 5).millisecondsSinceEpoch;
        expect(progress.streak, 1); // Yesterday's streak still displays.
        progress.recordStreakDay();
        expect(progress.streak, 2);
        expect(progress.minutesOn(secondDay), 0);
        expect(progress.minutes, 1.75);
        expect(saved()['dias'], {'2026-03-02': 1, '2026-03-03': 1});
        if (shared) {
          expect(saved()['minutosDia'], {'2026-03-02': 1.75});
        } else {
          expect(saved(), isNot(contains('minutosDia')));
        }

        final restarted = open(MemoryKeyValueStore()..data.addAll(kv.data));
        expect(restarted.streak, 2);
        expect(restarted.minutes, 1.75);
        expect(restarted.minutesOn(firstDay), shared ? 1.75 : 0);
      });

      test('new days save once and old day counters are preserved', () async {
        const seed = '{"dias":{"2026-03-02":4,"2026-03-03":0},"minutos":"2.5"}';
        kv.data[storageKey] = seed;
        final progress = open(kv);
        var events = 0;
        final subscription = progress.changes.listen((_) => events++);
        addTearDown(subscription.cancel);

        progress.recordStreakDay();
        await pumpEventQueue();
        expect(events, 0);
        expect(kv.writes, 0);
        expect(kv.data[storageKey], seed);

        clock.now = DateTime.utc(2026, 3, 3, 4, 5).millisecondsSinceEpoch;
        progress.recordStreakDay();
        progress.recordStreakDay();
        await pumpEventQueue();
        expect(events, 1);
        expect(kv.writes, 1);
        expect(saved()['dias'], {'2026-03-02': 4, '2026-03-03': 1});
        expect(saved()['minutos'], '2.5');
        expect(progress.streak, 2);

        clock.now = DateTime.utc(2026, 3, 4, 4, 5).millisecondsSinceEpoch;
        progress.addMinutes(0.75);
        expect(progress.streak, 3);
        expect(progress.minutes, 3.25);
        expect(progress.minutesOn(DateTime.utc(2026, 3, 4)), 0.75);
      });
    });
  }
}
