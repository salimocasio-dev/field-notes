@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/io/io_quest_media_cache.dart';
import 'package:coqui_platform/src/io/phone_clip_player.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';
import 'support/recording_graph.dart';

class _Player implements PhoneAudioPlayer {
  final StreamController<bool> events = StreamController<bool>.broadcast();
  final List<String> paths = [];

  @override
  Stream<bool> get completed => events.stream;

  @override
  Future<Duration?> setClip(String path, Duration start, Duration? end) async {
    paths.add(path);
    return const Duration(milliseconds: 100);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> play() {
    scheduleMicrotask(() => events.add(true));
    return Future.value();
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// A source with no file whose first readClip waits for the test.
class _DelayedSource implements DynamicClipSource {
  final Completer<DynamicClipData?> first = Completer();
  int reads = 0;
  DynamicClipData data(int version, int tag) => DynamicClipData(
    StoredClip(clipId: 'm', extension: 'mp3', length: 300, version: version),
    fixtureBytes(300, tag: tag),
  );

  @override
  Future<StoredClip?> find(String clipId) async =>
      StoredClip(clipId: clipId, extension: 'mp3', length: 300, version: 5);

  @override
  Future<Uint8List?> readBytes(String clipId) async => null;

  @override
  Future<DynamicClipData?> readClip(String clipId) {
    reads++;
    if (reads == 1) return first.future;
    return Future.value(data(5, 5));
  }
}

class _Http implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request();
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

ClipInfo _info(String id, String url) =>
    ClipInfo(id: id, who: 'narr', text: '', startMs: 0, endMs: 0, url: url);

void main() {
  late Directory root;
  late List<_Player> made;
  setUp(() {
    root = Directory.systemTemp.createTempSync('dyn_phone_');
    made = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  PhoneClipPlayer make(DynamicClipSource? src) => PhoneClipPlayer(
    effects: SoundCore(() => RecordingGraph([])),
    clipInfo: (id) => switch (id) {
      'st_m4a' => _info(id, 'audio/dyn_st_m4a.M4A'),
      'st_odd' => _info(id, 'audio/dyn_st_odd.xyz'),
      _ => null,
    },
    base: Uri.parse('https://example.test/'),
    http: _Http(),
    makePlayer: () {
      final p = _Player();
      made.add(p);
      return p;
    },
    dynamicClips: src,
    loadTimeout: const Duration(seconds: 5),
  );

  test('a store file plays directly with its own extension', () async {
    final cache = IoQuestMediaCache(root);
    await cache.putClip('d1', fixtureMp3, extension: 'm4a');
    final path = (await cache.find('d1'))!.path!;
    final p = make(cache);
    expect(await p.play('d1'), isTrue);
    expect(made.single.paths.single, path);
    expect(path, endsWith('.m4a'));
  });

  test('a memory source is copied to a .dyn.<ext> file', () async {
    final mem = MemoryQuestMediaCache();
    await mem.putClip('mem1', fixtureMp3, extension: 'ogg');
    final p = make(mem);
    expect(await p.play('mem1'), isTrue);
    final path = made.single.paths.single;
    expect(path, endsWith('.dyn.ogg'));
    expect(File(path).readAsBytesSync(), fixtureMp3);
  });

  test('both misses give false; no source gives false', () async {
    expect(await make(MemoryQuestMediaCache()).play('ghost'), isFalse);
    expect(await make(null).play('ghost'), isFalse);
    expect(made, isEmpty);
  });

  test('preload reports missing dynamic ids only', () async {
    final mem = MemoryQuestMediaCache();
    await mem.putClip('here', fixtureMp3);
    final p = make(mem);
    expect(await p.preload(['here', 'gone']), ['gone']);
  });

  test('a file deleted between plays gives false, no crash', () async {
    final cache = IoQuestMediaCache(root);
    await cache.putClip('d1', fixtureMp3);
    final p = make(cache);
    expect(await p.play('d1'), isTrue);
    File((await cache.find('d1'))!.path!).deleteSync();
    expect(await p.play('d1'), isFalse);
    expect(await p.preload(['d1']), ['d1']);
  });

  test('a static clip with an .m4a url is cached as .m4a', () async {
    final p = make(null);
    expect(await p.play('st_m4a'), isTrue);
    expect(made.single.paths.single, endsWith('.m4a'));
    expect(await p.play('st_odd'), isTrue);
    expect(made.last.paths.last, endsWith('.mp3'));
  });

  test('an expired lookup cannot overwrite a retry\'s file', () async {
    final src = _DelayedSource();
    final p = PhoneClipPlayer(
      effects: SoundCore(() => RecordingGraph([])),
      clipInfo: (id) => null,
      base: Uri.parse('https://example.test/'),
      http: _Http(),
      makePlayer: () {
        final pl = _Player();
        made.add(pl);
        return pl;
      },
      dynamicClips: src,
      loadTimeout: const Duration(milliseconds: 200),
    );
    expect(await p.play('m'), isFalse); // the first lookup expires
    expect(await p.play('m'), isTrue); // the retry
    final path = made.single.paths.single;
    expect(File(path).readAsBytesSync(), fixtureBytes(300, tag: 5));
    src.first.complete(
      src.data(2, 2),
    ); // the expired one answers, an older version
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(File(path).readAsBytesSync(), fixtureBytes(300, tag: 5));
  });

  test('a throwing catalog lookup: not ready, source not asked', () async {
    final mem = MemoryQuestMediaCache();
    await mem.putClip('x', fixtureMp3);
    final p = PhoneClipPlayer(
      effects: SoundCore(() => RecordingGraph([])),
      clipInfo: (id) => throw StateError('catalog'),
      base: Uri.parse('https://example.test/'),
      http: _Http(),
      makePlayer: () => _Player(),
      dynamicClips: mem,
    );
    expect(await p.preload(['x', 'y']), ['x', 'y']);
    expect(await p.play('x'), isFalse);
    expect(await mem.clipIds(), ['x']);
  });

  test(
    'older copies of a memory clip are deleted; clear removes all',
    () async {
      final mem = MemoryQuestMediaCache();
      final p = make(mem);
      final clipsDir = Directory(
        '${Directory.systemTemp.path}/coqui_platform/clips',
      );
      List<String> copies() => [
        for (final e in clipsDir.listSync())
          if (e is File && e.uri.pathSegments.last.startsWith('cleanme_'))
            e.uri.pathSegments.last,
      ];
      await mem.putClip('cleanme', fixtureBytes(300, tag: 1));
      expect(await p.play('cleanme'), isTrue);
      await mem.putClip('cleanme', fixtureBytes(300, tag: 2));
      expect(await p.play('cleanme'), isTrue);
      await mem.putClip('cleanme', fixtureBytes(300, tag: 3));
      expect(await p.play('cleanme'), isTrue);
      expect(copies(), hasLength(1));
      expect(
        File('${clipsDir.path}/${copies().single}').readAsBytesSync().last,
        3,
      );
      await mem.clear();
      expect(await p.play('cleanme'), isFalse);
      expect(copies(), isEmpty);
    },
  );
}
