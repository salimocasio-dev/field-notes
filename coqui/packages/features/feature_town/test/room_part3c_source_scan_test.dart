import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const caps = {
    'lib/src/room/room_voice_lines.dart': 350,
    'lib/src/room/room_script_bridge.dart': 400,
    'lib/src/room/room_stage_taps.dart': 400,
    'lib/src/room/room_prop_taps.dart': 560,
    'lib/src/room/room_home_actions.dart': 350,
    'lib/src/room/room_word_meaning.dart': 250,
    'lib/src/room/room_screen_host.dart': 200,
  };
  const banned = [
    'family_house_',
    'ta_fh_',
    'porch_',
    'PorchRoomScript',
    'TownFront3dScene',
    'package:flutter/material.dart',
    'BuildContext',
    'setState',
    "part '",
    'part of',
    'Color(0x',
    'fontFamily:',
    'fontSize:',
  ];

  test(
    'the room action controllers name no room, draw nothing, stay small',
    () {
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
    },
  );
}
