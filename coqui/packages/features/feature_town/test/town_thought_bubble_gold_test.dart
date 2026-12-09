import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:flutter_test/flutter_test.dart';

int _count(Sprite s, int colour) {
  var n = 0;
  for (final px in s.px) {
    if (px == colour) n++;
  }
  return n;
}

void main() {
  final icon = Sprite(4, 4, Uint32List(16)..fillRange(0, 16, 0xFF3366CC));

  test('a satisfied bubble is gold, an open one is cream, both cached', () {
    final cream = Town3dBubbles.buildThoughtBubbleSprite(itemIcon: icon);
    final gold = Town3dBubbles.buildThoughtBubbleSprite(
      itemIcon: icon,
      gold: true,
    );
    expect(cream, isNot(same(gold)));
    expect(gold.w, cream.w);
    expect(gold.h, cream.h);

    expect(_count(cream, TownRoomArt.cream), greaterThan(0));
    expect(_count(cream, TownRoomArt.amberSoft), 0);
    expect(_count(cream, TownRoomArt.amber), 0);
    expect(_count(gold, TownRoomArt.amberSoft), greaterThan(0));
    expect(_count(gold, TownRoomArt.amber), greaterThan(0));
    expect(_count(gold, TownRoomArt.cream), 0);

    // The gold flag is part of the cache key.
    expect(
      Town3dBubbles.buildThoughtBubbleSprite(itemIcon: icon, gold: true),
      same(gold),
    );
    expect(Town3dBubbles.buildThoughtBubbleSprite(itemIcon: icon), same(cream));
  });
}
