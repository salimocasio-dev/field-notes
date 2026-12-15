import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z
const _dayMs = 86400000;
const _tenMinMs = 10 * 60000;

Language _arabicLanguage() => Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'agent_arabic_test',
  micWords: const {
    'ready': 'اضغط وتكلم',
    'listening': 'أسمعك',
    'thinking': 'لحظة',
    'theySpeak': 'اسمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'المكتبة',
    'words': 'الكلمات',
    'map': 'الخريطة',
    'speak': 'تكلم',
    'me': 'أنا',
  },
);

Future<int> _countEvents(Stream<void> stream, void Function() act) async {
  var count = 0;
  final sub = stream.listen((_) => count++);
  act();
  await pumpEventQueue();
  await sub.cancel();
  return count;
}

ReviewPair _pair(String word) => ReviewPair(
  word: word,
  say: 'pair-$word',
  scene: 'frente',
  yes: PictureSpec(cam: [0, 0, 1]),
  no: PictureSpec(cam: [1, 0, 1]),
);

RepasoServing _servingFor(
  ProgressStore progress, {
  List<RepasoWord>? words,
  List<ReviewPair>? pairs,
}) {
  final data = RepasoData(
    sentences: const [],
    words:
        words ??
        [
          RepasoWord(
            word: 'casa',
            place: 'frente',
            scoring: RepasoScoring.cual,
            solo: 'solo-casa',
            meaning: 'house',
            pairLines: [RepasoPairLine(clip: 'cual-casa', text: 'la casa')],
          ),
          RepasoWord(
            word: 'mesa',
            place: 'frente',
            scoring: RepasoScoring.queOyes,
            solo: 'solo-mesa',
            meaning: 'table',
          ),
          RepasoWord(
            word: 'agua',
            place: 'frente',
            scoring: RepasoScoring.queOyes,
            solo: 'solo-agua',
            meaning: 'water',
          ),
          RepasoWord(
            word: 'papá',
            place: 'frente',
            scoring: RepasoScoring.queOyes,
            solo: 'solo-papa',
            meaning: 'dad',
          ),
          RepasoWord(
            word: 'buenos días',
            place: 'frente',
            scoring: RepasoScoring.queOyes,
            solo: 'solo-buenos-dias',
            meaning: 'good morning',
          ),
        ],
  );
  return RepasoServing(
    data: data,
    progress: progress,
    pairs: pairs ?? [_pair('casa')],
  );
}

