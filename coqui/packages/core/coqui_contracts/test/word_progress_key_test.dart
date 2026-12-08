import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// A pack that holds only [items]. Every other member is answered by
/// [noSuchMethod].
class _ItemsPack implements TownPack {
  _ItemsPack(this.items);

  @override
  final Map<String, TownItem> items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A store that implements only [ProgressStore].
class _PlainStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A store that also has the merge seam and records its calls.
class _MergeStore implements ProgressStore, WordKeyMergeStore {
  _MergeStore(this.result);

  final bool result;
  final List<(String, String)> calls = [];

  @override
  bool mergeWordKey(String from, String into) {
    calls.add((from, into));
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TownItem _item(String id, String lemma) =>
    TownItem(id: id, lemma: lemma, kind: ItemKind.word, level: CefrLevel.a1);

void main() {
  const samples = <String, String>{
    'cama': 'cama',
    '  Cama  ': 'cama',
    'buenos   días': 'buenos días',
    'buenos\t\n días': 'buenos días',
    'Papá': 'papá',
    '¿Cómo  estás?': '¿cómo estás?',
    '  ¿CÓMO ESTÁS?  ': '¿cómo estás?',
    '': '',
    '   ': '',
  };

  group('wordProgressKey', () {
    for (final e in samples.entries) {
      test('${e.key.replaceAll('\n', r'\n').replaceAll('\t', r'\t')} -> '
          '${e.value}', () {
        expect(wordProgressKey(e.key), e.value);
      });
    }

    test('accents stay: papa and papá are two words', () {
      expect(wordProgressKey('papa'), isNot(wordProgressKey('papá')));
    });

    test('addedWordKey equals wordProgressKey for every sample', () {
      for (final input in [...samples.keys, 'papa', 'Zapato']) {
        expect(addedWordKey(input), wordProgressKey(input), reason: input);
      }
    });
  });

  group('TownItem.progressKey', () {
    test('is the lemma through the rule, not the item id', () {
      final item = _item('item_bed', 'cama');
      expect(item.progressKey, 'cama');
      expect(item.progressKey, isNot('item_bed'));
    });

    test('lowercases and collapses spaces', () {
      expect(_item('item_x', 'Buenos  Días').progressKey, 'buenos días');
    });
  });

  group('TownPack.itemsForProgressKey', () {
    late TownPack pack;

    setUp(() {
      // Inserted in reverse id order to prove the result is sorted.
      final items = [
        _item('item_park_bench', 'banco'),
        _item('item_fort', 'fuerte'),
        _item('item_bed', 'cama'),
        _item('item_bank', 'banco'),
        _item('adj_strong', 'fuerte'),
      ];
      pack = _ItemsPack({for (final i in items) i.id: i});
    });

    List<String> ids(String key) => [
      for (final i in pack.itemsForProgressKey(key)) i.id,
    ];

    test('finds every item with that saved name, sorted by id', () {
      expect(ids('banco'), ['item_bank', 'item_park_bench']);
      expect(ids('fuerte'), ['adj_strong', 'item_fort']);
      expect(ids('cama'), ['item_bed']);
    });

    test('is empty for an unknown name', () {
      expect(ids('mesa'), isEmpty);
    });

    test('an item id finds nothing', () {
      expect(ids('item_bank'), isEmpty);
    });

    test('the key is compared exactly as given', () {
      expect(ids('Banco'), isEmpty);
    });

    test('the list is unmodifiable', () {
      final found = pack.itemsForProgressKey('banco');
      expect(() => found.add(_item('item_x', 'banco')), throwsUnsupportedError);
    });
  });

  group('WordKeyMerge', () {
    test('a plain store does not support it and throws', () {
      final ProgressStore store = _PlainStore();
      expect(store.supportsWordKeyMerge, isFalse);
      expect(
        () => store.mergeWordKey('item_bed', 'cama'),
        throwsUnsupportedError,
      );
    });

    test('a store with the seam gets the call and its value comes back', () {
      for (final result in [true, false]) {
        final merge = _MergeStore(result);
        final ProgressStore store = merge;
        expect(store.supportsWordKeyMerge, isTrue);
        expect(store.mergeWordKey('item_bed', 'cama'), result);
        expect(merge.calls, [('item_bed', 'cama')]);
      }
    });
  });
}
