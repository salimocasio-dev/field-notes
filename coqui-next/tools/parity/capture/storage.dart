import 'dart:convert';

import 'package:app/src/progress_backup.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';
import 'town.dart';

class _MemoryBooks implements BookFileStore, ListableBookFileStore {
  _MemoryBooks([Map<String, String> initial = const {}])
    : values = {...initial};

  final Map<String, String> values;
  final List<String> writes = [];
  String? failOnceOn;

  @override
  Future<List<String>> bookIds() async => values.keys.toList();

  @override
  Future<String?> readBook(String id) async => values[id];

  @override
  Future<void> writeBook(String id, String content) async {
    writes.add(id);
    if (id == failOnceOn) {
      failOnceOn = null;
      throw BookStorageFullException(id, 'injected one-shot failure');
    }
    values[id] = content;
  }

  @override
  Future<void> deleteBook(String id) async => values.remove(id);
}

List<Language> _languages() => [
  Language.spanish,
  Language(
    code: 'fr',
    englishName: 'French',
    nativeName: 'Français',
    recognitionLocale: 'fr-FR',
    direction: LanguageDirection.ltr,
    script: 'Latn',
    partnerName: 'Fixture',
    callAgentId: '',
    micWords: {for (final key in languageMicKeys) key: key},
    tabNames: {for (final key in languageTabKeys) key: key},
  ),
];

Json _progressSnapshot(ProgressStores stores, List<Language> languages) => {
  'activeLanguage': stores.currentLanguageCode,
  'languagesWithProgress': stores.languagesWithProgress,
  'sharedMinutes': stores.minutes,
  'sharedStreak': stores.streak,
  'minutesOnStartDay': stores.minutesOn(DateTime.utc(2026, 11, 20)),
  'stores': {
    for (final language in languages)
      language.code: {
        'words': stores.forLanguage(language).words.map((w) => w.w).toList(),
        'minutes': stores.forLanguage(language).minutes,
        'streak': stores.forLanguage(language).streak,
      },
  },
};

Json _state(MemoryKeys keys, _MemoryBooks books) => {
  'keys': {...keys.values},
  'books': {...books.values},
};

