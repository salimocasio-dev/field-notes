import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart' show BackupFileSaver;
import 'package:coqui_platform/src/backup/backup_file_saver.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

Future<String?> _systemPickDirectory() => getDirectoryPath();

/// The [BackupFileSaver] of a phone build. On Android the learner picks a
/// folder (file_selector) and the file is written there; on iOS it is written
/// into the app's Documents folder, which the app shows in the Files app.
///
/// The text goes to a temporary file in the same folder and is renamed over
/// the final name, so a failed write never leaves half a backup under the
/// real name, and an older file of the same name is replaced.
class IoBackupFileSaver implements BackupFileSaver {
  IoBackupFileSaver.android({
    @visibleForTesting Future<String?> Function()? pickDirectory,
  }) : _pick = pickDirectory ?? _systemPickDirectory,
       _documents = null;

  IoBackupFileSaver.ios({
    @visibleForTesting Future<Directory> Function()? documentsDirectory,
  }) : _pick = null,
       _documents = documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<String?> Function()? _pick;
  final Future<Directory> Function()? _documents;

  int _seq = 0;

  @override
  Future<String?> save(String fileName, String text) async {
    checkBackupFileName(fileName);
    final String dirPath;
    final String place;
    final pick = _pick;
    if (pick != null) {
      final picked = await pick();
      if (picked == null) return null;
      dirPath = picked;
      place = androidBackupPlace(picked);
    } else {
      final dir = await _documents!();
      await dir.create(recursive: true);
      dirPath = dir.path;
      place = iosBackupPlace;
    }
    final tmp = File(
      '$dirPath/.$fileName.${DateTime.now().microsecondsSinceEpoch}-${_seq++}.tmp',
    );
    try {
      await tmp.writeAsString(text, encoding: utf8, flush: true);
      await tmp.rename('$dirPath/$fileName');
    } catch (_) {
      try {
        await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    return place;
  }
}

/// The saver for this host, or null where there is none.
BackupFileSaver? backupFileSaverFor({
  required bool isAndroid,
  required bool isIos,
}) {
  if (isAndroid) return IoBackupFileSaver.android();
  if (isIos) return IoBackupFileSaver.ios();
  return null;
}
