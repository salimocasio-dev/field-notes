@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

Directory _locateTownContentDir(String langCode) {
  var current = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final candidate = Directory(
      '${current.path}${Platform.pathSeparator}content'
      '${Platform.pathSeparator}town${Platform.pathSeparator}$langCode',
    );
    if (candidate.existsSync()) return candidate;
    final parent = current.parent;
    if (parent.path == current.path) break;
    current = parent;
  }
  throw StateError(
    'Could not locate content/town/$langCode from ${Directory.current.path}',
  );
}

TestPack _loadRealPack(String langCode, Language language) {
  final dir = _locateTownContentDir(langCode);

  Map<String, dynamic> readJson(String filename) {
    final file = File('${dir.path}${Platform.pathSeparator}$filename');
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }

  final itemsJson = readJson('items.json')['items'] as List<dynamic>;
  final items = <String, TownItem>{};
  for (final raw in itemsJson) {
    final item = TownItem.fromJson(Map<String, dynamic>.from(raw as Map));
    items[item.id] = item;
  }

  final rulesJson = readJson('dialogue_rules.json')['rules'] as List<dynamic>;
  final rules = <TownDialogueRule>[
    for (final raw in rulesJson)
      TownDialogueRule.fromJson(Map<String, dynamic>.from(raw as Map)),
  ];

  final numbersJson = readJson('numbers.json');
  final rawCountWords =
      numbersJson['countWords'] as Map<String, dynamic>? ?? {};
  final countWords = <int, Map<String, String>>{
    for (final entry in rawCountWords.entries)
      int.parse(entry.key): {
        for (final form in (entry.value as Map<String, dynamic>).entries)
          form.key: form.value as String,
      },
  };
  final rawDigitWords =
      numbersJson['digitWords'] as Map<String, dynamic>? ?? {};
  final digitWords = <String, String>{
    for (final entry in rawDigitWords.entries) entry.key: entry.value as String,
  };

  final rawSigns = readJson('signs.json');
  final signs = <String, String>{
    for (final entry in rawSigns.entries) entry.key: entry.value as String,
  };

  return TestPack(
    language: language,
    layout: esPack().layout,
    items: items,
    dialogueRules: rules,
    countWords: countWords,
    digitWords: digitWords,
    signs: signs,
  );
}

void main() {
  test('real ES pack: PR #635 regression (item_bed -> rule_need_tired_prompt) and count/measure rendering', () {
    final pack = _loadRealPack('es', Language.spanish);
    final selector = DialogueSelector(pack);

    final bed = pack.items['item_bed']!;
    final selected = selector.select(
      DialogueContext(
        event: 'prompt',
        speaker: 'duena',
        place: 'home',
        promptKind: TownPromptKind.listening,
        item: bed,
      ),
    );
    expect(selected?.id, 'rule_need_tired_prompt');
    expect(selected?.id, isNot('rule_need_bills_prompt'));

    final renderer = SlotRenderer(pack);
    final bread = pack.items['item_bread']!;
    final apple = pack.items['item_apple']!;
    final water = pack.items['item_water']!;

    expect(renderer.render('{count} {item}', item: bread, count: 1), 'un pan');
    expect(
      renderer.render('{count} {item}', item: bread, count: 2),
      'dos panes',
    );
    expect(
      renderer.render('{count} {item}', item: apple, count: 1),
      'una manzana',
    );
    expect(
      renderer.render('{count} {item}', item: apple, count: 3),
      'tres manzanas',
    );
    expect(
      renderer.render('{count} {item}', item: water, count: 1),
      'un vaso de agua',
    );

    final drinkOrder = selector.selectAndRender(
      DialogueContext(
        event: 'orderDrink',
        place: 'grocery_store',
        item: water,
        count: 1,
      ),
      applyCooldown: false,
    );
    expect(drinkOrder?.rule.id, 'rule_shop_drink_1_m');
    expect(drinkOrder?.renderedText, 'Dame un vaso de agua, por favor.');
  });

  test('real FR pack: fulfills request #542 for rule_order_count_1_5 across all 7 cases', () {
    final frLang = Language(
      code: 'fr',
      englishName: 'French',
      nativeName: 'Français',
      recognitionLocale: 'fr-FR',
      direction: LanguageDirection.ltr,
      script: 'Latn',
      partnerName: 'Camille',
      callAgentId: 'fr_agent',
      micWords: const {
        'ready': 'Prêt',
        'listening': 'Écoute',
        'thinking': 'Patiente',
        'theySpeak': 'Écoutez',
        'right': 'Bien',
        'notYet': 'Pas encore',
      },
      tabNames: const {
        'library': 'Bibliothèque',
        'words': 'Mots',
        'map': 'Carte',
        'speak': 'Parler',
        'me': 'Moi',
      },
    );
    final pack = _loadRealPack('fr', frLang);
    final selector = DialogueSelector(pack);

    String renderOrder(String itemId, int count) {
      final item = pack.items[itemId]!;
      final selection = selector.selectAndRender(
        DialogueContext(
          event: 'orderCount',
          place: 'corner_shop',
          speaker: 'epicier',
          item: item,
          count: count,
        ),
        applyCooldown: false,
      );
      expect(selection?.rule.id, 'rule_order_count_1_5');
      return selection!.renderedText;
    }

    expect(
      renderOrder('item_croissant', 1),
      "Je voudrais un croissant, s'il vous plaît.",
    );
    expect(
      renderOrder('item_croissant', 2),
      "Je voudrais deux croissants, s'il vous plaît.",
    );
    expect(
      renderOrder('item_apple', 1),
      "Je voudrais une pomme, s'il vous plaît.",
    );
    expect(
      renderOrder('item_apple', 3),
      "Je voudrais trois pommes, s'il vous plaît.",
    );
    expect(renderOrder('item_egg', 1), "Je voudrais un œuf, s'il vous plaît.");
    expect(
      renderOrder('item_egg', 5),
      "Je voudrais cinq œufs, s'il vous plaît.",
    );
    expect(
      renderOrder('item_cake', 2),
      "Je voudrais deux gâteaux, s'il vous plaît.",
    );
  });
}
