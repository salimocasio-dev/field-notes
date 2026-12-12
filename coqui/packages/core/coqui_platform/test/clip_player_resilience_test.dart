@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/io/phone_clip_player.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recording_graph.dart';

// Every preload() and play() finishes, and a play() exactly once: lost completions, failed fetches,
// immediate false, sync and async throws, cancellation, and late events after a newer clip (#1354).

ClipInfo _info(String id, int startMs, int endMs) => ClipInfo(
  id: id,
  who: 'narr',
  text: '',
  startMs: startMs,
  endMs: endMs,
  url: 'audio/$id.mp3',
);

const _short = Duration(milliseconds: 50);

/// A phone player the test steers: what play() does, whether setClip answers, and its events.
class _Player implements PhoneAudioPlayer {
  _Player(this.id);
  final int id;
  final StreamController<bool> events = StreamController<bool>.broadcast();
  final List<String> calls = [];

  /// play(): 'complete' (a completion soon after), 'silent' (no event ever), 'async-throw',
  /// 'sync-throw', or 'held' (its future is [playFuture]).
  String mode = 'complete';
  Completer<void> playFuture = Completer<void>();

  /// When set, setClip answers only after it.
  Completer<void>? holdSetClip;
  Duration? length;

  @override
  Stream<bool> get completed => events.stream;

  @override
  Future<Duration?> setClip(String path, Duration start, Duration? end) async {
    calls.add('setClip');
    final hold = holdSetClip;
    if (hold != null) await hold.future;
    return length;
  }

  @override
  Future<void> setSpeed(double speed) async => calls.add('setSpeed');

  @override
  Future<void> setVolume(double volume) async => calls.add('setVolume');

  @override
  Future<void> play() {
    calls.add('play');
    switch (mode) {
      case 'sync-throw':
        throw StateError('no player');
      case 'async-throw':
        return Future.error(StateError('simulated playback error'));
      case 'silent':
        return Future.value();
      case 'held':
        return playFuture.future;
    }
    scheduleMicrotask(() => events.add(true));
    return Future.value();
  }

  @override
  Future<void> stop() async => calls.add('stop');
}

