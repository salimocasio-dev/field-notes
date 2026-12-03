// The `db.extra` list: after a language's course loads, and after a profile import, the course's
// words in it become added words (`PalabrasStore.migrateLegacyExtra`); goals and other text stay.
import 'dart:convert';

import 'package:app/src/addresses.dart';
import 'package:app/src/app.dart' show TownHostKeys;
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/harness.dart';

String _storeJson({List<String>? extra}) => jsonEncode({
  'palabras': <String, Object?>{},
  'dias': <String, Object?>{},
  'cuentos': <String, Object?>{},
  'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
  'minutos': 0,
  'v': 1,
  'extra': ?extra,
});

String _sharedJson(String languageCode) => jsonEncode({
  'v': 1,
  'dias': <String, Object?>{},
  'minutos': 0,
  'minutosDia': <String, Object?>{},
  'idiomas': ['es', 'ar'],
  'idioma': languageCode,
});

Map<String, dynamic> _decoded(String? text) =>
    jsonDecode(text!) as Map<String, dynamic>;

AddedWordsProgressStore _asAdded(ProgressStore p) =>
    p as AddedWordsProgressStore;

List<String> _addedWordTexts(ProgressStore p) => [
  for (final w in _asAdded(p).addedWords) w.word,
];

Future<String> _firstPairWord(FakeCourseCatalog course) async {
  await course.load();
  return course.pairs.first.word;
}

