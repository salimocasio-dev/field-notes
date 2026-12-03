// ClipLoop: a clip that fails never throws and never leaves a sound playing.
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:flutter_test/flutter_test.dart';

class _Throwing extends FakeClipPlayer {
  _Throwing({this.onPreload = false, this.onPlay = false});

  final bool onPreload;
  final bool onPlay;

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    if (onPreload) throw StateError('no fetch');
    return super.preload(clipIds);
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    if (onPlay) throw StateError('no decode');
    return super.play(clipId, limit: limit);
  }
}

void main() {
  test(
    'a throwing preload counts as not ready, and is not cached as an error',
    () async {
      final loop = ClipLoop(
        clips: _Throwing(onPreload: true),
        haptics: FakeHaptics(),
      );
      expect(await loop.ready('a'), isFalse);
      expect(await loop.ready('a'), isFalse);
      loop.toggle('a');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(loop.playing, isNull);
      loop.dispose();
    },
  );

  test(
    'a throwing play ends with nothing playing and no uncaught error',
    () async {
      final loop = ClipLoop(
        clips: _Throwing(onPlay: true),
        haptics: FakeHaptics(),
      );
      loop.toggle('a');
      expect(loop.playing, 'a');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(loop.playing, isNull);
      loop.dispose();
    },
  );

  test('a clip that is not ready is not played', () async {
    final clips = _Throwing();
    clips.failing = {'a'};
    final loop = ClipLoop(clips: clips, haptics: FakeHaptics());
    loop.toggle('a');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(loop.playing, isNull);
    expect(clips.played, isEmpty);
    loop.dispose();
  });
}
