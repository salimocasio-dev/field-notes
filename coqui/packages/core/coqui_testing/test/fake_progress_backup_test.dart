import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FakeProgressBackup', () {
    test('makes a fixed empty v1 file with a matching summary', () async {
      final ProgressBackup backup = FakeProgressBackup();
      final text = await backup.makeFile();
      expect(await backup.makeFile(), text);

      final file = jsonDecode(text) as Map<String, Object?>;
      final made = DateTime.parse(file['made'] as String);
      expect(made.isUtc, isTrue);
      expect(made, DateTime.utc(2026, 12, 8));
      expect(file, {
        'format': kBackupFormat,
        'version': 1,
        'made': made.toIso8601String(),
        'build': 'dev',
        'keys': <String, String>{},
        'books': <String, String>{},
      });
      expect(
        backup.inspect(text),
        BackupSummary(
          made: made,
          build: 'dev',
          wordsByLanguage: const {},
          streakDays: 0,
          totalMinutes: 0,
          bookCount: 0,
          savedVideoCount: 0,
        ),
      );
    });

    test('inspect returns the current configured summary', () {
      final first = BackupSummary(
        made: DateTime.utc(2026, 12, 7),
        build: '412',
        wordsByLanguage: const {'es': 12},
        streakDays: 2,
        totalMinutes: 35,
        bookCount: 1,
        savedVideoCount: 3,
      );
      final fake = FakeProgressBackup(summary: first);
      final ProgressBackup backup = fake;
      expect(backup.inspect('arbitrary text'), same(first));

      final second = FakeProgressBackup().summary;
      fake.summary = second;
      expect(backup.inspect('arbitrary text'), same(second));
    });

    test('inspect throws the configured exception synchronously', () {
      const error = BackupFileException(BackupFileReason.damaged, 'keys');
      final fake = FakeProgressBackup(inspectError: error);
      final ProgressBackup backup = fake;
      expect(() => backup.inspect('  damaged  '), throwsA(same(error)));

      fake.inspectError = null;
      expect(backup.inspect('  damaged  '), same(fake.summary));
    });

    test(
      'restore records successes and write failures in call order',
      () async {
        final fake = FakeProgressBackup();
        final ProgressBackup backup = fake;
        const error = BackupFileException(BackupFileReason.writeFailed, 'book');
        await backup.restore('  first\n');
        fake.restoreError = error;
        await expectLater(backup.restore('second\r\n'), throwsA(same(error)));
        fake.restoreError = null;
        await backup.restore('third');

        expect(fake.restoreAttempts, ['  first\n', 'second\r\n', 'third']);
      },
    );

    test('restore records refusals and gives inspection precedence', () async {
      const refusal = BackupFileException(BackupFileReason.newerVersion);
      const failure = BackupFileException(BackupFileReason.writeFailed);
      final fake = FakeProgressBackup(
        inspectError: refusal,
        restoreError: failure,
      );
      final ProgressBackup backup = fake;
      await expectLater(backup.restore(' newer '), throwsA(same(refusal)));
      expect(fake.restoreAttempts, [' newer ']);
    });

    test('eraseAll counts successes, failures and retries', () async {
      final fake = FakeProgressBackup();
      final ProgressBackup backup = fake;
      expect(fake.eraseAttempts, 0);
      await backup.eraseAll();
      expect(fake.eraseAttempts, 1);

      final error = StateError('erase failed');
      fake.eraseError = error;
      await expectLater(backup.eraseAll(), throwsA(same(error)));
      expect(fake.eraseAttempts, 2);

      fake.eraseError = null;
      await backup.eraseAll();
      expect(fake.eraseAttempts, 3);
    });
  });

  group('FakeBackupFileSaver', () {
    test('records saves and cancellations with the original text', () async {
      final fake = FakeBackupFileSaver(place: 'Downloads');
      final BackupFileSaver saver = fake;
      expect(await saver.save('one.json', '  ñ\r\n'), 'Downloads');

      fake.place = null;
      expect(await saver.save('two.json', '\n  {}  '), isNull);
      expect(fake.saveAttempts, [
        (fileName: 'one.json', text: '  ñ\r\n'),
        (fileName: 'two.json', text: '\n  {}  '),
      ]);
    });
  });
}
