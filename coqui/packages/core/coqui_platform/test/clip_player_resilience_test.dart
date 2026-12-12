@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/graph.dart';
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
  _Player(this.id, [this.onPlay]);
  final int id;
  final void Function(_Player)? onPlay;

  /// The file of each setClip.
  final List<String> paths = [];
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
    paths.add(path);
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
    onPlay?.call(this);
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

  @override
  Future<void> dispose() async => calls.add('dispose');
}

/// An HttpClient whose requests fail ('offline'), never answer ('hang'), wait for the test
/// ('steer': each one answers when its [held] completer is given a request), or give a few bytes.
class _Http implements HttpClient {
  _Http(this.mode);
  String mode;
  int requests = 0;
  final List<Completer<HttpClientRequest>> held = [];

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    requests++;
    if (mode == 'offline') {
      return Future.error(const SocketException('offline'));
    }
    if (mode == 'hang') return Completer<HttpClientRequest>().future;
    if (mode == 'steer') {
      final c = Completer<HttpClientRequest>();
      held.add(c);
      return c.future;
    }
    return Future.value(_Request());
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Request implements HttpClientRequest {
  _Request([this.bytes = const [1, 2, 3]]);
  final List<int> bytes;

  @override
  Future<HttpClientResponse> close() async => _Response(bytes);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.bytes);
  final List<int> bytes;

  @override
  int get statusCode => 200;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([bytes]).listen(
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
        final p =
            _Player(made.length, (p) {
                if (!played.isCompleted) played.complete(p);
              })
              ..mode = nextMode
              ..length = nextLength;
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

  /// The first player whose play() is called (an explicit signal, no polling).
  final Completer<_Player> played = Completer<_Player>();
  String nextMode = 'complete';
  Duration? nextLength;
}

/// Waits (real time, up to a generous bound for slow CI runners) until [f] holds.
Future<void> _until(bool Function() f) async {
  final sw = Stopwatch()..start();
  while (!f() && sw.elapsed < _generous) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(f(), isTrue);
}

/// The bound of anything that writes a real file, or waits for a signal: never hit when all is well.
const _generous = Duration(seconds: 10);

/// The load timeout of a test where one attempt must expire and a retry must write a real file: long
/// enough for a flushed write on a slow runner, short enough to wait out once.
const _expiring = Duration(seconds: 2);

/// The shared cache folder of every PhoneClipPlayer in this process.
Directory get _clipDir =>
    Directory('${Directory.systemTemp.path}/coqui_platform/clips');

/// The cached files of [id] (named `<id>_<url hash>.mp3`) and its temporary files.
List<File> _cached(String id, String ext) => _clipDir.existsSync()
    ? [
        for (final e in _clipDir.listSync())
          if (e is File &&
              e.uri.pathSegments.last.startsWith('${id}_') &&
              e.path.endsWith(ext))
            e,
      ]
    : [];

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
      r.nextLength = const Duration(milliseconds: 10);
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

