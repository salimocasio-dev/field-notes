import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z
const _dayMs = 86400000;

Future<int> _countEvents(Stream<void> stream, void Function() act) async {
  var count = 0;
  final sub = stream.listen((_) => count++);
  act();
  await Future<void>.delayed(Duration.zero);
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
  group('contract conformance', () {
    test('FakeProgressStore implements AddedWordsProgressStore and works via ProgressStore extension', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      expect(store, isA<AddedWordsProgressStore>());

      final ProgressStore asProgress = store;
      expect(asProgress.supportsAddedWords, isTrue);
      expect(asProgress.addedWords, isEmpty);
      expect(asProgress.isAddedWord('zapato'), isFalse);
      expect(asProgress.addedWord('zapato'), isNull);

      expect(
        () => store.addedWords.add(AddedWord(word: 'x', addedAt: _t0)),
        throwsUnsupportedError,
      );

      final added = asProgress.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: _t0),
      );
      expect(added.word, 'zapato');
      expect(asProgress.isAddedWord('ZAPATO'), isTrue);
      expect(asProgress.addedWord('  zapato  ')?.meaning, 'shoe');
      expect(
        () => store.addedWords.add(AddedWord(word: 'y', addedAt: _t0)),
        throwsUnsupportedError,
      );

      final edited = asProgress.editAddedWord(
        'Zapato',
        meaning: 'sneaker',
        sentence: 'Me pongo el zapato.',
      );
      expect(edited?.meaning, 'sneaker');
      expect(edited?.sentence, 'Me pongo el zapato.');

      expect(asProgress.removeAddedWord('zapato'), isTrue);
      expect(asProgress.addedWords, isEmpty);
      expect(asProgress.isAddedWord('zapato'), isFalse);
    });
  });

  group('empty store and backwards compatibility', () {
    test('empty store has no addedWords key, does 0 saves on reads, and keeps export() unchanged', () async {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      expect(store.raw.containsKey('addedWords'), isFalse);
      expect(store.saves, 0);

      final events = await _countEvents(store.changes, () {
        expect(store.addedWords, isEmpty);
        expect(store.addedWord('casa'), isNull);
        expect(store.isAddedWord('casa'), isFalse);
      });
      expect(store.saves, 0);
      expect(events, 0);
      expect(
        store.export(),
        '{"palabras":{},"dias":{},"cuentos":{},'
        '"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},'
        '"minutos":0,"v":1,"nivel":{"cefr":"A1"}}',
      );
    });
  });

  group('RepasoServing parity and scheduling', () {
    test('empty -> known course word -> unknown with meaning+sentence -> unknown without meaning -> deduplication -> accents -> extra', () async {
      final clock = FakeClock(_t0);
      final store = FakeProgressStore(clock: clock);

      // Empty store: 0 due, 0 dueTodayCount.
      expect(store.due(Skill.ear), isEmpty);
      expect(_servingFor(store).dueToday(atMs: _t0), isEmpty);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 0);

      // Add known course word ('casa', addedAt: 0).
      final casaAdded = store.addAddedWord(
        AddedWord(word: 'casa', source: AddedWordSource.typed, addedAt: 0),
      );
      expect(casaAdded.addedAt, 0);
      expect(store.saves, 1);

      final casaRec = store.word('casa');
      expect(casaRec, isNotNull);
      expect(casaRec!.ear.etapa, 1);
      expect(casaRec.ear.gap, 1);
      expect(casaRec.ear.due, _t0);

      expect(store.due(Skill.ear), ['casa']);
      var serving = _servingFor(store);
      expect(serving.dueToday(atMs: _t0), ['casa']);
      expect(serving.dueTodayCount(atMs: _t0), 1);
      expect(serving.isDueToday('casa', atMs: _t0), isTrue);

      // Add unknown word with meaning + sentence ('chiringa').
      store.addAddedWord(
        AddedWord(
          word: 'chiringa',
          meaning: 'kite',
          sentence: 'Vuela la chiringa.',
          source: AddedWordSource.video,
          sourceTitle: 'En la playa',
          addedAt: 0,
        ),
      );
      expect(store.saves, 2);

      serving = _servingFor(store);
      expect(serving.dueToday(atMs: _t0), ['casa', 'chiringa']);
      expect(serving.dueTodayCount(atMs: _t0), 2);
      expect(serving.isDueToday('chiringa', atMs: _t0), isTrue);
      expect(
        serving.gamesFor('chiringa'),
        containsAll([
          RepasoGame.meaning,
          RepasoGame.hear,
          RepasoGame.match,
          RepasoGame.say,
          RepasoGame.build,
        ]),
      );

      // Add unknown word without meaning ('paraguas').
      store.addAddedWord(AddedWord(word: 'paraguas', addedAt: _t0));
      expect(store.saves, 3);

      serving = _servingFor(store);
      expect(serving.dueToday(atMs: _t0), ['casa', 'chiringa', 'paraguas']);
      expect(serving.dueTodayCount(atMs: _t0), 3);
      expect(serving.canServeGame('paraguas', RepasoGame.meaning), isFalse);
      expect(serving.canServeGame('paraguas', RepasoGame.hear), isTrue);

      // Duplicate adds (exact, case-only, outer/internal whitespace) return existing unchanged with 0 saves and 0 events.
      final phrase = store.addAddedWord(
        AddedWord(word: 'hace calor', meaning: 'it is hot', addedAt: _t0 + 1),
      );
      expect(store.due(Skill.ear), [
        'casa',
        'chiringa',
        'paraguas',
        'hace calor',
      ]);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 4);
      final savesBeforeDups = store.saves;

      for (final dupWord in ['chiringa', 'CHIRINGA', '  Chiringa  ']) {
        late AddedWord returned;
        final events = await _countEvents(store.changes, () {
          returned = store.addAddedWord(
            AddedWord(
              word: dupWord,
              meaning: 'other',
              source: AddedWordSource.text,
              addedAt: _t0 + 99,
            ),
          );
        });
        expect(returned.word, 'chiringa');
        expect(returned.meaning, 'kite');
        expect(store.saves, savesBeforeDups);
        expect(events, 0);
      }

      final phraseDupEvents = await _countEvents(store.changes, () {
        final returned = store.addAddedWord(
          AddedWord(
            word: '  HACE   \t calor  ',
            meaning: 'hot',
            addedAt: _t0 + 100,
          ),
        );
        expect(returned, phrase);
      });
      expect(store.saves, savesBeforeDups);
      expect(phraseDupEvents, 0);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 4);

      // Accents stay distinct: papa vs papá, both counted.
      final papa = store.addAddedWord(
        AddedWord(word: 'papa', meaning: 'potato', addedAt: _t0 + 2),
      );
      final papaAccented = store.addAddedWord(
        AddedWord(word: 'papá', meaning: 'dad', addedAt: _t0 + 3),
      );
      expect(store.addedWord('PAPA'), papa);
      expect(store.addedWord('PAPÁ'), papaAccented);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 6);

      // Legacy add('talk to my son') stays in db.extra and does not affect addedWords, due, or dueTodayCount.
      final addedWordsBefore = [...store.addedWords];
      final dueBefore = [...store.due(Skill.ear)];
      store.add('talk to my son');
      expect(store.added, ['talk to my son']);
      expect(store.addedWords, addedWordsBefore);
      expect(store.due(Skill.ear), dueBefore);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 6);
    });
  });

  group('editAddedWord', () {
    test('updates, clears, preserves on null, and no-ops on absent/blank/unchanged', () async {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      store.addAddedWord(
        AddedWord(
          word: 'Zapato',
          meaning: 'shoe',
          sentence: 'El zapato.',
          addedAt: _t0,
        ),
      );
      final savesAfterAdd = store.saves;

      // Absent or blank returns null with 0 saves and 0 events.
      final noopLookupEvents = await _countEvents(store.changes, () {
        expect(store.editAddedWord('nada', meaning: 'nothing'), isNull);
        expect(store.editAddedWord('   \t ', meaning: 'nothing'), isNull);
      });
      expect(store.saves, savesAfterAdd);
      expect(noopLookupEvents, 0);

      // Update meaning via case-insensitive/trimmed lookup while preserving sentence.
      final updatedMeaning = store.editAddedWord('  zapato ', meaning: 'boot');
      expect(updatedMeaning?.meaning, 'boot');
      expect(updatedMeaning?.sentence, 'El zapato.');
      expect(store.saves, savesAfterAdd + 1);

      // Unchanged edit is a no-op (0 saves, 0 events).
      final savesAfterUpdate = store.saves;
      final unchangedEvents = await _countEvents(store.changes, () {
        expect(store.editAddedWord('ZAPATO'), updatedMeaning);
        expect(store.editAddedWord('zapato', meaning: 'boot'), updatedMeaning);
      });
      expect(store.saves, savesAfterUpdate);
      expect(unchangedEvents, 0);

      // Clear sentence via whitespace, clear meaning via flag.
      final clearedSentence = store.editAddedWord('zapato', sentence: '   ');
      expect(clearedSentence?.sentence, isNull);
      expect(clearedSentence?.meaning, 'boot');

      final clearedBoth = store.editAddedWord('zapato', clearMeaning: true);
      expect(clearedBoth?.meaning, isNull);
      expect(clearedBoth?.sentence, isNull);

      // Clearing already-null fields is a no-op (0 saves, 0 events).
      final savesAfterClear = store.saves;
      final alreadyClearedEvents = await _countEvents(store.changes, () {
        expect(
          store.editAddedWord(
            'zapato',
            clearMeaning: true,
            clearSentence: true,
          ),
          clearedBoth,
        );
      });
      expect(store.saves, savesAfterClear);
      expect(alreadyClearedEvents, 0);

      // Clear sentence via clearSentence flag while preserving meaning.
      store.editAddedWord(
        'zapato',
        meaning: 'sandal',
        sentence: 'Una sandalia.',
      );
      final clearedViaFlag = store.editAddedWord('zapato', clearSentence: true);
      expect(clearedViaFlag?.meaning, 'sandal');
      expect(clearedViaFlag?.sentence, isNull);
    });
  });

  group('removeAddedWord', () {
    test('removes unknown word (even after answer) and never-met course word, cleans raw, no-ops when absent/blank, and re-adding works', () async {
      final clock = FakeClock(_t0);
      final store = FakeProgressStore(clock: clock);

      store.addAddedWord(
        AddedWord(word: 'chiringa', meaning: 'kite', addedAt: _t0),
      );
      store.addAddedWord(AddedWord(word: 'casa', addedAt: _t0));

      // Reviewing an added word in Repaso still keeps it removable when added-only.
      store.answer('chiringa', Skill.ear, ok: true, ms: 800);
      expect(store.word('chiringa')!.ear.n, 1);

      expect(store.due(Skill.ear), containsAll(['chiringa', 'casa']));
      expect(
        _servingFor(store).dueToday(atMs: _t0),
        containsAll(['chiringa', 'casa']),
      );

      expect(store.removeAddedWord('CHIRINGA'), isTrue);
      expect(store.removeAddedWord('casa'), isTrue);

      expect(store.raw.containsKey('addedWords'), isFalse);
      expect(store.addedWords, isEmpty);
      expect(store.words, isEmpty);
      expect(store.due(Skill.ear), isEmpty);
      expect(_servingFor(store).dueToday(atMs: _t0), isEmpty);
      expect(_servingFor(store).dueTodayCount(atMs: _t0), 0);

      // Absent / blank removal does 0 saves and 0 events.
      final savesBeforeNoop = store.saves;
      final noopEvents = await _countEvents(store.changes, () {
        expect(store.removeAddedWord('casa'), isFalse);
        expect(store.removeAddedWord('   '), isFalse);
      });
      expect(store.saves, savesBeforeNoop);
      expect(noopEvents, 0);

      // Re-adding makes it due today again.
      clock.advance(const Duration(days: 1));
      store.addAddedWord(AddedWord(word: 'casa', addedAt: clock.now));
      expect(store.due(Skill.ear), ['casa']);
      expect(_servingFor(store).dueToday(atMs: clock.now), ['casa']);
      expect(_servingFor(store).dueTodayCount(atMs: clock.now), 1);
    });

    test('preserves records later heard via storyFinished or heard (same case and spelling-variant case)', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      // Same case: add 'casa', then finish a story with 'casa'.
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
      final casaRec = store.word('casa');
      expect(casaRec, isNotNull);
      expect(casaRec!.oida, 1);
      expect(casaRec.ear.n, 1);

      // Spelling-variant case: add 'Mesa', then hear 'mesa'.
      store.addAddedWord(AddedWord(word: 'Mesa', addedAt: _t0));
      store.heard('mesa');
      expect(store.due(Skill.ear), contains('Mesa'));
      expect(store.removeAddedWord('mesa'), isTrue);
      expect(store.addedWords, isEmpty);
      expect(store.word('Mesa'), isNull);
      expect(store.due(Skill.ear), isNot(contains('Mesa')));

      final mesaRec = store.word('mesa');
      expect(mesaRec, isNotNull);
      expect(mesaRec!.oida, 1);
    });

    test('preserves records that later gained progress via presume', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      store.addAddedWord(AddedWord(word: 'agua', addedAt: _t0));
      store.presume(['agua'], ['s1'], const []);
      expect(store.removeAddedWord('agua'), isTrue);

      final agua = store.word('agua');
      expect(agua, isNotNull);
      expect(agua!.ear.presunta, 1);
      expect(agua.ear.etapa, 3);
    });

    test('mouth-only word added and removed cleanly restores untouched ear skill while keeping mouth progress', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      store.answer('sol', Skill.mouth, ok: true, ms: 500);
      expect(store.due(Skill.ear), isEmpty);

      store.addAddedWord(AddedWord(word: 'sol', addedAt: _t0));
      expect(store.due(Skill.ear), ['sol']);
      final whileAdded = store.word('sol')!;
      expect(whileAdded.ear.etapa, 1);
      expect(whileAdded.ear.gap, 1);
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
  });

  group('already-known words keep existing progress', () {
    test('preserves progress for heard, answered, presumed, and parked words when added and removed', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));

      // 1. Heard word ('casa'), then added as 'Casa' (different case).
      store.heard('casa');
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

      // 3. Presumed word ('agua'), then added as 'AGUA'.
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

      // 4. Parked word seeded via put (aparcada > t0).
      store.put(
        WordRecord(
          w: 'papá',
          primera: _t0 - _dayMs,
          ear: SkillRecord(
            etapa: 2,
            gap: 1,
            due: _t0,
            aparcada: _t0 + 7 * _dayMs,
            marca: 1,
            n: 3,
          ),
        ),
      );
      final papaBefore = store.word('papá')!.toJson();
      store.addAddedWord(AddedWord(word: 'papá', addedAt: _t0 + 40));
      expect(store.word('papá')!.toJson(), papaBefore);
      expect(store.due(Skill.ear), isNot(contains('papá')));
      expect(_servingFor(store).dueToday(atMs: _t0), isNot(contains('papá')));
      expect(store.removeAddedWord('papá'), isTrue);
      expect(store.word('papá')!.toJson(), papaBefore);
    });
  });

  group('export, import, json constructor, reset, and malformed JSON resilience', () {
    test(
      'persists across export/import and json constructor, and clears on reset',
      () {
        final store = FakeProgressStore(clock: FakeClock(_t0));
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

        final exported = store.export();
        final fromJsonCtor = FakeProgressStore(
          clock: FakeClock(_t0),
          json: exported,
        );
        expect(fromJsonCtor.addedWords, entries);
        expect(fromJsonCtor.due(Skill.ear), [
          'zapato',
          'ola',
          'cuento',
          'casa',
        ]);

        final imported = FakeProgressStore(clock: FakeClock(_t0));
        imported.import(exported);
        expect(imported.addedWords, entries);
        expect(imported.due(Skill.ear), ['zapato', 'ola', 'cuento', 'casa']);

        imported.reset();
        expect(imported.addedWords, isEmpty);
        expect(imported.raw.containsKey('addedWords'), isFalse);
        expect(imported.words, isEmpty);
        expect(imported.due(Skill.ear), isEmpty);
      },
    );

    test(
      'ignores non-list addedWords, malformed entries, and duplicates in JSON',
      () {
        final badListJson = jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': <String, dynamic>{},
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

        final store = FakeProgressStore(
          clock: FakeClock(_t0),
          json: badListJson,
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
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': <String, dynamic>{},
          'addedWords': {'unexpected': 'map'},
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
        });
        final store2 = FakeProgressStore(
          clock: FakeClock(_t0),
          json: nonListJson,
        );
        expect(store2.addedWords, isEmpty);
      },
    );
  });
}
