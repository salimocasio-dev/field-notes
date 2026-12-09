// Old Town progress saved under item ids (`item_bed`) becomes the word itself
// (`cama`) when the Town starts (docs/proyecto/40-word-names-and-backup.md,
// part 1): the real Town packs, the real progress store, the Palabras tab.
import 'dart:convert';

import 'package:app/src/app.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

Map<String, Object?> _skill({required int etapa, int due = 0}) => {
  'etapa': etapa,
  'paso': 1,
  'seguidas': 0,
  'fallos': 0,
  'gap': 1,
  'due': due,
  'aciertos': <int>[],
  'ultima': 0,
  'aparcada': 0,
  'marca': 0,
  'n': 1,
  'bien': 1,
};

Map<String, Object?> _word(
  String w, {
  required int earEtapa,
  int mouthEtapa = 0,
  int oida = 1,
  int? primera,
  bool met = false,
}) => {
  'w': w,
  'primera': primera ?? seedNow - 86400000,
  'oida': oida,
  'ear': _skill(etapa: earEtapa, due: seedNow + 86400000),
  'mouth': _skill(etapa: mouthEtapa, due: seedNow + 86400000),
  'met': ?(met ? true : null),
};

Map<String, String> _storage(String code, Map<String, Object?> palabras) => {
  PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': code}),
  PalabrasStore.storageKeyFor(code): jsonEncode({
    'palabras': palabras,
    'dias': <String, Object?>{},
    'cuentos': <String, Object?>{},
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
    'minutos': 0,
    'v': 1,
  }),
};

Map<String, dynamic> _storedPalabras(TestApp app, String code) {
  final raw = app.storedFor(code)!;
  return (jsonDecode(raw) as Map<String, dynamic>)['palabras']
      as Map<String, dynamic>;
}

int _etapa(Map<String, dynamic> record, String skill) =>
    (record[skill] as Map<String, dynamic>)['etapa'] as int;

bool _on(Finder finder) => finder.evaluate().isNotEmpty;

Future<void> _townReady(TestApp app) async {
  await app.until(() => _on(find.byKey(TownHostKeys.screen)), what: 'the Town');
  await app.settle(rounds: 5);
}

Future<void> _start(TestApp app, Map<String, String> storage) async {
  await app.open(initialStorage: storage, parts: false);
  await app.settle(rounds: 5);
  await _townReady(app);
}

Future<void> _openWords(TestApp app) async {
  await app.openTab('words');
  await app.until(() => _on(findShellTab('words')), what: 'the tab words');
  await app.settle(rounds: 5);
}

Finder _text(String word) => find.textContaining(word, skipOffstage: false);

/// A pack that holds nothing but items, for the unit test.
class _ItemsPack implements TownPack {
  _ItemsPack(this.items);

