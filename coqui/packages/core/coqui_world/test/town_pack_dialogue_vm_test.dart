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

  test('real AR pack: fulfills request #543 for Arabic 1-5 count morphology, measureGender, and all ar rules', () {
    final arLang = Language(
      code: 'ar-XA',
      englishName: 'Arabic',
      nativeName: 'العربية',
      recognitionLocale: 'ar-SA',
      direction: LanguageDirection.rtl,
      script: 'Arab',
      partnerName: 'أبو كريم',
      callAgentId: 'town_ar_proof_pack_unassigned',
      micWords: const {
        'ready': 'اضغط وتكلم',
        'listening': 'أستمع إليك',
        'thinking': 'لحظة واحدة',
        'theySpeak': 'استمع',
        'right': 'ممتاز!',
        'notYet': 'مرة أخرى',
      },
      tabNames: const {
        'library': 'المكتبة',
        'words': 'الكلمات',
        'map': 'الخريطة',
        'speak': 'تكلم',
        'me': 'أنا',
      },
      a11yWords: const {
        'close': 'إغلاق',
        'repeat': 'إعادة',
        'quietMode': 'الوضع الهادئ',
        'map': 'خريطة المدينة',
      },
    );
    final pack = _loadRealPack('ar', arLang);
    final selector = DialogueSelector(pack);
    final renderer = SlotRenderer(pack);

    DialogueSelection selectOrder(String itemId, int count) {
      final item = pack.items[itemId]!;
      final selection = selector.selectAndRender(
        DialogueContext(
          event: 'orderCount',
          place: 'corner_shop',
          speaker: 'baqqal',
          item: item,
          count: count,
        ),
        applyCooldown: false,
      );
      expect(selection, isNotNull);
      return selection!;
    }

    // Countable feminine items (1..5)
    final feminineExpectations = <String, List<String>>{
      'item_apple': [
        'أريد تفاحة من فضلك.',
        'أريد تفاحتين من فضلك.',
        'أريد ثلاث تفاحات من فضلك.',
        'أريد أربع تفاحات من فضلك.',
        'أريد خمس تفاحات من فضلك.',
      ],
      'item_orange': [
        'أريد برتقالة من فضلك.',
        'أريد برتقالتين من فضلك.',
        'أريد ثلاث برتقالات من فضلك.',
        'أريد أربع برتقالات من فضلك.',
        'أريد خمس برتقالات من فضلك.',
      ],
      'item_egg': [
        'أريد بيضة من فضلك.',
        'أريد بيضتين من فضلك.',
        'أريد ثلاث بيضات من فضلك.',
        'أريد أربع بيضات من فضلك.',
        'أريد خمس بيضات من فضلك.',
      ],
      'item_banana': [
        'أريد موزة من فضلك.',
        'أريد موزتين من فضلك.',
        'أريد ثلاث موزات من فضلك.',
        'أريد أربع موزات من فضلك.',
        'أريد خمس موزات من فضلك.',
      ],
    };

    // Countable masculine items (1..5)
    final masculineExpectations = <String, List<String>>{
      'item_loaf': [
        'أريد رغيف من فضلك.',
        'أريد رغيفين من فضلك.',
        'أريد ثلاثة أرغفة من فضلك.',
        'أريد أربعة أرغفة من فضلك.',
        'أريد خمسة أرغفة من فضلك.',
      ],
      'item_cup': [
        'أريد كوب من فضلك.',
        'أريد كوبين من فضلك.',
        'أريد ثلاثة أكواب من فضلك.',
        'أريد أربعة أكواب من فضلك.',
        'أريد خمسة أكواب من فضلك.',
      ],
    };

    for (final entry in {
      ...feminineExpectations,
      ...masculineExpectations,
    }.entries) {
      for (var count = 1; count <= 5; count++) {
        final sel = selectOrder(entry.key, count);
        final expectedRule = count == 1
            ? 'rule_order_singular_1'
            : (count == 2 ? 'rule_order_dual_2' : 'rule_order_plural_3_5');
        expect(sel.rule.id, expectedRule);
        expect(sel.renderedText, entry.value[count - 1]);
      }
    }

    // Standalone 1 & 2 rendering
    final apple = pack.items['item_apple']!;
    final loaf = pack.items['item_loaf']!;
    expect(
      renderer.render('{item:singular} {count}', item: apple, count: 1),
      'تفاحة واحدة',
    );
    expect(
      renderer.render('{item:singular} {count}', item: loaf, count: 1),
      'رغيف واحد',
    );
    expect(renderer.render('{item}', item: apple, count: 2), 'تفاحتان');
    expect(renderer.render('{item}', item: loaf, count: 2), 'رغيفان');

    // rule_order_measure_1 and counted measure rendering (1..5)
    final measureExpectations = <String, ({String rule1, List<String> counts})>{
      'item_water': (
        rule1: 'أريد زجاجة ماء من فضلك.',
        counts: [
          'زجاجة ماء واحدة',
          'زجاجتا ماء',
          'ثلاث زجاجات ماء',
          'أربع زجاجات ماء',
          'خمس زجاجات ماء',
        ],
      ),
      'item_milk': (
        rule1: 'أريد علبة حليب من فضلك.',
        counts: [
          'علبة حليب واحدة',
          'علبتا حليب',
          'ثلاث علب حليب',
          'أربع علب حليب',
          'خمس علب حليب',
        ],
      ),
      'item_cheese': (
        rule1: 'أريد قطعة جبن من فضلك.',
        counts: [
          'قطعة جبن واحدة',
          'قطعتا جبن',
          'ثلاث قطع جبن',
          'أربع قطع جبن',
          'خمس قطع جبن',
        ],
      ),
      'item_oil': (
        rule1: 'أريد زجاجة زيت من فضلك.',
        counts: [
          'زجاجة زيت واحدة',
          'زجاجتا زيت',
          'ثلاث زجاجات زيت',
          'أربع زجاجات زيت',
          'خمس زجاجات زيت',
        ],
      ),
      'item_coffee': (
        rule1: 'أريد فنجان قهوة من فضلك.',
        counts: [
          'فنجان قهوة واحد',
          'فنجانا قهوة',
          'ثلاثة فناجين قهوة',
          'أربعة فناجين قهوة',
          'خمسة فناجين قهوة',
        ],
      ),
      'item_bread': (
        rule1: 'أريد رغيف خبز من فضلك.',
        counts: [
          'رغيف خبز واحد',
          'رغيفا خبز',
          'ثلاثة أرغفة خبز',
          'أربعة أرغفة خبز',
          'خمسة أرغفة خبز',
        ],
      ),
      'item_tea': (
        rule1: 'أريد كوب شاي من فضلك.',
        counts: [
          'كوب شاي واحد',
          'كوبا شاي',
          'ثلاثة أكواب شاي',
          'أربعة أكواب شاي',
          'خمسة أكواب شاي',
        ],
      ),
      'item_rice': (
        rule1: 'أريد كيس أرز من فضلك.',
        counts: [
          'كيس أرز واحد',
          'كيسا أرز',
          'ثلاثة أكياس أرز',
          'أربعة أكياس أرز',
          'خمسة أكياس أرز',
        ],
      ),
    };

    for (final entry in measureExpectations.entries) {
      final item = pack.items[entry.key]!;
      final m1 = selector.selectAndRender(
        DialogueContext(
          event: 'orderMeasure',
          place: 'corner_shop',
          speaker: 'baqqal',
          item: item,
          count: 1,
        ),
        applyCooldown: false,
      );
      expect(m1?.rule.id, 'rule_order_measure_1');
      expect(m1?.renderedText, entry.value.rule1);

      expect(
        renderer.render('{item} {count}', item: item, count: 1),
        entry.value.counts[0],
      );
      expect(
        renderer.render('{item}', item: item, count: 2),
        entry.value.counts[1],
      );
      for (var count = 3; count <= 5; count++) {
        expect(
          renderer.render('{count} {item}', item: item, count: count),
          entry.value.counts[count - 1],
        );
      }
    }

    // Exercise the other real content/town/ar rules
    final water = pack.items['item_water']!;
    final bed = pack.items['item_bed']!;

    final tapObject = selector.selectAndRender(
      DialogueContext(event: 'tap_object', item: apple),
      applyCooldown: false,
    );
    expect(tapObject?.rule.id, 'rule_tap_object');
    expect(tapObject?.renderedText, 'التفاحة');

    final promptCountable = selector.selectAndRender(
      DialogueContext(
        event: 'prompt',
        place: 'corner_shop',
        speaker: 'baqqal',
        item: apple,
      ),
      applyCooldown: false,
    );
    expect(promptCountable?.rule.id, 'rule_prompt_shop_countable');
    expect(promptCountable?.renderedText, 'هل تريد التفاحة اليوم؟');

    final promptMeasurable = selector.selectAndRender(
      DialogueContext(
        event: 'prompt',
        place: 'corner_shop',
        speaker: 'baqqal',
        item: water,
      ),
      applyCooldown: false,
    );
    expect(promptMeasurable?.rule.id, 'rule_prompt_shop_measurable');
    expect(promptMeasurable?.renderedText, 'هل تحتاج زجاجة ماء اليوم؟');

    final promptHome = selector.selectAndRender(
      DialogueContext(event: 'prompt', place: 'home', item: bed),
      applyCooldown: false,
    );
    expect(promptHome?.rule.id, 'rule_prompt_home');
    expect(promptHome?.renderedText, 'انظر إلى السرير في البيت.');

    final speechAccepted = selector.selectAndRender(
      DialogueContext(
        event: 'speech_accepted',
        place: 'corner_shop',
        speaker: 'baqqal',
        item: apple,
      ),
      applyCooldown: false,
    );
    expect(speechAccepted?.rule.id, 'rule_speech_accepted');
    expect(speechAccepted?.renderedText, 'ممتاز! تفضل التفاحة.');

    final speechWrong = selector.selectAndRender(
      DialogueContext(
        event: 'wrong_item',
        place: 'corner_shop',
        speaker: 'baqqal',
        item: apple,
      ),
      applyCooldown: false,
    );
    expect(speechWrong?.rule.id, 'rule_speech_wrong_item');
    expect(speechWrong?.renderedText, 'عفواً، التفاحة؟ هل تريد شيئاً آخر؟');

    final speechMissed = selector.selectAndRender(
      DialogueContext(
        event: 'speech_missed',
        place: 'corner_shop',
        speaker: 'baqqal',
        item: apple,
      ),
      applyCooldown: false,
    );
    expect(speechMissed?.rule.id, 'rule_speech_missed');
    expect(speechMissed?.renderedText, 'حسناً، سأعطيك التفاحة.');

    final greetMorning = selector.selectAndRender(
      DialogueContext(
        event: 'greet',
        place: 'corner_shop',
        speaker: 'baqqal',
        timeBlock: TownTimeBlock.morning,
      ),
      applyCooldown: false,
    );
    expect(greetMorning?.rule.id, 'rule_greet_baqqal_morning');
    expect(greetMorning?.renderedText, 'صباح الخير! ماذا تحتاج هذا الصباح؟');
  });
}
