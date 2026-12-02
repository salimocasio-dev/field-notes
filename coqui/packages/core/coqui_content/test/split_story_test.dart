import 'dart:convert';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'fixture/small_tree.dart';
import 'support.dart';

Map<String, dynamic> _tree(String path) =>
    jsonDecode(smallTree[path]!) as Map<String, dynamic>;

Map<String, dynamic> _frenchIdioma() => {
  'code': 'fr',
  'englishName': 'French',
  'nativeName': 'Français',
  'recognitionLocale': 'fr-FR',
  'direction': 'ltr',
  'script': 'Latn',
  'partnerName': 'Camille',
  'callAgentId': 'agent_french_test',
  'micWords': {
    'ready': 'Touche et parle',
    'listening': 'Je t’écoute',
    'thinking': 'Un moment',
    'theySpeak': 'Écoute',
    'right': 'Très bien !',
    'notYet': 'Encore',
  },
  'tabNames': {
    'library': 'Bibliothèque',
    'words': 'Mots',
    'map': 'Carte',
    'speak': 'Parler',
    'me': 'Moi',
  },
};

Map<String, dynamic> _spanishDialectIdioma(String code) => {
  'code': code,
  'englishName': 'Spanish ($code)',
  'nativeName': 'Español ($code)',
  'recognitionLocale': code,
  'direction': 'ltr',
  'script': 'Latn',
  'partnerName': 'Danny',
  'callAgentId': 'agent_es_dialect_test',
  'micWords': {
    'ready': 'Toca y habla',
    'listening': 'Te escucho',
    'thinking': 'Un momento',
    'theySpeak': 'Escucha',
    'right': '¡Muy bien!',
    'notYet': 'Otra vez',
  },
  'tabNames': {
    'library': 'Biblioteca',
    'words': 'Palabras',
    'map': 'Mapa',
    'speak': 'Hablar',
    'me': 'Yo',
  },
};

