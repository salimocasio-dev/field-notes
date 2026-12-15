@TestOn('browser')
library;

import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/web/web_quest_media_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';

var _n = 0;
String _db() =>
    'coqui_quest_media_test_${DateTime.now().microsecondsSinceEpoch}_${_n++}';

void main() {
  late String db;
  setUp(() => db = _db());

  test('round trip', () async {
    final c = WebQuestMediaCache(databaseName: db);
    final b = fixtureBytes(300, tag: 9);
    expect(await c.putClip('hola', b, extension: 'm4a'), isTrue);
    final s = (await c.find('hola'))!;
    expect(s.extension, 'm4a');
    expect(s.length, 300);
    expect(s.path, isNull);
    expect(await c.readBytes('hola'), b);
    expect(await c.find('nope'), isNull);
    expect(await c.readBytes('nope'), isNull);
    expect(await c.usedBytes(), 300);
    expect(await c.clipIds(), ['hola']);
  });

  test('persists across instances with LRU order', () async {
    final a = WebQuestMediaCache(databaseName: db);
    await a.putClip('x', fixtureBytes(100));
    await a.putClip('y', fixtureBytes(100));
    await a.putClip('z', fixtureBytes(100));
    await a.readBytes('x');
    await a.clipIds(); // the queued use write has run
    final b = WebQuestMediaCache(databaseName: db);
    expect(await b.clipIds(), ['y', 'z', 'x']);
    expect(await b.readBytes('y'), fixtureBytes(100));
  });

  test('byte eviction keeps the recent', () async {
    final c = WebQuestMediaCache(databaseName: db, maxBytes: 1000);
    await c.putClip('a', fixtureBytes(400));
    await c.putClip('b', fixtureBytes(400));
    await c.readBytes('a');
    await c.putClip('c', fixtureBytes(400));
    expect(await c.clipIds(), ['a', 'c']);
    expect(await c.readBytes('b'), isNull);
    final again = WebQuestMediaCache(databaseName: db, maxBytes: 1000);
    expect(await again.clipIds(), ['a', 'c']);
  });

  test('a batch is all or nothing', () async {
    final c = WebQuestMediaCache(databaseName: db, maxBytes: 1000);
    await c.putClip('a', fixtureBytes(400));
    expect(
      await c.putClips([
        DynamicClipBytes('x', fixtureBytes(600)),
        DynamicClipBytes('y', fixtureBytes(600)),
      ]),
      isFalse,
    );
    expect(await c.clipIds(), ['a']);
    expect(
      await c.putClips([
        DynamicClipBytes('p', fixtureBytes(100)),
        DynamicClipBytes('q', fixtureBytes(100)),
      ]),
      isTrue,
    );
    expect(await c.clipIds(), ['a', 'p', 'q']);
  });

  test('an aborted write gives false and keeps earlier clips', () async {
    final ok = WebQuestMediaCache(databaseName: db);
    await ok.putClip('a', fixtureBytes(100));
    final failing = WebQuestMediaCache(
      databaseName: db,
      debugOnWrite: (t) => t.abort(),
    );
    expect(await failing.putClip('b', fixtureBytes(100)), isFalse);
    expect(await failing.clipIds(), ['a']);
    expect(await failing.readBytes('b'), isNull);
    expect(await WebQuestMediaCache(databaseName: db).clipIds(), ['a']);
  });

  test('remove, clear, a closed connection, argument errors', () async {
    final c = WebQuestMediaCache(databaseName: db);
    await c.putClip('a', fixtureBytes(100));
    await c.putClip('b', fixtureBytes(100));
    c.debugCloseConnection();
    expect(await c.readBytes('a'), isNotNull);
    await c.remove('a');
    await c.remove('missing');
    expect(await c.clipIds(), ['b']);
    await c.clear();
    expect(await c.usedBytes(), 0);
    await expectLater(
      c.putClip('x', fixtureBytes(10), extension: 'exe'),
      throwsArgumentError,
    );
  });

  test('a failed open falls back to memory, capped at 8 MiB', () async {
    final c = WebQuestMediaCache(databaseName: db, debugFailOpen: true);
    expect(await c.putClip('a', fixtureBytes(300)), isTrue);
    expect(await c.readBytes('a'), fixtureBytes(300));
    expect((await c.find('a'))!.path, isNull);
    expect(
      await c.putClip('huge', fixtureBytes(questMediaMemoryMaxBytes + 1)),
      isFalse,
    );
    expect(await c.clipIds(), ['a']);
    await c.remove('a');
    expect(await c.usedBytes(), 0);
  });

  test('createQuestMediaCache gives a QuestMediaCache', () {
    expect(createQuestMediaCache(), isA<QuestMediaCache>());
    expect(identical(createQuestMediaCache(), createQuestMediaCache()), isTrue);
  });
}
