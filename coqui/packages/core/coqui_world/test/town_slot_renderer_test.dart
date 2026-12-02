import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  group('SlotRenderer Spanish agreement, measures, articles & verbs', () {
    late TownItem bread;
    late TownItem apple;
    late TownItem water;
    late TownItem coffee;
    late TownItem verbEstar;
    late TestPack pack;
    late SlotRenderer renderer;

    setUp(() {
      bread = tItem(
        'item_bread',
        lemma: 'pan',
        tags: const {'colmado', 'countable'},
        forms: const {
          'singular': 'pan',
          'plural': 'panes',
          'gender': 'm',
          'article': 'el',
        },
      );
      apple = tItem(
        'item_apple',
        lemma: 'manzana',
        tags: const {'colmado', 'countable'},
        forms: const {
          'singular': 'manzana',
          'plural': 'manzanas',
          'gender': 'f',
          'article': 'la',
        },
      );
      water = tItem(
        'item_water',
        lemma: 'agua',
        tags: const {'drink', 'colmado', 'measurable', 'measure_m'},
        forms: const {
          'singular': 'agua',
          'plural': 'aguas',
          'gender': 'f',
          'article': 'el',
          'measureWord': 'vaso de agua',
          'measurePlural': 'vasos de agua',
          'copula_sg': 'está',
          'copula_pl': 'están',
        },
      );
      coffee = tItem(
        'item_coffee',
        lemma: 'café',
        tags: const {'drink', 'colmado', 'measurable', 'measure_f'},
        forms: const {
          'singular': 'café',
          'plural': 'cafés',
          'gender': 'm',
          'article': 'el',
          'measureWord': 'taza de café',
          'measurePlural': 'tazas de café',
        },
      );
      verbEstar = TownItem(
        id: 'verb_estar',
        lemma: 'estar',
        kind: ItemKind.verbForm,
        level: CefrLevel.a1,
        forms: const {'sg': 'está', 'pl': 'están'},
      );

      pack = TestPack(
        language: Language.spanish,
        layout: esPack().layout,
        items: {
          bread.id: bread,
          apple.id: apple,
          water.id: water,
          coffee.id: coffee,
          verbEstar.id: verbEstar,
        },
        countWords: const {
          1: {'m': 'un', 'f': 'una'},
          2: {'default': 'dos'},
          3: {'default': 'tres'},
          4: {'default': 'cuatro'},
          5: {'default': 'cinco'},
        },
        signs: const {'hay_sg': 'está', 'hay_pl': 'están'},
      );
      renderer = SlotRenderer(pack);
    });

    test('renders Spanish 1-5 counts, gender agreement, and measures', () {
      const tpl = '{count} {item}';
      expect(renderer.render(tpl, item: bread, count: 1), 'un pan');
      expect(renderer.render(tpl, item: bread, count: 2), 'dos panes');
      expect(renderer.render(tpl, item: bread, count: 3), 'tres panes');
      expect(renderer.render(tpl, item: bread, count: 4), 'cuatro panes');
      expect(renderer.render(tpl, item: bread, count: 5), 'cinco panes');

      expect(renderer.render(tpl, item: apple, count: 1), 'una manzana');
      expect(renderer.render(tpl, item: apple, count: 3), 'tres manzanas');

      expect(renderer.render(tpl, item: water, count: 1), 'un vaso de agua');
      expect(renderer.render(tpl, item: water, count: 2), 'dos vasos de agua');
      expect(renderer.render(tpl, item: coffee, count: 1), 'una taza de café');
    });

    test('renders {article}, {item:article}, and {verb} agreement (sg/pl)', () {
      expect(renderer.render('{article} {item}', item: bread), 'el pan');
      expect(
        renderer.render('{item:article} {item:singular}', item: apple),
        'la manzana',
      );
      expect(
        renderer.render('{item:article} {item:singular}', item: water),
        'el agua',
      );

      // Verb agreement via TownItem(kind: ItemKind.verbForm)
      expect(
        renderer.render(
          '{count} {item} {verb:verb_estar} aquí.',
          item: bread,
          count: 1,
        ),
        'un pan está aquí.',
      );
      expect(
        renderer.render(
          '{count} {item} {verb:verb_estar} aquí.',
          item: bread,
          count: 2,
        ),
        'dos panes están aquí.',
      );

      // Verb agreement via pack.signs and item.forms
      expect(
        renderer.render('{count} {item} {verb:hay}.', item: apple, count: 1),
        'una manzana está.',
      );
      expect(
        renderer.render('{count} {item} {verb:hay}.', item: apple, count: 3),
        'tres manzanas están.',
      );
      expect(
        renderer.render('{count} {item} {verb:copula}.', item: water, count: 1),
        'un vaso de agua está.',
      );
      expect(
        renderer.render('{count} {item} {verb:copula}.', item: water, count: 2),
        'dos vasos de agua están.',
      );
    });

    test('preserves {count} unexpanded when count == null', () {
      expect(
        renderer.render('Quiero {count} {item}.', item: bread),
        'Quiero {count} pan.',
      );
      expect(
        renderDialogueTemplate(pack, 'Quiero {count} {item}.', item: bread),
        'Quiero {count} pan.',
      );
    });
  });

  group('SlotRenderer French rule_order_count_1_5', () {
    test(
      'renders 1-5 across masculine, feminine, elided, and irregular plurals',
      () {
        final croissant = tItem(
          'item_croissant',
          lemma: 'croissant',
          tags: const {'shop', 'countable'},
          forms: const {
            'singular': 'croissant',
            'plural': 'croissants',
            'gender': 'm',
          },
        );
        final apple = tItem(
          'item_apple',
          lemma: 'pomme',
          tags: const {'shop', 'countable'},
          forms: const {'singular': 'pomme', 'plural': 'pommes', 'gender': 'f'},
        );
        final egg = tItem(
          'item_egg',
          lemma: 'œuf',
          tags: const {'shop', 'countable', 'elided_vowel'},
          forms: const {'singular': 'œuf', 'plural': 'œufs', 'gender': 'm'},
        );
        final cake = tItem(
          'item_cake',
          lemma: 'gâteau',
          tags: const {'shop', 'countable'},
          forms: const {
            'singular': 'gâteau',
            'plural': 'gâteaux',
            'gender': 'm',
          },
        );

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
        final frPack = TestPack(
          language: frLang,
          layout: esPack().layout,
          items: {
            croissant.id: croissant,
            apple.id: apple,
            egg.id: egg,
            cake.id: cake,
          },
          dialogueRules: [
            TownDialogueRule(
              id: 'rule_order_count_1_5',
              criteria: const {
                'event': 'orderCount',
                'building': 'corner_shop',
                'speaker': 'epicier',
                'itemTags': ['shop', 'countable'],
              },
              template: "Je voudrais {count} {item}, s'il vous plaît.",
              dueWordSlot: 'item',
            ),
          ],
          countWords: const {
            1: {'m': 'un', 'f': 'une'},
            2: {'default': 'deux'},
            3: {'default': 'trois'},
            4: {'default': 'quatre'},
            5: {'default': 'cinq'},
          },
        );

        final selector = DialogueSelector(frPack);

        String renderOrder(TownItem item, int count) {
          final selected = selector.selectAndRender(
            DialogueContext(
              event: 'orderCount',
              place: 'corner_shop',
              speaker: 'epicier',
              item: item,
              count: count,
            ),
          );
          expect(selected?.rule.id, 'rule_order_count_1_5');
          return selected!.renderedText;
        }

        expect(
          renderOrder(croissant, 1),
          "Je voudrais un croissant, s'il vous plaît.",
        );
        expect(
          renderOrder(croissant, 2),
          "Je voudrais deux croissants, s'il vous plaît.",
        );
        expect(
          renderOrder(apple, 1),
          "Je voudrais une pomme, s'il vous plaît.",
        );
        expect(
          renderOrder(apple, 3),
          "Je voudrais trois pommes, s'il vous plaît.",
        );
        expect(renderOrder(egg, 1), "Je voudrais un œuf, s'il vous plaît.");
        expect(renderOrder(egg, 5), "Je voudrais cinq œufs, s'il vous plaît.");
        expect(
          renderOrder(cake, 2),
          "Je voudrais deux gâteaux, s'il vous plaît.",
        );
      },
    );

    test('prefers measure_m over direct f tag when usingMeasure is true', () {
      final water = tItem(
        'item_eau',
        lemma: 'eau',
        tags: const {'f', 'measurable', 'measure_m'},
        forms: const {'singular': 'eau', 'gender': 'f', 'measureWord': 'verre'},
      );
      final pack = TestPack(
        language: Language.spanish,
        layout: esPack().layout,
        items: {water.id: water},
        countWords: const {
          1: {'m': 'un', 'f': 'une'},
        },
      );
      final renderer = SlotRenderer(pack);

      expect(
        renderer.render('{count} {item}', item: water, count: 1),
        'un verre',
      );
    });
  });

  group(
    'SlotRenderer + DialogueSelector synthetic non-Spanish grammar fixture',
    () {
      test('supports dual number, verb agreement (sg/dual/pl), agreement criterion, and measure classifiers', () {
        final leaf = tItem(
          'item_leaf',
          lemma: 'leaf-sg',
          tags: const {'countable', 'cls_flat'},
          forms: const {
            'singular': 'leaf-sg',
            'dual': 'leaf-dl',
            'plural': 'leaf-pl',
          },
        );
        final tea = tItem(
          'item_tea',
          lemma: 'tea-mass',
          tags: const {'measurable', 'cls_long'},
          forms: const {
            'singular': 'tea-mass',
            'measureWord': 'cup-sg',
            'measureDual': 'cup-dl',
            'measurePlural': 'cup-pl',
          },
        );
        final verbBe = TownItem(
          id: 'verb_be',
          lemma: 'be',
          kind: ItemKind.verbForm,
          level: CefrLevel.a1,
          forms: const {'sg': 'is-sg', 'dual': 'are-dl', 'pl': 'are-pl'},
        );

        final synthPack = TestPack(
          language: Language(
            code: 'art',
            englishName: 'Synthetic',
            nativeName: 'Synthetic',
            recognitionLocale: 'en-US',
            direction: LanguageDirection.ltr,
            script: 'Latn',
            partnerName: 'Guide',
            callAgentId: 'art_agent',
            micWords: const {
              'ready': 'Ready',
              'listening': 'Listening',
              'thinking': 'Thinking',
              'theySpeak': 'Speaking',
              'right': 'Right',
              'notYet': 'Not yet',
            },
            tabNames: const {
              'library': 'Library',
              'words': 'Words',
              'map': 'Map',
              'speak': 'Speak',
              'me': 'Me',
            },
          ),
          layout: esPack().layout,
          items: {leaf.id: leaf, tea.id: tea, verbBe.id: verbBe},
          dialogueRules: [
            tRule(
              'rule_sg',
              'SG: {count} {item} {verb:verb_be}',
              criteria: const {'event': 'inspect', 'agreement': 'sg'},
              dueWordSlot: 'item',
            ),
            tRule(
              'rule_dual',
              'DL: {count} {item} {verb:verb_be}',
              criteria: const {'event': 'inspect', 'agreement': 'dual'},
              dueWordSlot: 'item',
            ),
            tRule(
              'rule_pl',
              'PL: {count} {item} {verb:verb_be}',
              criteria: const {'event': 'inspect', 'agreement': 'pl'},
              dueWordSlot: 'item',
            ),
          ],
          countWords: const {
            1: {'cls_flat': '1-flat', 'cls_long': '1-long', 'default': '1-def'},
            2: {'cls_flat': '2-flat', 'cls_long': '2-long', 'default': '2-def'},
            3: {'cls_flat': '3-flat', 'cls_long': '3-long', 'default': '3-def'},
          },
        );

        final selector = DialogueSelector(synthPack);

        final sg = selector.selectAndRender(
          DialogueContext(event: 'inspect', item: leaf, count: 1),
        );
        expect(sg?.rule.id, 'rule_sg');
        expect(sg?.renderedText, 'SG: 1-flat leaf-sg is-sg');

        final dl = selector.selectAndRender(
          DialogueContext(event: 'inspect', item: leaf, count: 2),
        );
        expect(dl?.rule.id, 'rule_dual');
        expect(dl?.renderedText, 'DL: 2-flat leaf-dl are-dl');

        final pl = selector.selectAndRender(
          DialogueContext(event: 'inspect', item: leaf, count: 3),
        );
        expect(pl?.rule.id, 'rule_pl');
        expect(pl?.renderedText, 'PL: 3-flat leaf-pl are-pl');

        final renderer = SlotRenderer(synthPack);
        expect(
          renderer.render('{count} {item} {verb:verb_be}', item: tea, count: 1),
          '1-long cup-sg is-sg',
        );
        expect(
          renderer.render('{count} {item} {verb:verb_be}', item: tea, count: 2),
          '2-long cup-dl are-dl',
        );
        expect(
          renderer.render('{count} {item} {verb:verb_be}', item: tea, count: 3),
          '3-long cup-pl are-pl',
        );
      });
    },
  );
}
