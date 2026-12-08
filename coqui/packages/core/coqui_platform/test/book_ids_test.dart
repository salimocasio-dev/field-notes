import 'package:coqui_platform/src/books/book_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final safe = RegExp(r'^[0-9a-f]+\.book$');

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

  test('ids that differ only in case stay distinct, also lower-cased', () {
    final ids = ['Abc', 'abc', 'ABC', 'aBc'];
    expect(ids.map(bookFileName).toSet(), hasLength(4));
    expect(ids.map((i) => bookFileName(i).toLowerCase()).toSet(), hasLength(4));
  });

  test('100 bytes is the longest id', () {
    expect(bookFileName('x' * 100), matches(safe));
    expect(() => bookFileName('x' * 101), throwsArgumentError);
    expect(() => checkBookId('x' * 101), throwsArgumentError);
    expect(bookFileName('ñ' * 50), matches(safe));
    expect(() => bookFileName('ñ' * 51), throwsArgumentError);
  });

  group('bookIdFromFileName', () {
    test('is the inverse of bookFileName', () {
      for (final id in ['a', 'la-lluvia', 'canción-niño', '📚', 'x' * 100]) {
        expect(bookIdFromFileName(bookFileName(id)), id, reason: id);
      }
    });

    test('anything else is null', () {
      final a = bookFileName('a'); // 61.book
      for (final name in [
        '$a.1-2.tmp',
        '$a.123.tmp',
        '61.BOOK',
        'AB.book',
        '6C.book',
        '616.book',
        'zz.book',
        'ff.book',
        '.book',
        '61.txt',
        '61',
        '',
        'hello.book',
        '${'61' * 101}.book',
      ]) {
        expect(bookIdFromFileName(name), isNull, reason: name);
      }
    });
  });
}
