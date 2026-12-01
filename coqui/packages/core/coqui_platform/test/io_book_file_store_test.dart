@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/books/book_ids.dart';
import 'package:coqui_platform/src/io/io_book_file_store.dart';
import 'package:flutter_test/flutter_test.dart';

// IOOverrides with nothing overridden: how a fake reaches the real file.
base class _Plain extends IOOverrides {}

/// A file whose temp-file writes fail with [error]; everything else is real.
class _FailingFile implements File {
  _FailingFile(this._real, this.error);
  final File _real;
  final FileSystemException error;

  @override
  String get path => _real.path;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    if (path.endsWith('.tmp')) throw error;
    return _real.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  Future<File> rename(String newPath) => _real.rename(newPath);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _real.delete(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<T> _failingWrites<T>(OSError os, Future<T> Function() body) =>
    IOOverrides.runZoned(
      () => body(),
      createFile: (path) {
        final real = IOOverrides.runWithIOOverrides(() => File(path), _Plain());
        return _FailingFile(
          real,
          FileSystemException('write failed', path, os),
        );
      },
    );

List<String> _names(Directory d) =>
    d.listSync().map((e) => e.path.split('/').last).toList()..sort();

void main() {
  late Directory root;
  late IoBookFileStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('coqui_books_test');
    store = IoBookFileStore(root);
  });
  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  test('factories on the VM: no picker, an IoBookFileStore', () {
    expect(createImportFilePicker(), isNull);
    expect(createBookFileStore(), isA<IoBookFileStore>());
  });

  test('write then read round-trips', () async {
    for (final body in ['hola', 'Canción del niño: año 📚', '']) {
      await store.writeBook('a', body);
      expect(await store.readBook('a'), body);
    }
    final big = 'línea larga ñ\n' * 400000;
    await store.writeBook('big', big);
    expect(await store.readBook('big'), big);
  });

  test('overwrite replaces', () async {
    await store.writeBook('a', 'one');
    await store.writeBook('a', 'two');
    expect(await store.readBook('a'), 'two');
  });

  test('a missing book is null, also without the folder', () async {
    expect(await store.readBook('nope'), isNull);
    final gone = IoBookFileStore(Directory('${root.path}/not/there'));
    expect(await gone.readBook('x'), isNull);
  });

  test('an id with path parts stays inside the folder', () async {
    final before = _names(root);
    final sub = Directory('${root.path}/books');
    final s = IoBookFileStore(sub);
    await s.writeBook('../escape', 'x');
    expect(_names(sub), [bookFileName('../escape')]);
    expect(_names(root), ['books']);
    expect(before, isEmpty);
    expect(await s.readBook('../escape'), 'x');
  });

  test('no temp file is left after a write', () async {
    await store.writeBook('a', 'x');
    expect(_names(root), [bookFileName('a')]);
  });

  test(
    'a failed write keeps the earlier body and leaves no temp file',
    () async {
      await store.writeBook('a', 'old');
      await expectLater(
        _failingWrites(
          OSError('Input/output error', 5),
          () => store.writeBook('a', 'new'),
        ),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.osError?.errorCode,
            'errorCode',
            5,
          ),
        ),
      );
      expect(await store.readBook('a'), 'old');
      expect(_names(root), [bookFileName('a')]);
    },
  );

  test('a full disk is BookStorageFullException', () async {
    await store.writeBook('a', 'old');
    await expectLater(
      _failingWrites(
        OSError('No space left on device', 28),
        () => store.writeBook('a', 'new'),
      ),
      throwsA(
        isA<BookStorageFullException>()
            .having((e) => e.id, 'id', 'a')
            .having((e) => e.message, 'message', 'No space left on device'),
      ),
    );
    expect(await store.readBook('a'), 'old');
    expect(_names(root), [bookFileName('a')]);
  });

  test('a body that is not valid text throws', () async {
    File('${root.path}/${bookFileName('bad')}')
        .writeAsBytesSync(Uint8List.fromList([0xff, 0xfe, 0xfd]));
    await expectLater(store.readBook('bad'), throwsA(anything));
  });

  test('a body that is a folder throws, not null', () async {
    Directory('${root.path}/${bookFileName('dir')}').createSync();
    await expectLater(store.readBook('dir'), throwsA(anything));
  });

  test('delete removes; a missing book or folder completes', () async {
    await store.writeBook('a', 'x');
    await store.deleteBook('a');
    expect(await store.readBook('a'), isNull);
    await store.deleteBook('a');
    await IoBookFileStore(Directory('${root.path}/not/there')).deleteBook('a');
  });

  test('a failed delete throws', () async {
    final dir = Directory('${root.path}/${bookFileName('d')}')..createSync();
    File('${dir.path}/inner').writeAsStringSync('x');
    await expectLater(store.deleteBook('d'), throwsA(anything));
  });

  test('an empty id throws', () async {
    await expectLater(store.writeBook('', 'x'), throwsArgumentError);
    await expectLater(store.readBook(''), throwsArgumentError);
    await expectLater(store.deleteBook(''), throwsArgumentError);
  });
}
