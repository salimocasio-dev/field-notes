@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_platform/src/backup/backup_file_saver.dart';
import 'package:coqui_platform/src/io/io_backup_file_saver.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _names(Directory d) =>
    d.listSync().map((e) => e.path.split('/').last).toList()..sort();

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('coqui_backup_test');
  });
  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  const name = 'coqui-progress-2026-12-08.json';
  const text = '{"nombre":"Niño ñ á","emoji":"📚"}';

  group('Android', () {
    test('a cancel gives null and writes nothing', () async {
      final saver = IoBackupFileSaver.android(pickDirectory: () async => null);
      expect(await saver.save(name, text), isNull);
      expect(_names(dir), isEmpty);
    });

    test('writes the exact UTF-8 text and names the folder', () async {
      final folder = Directory('${dir.path}/Download')..createSync();
      final saver = IoBackupFileSaver.android(
        pickDirectory: () async => folder.path,
      );
      expect(await saver.save(name, text), 'the Download folder');
      expect(File('${folder.path}/$name').readAsBytesSync(), utf8.encode(text));
      expect(_names(folder), [name]);
    });

    test('saving twice with the same name replaces the content', () async {
      final saver = IoBackupFileSaver.android(
        pickDirectory: () async => dir.path,
      );
      await saver.save(name, 'one');
      await saver.save(name, 'two');
      expect(File('${dir.path}/$name').readAsStringSync(), 'two');
      expect(_names(dir), [name]);
    });

    test('a folder that does not exist throws, never a place', () async {
      final saver = IoBackupFileSaver.android(
        pickDirectory: () async => '${dir.path}/missing',
      );
      await expectLater(
        saver.save(name, text),
        throwsA(isA<FileSystemException>()),
      );
      expect(_names(dir), isEmpty);
    });

    test('a picked path that is a file throws and leaves nothing', () async {
      final file = File('${dir.path}/plain')..writeAsStringSync('x');
      final saver = IoBackupFileSaver.android(
        pickDirectory: () async => file.path,
      );
      await expectLater(
        saver.save(name, text),
        throwsA(isA<FileSystemException>()),
      );
      expect(_names(dir), ['plain']);
      expect(file.readAsStringSync(), 'x');
    });

    test('a picker that throws makes save throw', () async {
      final saver = IoBackupFileSaver.android(
        pickDirectory: () async => throw StateError('picker broke'),
      );
      await expectLater(saver.save(name, text), throwsStateError);
      expect(_names(dir), isEmpty);
    });
  });

  group('iOS', () {
    test('writes into the documents folder, creating it', () async {
      final docs = Directory('${dir.path}/Documents');
      final saver = IoBackupFileSaver.ios(documentsDirectory: () async => docs);
      expect(await saver.save(name, text), 'the Files app');
      expect(File('${docs.path}/$name').readAsBytesSync(), utf8.encode(text));
      expect(_names(docs), [name]);
    });
  });

  test('backupFileSaverFor picks by host', () {
    expect(backupFileSaverFor(isAndroid: false, isIos: false), isNull);
    expect(
      backupFileSaverFor(isAndroid: true, isIos: false),
      isA<IoBackupFileSaver>(),
    );
    expect(
      backupFileSaverFor(isAndroid: false, isIos: true),
      isA<IoBackupFileSaver>(),
    );
  });

  test('a bad file name throws before the picker is asked', () async {
    var asked = 0;
    final saver = IoBackupFileSaver.android(
      pickDirectory: () async {
        asked++;
        return dir.path;
      },
    );
    for (final bad in ['', 'a/b', 'a\\b', '..', '.', '.x']) {
      await expectLater(saver.save(bad, text), throwsArgumentError);
    }
    expect(asked, 0);
    expect(_names(dir), isEmpty);
  });

  test('androidBackupPlace names the last folder', () {
    expect(
      androidBackupPlace('/storage/emulated/0/Download'),
      'the Download folder',
    );
    expect(
      androidBackupPlace('/storage/emulated/0/Download/'),
      'the Download folder',
    );
    expect(androidBackupPlace('/'), 'the folder you picked');
    expect(androidBackupPlace(''), 'the folder you picked');
  });
}
