import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Supplies a fixed empty v1 backup and a configurable inspection result.
/// Restore and erase attempts are recorded in memory. Inspection accepts any
/// text when no error is configured, and operations leave real stores alone.
class FakeProgressBackup implements ProgressBackup {
  FakeProgressBackup({
    BackupSummary? summary,
    this.inspectError,
    this.restoreError,
    this.eraseError,
  }) : summary = summary ?? _emptySummary;

  static final _made = DateTime.utc(2026, 12, 8);
  static const _build = 'dev';
  static final _file = jsonEncode({
    'format': kBackupFormat,
    'version': 1,
    'made': _made.toIso8601String(),
    'build': _build,
    'keys': <String, String>{},
    'books': <String, String>{},
  });
  static final _emptySummary = BackupSummary(
    made: _made,
    build: _build,
    wordsByLanguage: const {},
    streakDays: 0,
    totalMinutes: 0,
    bookCount: 0,
    savedVideoCount: 0,
  );

  /// Returned by [inspect] when inspection succeeds.
  BackupSummary summary;

  /// Thrown by [inspect] and checked first by [restore].
  BackupFileException? inspectError;

  /// Thrown by [restore] after successful inspection.
  BackupFileException? restoreError;

  /// Thrown by [eraseAll] after counting the attempt.
  Object? eraseError;

  /// The original text of every [restore] attempt, in call order.
  final List<String> restoreAttempts = [];

  /// The number of [eraseAll] attempts, including failures.
  int eraseAttempts = 0;

  @override
  Future<String> makeFile() async => _file;

  @override
  BackupSummary inspect(String text) {
    final error = inspectError;
    if (error != null) throw error;
    return summary;
  }

  @override
  Future<void> restore(String text) async {
    restoreAttempts.add(text);
    inspect(text);
    final error = restoreError;
    if (error != null) throw error;
  }

  @override
  Future<void> eraseAll() async {
    eraseAttempts++;
    final error = eraseError;
    if (error != null) throw error;
  }
}

/// Records save attempts in memory and returns the configured place or null
/// for cancellation. All file and platform interactions are simulated.
class FakeBackupFileSaver implements BackupFileSaver {
  FakeBackupFileSaver({this.place});

  /// The destination to report for the next save, or null to cancel.
  String? place;

  /// Every original name and text passed to [save], in call order.
  final List<({String fileName, String text})> saveAttempts = [];

  @override
  Future<String?> save(String fileName, String text) async {
    saveAttempts.add((fileName: fileName, text: text));
    return place;
  }
}