/// An HttpClient whose requests fail ('offline'), never answer ('hang'), or give a few bytes.
class _Http implements HttpClient {
  _Http(this.mode);
  String mode;
  int requests = 0;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    requests++;
    if (mode == 'offline') {
      return Future.error(const SocketException('offline'));
    }
    if (mode == 'hang') return Completer<HttpClientRequest>().future;
    return Future.value(_Request());
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Request implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _Response();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.fromIterable([
        [1, 2, 3],
      ]).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _PhoneRig {
  _PhoneRig({
    String http = 'ok',
    Duration slack = _short,
    Duration load = const Duration(seconds: 5),
  }) : http = _Http(http) {
    player = PhoneClipPlayer(
      effects: SoundCore(() => RecordingGraph([])),
      clipInfo: (id) => switch (id) {
        'none' => null,
        'whole' => _info(id, 0, 0),
        _ => _info(id, 0, 100),
      },
      base: Uri.parse('https://example.test/'),
      http: this.http,
      makePlayer: () {
        final p = _Player(made.length)..mode = nextMode;
        made.add(p);
        return p;
      },
      loadTimeout: load, // a real file is written: not too short
      setupTimeout: const Duration(milliseconds: 150),
      completionSlack: slack,
      unknownLengthCap: const Duration(milliseconds: 400),
    );
  }

  final _Http http;
  late final PhoneClipPlayer player;
  final List<_Player> made = [];
  String nextMode = 'complete';
}

/// Waits (real time, short) until [f] holds.
Future<void> _until(bool Function() f) async {
  for (var i = 0; i < 200 && !f(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(f(), isTrue);
}

/// [f]'s value, or 'pending' if it has none after [d].
Future<Object?> _within(Future<bool> f, Duration d) =>
    f.then<Object?>((v) => v).timeout(d, onTimeout: () => 'pending');

void main() {
  group('PhoneClipPlayer: every play finishes exactly once', () {
    test(
      'a completion that never comes: false at the clip length plus the slack',
      () async {
        final r = _PhoneRig()..nextMode = 'silent';
        final sw = Stopwatch()..start();
        expect(await r.player.play('a'), isFalse);
        // 100 ms of clip + 50 ms of slack, not forever
        expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(140));
        expect(sw.elapsedMilliseconds, lessThan(2000));
      },
    );

    test('a whole-file clip of unknown length: false at the cap; a known length is used', () async {
      final r = _PhoneRig()..nextMode = 'silent';
      final sw = Stopwatch()..start();
      expect(await r.player.play('whole'), isFalse);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(390));
      r.made.single.length = const Duration(milliseconds: 10);
      sw.reset();
      expect(await r.player.play('whole'), isFalse);
      expect(sw.elapsedMilliseconds, lessThan(390));
    });

    test('a rate below 1 stretches the safety deadline', () async {
      final r = _PhoneRig()..nextMode = 'silent';
      final sw = Stopwatch()..start();
      expect(await r.player.play('a', rate: .5), isFalse);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(240)); // 200 + 50
    });

    test('a limit shorter than the safety deadline still wins', () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30))
        ..nextMode = 'silent';
      final sw = Stopwatch()..start();
      expect(await r.player.play('a', limit: _short), isFalse);
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });

    test(
      'play() failing asynchronously gives false at once (the Build 30 repro)',
      () async {
        final r = _PhoneRig(slack: const Duration(seconds: 30))
          ..nextMode = 'async-throw';
        expect(
          await _within(r.player.play('a'), const Duration(milliseconds: 500)),
          isFalse,
        );
      },
    );

    test('play() throwing synchronously gives false at once', () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30))
        ..nextMode = 'sync-throw';
      expect(
        await _within(r.player.play('a'), const Duration(milliseconds: 500)),
        isFalse,
      );
    });

    test(
      'an error on the completion events, or the events closing, gives false',
      () async {
        for (final how in ['error', 'close']) {
          final r = _PhoneRig(slack: const Duration(seconds: 30))
            ..nextMode = 'silent';
          final f = r.player.play('a');
          await _until(
            () => r.made.isNotEmpty && r.made.single.calls.contains('play'),
          );
          how == 'error'
              ? r.made.single.events.addError(StateError('x'))
              : await r.made.single.events.close();
          expect(await _within(f, const Duration(milliseconds: 500)), isFalse);
        }
      },
    );

    test('a setClip that never answers: false at the setup timeout, and that player is not reused', () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30));
      expect(await r.player.play('a'), isTrue);
      await Future<void>.delayed(Duration.zero);
      final hung = Completer<void>();
      r.made.single.holdSetClip = hung;
      expect(
        await _within(r.player.play('a'), const Duration(milliseconds: 500)),
        isFalse,
      );
      await Future<void>.delayed(Duration.zero);
      expect(await r.player.play('a'), isTrue);
      expect(r.made, hasLength(2)); // the stuck one was dropped, a new one made
      hung.complete(); // its late answer reaches nothing
      await Future<void>.delayed(Duration.zero);
      expect(r.made.first.calls.where((c) => c == 'play'), hasLength(1));
    });

    test('stop() while a setClip is pending: false at once', () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30));
      final f0 = r.player.play('a');
      expect(await f0, isTrue);
      final hold = Completer<void>();
      r.made.single.holdSetClip = hold;
      final f = r.player.play('a');
      await _until(
        () => r.made.single.calls.where((c) => c == 'setClip').length == 2,
      );
      await r.player.stop();
      expect(await _within(f, const Duration(milliseconds: 20)), isFalse);
      hold.complete();
    });

    test('immediate false: no ClipInfo, an offline fetch', () async {
      final r = _PhoneRig(http: 'offline', load: _short);
      expect(await r.player.play('none'), isFalse);
      expect(await r.player.play('a'), isFalse);
      expect(r.made, isEmpty);
      expect(await r.player.preload(['a', 'none']), ['a', 'none']);
    });

    test('a fetch that never answers: preload reports it and play gives false within the load timeout', () async {
      final r = _PhoneRig(http: 'hang', load: _short);
      expect(
        await r.player
            .preload(['a'])
            .timeout(const Duration(milliseconds: 500)),
        ['a'],
      );
      expect(
        await _within(r.player.play('b'), const Duration(milliseconds: 500)),
        isFalse,
      );
      expect(r.made, isEmpty);
    });

    test("a late event of an older clip cannot end the newer clip on the same player", () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30))
        ..nextMode = 'held';
      final a = r.player.play('a');
      await _until(
        () => r.made.isNotEmpty && r.made.single.calls.contains('play'),
      );
      final p = r.made.single;
      final aPlay = p.playFuture;
      await r.player.stop();
      expect(await a, isFalse);
      await Future<void>.delayed(Duration.zero);
      // B takes the same player; its setClip is held while A's leftovers arrive
      final hold = Completer<void>();
      p
        ..holdSetClip = hold
        ..playFuture = Completer<void>();
      final b = r.player.play('a');
      await _until(() => p.calls.where((c) => c == 'setClip').length == 2);
      expect(r.made, hasLength(1));
      p.events.add(true); // A's completion, late: B has not played yet
      aPlay.completeError(StateError('A failed late'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(await _within(b, const Duration(milliseconds: 10)), 'pending');
      hold.complete();
      await _until(() => p.calls.where((c) => c == 'play').length == 2);
      p.events.add(true); // B's own completion
      expect(await b, isTrue);
    });

    test('the first end wins: a completion, then an error and a stop change nothing', () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30))
        ..nextMode = 'held';
      final f = r.player.play('a');
      await _until(
        () => r.made.isNotEmpty && r.made.single.calls.contains('play'),
      );
      final p = r.made.single;
      p.events.add(true);
      await Future<void>.delayed(Duration.zero); // the completion is delivered
      p.playFuture.completeError(StateError('late'));
      p.events.addError(StateError('late'));
      await r.player.stop();
      expect(await f, isTrue);
    });
  });

  group('GraphClipPlayer: every play finishes', () {
    (GraphClipPlayer, RecordingGraph, List<(Duration, void Function())>) rig({
      FetchBytes? fetch,
      RecordingGraph? graph,
    }) {
      final g = graph ?? RecordingGraph([]);
      final timers = <(Duration, void Function())>[];
      final p = GraphClipPlayer(
        core: SoundCore(
          () => g,
          startTimer: (d, f) {
            timers.add((d, f));
            return Timer(const Duration(days: 1), () {});
          },
        ),
        clipInfo: (id) => id == 'none' ? null : _info(id, 200, 1200),
        base: Uri.parse('https://example.test/'),
        fetch: fetch ?? (_) async => Uint8List.fromList([1]),
        loadTimeout: _short,
        completionSlack: const Duration(seconds: 3),
      );
      return (p, g, timers);
    }

    test('an "ended" that never comes: false at the length at its rate plus the slack', () async {
      final (p, g, timers) = rig();
      final f = p.play('a', rate: .5);
      await Future<void>.delayed(Duration.zero);
      expect(g.sources, hasLength(1));
      // 1 s of clip at half speed, then 3 s
      expect(timers.single.$1, const Duration(seconds: 5));
      timers.single.$2();
      expect(await f, isFalse);
    });

    test('a shorter limit is kept as it is', () async {
      final (p, _, timers) = rig();
      final f = p.play('a', limit: const Duration(milliseconds: 1500));
      await Future<void>.delayed(Duration.zero);
      expect(timers.single.$1, const Duration(milliseconds: 1500));
      timers.single.$2();
      expect(await f, isFalse);
    });

    test('a fetch or a decode that never answers: reported and false within the load timeout', () async {
      final (fetchHang, _, _) = rig(
        fetch: (_) => Completer<Uint8List>().future,
      );
      expect(
        await fetchHang.preload(['a']).timeout(const Duration(seconds: 1)),
        ['a'],
      );
      expect(
        await _within(fetchHang.play('b'), const Duration(seconds: 1)),
        isFalse,
      );
      final (decodeHang, _, _) = rig(graph: _HangingDecode());
      expect(
        await decodeHang.preload(['a']).timeout(const Duration(seconds: 1)),
        ['a'],
      );
    });

    test('an offline fetch and an unknown clip: false at once', () async {
      final (p, g, _) = rig(
        fetch: (_) => Future.error(const SocketException('offline')),
      );
      expect(await p.play('a'), isFalse);
      expect(await p.play('none'), isFalse);
      expect(g.sources, isEmpty);
    });

    test(
      "a late \"ended\" of a stopped clip cannot end the newer clip",
      () async {
        final (p, g, _) = rig();
        final a = p.play('a');
        await Future<void>.delayed(Duration.zero);
        await p.stop();
        expect(await a, isFalse);
        final b = p.play('a');
        await Future<void>.delayed(Duration.zero);
        g.sources.first.ended!(); // A's, late
        expect(await _within(b, const Duration(milliseconds: 20)), 'pending');
        g.sources.last.ended!();
        expect(await b, isTrue);
      },
    );
  });
}

class _HangingDecode extends RecordingGraph {
  _HangingDecode() : super([]);

  @override
  Future<Never> decodeAudioData(Uint8List bytes) => Completer<Never>().future;
}
