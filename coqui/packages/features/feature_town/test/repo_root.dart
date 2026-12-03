import 'dart:io';

/// The repo root, found by walking up from the working directory to the folder that holds `content/town`.
Directory repoRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 10; i++) {
    if (Directory('${dir.path}/content/town/es').existsSync()) return dir;
    dir = dir.parent;
  }
  throw StateError('repo root with content/town/es not found');
}
