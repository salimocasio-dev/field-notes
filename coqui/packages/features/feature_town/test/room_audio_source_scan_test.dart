import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the room audio channel plays or stops clips', () {
    final lib = Directory('lib/src');
    expect(lib.existsSync(), isTrue, reason: 'run from the package folder');
    final playOrStop = RegExp(r'clips\s*\.\s*(play|playAtRate|stop)\s*\(');
    final rate = RegExp(r'\.playAtRate\s*\(');
    final offenders = <String>[];
    var scanned = 0;
    for (final entity in lib.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      scanned++;
      final text = entity.readAsStringSync();
      if (playOrStop.hasMatch(text) || rate.hasMatch(text)) {
        offenders.add(entity.path);
      }
    }
    expect(scanned, greaterThan(20));
    expect(offenders, ['lib/src/room/room_audio_channel.dart']);
  });
}
