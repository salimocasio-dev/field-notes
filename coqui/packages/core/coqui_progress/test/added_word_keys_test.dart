import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _now = 1772452800000;
const _day = 86400000;
const _retry = 600000;

Map<String, dynamic> _words(PalabrasStore store) =>
    store.raw['palabras'] as Map<String, dynamic>;

AddedWord _added(String word) => AddedWord(word: word, addedAt: _now);

void main() {
  test('display spelling shares the added, story, and Town schedule', () {
    final store = PalabrasStore(MemoryKeyValueStore(), SettableClock(_now));
    final entry = AddedWord(
      word: 'Aceite',
      meaning: 'oil',
      source: AddedWordSource.video,
      sourceTitle: 'A clip',
      addedAt: _now,
    );
    expect(store.addAddedWord(entry), entry);
    expect(store.addAddedWord(_added('aceite')), entry);
    expect(store.addedWords, [entry]);
    expect(store.due(Skill.ear), ['aceite']);
    expect(store.word('Aceite'), isNull);

    expect(store.heard(' Aceite ').ear.due, _now);
    store.storyFinished(
      StoryResult(
        id: 'story',
        focusWords: ['ACEITE'],
        log: [Decision(word: 'Aceite', ok: true, ms: 500)],
      ),
    );
    // A story return is a regular review, which records an acierto and stage 3.
    final review = store.word('aceite')!;
    expect(review.oida, 2);
    expect(review.ear.etapa, 3);
    expect(review.ear.n, 1);
    expect(review.ear.aciertos, [_now]);
    store.markMet(' Aceite ');
    expect(store.isMet('ACEITE'), isTrue);
    expect(store.needsSessionRecheck('Aceite'), isTrue);
    store.markMet('aceite');
    store.answer('Aceite', Skill.mouth, ok: true);
    expect(store.isFullyLearned(' ACEITE '), isTrue);
    expect(store.openForSpeaking('Aceite'), isTrue);
    expect(_words(store).keys, ['aceite']);
  });

  test('accented and unaccented display forms keep separate schedules', () {
    final store = PalabrasStore(MemoryKeyValueStore(), SettableClock(_now));
    store.addAddedWord(_added('Papa'));
    store.addAddedWord(_added('Papá'));
    store.answer('PAPA', Skill.ear, ok: true);
    expect(_words(store).keys, ['papa', 'papá']);
    expect(store.word('papa')!.ear.n, 1);
    expect(store.word('papá')!.ear.n, 0);
    expect(store.due(Skill.ear), ['papá']);
  });

  test('adding a word moves a live alias before trying to schedule it', () {
    final store = PalabrasStore(MemoryKeyValueStore(), SettableClock(_now));
    final ear = store.answer('Aceite', Skill.ear, ok: false, intro: true);
    store.addAddedWord(_added('ACEITE'));

    expect(_words(store).keys, ['aceite']);
    expect(store.word('aceite')!.ear.toJson(), ear.toJson());
    expect(store.removeAddedWord('Aceite'), isTrue);
    expect(store.word('aceite')!.ear.toJson(), ear.toJson());
  });

  test('removing a folded word clears only its synthetic ear', () {
    final kv = MemoryKeyValueStore(
      key: PalabrasStore.storageKey,
      stored: jsonEncode({
        'palabras': {
          'Aceite': {
            'w': 'Aceite',
            'agregada': 1,
            'oida': 0,
            'ear': {'etapa': 1, 'gap': 1, 'due': _now},
          },
          'aceite': {
            'w': 'aceite',
            'mouth': {'etapa': 3, 'n': 1, 'bien': 1, 'ultima': _now},
          },
        },
        'addedWords': [_added('Aceite').toJson()],
      }),
    );
    final store = PalabrasStore(kv, SettableClock(_now));
    expect(store.due(Skill.ear), ['aceite']);

    expect(store.removeAddedWord('ACEITE'), isTrue);
    final record = store.word('aceite')!;
    expect(record.mouth.bien, 1);
    expect(record.ear.isUntouched, isTrue);
  });

  test(
    'a heard ear keeps its due date over a synthetic ear on a review tie',
    () {
      const storyDue = _now + _day;
      final kv = MemoryKeyValueStore(
        key: PalabrasStore.storageKey,
        stored: jsonEncode({
          'palabras': {
            'aceite': {
              'w': 'aceite',
              'agregada': 1,
              'oida': 0,
              'ear': {'etapa': 1, 'gap': 1, 'due': _now, 'n': 0, 'ultima': 0},
            },
            'Aceite': {
              'w': 'Aceite',
              'oida': 1,
              'ear': {
                'etapa': 1,
                'gap': 1,
                'due': storyDue,
                'n': 0,
                'ultima': 0,
              },
            },
          },
          'addedWords': [_added('Aceite').toJson()],
        }),
      );
      final store = PalabrasStore(kv, SettableClock(_now));
      expect(_words(store).keys, ['aceite']);
      expect(store.word('aceite')!.ear.due, storyDue);

      expect(store.removeAddedWord('Aceite'), isTrue);
      expect(store.word('aceite')!.oida, 1);
      expect(store.word('aceite')!.ear.due, storyDue);
    },
  );

  for (final useImport in [false, true]) {
    test(
      'folds independent skill schedules on ${useImport ? 'import' : 'load'}',
      () {
        const recent = _now - _day;
        const older = _now - 2 * _day;
        const first = _now - 5 * _day;
        const park = recent + 7 * _day;
        final entry = _added('Aceite');
        final backup = jsonEncode({
          'palabras': {
            'aceite': {
              'w': 'aceite',
              'primera': _now,
              'agregada': 1,
              'ear': {'etapa': 1, 'gap': 1, 'due': _now, 'n': 0, 'bien': 0},
            },
            'Aceite': {
              'w': 'Aceite',
              'primera': first,
              'oida': 5,
              'met': 1,
              'ear': {
                'etapa': 4,
                'ultima': older,
                'n': 5,
                'bien': 4,
                'aciertos': [first, older],
                'earExtra': [1],
              },
              'mouth': {
                'etapa': 3,
                'ultima': recent,
                'gap': 2.5,
                'n': 2,
                'bien': 2,
                'aciertos': [recent],
              },
              'extraWordField': 'keep',
            },
            ' ACEITE ': {
              'w': ' ACEITE ',
              'primera': 0,
              'oida': 2,
              'met': 1,
              'recheck': true,
              'ear': {
                'etapa': 2,
                'ultima': recent,
                'gap': 1.5,
                'due': park,
                'aparcada': park,
                'marca': 1,
                'seguidas': 0,
                'n': 3,
                'bien': 1,
                'aciertos': [older - _day],
              },
              'mouth': {
                'etapa': 4,
                'ultima': older,
                'gap': 6,
                'n': 5,
                'bien': 4,
                'aciertos': [older],
              },
              'read': {'etapa': 1, 'n': 1, 'bien': 1},
            },
          },
          'addedWords': [entry.toJson()],
          'extra': ['Casa', 'A goal'],
        });
        final clock = SettableClock(_now);
        final kv = MemoryKeyValueStore(
          key: PalabrasStore.storageKey,
          stored: useImport ? null : backup,
        );
        final store = PalabrasStore(kv, clock, courseWords: ['Casa']);
        if (useImport) store.import(backup);

        expect(kv.writes, 1);
        expect(_words(store).keys, ['aceite', 'casa']);
        expect(store.added, ['A goal']);
        expect(store.addedWord('ACEITE'), entry);
        expect(store.addedWord('casa')!.word, 'Casa');
        expect(store.word('casa')!.read, isNull);
        final raw = _words(store)['aceite'] as Map<String, dynamic>;
        expect(raw['extraWordField'], 'keep');
        expect(raw['ear']['earExtra'], [1]);
        expect(store.isMet('Aceite'), isTrue);
        expect(store.needsSessionRecheck('Aceite'), isFalse);
        final record = store.word('aceite')!;
        expect(record.w, 'aceite');
        expect(record.primera, first);
        expect(record.oida, 7);
        expect(record.ear.etapa, 2);
        expect(record.ear.gap, 1.5);
        expect(record.ear.due, recent + _retry);
        expect(record.ear.aparcada, 0);
        expect(record.ear.marca, 1);
        expect(record.ear.n, 8);
        expect(record.ear.bien, 5);
        expect(record.ear.aciertos, [first, older - _day, older]);
        expect(record.mouth.etapa, 3);
        expect(record.mouth.gap, 2.5);
        expect(record.mouth.n, 7);
        expect(record.mouth.bien, 6);
        expect(record.mouth.aciertos, [older, recent]);
        expect(record.read!.n, 1);

        final reloaded = PalabrasStore(kv, clock, courseWords: ['Casa']);
        expect(reloaded.export(), store.export());
        expect(kv.writes, 1);
        expect(reloaded.removeAddedWord('Aceite'), isTrue);
        expect(reloaded.word('aceite')!.toJson(), record.toJson());
        expect(reloaded.removeAddedWord('Casa'), isTrue);
        expect(_words(reloaded).keys, ['aceite']);
      },
    );
  }

  test('shared load folds case duplicates and keeps unrelated spellings', () {
    final storageKey = PalabrasStore.storageKeyFor('es');
    final kv = MemoryKeyValueStore(
      key: storageKey,
      stored: jsonEncode({
        'palabras': {
          'ACEITE': {
            'w': 'ACEITE',
            'ear': {'etapa': 3, 'ultima': _now, 'bien': 3, 'due': _now + 3},
            'mouth': {'etapa': 3, 'ultima': _now, 'bien': 4, 'due': _now + 4},
          },
          'Aceite': {
            'w': 'Aceite',
            'ear': {'etapa': 3, 'ultima': _now, 'bien': 3, 'due': _now + 3},
            'mouth': {'etapa': 3, 'ultima': _now, 'bien': 4, 'due': _now + 4},
          },
          'aceite': {
            'w': 'aceite',
            'ear': {'etapa': 3, 'ultima': _now, 'bien': 5, 'due': _now + 5},
            'mouth': {'etapa': 3, 'ultima': _now, 'bien': 4, 'due': _now + 5},
          },
          ' CAMA ': {'w': ' CAMA '},
          'cama': {'w': 'cama'},
          'Pan': {'w': 'Pan'},
          '  HACE\tCALOR ': {'w': '  HACE\tCALOR ', 'oida': 1},
        },
        'addedWords': [_added('Hace calor').toJson()],
      }),
    );
    kv.data[PalabrasStore.sharedStorageKey] = '{"idiomas":["es"]}';
    final clock = SettableClock(_now);
    final stores = ProgressStores(kv, clock);
    addTearDown(stores.dispose);
    final store = stores.forLanguage(Language.spanish);

    expect(kv.writes, 1);
    expect(_words(store).keys, [
      'aceite',
      ' CAMA ',
      'cama',
      'Pan',
      'hace calor',
    ]);
    expect(store.word('hace calor')!.w, 'hace calor');
    expect(store.word('hace calor')!.oida, 1);
    final aceite = store.word('aceite')!;
    expect(aceite.ear.bien, 11);
    expect(aceite.ear.due, _now + 5);
    expect(aceite.mouth.bien, 12);
    expect(aceite.mouth.due, _now + 5);
    expect(aceite.read, isNull);
    expect(
      PalabrasStore(kv, clock, language: Language.spanish).export(),
      store.export(),
    );
    expect(kv.writes, 1);
  });

  test('does not overwrite malformed destinations or move empty keys', () {
    final words = {
      'Aceite': {'w': 'Aceite', 'oida': 1},
      'aceite': null,
      '   ': {'w': ' '},
      'Pan': {'w': 'Pan'},
      'pan': {'w': false},
    };
    final kv = MemoryKeyValueStore(
      key: PalabrasStore.storageKey,
      stored: jsonEncode({
        'palabras': words,
        'addedWords': [_added('Aceite').toJson()],
      }),
    );
    final store = PalabrasStore(kv, SettableClock(_now));
    expect(_words(store), words);
    expect(kv.writes, 0);
    store.addAddedWord(_added('Pan'));
    expect(_words(store), words);
  });
}
