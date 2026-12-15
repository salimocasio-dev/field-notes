@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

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
}
