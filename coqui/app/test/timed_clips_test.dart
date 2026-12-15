// The harness's TimedClips: a line takes as long as its marks say, and stop() cuts it at once, leaving no timer behind
// (a test that closes a screen mid-line must not fail on "A Timer is still pending").
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

ClipInfo _clip(String id, int lengthMs) => ClipInfo(
  id: id,
  who: 'narrador',
  text: id,
  startMs: 0,
  endMs: lengthMs,
  url: 'audio/$id.mp3',
);

TimedClips _clips() => TimedClips(
  (id) => switch (id) {
    'sound_test' => _clip(id, 2322),
    'short' => _clip(id, 100),
    _ => null,
  },
);

void main() {
  testWidgets('a line ends after its length', (tester) async {
    final clips = _clips();
    var done = false;
    clips.play('short').then((_) => done = true);
    await tester.pump(const Duration(milliseconds: 50));
    expect(done, isFalse);
    expect(clips.isPlaying, isTrue);
    await tester.pump(const Duration(milliseconds: 60));
    expect(done, isTrue);
    expect(clips.isPlaying, isFalse);
    expect(clips.played, ['short']);
  });

  testWidgets('stop() ends the line at once and cancels its timer', (
    tester,
  ) async {
    final clips = _clips();
    var done = false;
    clips.play('sound_test').then((_) => done = true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(done, isFalse);
    expect(clips.isPlaying, isTrue);

    await clips.stop();
    await tester.pump();
    expect(done, isTrue);
    expect(clips.isPlaying, isFalse);
    expect(clips.stops, 1);
    // the test ends here, long before the 2.322 s line would have: a timer left running fails it
  });

  testWidgets('a new line cuts the one playing', (tester) async {
    final clips = _clips();
    var firstDone = false;
    var secondDone = false;
    clips.play('sound_test').then((_) => firstDone = true);
    await tester.pump(const Duration(milliseconds: 10));
    clips.play('short').then((_) => secondDone = true);
    await tester.pump();
    expect(firstDone, isTrue);
    expect(secondDone, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(secondDone, isTrue);
    expect(clips.isPlaying, isFalse);
    expect(clips.played, ['sound_test', 'short']);
  });

  testWidgets('stop() with nothing playing is harmless', (tester) async {
    final clips = _clips();
    await clips.stop();
    expect(clips.isPlaying, isFalse);
    expect(clips.stops, 1);
  });
}
