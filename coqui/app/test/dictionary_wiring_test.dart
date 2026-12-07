import 'dart:convert';
import 'dart:typed_data';

import 'package:app/src/dictionary.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:flutter/services.dart' show AssetBundle;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

const _file = 'L\tperro\tdog\nL\tir\tto go\nL\tser\tto be\nF\tfue\tir|ser\n';

/// A bundle that records every key it is asked for.
class _Bundle extends AssetBundle {
  _Bundle({this.fails = false});

  final bool fails;
  final List<String> reads = [];
  final List<bool> caches = [];

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads.add(key);
    caches.add(cache);
    if (fails) throw StateError('no such asset');
    return _file;
  }

  @override
  Future<ByteData> load(String key) async {
    reads.add(key);
    if (fails) throw StateError('no such asset');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(_file)));
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) async => parser(await loadString(key));
}

void main() {
  group('bundledDictionary', () {
    test('reads the one asset, once, only when first used', () async {
      final bundle = _Bundle();
      final dictionary = bundledDictionary(bundle);
      expect(bundle.reads, isEmpty);

      final fue = await dictionary.lookup('fue');
      expect(fue.map((m) => m.headword), ['ir', 'ser']);
      expect(bundle.reads, ['assets/dictionary/es-en.tsv']);
      expect(bundle.caches, [false]);

      await dictionary.lookup('perro');
      expect(bundle.reads, hasLength(1));
    });

    test('a bundle that throws gives no meanings and no error', () async {
      final dictionary = bundledDictionary(_Bundle(fails: true));
      expect(await dictionary.lookup('perro'), isEmpty);
    });
  });

  group('CoquiApp dictionary', () {
    testWidgets('the shell warms it after the first frame and shares it', (
      tester,
    ) async {
      var reads = 0;
      final dictionary = OfflineDictionary.load(() async {
        reads++;
        return 'L\tperro\tdog\n';
      });
      final app = TestApp(tester)..dictionary = dictionary;
      await app.open(stored: seed('curso'));

      expect(reads, 1);
      expect(app.services.dictionary, same(dictionary));
    });

    testWidgets('with no dictionary, Services has none', (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      expect(app.services.dictionary, isNull);
    });
  });
}