  @override
  final Map<String, TownItem> items;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

TownItem _item(String id, String lemma) =>
    TownItem(id: id, lemma: lemma, kind: ItemKind.word, level: CefrLevel.a1);

void main() {
  testWidgets('es: item_bed and cama become one cama record', (tester) async {
    final app = TestApp(tester);
    await _start(
      app,
      _storage('es', {
        'item_bed': _word(
          'item_bed',
          earEtapa: 3,
          oida: 2,
          primera: seedNow - 5 * 86400000,
          met: true,
        ),
        'cama': _word(
          'cama',
          earEtapa: 1,
          mouthEtapa: 2,
          oida: 1,
          primera: seedNow - 86400000,
        ),
      }),
    );

    final palabras = _storedPalabras(app, 'es');
    expect(palabras.containsKey('item_bed'), isFalse);
    final cama = palabras['cama'] as Map<String, dynamic>;
    expect(cama['w'], 'cama');
    expect(_etapa(cama, 'ear'), 3);
    expect(_etapa(cama, 'mouth'), 2);
    expect(cama['oida'], 3);
    expect(cama['primera'], seedNow - 5 * 86400000);
    expect(cama['met'], isTrue);
    expect(palabras.keys.where((k) => k == 'cama'), hasLength(1));

    await _openWords(app);
    expect(_text('cama'), findsWidgets);
    expect(_text('item_bed'), findsNothing);
  });

  testWidgets('es: item_bank and item_park_bench fold into one banco', (
    tester,
  ) async {
    final app = TestApp(tester);
    await _start(
      app,
      _storage('es', {
        'item_bank': _word('item_bank', earEtapa: 2),
        'item_park_bench': _word('item_park_bench', earEtapa: 4),
      }),
    );

    final palabras = _storedPalabras(app, 'es');
    expect(palabras.containsKey('item_bank'), isFalse);
    expect(palabras.containsKey('item_park_bench'), isFalse);
    final banco = palabras['banco'] as Map<String, dynamic>;
    expect(banco['w'], 'banco');
    expect(_etapa(banco, 'ear'), 4);
    expect(banco['oida'], 2);

    await _openWords(app);
    expect(_text('banco'), findsWidgets);
    expect(_text('item_'), findsNothing);
  });

  testWidgets('fr: records under item ids move onto their lemmas', (
    tester,
  ) async {
    final app = TestApp(tester);
    await _start(
      app,
      _storage('fr', {
        'item_bread': _word('item_bread', earEtapa: 2),
        'item_apple': _word('item_apple', earEtapa: 3),
      }),
    );

    final palabras = _storedPalabras(app, 'fr');
    expect(palabras.keys.toSet(), {'pain', 'pomme'});
    expect((palabras['pain'] as Map<String, dynamic>)['w'], 'pain');
    expect((palabras['pomme'] as Map<String, dynamic>)['w'], 'pomme');
    expect(_etapa(palabras['pain'] as Map<String, dynamic>, 'ear'), 2);
    expect(_etapa(palabras['pomme'] as Map<String, dynamic>, 'ear'), 3);

    await _openWords(app);
    expect(_text('pain'), findsWidgets);
    expect(_text('pomme'), findsWidgets);
    expect(_text('item_'), findsNothing);
  });

  testWidgets('a second start changes nothing', (tester) async {
    final first = TestApp(tester);
    await _start(
      first,
      _storage('es', {
        'item_bed': _word('item_bed', earEtapa: 3, oida: 2, met: true),
        'cama': _word('cama', earEtapa: 1, mouthEtapa: 2),
      }),
    );
    final afterFirst = first.storedFor('es')!;
    final merged = _storedPalabras(first, 'es');
    expect(merged.containsKey('item_bed'), isFalse);

    await tester.pumpWidget(const SizedBox());
    final second = TestApp(tester);
    await _start(second, {
      PalabrasStore.sharedStorageKey: first.sharedStored!,
      PalabrasStore.storageKeyFor('es'): afterFirst,
    });
    expect(_storedPalabras(second, 'es'), equals(merged));
  });

  testWidgets('es: papa and papá stay two words', (tester) async {
    final app = TestApp(tester);
    await _start(
      app,
      _storage('es', {
        'item_potato': _word('item_potato', earEtapa: 2),
        'item_dad': _word('item_dad', earEtapa: 3),
      }),
    );

    final palabras = _storedPalabras(app, 'es');
    expect(palabras.keys.toSet(), {'papa', 'papá'});
    expect(_etapa(palabras['papa'] as Map<String, dynamic>, 'ear'), 2);
    expect(_etapa(palabras['papá'] as Map<String, dynamic>, 'ear'), 3);

    await _openWords(app);
    expect(_text('papa'), findsWidgets);
    expect(_text('papá'), findsWidgets);
    expect(_text('item_'), findsNothing);
  });

  test('a store without word-key merge is left alone', () {
    final store = FakeProgressStore();
    expect(store.supportsWordKeyMerge, isFalse);
    store.put(WordRecord(w: 'item_bed', primera: 1));

    final moved = mergeTownItemIdWords(
      _ItemsPack({'item_bed': _item('item_bed', 'cama')}),
      store,
    );

    expect(moved, 0);
    expect(store.word('item_bed'), isNotNull);
    expect(store.word('cama'), isNull);
  });
}
