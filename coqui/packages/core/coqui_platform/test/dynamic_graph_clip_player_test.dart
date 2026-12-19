import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/audio/graph.dart';
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';
import 'support/recording_graph.dart';

ClipInfo _info(String id) => ClipInfo(
  id: id,
  who: 'narr',
  text: '',
  startMs: 0,
  endMs: 0,
  url: 'audio/$id.mp3',
);

/// A graph whose decodes the test can hold (by the last byte of the file) or never finish.
class _GateGraph extends RecordingGraph {
  _GateGraph(super.log);
  final Map<int, Completer<void>> holds = {};
  final Set<int> never = {};

  /// The last byte of every file whose decode started.
  final List<int> started = [];

  @override
  Future<AudioBufferH> decodeAudioData(Uint8List bytes) async {
    started.add(bytes.last);
    final h = holds[bytes.last];
    if (h != null) await h.future;
    if (never.contains(bytes.last)) await Completer<void>().future;
    return super.decodeAudioData(bytes);
  }
}

/// A source that counts what it is asked.
class _CountingSource implements DynamicClipSource {
  int asked = 0;
  @override
  Future<StoredClip?> find(String clipId) async {
    asked++;
    return null;
  }

  @override
  Future<Uint8List?> readBytes(String clipId) async {
    asked++;
    return null;
  }

  @override
  Future<DynamicClipData?> readClip(String clipId) async {
    asked++;
    return null;
  }
}

final _dynKey = RegExp(r'^\u0000dyn:\d+:(.*):\d+$');

