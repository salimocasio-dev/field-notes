import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const files = [
    'lib/src/room/room_tap_router.dart',
    'lib/src/room/room_actors_controller.dart',
    'lib/src/room/room_npc_routine.dart',
  ];
  const banned = [
    'family_house_',
    'ta_fh_',
    'porch_',
    'TownPorchScript',
    'TownFront3dScene',
  ];

  test('the room controllers name no room, and stay small', () {
    for (final path in files) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path: run from the package');
      final text = file.readAsStringSync();
      for (final word in banned) {
        expect(text.contains(word), isFalse, reason: '$path names "$word"');
      }
      final lines = text.split('\n').length - 1;
      expect(lines, lessThanOrEqualTo(450), reason: '$path has $lines lines');
    }
  });
}
