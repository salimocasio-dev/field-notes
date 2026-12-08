import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart' show BackupFileSaver;
import 'package:coqui_platform/src/backup/backup_file_saver.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// The [BackupFileSaver] of a phone build. On Android the system save screen
/// over the method channel [backupFileChannelName] (native side in the app):
/// the learner picks the folder and the app writes through the URI the system
/// grants. A missing native side, an error or an answer that is not a bool
/// throws; only a false answer is a cancel. On iOS the file is written into the
/// app's Documents folder, which the app shows in the Files app.
///
/// On iOS the text goes to a temporary file in the same folder and is renamed
/// over the final name, so a failed write never leaves half a backup under the
/// real name, and an older file of the same name is replaced.
class IoBackupFileSaver implements BackupFileSaver {
  IoBackupFileSaver.android({@visibleForTesting MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(backupFileChannelName),
      _documents = null;

  IoBackupFileSaver.ios({
    @visibleForTesting Future<Directory> Function()? documentsDirectory,
  }) : _channel = null,
       _documents = documentsDirectory ?? getApplicationDocumentsDirectory;

  final MethodChannel? _channel;
  final Future<Directory> Function()? _documents;

  int _seq = 0;

  @override
  Future<String?> save(String fileName, String text) async {
    checkBackupFileName(fileName);
    final channel = _channel;
    if (channel != null) return _saveAndroid(channel, fileName, text);
    final dir = await _documents!();
    await dir.create(recursive: true);
    final dirPath = dir.path;
    const place = iosBackupPlace;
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

  Future<String?> _saveAndroid(
    MethodChannel channel,
    String fileName,
    String text,
  ) async {
    final Object? answer;
    try {
      answer = await channel.invokeMethod<Object?>('saveDocument', {
        'fileName': fileName,
        'mimeType': 'application/json',
        'bytes': Uint8List.fromList(utf8.encode(text)),
      });
    } on MissingPluginException catch (e) {
      throw StateError('The app cannot save a backup file here: $e');
    }
    if (answer == true) return androidBackupPlace;
    if (answer == false) return null;
    throw StateError(
      'The app answered the save with $answer, not true or false',
    );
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
