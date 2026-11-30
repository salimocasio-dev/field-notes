import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// A picker that answers from a queue; a null entry is the learner cancelling.
class _FakePicker implements ImportFilePicker {
  _FakePicker(this.answers);

  final List<PickedImportFile?> answers;
  final List<List<String>> asked = [];

  @override
  Future<PickedImportFile?> pick({
    required List<String> allowedExtensions,
  }) async {
    asked.add(List.of(allowedExtensions));
    return answers.removeAt(0);
  }
}

/// An in-memory store with room for [quota] bytes of UTF-8.
class _FakeBookStore implements BookFileStore {
  _FakeBookStore({required this.quota});

  final int quota;
  final Map<String, String> _books = {};

  @override
  Future<void> writeBook(String id, String content) async {
    var used = utf8.encode(content).length;
    for (final entry in _books.entries) {
      if (entry.key != id) used += utf8.encode(entry.value).length;
    }
    if (used > quota) throw BookStorageFullException(id, 'quota');
    _books[id] = content;
  }

  @override
  Future<String?> readBook(String id) async => _books[id];

  @override
  Future<void> deleteBook(String id) async {
    _books.remove(id);
  }
}

void main() {
  group('PickedImportFile', () {
    test('keeps the name and the bytes as given', () {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final file = PickedImportFile(name: 'El faro.txt', bytes: bytes);

      expect(file.name, 'El faro.txt');
      expect(file.bytes, same(bytes));
      expect(file.byteSize, 4);
      expect(file.byteSize, file.bytes.length);
    });

    test('does not copy the bytes', () {
      final bytes = Uint8List.fromList([1, 2]);
      final file = PickedImportFile(name: 'a.txt', bytes: bytes);
      bytes[0] = 9;

      expect(file.bytes[0], 9);
    });

    test('an empty file has byte size zero', () {
      final bytes = Uint8List(0);
      final file = PickedImportFile(name: 'empty.txt', bytes: bytes);

      expect(file.bytes, same(bytes));
      expect(file.byteSize, 0);
      expect(file.byteSize, file.bytes.length);
    });
  });

  group('ImportFilePicker', () {
    const extensions = ['epub', 'txt', 'docx'];

    test('completes with the chosen file', () async {
      final file = PickedImportFile(
        name: 'faro.epub',
        bytes: Uint8List.fromList([80, 75]),
      );
      final ImportFilePicker picker = _FakePicker([file]);

      expect(await picker.pick(allowedExtensions: extensions), same(file));
    });

    test('completes with null on cancel', () async {
      final ImportFilePicker picker = _FakePicker([null]);

      expect(await picker.pick(allowedExtensions: extensions), isNull);
    });

    test('receives the allowed extensions', () async {
      final picker = _FakePicker([null]);

      await picker.pick(allowedExtensions: extensions);

      expect(picker.asked, [
        ['epub', 'txt', 'docx'],
      ]);
    });
  });

  group('BookFileStore', () {
    test('reads back what was written', () async {
      final BookFileStore store = _FakeBookStore(quota: 100);

      await store.writeBook('one', 'The lighthouse.');

      expect(await store.readBook('one'), 'The lighthouse.');
    });

    test('a second write replaces the body', () async {
      final BookFileStore store = _FakeBookStore(quota: 100);

      await store.writeBook('one', 'first');
      await store.writeBook('one', 'second');

      expect(await store.readBook('one'), 'second');
    });

    test('an unknown id reads as null', () async {
      final BookFileStore store = _FakeBookStore(quota: 100);

      expect(await store.readBook('nothing'), isNull);
    });

    test('delete removes the body', () async {
      final BookFileStore store = _FakeBookStore(quota: 100);
      await store.writeBook('one', 'body');

      await store.deleteBook('one');

      expect(await store.readBook('one'), isNull);
    });

    test('deleting an unknown id completes normally', () async {
      final BookFileStore store = _FakeBookStore(quota: 100);

      await expectLater(store.deleteBook('nothing'), completes);
    });

    test('a write over quota throws and keeps the earlier body', () async {
      final BookFileStore store = _FakeBookStore(quota: 10);
      await store.writeBook('one', 'short');

      await expectLater(
        store.writeBook('one', 'a body that is far too long'),
        throwsA(
          isA<BookStorageFullException>().having((e) => e.id, 'id', 'one'),
        ),
      );

      expect(await store.readBook('one'), 'short');
    });

    test('non-ASCII content round-trips', () async {
      const content = 'Él llegó al faro.';
      final BookFileStore store = _FakeBookStore(quota: 100);

      await store.writeBook('faro', content);

      expect(await store.readBook('faro'), content);
    });
  });

  group('BookStorageFullException', () {
    test('is an Exception', () {
      expect(const BookStorageFullException('one'), isA<Exception>());
    });

    test('carries the id and no message by default', () {
      const error = BookStorageFullException('one');

      expect(error.id, 'one');
      expect(error.message, isNull);
      expect(
        error.toString(),
        'BookStorageFullException: no room for book "one"',
      );
    });

    test('carries the platform message', () {
      const error = BookStorageFullException('one', 'QuotaExceededError');

      expect(error.id, 'one');
      expect(error.message, 'QuotaExceededError');
      expect(
        error.toString(),
        'BookStorageFullException: no room for book "one" '
        '(QuotaExceededError)',
      );
    });
  });
}
