import 'package:coqui_contracts/coqui_contracts.dart';

// ---- Move my progress & Start over (docs/proyecto/40-word-names-and-backup.md) ----

const String backupMoveTitle = 'Move my progress';
const String startOverTitle = 'Start over';

const String backupMoveIntro =
    'Save your progress to a file, or open a backup file from another device.';
const String backupSaveButton = 'Save a backup file';
const String backupOpenButton = 'Open a backup file';
String backupSavedTo(String place) => 'Saved to $place.';
const String backupReplacePrompt = 'Replace my progress with this file?';
const String backupReplaceButton = 'Replace';
const String backupCancelButton = 'Cancel';

const String backupErrorNotBackup = 'This is not a Coquí backup file.';
const String backupErrorNewerVersion =
    'This file is from a newer Coquí. Update the app first.';
const String backupErrorDamaged = 'This file is damaged. Nothing was changed.';
const String backupErrorWriteFailed =
    'Coquí could not save it. Nothing was changed.';
const String backupErrorPickerUnavailable =
    'Opening a backup file is not available here.';

String backupErrorForReason(BackupFileReason reason) => switch (reason) {
  BackupFileReason.notBackup => backupErrorNotBackup,
  BackupFileReason.newerVersion => backupErrorNewerVersion,
  BackupFileReason.damaged => backupErrorDamaged,
  BackupFileReason.writeFailed => backupErrorWriteFailed,
};

const List<String> _backupMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const Map<String, String> _fallbackLanguageNames = {
  'es': 'Spanish',
  'fr': 'French',
  'ar': 'Arabic',
};

/// Formats [summary] for display before confirming a backup restore.
///
/// Uses [BackupSummary.made] fields directly without converting to local time.
String formatBackupSummary(
  BackupSummary summary, {
  Map<String, String> languageNames = const {},
}) {
  final parts = <String>[
    'From ${_backupMonths[summary.made.month - 1]} ${summary.made.day}, ${summary.made.year}.',
  ];

  for (final entry in summary.wordsByLanguage.entries) {
    final name =
        languageNames[entry.key] ??
        _fallbackLanguageNames[entry.key] ??
        entry.key;
    final unit = entry.value == 1 ? 'word' : 'words';
    parts.add('$name: ${entry.value} $unit.');
  }

  parts.add('${summary.streakDays}-day streak.');

  final total = summary.totalMinutes < 0 ? 0 : summary.totalMinutes;
  final hours = total ~/ 60;
  final mins = total % 60;
  if (hours > 0 && mins > 0) {
    parts.add('$hours h $mins min.');
  } else if (hours > 0) {
    parts.add('$hours h.');
  } else {
    parts.add('$mins min.');
  }

  parts.add(
    '${summary.bookCount} ${summary.bookCount == 1 ? 'book' : 'books'}.',
  );
  parts.add(
    '${summary.savedVideoCount} ${summary.savedVideoCount == 1 ? 'video' : 'videos'}.',
  );

  return parts.join(' ');
}

const String startOverIntro = 'Starting over erases everything on this device:';
const String startOverBullet = '•';
const List<String> startOverEraseItems = [
  "Every language's words",
  'Your streak and minutes',
  'The Town',
  'Books',
  'Videos',
  'Settings',
];
const String startOverSaveBackupFirst = 'Save a backup file first';
const String startOverContinueButton = 'Start over';
const String startOverSecondConfirmTitle = 'Erase everything on this device?';
const String startOverSecondConfirmBody =
    'This cannot be undone unless you saved a backup file.';
const String startOverEraseEverythingButton = 'Erase everything';
const String startOverErrorEraseFailed =
    'Coquí could not erase your progress. Try again.';
