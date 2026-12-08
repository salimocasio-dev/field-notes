/// Shared by the web and phone backup file savers. No `dart:io`, no browser code.
library;

/// Throws [ArgumentError] unless [name] is a plain file name: not empty, no `/`
/// or `\`, and not `.`, `..` or a name that starts with a dot.
void checkBackupFileName(String name) {
  if (name.isEmpty ||
      name.contains('/') ||
      name.contains('\\') ||
      name.startsWith('.')) {
    throw ArgumentError.value(name, 'fileName', 'not a plain file name');
  }
}

/// Where a web backup goes, as shown in "Saved to `<place>`.".
const String webBackupPlace = 'your downloads';

/// Where an iOS backup goes, as shown in "Saved to `<place>`.".
const String iosBackupPlace = 'the Files app';

/// Where an Android backup went: the learner picked the folder on the system
/// save screen, and the system does not tell its name.
const String androidBackupPlace = 'the folder you picked';

/// The method channel of saving the backup file on Android. The native side is
/// in the app. Dart to native is `saveDocument` with `{'fileName': a string,
/// 'mimeType': 'application/json', 'bytes': a Uint8List}`. The native side
/// opens the system save screen (`Intent.ACTION_CREATE_DOCUMENT`, type
/// `application/json`, `EXTRA_TITLE` = fileName), where the learner picks the
/// folder, and writes the bytes through `contentResolver.openOutputStream(uri,
/// "wt")`. It answers true when written and false when the learner cancelled,
/// and raises a PlatformException when the write fails.
const String backupFileChannelName = 'coqui/backup_file';
