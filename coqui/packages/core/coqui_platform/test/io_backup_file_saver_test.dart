@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_platform/src/backup/backup_file_saver.dart';
import 'package:coqui_platform/src/io/io_backup_file_saver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel(backupFileChannelName);

List<String> _names(Directory d) =>
    d.listSync().map((e) => e.path.split('/').last).toList()..sort();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const name = 'coqui-progress-2026-12-08.json';
  const text = '{"nombre":"Niño ñ á","emoji":"📚"}';

  final log = <MethodCall>[];

  void mock(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          log.add(call);
          return handler(call);
        });
  }

  setUp(log.clear);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('the channel name', () {
    expect(backupFileChannelName, 'coqui/backup_file');
  });

  group('Android', () {
    test('sends saveDocument with the name, type and exact bytes', () async {
      mock((_) async => true);
      await IoBackupFileSaver.android().save(name, text);
      expect(log, hasLength(1));
      expect(log.single.method, 'saveDocument');
      final args = log.single.arguments as Map;
      expect(args['fileName'], name);
      expect(args['mimeType'], 'application/json');
      expect(utf8.decode(args['bytes'] as List<int>), text);
    });

    test('true is saved, in the folder the learner picked', () async {
      mock((_) async => true);
      expect(
        await IoBackupFileSaver.android().save(name, text),
        'the folder you picked',
      );
      expect(androidBackupPlace, 'the folder you picked');
    });

    test('false is a cancel: null', () async {
      mock((_) async => false);
      expect(await IoBackupFileSaver.android().save(name, text), isNull);
    });

    test('a platform error throws', () async {
      mock((_) async => throw PlatformException(code: 'write', message: 'no'));
      await expectLater(
        IoBackupFileSaver.android().save(name, text),
        throwsA(isA<PlatformException>()),
      );
    });

    test('no native side throws, never null', () async {
      await expectLater(
        IoBackupFileSaver.android().save(name, text),
        throwsStateError,
      );
    });

    test('an answer that is not a bool throws', () async {
      for (final answer in <Object?>[
        null,
        'true',
        1,
        {'ok': true},
      ]) {
        mock((_) async => answer);
        await expectLater(
          IoBackupFileSaver.android().save(name, text),
          throwsStateError,
          reason: '$answer',
        );
      }
    });

    test('a bad file name is refused before any channel call', () async {
      mock((_) async => true);
      final saver = IoBackupFileSaver.android();
      for (final bad in ['', 'a/b', 'a\\b', '..', '.', '.x']) {
        await expectLater(saver.save(bad, text), throwsArgumentError);
      }
      expect(log, isEmpty);
    });
  });

  group('iOS', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('coqui_backup_test');
    });
    tearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('writes into the documents folder, creating it', () async {
      final docs = Directory('${dir.path}/Documents');
      final saver = IoBackupFileSaver.ios(documentsDirectory: () async => docs);
      expect(await saver.save(name, text), 'the Files app');
      expect(File('${docs.path}/$name').readAsBytesSync(), utf8.encode(text));
      expect(_names(docs), [name]);
    });

    test('saving twice with the same name replaces the content', () async {
      final saver = IoBackupFileSaver.ios(documentsDirectory: () async => dir);
      await saver.save(name, 'one');
      await saver.save(name, 'two');
      expect(File('${dir.path}/$name').readAsStringSync(), 'two');
      expect(_names(dir), [name]);
    });

    test('a failed write throws and leaves no file', () async {
      final file = File('${dir.path}/plain')..writeAsStringSync('x');
      final saver = IoBackupFileSaver.ios(
        documentsDirectory: () async => Directory(file.path),
      );
      await expectLater(
        saver.save(name, text),
        throwsA(isA<FileSystemException>()),
      );
      expect(_names(dir), ['plain']);
    });

    test('a bad file name throws before the folder is looked up', () async {
      var asked = 0;
      final saver = IoBackupFileSaver.ios(
        documentsDirectory: () async {
          asked++;
          return dir;
        },
      );
      await expectLater(saver.save('a/b', text), throwsArgumentError);
      expect(asked, 0);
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
}