void main() {
  group('after the course loads', () {
    testWidgets('the real Spanish catalog: course words move, goals stay', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): _storeJson(
            extra: ['  CASA ', 'talk to my son at home', 'zapato', 'papa'],
          ),
        },
      );

      final progress = app.services.progress;
      final added = _asAdded(progress).addedWords;
      expect([for (final w in added) w.word], ['casa']);
      expect(added.single.source, AddedWordSource.migrated);
      expect(progress.added, ['talk to my son at home', 'zapato', 'papa']);
      expect(progress.due(Skill.ear), contains('casa'));
      final serving = repasoServing(app.services.course, progress)!;
      expect(serving.dueToday(atMs: seedNow), contains('casa'));

      final stored = _decoded(app.storedFor('es'));
      expect(stored['extra'], ['talk to my son at home', 'zapato', 'papa']);
      expect(stored['addedWords'], hasLength(1));
      expect((stored['addedWords'] as List).single['word'], 'casa');
    });

    testWidgets('an old save under the legacy key is migrated the same way', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(
        stored: _storeJson(extra: ['casa', 'learn to order food']),
      );

      final progress = app.services.progress;
      expect(_addedWordTexts(progress), ['casa']);
      expect(
        _asAdded(progress).addedWords.single.source,
        AddedWordSource.migrated,
      );
      expect(progress.added, ['learn to order food']);
      final stored = _decoded(app.storedFor('es'));
      expect(stored['extra'], ['learn to order food']);
      expect(stored['addedWords'], hasLength(1));
    });

    testWidgets('a word that is in Repaso but in no picture pair moves too', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): _storeJson(
            extra: ['bizcocho', 'a goal'],
          ),
        },
      );

      final course = app.services.course;
      final repasoWords = [
        for (final w in (course as RepasoCatalog).repaso!.words) w.word,
      ];
      expect(repasoWords, contains('bizcocho'));
      expect([
        for (final p in course.pairs) course.language.normalize(p.word),
      ], isNot(contains(course.language.normalize('bizcocho'))));
      expect(_addedWordTexts(app.services.progress), ['bizcocho']);
      expect(app.services.progress.added, ['a goal']);
    });

    testWidgets("a course with no Repaso data moves the pairs' words", (
      tester,
    ) async {
      final word = (await tester.runAsync(
        () => _firstPairWord(FakeCourseCatalog()),
      ))!;
      final app = TestApp(tester)
        ..loadCourse = (code) async => FakeCourseCatalog();
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): _storeJson(
            extra: [word, 'a goal'],
          ),
        },
      );

      expect((app.services.course as RepasoCatalog).repaso, isNull);
      expect(_addedWordTexts(app.services.progress), [word]);
      expect(app.services.progress.added, ['a goal']);
    });

    testWidgets('a store with nothing to migrate is not rewritten', (
      tester,
    ) async {
      final goalsOnly = _storeJson(extra: ['learn to order food', 'xyzzy']);
      final empty = _storeJson();
      final app = TestApp(tester);
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): goalsOnly,
          PalabrasStore.storageKeyFor('ar'): empty,
        },
      );

      final progress = app.services.progress;
      expect(_asAdded(progress).addedWords, isEmpty);
      expect(progress.added, ['learn to order food', 'xyzzy']);
      expect(_decoded(app.storedFor('es')).containsKey('addedWords'), isFalse);
      expect(app.storedFor('ar'), empty);
    });

    testWidgets(
      'text saved with progress.add stays in the list while the app is open',
      (tester) async {
        final app = TestApp(tester);
        await app.open(
          initialStorage: {
            PalabrasStore.storageKeyFor('es'): _storeJson(extra: ['a goal']),
          },
        );

        app.services.progress.add('casa');
        await app.settle(rounds: 10);

        expect(app.services.progress.added, ['a goal', 'casa']);
        expect(_asAdded(app.services.progress).addedWords, isEmpty);
      },
    );
  });

  testWidgets('each language migrates its own course words when it loads', (
    tester,
  ) async {
    final esWord = (await tester.runAsync(
      () => _firstPairWord(FakeCourseCatalog()),
    ))!;
    final arWord = (await tester.runAsync(
      () => _firstPairWord(FakeCourseCatalog.arabic()),
    ))!;
    final loadedCodes = <String>[];
    final app = TestApp(tester)
      ..loadCourse = (code) async {
        loadedCodes.add(code);
        return code == 'ar' ? FakeCourseCatalog.arabic() : FakeCourseCatalog();
      };
    final arStore = _storeJson(extra: [arWord, 'an Arabic goal']);
    await app.open(
      initialStorage: {
        PalabrasStore.sharedStorageKey: _sharedJson('es'),
        PalabrasStore.storageKeyFor('es'): _storeJson(
          extra: [esWord, 'a Spanish goal'],
        ),
        PalabrasStore.storageKeyFor('ar'): arStore,
      },
    );

    expect(loadedCodes, ['es']);
    expect(_addedWordTexts(app.services.progress), [esWord]);
    expect(app.services.progress.added, ['a Spanish goal']);
    expect(app.storedFor('ar'), arStore);

    final stores = ProgressStores(app.spaces.kv, app.clock);
    addTearDown(stores.dispose);
    stores.currentLanguageCode = 'ar';
    await app.settle(rounds: 15);

    expect(loadedCodes, ['es', 'ar']);
    expect(app.services.course.language.code, 'ar');
    expect(_addedWordTexts(app.services.progress), [arWord]);
    expect(app.services.progress.added, ['an Arabic goal']);
    final storedAr = _decoded(app.storedFor('ar'));
    expect(storedAr['extra'], ['an Arabic goal']);
    expect(storedAr['addedWords'], hasLength(1));
  });

  group('after a profile import', () {
    testWidgets('an imported profile is migrated, then a second one', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): _storeJson(extra: ['a goal']),
        },
      );
      final progress = app.services.progress;
      expect(_asAdded(progress).addedWords, isEmpty);

      progress.import(_storeJson(extra: ['casa', 'speak to my son']));
      await app.settle(rounds: 10);

      expect(_addedWordTexts(progress), ['casa']);
      expect(
        _asAdded(progress).addedWords.single.source,
        AddedWordSource.migrated,
      );
      expect(progress.added, ['speak to my son']);
      var stored = _decoded(app.storedFor('es'));
      expect(stored['extra'], ['speak to my son']);
      expect((stored['addedWords'] as List).single['word'], 'casa');

      progress.import(_storeJson(extra: ['puerta', 'another goal']));
      await app.settle(rounds: 10);

      expect(_addedWordTexts(progress), ['puerta']);
      expect(progress.added, ['another goal']);
      stored = _decoded(app.storedFor('es'));
      expect(stored['extra'], ['another goal']);
      expect((stored['addedWords'] as List).single['word'], 'puerta');
    });

    testWidgets('an import while the Town page shows is migrated too', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(
        initialStorage: {
          PalabrasStore.storageKeyFor('es'): _storeJson(extra: ['a goal']),
        },
      );
      final progress = app.services.progress;
      GoRouter.of(tester.element(find.byType(WelcomeGate))).go(townPath);
      await app.until(
        () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
        what: 'the Town page',
      );

      progress.import(_storeJson(extra: ['casa', 'speak to my son']));
      await app.settle(rounds: 10);

      expect(_addedWordTexts(progress), ['casa']);
      expect(progress.added, ['speak to my son']);
      final stored = _decoded(app.storedFor('es'));
      expect(stored['extra'], ['speak to my son']);
      expect((stored['addedWords'] as List).single['word'], 'casa');
    });
  });
}
