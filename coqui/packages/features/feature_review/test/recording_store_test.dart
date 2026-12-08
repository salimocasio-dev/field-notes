import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/support/virtual_time.dart';
import 'support/recording_store.dart';

void main() {
  test('RecordingStore.presume works without optional cefr parameter', () {
    final vt = VirtualTime()..now = 1200;
    final store = RecordingStore(vt, clock: FakeClock(5000));

    store.presume(['w1'], ['s1'], const []);

    expect(store.word('w1')?.ear.etapa, 3);
    expect(store.word('w1')?.ear.presunta, 1);
    expect(store.played('s1'), isTrue);
    expect(store.calls, [
      {
        't': 1200,
        'op': 'presume',
        'args': [
          ['w1'],
          ['s1'],
          const <Object?>[],
        ],
      },
    ]);
  });

  test('RecordingStore.presume accepts optional cefr parameter', () {
    final vt = VirtualTime()..now = 2400;
    final store = RecordingStore(vt, clock: FakeClock(6000));

    store.presume(['w1'], ['s1'], const [], cefr: 'A2');

    expect(store.word('w1')?.ear.etapa, 3);
    expect(store.word('w1')?.ear.presunta, 1);
    expect(store.played('s1'), isTrue);
    expect(store.calls, [
      {
        't': 2400,
        'op': 'presume',
        'args': [
          ['w1'],
          ['s1'],
          const <Object?>[],
        ],
      },
    ]);
  });

  test('RecordingStore.addLearningMinutes records minutes without marking a streak day', () {
    final vt = VirtualTime()..now = 1795312800001;
    final clock = FakeClock(1795312800001);
    final store = RecordingStore(vt, clock: clock);

    store.addLearningMinutes(2.5);

    expect(store.minutes, 2.5);
    expect(
      store.minutesOn(DateTime.fromMillisecondsSinceEpoch(clock.nowMs())),
      2.5,
    );
    expect(store.addedMinutes, [2.5]);
    expect(store.legacyAddMinutes, isEmpty);
    expect(store.streak, 0);
  });

  test('RecordingStore.addMinutes records legacy call and marks today as a streak day', () {
    final vt = VirtualTime()..now = 1795312800001;
    final clock = FakeClock(1795312800001);
    final store = RecordingStore(vt, clock: clock);

    store.addMinutes(3.25);

    expect(store.minutes, 3.25);
    expect(store.addedMinutes, [3.25]);
    expect(store.legacyAddMinutes, [3.25]);
    expect(store.streak, 1);
  });
}
