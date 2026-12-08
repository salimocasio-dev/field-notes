import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const caps = {
    'lib/src/room/room_idle_nudge.dart': 500,
    'lib/src/room/room_teacher_flow.dart': 500,
    'lib/src/room/room_teacher_guidance.dart': 500,
    'lib/src/room/room_post_teacher_beat.dart': 500,
    'lib/src/room/room_mama_beats.dart': 500,
    'lib/src/room/room_teacher_answers.dart': 500,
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
  ];

  test('the teacher controllers name no room, draw nothing, stay small', () {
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

  test('the host no longer grades a spoken reply', () {
    final text = File('lib/src/room/room_screen_host.dart').readAsStringSync();
    expect(text.contains('applyLocalA1SpeechOutcome'), isFalse);
  });
}