Future<List<Json>> storageScenarios() async {
  final clock = FakeClock(baseMs);
  final languages = _languages();
  final sourceKeys = MemoryKeys();
  final stores = ProgressStores(
    sourceKeys,
    clock,
    languages: languages,
    utcOffset: Duration.zero,
  );
  addTearDown(stores.dispose);
  final steps = <Json>[];
  final (es, fr) = (
    stores.forLanguage(languages[0]),
    stores.forLanguage(languages[1]),
  );
  for (final (store, word, minutes) in [(es, 'pan', 12.5), (fr, 'pain', 5.0)]) {
    final language = store.language.code;
    stores.currentLanguageCode = language;
    store.heard(word, save: true);
    store.addLearningMinutes(minutes);
    store.recordStreakDay();
    steps.add(
      step(
        'studyAndRecordStreak',
        {'language': language, 'word': word, 'minutes': minutes},
        {
          ..._progressSnapshot(stores, languages),
          'persistedKeys': sourceKeys.keys().toList()..sort(),
        },
      ),
    );
  }
  expect(es.word('pain'), isNull);
  expect(fr.word('pan'), isNull);
  expect(fr.minutes, 17.5);
  expect(es.streak, 1);
  final reloaded = ProgressStores(
    sourceKeys,
    clock,
    languages: languages,
    utcOffset: Duration.zero,
  );
  addTearDown(reloaded.dispose);
  steps.add(step('reloadStores', {}, _progressSnapshot(reloaded, languages)));

  const townKey = 'coqui.town_es.town_save';
  const shelfKey = 'coqui.biblioteca.texts';
  final pack = syntheticTownPack();
  final town = openTown(pack, es, clock, initialMoney: 20);
  final townSave = town.exportSave().toJson();
  await sourceKeys.write(townKey, jsonEncode(townSave));
  const bookValues = {
    'sample-1': 'Una página de prueba.',
    'sample-2': 'Otra página de prueba.',
  };
  final shelf = [
    for (final id in bookValues.keys) {'id': id},
  ];
  await sourceKeys.write(shelfKey, jsonEncode(shelf));
  final sourceBooks = _MemoryBooks(bookValues);
  steps.add(
    step('saveTownAndBooks', {
      'townKey': townKey,
      'townSave': townSave,
      'shelfKey': shelfKey,
      'shelf': shelf,
      'books': bookValues,
    }, _state(sourceKeys, sourceBooks)),
  );

  final callbacks = <String>[];
  final source = AppProgressBackup(
    keys: sourceKeys,
    books: sourceBooks,
    build: 'parity-v1',
    clock: clock,
    flush: () async {
      callbacks.add('source.flush');
      es.flush();
      fr.flush();
    },
    onRestored: () => callbacks.add('source.onRestored'),
    onErased: () => callbacks.add('source.onErased'),
  );
  final raw = await source.makeFile();
  final file = jsonDecode(raw) as Json;
  steps.add(
    step(
      'makeFile',
      {'build': 'parity-v1'},
      {
        'file': file,
        'callbacks': [...callbacks],
      },
    ),
  );
  final summary = source.inspect(raw);
  steps.add(
    step(
      'inspect',
      {'fileFrom': 'makeFile'},
      {
        'madeUtc': summary.made.toUtc().toIso8601String(),
        'build': summary.build,
        'wordsByLanguage': summary.wordsByLanguage,
        'streakDays': summary.streakDays,
        'totalMinutes': summary.totalMinutes,
        'bookCount': summary.bookCount,
        'savedVideoCount': summary.savedVideoCount,
      },
    ),
  );

  final destinationKeys = MemoryKeys({
    PalabrasStore.storageKey: '{"palabras":{}}',
    'coqui.fixture.old': 'original key',
    'unrelated.setting': 'keep',
  });
  final destinationBooks = _MemoryBooks({
    'original': 'Original synthetic body.',
  });
  final original = _state(destinationKeys, destinationBooks);
  final destination = AppProgressBackup(
    keys: destinationKeys,
    books: destinationBooks,
    build: 'parity-v1',
    clock: clock,
    flush: () async => callbacks.add('destination.flush'),
    onRestored: () => callbacks.add('destination.onRestored'),
    onErased: () => callbacks.add('destination.onErased'),
  );

  const failOnceOn = 'sample-2';
  destinationBooks.failOnceOn = failOnceOn;
  BackupFileReason? reason;
  try {
    await destination.restore(raw);
  } on BackupFileException catch (error) {
    reason = error.reason;
  }
  expect(reason, BackupFileReason.writeFailed);
  expect(destinationBooks.writes.take(2), ['sample-1', 'sample-2']);
  expect(_state(destinationKeys, destinationBooks), original);
  expect(callbacks, ['source.flush', 'destination.flush']);
  steps.add(
    step(
      'restore',
      {
        'fileFrom': 'makeFile',
        'initialDestination': original,
        'failOnceOnBookWrite': failOnceOn,
      },
      {
        'reason': reason!.name,
        'bookWriteAttempts': [...destinationBooks.writes],
        'destination': _state(destinationKeys, destinationBooks),
        'callbacks': [...callbacks],
      },
    ),
  );

  await destination.restore(raw);
  final restored = ProgressStores(
    destinationKeys,
    clock,
    languages: languages,
    utcOffset: Duration.zero,
  );
  addTearDown(restored.dispose);
  final backupKeys = (file['keys'] as Map).cast<String, String>();
  expect(destinationKeys.values, {...backupKeys, 'unrelated.setting': 'keep'});
  expect(destinationBooks.values, bookValues);
  expect(callbacks, [
    'source.flush',
    'destination.flush',
    'destination.flush',
    'destination.onRestored',
  ]);
  steps.add(
    step(
      'restore',
      {'fileFrom': 'makeFile'},
      {
        'reason': null,
        'destination': _state(destinationKeys, destinationBooks),
        'progress': _progressSnapshot(restored, languages),
        'townSave': TownSave.fromJson(
          jsonDecode(destinationKeys.read(townKey)!) as Json,
        ).toJson(),
        'callbacks': [...callbacks],
      },
    ),
  );
  return [
    scenario('multilingual_backup_rollback_retry', {
      'startMs': baseMs,
      'utcOffsetMinutes': 0,
      'languages': ['es', 'fr'],
    }, steps),
  ];
}
