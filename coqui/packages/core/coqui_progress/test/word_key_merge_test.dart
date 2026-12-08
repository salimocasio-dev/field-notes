import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _from = 'item_bed';
const _into = 'cama';
const _now = 1772452800000;

MemoryKeyValueStore _savedWords(Map<String, Object?> words) =>
    MemoryKeyValueStore(
      key: PalabrasStore.storageKey,
      stored: jsonEncode({
        'palabras': words,
        'futureStoreField': [1, 2],
      }),
    );

ProgressStore _open(MemoryKeyValueStore kv) =>
    PalabrasStore(kv, SettableClock(_now));

Map<String, dynamic> _words(ProgressStore store) =>
    store.raw['palabras'] as Map<String, dynamic>;

void main() {
  test('moves an id-only raw record and uses both names exactly', () {
    const from = ' Item_Bed ';
    const into = ' CAMA ';
    const source = {
      'w': 'old label',
      'ear': {
        'etapa': 1,
        'extraSkillField': [7],
      },
      'agregada': 1,
      'earAgregada': 1,
      'futureWordField': {'status': true},
    };
    final kv = _savedWords({
      from: source,
      _into: {'w': _into},
    });
    final store = _open(kv);

    expect(store.supportsWordKeyMerge, isTrue);
    expect(store.mergeWordKey(_from, into), isFalse);
    expect(kv.writes, 0);
    expect(store.mergeWordKey(from, into), isTrue);
    expect(kv.writes, 1);
    final expected = {
      into: {...source, 'w': into},
      _into: {'w': _into},
    };
    expect(_words(store), expected);
    expect(_words(_open(kv)), expected);
    expect(store.raw['futureStoreField'], [1, 2]);
  });

  test('lemma-only, missing source, and same key are untouched', () async {
    final kv = _savedWords({
      _into: {
        'w': _into,
        'met': 1,
        'read': {'etapa': 3},
      },
    });
    final store = _open(kv);
    final before = store.export();
    final persisted = kv.read(PalabrasStore.storageKey);
    var events = 0;
    final subscription = store.changes.listen((_) => events++);
    addTearDown(subscription.cancel);

    expect(store.mergeWordKey(_from, _into), isFalse);
    expect(store.mergeWordKey(_into, _into), isFalse);
    expect(store.mergeWordKey(_from, 'absent'), isFalse);
    expect(store.export(), before);
    expect(kv.read(PalabrasStore.storageKey), persisted);
    expect(kv.writes, 0);
    await pumpEventQueue();
    expect(events, 0);
  });

  test('chooses each whole skill and keeps unknown word fields', () {
    const ear = {
      'etapa': 3,
      'bien': 1,
      'ultima': 10,
      'aciertos': [10],
      'gap': 1.25,
    };
    const mouth = {'etapa': 2, 'bien': 6, 'ultima': 10, 'due': 123.5};
    const read = {
      'etapa': '2',
      'bien': 3,
      'ultima': 50,
      'futureSkillField': 'read',
    };
    final kv = _savedWords({
      _from: {
        'w': _from,
        'primera': 75,
        'oida': 4,
        'ear': ear,
        'mouth': {'etapa': 2, 'bien': 5, 'ultima': 1000, 'fallos': 2},
        'read': read,
        'sourceOnly': [1, 2],
        'shared': {'from': 1},
      },
      _into: {
        'w': _into,
        'primera': 100,
        'oida': 6,
        'ear': {'etapa': 2, 'bien': 100, 'ultima': 100, 'losingField': true},
        'mouth': mouth,
        'read': {'etapa': 2, 'bien': 3, 'ultima': 40, 'losingField': true},
        'destinationOnly': null,
        'shared': {'into': 2},
      },
    });
    final store = _open(kv);

    expect(store.mergeWordKey(_from, _into), isTrue);
    expect(kv.writes, 1);
    final expected = {
      _into: {
        'w': _into,
        'primera': 75,
        'oida': 10,
        'ear': ear,
        'mouth': mouth,
        'read': read,
        'sourceOnly': [1, 2],
        'destinationOnly': null,
        'shared': {'into': 2},
      },
    };
    expect(_words(store), expected);
    expect(_words(_open(kv)), expected);
  });

  for (final skill in Skill.values) {
    test('${skill.name} keeps the destination on a numeric tie', () {
      final kv = _savedWords({
        _from: {
          'w': _from,
          skill.name: {'etapa': 'Infinity', 'bien': 'NaN', 'due': 40},
        },
        _into: {
          'w': _into,
          skill.name: {'etapa': 0, 'bien': 0, 'ultima': 0, 'due': 25},
        },
      });
      final store = _open(kv);

      expect(store.mergeWordKey(_from, _into), isTrue);
      expect(_words(store), {
        _into: {
          'w': _into,
          'primera': 0,
          'oida': 0,
          skill.name: {'etapa': 0, 'bien': 0, 'ultima': 0, 'due': 25},
        },
      });
    });
  }

  test('takes sole skill maps and never fills in absent fields or skills', () {
    final kv = _savedWords({
      _from: {
        'w': _from,
        'primera': 0,
        'ear': {'due': 40},
        'mouth': null,
      },
      _into: {'w': _into, 'primera': 8, 'oida': 5, 'ear': null, 'read': {}},
    });
    final store = _open(kv);

    expect(store.mergeWordKey(_from, _into), isTrue);
    expect(_words(store), {
      _into: {
        'w': _into,
        'primera': 8,
        'oida': 5,
        'ear': {'due': 40},
        'read': {},
      },
    });
  });

  const missing = <String, Object?>{};
  const met = {'met': 1, 'recheck': 0};
  const metRecheck = {'met': 'yes', 'recheck': 1};
  const unusedRecheck = {'met': 0, 'recheck': true};
  for (final (name, source, destination, expectedMet, expectedRecheck)
      in const [
        (
          'neither met ignores stray recheck',
          missing,
          unusedRecheck,
          false,
          false,
        ),
        ('only source met can keep recheck', metRecheck, missing, true, true),
        (
          'only destination met can keep recheck',
          missing,
          metRecheck,
          true,
          true,
        ),
        ('both met still need recheck', metRecheck, metRecheck, true, true),
        ('a passed source recheck clears it', met, metRecheck, true, false),
        (
          'a passed destination recheck clears it',
          metRecheck,
          met,
          true,
          false,
        ),
      ]) {
    test(name, () {
      final store = _open(
        _savedWords({
          _from: {'w': _from, ...source},
          _into: {'w': _into, ...destination},
        }),
      );

      expect(store.mergeWordKey(_from, _into), isTrue);
      expect(_words(store), {
        _into: {
          'w': _into,
          'primera': 0,
          'oida': 0,
          if (expectedMet) 'met': true,
          if (expectedRecheck) 'recheck': true,
        },
      });
    });
  }

  test(
    'folds two ids into banco with one save per merge and one row after reload',
    () {
      final kv = _savedWords({
        'item_bank': {
          'w': 'item_bank',
          'primera': 90,
          'oida': 3,
          'ear': {'etapa': 2},
        },
        'item_park_bench': {
          'w': 'item_park_bench',
          'primera': 60,
          'oida': 2,
          'mouth': {'etapa': 1},
        },
      });
      final store = _open(kv);

      expect(store.mergeWordKey('item_bank', 'banco'), isTrue);
      expect(kv.writes, 1);
      expect(store.mergeWordKey('item_park_bench', 'banco'), isTrue);
      expect(kv.writes, 2);

      final reloaded = _open(kv);
      expect(_words(reloaded).keys, ['banco']);
      final banco = reloaded.words.single;
      expect(banco.w, 'banco');
      expect(banco.primera, 60);
      expect(banco.oida, 5);
      expect(banco.ear.etapa, 2);
      expect(banco.mouth.etapa, 1);
      expect(banco.read, isNull);
      expect(reloaded.mergeWordKey('item_bank', 'banco'), isFalse);
      expect(reloaded.mergeWordKey('item_park_bench', 'banco'), isFalse);
      expect(kv.writes, 2);
    },
  );

  test('an added-only destination cannot delete the merged record', () {
    final store = _open(_savedWords({}));
    store.answer(_from, Skill.mouth, ok: true);
    final mouth = store.word(_from)!.mouth.toJson();
    store.addAddedWord(AddedWord(word: _into, addedAt: _now));

    expect(store.mergeWordKey(_from, _into), isTrue);
    expect(_words(store)[_into], isNot(contains('agregada')));
    expect(store.removeAddedWord(_into), isTrue);
    expect(store.word(_into)!.mouth.toJson(), mouth);
    expect(store.word(_into)!.ear.isUntouched, isTrue);
  });

  for (final sourceWins in [true, false]) {
    test(
      'removal protects ear when the ${sourceWins ? 'source' : 'destination'} wins',
      () {
        final store = _open(
          _savedWords({
            _from: {
              'w': _from,
              'ear': {'etapa': sourceWins ? 2 : 1, 'due': 500},
            },
            _into: {'w': _into, 'oida': 0},
          }),
        );
        store.addAddedWord(AddedWord(word: _into, addedAt: _now));
        final selected = store.word(sourceWins ? _from : _into)!.ear.toJson();
        expect(_words(store)[_into], containsPair('earAgregada', 1));

        expect(store.mergeWordKey(_from, _into), isTrue);
        expect(_words(store)[_into], isNot(contains('earAgregada')));
        expect(store.removeAddedWord(_into), isTrue);
        expect(store.word(_into)!.ear.toJson(), selected);
      },
    );
  }

  for (final alsoAdded in [false, true]) {
    test('keeps a graded added ear after merging (both added: $alsoAdded)', () {
      final store = _open(_savedWords({}));
      if (alsoAdded) {
        store.addAddedWord(AddedWord(word: _from, addedAt: _now));
      } else {
        store.answer(_from, Skill.mouth, ok: true);
      }
      store.addAddedWord(AddedWord(word: _into, addedAt: _now));
      store.answer(_into, Skill.ear, ok: true);
      final earned = store.word(_into)!.ear.toJson();

      expect(store.mergeWordKey(_from, _into), isTrue);
      expect(store.removeAddedWord(_into), isTrue);
      expect(store.word(_into)!.ear.toJson(), earned);
    });
  }

  test('a selected ear-only marker still clears a purely synthetic ear', () {
    final store = _open(
      _savedWords({
        _from: {
          'w': _from,
          'read': {'etapa': 2},
        },
        _into: {'w': _into, 'oida': 0},
      }),
    );
    store.addAddedWord(AddedWord(word: _into, addedAt: _now));

    expect(store.mergeWordKey(_from, _into), isTrue);
    expect(_words(store)[_into], containsPair('earAgregada', 1));
    expect(store.removeAddedWord(_into), isTrue);
    expect(store.word(_into)!.ear.isUntouched, isTrue);
    expect(store.word(_into)!.read!.etapa, 2);
  });

  test('two added-only records remain removable as one added word', () {
    final store = _open(
      _savedWords({
        _from: {
          'w': _from,
          'agregada': 1,
          'oida': 0,
          'ear': {'etapa': 1},
        },
      }),
    );
    store.addAddedWord(AddedWord(word: _into, addedAt: _now));

    expect(store.mergeWordKey(_from, _into), isTrue);
    expect(_words(store)[_into], containsPair('agregada', 1));
    expect(store.removeAddedWord(_into), isTrue);
    expect(store.words, isEmpty);
  });
}