void main() {
  late _GateGraph graph;
  late SoundCore core;
  late MemoryQuestMediaCache source;
  late List<String> fetched;

  GraphClipPlayer make(
    DynamicClipSource? src, {
    int max = 24,
    Duration load = const Duration(seconds: 15),
    ClipLookup? lookup,
  }) => GraphClipPlayer(
    core: core,
    clipInfo:
        lookup ?? (id) => id == 'static1' || id == 'static2' ? _info(id) : null,
    base: Uri.parse('https://example.test/'),
    fetch: (u) async {
      fetched.add(u.path);
      return Uint8List.fromList([115, 116]);
    },
    dynamicClips: src,
    maxDynamicBuffers: max,
    loadTimeout: load,
  );

  bool hasDyn(String id) =>
      core.clips.keys.any((k) => _dynKey.firstMatch(k)?.group(1) == id);
  int dynCount() =>
      core.clips.keys.where((k) => k.startsWith('\u0000dyn:')).length;

  setUp(() {
    graph = _GateGraph([]);
    core = SoundCore(
      () => graph,
      startTimer: (d, f) => Timer(const Duration(days: 1), () {}),
    );
    source = MemoryQuestMediaCache(maxBytes: 1000000);
    fetched = [];
  });

  Future<void> put(String id, [int tag = 0, DynamicClipSource? to]) async {
    await ((to ?? source) as QuestMediaCache).putClip(
      id,
      fixtureBytes(300, tag: tag),
    );
  }

  /// Plays [id] and lets it end: its result.
  Future<bool> playDone(GraphClipPlayer p, String id) async {
    final before = graph.sources.length;
    var done = false;
    final f = p.play(id);
    unawaited(f.whenComplete(() => done = true));
    for (var i = 0; i < 400 && graph.sources.length == before && !done; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    if (graph.sources.length > before) graph.sources.last.ended!();
    return f;
  }

  Future<void> started(int tag) async {
    for (var i = 0; i < 400 && !graph.started.contains(tag); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(graph.started, contains(tag));
  }

  test('a catalog miss plays from the source', () async {
    await put('dyn1', 7);
    final p = make(source);
    expect(await playDone(p, 'dyn1'), isTrue);
    expect(graph.decoded.single.take(4), [0xFF, 0xFB, 0x90, 0x64]);
    expect(fetched, isEmpty);
    expect(hasDyn('dyn1'), isTrue);
  });

  test('a catalog hit ignores the source', () async {
    await put('static1');
    final p = make(source);
    expect(await p.preload(['static1']), isEmpty);
    expect(fetched, ['/audio/static1.mp3']);
    expect(graph.decoded.single, [115, 116]);
  });

  test('no source: an unknown clip is not ready and plays false', () async {
    final p = make(null);
    expect(await p.preload(['dyn1']), ['dyn1']);
    expect(await p.play('dyn1'), isFalse);
  });

  test('preload of 40 dynamic ids decodes nothing and keeps order', () async {
    for (var i = 0; i < 40; i++) {
      if (i != 7 && i != 31) await put('c$i');
    }
    final p = make(source);
    final notReady = await p.preload([for (var i = 0; i < 40; i++) 'c$i']);
    expect(notReady, ['c7', 'c31']);
    expect(graph.started, isEmpty);
    expect(dynCount(), 0);
  });

  test('the RAM cap evicts the least recent dynamic clip', () async {
    for (final id in ['d1', 'd2', 'd3', 'd4']) {
      await put(id);
    }
    final p = make(source, max: 3);
    await p.preload(['static1']);
    for (final id in ['d1', 'd2', 'd3', 'd4']) {
      expect(await playDone(p, id), isTrue);
    }
    expect(hasDyn('d1'), isFalse);
    for (final id in ['d2', 'd3', 'd4']) {
      expect(hasDyn(id), isTrue, reason: id);
    }
    expect(core.clips.containsKey('static1'), isTrue);
  });

  test('a played clip counts as recent', () async {
    for (final id in ['d1', 'd2', 'd3', 'd4']) {
      await put(id);
    }
    final p = make(source, max: 3);
    for (final id in ['d1', 'd2', 'd3', 'd1', 'd4']) {
      expect(await playDone(p, id), isTrue);
    }
    expect(hasDyn('d1'), isTrue);
    expect(hasDyn('d2'), isFalse);
  });

  test('static clips are never evicted and an evicted clip reloads', () async {
    await put('d1');
    await put('d2');
    final p = make(source, max: 1);
    await p.preload(['static1', 'static2']);
    await playDone(p, 'd1');
    await playDone(p, 'd2');
    expect(core.clips.containsKey('static1'), isTrue);
    expect(core.clips.containsKey('static2'), isTrue);
    expect(dynCount(), 1);
    final before = graph.decoded.length;
    expect(await playDone(p, 'd1'), isTrue);
    expect(graph.decoded.length, before + 1);
    expect(hasDyn('d2'), isFalse);
  });

  test('maxDynamicBuffers below 1 throws', () {
    expect(() => make(source, max: 0), throwsArgumentError);
  });

  test('two players on one core share the RAM cap', () async {
    final other = MemoryQuestMediaCache(maxBytes: 1000000);
    for (var i = 0; i < 13; i++) {
      await put('a$i');
      await put('b$i', 0, other);
    }
    final p1 = make(source);
    final p2 = make(other);
    await p1.preload(['static1']);
    for (var i = 0; i < 13; i++) {
      await playDone(p1, 'a$i');
      await playDone(p2, 'b$i');
    }
    expect(dynCount(), 24);
    expect(core.clips.containsKey('static1'), isTrue);
  });

  test('a player with no source never sees another player\'s buffer', () async {
    await put('dyn1');
    final withSource = make(source);
    final without = make(null);
    expect(await playDone(withSource, 'dyn1'), isTrue);
    expect(await without.preload(['dyn1']), ['dyn1']);
    expect(await without.play('dyn1'), isFalse);
  });

  test('a player with another source does not reuse a buffer', () async {
    await put('dyn1', 1);
    final other = MemoryQuestMediaCache(maxBytes: 100000);
    await put('dyn1', 99, other);
    final p1 = make(source);
    final p2 = make(other);
    await playDone(p1, 'dyn1');
    expect(graph.decoded, hasLength(1));
    expect(await playDone(p2, 'dyn1'), isTrue);
    expect(graph.decoded, hasLength(2));
    expect(graph.decoded.last.last, 99);
  });

  test(
    'a replaced clip is decoded again; after clear it is not ready',
    () async {
      await put('a', 1);
      final p1 = make(source);
      final p2 = make(source);
      expect(await playDone(p1, 'a'), isTrue);
      expect(graph.decoded.last.last, 1);
      await put('a', 2);
      expect(await playDone(p2, 'a'), isTrue);
      expect(graph.decoded.last.last, 2);
      expect(dynCount(), 1); // the old version's buffer is gone
      final before = graph.decoded.length;
      expect(await playDone(p1, 'a'), isTrue);
      expect(graph.decoded.length, before); // shared, not decoded twice
      await source.clear();
      expect(await p1.preload(['a']), ['a']);
      expect(dynCount(), 0);
      expect(await p2.play('a'), isFalse);
    },
  );

  test(
    'a decode of an old version cannot publish or remove the new one',
    () async {
      await put('a', 1);
      graph.holds[1] = Completer<void>();
      final p1 = make(source);
      final p2 = make(source);
      final f1 = p1.play('a');
      await started(1);
      await put('a', 2); // v2
      expect(await playDone(p2, 'a'), isTrue);
      expect(dynCount(), 1);
      graph.holds[1]!.complete();
      expect(await f1, isFalse);
      expect(hasDyn('a'), isTrue);
      expect(dynCount(), 1);
      final before = graph.decoded.length;
      expect(await playDone(p1, 'a'), isTrue);
      expect(graph.decoded.length, before); // the v2 buffer is reused
    },
  );

  test('a clear during a held decode: play false, nothing published', () async {
    await put('a', 3);
    graph.holds[3] = Completer<void>();
    final p = make(source);
    final f = p.play('a');
    await started(3);
    await source.clear();
    graph.holds[3]!.complete();
    expect(await f, isFalse);
    expect(dynCount(), 0);
  });

  test('a decode that never ends does not stop another clip', () async {
    await put('stuck', 77);
    await put('ok', 78);
    graph.never.add(77);
    final p = make(source, load: const Duration(milliseconds: 200));
    final stuck = p.play('stuck');
    await started(77);
    expect(await playDone(p, 'ok'), isTrue);
    expect(await stuck, isFalse);
    expect(hasDyn('stuck'), isFalse);
  });

  test(
    'a throwing catalog lookup means not ready and skips the source',
    () async {
      final counting = _CountingSource();
      ClipInfo? bad(String id) =>
          id == 'bad' ? throw StateError('catalog') : null;
      final p = make(counting, lookup: bad);
      expect(await p.preload(['bad']), ['bad']);
      expect(await p.play('bad'), isFalse);
      expect(counting.asked, 0);
      await put('ok');
      final q = make(source, lookup: bad);
      expect(await q.preload(['bad', 'ok']), ['bad']);
    },
  );
}
