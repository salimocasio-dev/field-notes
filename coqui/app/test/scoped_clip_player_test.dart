import 'package:app/src/scoped_clip_player.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart' show ClipLookup;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

ClipInfo _clipInfo(String id, {int endMs = 100}) => ClipInfo(
  id: id,
  who: 'narrator',
  text: id,
  startMs: 0,
  endMs: endMs,
  url: '$id.mp3',
);

class _SpyPlainClipPlayer implements ClipPlayer {
  _SpyPlainClipPlayer(this.lookup);

  final ClipLookup lookup;
  final List<(String clipId, Duration? limit)> playCalls = [];
  bool nextResult = true;

  @override
  bool muted = false;

  @override
  Future<void> unlock() async {}

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async => const [];

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    playCalls.add((clipId, limit));
    return nextResult;
  }

  @override
  void tone(
    double hz, {
    double at = 0,
    double dur = .1,
    String wave = 'square',
    double vol = .05,
    double? toHz,
  }) {}

  @override
  void noiseBurst({double vol = 1}) {}

  @override
  void loop(String name, bool on) {}

  @override
  Future<void> stop() async {}
}

class _SpyVariableSpeedClipPlayer extends _SpyPlainClipPlayer
    implements VariableSpeedClipPlayer {
  _SpyVariableSpeedClipPlayer(super.lookup);

  final List<(String clipId, double rate, Duration? limit)> playAtRateCalls =
      [];

  @override
  Future<bool> playAtRate(
    String clipId, {
    double rate = 1.0,
    Duration? limit,
  }) async {
    playAtRateCalls.add((clipId, rate, limit));
    return nextResult;
  }
}

void main() {
  group('ScopedClipPlayer VariableSpeedClipPlayer', () {
    test('implements VariableSpeedClipPlayer', () {
      final scoped = ScopedClipPlayer(
        scope: 'es',
        clipInfo: (_) => null,
        create: (_) => FakeClipPlayer(),
      );
      expect(scoped, isA<VariableSpeedClipPlayer>());
    });

    test('forwards scoped clipId, rate, limit, ClipLookup, and return values to VariableSpeedClipPlayer', () async {
      late _SpyVariableSpeedClipPlayer inner;
      final scoped = ScopedClipPlayer(
        scope: 'es',
        clipInfo: (id) => id == 'clip' ? _clipInfo(id) : null,
        create: (lookup) => inner = _SpyVariableSpeedClipPlayer(lookup),
      );

      expect(inner.lookup('es::clip')?.id, 'clip');
      expect(inner.lookup('fr::clip'), isNull);
      expect(inner.lookup('clip'), isNull);

      inner.nextResult = true;
      expect(await (scoped as ClipPlayer).playAtRate('clip'), isTrue);
      expect(inner.playAtRateCalls.single, ('es::clip', 1.0, null));

      const limit = Duration(milliseconds: 400);
      inner.nextResult = false;
      expect(
        await (scoped as ClipPlayer).playAtRate(
          'clip',
          rate: 0.75,
          limit: limit,
        ),
        isFalse,
      );
      expect(inner.playAtRateCalls.last, ('es::clip', 0.75, limit));
      expect(inner.playCalls, isEmpty);
    });

    test('falls back to play with scoped clipId and limit when inner player is not VariableSpeedClipPlayer', () async {
      late _SpyPlainClipPlayer inner;
      final scoped = ScopedClipPlayer(
        scope: 'es',
        clipInfo: (id) => id == 'clip' ? _clipInfo(id) : null,
        create: (lookup) => inner = _SpyPlainClipPlayer(lookup),
      );

      const limit = Duration(milliseconds: 400);
      inner.nextResult = true;
      expect(
        await (scoped as ClipPlayer).playAtRate(
          'clip',
          rate: 0.75,
          limit: limit,
        ),
        isTrue,
      );
      inner.nextResult = false;
      expect(
        await (scoped as ClipPlayer).playAtRate(
          'clip',
          rate: 0.75,
          limit: limit,
        ),
        isFalse,
      );
      expect(inner.playCalls, [('es::clip', limit), ('es::clip', limit)]);
    });

    test(
      'propagates ArgumentError for invalid rates when wrapping FakeClipPlayer',
      () {
        late FakeClipPlayer inner;
        final scoped = ScopedClipPlayer(
          scope: 'es',
          clipInfo: (id) => id == 'clip' ? _clipInfo(id) : null,
          create: (_) => inner = FakeClipPlayer(),
        );

        for (final badRate in [0.0, -0.5, double.nan, double.infinity]) {
          expect(
            () => (scoped as ClipPlayer).playAtRate('clip', rate: badRate),
            throwsArgumentError,
          );
        }
        expect(inner.played, isEmpty);
        expect(inner.playedRates, isEmpty);
      },
    );

    test('wrapping TimedClips unscopes played.last and records playedRates.last via playAtRate', () async {
      late TimedClips inner;
      final scoped = ScopedClipPlayer(
        scope: 'es',
        clipInfo: (id) => id == 'clip' ? _clipInfo(id, endMs: 12) : null,
        create: (lookup) => inner = TimedClips(lookup),
      );

      final ok = await (scoped as ClipPlayer).playAtRate('clip', rate: 0.75);
      expect(ok, isTrue);
      expect(inner.played, ['clip']);
      expect(inner.playedRates, [0.75]);

      final cut = await (scoped as ClipPlayer).playAtRate(
        'clip',
        rate: 0.75,
        limit: const Duration(milliseconds: 5),
      );
      expect(cut, isFalse);
      expect(inner.played, ['clip', 'clip']);
      expect(inner.playedRates, [0.75, 0.75]);
    });
  });
}
