import 'dart:typed_data';

import 'package:coqui_platform/coqui_platform.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';

void main() {
  late MemoryQuestMediaCache cache;
  setUp(() => cache = MemoryQuestMediaCache(maxBytes: 1000));

  test('put, find, readBytes, usedBytes, clipIds', () async {
    final b = fixtureBytes(300, tag: 7);
    expect(await cache.putClip('a', b, extension: 'm4a'), isTrue);
    final s = await cache.find('a');
    expect(s!.extension, 'm4a');
    expect(s.length, 300);
    expect(s.path, isNull);
    expect(await cache.readBytes('a'), b);
    expect(await cache.usedBytes(), 300);
    expect(await cache.clipIds(), ['a']);
    expect(await cache.find('missing'), isNull);
    expect(await cache.readBytes('missing'), isNull);
    expect(await cache.find(''), isNull);
  });

  test('remove and clear', () async {
    await cache.putClip('a', fixtureBytes(100));
    await cache.putClip('b', fixtureBytes(100));
    await cache.remove('a');
    await cache.remove('nope');
    expect(await cache.clipIds(), ['b']);
    await cache.clear();
    expect(await cache.usedBytes(), 0);
  });

  test('evicts least recently used; a read protects', () async {
    await cache.putClip('a', fixtureBytes(400));
    await cache.putClip('b', fixtureBytes(400));
    await cache.readBytes('a');
    await cache.putClip('c', fixtureBytes(400));
    expect(await cache.clipIds(), ['a', 'c']);
  });

  test('all or nothing', () async {
    await cache.putClip('a', fixtureBytes(400));
    final ok = await cache.putClips([
      DynamicClipBytes('x', fixtureBytes(600)),
      DynamicClipBytes('y', fixtureBytes(600)),
    ]);
    expect(ok, isFalse);
    expect(await cache.clipIds(), ['a']);
    expect(await cache.usedBytes(), 400);
  });

  test('a batch becomes most recent in list order', () async {
    await cache.putClip('old', fixtureBytes(100));
    await cache.putClips([
      DynamicClipBytes('p', fixtureBytes(100)),
      DynamicClipBytes('q', fixtureBytes(100)),
    ]);
    expect(await cache.clipIds(), ['old', 'p', 'q']);
  });

  test('replacing an id', () async {
    await cache.putClip('a', fixtureBytes(300, tag: 1));
    await cache.putClip('a', fixtureBytes(200, tag: 2));
    expect(await cache.usedBytes(), 200);
    expect((await cache.readBytes('a'))!.last, 2);
  });

  test('argument errors change nothing', () async {
    await cache.putClip('a', fixtureBytes(100));
    final bad = <List<DynamicClipBytes>>[
      [DynamicClipBytes('', fixtureBytes(10))],
      [DynamicClipBytes('x' * 101, fixtureBytes(10))],
      [DynamicClipBytes('ok', fixtureBytes(10), extension: 'exe')],
      [DynamicClipBytes('ok', Uint8List(0))],
      [
        DynamicClipBytes('d', fixtureBytes(10)),
        DynamicClipBytes('d', fixtureBytes(10)),
      ],
      [
        DynamicClipBytes('fine', fixtureBytes(10)),
        DynamicClipBytes('', fixtureBytes(10)),
      ],
    ];
    for (final b in bad) {
      await expectLater(cache.putClips(b), throwsArgumentError);
    }
    expect(await cache.clipIds(), ['a']);
  });

  test('parallel puts are serialized', () async {
    final results = await Future.wait([
      for (var i = 0; i < 10; i++) cache.putClip('c$i', fixtureBytes(300)),
    ]);
    expect(results, everyElement(isTrue));
    expect(await cache.clipIds(), ['c7', 'c8', 'c9']);
    expect(await cache.usedBytes(), 900);
  });

  test('default budget is the memory budget', () {
    expect(MemoryQuestMediaCache().maxBytes, questMediaMemoryMaxBytes);
  });

  test('versions rise on replacement, even after remove and clear', () async {
    await cache.putClip('a', fixtureBytes(100));
    final v1 = (await cache.find('a'))!.version;
    await cache.putClip('a', fixtureBytes(100, tag: 1));
    final v2 = (await cache.find('a'))!.version;
    expect(v2, greaterThan(v1));
    await cache.clear();
    await cache.putClip('a', fixtureBytes(100, tag: 2));
    final r = (await cache.readClip('a'))!;
    expect(r.clip.version, greaterThan(v2));
    expect(r.bytes.last, 2);
    expect(await cache.readClip('nope'), isNull);
  });

  test('an id starting with U+0000 is refused', () async {
    await cache.putClip('a', fixtureBytes(100));
    await expectLater(
      cache.putClip('\u0000tick', fixtureBytes(10)),
      throwsArgumentError,
    );
    expect(await cache.find('\u0000tick'), isNull);
    await cache.remove('\u0000tick');
    expect(await cache.clipIds(), ['a']);
  });

  test('returned bytes are a copy', () async {
    final src = fixtureBytes(100, tag: 9);
    await cache.putClip('a', src);
    src[0] = 1; // the caller's list is not the stored one
    final first = (await cache.readClip('a'))!.bytes;
    expect(first[0], 0xFF);
    first[0] = 2;
    expect((await cache.readBytes('a'))![0], 0xFF);
  });
}
