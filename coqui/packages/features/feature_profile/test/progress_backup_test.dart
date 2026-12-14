import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/progress_backup_sheets.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/wording.dart';
import 'package:feature_profile/src/yo_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart';
import 'support/harness.dart';

class _ThrowingBackupFileSaver implements BackupFileSaver {
  @override
  Future<String?> save(String fileName, String text) async {
    throw StateError('disk full');
  }
}

class _ThrowingImportFilePicker implements ImportFilePicker {
  @override
  Future<PickedImportFile?> pick({
    required List<String> allowedExtensions,
  }) async {
    throw StateError('picker crashed');
  }
}

Services _buildServices({
  required Clock clock,
  ProgressBackup? progressBackup,
  BackupFileSaver? backupFileSaver,
  ImportFilePicker? filePicker,
  List<CourseCatalog> availableCourses = const [],
}) {
  final base = fakeServices(
    course: DevCourse(),
    clock: clock,
    availableCourses: availableCourses,
  );
  return Services(
    progress: base.progress,
    course: base.course,
    clips: base.clips,
    speech: base.speech,
    call: base.call,
    nav: base.nav,
    clock: base.clock,
    rng: base.rng,
    haptics: base.haptics,
    info: base.info,
    pictures: base.pictures,
    storage: base.storage,
    reduceMotion: base.reduceMotion,
    entitlements: base.entitlements,
    progressStores: base.progressStores,
    availableCourses: base.availableCourses,
    progressBackup: progressBackup,
    backupFileSaver: backupFileSaver,
    filePicker: filePicker,
  );
}

Future<void> _pumpYoWithServices(
  WidgetTester tester,
  Services services, {
  Size size = const Size(412, 3000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: coquiTheme(),
      home: Scaffold(
        backgroundColor: NocheColors.ground,
        body: YoScreen(services: services),
      ),
    ),
  );
  await settle(tester);
}

Future<void> _pumpMoveSheetTrigger(
  WidgetTester tester,
  Services services, {
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: coquiTheme(),
      home: Scaffold(
        backgroundColor: NocheColors.ground,
        body: Builder(
          builder: (context) => Center(
            child: NochePrimaryButton(
              key: const Key('open-move-sheet'),
              label: backupMoveTitle,
              onPressed: () => showMoveProgressSheet(context, services),
            ),
          ),
        ),
      ),
    ),
  );
  await settle(tester);
}

