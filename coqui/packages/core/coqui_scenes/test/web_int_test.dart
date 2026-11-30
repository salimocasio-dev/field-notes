// A 32-bit multiply must go through imul (page 12, section 6): on the web `*` on integers is a double product, which loses
// the low bits past 2^53, so a hash written with it differs from the VM's (A comer's moves hash did, and every comer
// picture failed in the browser). This guard is narrow: the FNV prime may only appear in a line that calls imul.
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the FNV prime is only ever multiplied with imul', () {
    final lib = Directory('lib');
    expect(lib.existsSync(), isTrue, reason: 'run from the package folder');
    final bad = <String>[];
    var files = 0;
    for (final e in lib.listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      files++;
      final lines = e.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('0x01000193') && !lines[i].contains('imul(')) {
          bad.add(
            '${e.path}:${i + 1}: a 32-bit multiply must use imul (page 12, section 6)',
          );
        }
      }
    }
    expect(files, greaterThan(100), reason: 'lib/ was scanned');
    expect(bad, isEmpty, reason: bad.join('\n'));
  }, skip: kIsWeb);
}
