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

  test(
    'a read racing a bigger put of the same id keeps the new meta',
    () async {
      final c = WebQuestMediaCache(databaseName: db);
      await c.putClip('a', fixtureBytes(100));
      final bigger = fixtureBytes(250, tag: 5);
      await Future.wait([
        c.readBytes('a'),
        c.putClip('a', bigger, extension: 'm4a'),
      ]);
      final fresh = WebQuestMediaCache(databaseName: db);
      final s = (await fresh.find('a'))!;
      expect(s.length, 250);
      expect(s.extension, 'm4a');
      expect(await fresh.readBytes('a'), bigger);
    },
  );

  test('a find racing a remove cannot bring the clip back', () async {
    final c = WebQuestMediaCache(databaseName: db);
    await c.putClip('a', fixtureBytes(100));
    await Future.wait([c.find('a'), c.remove('a')]);
    final fresh = WebQuestMediaCache(databaseName: db);
    expect(await fresh.find('a'), isNull);
    expect(await fresh.usedBytes(), 0);
  });

  test('two instances on one database share one budget', () async {
    final a = WebQuestMediaCache(databaseName: db, maxBytes: 100);
    final b = WebQuestMediaCache(databaseName: db, maxBytes: 100);
    expect(await a.putClip('x', fixtureBytes(60)), isTrue);
    expect(await b.clipIds(), ['x']); // b is first used after a's put
    expect(await b.putClip('y', fixtureBytes(60)), isTrue);
    expect(await a.usedBytes(), lessThanOrEqualTo(100));
    expect(await b.usedBytes(), lessThanOrEqualTo(100));
    expect(await a.find('x'), isNull);
    expect(await a.clipIds(), ['y']);
    await a.putClip('z', fixtureBytes(30));
    expect((await b.find('z'))!.length, 30);
  });

  test('two instances put at once: the budget holds', () async {
    final a = WebQuestMediaCache(databaseName: db, maxBytes: 100);
    final b = WebQuestMediaCache(databaseName: db, maxBytes: 100);
    await Future.wait([
      a.putClip('p', fixtureBytes(60)),
      b.putClip('q', fixtureBytes(60)),
    ]);
    expect(await a.usedBytes(), lessThanOrEqualTo(100));
    expect(await b.clipIds(), hasLength(1));
  });

  test(
    'a synchronous throw after the writes were queued commits nothing',
    () async {
      final ok = WebQuestMediaCache(databaseName: db, maxBytes: 100);
      await ok.putClip('old', fixtureBytes(60));
      final failing = WebQuestMediaCache(
        databaseName: db,
        maxBytes: 100,
        debugOnWrite: (t) => throw StateError('boom'),
      );
      expect(await failing.putClip('new', fixtureBytes(60)), isFalse);
      final fresh = WebQuestMediaCache(databaseName: db, maxBytes: 100);
      expect(await fresh.clipIds(), ['old']);
      expect(await fresh.find('new'), isNull);
      expect(await fresh.readBytes('old'), fixtureBytes(60));
    },
  );

  test('a clip version rises on replacement and survives a reopen', () async {
    final c = WebQuestMediaCache(databaseName: db);
    await c.putClip('a', fixtureBytes(100, tag: 1));
    final v1 = (await c.find('a'))!.version;
    await c.putClip('a', fixtureBytes(100, tag: 2));
    final v2 = (await c.find('a'))!.version;
    expect(v2, greaterThan(v1));
    await c.remove(
      'a',
    ); // the highest tick is kept, so a new put still goes higher
    await c.putClip('a', fixtureBytes(100, tag: 3));
    final v3 = (await c.find('a'))!.version;
    expect(v3, greaterThan(v2));
    await c.clear();
    await c.putClip('a', fixtureBytes(100, tag: 4));
    final v4 = (await c.find('a'))!.version;
    expect(v4, greaterThan(v3));
    final d = WebQuestMediaCache(databaseName: db);
    final r = (await d.readClip('a'))!;
    expect(r.clip.version, v4);
    expect(r.bytes.last, 4);
  });

  test(
    'an id starting with U+0000 is refused and the tick record is safe',
    () async {
      final c = WebQuestMediaCache(databaseName: db);
      await c.putClip('a', fixtureBytes(100));
      await expectLater(
        c.putClip('\u0000tick', fixtureBytes(10)),
        throwsArgumentError,
      );
      expect(await c.find('\u0000tick'), isNull);
      expect(await c.readBytes('\u0000tick'), isNull);
      await c.remove('\u0000tick');
      expect(await c.clipIds(), ['a']);
      expect(await WebQuestMediaCache(databaseName: db).clipIds(), ['a']);
    },
  );

  test('createQuestMediaCache gives a QuestMediaCache', () {
    expect(createQuestMediaCache(), isA<QuestMediaCache>());
    expect(identical(createQuestMediaCache(), createQuestMediaCache()), isTrue);
  });
}
