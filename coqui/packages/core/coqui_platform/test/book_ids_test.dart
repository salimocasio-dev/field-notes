import 'package:coqui_platform/src/books/book_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final safe = RegExp(r'^[A-Za-z0-9_-]+\.book$');

  test('an empty id throws', () {
    expect(() => checkBookId(''), throwsArgumentError);
    expect(() => bookFileName(''), throwsArgumentError);
  });

  test('awkward ids make safe names', () {
    for (final id in [
      '/',
      '\\',
      '..',
      '.',
      '../../etc/passwd',
      'a/b\\c',
      'nul\u0000char',
      'with spaces',
      'canción-niño-año',
      '📚',
      'biblioteca-1733000000000-ab12',
    ]) {
      expect(bookFileName(id), matches(safe), reason: id);
    }
  });

  test('distinct ids make distinct names', () {
    final ids = [
      'a',
      'a=',
      'a==',
      'A',
      'a.',
      '.a',
      'a/',
      'biblioteca-1733000000000-ab12',
      'biblioteca-1733000000000-ab13',
      'ñ',
      'n',
    ];
    final names = ids.map(bookFileName).toSet();
    expect(names.length, ids.length);
  });

  test('a too long id throws', () {
    expect(() => bookFileName('x' * 1000), throwsArgumentError);
    expect(bookFileName('x' * 100), matches(safe));
  });
}
