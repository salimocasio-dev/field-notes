import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const caps = {
    'lib/src/room/room_speech_turn.dart': 350,
    'lib/src/room/room_stage_view.dart': 500,
    'lib/src/room/room_doorway_signs.dart': 250,
    'lib/src/room/room_sign_placements.dart': 500,
    'lib/src/room/room_stage_pan.dart': 500,
    'lib/src/room/room_hud_layer.dart': 500,
    'lib/src/room/room_controls_layer.dart': 500,
    'lib/src/room/room_session.dart': 500,
    'lib/src/room/room_screen_host.dart': 500,
  };
  const banned = [
    'family_house_',
    'ta_fh_',
    'porch_',
    'PorchRoomScript',
    'TownFront3dScene',
  ];

  test('the extracted room files name no room, and stay small', () {
    for (final entry in caps.entries) {
      final file = File(entry.key);
      expect(
        file.existsSync(),
        isTrue,
        reason: '${entry.key}: run from the package',
      );
      final text = file.readAsStringSync();
      for (final word in banned) {
        expect(
          text.contains(word),
          isFalse,
          reason: '${entry.key} names "$word"',
        );
      }
      final lines = text.split('\n').length - 1;
      expect(
        lines,
        lessThanOrEqualTo(entry.value),
        reason: '${entry.key} has $lines lines',
      );
    }
  });

  test('the room screen names no scripted room', () {
    final text = File('lib/src/town_room_screen.dart').readAsStringSync();
    expect(text.contains('porch_'), isFalse);
    expect(text.contains('PorchRoomScript'), isFalse);
  });
}
