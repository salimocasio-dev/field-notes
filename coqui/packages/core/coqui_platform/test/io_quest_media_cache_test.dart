@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/io/io_quest_media_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('qmc_test_'));
  tearDown(() {
    try {
      Process.runSync('chmod', ['-R', '755', root.path]);
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  IoQuestMediaCache make({int max = 1000}) =>
      IoQuestMediaCache(root, maxBytes: max);
  List<String> names() => [
    for (final e in root.listSync())
      if (e is File) e.uri.pathSegments.last,
  ]..sort();

  test('round trip; find path is inside the root with the extension', () async {
    final c = make();
    final b = fixtureBytes(300, tag: 3);
    expect(await c.putClip('hola', b, extension: 'm4a'), isTrue);
    final s = (await c.find('hola'))!;
    expect(s.path, endsWith('.m4a'));
    expect(s.path!.startsWith(root.path), isTrue);
    expect(s.extension, 'm4a');
    expect(File(s.path!).readAsBytesSync(), b);
    expect(await c.readBytes('hola'), b);
    expect(await c.find('nope'), isNull);
    expect(await c.find(''), isNull);
    expect(await c.usedBytes(), 300);
  });

  test('defaultQuestMediaDirectory uses the support folder', () async {
    final d = await defaultQuestMediaDirectory(
      supportDirectory: () async => Directory('/some/support'),
    );
    expect(d.path, '/some/support/coqui_quest_media');
    expect(d.path.startsWith(Directory.systemTemp.path), isFalse);
  });

  test('LRU byte eviction with touches deletes files', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(400));
    await c.putClip('b', fixtureBytes(400));
    await c.readBytes('a');
    await c.putClip('c', fixtureBytes(400));
    expect(await c.clipIds(), ['a', 'c']);
    expect(names().where((n) => n != 'index.json'), hasLength(2));
  });

  test('a batch too large changes nothing', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(400));
    final before = names();
    final ok = await c.putClips([
      DynamicClipBytes('x', fixtureBytes(600)),
      DynamicClipBytes('y', fixtureBytes(600)),
    ]);
    expect(ok, isFalse);
    expect(await c.clipIds(), ['a']);
    expect(names(), before);
  });

  test('replacing an id deletes its old file', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100, tag: 1));
    final first = (await c.find('a'))!.path!;
    await c.putClip('a', fixtureBytes(100, tag: 2));
    final second = (await c.find('a'))!.path!;
    expect(second, isNot(first));
    expect(File(first).existsSync(), isFalse);
    expect((await c.readBytes('a'))!.last, 2);
  });

  test('a new instance keeps contents and LRU order', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await c.putClip('b', fixtureBytes(100));
    await c.putClip('c', fixtureBytes(100));
    await c.readBytes('a');
    await c.usedBytes(); // the queued index write has run
    final d = make();
    expect(await d.clipIds(), ['b', 'c', 'a']);
    expect(await d.usedBytes(), 300);
    expect((await d.readBytes('b'))!.length, 100);
  });

  test('corrupt index: empty and the folder is cleaned', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    File('${root.path}/index.json').writeAsStringSync('{not json');
    final d = make();
    expect(await d.clipIds(), isEmpty);
    expect(names(), isEmpty);
  });

  test('a wrong-shaped index counts as corrupt', () async {
    File('${root.path}/stray.mp3').writeAsBytesSync([1, 2, 3]);
    File('${root.path}/index.json').writeAsStringSync(
      jsonEncode({
        'v': 1,
        'tick': 1,
        'clips': [
          {
            'id': 'a',
            'file': '../evil.mp3',
            'ext': 'mp3',
            'bytes': 3,
            'used': 1,
          },
        ],
      }),
    );
    expect(await make().clipIds(), isEmpty);
    expect(names(), isEmpty);
  });

  test('orphans and tmp files are removed at open', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    File('${root.path}/deadbeef-9.mp3').writeAsBytesSync([1]);
    File('${root.path}/61-1.mp3.123.tmp').writeAsBytesSync([1]);
    File('${root.path}/index.json.5.tmp').writeAsBytesSync([1]);
    final d = make();
    expect(await d.clipIds(), ['a']);
    expect(names(), hasLength(2)); // the clip and index.json
  });

  test('an entry whose file is missing is dropped', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await c.putClip('b', fixtureBytes(100));
    File((await c.find('a'))!.path!).deleteSync();
    final d = make();
    expect(await d.clipIds(), ['b']);
    expect(await d.usedBytes(), 100);
  });

  test('find drops an entry whose file vanished while open', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    File((await c.find('a'))!.path!).deleteSync();
    expect(await c.find('a'), isNull);
    expect(await c.clipIds(), isEmpty);
  });

  test('a failed write gives false and keeps earlier clips', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await c.usedBytes();
    final before = names();
    Process.runSync('chmod', ['555', root.path]);
    final ok = await c.putClip('b', fixtureBytes(100));
    Process.runSync('chmod', ['755', root.path]);
    expect(ok, isFalse);
    expect(await c.clipIds(), ['a']);
    expect(names(), before);
    expect(await c.readBytes('a'), isNotNull);
  });

  test('a lowered maxBytes evicts on reopen', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(300));
    await c.putClip('b', fixtureBytes(300));
    final d = make(max: 400);
    expect(await d.clipIds(), ['b']);
    expect(names().where((n) => n != 'index.json'), hasLength(1));
  });

  test('remove and clear', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await c.putClip('b', fixtureBytes(100));
    await c.remove('a');
    await c.remove('missing');
    expect(await c.clipIds(), ['b']);
    await c.clear();
    expect(await c.clipIds(), isEmpty);
    expect(names().where((n) => n != 'index.json'), isEmpty);
  });

  test('argument errors', () async {
    final c = make();
    await expectLater(
      c.putClip('x', fixtureBytes(10), extension: 'txt'),
      throwsArgumentError,
    );
    await expectLater(
      c.putClips([
        DynamicClipBytes('d', fixtureBytes(10)),
        DynamicClipBytes('d', fixtureBytes(10)),
      ]),
      throwsArgumentError,
    );
  });

  test('a failed resolve: null and false, then a retry works', () async {
    var fail = true;
    final c = IoQuestMediaCache.resolving(() async {
      if (fail) throw StateError('no plugin');
      return root;
    }, maxBytes: 1000);
    expect(await c.putClip('a', fixtureBytes(100)), isFalse);
    expect(await c.find('a'), isNull);
    expect(await c.readBytes('a'), isNull);
    fail = false;
    expect(await c.putClip('a', fixtureBytes(100)), isTrue);
    expect(await c.find('a'), isNotNull);
  });

  test(
    'a read racing a bigger put of the same id keeps the new entry',
    () async {
      final c = make();
      await c.putClip('a', fixtureBytes(100));
      final bigger = fixtureBytes(250, tag: 5);
      await Future.wait([
        c.readBytes('a'),
        c.putClip('a', bigger, extension: 'm4a'),
      ]);
      await c.usedBytes();
      final fresh = make();
      final s = (await fresh.find('a'))!;
      expect(s.length, 250);
      expect(s.extension, 'm4a');
      expect(await fresh.readBytes('a'), bigger);
    },
  );

  test('a find racing a remove cannot bring the clip back', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await Future.wait([c.find('a'), c.remove('a')]);
    await c.usedBytes();
    final fresh = make();
    expect(await fresh.find('a'), isNull);
    expect(await fresh.usedBytes(), 0);
    expect(names().where((n) => n != 'index.json'), isEmpty);
  });

  test('a find racing a clear cannot bring the clip back', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await Future.wait([c.find('a'), c.clear()]);
    await c.usedBytes();
    expect(await make().clipIds(), isEmpty);
  });

  test(
    'an index that cannot be read degrades without deleting, then recovers',
    () async {
      final c = make();
      await c.putClip('a', fixtureBytes(100));
      await c.putClip('b', fixtureBytes(100));
      await c.usedBytes();
      final idx = File('${root.path}/index.json');
      final saved = idx.readAsStringSync();
      idx.deleteSync();
      Directory(idx.path)
          .createSync(); // reading it as a file fails: not "not found"
      final clipFiles = names();
      final d = make();
      expect(await d.putClip('c', fixtureBytes(100)), isFalse);
      expect(await d.find('a'), isNull);
      expect(await d.readBytes('a'), isNull);
      expect(names(), clipFiles);
      Directory(idx.path).deleteSync();
      idx.writeAsStringSync(saved);
      expect(await d.clipIds(), ['a', 'b']);
      expect(await d.readBytes('a'), fixtureBytes(100));
    },
  );

  test('a missing index is empty and only orphans are removed', () async {
    File('${root.path}/ab-1.mp3').writeAsBytesSync([1]);
    expect(await make().clipIds(), isEmpty);
    expect(names(), isEmpty);
  });

  test(
    'invalid UTF-8 in the index is corruption: wiped and usable at once',
    () async {
      final c = make();
      await c.putClip('a', fixtureBytes(100));
      await c.usedBytes();
      File('${root.path}/index.json').writeAsBytesSync([0xFF, 0xFE]);
      final d = make();
      expect(await d.putClip('b', fixtureBytes(100)), isTrue);
      expect(await d.clipIds(), ['b']);
    },
  );

  test('a clip version rises on replacement and survives a reopen', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100, tag: 1));
    final v1 = (await c.find('a'))!.version;
    await c.putClip('b', fixtureBytes(100));
    await c.putClip('a', fixtureBytes(100, tag: 2));
    final v2 = (await c.find('a'))!.version;
    expect(v2, greaterThan(v1));
    await c.remove('a');
    await c.putClip('a', fixtureBytes(100, tag: 3));
    final v3 = (await c.find('a'))!.version;
    expect(v3, greaterThan(v2));
    await c.usedBytes();
    final d = make();
    expect((await d.find('a'))!.version, v3);
    expect((await d.readClip('a'))!.clip.version, v3);
    expect((await d.readClip('a'))!.bytes.last, 3);
  });

  test('an id starting with U+0000 is refused', () async {
    final c = make();
    await c.putClip('a', fixtureBytes(100));
    await expectLater(
      c.putClip('\u0000x', fixtureBytes(10)),
      throwsArgumentError,
    );
    expect(await c.find('\u0000x'), isNull);
    expect(await c.clipIds(), ['a']);
  });

  test('parallel puts are serialized', () async {
    final c = make();
    await Future.wait([
      for (var i = 0; i < 8; i++) c.putClip('c$i', fixtureBytes(300)),
    ]);
    expect(await c.clipIds(), ['c5', 'c6', 'c7']);
    expect(await c.usedBytes(), 900);
  });
}
