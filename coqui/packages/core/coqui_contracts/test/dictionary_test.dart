import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

DictionaryMeaning meaning(String headword, String text) =>
    DictionaryMeaning(headword: headword, meaning: text);

class _FakeDictionary implements WordDictionary {
  _FakeDictionary(this.entries);

  final Map<String, List<DictionaryMeaning>> entries;

  @override
  String get languageCode => 'es';

  @override
  Future<List<DictionaryMeaning>> lookup(String word) async =>
      entries[word] ?? const [];
}

void main() {
  group('DictionaryMeaning', () {
    test('equal values are == with the same hashCode, not identical', () {
      final a = meaning('ir', 'to go');
      final b = meaning('ir', 'to go');
      expect(identical(a, b), isFalse);
      expect(a, equals(b));
      expect(a == b, isTrue);
      expect(a.hashCode, b.hashCode);
    });

    test('a different headword is not equal', () {
      expect(meaning('ir', 'to go'), isNot(equals(meaning('ser', 'to go'))));
    });

    test('a different meaning is not equal', () {
      expect(meaning('ir', 'to go'), isNot(equals(meaning('ir', 'to leave'))));
    });

    test('is not equal to an object of another type', () {
      final Object other = 'ir: to go';
      expect(meaning('ir', 'to go') == other, isFalse);
    });

    test('equal values collapse in a Set and match in lists', () {
      final a1 = meaning('ir', 'to go');
      final a2 = meaning('ir', 'to go');
      final b = meaning('ser', 'to be');
      final b2 = meaning('ser', 'to be');
      expect({a1, a2, b}.length, 2);
      expect([a1, b], equals([a2, b2]));
    });

    test('toString is exact', () {
      expect(
        meaning('ir', 'to go').toString(),
        'DictionaryMeaning(headword: ir, meaning: to go)',
      );
    });
  });

  group('WordDictionary', () {
    final dictionary = _FakeDictionary({
      'fue': [meaning('ir', 'to go'), meaning('ser', 'to be')],
    });

    test('lookup gives the meanings in order', () async {
      expect(await dictionary.lookup('fue'), [
        meaning('ir', 'to go'),
        meaning('ser', 'to be'),
      ]);
    });

    test('lookup of an unknown word completes with an empty list', () async {
      expect(await dictionary.lookup('xyz'), isEmpty);
    });

    test('languageCode is es', () {
      expect(dictionary.languageCode, 'es');
    });
  });
}
