// ClipLoop: a clip or phone voice that fails never throws and never leaves a
// sound playing.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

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

class _ThrowingPhoneVoice implements PhoneVoice {
  _ThrowingPhoneVoice({
    this.throwOnCanSpeak = false,
    this.throwSyncOnSpeak = false,
    this.failFutureOnSpeak = false,
    this.throwOnStop = false,
  });

  final bool throwOnCanSpeak;
  final bool throwSyncOnSpeak;
  final bool failFutureOnSpeak;
  final bool throwOnStop;

  @override
  bool canSpeak(String locale) {
    if (throwOnCanSpeak) throw StateError('canSpeak failed');
    return true;
  }

  @override
  Future<bool> speak(String text, {required String locale}) {
    if (throwSyncOnSpeak) throw StateError('speak failed sync');
    if (failFutureOnSpeak) {
      return Future.error(StateError('speak failed async'));
    }
    return Future.value(true);
  }

  @override
  Future<void> stop() {
    if (throwOnStop) throw StateError('stop failed');
    return Future.value();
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

  test(
    'canSpeak returns false when phoneVoice is null and reflects live locales',
    () {
      final withoutVoice = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
      );
      expect(withoutVoice.canSpeak('es-US'), isFalse);
      withoutVoice.dispose();

      final voice = FakePhoneVoice();
      final loop = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
        phoneVoice: voice,
      );
      expect(loop.canSpeak('es-US'), isFalse);
      voice.supportedLocales.add('es-US');
      expect(loop.canSpeak('es-US'), isTrue);
      voice.supportedLocales.remove('es-US');
      expect(loop.canSpeak('es-US'), isFalse);
      loop.dispose();
    },
  );

  test(
    'toggleSpeak speaks, finishes on completion, and stops on second tap',
    () async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final loop = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
        phoneVoice: voice,
      );

      loop.toggleSpeak('zapato', locale: 'es-US');
      expect(loop.speaking, 'zapato');
      expect(loop.playing, isNull);
      expect(loop.isActive, isTrue);
      expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

      voice.finish();
      await Future<void>.delayed(Duration.zero);
      expect(loop.speaking, isNull);
      expect(loop.isActive, isFalse);

      loop.toggleSpeak('zapato', locale: 'es-US');
      expect(loop.speaking, 'zapato');
      loop.toggleSpeak('zapato', locale: 'es-US');
      expect(loop.speaking, isNull);
      expect(loop.isActive, isFalse);
      expect(voice.stops, 1);
      loop.dispose();
    },
  );

  test('clip playback and phone voice are mutually exclusive', () async {
    final clips = GateClips();
    final voice = FakePhoneVoice(supportedLocales: {'es-US'});
    final loop = ClipLoop(
      clips: clips,
      haptics: FakeHaptics(),
      phoneVoice: voice,
    );

    loop.toggleSpeak('zapato', locale: 'es-US');
    expect(loop.speaking, 'zapato');
    loop.toggle('clip-1');
    expect(loop.speaking, isNull);
    expect(loop.playing, 'clip-1');
    expect(voice.stops, 1);

    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final stopsBeforeSpeak = clips.stops;
    loop.toggleSpeak('zapato', locale: 'es-US');
    expect(loop.playing, isNull);
    expect(loop.speaking, 'zapato');
    expect(clips.stops, greaterThan(stopsBeforeSpeak));
    loop.dispose();
  });

  test('muted clips block toggleSpeak without calling phoneVoice.speak', () {
    final clips = FakeClipPlayer()..muted = true;
    final voice = FakePhoneVoice(supportedLocales: {'es-US'});
    final loop = ClipLoop(
      clips: clips,
      haptics: FakeHaptics(),
      phoneVoice: voice,
    );

    loop.toggleSpeak('zapato', locale: 'es-US');
    expect(loop.speaking, isNull);
    expect(voice.spoken, isEmpty);
    loop.dispose();
  });

  test(
    'throwing PhoneVoice never throws uncaught errors and clears speaking',
    () async {
      final canSpeakThrows = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
        phoneVoice: _ThrowingPhoneVoice(throwOnCanSpeak: true),
      );
      expect(canSpeakThrows.canSpeak('es-US'), isFalse);
      canSpeakThrows.toggleSpeak('zapato', locale: 'es-US');
      expect(canSpeakThrows.speaking, isNull);
      canSpeakThrows.dispose();

      final syncThrows = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
        phoneVoice: _ThrowingPhoneVoice(
          throwSyncOnSpeak: true,
          throwOnStop: true,
        ),
      );
      syncThrows.toggleSpeak('zapato', locale: 'es-US');
      expect(syncThrows.speaking, isNull);
      syncThrows.stopNow();
      syncThrows.dispose();

      final asyncThrows = ClipLoop(
        clips: FakeClipPlayer(),
        haptics: FakeHaptics(),
        phoneVoice: _ThrowingPhoneVoice(failFutureOnSpeak: true),
      );
      asyncThrows.toggleSpeak('zapato', locale: 'es-US');
      expect(asyncThrows.speaking, 'zapato');
      await Future<void>.delayed(Duration.zero);
      expect(asyncThrows.speaking, isNull);
      asyncThrows.dispose();
    },
  );

  test('closed and dispose call phoneVoice.stop', () {
    final voice1 = FakePhoneVoice(supportedLocales: {'es-US'});
    final loop1 = ClipLoop(
      clips: FakeClipPlayer(),
      haptics: FakeHaptics(),
      phoneVoice: voice1,
    );
    loop1.toggleSpeak('zapato', locale: 'es-US');
    loop1.closed();
    expect(voice1.stops, 1);
    expect(loop1.speaking, isNull);
    loop1.dispose();
    expect(voice1.stops, 2);

    final voice2 = FakePhoneVoice(supportedLocales: {'es-US'});
    final loop2 = ClipLoop(
      clips: FakeClipPlayer(),
      haptics: FakeHaptics(),
      phoneVoice: voice2,
    );
    loop2.toggleSpeak('zapato', locale: 'es-US');
    loop2.dispose();
    expect(voice2.stops, 1);
  });
}
