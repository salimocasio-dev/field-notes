import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  test('room/ names no room of the town pack', () {
    final ids = TownShotContent.load('es').pack.rooms.keys.toList();
    expect(ids, contains('family_house_front'));
    final files = [
      for (final entry in Directory('lib/src/room').listSync(recursive: true))
        if (entry is File && entry.path.endsWith('.dart')) entry,
    ];
    expect(files, isNotEmpty, reason: 'run from the package');
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final id in ids) {
        expect(
          text.contains("'$id'") || text.contains('"$id"'),
          isFalse,
          reason: '${file.path} names the room $id',
        );
      }
    }
  });
}
