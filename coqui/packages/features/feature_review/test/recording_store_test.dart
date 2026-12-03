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
}