void main() {
  group('Yo backup and start over rows', () {
    testWidgets(
      'hidden when progressBackup is null even with saver and picker',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        final services = _buildServices(
          clock: clock,
          progressBackup: null,
          backupFileSaver: FakeBackupFileSaver(place: 'Downloads'),
          filePicker: FakeImportFilePicker(),
        );

        await _pumpYoWithServices(tester, services);

        expect(find.byKey(const Key('yo-move-progress-row')), findsNothing);
        expect(find.byKey(const Key('yo-start-over-row')), findsNothing);
        expect(find.text(backupMoveTitle), findsNothing);
        expect(find.text(startOverTitle), findsNothing);
        expect(find.byKey(const Key('about-row')), findsOneWidget);
      },
    );

    testWidgets('visible above About when progressBackup is provided', (
      tester,
    ) async {
      final clock = FakeClock(
        DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
      );
      final services = _buildServices(
        clock: clock,
        progressBackup: FakeProgressBackup(),
      );

      await _pumpYoWithServices(tester, services);

      expect(find.byKey(const Key('yo-move-progress-row')), findsOneWidget);
      expect(find.byKey(const Key('yo-start-over-row')), findsOneWidget);
      expect(find.byKey(const Key('about-row')), findsOneWidget);

      final texts = yoTexts(tester);
      final moveIdx = texts.indexOf(backupMoveTitle);
      final startOverIdx = texts.indexOf(startOverTitle);
      final aboutIdx = texts.indexOf(aboutRow);
      expect(moveIdx, isNonNegative);
      expect(startOverIdx, greaterThan(moveIdx));
      expect(aboutIdx, greaterThan(startOverIdx));
    });
  });

  for (final input in ['wheel', 'trackpad', 'PageDown']) {
    testWidgets(
      'Yo at 1280×800 reaches Level check and both backup rows with $input',
      (tester) async {
        final services = _buildServices(
          clock: FakeClock(referenceNowMs),
          progressBackup: FakeProgressBackup(),
        );
        await _pumpYoWithServices(
          tester,
          services,
          size: const Size(1280, 800),
        );
        await tester.pumpAndSettle();

        final scroll = find.byKey(const Key('me-scroll'));
        final startOver = find.byKey(const Key('yo-start-over-row'));
        expect(startOver.hitTestable(), findsNothing);
        switch (input) {
          case 'wheel':
            await tester.sendEventToBinding(
              PointerScrollEvent(
                position: tester.getCenter(scroll),
                scrollDelta: const Offset(0, 600),
              ),
            );
          case 'trackpad':
            await tester.trackpadFling(scroll, const Offset(0, -550), 1500);
          case 'PageDown':
            await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        }
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('yo-level-check')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('yo-move-progress-row')).hitTestable(),
          findsOneWidget,
        );
        expect(startOver.hitTestable(), findsOneWidget);
      },
      variant: TargetPlatformVariant.desktop(),
    );
  }

  group('Move my progress sheet', () {
    testWidgets('save succeeds with exact backupFileName and file text', (
      tester,
    ) async {
      final made = DateTime(2026, 12, 8, 14, 3);
      final clock = FakeClock(made.millisecondsSinceEpoch);
      final backup = FakeProgressBackup();
      final saver = FakeBackupFileSaver(place: 'Downloads');
      final services = _buildServices(
        clock: clock,
        progressBackup: backup,
        backupFileSaver: saver,
      );

      await _pumpYoWithServices(tester, services);
      await tester.tap(find.byKey(const Key('yo-move-progress-row')));
      await settle(tester);

      expect(find.byKey(const Key('move-progress-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('backup-save-button')));
      await settle(tester);

      expect(saver.saveAttempts.length, 1);
      expect(saver.saveAttempts.single.fileName, backupFileName(made));
      expect(saver.saveAttempts.single.text, await backup.makeFile());
      expect(find.byKey(const Key('backup-status-message')), findsOneWidget);
      expect(find.text(backupSavedTo('Downloads')), findsOneWidget);
      expect(find.byKey(const Key('backup-error-message')), findsNothing);
    });

    testWidgets('save cancel shows neither status nor error', (tester) async {
      final clock = FakeClock(
        DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
      );
      final saver = FakeBackupFileSaver(place: null);
      final services = _buildServices(
        clock: clock,
        progressBackup: FakeProgressBackup(),
        backupFileSaver: saver,
      );

      await _pumpYoWithServices(tester, services);
      await tester.tap(find.byKey(const Key('yo-move-progress-row')));
      await settle(tester);

      await tester.tap(find.byKey(const Key('backup-save-button')));
      await settle(tester);

      expect(saver.saveAttempts.length, 1);
      expect(find.byKey(const Key('backup-status-message')), findsNothing);
      expect(find.byKey(const Key('backup-error-message')), findsNothing);
    });

    testWidgets('save shows writeFailed when saver throws or is null', (
      tester,
    ) async {
      final clock = FakeClock(
        DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
      );

      final throwingServices = _buildServices(
        clock: clock,
        progressBackup: FakeProgressBackup(),
        backupFileSaver: _ThrowingBackupFileSaver(),
      );
      await _pumpYoWithServices(tester, throwingServices);
      await tester.tap(find.byKey(const Key('yo-move-progress-row')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('backup-save-button')));
      await settle(tester);
      expect(find.text(backupErrorWriteFailed), findsOneWidget);

      final nullSaverServices = _buildServices(
        clock: clock,
        progressBackup: FakeProgressBackup(),
        backupFileSaver: null,
      );
      await _pumpYoWithServices(tester, nullSaverServices);
      await tester.tap(find.byKey(const Key('yo-move-progress-row')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('backup-save-button')));
      await settle(tester);
      expect(find.text(backupErrorWriteFailed), findsOneWidget);
    });

    testWidgets(
      'open shows formatted summary and replaces progress on confirm',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        final summary = BackupSummary(
          made: DateTime(2026, 12, 8),
          build: '412',
          wordsByLanguage: const {'es': 312, 'fr': 20},
          streakDays: 14,
          totalMinutes: 580,
          bookCount: 3,
          savedVideoCount: 5,
        );
        const backupText = '{"format":"coqui-progress","version":1}';
        final backup = FakeProgressBackup(summary: summary);
        final picker = FakeImportFilePicker([
          PickedImportFile(
            name: 'coqui-progress-2026-12-08.json',
            bytes: Uint8List.fromList(utf8.encode(backupText)),
          ),
        ]);
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          filePicker: picker,
        );

        await _pumpYoWithServices(tester, services);
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);

        expect(picker.asked, [
          ['json'],
        ]);
        expect(
          find.byKey(const Key('backup-restore-confirm-view')),
          findsOneWidget,
        );
        expect(
          find.text(
            'From Dec 8, 2026. Spanish: 312 words. French: 20 words. '
            '14-day streak. 9 h 40 min. 3 books. 5 videos.',
          ),
          findsOneWidget,
        );
        expect(find.text(backupReplacePrompt), findsOneWidget);
        expect(find.text(backupReplaceButton), findsOneWidget);
        expect(find.text(backupCancelButton), findsOneWidget);
        expect(backup.restoreAttempts, isEmpty);

        await tester.tap(find.byKey(const Key('backup-restore-confirm')));
        await settle(tester);

        expect(backup.restoreAttempts, [backupText]);
        expect(sheetOpen(tester), isFalse);
      },
    );

    testWidgets(
      'open cancel at file picker and cancel at confirm do not restore',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        final backup = FakeProgressBackup();
        final picker = FakeImportFilePicker([
          null,
          PickedImportFile(
            name: 'coqui-progress-2026-12-08.json',
            bytes: Uint8List.fromList(
              utf8.encode('{"format":"coqui-progress"}'),
            ),
          ),
        ]);
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          filePicker: picker,
        );

        await _pumpYoWithServices(tester, services);
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);

        // Cancel at picker
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(find.byKey(const Key('move-progress-sheet')), findsOneWidget);
        expect(find.byKey(const Key('backup-error-message')), findsNothing);
        expect(backup.restoreAttempts, isEmpty);

        // Pick a valid file, then cancel at confirmation
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(
          find.byKey(const Key('backup-restore-confirm-view')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('backup-restore-cancel')));
        await settle(tester);

        expect(find.byKey(const Key('move-progress-sheet')), findsOneWidget);
        expect(backup.restoreAttempts, isEmpty);
      },
    );

    testWidgets(
      'shows exact error for every refusal reason and missing picker',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );

        // 1. filePicker == null
        final noPickerServices = _buildServices(
          clock: clock,
          progressBackup: FakeProgressBackup(),
          filePicker: null,
        );
        await _pumpYoWithServices(tester, noPickerServices);
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(find.text(backupErrorPickerUnavailable), findsOneWidget);

        // 2. Invalid UTF-8 bytes -> notBackup
        final invalidUtf8Backup = FakeProgressBackup();
        final invalidUtf8Picker = FakeImportFilePicker([
          PickedImportFile(
            name: 'bad.json',
            bytes: Uint8List.fromList([0xFF, 0xFE, 0xFD]),
          ),
        ]);
        await _pumpYoWithServices(
          tester,
          _buildServices(
            clock: clock,
            progressBackup: invalidUtf8Backup,
            filePicker: invalidUtf8Picker,
          ),
        );
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(find.text(backupErrorNotBackup), findsOneWidget);
        expect(invalidUtf8Backup.restoreAttempts, isEmpty);

        // 3. inspect BackupFileReason cases
        final inspectCases = <(BackupFileReason, String)>[
          (BackupFileReason.notBackup, backupErrorNotBackup),
          (BackupFileReason.newerVersion, backupErrorNewerVersion),
          (BackupFileReason.damaged, backupErrorDamaged),
        ];
        for (final (reason, expectedText) in inspectCases) {
          final backup = FakeProgressBackup(
            inspectError: BackupFileException(reason),
          );
          final picker = FakeImportFilePicker([
            PickedImportFile(
              name: 'backup.json',
              bytes: Uint8List.fromList(utf8.encode('{}')),
            ),
          ]);
          await _pumpYoWithServices(
            tester,
            _buildServices(
              clock: clock,
              progressBackup: backup,
              filePicker: picker,
            ),
          );
          await tester.tap(find.byKey(const Key('yo-move-progress-row')));
          await settle(tester);
          await tester.tap(find.byKey(const Key('backup-open-button')));
          await settle(tester);

          expect(find.text(expectedText), findsOneWidget);
          expect(backup.restoreAttempts, isEmpty);
        }

        // 4. Throwing picker -> damaged
        await _pumpYoWithServices(
          tester,
          _buildServices(
            clock: clock,
            progressBackup: FakeProgressBackup(),
            filePicker: _ThrowingImportFilePicker(),
          ),
        );
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(find.text(backupErrorDamaged), findsOneWidget);

        // 5. writeFailed on restore stays open and shows writeFailed error
        final writeFailBackup = FakeProgressBackup(
          restoreError: const BackupFileException(BackupFileReason.writeFailed),
        );
        final writeFailPicker = FakeImportFilePicker([
          PickedImportFile(
            name: 'backup.json',
            bytes: Uint8List.fromList(
              utf8.encode('{"format":"coqui-progress"}'),
            ),
          ),
        ]);
        await _pumpYoWithServices(
          tester,
          _buildServices(
            clock: clock,
            progressBackup: writeFailBackup,
            filePicker: writeFailPicker,
          ),
        );
        await tester.tap(find.byKey(const Key('yo-move-progress-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('backup-restore-confirm')));
        await settle(tester);

        expect(sheetOpen(tester), isTrue);
        expect(find.byKey(const Key('move-progress-sheet')), findsOneWidget);
        expect(find.text(backupErrorWriteFailed), findsOneWidget);
      },
    );

    testWidgets(
      'showMoveProgressSheet at 390x844 keeps Save and Open buttons reachable and tappable with zero overflow',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        const backupText = '{"format":"coqui-progress","version":1}';
        final backup = FakeProgressBackup();
        final saver = FakeBackupFileSaver(place: 'Downloads');
        final picker = FakeImportFilePicker([
          PickedImportFile(
            name: 'coqui-progress-2026-12-08.json',
            bytes: Uint8List.fromList(utf8.encode(backupText)),
          ),
        ]);
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          backupFileSaver: saver,
          filePicker: picker,
        );

        await _pumpMoveSheetTrigger(
          tester,
          services,
          size: const Size(390, 844),
        );

        await tester.tap(find.byKey(const Key('open-move-sheet')));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('move-progress-scroll')), findsOneWidget);

        final saveButton = find.byKey(const Key('backup-save-button'));
        final openButton = find.byKey(const Key('backup-open-button'));
        expect(saveButton, findsOneWidget);
        expect(openButton, findsOneWidget);
        expect(find.text(backupSaveButton), findsOneWidget);
        expect(find.text(backupOpenButton), findsOneWidget);

        final saveRect = tester.getRect(saveButton);
        expect(saveRect.top, greaterThanOrEqualTo(0));
        expect(saveRect.bottom, lessThanOrEqualTo(844));
        expect(saveRect.left, greaterThanOrEqualTo(0));
        expect(saveRect.right, lessThanOrEqualTo(390));
        expect(saveButton.hitTestable(), findsOneWidget);

        final openRect = tester.getRect(openButton);
        expect(openRect.top, greaterThanOrEqualTo(0));
        expect(openRect.bottom, lessThanOrEqualTo(844));
        expect(openRect.left, greaterThanOrEqualTo(0));
        expect(openRect.right, lessThanOrEqualTo(390));
        expect(openButton.hitTestable(), findsOneWidget);

        await tester.tap(saveButton);
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(saver.saveAttempts.length, 1);
        expect(find.byKey(const Key('backup-status-message')), findsOneWidget);
        final openRectAfterSave = tester.getRect(openButton);
        expect(openRectAfterSave.top, greaterThanOrEqualTo(0));
        expect(openRectAfterSave.bottom, lessThanOrEqualTo(844));
        expect(openButton.hitTestable(), findsOneWidget);

        await tester.tap(openButton);
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(picker.asked, [
          ['json'],
        ]);
        expect(
          find.byKey(const Key('backup-restore-confirm-view')),
          findsOneWidget,
        );

        final confirmButton = find.byKey(const Key('backup-restore-confirm'));
        final cancelButton = find.byKey(const Key('backup-restore-cancel'));
        final confirmRect = tester.getRect(confirmButton);
        final cancelRect = tester.getRect(cancelButton);
        expect(confirmRect.top, greaterThanOrEqualTo(0));
        expect(confirmRect.bottom, lessThanOrEqualTo(844));
        expect(confirmButton.hitTestable(), findsOneWidget);
        expect(cancelRect.top, greaterThanOrEqualTo(0));
        expect(cancelRect.bottom, lessThanOrEqualTo(844));
        expect(cancelButton.hitTestable(), findsOneWidget);
      },
    );

    testWidgets(
      'showMoveProgressSheet scrolls cleanly on compact phone viewport with status banner and zero overflow',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        const backupText = '{"format":"coqui-progress","version":1}';
        final backup = FakeProgressBackup();
        final saver = FakeBackupFileSaver(place: 'Downloads');
        final picker = FakeImportFilePicker([
          PickedImportFile(
            name: 'coqui-progress-2026-12-08.json',
            bytes: Uint8List.fromList(utf8.encode(backupText)),
          ),
        ]);
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          backupFileSaver: saver,
          filePicker: picker,
        );

        await _pumpMoveSheetTrigger(
          tester,
          services,
          size: const Size(390, 260),
        );

        await tester.tap(find.byKey(const Key('open-move-sheet')));
        await settle(tester);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.byKey(const Key('backup-save-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('backup-save-button')));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(saver.saveAttempts.length, 1);
        expect(find.byKey(const Key('backup-status-message')), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('backup-open-button')));
        await tester.pumpAndSettle();
        final openRect = tester.getRect(
          find.byKey(const Key('backup-open-button')),
        );
        expect(openRect.top, greaterThanOrEqualTo(0));
        expect(openRect.bottom, lessThanOrEqualTo(260));
        expect(
          find.byKey(const Key('backup-open-button')).hitTestable(),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('backup-open-button')));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(picker.asked, [
          ['json'],
        ]);
        expect(
          find.byKey(const Key('backup-restore-confirm-view')),
          findsOneWidget,
        );
      },
    );
  });

  group('Start over sheet', () {
    testWidgets(
      'step 1 lists erased items, saves backup first, and cancels safely',
      (tester) async {
        final made = DateTime(2026, 12, 8, 14, 3);
        final clock = FakeClock(made.millisecondsSinceEpoch);
        final backup = FakeProgressBackup();
        final saver = FakeBackupFileSaver(place: 'Files');
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          backupFileSaver: saver,
        );

        await _pumpYoWithServices(tester, services);
        await tester.tap(find.byKey(const Key('yo-start-over-row')));
        await settle(tester);

        expect(find.byKey(const Key('start-over-step-1')), findsOneWidget);
        expect(find.text(startOverIntro), findsOneWidget);
        for (final item in startOverEraseItems) {
          expect(find.text(item), findsOneWidget);
        }
        expect(find.text(startOverSaveBackupFirst), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('start-over-step-1')),
            matching: find.text(startOverContinueButton),
          ),
          findsOneWidget,
        );
        expect(find.text(backupCancelButton), findsOneWidget);
        expect(find.text(startOverEraseEverythingButton), findsNothing);
        expect(backup.eraseAttempts, 0);

        // Save backup first succeeds
        await tester.tap(find.byKey(const Key('start-over-save-backup')));
        await settle(tester);
        expect(saver.saveAttempts.length, 1);
        expect(find.text(backupSavedTo('Files')), findsOneWidget);
        expect(backup.eraseAttempts, 0);

        // Save backup cancel shows nothing
        saver.place = null;
        await tester.tap(find.byKey(const Key('start-over-save-backup')));
        await settle(tester);
        expect(
          find.byKey(const Key('start-over-status-message')),
          findsNothing,
        );
        expect(find.byKey(const Key('start-over-error-message')), findsNothing);

        // Cancel on step 1 closes without erasing
        await tester.tap(find.byKey(const Key('start-over-cancel')));
        await settle(tester);
        expect(sheetOpen(tester), isFalse);
        expect(backup.eraseAttempts, 0);
      },
    );

    testWidgets(
      'save backup first failure shows writeFailed and step 2 cancel does not erase',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );
        final backup = FakeProgressBackup();
        final services = _buildServices(
          clock: clock,
          progressBackup: backup,
          backupFileSaver: _ThrowingBackupFileSaver(),
        );

        await _pumpYoWithServices(tester, services);
        await tester.tap(find.byKey(const Key('yo-start-over-row')));
        await settle(tester);

        await tester.tap(find.byKey(const Key('start-over-save-backup')));
        await settle(tester);
        expect(find.text(backupErrorWriteFailed), findsOneWidget);
        expect(backup.eraseAttempts, 0);

        // Advance to step 2
        await tester.tap(find.byKey(const Key('start-over-continue')));
        await settle(tester);
        expect(find.byKey(const Key('start-over-step-2')), findsOneWidget);
        expect(find.text(startOverSecondConfirmTitle), findsOneWidget);
        expect(find.text(startOverSecondConfirmBody), findsOneWidget);
        expect(find.text(startOverEraseEverythingButton), findsOneWidget);
        expect(find.text(backupCancelButton), findsOneWidget);
        expect(backup.eraseAttempts, 0);

        // Cancel on step 2
        await tester.tap(find.byKey(const Key('start-over-erase-cancel')));
        await settle(tester);
        expect(sheetOpen(tester), isFalse);
        expect(backup.eraseAttempts, 0);
      },
    );

    testWidgets(
      'confirming step 2 calls eraseAll and closes; failure keeps sheet open',
      (tester) async {
        final clock = FakeClock(
          DateTime(2026, 12, 8, 14, 3).millisecondsSinceEpoch,
        );

        // Success case
        final okBackup = FakeProgressBackup();
        await _pumpYoWithServices(
          tester,
          _buildServices(clock: clock, progressBackup: okBackup),
        );
        await tester.tap(find.byKey(const Key('yo-start-over-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('start-over-continue')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('start-over-erase-confirm')));
        await settle(tester);

        expect(okBackup.eraseAttempts, 1);
        expect(sheetOpen(tester), isFalse);

        // Failure case
        final failBackup = FakeProgressBackup(
          eraseError: StateError('delete failed'),
        );
        await _pumpYoWithServices(
          tester,
          _buildServices(clock: clock, progressBackup: failBackup),
        );
        await tester.tap(find.byKey(const Key('yo-start-over-row')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('start-over-continue')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('start-over-erase-confirm')));
        await settle(tester);

        expect(failBackup.eraseAttempts, 1);
        expect(sheetOpen(tester), isTrue);
        expect(find.byKey(const Key('start-over-step-2')), findsOneWidget);
        expect(find.text(startOverErrorEraseFailed), findsOneWidget);
      },
    );
  });

  group('formatBackupSummary', () {
    test('matches exact design example', () {
      final summary = BackupSummary(
        made: DateTime(2026, 12, 8, 14, 3),
        build: '412',
        wordsByLanguage: const {'es': 312, 'fr': 20},
        streakDays: 14,
        totalMinutes: 580,
        bookCount: 3,
        savedVideoCount: 5,
      );
      expect(
        formatBackupSummary(summary),
        'From Dec 8, 2026. Spanish: 312 words. French: 20 words. '
        '14-day streak. 9 h 40 min. 3 books. 5 videos.',
      );
    });

    test('formats singulars, 0 min, 45 min, exact hours, and empty words', () {
      final singulars = BackupSummary(
        made: DateTime.utc(2027, 1, 5, 23, 30),
        build: '413',
        wordsByLanguage: const {'ar': 1},
        streakDays: 1,
        totalMinutes: 45,
        bookCount: 1,
        savedVideoCount: 1,
      );
      expect(
        formatBackupSummary(singulars),
        'From Jan 5, 2027. Arabic: 1 word. 1-day streak. 45 min. 1 book. 1 video.',
      );

      final exactHours = BackupSummary(
        made: DateTime(2026, 5, 19),
        build: '413',
        wordsByLanguage: const {},
        streakDays: 0,
        totalMinutes: 120,
        bookCount: 0,
        savedVideoCount: 0,
      );
      expect(
        formatBackupSummary(exactHours),
        'From May 19, 2026. 0-day streak. 2 h. 0 books. 0 videos.',
      );

      final zeroMins = BackupSummary(
        made: DateTime(2026, 3, 1),
        build: '413',
        wordsByLanguage: const {},
        streakDays: 0,
        totalMinutes: 0,
        bookCount: 0,
        savedVideoCount: 0,
      );
      expect(
        formatBackupSummary(zeroMins),
        'From Mar 1, 2026. 0-day streak. 0 min. 0 books. 0 videos.',
      );
    });

    test('uses custom languageNames override and falls back to code', () {
      final summary = BackupSummary(
        made: DateTime(2026, 7, 4),
        build: '413',
        wordsByLanguage: const {'es': 10, 'pt': 4},
        streakDays: 2,
        totalMinutes: 15,
        bookCount: 0,
        savedVideoCount: 0,
      );
      expect(
        formatBackupSummary(summary, languageNames: const {'es': 'Castilian'}),
        'From Jul 4, 2026. Castilian: 10 words. pt: 4 words. '
        '2-day streak. 15 min. 0 books. 0 videos.',
      );
    });
  });
}