    test("a stopped clip's player is retired: its late completion cannot finish the replay", () async {
      final r = _PhoneRig(slack: const Duration(seconds: 30))
        ..nextMode = 'held';
      final a = r.player.play('a');
      await _until(
        () => r.made.isNotEmpty && r.made.single.calls.contains('play'),
      );
      final pa = r.made.single;
      await r.player.stop(); // A's play() future is still pending
      expect(await a, isFalse);
      await _until(() => pa.calls.contains('dispose'));
      // B, the same clip id, plays on a fresh player: A's is never pooled again
      final b = r.player.play('a');
      await _until(
        () => r.made.length == 2 && r.made[1].calls.contains('play'),
      );
      final pb = r.made[1];
      // A's delayed leftovers arrive after B has started playing
      pa.events.add(true);
      pa.playFuture.completeError(StateError('A failed late'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await _within(b, const Duration(milliseconds: 10)), 'pending');
      pb.events.add(true); // B's own completion
      expect(await b, isTrue);
      expect(pa.calls.where((c) => c == 'play'), hasLength(1));
    });

    test(
      'a player goes back to the pool only after its own completion',
      () async {
        final r = _PhoneRig(slack: const Duration(seconds: 30));
        expect(await r.player.play('a'), isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(await r.player.play('a'), isTrue);
        expect(r.made, hasLength(1)); // completed: reused
        r.made.single.mode = 'silent';
        expect(await r.player.play('a', limit: _short), isFalse);
        await _until(() => r.made.single.calls.contains('dispose'));
        expect(await r.player.play('a'), isTrue);
        expect(
          r.made,
          hasLength(2),
        ); // ended at its limit: retired, a new one made
      },
    );

    test('an expired fetch that finishes late cannot replace the file of a retry already playing', () async {
      for (final f in [
        ..._cached('race', '.mp3'),
        ..._cached('race', '.part'),
      ]) {
        f.deleteSync();
      }
      final r = _PhoneRig(http: 'steer', load: _expiring)..nextMode = 'held';
      // A: times out while its answer is held (no file is written)
      expect(await r.player.preload(['race']), ['race']);
      expect(r.http.held, hasLength(1));
      // B: a retry for the same clip succeeds and plays
      final b = r.player.play('race');
      await _until(() => r.http.held.length == 2);
      r.http.held[1].complete(_Request([2, 2, 2]));
      final pb = await r.played.future.timeout(_generous);
      final file = _cached('race', '.mp3').single;
      expect(file.readAsBytesSync(), [2, 2, 2]);
      expect(pb.paths.single, file.path);
      // A finishes late
      r.http.held[0].complete(_Request([1, 1, 1]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(file.readAsBytesSync(), [2, 2, 2]);
      expect(_cached('race', '.part'), isEmpty);
      // the published file is B's and stays cached: no new fetch
      expect(await r.player.preload(['race']), isEmpty);
      expect(r.http.requests, 2);
      pb.events.add(true);
      expect(await b, isTrue);
    });

    test("two players sharing the cache folder: one's expired or late fetch never replaces or deletes the other's files", () async {
      for (final f in [
        ..._cached('shared', '.mp3'),
        ..._cached('shared', '.part'),
      ]) {
        f.deleteSync();
      }
      final a = _PhoneRig(http: 'steer', load: _expiring);
      final b = _PhoneRig(http: 'steer', load: _generous)..nextMode = 'held';
      // A's first attempt expires while its answer is held
      expect(await a.player.preload(['shared']), ['shared']);
      // B fetches its own copy and plays it
      final bPlay = b.player.play('shared');
      await _until(() => b.http.held.length == 1);
      b.http.held.single.complete(_Request([2, 2, 2]));
      final pb = await b.played.future.timeout(_generous);
      final file = _cached('shared', '.mp3').single;
      expect(pb.paths.single, file.path);
      expect(file.readAsBytesSync(), [2, 2, 2]);
      // a temporary file of another player, still being written
      final foreign = File('${_clipDir.path}/shared_00000000.foreign.part')
        ..writeAsBytesSync([9]);
      addTearDown(() {
        if (foreign.existsSync()) foreign.deleteSync();
      });
      // A's expired attempt answers late: it publishes nothing
      a.http.held[0].complete(_Request([1, 1, 1]));
      // A's retry, a current attempt, finishes after B published: it drops its copy and uses B's file
      final again = a.player.preload(['shared']);
      await _until(() => a.http.held.length == 2);
      a.http.held[1].complete(_Request([1, 1, 1]));
      expect(await again.timeout(_generous), isEmpty);
      expect(await a.player.play('shared').timeout(_generous), isTrue);
      expect(a.made.single.paths.single, file.path);
      // B's playing file is untouched, the other player's temporary file is still there, none of ours is
      expect(file.readAsBytesSync(), [2, 2, 2]);
      expect(_cached('shared', '.mp3').single.path, file.path);
      expect(foreign.readAsBytesSync(), [9]);
      expect(_cached('shared', '.part').map((f) => f.path), [foreign.path]);
      pb.events.add(true);
      expect(await bPlay, isTrue);
    });

    test('a player factory that throws gives false, not a throw', () async {
      final r = _PhoneRig();
      final player = PhoneClipPlayer(
        effects: SoundCore(() => RecordingGraph([])),
        clipInfo: (id) => _info(id, 0, 100),
        base: Uri.parse('https://example.test/'),
        http: r.http,
        makePlayer: () => throw StateError('no audio session'),
      );
      expect(await player.play('a').timeout(_generous), isFalse);
    });

    test('a retired player whose stop() hangs is still disposed', () async {
      final hang = _HangingStop(0);
      final player = PhoneClipPlayer(
        effects: SoundCore(() => RecordingGraph([])),
        clipInfo: (id) => _info(id, 0, 100),
        base: Uri.parse('https://example.test/'),
        http: _Http('ok'),
        makePlayer: () => hang..mode = 'silent',
        setupTimeout: const Duration(milliseconds: 150),
      );
      expect(await player.play('a', limit: _short), isFalse);
      await _until(() => hang.calls.contains('dispose'));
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

    test('an expired load that finishes late cannot replace the buffer of a retry already playing', () async {
      final held = <Completer<Uint8List>>[];
      final (p, g, _) = rig(
        fetch: (_) {
          final c = Completer<Uint8List>();
          held.add(c);
          return c.future;
        },
      );
      // A: times out
      expect(await p.preload(['a']), ['a']);
      // B: a retry for the same clip succeeds and plays
      final b = p.play('a');
      await Future<void>.delayed(Duration.zero);
      expect(held, hasLength(2));
      held[1].complete(Uint8List.fromList('B'.codeUnits));
      await _until(() => g.sources.isNotEmpty);
      expect((p.core.clips['a']!.buf as RecBuffer).name, 'decoded_B');
      // A finishes late: it is decoded but never published
      held[0].complete(Uint8List.fromList('A'.codeUnits));
      await _until(() => g.decoded.length == 2);
      await Future<void>.delayed(Duration.zero);
      expect((p.core.clips['a']!.buf as RecBuffer).name, 'decoded_B');
      g.sources.single.ended!();
      expect(await b, isTrue);
      // the next play uses B's buffer with no new fetch
      final again = p.play('a');
      await Future<void>.delayed(Duration.zero);
      expect(held, hasLength(2));
      expect(g.log, contains(equals(['source2', 'buffer', 'decoded_B'])));
      g.sources.last.ended!();
      expect(await again, isTrue);
    });

    test('a source whose start() throws gives false once and leaves the other clip playing', () async {
      final g = _ThrowOnStart();
      final (p, _, timers) = rig(graph: g);
      final a = p.play('a');
      await Future<void>.delayed(Duration.zero);
      expect(p.core.speaking, 1);
      expect(timers, hasLength(1));
      g.failNext = true;
      expect(
        await _within(p.play('b'), const Duration(milliseconds: 500)),
        isFalse,
      );
      expect(p.core.speaking, 1); // only A: the failed source is not counted
      expect(timers, hasLength(1)); // no deadline armed for the failed one
      expect(g.sources[1].ended, isNull);
      expect(await _within(a, const Duration(milliseconds: 10)), 'pending');
      g.sources[0].ended!();
      expect(await a, isTrue);
      expect(p.core.speaking, 0);
      // the next clip plays as usual
      final c = p.play('a');
      await Future<void>.delayed(Duration.zero);
      expect(p.core.speaking, 1);
      g.sources.last.ended!();
      expect(await c, isTrue);
    });
  });
}

/// A graph whose next buffer source, when [failNext] is set, throws at start().
class _ThrowOnStart extends RecordingGraph {
  _ThrowOnStart() : super([]);
  bool failNext = false;

  @override
  BufferSourceH createBufferSource() {
    if (!failNext) return super.createBufferSource();
    failNext = false;
    final s = _ThrowingSource(this, 'bad_source');
    sources.add(s);
    return s;
  }
}

class _ThrowingSource extends RecSource {
  _ThrowingSource(super.g, super.name);

  @override
  void start([double? when, double? offset, double? duration]) =>
      throw StateError('start failed');
}

class _HangingStop extends _Player {
  _HangingStop(super.id);

  @override
  Future<void> stop() {
    calls.add('stop');
    return Completer<void>().future;
  }
}

class _HangingDecode extends RecordingGraph {
  _HangingDecode() : super([]);

  @override
  Future<Never> decodeAudioData(Uint8List bytes) => Completer<Never>().future;
}
