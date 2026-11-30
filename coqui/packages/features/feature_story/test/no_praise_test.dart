// No praise line after a right answer (Salim's word). By default `bien()` plays nothing and waits for nothing: the 300 ms
// before the praise and the 350 ms after it are gone too. With `StoryOptions.praise` (the differential's parity runs) it is
// juego.js's again. The right-answer sound and the star burst stay either way.
import 'dart:async';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_story/src/play/virtual_parts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/stand_in_scene.dart';
import 'support/rig.dart';
import 'support/stories.dart';

/// How long the praise clip lasts in these runs (the other clips last the test course's 1000 ms).
const praiseMs = 800;

final things = [
  Thing(id: 'puerta', box: [10, 10, 20, 20]),
  Thing(id: 'ventana', box: [60, 10, 20, 20]),
];

const clips = {'q': 'Q', 'muy_bien': 'M', 'z': 'Z'};

/// A player whose clips last as long as the course says, and that writes down when each one started.
class _TimedPlayer extends VirtualClipPlayer {
  _TimedPlayer(super.timers, super.course);

  final List<(String, int)> starts = [];

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    played.add(clipId);
    limits.add(limit);
    starts.add((clipId, timers.now));
    final c = Completer<bool>();
    final info = course.clip(clipId);
    timers.setTimeout(() {
      if (!c.isCompleted) c.complete(true);
    }, info == null ? 0 : info.endMs - info.startMs);
    return c.future;
  }
}

Map<String, dynamic> askStory() => story(
  beats: [
    {'wait': 100},
    {
      'ask': 'puerta',
      'line': 'q',
      'then': ['z'],
    },
  ],
  clips: clips,
);

Map<String, dynamic> decideStory() => story(
  beats: [
    {'wait': 100},
    {
      'decide': 'do',
      'options': ['puerta', 'ventana'],
      'pick': 'puerta',
      'line': 'q',
      'tests': 'uno',
      'right': ['z'],
    },
  ],
  clips: clips,
);

/// The story played to its end with the right answer: what it played, when the `z` clip began, and what the right
/// answer showed.
Future<({List<String> clips, int zAt, List<Object?> sounds, bool star})> run(
  Map<String, dynamic> file, {
  required bool praise,
}) async {
  late _TimedPlayer player;
  final r = await Rig.make(
    file,
    scene: StandInScene(things: things),
    course: TestCourse(lengths: {'muy_bien': praiseMs}),
    praise: praise,
    playerFor: (t, c) => player = _TimedPlayer(t, c),
  );
  await r.start();
  await r.untilAsked();
  r.touch('puerta');
  await r.drain();
  // the burst is on the world right after the touch; it fades while the story goes on
  final star = (r.runner.W['fx'] as List).any(
    (e) => e is Map && e['t'] == 'star',
  );
  await r.until(() => !r.runner.running);
  return (
    clips: List.of(r.clips),
    zAt: player.starts.firstWhere((s) => s.$1 == 'z').$2,
    sounds: List.of(r.sounds),
    star: star,
  );
}

void main() {
  for (final entry in {'ask': askStory, 'decide': decideStory}.entries) {
    test(
      '${entry.key}: no praise clip by default; the right sound and the stars stay; the next clip comes 300 + the praise + 350 ms sooner',
      () async {
        final off = await run(entry.value(), praise: false);
        final on = await run(entry.value(), praise: true);

        expect(off.clips, ['q', 'z']);
        expect(off.clips, isNot(contains('muy_bien')));
        expect(off.sounds, contains('right'));
        expect(off.star, isTrue);

        expect(on.clips, ['q', 'muy_bien', 'z']);
        expect(on.sounds, contains('right'));
        expect(on.star, isTrue);

        expect(on.zAt - off.zAt, 300 + praiseMs + 350);
      },
    );
  }
}
