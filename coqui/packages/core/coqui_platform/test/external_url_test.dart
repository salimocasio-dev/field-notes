import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/external_url/external_url.dart';
import 'package:coqui_platform/src/io/channel_external_url_opener.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel(externalUrlChannelName);
const _good = 'https://www.youtube.com/watch?v=x';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    expect(externalUrlChannelName, 'coqui/external_url');
  });

  group('isOpenableExternalUrl', () {
    for (final s in [
      'https://www.youtube.com/watch?v=x',
      'http://youtu.be/x',
      'HTTPS://Example.com/',
    ]) {
      test('true: $s', () => expect(isOpenableExternalUrl(Uri.parse(s)), true));
    }
    for (final s in [
      'javascript:alert(1)',
      'mailto:a@b.c',
      'ftp://x.com/f',
      'file:///etc/passwd',
      'intent://x#Intent;end',
      'data:text/plain,hi',
      'vnd.youtube:abc',
      'http:///nohost',
      'https://',
      '/relative/path',
      'www.youtube.com/watch',
    ]) {
      test(
        'false: $s',
        () => expect(isOpenableExternalUrl(Uri.parse(s)), false),
      );
    }
  });

  group('channel opener', () {
    test('native true gives true and sends openUrl with the url', () async {
      mock((_) async => true);
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), true);
      expect(log, hasLength(1));
      expect(log.single.method, 'openUrl');
      expect(log.single.arguments, {'url': _good});
    });

    test('native false gives false', () async {
      mock((_) async => false);
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test('native null gives false', () async {
      mock((_) async => null);
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test('native string "true" gives false', () async {
      mock((_) async => 'true');
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test('native number 1 gives false', () async {
      mock((_) async => 1);
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test('a platform error gives false', () async {
      mock((_) async => throw PlatformException(code: 'x'));
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test('no handler (missing plugin) gives false', () async {
      expect(await channelExternalUrlOpener()(Uri.parse(_good)), false);
    });

    test(
      'a rejected scheme gives false and the channel is not called',
      () async {
        mock((_) async => true);
        expect(
          await channelExternalUrlOpener()(Uri.parse('javascript:alert(1)')),
          false,
        );
        expect(log, isEmpty);
      },
    );

    test('never throws synchronously, and the future completes', () async {
      final open = channelExternalUrlOpener();
      late Future<bool> a;
      late Future<bool> b;
      expect(() => a = open(Uri.parse('javascript:x')), returnsNormally);
      expect(() => b = open(Uri.parse(_good)), returnsNormally);
      expect(await a, false);
      expect(await b, false);
    });
  });

  test('the public factory talks to the channel', () async {
    mock((_) async => true);
    expect(await createExternalUrlOpener()(Uri.parse(_good)), true);
    expect(log.single.method, 'openUrl');
  });
}
