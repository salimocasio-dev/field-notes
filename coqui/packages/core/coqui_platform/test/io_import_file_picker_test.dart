@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/io/io_import_file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';

const _docxMime =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

class _Calls {
  final groups = <List<XTypeGroup>>[];
}

IoImportFilePicker _picker(_Calls calls, Future<XFile?> Function() result) =>
    IoImportFilePicker(
      openFile: (groups) {
        calls.groups.add(groups);
        return result();
      },
    );

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('coqui_picker_test');
  });
  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('a chosen file gives its name and bytes, and stays on disk', () async {
    final file = File('${dir.path}/El faro.txt')
      ..writeAsBytesSync([104, 111, 108, 97]);
    final picked = await _picker(
      _Calls(),
      () async => XFile(file.path),
    ).pick(allowedExtensions: ['txt']);
    expect(picked, isNotNull);
    expect(picked!.name, 'El faro.txt');
    expect(picked.bytes, Uint8List.fromList([104, 111, 108, 97]));
    expect(picked.byteSize, 4);
    expect(file.existsSync(), isTrue);
  });

  test('a file with a path and in-memory bytes is read', () async {
    final picked = await _picker(
      _Calls(),
      () async => XFile.fromData(
        Uint8List.fromList([1, 2, 3]),
        name: 'libro.epub',
        path: '/somewhere/libro.epub',
      ),
    ).pick(allowedExtensions: ['epub']);
    expect(picked!.name, 'libro.epub');
    expect(picked.bytes, [1, 2, 3]);
  });

  test('a cancel is null', () async {
    final picked = await _picker(
      _Calls(),
      () async => null,
    ).pick(allowedExtensions: ['txt']);
    expect(picked, isNull);
  });

  test('an error from the picker goes to the caller as it is', () async {
    final boom = StateError('picker failed');
    await expectLater(
      _picker(
        _Calls(),
        () async => throw boom,
      ).pick(allowedExtensions: ['txt']),
      throwsA(same(boom)),
    );
  });

  test('a chosen file that is missing throws, it is not a cancel', () async {
    await expectLater(
      _picker(
        _Calls(),
        () async => XFile('${dir.path}/gone.txt'),
      ).pick(allowedExtensions: ['txt']),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          startsWith('Could not read "gone.txt": '),
        ),
      ),
    );
  });

  test('the four known types make one group with all three lists', () async {
    final calls = _Calls();
    await _picker(
      calls,
      () async => null,
    ).pick(allowedExtensions: ['epub', 'pdf', 'txt', 'docx']);
    expect(calls.groups, hasLength(1));
    expect(calls.groups.single, hasLength(1));
    final g = calls.groups.single.single;
    expect(g.extensions, ['epub', 'pdf', 'txt', 'docx']);
    expect(g.mimeTypes, [
      'application/epub+zip',
      'application/pdf',
      'text/plain',
      _docxMime,
    ]);
    expect(g.uniformTypeIdentifiers, [
      'org.idpf.epub-container',
      'com.adobe.pdf',
      'public.plain-text',
      'org.openxmlformats.wordprocessingml.document',
    ]);
  });

  test(
    'extensions are trimmed, lower-cased and lose one leading dot',
    () async {
      final calls = _Calls();
      await _picker(
        calls,
        () async => null,
      ).pick(allowedExtensions: ['.TXT', ' Pdf ', '', '  ']);
      final g = calls.groups.single.single;
      expect(g.extensions, ['txt', 'pdf']);
      expect(g.mimeTypes, ['text/plain', 'application/pdf']);
      expect(g.uniformTypeIdentifiers, ['public.plain-text', 'com.adobe.pdf']);
    },
  );

  test('an unknown or empty extension list means no filter', () async {
    final calls = _Calls();
    final p = _picker(calls, () async => null);
    await p.pick(allowedExtensions: ['txt', 'mobi']);
    await p.pick(allowedExtensions: []);
    await p.pick(allowedExtensions: ['', ' ']);
    expect(calls.groups, [isEmpty, isEmpty, isEmpty]);
  });

  test('importFilePickerFor: a picker on Android and iOS, else null', () {
    expect(
      importFilePickerFor(isAndroid: true, isIos: false),
      isA<IoImportFilePicker>(),
    );
    expect(
      importFilePickerFor(isAndroid: false, isIos: true),
      isA<ImportFilePicker>(),
    );
    expect(importFilePickerFor(isAndroid: false, isIos: false), isNull);
  });
}
