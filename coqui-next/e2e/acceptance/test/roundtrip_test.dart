import 'dart:convert';
import 'dart:io';

import 'package:app/src/progress_backup.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tools/parity/capture/support.dart';
import '../../../tools/parity/capture/town.dart';

class MemoryBooks implements BookFileStore, ListableBookFileStore {
  MemoryBooks([Map<String, String> initial = const {}]) : values = {...initial};

  final Map<String, String> values;

  @override
  Future<List<String>> bookIds() async => values.keys.toList();

  @override
  Future<String?> readBook(String id) async => values[id];

  @override
  Future<void> writeBook(String id, String content) async =>
      values[id] = content;

  @override
  Future<void> deleteBook(String id) async => values.remove(id);
}

void main() {
  test(
    'live Flutter backup through TS and back into Flutter',
    () async {
      final directory = Platform.environment['COQUI_ACCEPTANCE_TRANSFER']!;
      final node = Platform.environment['COQUI_ACCEPTANCE_NODE']!;
      final clock = FakeClock(baseMs);
      final arabic = Language(
        code: 'ar',
        englishName: 'Arabic',
        nativeName: 'العربية',
        recognitionLocale: 'ar',
        direction: LanguageDirection.rtl,
        script: 'Arab',
        partnerName: 'Fixture',
        callAgentId: '',
        micWords: {for (final key in languageMicKeys) key: key},
        tabNames: {for (final key in languageTabKeys) key: key},
      );
      final languages = [Language.spanish, arabic];
      final keys = MemoryKeys();
      final source = ProgressStores(
        keys,
        clock,
        languages: languages,
        utcOffset: Duration.zero,
      );
      addTearDown(source.dispose);
      final spanish = source.forLanguage(Language.spanish);
      spanish.heard('árbol', save: true);
      spanish.addLearningMinutes(12.5);
      spanish.recordStreakDay();
      source.currentLanguageCode = arabic.code;
      source.forLanguage(arabic).heard('كتاب', save: true);
      source.forLanguage(arabic).addLearningMinutes(5);
      final town = openTown(
        syntheticTownPack(),
        spanish,
        clock,
        initialMoney: 20,
      );
      await keys.write(
        'coqui.town_es.town_save',
        jsonEncode(town.exportSave().toJson()),
      );
      final books = MemoryBooks({
        'sample-1': 'Un árbol.\r\nOtra página.\n',
        'sample-2': 'كتاب\nصفحة أخرى. 📖',
      });
      await keys.write(
        'coqui.biblioteca.texts',
        jsonEncode([
          for (final id in books.values.keys) {'id': id},
        ]),
      );
      final producer = AppProgressBackup(
        keys: keys,
        books: books,
        build: 'acceptance-flutter',
        clock: clock,
        flush: () async {
          for (final language in languages) {
            source.forLanguage(language).flush();
          }
        },
        onRestored: () => fail('producer must only export'),
        onErased: () => fail('producer must only export'),
      );
      final dartFile = File('$directory/flutter.json');
      await dartFile.writeAsString(await producer.makeFile());
      final tsFile = File('$directory/typescript.json');
      final result = await Process.run(node, [
        '../../coqui-next/e2e/acceptance/test/transfer.ts',
        dartFile.path,
        tsFile.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');

      final restoredKeys = MemoryKeys({'unrelated.setting': 'keep'});
      final restoredBooks = MemoryBooks({'old-book': 'previous contents'});
      var restored = 0;
      final consumer = AppProgressBackup(
        keys: restoredKeys,
        books: restoredBooks,
        build: 'acceptance-flutter-reimport',
        clock: clock,
        flush: () async {},
        onRestored: () => restored++,
        onErased: () => fail('consumer must restore'),
      );
      final exported = await tsFile.readAsString();
      final summary = consumer.inspect(exported);
      expect(summary.build, 'acceptance-ts');
      expect(summary.wordsByLanguage, {'es': 1, 'ar': 1});
      await consumer.restore(exported);
      expect(restored, 1);
      expect(keys.values, hasLength(5));
      expect(restoredKeys.values, {
        ...keys.values,
        'unrelated.setting': 'keep',
      });
      expect(restoredBooks.values, books.values);
      final cold = ProgressStores(
        restoredKeys,
        clock,
        languages: languages,
        utcOffset: Duration.zero,
      );
      addTearDown(cold.dispose);
      expect(cold.currentLanguageCode, 'ar');
      expect(cold.minutes, 17.5);
      expect(cold.streak, 1);
      expect(cold.forLanguage(Language.spanish).words.single.w, 'árbol');
      expect(cold.forLanguage(arabic).words.single.w, 'كتاب');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
