@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _ItemsPack implements TownPack {
  _ItemsPack(this.items);

  @override
  final Map<String, TownItem> items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late TownPack pack;

  setUpAll(() {
    final file = File('../../../../content/town/es/items.json');
    expect(
      file.existsSync(),
      isTrue,
      reason:
          'content/town/es/items.json not found from the package dir '
          '(${Directory.current.path}); run tests from the package folder.',
    );
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final items = [
      for (final e in json['items'] as List<dynamic>)
        TownItem.fromJson(e as Map<String, dynamic>),
    ];
    pack = _ItemsPack({for (final i in items) i.id: i});
  });

  test('banco is item_bank and item_park_bench', () {
    expect(
      [for (final i in pack.itemsForProgressKey('banco')) i.id],
      ['item_bank', 'item_park_bench'],
    );
  });

  test('fuerte is adj_strong and item_fort', () {
    expect(
      [for (final i in pack.itemsForProgressKey('fuerte')) i.id],
      ['adj_strong', 'item_fort'],
    );
  });

  test('no item saved name equals any item id in the pack', () {
    final ids = pack.items.keys.toSet();
    for (final item in pack.items.values) {
      expect(ids.contains(item.progressKey), isFalse, reason: item.id);
    }
  });
}