void main() {
  group('parseWordTable', () {
    test(
      'parses valid coqui.words.v1 payload and returns unmodifiable map',
      () {
        final table = parseWordTable(
          {
            'format': splitWordsFormat,
            'lang': 'fr',
            'words': {'ventana': 'fenêtre', 'puerta': 'porte', 'nomas': '-'},
          },
          'lines/fr/words.json',
          expectedLang: 'fr',
        );
        expect(table, {'ventana': 'fenêtre', 'puerta': 'porte', 'nomas': '-'});
        expect(() => table['casa'] = 'maison', throwsUnsupportedError);
      },
    );

    test('throws FormatException on malformed payloads', () {
      final badCases = <String, Object?>{
        'non-object': [1, 2],
        'wrong format': {
          'format': 'coqui.words.v0',
          'lang': 'es',
          'words': <String, String>{},
        },
        'missing lang': {
          'format': splitWordsFormat,
          'words': <String, String>{},
        },
        'empty lang': {
          'format': splitWordsFormat,
          'lang': '',
          'words': <String, String>{},
        },
        'unsafe lang': {
          'format': splitWordsFormat,
          'lang': '../es',
          'words': <String, String>{},
        },
        'lang mismatch': {
          'format': splitWordsFormat,
          'lang': 'es',
          'words': <String, String>{},
        },
        'non-map words': {
          'format': splitWordsFormat,
          'lang': 'fr',
          'words': ['casa'],
        },
        'non-string word value': {
          'format': splitWordsFormat,
          'lang': 'fr',
          'words': {'casa': 42},
        },
      };

      for (final entry in badCases.entries) {
        expect(
          () => parseWordTable(
            entry.value,
            'lines/fr/words.json',
            expectedLang: 'fr',
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              startsWith('lines/fr/words.json: '),
            ),
          ),
          reason: entry.key,
        );
      }
    });
  });

  group('resolveTestedWord', () {
    const table = <String, String>{
      'ventana': 'fenêtre',
      'bebe': 'boit',
      'nino': 'garçon',
      'nomas': '-',
    };

    test('follows storyPalabras -> wordTable -> testedId precedence', () {
      expect(
        resolveTestedWord(
          'ventana',
          storyPalabras: const {'bebe': 'bébé'},
          wordTable: table,
        ),
        'fenêtre',
      );
      expect(
        resolveTestedWord(
          'bebe',
          storyPalabras: const {'bebe': 'bébé'},
          wordTable: table,
        ),
        'bébé',
      );
      expect(
        resolveTestedWord(
          'ventana',
          storyPalabras: const {'ventana': ''},
          wordTable: table,
        ),
        'fenêtre',
      );
      expect(
        resolveTestedWord(
          'nino',
          storyPalabras: const {'nino': '-'},
          wordTable: table,
        ),
        '-',
      );
      expect(
        resolveTestedWord('nomas', storyPalabras: null, wordTable: table),
        '-',
      );
      expect(
        resolveTestedWord('unmapped', storyPalabras: null, wordTable: table),
        'unmapped',
      );
    });
  });

  group('joinSplitStory', () {
    test('reconstructs items from item_words, deep copies inputs, and preserves palabras when wordTable is empty', () {
      final game = <String, dynamic>{
        'format': splitGameFormat,
        'id': 'cual-casa',
        'scene': 'frente',
        'tipo': 'cual',
        'items': [
          {
            'say': 'c_1',
            'si': {
              'cam': [0, 0, 10, 10],
              'set': {'puerta': 'open'},
            },
            'no': {
              'cam': [1, 1, 10, 10],
            },
          },
        ],
      };
      final lines = <String, dynamic>{
        'format': splitLinesFormat,
        'id': 'cual-casa',
        'lang': 'fr',
        'title': 'La maison',
        'place': 'Maison',
        'palabras': {'bebe': 'bébé', 'nino': '-'},
        'clips': {
          'c_1': {'who': 'narr', 'text': 'La fenêtre.'},
        },
        'item_words': ['fenêtre'],
      };

      final joined = joinSplitStory(
        game,
        lines,
        expectedLang: 'fr',
        gamePath: 'games/cual-casa.json',
        linesPath: 'lines/fr/cual-casa.json',
      );

      expect(joined.keys.toList(), [
        'id',
        'title',
        'place',
        'scene',
        'tipo',
        'palabras',
        'clips',
        'items',
      ]);
      expect(joined['items'], [
        {
          'w': 'fenêtre',
          'say': 'c_1',
          'si': {
            'cam': [0, 0, 10, 10],
            'set': {'puerta': 'open'},
          },
          'no': {
            'cam': [1, 1, 10, 10],
          },
        },
      ]);
      expect(joined['palabras'], {'bebe': 'bébé', 'nino': '-'});

      // Deep copy: mutating joined does not mutate inputs and vice versa.
      ((joined['items'] as List).first as Map)['si']['cam'][0] = 99;
      expect(((game['items'] as List).first as Map)['si']['cam'][0], 0);
      (lines['clips'] as Map)['c_1']['text'] = 'changed';
      expect((joined['clips'] as Map)['c_1']['text'], 'La fenêtre.');
    });

    test('merges wordTable beneath per-story palabras without clobbering on empty strings', () {
      final game = <String, dynamic>{
        'format': splitGameFormat,
        'id': 'la-lluvia',
        'scene': 'frente',
        'beats': <Object?>[],
        'final': <Object?>[],
      };
      final lines = <String, dynamic>{
        'format': splitLinesFormat,
        'id': 'la-lluvia',
        'lang': 'fr',
        'title': 'La pluie',
        'palabras': {'bebe': 'bébé', 'nino': '-', 'ventana': ''},
        'clips': <String, Object?>{},
      };

      final joined = joinSplitStory(
        game,
        lines,
        expectedLang: 'fr',
        wordTable: const {
          'ventana': 'fenêtre',
          'puerta': 'porte',
          'bebe': 'boit',
          'nino': 'garçon',
        },
      );

      expect(joined['palabras'], {
        'ventana': 'fenêtre',
        'puerta': 'porte',
        'bebe': 'bébé',
        'nino': '-',
      });
    });

    test('validates schema, ids, lang, keys, and items/item_words', () {
      Map<String, dynamic> validGame() => {
        'format': splitGameFormat,
        'id': 'la-lluvia',
        'scene': 'frente',
      };
      Map<String, dynamic> validLines() => {
        'format': splitLinesFormat,
        'id': 'la-lluvia',
        'lang': 'fr',
        'title': 'La pluie',
        'clips': <String, Object?>{},
      };

      expect(
        () => joinSplitStory(
          {...validGame(), 'format': 'bad'},
          validLines(),
          gamePath: 'games/la-lluvia.json',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('games/la-lluvia.json: '),
          ),
        ),
      );
      expect(
        () => joinSplitStory(validGame(), {...validLines(), 'format': 'bad'}),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {...validGame(), 'id': 'words'},
          {...validLines(), 'id': 'words'},
        ),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {...validGame(), 'id': '../bad'},
          {...validLines(), 'id': '../bad'},
        ),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), {...validLines(), 'id': 'other'}),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), {
          ...validLines(),
          'lang': 'es',
        }, expectedLang: 'fr'),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), validLines()..remove('title')),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), validLines()..remove('clips')),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory({...validGame(), 'extra': 1}, validLines()),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), {...validLines(), 'extra': 1}),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {...validGame(), 'items': <Object?>[]},
          {...validLines()},
        ),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(validGame(), {
          ...validLines(),
          'item_words': <String>[],
        }),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {
            ...validGame(),
            'items': [
              {'say': 'a'},
            ],
          },
          {...validLines(), 'item_words': <String>[]},
        ),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {
            ...validGame(),
            'items': [
              {'w': 'should_not_exist', 'say': 'a'},
            ],
          },
          {
            ...validLines(),
            'item_words': ['mot'],
          },
        ),
        throwsFormatException,
      );
      expect(
        () => joinSplitStory(
          {
            ...validGame(),
            'items': [
              {'say': 'a'},
            ],
          },
          {
            ...validLines(),
            'item_words': [42],
          },
        ),
        throwsFormatException,
      );
    });
  });

  group('ContentCatalog with fetchSplit', () {
    test('serves shared games with French lines, words.json, review pairs, and palabras-solas', () async {
      const dummyPic = {
        'cam': [0, 0, 100, 100],
      };
      final frCurso = {
        'idioma': _frenchIdioma(),
        'lugares': [
          {
            'id': 'casa',
            'n': 1,
            'nombre': 'La maison',
            'en': 'The house',
            'cuentos': ['la-lluvia', 'legacy-only'],
          },
        ],
        'cuentos': {
          'la-lluvia': {'t': 'La pluie', 'min': 3},
          'legacy-only': {'t': 'Héritage', 'min': 2},
        },
        'cual': ['cual-casa'],
      };

      final splitFiles = Files({
        'games/cual-casa.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'cual-casa',
          'scene': 'frente',
          'tipo': 'cual',
          'items': [
            {'say': 'fr_1', 'si': dummyPic, 'no': dummyPic},
            {'say': 'fr_2', 'si': dummyPic, 'no': dummyPic},
          ],
        }),
        'lines/fr/cual-casa.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-casa',
          'lang': 'fr',
          'title': 'Lequel ?',
          'clips': {
            'fr_1': {'who': 'narr', 'text': 'La fenêtre est grande.'},
            'fr_2': {'who': 'narr', 'text': 'La porte est ouverte.'},
          },
          'item_words': ['fenêtre', 'porte'],
        }),
        'games/la-lluvia.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'la-lluvia',
          'scene': 'frente',
          'beats': [
            {
              'decide': 'toca',
              'options': ['ventana', 'puerta'],
            },
          ],
          'final': <Object?>[],
          'leer': ['fr_lluvia_1'],
        }),
        'lines/fr/la-lluvia.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'fr',
          'title': 'La pluie',
          'place': 'La maison',
          'palabras': {'bebe': 'bébé', 'nino': '-'},
          'clips': {
            'fr_lluvia_1': {'who': 'abuela', 'text': 'Ouvre la fenêtre.'},
          },
        }),
        'games/palabras-solas.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'palabras-solas',
          'tipo': 'palabras',
          'note': 'Shared word-alone skeleton',
        }),
        'lines/fr/palabras-solas.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'palabras-solas',
          'lang': 'fr',
          'title': 'Mots seuls',
          'clips': {
            'w_fenetre': {'who': 'narr', 'text': 'Fenêtre.'},
          },
        }),
        'lines/fr/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'fr',
          'words': {
            'ventana': 'fenêtre',
            'puerta': 'porte',
            'casa': 'maison',
            'bebe': 'boit',
            'nino': 'garçon',
          },
        }),
      });

      final legacyFiles = Files({
        ...smallTree,
        'datos/curso.json': jsonEncode(frCurso),
        'cuentos/legacy-only.json': jsonEncode({
          'id': 'legacy-only',
          'title': 'Héritage',
          'scene': 'frente',
          'clips': {
            'leg_1': {'who': 'narr', 'text': 'Histoire legacy.'},
          },
        }),
        'audio/ready.json': jsonEncode({
          'v': 7,
          'clips': ['fr_1', 'fr_2', 'fr_lluvia_1', 'w_fenetre'],
        }),
        'audio/marcas.json': jsonEncode({
          'fr_1': [0, 900, 1000],
          'fr_2': [0, 900, 1000],
          'fr_lluvia_1': [0, 1100, 1200],
          'w_fenetre': [0, 800, 900],
        }),
      });

      final catalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: splitFiles.call,
      );
      await catalog.load();

      expect(catalog.language.code, 'fr');
      expect(catalog.wordTable, {
        'ventana': 'fenêtre',
        'puerta': 'porte',
        'casa': 'maison',
        'bebe': 'boit',
        'nino': 'garçon',
      });

      // Review sets came from split tree and populated French ReviewPairs.
      expect([for (final p in catalog.pairs) p.word], ['fenêtre', 'porte']);
      expect(catalog.pairFor('fenetre')!.word, 'fenêtre');
      expect(catalog.pairFor('PORTE')!.word, 'porte');
      expect(legacyFiles.calls, isNot(contains('cuentos/cual-casa.json')));
      expect(splitFiles.calls, contains('games/cual-casa.json'));
      expect(splitFiles.calls, contains('lines/fr/cual-casa.json'));
      expect(splitFiles.calls, contains('lines/fr/words.json'));

      // palabras-solas loaded from split tree for active language.
      expect(catalog.clip('w_fenetre')!.text, 'Fenêtre.');
      expect(legacyFiles.calls, isNot(contains('cuentos/palabras-solas.json')));

      // Split story merges words.json beneath per-story palabras overrides/suppressions.
      final story = await catalog.story('la-lluvia');
      expect(story['title'], 'La pluie');
      expect(story['palabras'], {
        'ventana': 'fenêtre',
        'puerta': 'porte',
        'casa': 'maison',
        'bebe': 'bébé',
        'nino': '-',
      });
      expect(catalog.resolveWord('ventana'), 'fenêtre');
      expect(
        catalog.resolveWord(
          'bebe',
          storyPalabras: story['palabras'] as Map<String, dynamic>,
        ),
        'bébé',
      );
      expect(
        catalog.resolveWord(
          'nino',
          storyPalabras: story['palabras'] as Map<String, dynamic>,
        ),
        '-',
      );

      // linesWith searches the French joined story text.
      final heard = await catalog.linesWith('fenêtre', ['la-lluvia']);
      expect(heard, hasLength(1));
      expect(heard.single.clipId, 'fr_lluvia_1');
      expect(heard.single.text, 'Ouvre la fenêtre.');

      // Legacy fallback when story is absent from fetchSplit.
      final legacy = await catalog.story('legacy-only');
      expect(legacy['title'], 'Héritage');
      expect(legacyFiles.count('cuentos/legacy-only.json'), 1);
    });

    test('missing words.json is allowed, while corrupt words.json throws FormatException', () async {
      final legacyFiles = Files(smallTree);
      final noWordsSplit = Files({
        'games/cual-casa.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'cual-casa',
          'scene': 'frente',
          'tipo': 'cual',
          'items': const <Object?>[],
        }),
      });
      final okCatalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: noWordsSplit.call,
      );
      await okCatalog.load();
      expect(okCatalog.wordTable, isEmpty);
      expect(okCatalog.resolveWord('puerta'), 'puerta');

      final corruptCatalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: Files({'lines/es/words.json': '{not json'}).call,
      );
      await expectLater(
        corruptCatalog.load(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('lines/es/words.json: '),
          ),
        ),
      );
      expect(corruptCatalog.loaded, isFalse);

      final wrongLangCatalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: Files({
          'lines/es/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'fr',
            'words': <String, String>{},
          }),
        }).call,
      );
      await expectLater(wrongLangCatalog.load(), throwsFormatException);
      expect(wrongLangCatalog.loaded, isFalse);
    });

    test('missing lines for an existing game throws clearly and corrupt game JSON rethrows FormatException', () async {
      final splitFiles = Files({
        'games/la-lluvia.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'la-lluvia',
          'scene': 'frente',
        }),
        'games/bad-json.json': '{broken',
      });
      final legacyFiles = Files({
        ...smallTree,
        'cuentos/bad-json.json': jsonEncode({
          'id': 'bad-json',
          'title': 'Should not fall back',
          'clips': <String, Object?>{},
        }),
      });
      final catalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: splitFiles.call,
      );
      await catalog.load();

      // Missing lines/<lang>/<id>.json throws and is not cached.
      await expectLater(catalog.story('la-lluvia'), throwsA(isA<StateError>()));
      expect(legacyFiles.calls, isNot(contains('cuentos/la-lluvia.json')));

      splitFiles.files['lines/es/la-lluvia.json'] = jsonEncode({
        'format': splitLinesFormat,
        'id': 'la-lluvia',
        'lang': 'es',
        'title': 'La lluvia',
        'clips': <String, Object?>{},
      });
      expect((await catalog.story('la-lluvia'))['title'], 'La lluvia');

      // Corrupt game JSON throws FormatException immediately (no legacy fallback).
      await expectLater(
        catalog.story('bad-json'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('games/bad-json.json: '),
          ),
        ),
      );
      expect(legacyFiles.calls, isNot(contains('cuentos/bad-json.json')));
    });

    test(
      'fetchSplit works for Spanish course too using smallTree fixture',
      () async {
        final firstId =
            (_tree('datos/curso.json')['lugares'] as List)
                    .cast<Map<String, dynamic>>()
                    .first['cuentos'][0]
                as String;
        final rawStory = _tree('cuentos/$firstId.json');
        final esSplit = Files({
          'lines/es/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es',
            'words': {'puerta': 'puerta'},
          }),
          'games/$firstId.json': jsonEncode({
            'format': splitGameFormat,
            'id': firstId,
            if (rawStory.containsKey('scene')) 'scene': rawStory['scene'],
            if (rawStory.containsKey('next')) 'next': rawStory['next'],
            if (rawStory.containsKey('goal')) 'goal': rawStory['goal'],
            if (rawStory.containsKey('stake')) 'stake': rawStory['stake'],
            if (rawStory.containsKey('beats')) 'beats': rawStory['beats'],
            if (rawStory.containsKey('final')) 'final': rawStory['final'],
            if (rawStory.containsKey('leer')) 'leer': rawStory['leer'],
          }),
          'lines/es/$firstId.json': jsonEncode({
            'format': splitLinesFormat,
            'id': firstId,
            'lang': 'es',
            'title': rawStory['title'],
            if (rawStory.containsKey('place')) 'place': rawStory['place'],
            if (rawStory.containsKey('focus_words'))
              'focus_words': rawStory['focus_words'],
            if (rawStory.containsKey('also_heard'))
              'also_heard': rawStory['also_heard'],
            if (rawStory.containsKey('names')) 'names': rawStory['names'],
            if (rawStory.containsKey('palabras'))
              'palabras': rawStory['palabras'],
            'clips': rawStory['clips'],
          }),
        });

        final catalog = ContentCatalog(
          Files(smallTree).call,
          fetchSplit: esSplit.call,
        );
        await catalog.load();
        expect(catalog.language, Language.spanish);
        expect(catalog.wordTable, {'puerta': 'puerta'});
        final joined = await catalog.story(firstId);
        expect(joined['title'], rawStory['title']);
        expect((joined['palabras'] as Map)['puerta'], 'puerta');
      },
    );
  });

  group('WordTableCatalog (#475)', () {
    // Calls go through the CourseCatalog static type (the CourseWordTable
    // extension in coqui_contracts), not ContentCatalog's own members.
    CourseCatalog asCourse(CourseCatalog c) => c;

    test('loaded catalog with words.json is a WordTableCatalog', () async {
      final catalog = ContentCatalog(
        Files(smallTree).call,
        fetchSplit: Files({
          'lines/es/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es',
            'words': {'puerta': 'door', 'nomas': '-'},
          }),
        }).call,
      );
      await catalog.load();
      expect(catalog, isA<WordTableCatalog>());
      final course = asCourse(catalog);
      expect(course.wordTable, {'puerta': 'door', 'nomas': '-'});
      expect(course.wordTable, catalog.wordTable);
      expect(course.resolveWord('puerta'), 'door');
      expect(
        course.resolveWord('puerta', storyPalabras: {'puerta': 'gate'}),
        'gate',
      );
      expect(course.resolveWord('puerta', storyPalabras: {'puerta': '-'}), '-');
      expect(
        course.resolveWord('puerta', storyPalabras: {'puerta': ''}),
        'door',
      );
      expect(course.resolveWord('unmapped'), 'unmapped');
    });

    test('catalog without fetchSplit has an empty table', () async {
      final catalog = ContentCatalog(Files(smallTree).call);
      await catalog.load();
      final course = asCourse(catalog);
      expect(course.wordTable, isEmpty);
      expect(course.resolveWord('x', storyPalabras: {'x': 'equis'}), 'equis');
      expect(course.resolveWord('x'), 'x');
    });
  });

  group('parseWordTableFile and mergeWordTables', () {
    test('parses extends, allows omitting words on overlay, and merges unmodifiably', () {
      final base = parseWordTableFile(
        {
          'format': splitWordsFormat,
          'lang': 'es',
          'words': {'casa': 'casa', 'china': 'china', 'guineo': 'guineo'},
        },
        'lines/es/words.json',
        expectedLang: 'es',
      );
      expect(base.lang, 'es');
      expect(base.extendsLang, isNull);
      expect(base.words, {
        'casa': 'casa',
        'china': 'china',
        'guineo': 'guineo',
      });

      final overlayEmpty = parseWordTableFile(
        {'format': splitWordsFormat, 'lang': 'es-419', 'extends': 'es'},
        'lines/es-419/words.json',
        expectedLang: 'es-419',
      );
      expect(overlayEmpty.lang, 'es-419');
      expect(overlayEmpty.extendsLang, 'es');
      expect(overlayEmpty.words, isEmpty);

      final overlay = parseWordTableFile(
        {
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
          'words': {'china': 'naranja', 'guineo': 'plátano'},
        },
        'lines/es-419/words.json',
        expectedLang: 'es-419',
      );
      final merged = mergeWordTables(base.words, overlay.words);
      expect(merged, {'casa': 'casa', 'china': 'naranja', 'guineo': 'plátano'});
      expect(() => merged['puerta'] = 'puerta', throwsUnsupportedError);
    });

    test(
      'rejects unsafe extends, self-extends, unknown keys, and invalid words',
      () {
        final badCases = <String, Object?>{
          'unsafe extends slash': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': '../es',
            'words': <String, String>{},
          },
          'non-string extends': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 42,
            'words': <String, String>{},
          },
          'self extends': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es-419',
            'words': <String, String>{},
          },
          'unknown key': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
            'extra': true,
          },
          'null words when extends present': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
            'words': null,
          },
          'list words when extends present': {
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
            'words': ['naranja'],
          },
        };

        for (final entry in badCases.entries) {
          expect(
            () => parseWordTableFile(
              entry.value,
              'lines/es-419/words.json',
              expectedLang: 'es-419',
            ),
            throwsFormatException,
            reason: entry.key,
          );
        }
      },
    );
  });

  group('mergeSplitLines', () {
    Map<String, dynamic> baseLines() => {
      'format': splitLinesFormat,
      'id': 'el-bizcocho',
      'lang': 'es',
      'title': 'El bizcocho',
      'place': 'La casa',
      'nota': 'Base note',
      'focus_words': ['bizcocho', 'china'],
      'back_again': ['casa', 'puerta'],
      'also_heard': ['toma'],
      'names': {'bizcocho': 'un_bizcocho', 'casa': 'casa'},
      'palabras': {'bizcocho': 'bizcocho', 'china': 'china'},
      'clips': {
        'tiene_bizcocho': {'who': 'narr', 'text': 'Abuela tiene un bizcocho.'},
        'quieres_bizcocho': {
          'who': 'narr',
          'habla': 'abuela',
          'text': 'Abuela dice: ¿Quieres bizcocho?',
          'tu_turno': true,
        },
        'casa': {'who': 'narr', 'text': 'Es la casa.'},
      },
      'item_words': ['bizcocho', 'casa'],
    };

    test('merges thin overlay fields, partial clip edits, null field clears, new clips, and deep copies', () {
      final base = baseLines();
      final overlay = <String, dynamic>{
        'format': splitLinesFormat,
        'id': 'el-bizcocho',
        'lang': 'es-419',
        'extends': 'es',
        'title': 'El pastel',
        'place': 'La casa de la abuela',
        'nota': 'Overlay note',
        'focus_words': ['pastel', 'naranja'],
        'back_again': ['casa'],
        'also_heard': ['agarra'],
        'names': {'bizcocho': 'un_pastel'},
        'palabras': {'bizcocho': 'pastel'},
        'item_words': ['pastel', 'casa'],
        'clips': {
          'tiene_bizcocho': {'text': 'Abuela tiene un pastel.'},
          'quieres_bizcocho': {'habla': null, 'text': '¿Quieres pastel?'},
          'casa': {'who': 'tu', 'text': '¡La casa!'},
          'extra_clip': {'who': 'narr', 'text': 'Un pastel nuevo.'},
        },
      };

      final merged = mergeSplitLines(
        base,
        overlay,
        expectedBaseLang: 'es',
        expectedOverlayLang: 'es-419',
        expectedExtends: 'es',
      );

      expect(merged.containsKey('extends'), isFalse);
      expect(merged['format'], splitLinesFormat);
      expect(merged['id'], 'el-bizcocho');
      expect(merged['lang'], 'es-419');
      expect(merged['title'], 'El pastel');
      expect(merged['place'], 'La casa de la abuela');
      expect(merged['nota'], 'Overlay note');
      expect(merged['focus_words'], ['pastel', 'naranja']);
      expect(merged['back_again'], ['casa']);
      expect(merged['also_heard'], ['agarra']);
      expect(merged['names'], {'bizcocho': 'un_pastel', 'casa': 'casa'});
      expect(merged['palabras'], {'bizcocho': 'pastel', 'china': 'china'});
      expect(merged['item_words'], ['pastel', 'casa']);
      expect(merged['clips'], {
        'tiene_bizcocho': {'who': 'narr', 'text': 'Abuela tiene un pastel.'},
        'quieres_bizcocho': {
          'who': 'narr',
          'text': '¿Quieres pastel?',
          'tu_turno': true,
        },
        'casa': {'who': 'tu', 'text': '¡La casa!'},
        'extra_clip': {'who': 'narr', 'text': 'Un pastel nuevo.'},
      });

      // Deep-copy isolation: mutating inputs or output does not alias.
      (merged['focus_words'] as List).add('otro');
      (merged['names'] as Map)['bizcocho'] = 'mutated';
      ((merged['clips'] as Map)['tiene_bizcocho'] as Map)['text'] = 'mutated';
      expect(overlay['focus_words'], ['pastel', 'naranja']);
      expect((overlay['names'] as Map)['bizcocho'], 'un_pastel');
      expect(
        ((base['clips'] as Map)['tiene_bizcocho'] as Map)['text'],
        'Abuela tiene un bizcocho.',
      );
    });

    test(
      'validates base/overlay ids, format, keys, extends, and field types',
      () {
        Map<String, dynamic> minimalOverlay() => {
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es-419',
        };

        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'id': 'other-story',
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines({
            ...baseLines(),
            'format': 'bad',
          }, minimalOverlay()),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'format': 'bad',
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'unknown_field': 1,
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'extends': '../es',
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'extends': 'es-419',
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'extends': 'fr',
          }, expectedExtends: 'es'),
          throwsFormatException,
        );
        expect(
          () =>
              mergeSplitLines(baseLines(), {...minimalOverlay(), 'title': 123}),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'focus_words': ['ok', 42],
          }),
          throwsFormatException,
        );
        expect(
          () => mergeSplitLines(baseLines(), {
            ...minimalOverlay(),
            'clips': {'tiene_bizcocho': 'not-a-map'},
          }),
          throwsFormatException,
        );
      },
    );
  });

  group('Dialect overlays ("extends") in ContentCatalog', () {
    const dummyPic = {
      'cam': [0, 0, 100, 100],
    };

    Map<String, dynamic> dialectCurso(String langCode) => {
      'idioma': _spanishDialectIdioma(langCode),
      'lugares': [
        {
          'id': 'casa',
          'n': 1,
          'nombre': 'La casa',
          'en': 'The house',
          'cuentos': ['la-lluvia', 'el-bizcocho'],
        },
      ],
      'cuentos': {
        'la-lluvia': {'t': 'La lluvia', 'min': 2},
        'el-bizcocho': {'t': 'El bizcocho', 'min': 3},
      },
      'cual': ['cual-casa', 'cual-fruta'],
    };

    Map<String, String> baseEsSplitFiles() => {
      'lines/es/words.json': jsonEncode({
        'format': splitWordsFormat,
        'lang': 'es',
        'words': {
          'casa': 'casa',
          'puerta': 'puerta',
          'china': 'china',
          'guineo': 'guineo',
          'bizcocho': 'bizcocho',
        },
      }),
      'games/cual-casa.json': jsonEncode({
        'format': splitGameFormat,
        'id': 'cual-casa',
        'scene': 'frente',
        'tipo': 'cual',
        'items': [
          {'say': 'c_casa', 'si': dummyPic, 'no': dummyPic},
        ],
      }),
      'lines/es/cual-casa.json': jsonEncode({
        'format': splitLinesFormat,
        'id': 'cual-casa',
        'lang': 'es',
        'title': '¿Cuál?',
        'clips': {
          'c_casa': {'who': 'narr', 'text': 'Es la casa.'},
        },
        'item_words': ['casa'],
      }),
      'games/cual-fruta.json': jsonEncode({
        'format': splitGameFormat,
        'id': 'cual-fruta',
        'scene': 'cocina',
        'tipo': 'cual',
        'items': [
          {'say': 'c_china', 'si': dummyPic, 'no': dummyPic},
          {'say': 'c_guineo', 'si': dummyPic, 'no': dummyPic},
        ],
      }),
      'lines/es/cual-fruta.json': jsonEncode({
        'format': splitLinesFormat,
        'id': 'cual-fruta',
        'lang': 'es',
        'title': '¿Cuál?',
        'clips': {
          'c_china': {'who': 'narr', 'text': 'Es una china.'},
          'c_guineo': {'who': 'narr', 'text': 'Es un guineo.'},
        },
        'item_words': ['china', 'guineo'],
      }),
      'games/la-lluvia.json': jsonEncode({
        'format': splitGameFormat,
        'id': 'la-lluvia',
        'scene': 'frente',
        'beats': const <Object?>[],
        'final': const <Object?>[],
        'leer': ['esta_casa'],
      }),
      'lines/es/la-lluvia.json': jsonEncode({
        'format': splitLinesFormat,
        'id': 'la-lluvia',
        'lang': 'es',
        'title': 'La lluvia',
        'place': 'La casa',
        'clips': {
          'esta_casa': {'who': 'narr', 'text': 'Esta es la casa.'},
        },
      }),
      'games/el-bizcocho.json': jsonEncode({
        'format': splitGameFormat,
        'id': 'el-bizcocho',
        'scene': 'frente',
        'beats': const <Object?>[],
        'final': const <Object?>[],
        'leer': ['tiene_bizcocho', 'quieres_china', 'casa_abuela', 'extra_419'],
      }),
      'lines/es/el-bizcocho.json': jsonEncode({
        'format': splitLinesFormat,
        'id': 'el-bizcocho',
        'lang': 'es',
        'title': 'El bizcocho',
        'place': 'La casa',
        'focus_words': ['bizcocho', 'china'],
        'names': {'bizcocho': 'un_bizcocho', 'casa': 'casa_abuela'},
        'palabras': {'bizcocho': 'bizcocho', 'china': 'china'},
        'clips': {
          'tiene_bizcocho': {
            'who': 'narr',
            'habla': 'abuela',
            'text': 'Abuela tiene un bizcocho.',
          },
          'quieres_china': {
            'who': 'narr',
            'habla': 'abuela',
            'text': '¿Quieres china?',
          },
          'casa_abuela': {'who': 'narr', 'text': 'Es la casa de abuela.'},
        },
      }),
      'games/palabras-solas.json': jsonEncode({
        'format': splitGameFormat,
        'id': 'palabras-solas',
        'tipo': 'palabras',
      }),
      'lines/es/palabras-solas.json': jsonEncode({
        'format': splitLinesFormat,
        'id': 'palabras-solas',
        'lang': 'es',
        'title': 'Palabras solas',
        'clips': {
          'w_casa': {'who': 'narr', 'text': 'Casa.'},
          'w_china': {'who': 'narr', 'text': 'China.'},
        },
      }),
    };

    test('end-to-end es-419 dialect overlay inherits untouched stories and merges overrides', () async {
      final splitFiles = Files({
        ...baseEsSplitFiles(),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
          'words': {
            'china': 'naranja',
            'guineo': 'plátano',
            'bizcocho': 'pastel',
          },
        }),
        'lines/es-419/el-bizcocho.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es-419',
          'extends': 'es',
          'title': 'El pastel',
          'focus_words': ['pastel', 'naranja'],
          'palabras': {'bizcocho': 'pastel', 'china': 'naranja'},
          'clips': {
            'tiene_bizcocho': {'text': 'Abuela tiene un pastel.'},
            'quieres_china': {'text': '¿Quieres naranja?'},
            'extra_419': {'who': 'narr', 'text': 'Un jugo de naranja.'},
          },
        }),
        'lines/es-419/cual-fruta.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-fruta',
          'lang': 'es-419',
          'extends': 'es',
          'item_words': ['naranja', 'plátano'],
          'clips': {
            'c_china': {'text': 'Es una naranja.'},
            'c_guineo': {'text': 'Es un plátano.'},
          },
        }),
        'lines/es-419/palabras-solas.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'palabras-solas',
          'lang': 'es-419',
          'extends': 'es',
          'clips': {
            'w_china': {'text': 'Naranja.'},
          },
        }),
      });

      final legacyFiles = Files({
        ...smallTree,
        'datos/curso.json': jsonEncode(dialectCurso('es-419')),
        'audio/ready.json': jsonEncode({
          'v': 9,
          'clips': [
            'c_casa',
            'c_china',
            'es-419/c_china',
            'c_guineo',
            'esta_casa',
            'tiene_bizcocho',
            'quieres_china',
            'es-419/quieres_china',
            'casa_abuela',
            'es-419/extra_419',
            'w_casa',
            'w_china',
            'es-419/w_china',
          ],
        }),
        'audio/marcas.json': jsonEncode({
          'c_casa': [0, 500, 600],
          'c_china': [0, 500, 600],
          'es-419/c_china': [0, 500, 600],
          'c_guineo': [0, 500, 600],
          'esta_casa': [0, 800, 900],
          'tiene_bizcocho': [0, 800, 900],
          'quieres_china': [0, 800, 900],
          'es-419/quieres_china': [0, 800, 900],
          'casa_abuela': [0, 800, 900],
          'es-419/extra_419': [10, 900, 1000],
          'w_casa': [0, 400, 500],
          'w_china': [0, 400, 500],
          'es-419/w_china': [0, 400, 500],
        }),
      });

      final catalog = ContentCatalog(
        legacyFiles.call,
        fetchSplit: splitFiles.call,
      );
      await catalog.load();

      expect(catalog.languageInheritanceChain, ['es', 'es-419']);
      expect(catalog.wordTable, {
        'casa': 'casa',
        'puerta': 'puerta',
        'china': 'naranja',
        'guineo': 'plátano',
        'bizcocho': 'pastel',
      });
      expect(catalog.resolveWord('china'), 'naranja');
      expect(catalog.resolveWord('guineo'), 'plátano');
      expect(catalog.resolveWord('bizcocho'), 'pastel');
      expect(catalog.resolveWord('casa'), 'casa');
      expect(catalog.resolveWord('puerta'), 'puerta');

      // Untouched story loads cleanly from base lines/es/la-lluvia.json.
      final lluvia = await catalog.story('la-lluvia');
      expect(lluvia['title'], 'La lluvia');
      expect(lluvia['place'], 'La casa');
      expect(lluvia['clips'], {
        'esta_casa': {'who': 'narr', 'text': 'Esta es la casa.'},
      });
      expect((lluvia['palabras'] as Map)['china'], 'naranja');

      // Overridden story merges only overridden fields and keeps untouched clips/names.
      final bizcocho = await catalog.story('el-bizcocho');
      expect(bizcocho['title'], 'El pastel');
      expect(bizcocho['place'], 'La casa');
      expect(bizcocho['focus_words'], ['pastel', 'naranja']);
      expect(bizcocho['names'], {
        'bizcocho': 'un_bizcocho',
        'casa': 'casa_abuela',
      });
      expect(bizcocho['palabras'], {
        'casa': 'casa',
        'puerta': 'puerta',
        'china': 'naranja',
        'guineo': 'plátano',
        'bizcocho': 'pastel',
      });
      expect(bizcocho['clips'], {
        'tiene_bizcocho': {
          'who': 'narr',
          'habla': 'abuela',
          'text': 'Abuela tiene un pastel.',
        },
        'quieres_china': {
          'who': 'narr',
          'habla': 'abuela',
          'text': '¿Quieres naranja?',
        },
        'casa_abuela': {'who': 'narr', 'text': 'Es la casa de abuela.'},
        'extra_419': {'who': 'narr', 'text': 'Un jugo de naranja.'},
      });

      // Review sets: overridden cual-fruta + untouched cual-casa.
      expect(
        [for (final p in catalog.pairs) p.word],
        ['casa', 'naranja', 'plátano'],
      );
      expect(catalog.pairFor('naranja')!.say, 'c_china');
      expect(catalog.pairFor('platano')!.say, 'c_guineo');
      expect(catalog.clip('c_china')!.text, 'Es una naranja.');

      // palabras-solas inherits w_casa and overrides w_china.
      expect(catalog.clip('w_casa')!.text, 'Casa.');
      expect(catalog.clip('w_china')!.text, 'Naranja.');

      // linesWith finds overridden text and clips recorded only under es-419/<clipId>.
      final heard = await catalog.linesWith('naranja', ['el-bizcocho']);
      expect([
        for (final h in heard) h.clipId,
      ], containsAll(['quieres_china', 'extra_419']));
      expect(
        heard.firstWhere((h) => h.clipId == 'quieres_china').text,
        '¿Quieres naranja?',
      );
      expect(
        heard.firstWhere((h) => h.clipId == 'extra_419').text,
        'Un jugo de naranja.',
      );
    });

    test('supports 3-level inheritance chain and per-story extends without words.json extends', () async {
      // 3-level chain: es-MX -> es-419 -> es, where es-419 skips la-lluvia and es-MX overrides it.
      final multiFiles = Files({
        ...baseEsSplitFiles(),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
          'words': {'china': 'naranja', 'guineo': 'plátano'},
        }),
        'lines/es-MX/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-MX',
          'extends': 'es-419',
          'words': {'guineo': 'banana', 'bizcocho': 'pastel'},
        }),
        'lines/es-MX/la-lluvia.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es-MX',
          'title': 'La lluvia (MX)',
        }),
      });
      final multiCatalog = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-MX')),
        }).call,
        fetchSplit: multiFiles.call,
      );
      await multiCatalog.load();
      expect(multiCatalog.languageInheritanceChain, ['es', 'es-419', 'es-MX']);
      expect(multiCatalog.wordTable, {
        'casa': 'casa',
        'puerta': 'puerta',
        'china': 'naranja',
        'guineo': 'banana',
        'bizcocho': 'pastel',
      });
      final lluviaMx = await multiCatalog.story('la-lluvia');
      expect(lluviaMx['title'], 'La lluvia (MX)');
      expect(lluviaMx['clips'], {
        'esta_casa': {'who': 'narr', 'text': 'Esta es la casa.'},
      });

      // Per-story "extends" when words.json is absent.
      final perStoryFiles = Files({
        'games/cual-casa.json': baseEsSplitFiles()['games/cual-casa.json']!,
        'lines/es/cual-casa.json':
            baseEsSplitFiles()['lines/es/cual-casa.json']!,
        'lines/es-419/cual-casa.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-casa',
          'lang': 'es-419',
          'extends': 'es',
          'clips': {
            'c_casa': {'text': 'Aquí está la casa.'},
          },
        }),
        'games/cual-fruta.json': baseEsSplitFiles()['games/cual-fruta.json']!,
        'lines/es-419/cual-fruta.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-fruta',
          'lang': 'es-419',
          'title': '¿Cuál?',
          'clips': {
            'c_china': {'who': 'narr', 'text': 'Es una naranja.'},
            'c_guineo': {'who': 'narr', 'text': 'Es un plátano.'},
          },
          'item_words': ['naranja', 'plátano'],
        }),
      });
      final perStoryCatalog = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 1,
            'clips': ['c_casa', 'es-419/c_casa', 'c_china', 'c_guineo'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'es-419/c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
          }),
        }).call,
        fetchSplit: perStoryFiles.call,
      );
      await perStoryCatalog.load();
      expect(perStoryCatalog.languageInheritanceChain, ['es-419']);
      expect(perStoryCatalog.clip('c_casa')!.text, 'Aquí está la casa.');
    });

    test('dialect-scoped clip audio resolves root-prefixed, per-dialect manifest, fallback, and incomplete entries', () async {
      // 1. Partial regional re-recording via <dialect>/<clipId> in root ready/marcas.
      final rootPrefixedCatalog = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 11,
            'clips': ['c_casa', 'c_china', 'es-419/c_china'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [10, 500, 600],
            'c_china': [20, 500, 600],
            'es-419/c_china': [30, 700, 800],
          }),
        }).call,
        fetchSplit: Files({
          ...baseEsSplitFiles(),
          'lines/es-419/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
          }),
        }).call,
      );
      await rootPrefixedCatalog.load();

      final regional = rootPrefixedCatalog.clip('c_china')!;
      expect(regional.url, 'audio/es-419/c_china.mp3?v=11');
      expect(regional.startMs, 30);
      expect(regional.endMs, 700);
      final untouched = rootPrefixedCatalog.clip('c_casa')!;
      expect(untouched.url, 'audio/c_casa.mp3?v=11');
      expect(untouched.startMs, 10);

      // 2. Full or partial dialect manifest via audio/es-419/ready.json + marcas.json,
      // including prefix normalization, fallback for absent clips, and incomplete entries.
      final dialectManifestCatalog = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 5,
            'clips': ['c_casa', 'c_china', 'c_guineo', 'esta_casa'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [1, 400, 500],
            'c_china': [2, 400, 500],
            'c_guineo': [3, 400, 500],
            'esta_casa': [4, 400, 500],
          }),
          'audio/es-419/ready.json': jsonEncode({
            'v': 42,
            'clips': ['c_china', 'es-419/c_guineo', 'esta_casa'],
          }),
          'audio/es-419/marcas.json': jsonEncode({
            'c_china': [100, 800, 900],
            'es-419/c_guineo': [200, 900, 1000],
            // Note: esta_casa is intentionally missing marks in dialect manifest!
          }),
        }).call,
        fetchSplit: Files({
          ...baseEsSplitFiles(),
          'lines/es-419/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
          }),
        }).call,
      );
      await dialectManifestCatalog.load();

      expect(
        dialectManifestCatalog.clip('c_china')!.url,
        'audio/es-419/c_china.mp3?v=42',
      );
      expect(dialectManifestCatalog.clip('c_china')!.startMs, 100);
      expect(
        dialectManifestCatalog.clip('c_guineo')!.url,
        'audio/es-419/c_guineo.mp3?v=42',
      );
      expect(dialectManifestCatalog.clip('c_guineo')!.startMs, 200);
      // Untouched clip not in es-419/ready.json falls back to base.
      expect(
        dialectManifestCatalog.clip('c_casa')!.url,
        'audio/c_casa.mp3?v=5',
      );
      expect(dialectManifestCatalog.clip('c_casa')!.startMs, 1);
      // Incomplete dialect entry (in ready without marks) falls back to base.
      expect(
        dialectManifestCatalog.clip('esta_casa')!.url,
        'audio/esta_casa.mp3?v=5',
      );
      expect(dialectManifestCatalog.clip('esta_casa')!.startMs, 4);
    });

    test('never falls back to ancestor/base audio when overlay changes spoken text (P1)', () async {
      // 1. 2-level es-419 -> es:
      // - c_bizcocho changes text in es-419 without an es-419 recording -> clip() is null and linesWith omits it.
      // - c_agua is untouched in es-419 -> falls back to base audio/c_agua.mp3.
      // - c_habla changes only non-text metadata ('habla') -> falls back to base audio/c_habla.mp3.
      // - w_china in palabras-solas changes text without es-419 recording -> clip() is null.
      final split2 = Files({
        ...baseEsSplitFiles(),
        'games/el-bizcocho.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'el-bizcocho',
          'scene': 'frente',
          'beats': const <Object?>[],
          'final': const <Object?>[],
          'leer': ['c_bizcocho', 'c_agua', 'c_habla'],
        }),
        'lines/es/el-bizcocho.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es',
          'title': 'El bizcocho',
          'clips': {
            'c_bizcocho': {
              'who': 'narr',
              'habla': 'abuela',
              'text': '¿Quieres bizcocho?',
            },
            'c_agua': {'who': 'narr', 'text': 'Toma agua.'},
            'c_habla': {'who': 'narr', 'habla': 'abuela', 'text': 'Es bueno.'},
          },
        }),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
        }),
        'lines/es-419/el-bizcocho.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es-419',
          'extends': 'es',
          'title': 'El pastel',
          'clips': {
            'c_bizcocho': {'text': '¿Quieres pastel?'},
            'c_habla': {'habla': 'mama', 'text': 'Es bueno.'},
          },
        }),
        'lines/es-419/palabras-solas.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'palabras-solas',
          'lang': 'es-419',
          'extends': 'es',
          'clips': {
            'w_china': {'text': 'Naranja.'},
          },
        }),
      });

      final catalog2 = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 3,
            'clips': [
              'c_casa',
              'c_china',
              'c_guineo',
              'c_bizcocho',
              'c_agua',
              'c_habla',
              'w_casa',
              'w_china',
            ],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
            'c_bizcocho': [10, 700, 800],
            'c_agua': [20, 700, 800],
            'c_habla': [30, 700, 800],
            'w_casa': [40, 400, 500],
            'w_china': [50, 400, 500],
          }),
        }).call,
        fetchSplit: split2.call,
      );
      await catalog2.load();

      // palabras-solas: overridden w_china without es-419 recording returns null; untouched w_casa falls back.
      expect(catalog2.clip('w_china'), isNull);
      expect(catalog2.clip('w_casa')!.url, 'audio/w_casa.mp3?v=3');

      // Load story and verify text-changed clip is suppressed while untouched & metadata-only clips fall back.
      await catalog2.story('el-bizcocho');
      expect(catalog2.clip('c_bizcocho'), isNull);
      expect(catalog2.clip('c_agua')!.url, 'audio/c_agua.mp3?v=3');
      expect(catalog2.clip('c_habla')!.url, 'audio/c_habla.mp3?v=3');
      expect(catalog2.clip('c_habla')!.habla, 'mama');
      expect(await catalog2.linesWith('pastel', ['el-bizcocho']), isEmpty);
      final heardAgua = await catalog2.linesWith('agua', ['el-bizcocho']);
      expect([for (final h in heardAgua) h.clipId], ['c_agua']);

      // palabras-solas: when es-419/w_china IS recorded with marks, it resolves to es-419.
      final catalogSolasRecorded = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 3,
            'clips': ['c_casa', 'c_china', 'c_guineo', 'w_casa', 'w_china'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
            'w_casa': [40, 400, 500],
            'w_china': [50, 400, 500],
          }),
          'audio/es-419/ready.json': jsonEncode({
            'v': 12,
            'clips': ['w_china'],
          }),
          'audio/es-419/marcas.json': jsonEncode({
            'w_china': [60, 450, 550],
          }),
        }).call,
        fetchSplit: split2.call,
      );
      await catalogSolasRecorded.load();
      final solasClip = catalogSolasRecorded.clip('w_china')!;
      expect(solasClip.url, 'audio/es-419/w_china.mp3?v=12');
      expect(solasClip.text, 'Naranja.');

      // 2. 3-level es-MX -> es-419 -> es where es-419 changed c_guineo's text and es-MX did not:
      // - es-MX falls back to es-419/c_guineo when recorded.
      // - es-MX returns null if neither es-MX nor es-419 has a usable recording (never falls back to es/bare).
      final split3 = Files({
        ...baseEsSplitFiles(),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
        }),
        'lines/es-MX/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-MX',
          'extends': 'es-419',
        }),
        'lines/es-419/cual-fruta.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-fruta',
          'lang': 'es-419',
          'extends': 'es',
          'clips': {
            'c_guineo': {'text': 'Es un plátano.'},
          },
        }),
        'lines/es-MX/cual-fruta.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-fruta',
          'lang': 'es-MX',
          'extends': 'es-419',
          'clips': {
            'c_guineo': {'habla': 'danny'},
          },
        }),
      });

      final mxWith419Audio = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-MX')),
          'audio/ready.json': jsonEncode({
            'v': 5,
            'clips': ['c_casa', 'c_china', 'c_guineo'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
          }),
          'audio/es-419/ready.json': jsonEncode({
            'v': 21,
            'clips': ['c_guineo'],
          }),
          'audio/es-419/marcas.json': jsonEncode({
            'c_guineo': [15, 650, 750],
          }),
        }).call,
        fetchSplit: split3.call,
      );
      await mxWith419Audio.load();
      final mxGuineo = mxWith419Audio.clip('c_guineo')!;
      expect(mxGuineo.url, 'audio/es-419/c_guineo.mp3?v=21');
      expect(mxGuineo.text, 'Es un plátano.');
      expect(mxGuineo.habla, 'danny');

      final mxWithoutAncestorTextAudio = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-MX')),
          'audio/ready.json': jsonEncode({
            'v': 5,
            'clips': ['c_casa', 'c_china', 'c_guineo', 'es/c_guineo'],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
            'es/c_guineo': [0, 500, 600],
          }),
        }).call,
        fetchSplit: split3.call,
      );
      await mxWithoutAncestorTextAudio.load();
      expect(mxWithoutAncestorTextAudio.clip('c_guineo'), isNull);
    });

    test('linesWith omits clips listed in dialect ready.json without usable marks (P2)', () async {
      final splitFiles = Files({
        ...baseEsSplitFiles(),
        'games/el-bizcocho.json': jsonEncode({
          'format': splitGameFormat,
          'id': 'el-bizcocho',
          'scene': 'frente',
          'beats': const <Object?>[],
          'final': const <Object?>[],
          'leer': ['c_no_marks_manifest', 'c_no_marks_prefixed', 'c_valid'],
        }),
        'lines/es/el-bizcocho.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es',
          'title': 'El bizcocho',
          'clips': {
            'c_no_marks_manifest': {'who': 'narr', 'text': 'Tiene mango.'},
            'c_no_marks_prefixed': {'who': 'narr', 'text': 'Otro mango.'},
            'c_valid': {'who': 'narr', 'text': 'Un buen mango.'},
          },
        }),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
        }),
        'lines/es-419/el-bizcocho.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'el-bizcocho',
          'lang': 'es-419',
          'extends': 'es',
          'clips': {
            'c_no_marks_manifest': {'text': 'Tiene mango rico.'},
            'c_no_marks_prefixed': {'text': 'Otro mango rico.'},
            'c_valid': {'text': 'Un mango muy rico.'},
          },
        }),
      });

      final catalog = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          'audio/ready.json': jsonEncode({
            'v': 7,
            'clips': [
              'c_casa',
              'c_china',
              'c_guineo',
              'c_no_marks_manifest',
              'c_no_marks_prefixed',
              'es-419/c_no_marks_prefixed',
            ],
          }),
          'audio/marcas.json': jsonEncode({
            'c_casa': [0, 500, 600],
            'c_china': [0, 500, 600],
            'c_guineo': [0, 500, 600],
            'c_no_marks_manifest': [0, 500, 600],
            'c_no_marks_prefixed': [0, 500, 600],
            // Intentionally no marks for es-419/c_no_marks_prefixed!
          }),
          'audio/es-419/ready.json': jsonEncode({
            'v': 14,
            'clips': ['c_no_marks_manifest', 'c_valid'],
          }),
          'audio/es-419/marcas.json': jsonEncode({
            // Intentionally no marks for c_no_marks_manifest!
            'c_valid': [10, 600, 700],
          }),
        }).call,
        fetchSplit: splitFiles.call,
      );
      await catalog.load();

      final heard = await catalog.linesWith('mango', ['el-bizcocho']);
      expect([for (final h in heard) h.clipId], ['c_valid']);
      expect(catalog.clip('c_no_marks_manifest'), isNull);
      expect(catalog.clip('c_no_marks_prefixed'), isNull);
      expect(catalog.clip('c_valid')!.url, 'audio/es-419/c_valid.mp3?v=14');
    });

    test('error and safety cases: cycles, missing base, corrupt overlays, and zero extra fetches for non-overlay', () async {
      // 1. Circular extends in words.json leaves catalog.loaded == false.
      final circularWords = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
        }).call,
        fetchSplit: Files({
          'lines/es-419/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
          }),
          'lines/es/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es',
            'extends': 'es-419',
          }),
        }).call,
      );
      await expectLater(circularWords.load(), throwsFormatException);
      expect(circularWords.loaded, isFalse);

      // 2. Missing base words.json when extends is set fails load() cleanly.
      final missingBaseWords = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
        }).call,
        fetchSplit: Files({
          'lines/es-419/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es-419',
            'extends': 'es',
          }),
        }).call,
      );
      await expectLater(missingBaseWords.load(), throwsStateError);
      expect(missingBaseWords.loaded, isFalse);

      // 3. Circular extends in per-story lines throws FormatException.
      final perStoryCircularFiles = Files({
        'games/cual-casa.json': baseEsSplitFiles()['games/cual-casa.json']!,
        'lines/es-419/cual-casa.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-casa',
          'lang': 'es-419',
          'title': '¿Cuál?',
          'clips': {
            'c_casa': {'who': 'narr', 'text': 'Es la casa.'},
          },
          'item_words': ['casa'],
        }),
        'games/cual-fruta.json': baseEsSplitFiles()['games/cual-fruta.json']!,
        'lines/es-419/cual-fruta.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'cual-fruta',
          'lang': 'es-419',
          'title': '¿Cuál?',
          'clips': {
            'c_china': {'who': 'narr', 'text': 'Es una china.'},
            'c_guineo': {'who': 'narr', 'text': 'Es un guineo.'},
          },
          'item_words': ['china', 'guineo'],
        }),
        'games/la-lluvia.json': baseEsSplitFiles()['games/la-lluvia.json']!,
        'lines/es-419/la-lluvia.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es-419',
          'extends': 'es',
        }),
        'lines/es/la-lluvia.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es',
          'extends': 'es-419',
          'title': 'La lluvia',
          'clips': const <String, Object?>{},
        }),
      });
      final circularStory = ContentCatalog(
        Files({
          ...smallTree,
          'datos/curso.json': jsonEncode(dialectCurso('es-419')),
        }).call,
        fetchSplit: perStoryCircularFiles.call,
      );
      await circularStory.load();
      await expectLater(
        circularStory.story('la-lluvia'),
        throwsFormatException,
      );

      // 4. Corrupt overlay story file (broken JSON, schema error, conflicting extends)
      // throws FormatException and never silently falls back to base.
      for (final badOverlay in <String, String>{
        'broken json': '{not json',
        'schema error': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es-419',
          'unknown_key': true,
        }),
        'conflicting extends': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es-419',
          'extends': 'fr',
        }),
      }.entries) {
        final badOverlayCatalog = ContentCatalog(
          Files({
            ...smallTree,
            'datos/curso.json': jsonEncode(dialectCurso('es-419')),
          }).call,
          fetchSplit: Files({
            ...baseEsSplitFiles(),
            'lines/es-419/words.json': jsonEncode({
              'format': splitWordsFormat,
              'lang': 'es-419',
              'extends': 'es',
            }),
            'lines/es-419/la-lluvia.json': badOverlay.value,
          }).call,
        );
        await badOverlayCatalog.load();
        await expectLater(
          badOverlayCatalog.story('la-lluvia'),
          throwsFormatException,
          reason: badOverlay.key,
        );
      }

      // 5. Missing base story file when overlay exists throws without falling back to legacy.
      final splitNoBaseStory = Files({
        ...baseEsSplitFiles()..remove('lines/es/la-lluvia.json'),
        'lines/es-419/words.json': jsonEncode({
          'format': splitWordsFormat,
          'lang': 'es-419',
          'extends': 'es',
        }),
        'lines/es-419/la-lluvia.json': jsonEncode({
          'format': splitLinesFormat,
          'id': 'la-lluvia',
          'lang': 'es-419',
          'extends': 'es',
          'title': 'Overlay without base',
        }),
      });
      final legacyWithLluvia = Files({
        ...smallTree,
        'datos/curso.json': jsonEncode(dialectCurso('es-419')),
      });
      final missingBaseCatalog = ContentCatalog(
        legacyWithLluvia.call,
        fetchSplit: splitNoBaseStory.call,
      );
      await missingBaseCatalog.load();
      await expectLater(
        missingBaseCatalog.story('la-lluvia'),
        throwsStateError,
      );
      expect(legacyWithLluvia.calls, isNot(contains('cuentos/la-lluvia.json')));

      // 6. Non-overlay es / fr with fetchSplit makes ZERO extra audio/<lang>/ready.json fetches.
      final nonOverlayLegacy = Files(smallTree);
      final nonOverlayCatalog = ContentCatalog(
        nonOverlayLegacy.call,
        fetchSplit: Files({
          'lines/es/words.json': jsonEncode({
            'format': splitWordsFormat,
            'lang': 'es',
            'words': {'puerta': 'puerta'},
          }),
        }).call,
      );
      await nonOverlayCatalog.load();
      expect(nonOverlayCatalog.languageInheritanceChain, ['es']);
      expect(nonOverlayLegacy.calls, isNot(contains('audio/es/ready.json')));
      expect(nonOverlayLegacy.calls, isNot(contains('audio/es/marcas.json')));
    });
  });
}
