import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const screen = 'lib/src/town_room_screen.dart';
  const caps = {
    'lib/src/room/room_visit_sync.dart': 500,
    'lib/src/room/room_bundle_loader.dart': 400,
    'lib/src/room/room_frame_renderer.dart': 450,
    'lib/src/room/room_companion_sync.dart': 250,
    'lib/src/room/room_corner_switch.dart': 200,
    'lib/src/room/room_title_caption.dart': 220,
    'lib/src/room/room_home_actions.dart': 350,
    'lib/src/room/room_screen_parts.dart': 500,
    'lib/src/room/room_screen_host_adapter.dart': 500,
    'lib/src/room/room_screen_view.dart': 500,
    'lib/src/room/room_bottom_overlay.dart': 500,
    'lib/src/room/room_screen_probe.dart': 500,
    'lib/src/room/room_screen_host.dart': 200,
  };
  const roomNames = [
    'family_house_',
    'ta_fh_',
    'porch_',
    'PorchRoomScript',
    'TownFront3dScene',
  ];
  const banned = [
    ...roomNames,
    'package:flutter/material.dart',
    "part '",
    'part of',
    'Color(0x',
    'fontFamily:',
    'fontSize:',
  ];

  int linesOf(String text) => text.split('\n').length - 1;

  test('the room screen is thin and names no room', () {
    final file = File(screen);
    expect(file.existsSync(), isTrue, reason: 'run from the package');
    final text = file.readAsStringSync();
    expect(linesOf(text), lessThanOrEqualTo(600));
    for (final word in roomNames) {
      expect(text.contains(word), isFalse, reason: '$screen names "$word"');
    }
  });

  test('what the screen was split into stays small and names no room', () {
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
      final lines = linesOf(text);
      expect(
        lines,
        lessThanOrEqualTo(entry.value),
        reason: '${entry.key} has $lines lines',
      );
    }
  });
}
