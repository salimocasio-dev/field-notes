import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

PickedImportFile _file(String name) =>
    PickedImportFile(name: name, bytes: Uint8List.fromList([1, 2, 3]));

void main() {
  group('FakeImportFilePicker', () {
    test('answers come back in queue order', () async {
      final a = _file('a.txt');
      final b = _file('b.txt');
      final picker = FakeImportFilePicker([a, b]);
      expect(await picker.pick(allowedExtensions: ['txt']), same(a));
      expect(await picker.pick(allowedExtensions: ['txt']), same(b));
    });

    test('a null entry is a cancel', () async {
      final picker = FakeImportFilePicker([null]);
      expect(await picker.pick(allowedExtensions: ['txt']), isNull);
    });

    test('records each call in order', () async {
      final picker = FakeImportFilePicker([null, null]);
      await picker.pick(allowedExtensions: ['txt']);
      await picker.pick(allowedExtensions: ['epub', 'pdf']);
      expect(picker.asked, [
        ['txt'],
        ['epub', 'pdf'],
      ]);
    });

    test('the recorded list is a copy', () async {
      final picker = FakeImportFilePicker([null]);
      final extensions = ['txt'];
      await picker.pick(allowedExtensions: extensions);
      extensions.add('pdf');
      expect(picker.asked[0], ['txt']);
      expect(() => picker.asked[0].add('x'), throwsUnsupportedError);
    });

    test('an empty queue throws StateError and still records', () async {
      final picker = FakeImportFilePicker();
      await expectLater(
        picker.pick(allowedExtensions: ['txt']),
        throwsStateError,
      );
      expect(picker.asked, [
        ['txt'],
      ]);
    });

    test('answers added later are used', () async {
      final picker = FakeImportFilePicker();
      final file = _file('late.txt');
      picker.answers.add(file);
      expect(await picker.pick(allowedExtensions: ['txt']), same(file));
    });
  });

  group('FakeBookFileStore', () {
    test('reads back what was written', () async {
      final store = FakeBookFileStore();
      await store.writeBook('a', 'hola');
      expect(await store.readBook('a'), 'hola');
    });

    test('a second write replaces', () async {
      final store = FakeBookFileStore();
      await store.writeBook('a', 'uno');
      await store.writeBook('a', 'dos');
      expect(await store.readBook('a'), 'dos');
    });

    test('an unknown id reads null', () async {
      expect(await FakeBookFileStore().readBook('nope'), isNull);
    });

    test('delete removes', () async {
      final store = FakeBookFileStore();
      await store.writeBook('a', 'hola');
      await store.deleteBook('a');
      expect(await store.readBook('a'), isNull);
    });

    test('deleting a missing book completes, even with deleteError', () async {
      final store = FakeBookFileStore(deleteError: StateError('boom'));
      await store.deleteBook('nope');
    });

    test('no quota allows a large write', () async {
      final store = FakeBookFileStore();
      await store.writeBook('a', 'x' * 100000);
      expect(store.bytesUsed, 100000);
    });

    test('a write over quota throws and keeps the earlier body', () async {
      final store = FakeBookFileStore(quotaBytes: 5);
      await store.writeBook('a', 'abc');
      await expectLater(
        store.writeBook('a', 'abcdef'),
        throwsA(isA<BookStorageFullException>().having((e) => e.id, 'id', 'a')),
      );
      expect(await store.readBook('a'), 'abc');
    });

    test('quota counts other books', () async {
      final store = FakeBookFileStore(quotaBytes: 10);
      await store.writeBook('a', '123456');
      await expectLater(
        store.writeBook('b', '12345'),
        throwsA(isA<BookStorageFullException>().having((e) => e.id, 'id', 'b')),
      );
      expect(store.books.keys, ['a']);
    });

    test('replacing a body frees its old bytes', () async {
      final store = FakeBookFileStore(quotaBytes: 10);
      await store.writeBook('one', '12345678');
      await store.writeBook('one', '123456789');
      expect(await store.readBook('one'), '123456789');
    });

    test('quota counts UTF-8 bytes, not characters', () async {
      final store = FakeBookFileStore(quotaBytes: 3);
      await expectLater(
        store.writeBook('a', 'ñé'),
        throwsA(isA<BookStorageFullException>()),
      );
      expect(store.books, isEmpty);
    });

    test('bytesUsed and books reflect contents', () async {
      final store = FakeBookFileStore();
      await store.writeBook('a', 'ñ');
      await store.writeBook('b', 'xyz');
      expect(store.bytesUsed, 5);
      expect(store.books, {'a': 'ñ', 'b': 'xyz'});
      await store.deleteBook('a');
      expect(store.bytesUsed, 3);
      expect(store.books, {'b': 'xyz'});
    });

    test('seeded books are readable', () async {
      final store = FakeBookFileStore(books: {'a': 'hola'});
      expect(await store.readBook('a'), 'hola');
    });

    test('readError throws for a stored body, missing id still null', () async {
      final err = StateError('unreadable');
      final store = FakeBookFileStore(books: {'a': 'hola'}, readError: err);
      await expectLater(store.readBook('a'), throwsA(same(err)));
      expect(await store.readBook('nope'), isNull);
    });

    test('clearing readError reads normally again', () async {
      final store = FakeBookFileStore(
        books: {'a': 'hola'},
        readError: StateError('unreadable'),
      );
      store.readError = null;
      expect(await store.readBook('a'), 'hola');
    });

    test('deleteError throws and the body stays', () async {
      final err = StateError('stuck');
      final store = FakeBookFileStore(books: {'a': 'hola'}, deleteError: err);
      await expectLater(store.deleteBook('a'), throwsA(same(err)));
      expect(await store.readBook('a'), 'hola');
    });
  });
}
