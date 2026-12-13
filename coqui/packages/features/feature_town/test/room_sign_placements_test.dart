import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_room_runtime.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:flutter_test/flutter_test.dart';

const _signs = {'title': 'Title', 'one': 'One', 'two': 'Two', 'quest_x': 'Q'};

TownSignAnchor _anchor(String id, String textKey) =>
    TownSignAnchor(id: id, textKey: textKey, x: 0, y: 0, w: 1, h: 1);

TownDisplayRect _rect(String id, String textKey, double y) => TownDisplayRect(
  id: id,
  textKey: textKey,
  x: 4,
  y: y,
  w: 40,
  h: 24,
  visible: true,
);

final _anchors = [
  _anchor('q', 'quest_x'),
  _anchor('t', 'title'),
  _anchor('a', 'one'),
  _anchor('b', 'two'),
  _anchor('n', 'none'),
];

final _visible = [
  _rect('q', 'quest_x', 0),
  _rect('t', 'title', 0),
  _rect('b', 'two', 20),
  _rect('a', 'one', 10),
  _rect('n', 'none', 0),
];

void main() {
  test('skips quest, title and unworded signs', () {
    final placed = placeRoomSigns(
      visibleSigns: _visible,
      anchors: _anchors,
      signs: _signs,
      topHudClearPicY: 0,
      frameH: 200,
    );
    expect([for (final p in placed) p.id], ['b', 'a']);
    expect([for (final p in placed) p.y], [20, 10]);
    expect(placed.first.h, 24);
  });

  test('signs under the HUD are pushed down and stacked', () {
    final placed = placeRoomSigns(
      visibleSigns: _visible,
      anchors: _anchors,
      signs: _signs,
      topHudClearPicY: 30,
      frameH: 200,
    );
    expect([for (final p in placed) p.id], ['a', 'b']);
    expect([for (final p in placed) p.y], [30, 48]);
    expect([for (final p in placed) p.h], [16, 16]);
  });

  test('stacking stops at 0.42 of the frame', () {
    final placed = placeRoomSigns(
      visibleSigns: _visible,
      anchors: _anchors,
      signs: _signs,
      topHudClearPicY: 30,
      frameH: 100,
    );
    // 0.42 of 100 is 42, less the sign's 16 is 26: never above the HUD edge.
    expect([for (final p in placed) p.y], [30, 30]);
  });
}
