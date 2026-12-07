import 'dart:async';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

const _text = '''# coqui-dictionary 1
L\tcasa\thouse; home
L\tir\tto go
L\tser\tto be
L\tcomer\tto eat
L\tcomo\tlike; as
L\tcanción\tsong
L\tsí\tyes
L\tsi\tif
L\tñandú\trhea
L\tÓso\tfirst spelling
L\tóso\tsecond spelling
X\tfuture row kind
F\tfue\tir|ser
F\tcomo\tcomer|ser
F\tcasas\tcasa|casa
F\tcomó\tcomer
F\tármo\tir
F\tarmó\tser''';

const _casa = DictionaryMeaning(headword: 'casa', meaning: 'house; home');
const _ir = DictionaryMeaning(headword: 'ir', meaning: 'to go');
const _ser = DictionaryMeaning(headword: 'ser', meaning: 'to be');
const _como = DictionaryMeaning(headword: 'como', meaning: 'like; as');
const _comer = DictionaryMeaning(headword: 'comer', meaning: 'to eat');

void main() {
  group('lookup', () {
    final WordDictionary dictionary = OfflineDictionary.parse(_text);

    test('reports Spanish and returns an exact headword', () async {
      expect(dictionary.languageCode, 'es');
      expect(await dictionary.lookup('casa'), [_casa]);
    });

    test('returns two form headwords in file order', () async {
      expect(await dictionary.lookup('fue'), [_ir, _ser]);
    });

    test(
      'returns the exact headword first and caps the total at two',
      () async {
        expect(await dictionary.lookup('como'), [_como, _comer]);
      },
    );

    test('dedupes repeated form targets', () async {
      expect(await dictionary.lookup('casas'), [_casa]);
      final other = OfflineDictionary.parse('$_text\nF\tcasa\tcasa|ir');
      expect(await other.lookup('casa'), [_casa, _ir]);
    });

    test('trims and removes Unicode non-letters at both edges', () async {
      for (final word in [
        ' \t¿¡CASA!?… \n',
        '(«\'"casa"\'»).,;:',
        '“CASA”',
        '‘CASA’',
        '—CASA–',
        '🪁５#CASA٪٩🪁',
      ]) {
        expect(await dictionary.lookup(word), [_casa], reason: word);
      }
      expect(await dictionary.lookup('“ÑANDÚ”'), [
        const DictionaryMeaning(headword: 'ñandú', meaning: 'rhea'),
      ]);
    });

    test('falls back without accents when there is no exact match', () async {
      expect(await dictionary.lookup('cancion'), [
        const DictionaryMeaning(headword: 'canción', meaning: 'song'),
      ]);
      expect(await dictionary.lookup('si'), [
        const DictionaryMeaning(headword: 'si', meaning: 'if'),
      ]);
    });

    test('uses the first physical spelling, including forms', () async {
      expect(await dictionary.lookup('sì'), [
        const DictionaryMeaning(headword: 'sí', meaning: 'yes'),
      ]);
      expect(await dictionary.lookup('còmo'), [_como, _comer]);
      expect(await dictionary.lookup('armo'), [_ir]);
      expect(await dictionary.lookup('armó'), [_ser]);
    });

    test('preserves case and accents in the exact index', () async {
      expect(await dictionary.lookup('ÓSO'), [
        const DictionaryMeaning(headword: 'óso', meaning: 'second spelling'),
      ]);
      expect(await dictionary.lookup('oso'), [
        const DictionaryMeaning(headword: 'Óso', meaning: 'first spelling'),
      ]);
    });

    test('returns nothing for empty inputs and misses', () async {
      for (final word in ['', ' \t ', '—🪁42?!', 'avión']) {
        expect(await dictionary.lookup(word), isEmpty, reason: word);
      }
    });

    test('protects result lists from mutation', () async {
      final result = await dictionary.lookup('fue');
      expect(result.clear, throwsUnsupportedError);
      expect(await dictionary.lookup('fue'), [_ir, _ser]);
    });
  });

  group('parse', () {
    test(
      'skips comments and unknown row kinds; final LF is optional',
      () async {
        expect(await OfflineDictionary.parse(_text).lookup('armó'), [_ser]);
        expect(await OfflineDictionary.parse('$_text\n').lookup('armó'), [
          _ser,
        ]);
      },
    );

    test('a malformed known row invalidates all earlier rows', () async {
      for (final row in [
        'F',
        'F\tdas\tcasa\textra',
        'F\t \tcasa',
        'F\tdas\t',
        'F\tdas\tcasa|',
        'F\tdas\tcasa|missing',
        'F\tdas\tcasa|ir|ser',
        'F\tfue\tcasa',
        'L\tlate\tlate headword',
      ]) {
        final dictionary = OfflineDictionary.parse('$_text\n$row');
        expect(await dictionary.lookup('casa'), isEmpty, reason: row);
        expect(await dictionary.lookup('fue'), isEmpty, reason: row);
      }
      for (final row in [
        'L\tlate',
        'L\tlate\t ',
        'L\t\tmeaning',
        'L\tcasa\tx',
      ]) {
        final dictionary = OfflineDictionary.parse('L\tcasa\thouse\n$row');
        expect(await dictionary.lookup('casa'), isEmpty, reason: row);
      }
    });
  });

  group('load', () {
    for (final warmFirst in [false, true]) {
      test(
        'shares a pending read when ${warmFirst ? 'warm' : 'lookup'} starts it',
        () async {
          final text = Completer<String>();
          final reading = Completer<void>();
          var reads = 0;
          late final OfflineDictionary dictionary;
          late final Future<List<DictionaryMeaning>> reentrant;
          dictionary = OfflineDictionary.load(() {
            reads++;
            reentrant = dictionary.lookup('fue');
            reading.complete();
            return text.future;
          });
          expect(reads, 0);

          final first = warmFirst
              ? dictionary.warm()
              : dictionary.lookup('casa');
          var completed = 0;
          final lookup = dictionary.lookup('casa').then((result) {
            completed++;
            return result;
          });
          final warm = dictionary.warm().then((_) {
            completed++;
          });
          await reading.future;
          await Future<void>.delayed(Duration.zero);
          expect(reads, 1);
          expect(completed, 0);

          text.complete(_text);
          await first;
          await warm;
          expect(await lookup, [_casa]);
          expect(await reentrant, [_ir, _ser]);
          expect(await dictionary.lookup('casa'), [_casa]);
          expect(reads, 1);
        },
      );
    }

    for (final synchronous in [false, true]) {
      test(
        'caches ${synchronous ? 'a synchronous' : 'an asynchronous'} read failure',
        () async {
          var reads = 0;
          final dictionary = OfflineDictionary.load(() {
            reads++;
            if (synchronous) throw StateError('missing dictionary');
            return Future.error(StateError('missing dictionary'));
          });

          final first = dictionary.lookup('casa');
          await dictionary.warm();
          expect(await first, isEmpty);
          expect(await dictionary.lookup('casa'), isEmpty);
          expect(reads, 1);
        },
      );
    }

    test(
      'an empty lookup starts the read and invalid text is cached',
      () async {
        var reads = 0;
        final dictionary = OfflineDictionary.load(() async {
          reads++;
          return '$_text\nF\trota\tmissing';
        });

        expect(await dictionary.lookup(''), isEmpty);
        expect(reads, 1);
        expect(await dictionary.lookup('casa'), isEmpty);
        await dictionary.warm();
        expect(reads, 1);
      },
    );
  });
}
