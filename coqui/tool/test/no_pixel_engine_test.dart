// The old CPU pixel engine is gone from coqui/. This test keeps it gone: no
// tracked file under coqui/ names it again.
//
// Run at coqui/:  dart test tool/test

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

// Written with one-letter classes so that this file never matches itself.
final _forbidden = <RegExp>[
  RegExp(r'coqui[_]pixel'),
  RegExp(r'Pp[E]ngine'),
  RegExp(r'Pixel[V]iew'),
  RegExp(r'FilterQuality\.none'),
];

// The one line still allowed: a comment that the coqui_contracts lane rewords
// via the request 1403-pixel-out-needs-coqui-contracts-mulberry32-comment.md.
const _allowedFile =
    'coqui/packages/core/coqui_contracts/lib/src/mulberry32.dart';
// Two pieces, so that this file does not match itself.
const _allowedLine =
    "// kept private here. The public imul is order 10's, in coqui"
    '_pixel, and';

// Two pieces, so that this file does not match itself.
const _package =
    'coqui/packages/core/coqui_'
    'pixel';

Directory _findRealRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/coqui/pubspec.yaml').existsSync() &&
        File('${dir.path}/coqui/tool/check_boundaries.dart').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('could not locate repo root from ${Directory.current}');
    }
    dir = parent;
  }
}

List<String> _tracked(Directory root, String path) {
  final result = Process.runSync(
    'git',
    ['ls-files', '-z', '--', path],
    workingDirectory: root.path,
    stdoutEncoding: utf8,
  );
  if (result.exitCode != 0) {
    throw StateError('git ls-files failed: ${result.stderr}');
  }
  return (result.stdout as String)
      .split('\u0000')
      .where((p) => p.isNotEmpty)
      .toList();
}

/// The text of [file], or null for a binary or undecodable one.
String? _text(File file) {
  final bytes = file.readAsBytesSync();
  if (bytes.contains(0)) return null;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

void main() {
  late Directory root;

  setUpAll(() => root = _findRealRepoRoot());

  test('no tracked file under coqui/ names the old pixel engine', () {
    final files = _tracked(root, 'coqui');
    expect(files, isNotEmpty);
    final hits = <String>[];
    for (final path in files) {
      final file = File('${root.path}/$path');
      // A file deleted in the working tree is still listed until staged.
      if (!file.existsSync()) continue;
      final text = _text(file);
      if (text == null) continue;
      final lines = const LineSplitter().convert(text);
      for (var i = 0; i < lines.length; i++) {
        if (path == _allowedFile && lines[i].trim() == _allowedLine) continue;
        if (_forbidden.any((pattern) => pattern.hasMatch(lines[i]))) {
          hits.add('$path:${i + 1}');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('the old pixel engine package does not exist', () {
    // Only the pubspec: a clone that ran `pub get` before this package was
    // removed keeps an untracked .dart_tool folder behind.
    expect(File('${root.path}/$_package/pubspec.yaml').existsSync(), isFalse);
    expect(_tracked(root, _package), isEmpty);
  });
}