void main() {
  final arabic = _arabicLanguage();

  group('contract conformance', () {
    test('PalabrasStore implements AddedWordsProgressStore in legacy and multi-language modes', () {
      final legacy = PalabrasStore(MemoryKeyValueStore(), SettableClock(_t0));
      expect(legacy, isA<AddedWordsProgressStore>());

      final stores = ProgressStores(
        MemoryKeyValueStore(),
        SettableClock(_t0),
        languages: [arabic],
      );
      final es = stores.forLanguage(Language.spanish);
      final ar = stores.forLanguage(arabic);
      expect(es, isA<AddedWordsProgressStore>());
      expect(ar, isA<AddedWordsProgressStore>());

      final ProgressStore asProgress = es;
      expect(asProgress.supportsAddedWords, isTrue);
      expect(asProgress.addedWords, isEmpty);
      expect(asProgress.isAddedWord('zapato'), isFalse);

      final added = asProgress.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
      );
      expect(added.word, 'zapato');
      expect(asProgress.isAddedWord('ZAPATO'), isTrue);
      expect(asProgress.addedWord('zapato')?.meaning, 'shoe');

      final edited = asProgress.editAddedWord(
        'Zapato',
        meaning: 'sneaker',
        sentence: 'Me pongo el zapato.',
      );
      expect(edited?.meaning, 'sneaker');
      expect(edited?.sentence, 'Me pongo el zapato.');

      expect(asProgress.removeAddedWord('zapato'), isTrue);
      expect(asProgress.addedWords, isEmpty);
    });
  });

  group('empty store and backwards compatibility', () {
    test('empty store and existing saves without addedWords do zero writes and stay byte-identical', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      expect(kv.writes, 0);
      expect(store.raw.containsKey('addedWords'), isFalse);
      expect(store.addedWords, isEmpty);
      expect(store.addedWord('casa'), isNull);
      expect(store.isAddedWord('casa'), isFalse);
      expect(kv.writes, 0);

      final jsStore = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
        palabrasJsLevel: true,
      );
      expect(
        jsStore.export(),
        '{"palabras":{},"dias":{},"cuentos":{},'
        '"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},"minutos":0,"v":1}',
      );
      expect(jsStore.addedWords, isEmpty);

      final existingJson = jsonEncode({
        'palabras': {
          'casa': {
            'w': 'casa',
            'primera': _t0 - _dayMs,
            'oida': 1,
            'ear': {
              'etapa': 1,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 1,
              'due': _t0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
        },
        'dias': {},
        'cuentos': {},
        'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
        'minutos': 0,
        'v': 1,
      });
      final legacyKv = MemoryKeyValueStore(
        stored: existingJson,
        key: PalabrasStore.storageKey,
      );
      final loadedJs = PalabrasStore(
        legacyKv,
        SettableClock(_t0),
        palabrasJsLevel: true,
      );
      expect(legacyKv.writes, 0);
      expect(loadedJs.addedWords, isEmpty);
      expect(loadedJs.raw.containsKey('addedWords'), isFalse);
      expect(loadedJs.export(), existingJson);
    });
  });

  group('adding words makes them due today immediately', () {
    test('known course word and unknown word with meaning are immediately due today (including addedAt == 0)', () {
      final clock = SettableClock(_t0);
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, clock);

      final courseAdded = store.addAddedWord(
        AddedWord(word: 'casa', source: AddedWordSource.typed, addedAt: 0),
      );
      final unknownAdded = store.addAddedWord(
        AddedWord(
          word: 'chiringa',
          meaning: 'kite',
          sentence: 'Vuela la chiringa.',
          source: AddedWordSource.video,
          sourceTitle: 'En la playa',
          addedAt: 0,
        ),
      );

      expect(courseAdded.addedAt, 0);
      expect(unknownAdded.addedAt, 0);
      expect(kv.writes, 2);

      expect(store.due(Skill.ear), containsAll(['casa', 'chiringa']));

      final casaRec = store.word('casa');
      expect(casaRec, isNotNull);
      expect(casaRec!.ear.etapa, 1);
      expect(casaRec.ear.gap, 1);
      expect(casaRec.ear.due, _t0);

      final chiringaRec = store.word('chiringa');
      expect(chiringaRec, isNotNull);
      expect(chiringaRec!.ear.etapa, 1);
      expect(chiringaRec.ear.gap, 1);
      expect(chiringaRec.ear.due, _t0);

      final serving = _servingFor(store);
      expect(serving.dueToday(atMs: _t0), containsAll(['casa', 'chiringa']));
      expect(serving.dueTodayCount(atMs: _t0), 2);
      expect(serving.isDueToday('casa', atMs: _t0), isTrue);
      expect(serving.isDueToday('chiringa', atMs: _t0), isTrue);
    });
  });

  group('normal scheduler timing after first review', () {
    test('fast right answer sets etapa 3, gap 2.5, due t + 2.5 days, then scales normally', () {
      final clock = SettableClock(_t0);
      final store = PalabrasStore(MemoryKeyValueStore(), clock);
      store.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
      );

      final first = store.answer('zapato', Skill.ear, ok: true, ms: 800);
      expect(first.etapa, 3);
      expect(first.gap, 2.5);
      final firstDue = (_t0 + 2.5 * _dayMs).round();
      expect(first.due, firstDue);
      expect(store.due(Skill.ear), isEmpty);

      final servingNow = _servingFor(store);
      expect(servingNow.dueToday(atMs: _t0), isNot(contains('zapato')));

      clock.now = firstDue;
      expect(store.due(Skill.ear), ['zapato']);
      expect(_servingFor(store).dueToday(atMs: firstDue), contains('zapato'));

      final second = store.answer('zapato', Skill.ear, ok: true, ms: 800);
      expect(second.etapa, 3);
      expect(second.gap, 6.25);
      expect(second.due, firstDue + 6.25 * _dayMs);
    });

    test('slow right answer sets etapa 3, gap 1, due t + 1 day', () {
      final clock = SettableClock(_t0);
      final store = PalabrasStore(MemoryKeyValueStore(), clock);
      store.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
      );

      final rec = store.answer('zapato', Skill.ear, ok: true, ms: 3000);
      expect(rec.etapa, 3);
      expect(rec.gap, 1);
      expect(rec.due, _t0 + _dayMs);
      expect(store.due(Skill.ear), isEmpty);

      clock.now = _t0 + _dayMs;
      expect(store.due(Skill.ear), ['zapato']);
    });

    test('wrong answer sets fallos 1, gap 1, due t + 10 min', () {
      final clock = SettableClock(_t0);
      final store = PalabrasStore(MemoryKeyValueStore(), clock);
      store.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
      );

      final rec = store.answer('zapato', Skill.ear, ok: false);
      expect(rec.fallos, 1);
      expect(rec.gap, 1);
      expect(rec.due, _t0 + _tenMinMs);
      expect(store.due(Skill.ear), isEmpty);

      clock.now = _t0 + _tenMinMs;
      expect(store.due(Skill.ear), ['zapato']);
    });
  });

  group('persistence, export/import, and reset', () {
    test('all AddedWord fields and sources persist across restart, export/import, and clear on reset', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      final entries = [
        AddedWord(
          word: 'zapato',
          meaning: 'shoe',
          sentence: 'El zapato es rojo.',
          source: AddedWordSource.typed,
          addedAt: _t0,
        ),
        AddedWord(
          word: 'ola',
          meaning: 'wave',
          sentence: 'Mira la ola.',
          source: AddedWordSource.video,
          sourceTitle: 'La playa',
          addedAt: _t0 + 1,
        ),
        AddedWord(
          word: 'cuento',
          meaning: 'story',
          sentence: 'Leo un cuento.',
          source: AddedWordSource.text,
          sourceTitle: 'Mi libro',
          addedAt: _t0 + 2,
        ),
        AddedWord(
          word: 'casa',
          source: AddedWordSource.migrated,
          addedAt: _t0 + 3,
        ),
      ];
      for (final entry in entries) {
        store.addAddedWord(entry);
      }

      final reloaded = PalabrasStore(kv, SettableClock(_t0));
      expect(reloaded.addedWords, entries);

      final exported = reloaded.export();
      final importKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final imported = PalabrasStore(importKv, SettableClock(_t0));
      imported.import(exported);
      expect(imported.addedWords, entries);
      expect(imported.due(Skill.ear), ['zapato', 'ola', 'cuento', 'casa']);

      imported.reset();
      expect(imported.addedWords, isEmpty);
      expect(imported.raw.containsKey('addedWords'), isFalse);
      expect(imported.words, isEmpty);
      expect(imported.due(Skill.ear), isEmpty);

      final afterReset = PalabrasStore(importKv, SettableClock(_t0));
      expect(afterReset.addedWords, isEmpty);
    });
  });

  group('deduplication and blank inputs', () {
    test('deduplicates by addedWordKey while keeping accents distinct and ignoring blanks', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      final first = AddedWord(
        word: 'Zapato',
        meaning: 'shoe',
        source: AddedWordSource.typed,
        addedAt: _t0,
      );
      expect(store.addAddedWord(first), first);
      final writesAfterFirst = kv.writes;

      // Exact, case-only, outer and internal whitespace duplicates return first unchanged.
      for (final dupWord in ['Zapato', 'zapato', '  ZAPATO  ']) {
        var returned = first;
        final events = await _countEvents(store.changes, () {
          returned = store.addAddedWord(
            AddedWord(
              word: dupWord,
              meaning: 'different meaning',
              source: AddedWordSource.video,
              addedAt: _t0 + 999,
            ),
          );
        });
        expect(returned, first);
        expect(kv.writes, writesAfterFirst);
        expect(events, 0);
      }

      // Multi-word internal whitespace deduplication.
      final phrase = AddedWord(
        word: 'hace calor',
        meaning: 'it is hot',
        addedAt: _t0 + 1,
      );
      store.addAddedWord(phrase);
      final writesAfterPhrase = kv.writes;
      final dupPhraseEvents = await _countEvents(store.changes, () {
        final returned = store.addAddedWord(
          AddedWord(
            word: '  HACE   \t calor  ',
            meaning: 'hot',
            addedAt: _t0 + 2,
          ),
        );
        expect(returned, phrase);
      });
      expect(kv.writes, writesAfterPhrase);
      expect(dupPhraseEvents, 0);

      // Accents stay distinct: papa != papá.
      final papa = store.addAddedWord(
        AddedWord(word: 'papa', meaning: 'potato', addedAt: _t0 + 3),
      );
      final papaAccented = store.addAddedWord(
        AddedWord(word: 'papá', meaning: 'dad', addedAt: _t0 + 4),
      );
      expect(store.addedWords, [first, phrase, papa, papaAccented]);
      expect(store.addedWord('PAPA'), papa);
      expect(store.addedWord('PAPÁ'), papaAccented);

      // Blank lookups, edits, and removes do 0 writes.
      final writesBeforeBlanks = kv.writes;
      final blankEvents = await _countEvents(store.changes, () {
        expect(store.addedWord('   '), isNull);
        expect(store.editAddedWord('   ', meaning: 'x'), isNull);
        expect(store.removeAddedWord(' \t '), isFalse);
      });
      expect(kv.writes, writesBeforeBlanks);
      expect(blankEvents, 0);
    });
  });

  group('editAddedWord', () {
    test('updates, clears, preserves on null, no-ops when unchanged, and survives restart', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      store.addAddedWord(
        AddedWord(
          word: 'Zapato',
          meaning: 'shoe',
          sentence: 'El zapato.',
          addedAt: _t0,
        ),
      );

      // Absent returns null with 0 writes and 0 events.
      final writesBeforeAbsent = kv.writes;
      final absentEvents = await _countEvents(store.changes, () {
        expect(store.editAddedWord('nada', meaning: 'nothing'), isNull);
      });
      expect(kv.writes, writesBeforeAbsent);
      expect(absentEvents, 0);

      // Update meaning via case-insensitive lookup while preserving sentence.
      final updatedMeaning = store.editAddedWord('  zapato ', meaning: 'boot');
      expect(updatedMeaning?.meaning, 'boot');
      expect(updatedMeaning?.sentence, 'El zapato.');

      // Unchanged no-op does 0 writes and 0 events.
      final writesBeforeNoop = kv.writes;
      final noopEvents = await _countEvents(store.changes, () {
        expect(store.editAddedWord('ZAPATO'), updatedMeaning);
        expect(store.editAddedWord('zapato', meaning: 'boot'), updatedMeaning);
      });
      expect(kv.writes, writesBeforeNoop);
      expect(noopEvents, 0);

      // Clear sentence via whitespace, clear meaning via flag.
      final clearedSentence = store.editAddedWord('zapato', sentence: '   ');
      expect(clearedSentence?.sentence, isNull);
      expect(clearedSentence?.meaning, 'boot');

      final clearedBoth = store.editAddedWord('zapato', clearMeaning: true);
      expect(clearedBoth?.meaning, isNull);
      expect(clearedBoth?.sentence, isNull);

      // Clearing already-null fields is a no-op (0 writes, 0 events).
      final writesBeforeNullClear = kv.writes;
      final nullClearEvents = await _countEvents(store.changes, () {
        expect(
          store.editAddedWord(
            'zapato',
            clearMeaning: true,
            clearSentence: true,
          ),
          clearedBoth,
        );
      });
      expect(kv.writes, writesBeforeNullClear);
      expect(nullClearEvents, 0);

      // Update both and verify across restart.
      store.editAddedWord(
        'zapato',
        meaning: 'sandal',
        sentence: 'Una sandalia.',
      );
      final reloaded = PalabrasStore(kv, SettableClock(_t0));
      expect(reloaded.addedWord('zapato')?.meaning, 'sandal');
      expect(reloaded.addedWord('zapato')?.sentence, 'Una sandalia.');
    });
  });

  group('removeAddedWord', () {
    test('removes unknown added word and never-met course word out of addedWords, due, words, and RepasoServing', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      store.addAddedWord(
        AddedWord(word: 'chiringa', meaning: 'kite', addedAt: _t0),
      );
      store.addAddedWord(AddedWord(word: 'casa', addedAt: _t0));

      // Review 'chiringa' so it has ear attempts/stage, then advance clock until due again.
      store.answer('chiringa', Skill.ear, ok: true, ms: 800);
      clock.now = _t0 + 3 * _dayMs;

      expect(store.due(Skill.ear), containsAll(['casa', 'chiringa']));
      expect(
        _servingFor(store).dueToday(atMs: clock.now),
        containsAll(['casa', 'chiringa']),
      );

      expect(store.removeAddedWord('CHIRINGA'), isTrue);
      expect(store.removeAddedWord('casa'), isTrue);

      // Empty addedWords key is removed from raw.
      expect(store.raw.containsKey('addedWords'), isFalse);
      expect(store.addedWords, isEmpty);
      expect(store.words, isEmpty);
      expect(store.due(Skill.ear), isEmpty);
      expect(_servingFor(store).dueToday(atMs: clock.now), isEmpty);

      // Survives restart.
      final reloaded = PalabrasStore(kv, SettableClock(clock.now));
      expect(reloaded.addedWords, isEmpty);
      expect(reloaded.words, isEmpty);
      expect(reloaded.raw.containsKey('addedWords'), isFalse);

      // Absent removal does 0 writes and 0 events.
      final writesBeforeAbsent = kv.writes;
      final events = await _countEvents(reloaded.changes, () {
        expect(reloaded.removeAddedWord('casa'), isFalse);
      });
      expect(kv.writes, writesBeforeAbsent);
      expect(events, 0);

      // Re-adding a removed word makes it due today again.
      reloaded.addAddedWord(AddedWord(word: 'casa', addedAt: clock.now));
      expect(reloaded.due(Skill.ear), ['casa']);
      expect(_servingFor(reloaded).dueToday(atMs: clock.now), contains('casa'));
    });

    test('if an added word was later heard in a story, removeAddedWord keeps story progress in _palabras', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      store.addAddedWord(AddedWord(word: 'casa', addedAt: _t0));
      store.storyFinished(
        StoryResult(
          id: 'la-lluvia',
          focusWords: ['casa'],
          log: [Decision(word: 'casa', ok: true, ms: 600)],
        ),
      );

      expect(store.removeAddedWord('casa'), isTrue);
      expect(store.addedWords, isEmpty);
      final rec = store.word('casa');
      expect(rec, isNotNull);
      expect(rec!.oida, 1);
      expect(rec.ear.n, 1);
    });

    test(
      'removeAddedWord keeps the canonical schedule after hearing a variant',
      () {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final store = PalabrasStore(kv, SettableClock(_t0));

        store.addAddedWord(AddedWord(word: 'Casa', addedAt: _t0));
        store.heard('casa', save: true);

        expect(store.due(Skill.ear), ['casa']);
        expect(store.removeAddedWord('casa'), isTrue);
        expect(store.addedWords, isEmpty);
        expect(store.word('Casa'), isNull);
        expect(store.words.map((record) => record.w), ['casa']);
        expect(store.due(Skill.ear), ['casa']);

        final casa = store.word('casa');
        expect(casa, isNotNull);
        expect(casa!.oida, 1);
        expect(casa.ear.due, _t0);
      },
    );

    test('mouth-only word added and removed cleanly restores untouched ear skill while keeping mouth progress', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      store.answer('sol', Skill.mouth, ok: true, ms: 500);
      expect(store.due(Skill.ear), isEmpty);

      store.addAddedWord(AddedWord(word: 'sol', addedAt: _t0));
      expect(store.due(Skill.ear), contains('sol'));
      final whileAdded = store.word('sol')!;
      expect(whileAdded.ear.etapa, 1);
      expect(whileAdded.ear.due, _t0);
      expect(whileAdded.mouth.n, 1);
      expect(whileAdded.mouth.bien, 1);

      expect(store.removeAddedWord('sol'), isTrue);
      expect(store.addedWords, isEmpty);
      expect(store.due(Skill.ear), isEmpty);
      final afterRemove = store.word('sol')!;
      expect(afterRemove.ear.etapa, 0);
      expect(afterRemove.ear.due, 0);
      expect(afterRemove.mouth.n, 1);
      expect(afterRemove.mouth.bien, 1);
      expect(
        (store.raw['palabras'] as Map<String, dynamic>)['sol'],
        isNot(contains('earAgregada')),
      );
    });

    test('removeAddedWord preserves records that later gained progress via presume, presumeSpread, or markMet', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      store.addAddedWord(AddedWord(word: 'agua', addedAt: _t0));
      store.presume(['agua'], ['s1'], const []);
      expect(store.removeAddedWord('agua'), isTrue);
      final agua = store.word('agua');
      expect(agua, isNotNull);
      expect(agua!.ear.presunta, 1);
      expect(agua.ear.etapa, 3);

      store.addAddedWord(AddedWord(word: 'pan', addedAt: _t0));
      store.presumeSpread(['pan'], ['s2'], const [], rng: _FixedRng());
      expect(store.removeAddedWord('pan'), isTrue);
      final pan = store.word('pan');
      expect(pan, isNotNull);
      expect(pan!.ear.presunta, 1);
      expect(pan.ear.etapa, 3);
      expect(store.isMet('pan'), isTrue);

      store.addAddedWord(AddedWord(word: 'flor', addedAt: _t0));
      store.markMet('flor');
      expect(store.removeAddedWord('flor'), isTrue);
      expect(store.word('flor'), isNotNull);
      expect(store.isMet('flor'), isTrue);
    });
  });

  group('already-known words keep existing progress', () {
    test('preserves progress for heard, answered, presumed, spread-presumed, and tricky words (same and different case)', () {
      final clock = SettableClock(_t0);
      final store = PalabrasStore(MemoryKeyValueStore(), clock);

      // 1. Heard word ('casa'), then added as 'Casa' (different case).
      store.heard('casa', save: true);
      final casaBefore = store.word('casa')!.toJson();
      store.addAddedWord(AddedWord(word: 'Casa', addedAt: _t0 + 10));
      expect(
        store.words.where((w) => addedWordKey(w.w) == 'casa'),
        hasLength(1),
      );
      expect(store.word('casa')!.toJson(), casaBefore);
      expect(store.removeAddedWord('Casa'), isTrue);
      expect(store.word('casa')!.toJson(), casaBefore);

      // 2. Answered word ('mesa') with ear + mouth progress.
      store.answer('mesa', Skill.ear, ok: true, ms: 700);
      store.answer('mesa', Skill.mouth, ok: true, ms: 900);
      final mesaBefore = store.word('mesa')!.toJson();
      store.addAddedWord(AddedWord(word: 'mesa', addedAt: _t0 + 20));
      expect(store.word('mesa')!.toJson(), mesaBefore);
      expect(store.removeAddedWord('mesa'), isTrue);
      expect(store.word('mesa')!.toJson(), mesaBefore);

      // 3. Presumed word ('agua').
      store.presume(['agua'], ['s1'], const []);
      final aguaBefore = store.word('agua')!.toJson();
      store.addAddedWord(AddedWord(word: 'AGUA', addedAt: _t0 + 30));
      expect(
        store.words.where((w) => addedWordKey(w.w) == 'agua'),
        hasLength(1),
      );
      expect(store.word('agua')!.toJson(), aguaBefore);
      expect(store.removeAddedWord('agua'), isTrue);
      expect(store.word('agua')!.toJson(), aguaBefore);

      // 4. Spread-presumed word ('pan').
      store.presumeSpread(['pan'], ['s2'], const [], rng: _FixedRng());
      final panBefore = store.word('pan')!.toJson();
      store.addAddedWord(AddedWord(word: 'Pan', addedAt: _t0 + 40));
      expect(
        store.words.where((w) => addedWordKey(w.w) == 'pan'),
        hasLength(1),
      );
      expect(store.word('pan')!.toJson(), panBefore);
      expect(store.removeAddedWord('pan'), isTrue);
      expect(store.word('pan')!.toJson(), panBefore);

      // 5. Tricky word ('sol' missed 3 times).
      store.heard('sol');
      for (var i = 0; i < 3; i++) {
        store.answer('sol', Skill.ear, ok: false);
      }
      final solBefore = store.word('sol')!.toJson();
      expect(solBefore['ear']['marca'], 1);
      store.addAddedWord(AddedWord(word: 'sol', addedAt: _t0 + 50));
      expect(store.word('sol')!.toJson(), solBefore);
      expect(store.due(Skill.ear), isNot(contains('sol')));
      expect(store.due(Skill.ear, at: _t0 + 10 * 60000), contains('sol'));
      expect(store.removeAddedWord('sol'), isTrue);
      expect(store.word('sol')!.toJson(), solBefore);
    });
  });

  group('legacy db.extra migration', () {
    const courseWords = ['casa', 'buenos días', 'papá', 'mesa', 'agua'];

    test('migrates exact course-word matches while keeping goals, phrases, accent mismatches, and unknowns in db.extra', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      // Pre-existing progress on 'agua' and pre-existing added word 'mesa'.
      store.heard('agua', save: true);
      final aguaBefore = store.word('agua')!.toJson();
      final existingMesa = store.addAddedWord(
        AddedWord(
          word: 'mesa',
          meaning: 'my table',
          source: AddedWordSource.typed,
          addedAt: _t0 - 5000,
        ),
      );

      store.add('Casa');
      store.add('CASA');
      store.add('  buenos   días  ');
      store.add('talk to my son at home');
      store.add('learn zapato');
      store.add('papa');
      store.add('chiringa');
      store.add('agua');
      store.add('MESA');

      final writesBefore = kv.writes;
      late List<AddedWord> migrated;
      final events = await _countEvents(store.changes, () {
        migrated = store.migrateLegacyExtra(courseWords);
      });

      expect(kv.writes, writesBefore + 1);
      expect(events, 1);

      expect(migrated, [
        AddedWord(word: 'casa', source: AddedWordSource.migrated, addedAt: _t0),
        AddedWord(
          word: 'buenos días',
          source: AddedWordSource.migrated,
          addedAt: _t0,
        ),
        AddedWord(word: 'agua', source: AddedWordSource.migrated, addedAt: _t0),
      ]);

      expect(store.addedWords, [existingMesa, ...migrated]);
      expect(store.addedWord('mesa'), existingMesa);
      expect(store.word('agua')!.toJson(), aguaBefore);

      // Goals & non-matching entries stay in order in db.extra.
      expect(store.added, [
        'talk to my son at home',
        'learn zapato',
        'papa',
        'chiringa',
      ]);

      // Migrated words without prior progress are immediately due today in Repaso.
      expect(
        store.due(Skill.ear),
        containsAll(['casa', 'buenos días', 'mesa']),
      );
      final serving = _servingFor(store);
      expect(
        serving.dueToday(atMs: _t0),
        containsAll(['casa', 'buenos días', 'mesa']),
      );
      expect(serving.dueToday(atMs: _t0), isNot(contains('chiringa')));

      // Survives restart and repeated migration is idempotent (0 writes, 0 events).
      final reloaded = PalabrasStore(kv, SettableClock(_t0));
      expect(reloaded.addedWords, store.addedWords);
      expect(reloaded.added, store.added);

      final writesAfterReload = kv.writes;
      final repeatEvents = await _countEvents(reloaded.changes, () {
        expect(reloaded.migrateLegacyExtra(courseWords), isEmpty);
      });
      expect(kv.writes, writesAfterReload);
      expect(repeatEvents, 0);

      // progress.add('new goal') continues writing to db.extra only.
      reloaded.add('new goal');
      expect(reloaded.added, [...store.added, 'new goal']);
      expect(reloaded.addedWords, store.addedWords);
    });

    test('migrating all extra entries removes db.extra, and non-matching extra does 0 writes', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));
      store.add('talk to my son');

      final writesBeforeNoMatch = kv.writes;
      final events = await _countEvents(store.changes, () {
        expect(store.migrateLegacyExtra(courseWords), isEmpty);
      });
      expect(kv.writes, writesBeforeNoMatch);
      expect(events, 0);
      expect(store.added, ['talk to my son']);

      final allMatchKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final allMatchStore = PalabrasStore(allMatchKv, SettableClock(_t0));
      allMatchStore.add('casa');
      final migrated = allMatchStore.migrateLegacyExtra(courseWords);
      expect(migrated.map((e) => e.word), ['casa']);
      expect(allMatchStore.added, isEmpty);
      expect(allMatchStore.raw.containsKey('extra'), isFalse);
    });

    test('optional courseWords constructor parameter migrates on load and on import()', () {
      final legacyJson = jsonEncode({
        'palabras': {},
        'dias': {},
        'cuentos': {},
        'extra': ['Casa', 'talk to my son'],
        'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
        'minutos': 0,
        'v': 1,
      });

      // Without courseWords: 0 writes on load, extra untouched.
      final untouchedKv = MemoryKeyValueStore(
        stored: legacyJson,
        key: PalabrasStore.storageKey,
      );
      final untouched = PalabrasStore(untouchedKv, SettableClock(_t0));
      expect(untouchedKv.writes, 0);
      expect(untouched.addedWords, isEmpty);
      expect(untouched.added, ['Casa', 'talk to my son']);

      // With courseWords: migrates once on load.
      final migratedKv = MemoryKeyValueStore(
        stored: legacyJson,
        key: PalabrasStore.storageKey,
      );
      final migratedStore = PalabrasStore(
        migratedKv,
        SettableClock(_t0),
        courseWords: courseWords,
      );
      expect(migratedKv.writes, 1);
      expect(migratedStore.addedWords.map((e) => e.word), ['casa']);
      expect(migratedStore.addedWords.single.source, AddedWordSource.migrated);
      expect(migratedStore.added, ['talk to my son']);
      expect(migratedStore.due(Skill.ear), ['casa']);

      // Reloading with courseWords does 0 writes when nothing left matches.
      final reloaded = PalabrasStore(
        migratedKv,
        SettableClock(_t0),
        courseWords: courseWords,
      );
      expect(migratedKv.writes, 1);
      expect(reloaded.addedWords.map((e) => e.word), ['casa']);

      // import() also runs migration when courseWords was provided.
      final importTargetKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final importTarget = PalabrasStore(
        importTargetKv,
        SettableClock(_t0),
        courseWords: courseWords,
      );
      expect(importTargetKv.writes, 0);
      importTarget.import(legacyJson);
      expect(importTargetKv.writes, 1);
      expect(importTarget.addedWords.map((e) => e.word), ['casa']);
      expect(importTarget.added, ['talk to my son']);
    });

    test('migrateLegacyExtra clamps negative clock timestamps to 0 for AddedWord.addedAt', () {
      final store = PalabrasStore(MemoryKeyValueStore(), SettableClock(-100));
      store.add('casa');
      final migrated = store.migrateLegacyExtra(courseWords);
      expect(migrated.single.addedAt, 0);
    });
  });

  group('multi-language isolation', () {
    test('separate languages keep separate addedWords, fire ProgressStores.changes, and update hasProgress', () async {
      final kv = MemoryKeyValueStore();
      final stores = ProgressStores(
        kv,
        SettableClock(_t0),
        languages: [arabic],
      );
      final es = stores.forLanguage(Language.spanish);
      final ar = stores.forLanguage(arabic);

      expect(stores.hasProgress(Language.spanish.code), isFalse);
      expect(stores.hasProgress(arabic.code), isFalse);
      expect(stores.languagesWithProgress, isEmpty);

      final addEvents = await _countEvents(stores.changes, () {
        es.addAddedWord(
          AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
        );
      });
      expect(addEvents, 1);
      expect(es.addedWords.map((e) => e.word), ['zapato']);
      expect(ar.addedWords, isEmpty);
      expect(stores.hasProgress(Language.spanish.code), isTrue);
      expect(stores.hasProgress(arabic.code), isFalse);
      expect(stores.languagesWithProgress, [Language.spanish.code]);

      ar.addAddedWord(AddedWord(word: 'كتاب', meaning: 'book', addedAt: _t0));
      expect(es.addedWords.map((e) => e.word), ['zapato']);
      expect(ar.addedWords.map((e) => e.word), ['كتاب']);
      expect(stores.languagesWithProgress, [
        Language.spanish.code,
        arabic.code,
      ]);

      final removeEvents = await _countEvents(stores.changes, () {
        expect(es.removeAddedWord('zapato'), isTrue);
      });
      expect(removeEvents, 1);
      expect(es.addedWords, isEmpty);
      expect(stores.hasProgress(Language.spanish.code), isFalse);
      expect(stores.languagesWithProgress, [arabic.code]);
    });
  });

  group('malformed stored JSON resilience', () {
    test(
      'ignores invalid addedWords entries and non-list values gracefully',
      () {
        final badListJson = jsonEncode({
          'palabras': {},
          'dias': {},
          'cuentos': {},
          'addedWords': [
            'not-a-map',
            123,
            null,
            {'word': '', 'addedAt': _t0},
            {'word': 'missing-addedAt'},
            {'word': 'bad-addedAt', 'addedAt': -5},
            {'word': 'bad-source', 'source': 'unknown', 'addedAt': _t0},
            {
              'word': 'zapato',
              'meaning': 'shoe',
              'source': 'typed',
              'addedAt': _t0,
            },
            {
              'word': 'ZAPATO',
              'meaning': 'duplicate',
              'source': 'video',
              'addedAt': _t0 + 1,
            },
          ],
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
        });

        final store = PalabrasStore(
          MemoryKeyValueStore(
            stored: badListJson,
            key: PalabrasStore.storageKey,
          ),
          SettableClock(_t0),
        );
        expect(store.addedWords, [
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: _t0,
          ),
        ]);

        final nonListJson = jsonEncode({
          'palabras': {},
          'dias': {},
          'cuentos': {},
          'addedWords': {'unexpected': 'map'},
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
        });
        final store2 = PalabrasStore(
          MemoryKeyValueStore(
            stored: nonListJson,
            key: PalabrasStore.storageKey,
          ),
          SettableClock(_t0),
        );
        expect(store2.addedWords, isEmpty);
      },
    );
  });
}

class _FixedRng implements Rng {
  @override
  double next() => 0.0;
}
