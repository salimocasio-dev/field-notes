import 'dart:convert';

import 'package:app/src/dictionary.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real dictionary file', () {
    test('perro is a dog', () async {
      final meanings = await bundledDictionary(rootBundle).lookup('perro');
      expect(meanings, isNotEmpty);
      expect(meanings.first.headword, 'perro');
      expect(meanings.any((m) => m.meaning.contains('dog')), isTrue);
    });

    test('fue is ir and ser', () async {
      final meanings = await bundledDictionary(rootBundle).lookup('fue');
      expect(meanings.map((m) => m.headword).toSet(), {'ir', 'ser'});
    });

    test('a made-up word has no meaning', () async {
      expect(await bundledDictionary(rootBundle).lookup('zorplimbu'), isEmpty);
    });

    test('the most used words have their everyday meaning', () async {
      final dict = bundledDictionary(rootBundle);
      final de = await dict.lookup('de');
      expect(de.first.headword, 'de');
      expect(de.first.meaning, matches(RegExp(r'\bof\b')));
      final a = await dict.lookup('a');
      expect(a.first.headword, 'a');
      expect(a.first.meaning, matches(RegExp(r'\bto\b')));
      final que = await dict.lookup('que');
      expect(que.first.meaning, matches(RegExp(r'\bthat\b')));
      final su = await dict.lookup('su');
      expect(su.first.meaning, contains('his'));
      final es = await dict.lookup('es');
      expect(es.map((m) => m.headword), contains('ser'));
    });

    test('the header counts are within the plan', () async {
      final text = await rootBundle.loadString(dictionaryAsset);
      final headwords = RegExp(
        r'^# headwords (\d+) forms (\d+)$',
        multiLine: true,
      ).firstMatch(text);
      final bytes = RegExp(
        r'^# bytes (\d+)$',
        multiLine: true,
      ).firstMatch(text);
      expect(headwords, isNotNull);
      expect(bytes, isNotNull);
      expect(int.parse(headwords!.group(1)!), lessThanOrEqualTo(20000));
      final declared = int.parse(bytes!.group(1)!);
      expect(declared, utf8.encode(text).length);
      expect(declared, lessThanOrEqualTo(3000000));
    });
  });
}
