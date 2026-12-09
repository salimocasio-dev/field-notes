@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/web/web_backup_file_saver.dart';
import 'package:coqui_platform/src/web/web_book_file_store.dart';
import 'package:coqui_platform/src/web/web_import_file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

var _n = 0;
String _dbName() =>
    'coqui_books_test_${DateTime.now().microsecondsSinceEpoch}_${_n++}';

web.HTMLInputElement? _input() =>
    web.document.querySelector('input[type=file]') as web.HTMLInputElement?;

void _chooseFile(web.HTMLInputElement input, Uint8List bytes, String name) {
  final dt = web.DataTransfer();
  dt.items.add(web.File([bytes.toJS].toJS, name));
  input.files = dt.files;
  input.dispatchEvent(web.Event('change'));
}

void main() {
  group('WebBookFileStore', () {
    late String db;
    late WebBookFileStore store;
    setUp(() {
      db = _dbName();
      store = WebBookFileStore(databaseName: db);
    });

    test('round-trips, overwrites, missing is null', () async {
      expect(await store.readBook('a'), isNull);
      await store.writeBook('a', 'Canción 📚');
      expect(await store.readBook('a'), 'Canción 📚');
      await store.writeBook('a', 'two');
      expect(await store.readBook('a'), 'two');
      await store.writeBook('e', '');
      expect(await store.readBook('e'), '');
    });

    test('delete removes; deleting a missing book completes', () async {
      await store.writeBook('a', 'x');
      await store.deleteBook('a');
      expect(await store.readBook('a'), isNull);
      await store.deleteBook('a');
    });

    test('an empty id throws', () async {
      await expectLater(store.writeBook('', 'x'), throwsArgumentError);
      await expectLater(store.readBook(''), throwsArgumentError);
      await expectLater(store.deleteBook(''), throwsArgumentError);
    });

    test('an id over 100 bytes throws', () async {
      final long = 'x' * 101;
      await expectLater(store.writeBook(long, 'x'), throwsArgumentError);
      await expectLater(store.readBook(long), throwsArgumentError);
      await expectLater(store.deleteBook(long), throwsArgumentError);
    });

    test('a closed connection is reopened', () async {
      await store.writeBook('a', 'kept');
      store.debugCloseConnection();
      expect(await store.readBook('a'), 'kept');
    });

    test('a failed write keeps the earlier body', () async {
      await store.writeBook('a', 'old');
      final failing = WebBookFileStore(
        databaseName: db,
        debugOnWrite: (t) => t.abort(),
      );
      await expectLater(failing.writeBook('a', 'new'), throwsStateError);
      expect(await store.readBook('a'), 'old');
    });

    test('a body that is not text throws, not null', () async {
      await store.writeBook('seed', 'x'); // creates the database
      final open = Completer<web.IDBDatabase>();
      final req = web.window.indexedDB.open(db, 1);
      req.onsuccess = ((web.Event _) => open.complete(
        req.result as web.IDBDatabase,
      )).toJS;
      final raw = await open.future;
      final done = Completer<void>();
      final tx = raw.transaction('books'.toJS, 'readwrite');
      tx.oncomplete = ((web.Event _) => done.complete()).toJS;
      tx.objectStore('books').put(42.toJS, 'num'.toJS);
      await done.future;
      raw.close();
      await expectLater(store.readBook('num'), throwsStateError);
    });
  });

  group('bookWriteError', () {
    test('a quota error is BookStorageFullException', () {
      final e = bookWriteError('a', 'QuotaExceededError', 'full');
      expect(e, isA<BookStorageFullException>());
      e as BookStorageFullException;
      expect(e.id, 'a');
      expect(e.message, 'full');
    });
    test('anything else is a StateError', () {
      expect(bookWriteError('a', 'AbortError', 'x'), isA<StateError>());
    });
  });

  group('WebImportFilePicker', () {
    tearDown(() {
      while (_input() != null) {
        _input()!.remove();
      }
    });

    test('accept is built from the extensions', () async {
      final f = WebImportFilePicker().pick(
        allowedExtensions: ['epub', '.TXT', 'docx'],
      );
      expect(_input()!.accept, '.epub,.txt,.docx');
      _input()!.dispatchEvent(web.Event('cancel'));
      await f;
    });

    test('no extensions: no accept attribute', () async {
      final f = WebImportFilePicker().pick(allowedExtensions: []);
      expect(_input()!.hasAttribute('accept'), isFalse);
      _input()!.dispatchEvent(web.Event('cancel'));
      expect(await f, isNull);
    });

    test('cancel is null and removes the input', () async {
      final f = WebImportFilePicker().pick(allowedExtensions: ['txt']);
      _input()!.dispatchEvent(web.Event('cancel'));
      expect(await f, isNull);
      expect(_input(), isNull);
    });

    test('a chosen file comes back whole', () async {
      final bytes = Uint8List.fromList([1, 2, 3, 200, 255]);
      final f = WebImportFilePicker().pick(allowedExtensions: ['txt']);
      _chooseFile(_input()!, bytes, 'El faro.txt');
      final file = (await f)!;
      expect(file.name, 'El faro.txt');
      expect(file.bytes, bytes);
      expect(_input(), isNull);
    });

    test('change with no file is null', () async {
      final f = WebImportFilePicker().pick(allowedExtensions: ['txt']);
      _input()!.dispatchEvent(web.Event('change'));
      expect(await f, isNull);
      expect(_input(), isNull);
    });

    test('a read that fails throws, never null', () async {
      final picker = WebImportFilePicker(
        readFile: (_) async => throw Exception('disk'),
      );
      final f = picker.pick(allowedExtensions: ['txt']);
      _chooseFile(_input()!, Uint8List(1), 'a.txt');
      await expectLater(f, throwsStateError);
      expect(_input(), isNull);
    });
  });

  group('listing and backup (browser)', () {
    test('localStorage progress keys list coqui. keys only', () async {
      final storage = await openStorage();
      const mine = 'coqui.listtest.key';
      const foreign = 'other.listtest';
      web.window.localStorage.setItem(foreign, '1');
      try {
        await storage.space('listtest').write('key', '1');
        final keys = storage.progress.keys();
        expect(keys, contains(mine));
        expect(keys, isNot(contains(foreign)));
        expect(storage.space('listtest').keys(), ['key']);
        await storage.space('listtest').delete('key');
        expect(storage.progress.keys(), isNot(contains(mine)));
      } finally {
        web.window.localStorage.removeItem(mine);
        web.window.localStorage.removeItem(foreign);
      }
    });

    test('WebBookFileStore lists ids after write and delete', () async {
      final store = WebBookFileStore(databaseName: _dbName());
      expect(await store.bookIds(), isEmpty);
      await store.writeBook('a', 'x');
      await store.writeBook('canción 📚', 'y');
      expect(await store.bookIds(), unorderedEquals(['a', 'canción 📚']));
      await store.deleteBook('a');
      expect(await store.bookIds(), ['canción 📚']);
    });

    test('WebBackupFileSaver offers a download of the exact text', () async {
      const text = '{"n":"Niño ñ á 📚"}';
      String? name;
      String? href;
      final saver = WebBackupFileSaver(
        debugOnDownload: (a) {
          name = a.download;
          href = a.href;
        },
      );
      expect(await saver.save('coqui.json', text), 'your downloads');
      expect(name, 'coqui.json');
      final response = await web.window.fetch(href!.toJS).toDart;
      expect((await response.text().toDart).toDart, text);
      await expectLater(saver.save('a/b', text), throwsArgumentError);
    });
  });
}
