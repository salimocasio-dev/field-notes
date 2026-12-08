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

/// Where an Android backup went: `the <folder> folder` for the last non-empty
/// segment of [directoryPath], or `the folder you picked` when it has none.
String androidBackupPlace(String directoryPath) {
  final segments = directoryPath.split('/').where((s) => s.isNotEmpty);
  return segments.isEmpty
      ? 'the folder you picked'
      : 'the ${segments.last} folder';
}
