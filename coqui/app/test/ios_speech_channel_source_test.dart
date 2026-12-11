import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iOS listen replies error_audio_error for no input, error_listen_failed otherwise', () {
    final source = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final start = source.indexOf('private func listen(');
    final end = source.indexOf('private func stopCurrent(');
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final listen = source.substring(start, end);

    const noInput = 'if case SpeechChannelError.noInput = error {';
    final noInputAt = listen.indexOf(noInput);
    expect(listen, contains(noInput));

    final audioAt = listen.indexOf('code = "error_audio_error"', noInputAt);
    final failedAt = listen.indexOf('code = "error_listen_failed"', noInputAt);
    expect(audioAt, greaterThan(noInputAt));
    expect(failedAt, greaterThan(audioAt));

    expect(listen, contains('result(FlutterError(code: code,'));
    expect(
      listen,
      isNot(contains('result(FlutterError(code: "error_listen_failed"')),
    );
  });
}
