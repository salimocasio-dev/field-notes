// The start disc opens the sound inside the tap, and the story's first line waits for it: a line played before the sound
// is open is not heard (an iPhone opens it only inside a tap, and takes a moment to do it).
import 'dart:async';

import 'package:feature_story/src/play/virtual_parts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/rig.dart';
import 'support/stories.dart';

/// A player whose `unlock` is counted and finishes when the test says so.
class _UnlockPlayer extends VirtualClipPlayer {
  _UnlockPlayer(super.timers, super.course);

  int unlocks = 0;
  Completer<void>? gate;

  /// The story's time at which each clip was asked for.
  final List<int> playedAt = [];

  @override
  Future<void> unlock() {
    unlocks++;
    return gate?.future ?? Future<void>.value();
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    playedAt.add(timers.now);
    return super.play(clipId, limit: limit);
  }
}

Future<(Rig, _UnlockPlayer)> _rig({required bool gated}) async {
  late _UnlockPlayer player;
  final r = await Rig.make(
    story(
      beats: [
        {'wait': 600},
        'linea_uno',
        {'say': 'linea_dos', 'gap': 300},
      ],
      clips: {'linea_uno': 'Uno.', 'linea_dos': 'Dos.'},
    ),
    playerFor: (t, c) => player = _UnlockPlayer(t, c),
  );
  if (gated) player.gate = Completer<void>();
  return (r, player);
}

void main() {
  test('unlock is asked inside the tap', () async {
    final (r, p) = await _rig(gated: true);
    unawaited(r.runner.start());
    expect(p.unlocks, 1);
    await r.advance(10);
  });

  test('the first line plays only after unlock has finished', () async {
    final (r, p) = await _rig(gated: true);
    await r.start();
    await r.advance(3000);
    expect(r.clips, isEmpty);
    final done = r.timers.now;
    p.gate!.complete();
    await r.advance(2000);
    expect(r.clips.first, 'linea_uno');
    expect(p.playedAt.first - done, greaterThanOrEqualTo(600));
  });

  test('a never-finishing unlock does not hang the story', () async {
    final (r, p) = await _rig(gated: true);
    await r.start();
    await r.advance(5999);
    expect(r.clips, isEmpty);
    await r.advance(600 + 10);
    expect(r.clips, contains('linea_uno'));
    expect(p.playedAt.first, greaterThanOrEqualTo(6000 + 600));
  });

  test('replay does not ask for unlock again', () async {
    final (r, p) = await _rig(gated: false);
    await r.start();
    await r.advance(5000);
    expect(p.unlocks, 1);
    expect(r.clips, contains('linea_uno'));
    final before = r.clips.length;
    final replayAt = r.timers.now;
    unawaited(r.runner.run());
    await r.drain();
    await r.advance(700);
    expect(p.unlocks, 1);
    expect(r.clips.length, greaterThan(before));
    expect(p.playedAt[before] - replayAt, lessThan(1000));
  });
}
