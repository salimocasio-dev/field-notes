import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show Sprite, StoryFrame;
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

int _opaque(Sprite s) => s.px.where((c) => (c >> 24) >= 250).length;

/// How many of [sprite]'s opaque pixels show at ([left], [top]) in a [w]x[h] frame.
int _shown(Uint32List pix, Sprite sprite, int left, int top, int w, int h) {
  var n = 0;
  for (var y = 0; y < sprite.h; y++) {
    for (var x = 0; x < sprite.w; x++) {
      final c = sprite.px[y * sprite.w + x];
      if ((c >> 24) < 250) continue;
      final ix = left + x;
      final iy = top + y;
      if (ix < 0 || iy < 0 || ix >= w || iy >= h) continue;
      if ((pix[iy * w + ix] & 0xFFFFFF) == (c & 0xFFFFFF)) n++;
    }
  }
  return n;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  RenderedRoom render(
    String id,
    TownTimeBlock block, {
    String? counter,
    String? held,
    ({double x, double y})? at,
    Map<NeedArea, NeedSeverity> needs = const {},
    bool pack = true,
    List<String>? cast,
    StoryFrame? frame,
  }) => renderRoom(
    content: content,
    room: content.rooms[id]!,
    world: world,
    creators: creators,
    block: block,
    cast: cast,
    counterPlacedItemId: counter,
    heldCorrectionItemId: held,
    playerAt: at,
    needs: needs,
    withCreators: pack,
    frame: frame ?? const StoryFrame(1260, 1080, 1),
  );

  test('feedback is never behind a cut-out: the counter badge is whole', () {
    final plain = render('colmado_interior', TownTimeBlock.midday);
    final placed = render(
      'colmado_interior',
      TownTimeBlock.midday,
      counter: 'item_apple',
    );
    final badge = TownRoomFx.scaleNearest(
      TownRoomArt.buildHeldItemBadgeSprite(
        placed.bundle.itemSprites['item_apple']!,
      ),
      3,
    );
    final spot = placed.bundle.layout.spots['counter']!;
    final p = placed.bundle.projectFloorPoint(
      spot.x,
      spot.y,
      block: TownTimeBlock.midday,
    );
    final left =
        ((p.x - badge.w / 2).clamp(12.0, 1260.0 - badge.w - 12.0) + 0.5)
            .floor();
    final top =
        ((p.y - badge.h - 48.0).clamp(12.0, 1080.0 - badge.h - 12.0) + 0.5)
            .floor();
    expect(
      _shown(placed.pix, badge, left, top, 1260, 1080),
      greaterThanOrEqualTo((_opaque(badge) * .97).floor()),
      reason: 'the counter must not cover the 3x counter badge',
    );
    var changedNearSpot = 0;
    for (var y = top; y < top + badge.h; y++) {
      for (var x = left; x < left + badge.w; x++) {
        if (plain.pix[y * 1260 + x] != placed.pix[y * 1260 + x]) {
          changedNearSpot++;
        }
      }
    }
    expect(
      changedNearSpot,
      greaterThanOrEqualTo((_opaque(badge) * .90).floor()),
      reason: 'counterPlacedItemId must visibly paint around the counter spot',
    );
  });

  test(
    'feedback is never behind a cut-out: the held badge in colmado is whole',
    () {
      final plain = render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const ['colmado_clerk'],
      );
      final held = render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const ['colmado_clerk'],
        held: 'item_apple',
      );
      final badge = TownRoomArt.buildHeldItemBadgeSprite(
        held.bundle.itemSprites['item_apple']!,
      );
      var changed = 0;
      for (var i = 0; i < plain.pix.length; i++) {
        if (plain.pix[i] != held.pix[i]) changed++;
      }
      expect(
        changed,
        greaterThanOrEqualTo((_opaque(badge) * 9 * .9).floor()),
        reason: 'the counter and shelving must not cover the 3x held badge',
      );
    },
  );

  test(
    'feedback is never behind a cut-out: held badge and need icon are whole',
    () {
      for (final id in const ['home_living', 'colmado_interior']) {
        final block = id == 'colmado_interior'
            ? TownTimeBlock.midday
            : TownTimeBlock.evening;
        final plain = render(id, block);
        final held = render(id, block, held: 'item_apple');
        final badge = TownRoomArt.buildHeldItemBadgeSprite(
          held.bundle.itemSprites['item_apple']!,
        );
        var changed = 0;
        for (var i = 0; i < plain.pix.length; i++) {
          if (plain.pix[i] != held.pix[i]) changed++;
        }
        expect(
          changed,
          greaterThanOrEqualTo((_opaque(badge) * 9 * .9).floor()),
          reason: '$id: the 3x held badge is whole',
        );
      }
      // the player stands behind the sofa and the counter: the top-need icon must still be drawn over everything
      for (final e in {
        'home_living': (x: 68.0, y: 238.0),
        'colmado_interior': (x: 108.0, y: 256.0),
      }.entries) {
        final block = e.key == 'colmado_interior'
            ? TownTimeBlock.midday
            : TownTimeBlock.evening;
        final none = render(e.key, block, at: e.value);
        final hungry = render(
          e.key,
          block,
          at: e.value,
          needs: const {NeedArea.hungry: NeedSeverity.high},
        );
        final icon = hungry.bundle.needSprites[NeedArea.hungry]!;
        var changed = 0;
        for (var i = 0; i < none.pix.length; i++) {
          if (none.pix[i] != hungry.pix[i]) changed++;
        }
        expect(
          changed,
          greaterThanOrEqualTo((_opaque(icon) * 9 * .9).floor()),
          reason: '${e.key}: the 3x need icon is whole',
        );
      }
    },
  );

  test('the need icon of a child sits just above the head', () {
    final plain = render(
      'home_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
    );
    final hungry = render(
      'home_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
      needs: const {NeedArea.hungry: NeedSeverity.high},
    );
    final feet = plain.bundle.projectFloorPoint(
      108.0,
      300.0,
      block: TownTimeBlock.evening,
    );
    var lowest = -1;
    var highest = 9999;
    for (var i = 0; i < plain.pix.length; i++) {
      if (plain.pix[i] == hungry.pix[i]) continue;
      final y = i ~/ 1260;
      if (y > lowest) lowest = y;
      if (y < highest) highest = y;
    }
    // 3x need icon sits 9 px above the ~48 px child sprite head
    expect(
      feet.y.round() - lowest,
      inInclusiveRange(44, 68),
      reason: 'icon bottom $lowest vs feet ${feet.y}',
    );
    expect(highest, lessThan(lowest));
  });

  test('kidSprite keys on the figure', () {
    Sprite cell(int c) =>
        Sprite(6, 8, Uint32List.fromList(List.filled(48, 0xFF000000 | c)));
    final a = TownRoomFx.kidSprite(cell(0x112233), 'n|x|f|i|0|0');
    final b = TownRoomFx.kidSprite(cell(0x445566), 'n|x|f|i|0|0');
    expect(identical(a, b), isFalse);
    expect(a.px.first, isNot(b.px.first));
    expect(
      identical(a, TownRoomFx.kidSprite(cell(0x112233), 'n|x|f|i|0|0')),
      isTrue,
    );
  });
}
