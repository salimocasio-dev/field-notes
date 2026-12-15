import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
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

bool _hasIn(SoundCore core, String id) => core.clips.keys.any(
  (k) => k.startsWith('\u0000dyn:') && k.endsWith(':$id'),
);

int _dynCountIn(SoundCore core) =>
    core.clips.keys.where((k) => k.startsWith('\u0000dyn:')).length;

void main() {
  late RecordingGraph graph;
  late SoundCore core;
  late MemoryQuestMediaCache source;
  late List<String> fetched;

  GraphClipPlayer make({
    DynamicClipSource? dynamicClips,
    int max = 24,
    Set<String> catalog = const {'static1', 'static2'},
  }) => GraphClipPlayer(
    core: core,
    clipInfo: (id) => catalog.contains(id) ? _info(id) : null,
    base: Uri.parse('https://example.test/'),
    fetch: (u) async {
      fetched.add(u.path);
      return Uint8List.fromList([115, 116]); // "st"
    },
    dynamicClips: dynamicClips,
    maxDynamicBuffers: max,
  );

  bool hasDyn(String id) => _hasIn(core, id);
  int dynCount() => _dynCountIn(core);

  setUp(() {
    graph = RecordingGraph([]);
    core = SoundCore(
      () => graph,
      startTimer: (d, f) => Timer(const Duration(days: 1), () {}),
    );
    source = MemoryQuestMediaCache(maxBytes: 100000);
    fetched = [];
  });

  Future<void> put(String id) async {
    await source.putClip(
      id,
      fixtureBytes(300, tag: id.codeUnitAt(id.length - 1)),
    );
  }

  test('a catalog miss plays from the source', () async {
    await put('dyn1');
    final p = make(dynamicClips: source);
    final f = p.play('dyn1');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(graph.decoded, hasLength(1));
    expect(graph.decoded.single.take(4), [0xFF, 0xFB, 0x90, 0x64]);
    graph.sources.single.ended!();
    expect(await f, isTrue);
    expect(fetched, isEmpty);
    expect(hasDyn('dyn1'), isTrue);
  });

  test('a catalog hit ignores the source', () async {
    await put('static1');
    final p = make(dynamicClips: source);
    expect(await p.preload(['static1']), isEmpty);
    expect(fetched, ['/audio/static1.mp3']);
    expect(graph.decoded.single, [115, 116]);
  });

  test('no source: an unknown clip is not ready and plays false', () async {
    final p = make();
    expect(await p.preload(['dyn1']), ['dyn1']);
    expect(await p.play('dyn1'), isFalse);
  });

  test('a source without the clip: not ready', () async {
    final p = make(dynamicClips: source);
    expect(await p.preload(['ghost']), ['ghost']);
  });

  test('the RAM cap evicts the least recent dynamic clip', () async {
    for (final id in ['d1', 'd2', 'd3', 'd4']) {
      await put(id);
    }
    final p = make(dynamicClips: source, max: 3);
    await p.preload(['static1']);
    for (final id in ['d1', 'd2', 'd3']) {
      expect(await p.preload([id]), isEmpty);
    }
    expect(await p.preload(['d4']), isEmpty);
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
    final p = make(dynamicClips: source, max: 3);
    for (final id in ['d1', 'd2', 'd3']) {
      await p.preload([id]);
    }
    final f = p.play('d1');
    await Future<void>.delayed(Duration.zero);
    graph.sources.last.ended!();
    expect(await f, isTrue);
    await p.preload(['d4']);
    expect(hasDyn('d1'), isTrue);
    expect(hasDyn('d2'), isFalse);
  });

  test('static clips are never evicted and an evicted clip reloads', () async {
    for (final id in ['d1', 'd2']) {
      await put(id);
    }
    final p = make(dynamicClips: source, max: 1);
    await p.preload(['static1', 'static2', 'd1', 'd2']);
    expect(core.clips.keys.where((k) => !k.startsWith('\u0000')).toSet(), {
      'static1',
      'static2',
    });
    expect(hasDyn('d2'), isTrue);
    expect(dynCount(), 1);
    final before = graph.decoded.length;
    expect(await p.preload(['d1']), isEmpty);
    expect(graph.decoded.length, before + 1);
    expect(hasDyn('d1'), isTrue);
    expect(hasDyn('d2'), isFalse);
  });

  test('maxDynamicBuffers below 1 throws', () {
    expect(() => make(max: 0), throwsArgumentError);
  });

  GraphClipPlayer makeOn(DynamicClipSource? src, {int max = 24}) =>
      GraphClipPlayer(
        core: core,
        clipInfo: (id) => id == 'static1' ? _info(id) : null,
        base: Uri.parse('https://example.test/'),
        fetch: (u) async => Uint8List.fromList([115, 116]),
        dynamicClips: src,
        maxDynamicBuffers: max,
      );

  test('two players on one core share the RAM cap', () async {
    final other = MemoryQuestMediaCache(maxBytes: 100000);
    for (var i = 0; i < 13; i++) {
      await source.putClip('a$i', fixtureBytes(300));
      await other.putClip('b$i', fixtureBytes(300));
    }
    final p1 = makeOn(source);
    final p2 = makeOn(other);
    await p1.preload(['static1']);
    for (var i = 0; i < 13; i++) {
      await p1.preload(['a$i']);
      await p2.preload(['b$i']);
    }
    expect(dynCount(), 24);
    expect(core.clips.containsKey('static1'), isTrue);
    await p1.preload(['a0']);
    expect(dynCount(), 24);
  });

  test('a player with no source never sees another player\'s buffer', () async {
    await put('dyn1');
    final withSource = makeOn(source);
    final without = makeOn(null);
    expect(await withSource.preload(['dyn1']), isEmpty);
    expect(await without.preload(['dyn1']), ['dyn1']);
    expect(await without.play('dyn1'), isFalse);
  });

  test('a player with another source does not reuse a buffer', () async {
    await put('dyn1');
    final other = MemoryQuestMediaCache(maxBytes: 100000);
    await other.putClip('dyn1', fixtureBytes(300, tag: 99));
    final p1 = makeOn(source);
    final p2 = makeOn(other);
    await p1.preload(['dyn1']);
    expect(graph.decoded, hasLength(1));
    expect(await p2.preload(['dyn1']), isEmpty);
    expect(graph.decoded, hasLength(2));
    expect(graph.decoded.last.last, 99);
  });
}
