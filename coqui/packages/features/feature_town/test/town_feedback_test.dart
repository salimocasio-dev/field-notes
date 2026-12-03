import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show Sprite;
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

/// How many of [sprite]'s opaque pixels show, exactly as drawn, with its top-left at ([left], [top]) in [pix].
int _shown(Uint32List pix, Sprite sprite, int left, int top) {
  var n = 0;
  for (var y = 0; y < sprite.h; y++) {
    for (var x = 0; x < sprite.w; x++) {
      final c = sprite.px[y * sprite.w + x];
      if ((c >> 24) < 250) continue;
      final ix = left + x, iy = top + y;
      if (ix < 0 || iy < 0 || ix >= 216 || iy >= 384) continue;
      if ((pix[iy * 216 + ix] & 0xFFFFFF) == (c & 0xFFFFFF)) n++;
    }
  }
  return n;
}

int _opaque(Sprite s) => s.px.where((c) => (c >> 24) >= 250).length;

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
  }) => renderRoom(
    content: content,
    room: content.rooms[id]!,
    world: world,
    creators: creators,
    block: block,
    counterPlacedItemId: counter,
    heldCorrectionItemId: held,
    playerAt: at,
    needs: needs,
    withCreators: pack,
  );

  test('feedback is never behind a cut-out: the counter badge in the colmado is whole in the frame', () {
    final r = render(
      'colmado_interior',
      TownTimeBlock.midday,
      counter: 'item_apple',
    );
    final item = r.bundle.itemSprites['item_apple']!;
    final badge = TownRoomArt.buildHeldItemBadgeSprite(item);
    final spot =
        r.bundle.layout.spots['counter'] ??
        (x: r.bundle.layout.sizeW * .5, y: r.bundle.layout.sizeH * .55);
    final left = (spot.x - 11).clamp(4.0, r.bundle.layout.sizeW - 26.0);
    final top = (spot.y - 20).clamp(4.0, r.bundle.layout.sizeH - 26.0);
    expect(
      _shown(r.pix, badge, left.round(), top.round()),
      greaterThanOrEqualTo((_opaque(badge) * .97).floor()),
      reason: 'the counter cut-out must not cover the badge',
    );
  });

  test('feedback is never behind a cut-out: the held badge and the need icon show whole', () {
    for (final id in const ['family_house_living', 'colmado_interior']) {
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
        greaterThanOrEqualTo((_opaque(badge) * .9).floor()),
        reason: '$id: the held badge is whole',
      );
    }
    // the player stands behind the sofa and the counter: the top-need icon must still be drawn over everything
    for (final e in {
      'family_house_living': (x: 68.0, y: 196.0),
      'colmado_interior': (x: 100.0, y: 214.0),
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
        greaterThanOrEqualTo((_opaque(icon) * .9).floor()),
        reason: '${e.key}: the need icon is whole',
      );
    }
  });

  test('the need icon of a child sits just above the head, not 54 px above the feet', () {
    final plain = render(
      'family_house_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
    );
    final hungry = render(
      'family_house_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
      needs: const {NeedArea.hungry: NeedSeverity.high},
    );
    var lowest = -1;
    var highest = 999;
    for (var i = 0; i < plain.pix.length; i++) {
      if (plain.pix[i] == hungry.pix[i]) continue;
      final y = i ~/ 216;
      if (y > lowest) lowest = y;
      if (y < highest) highest = y;
    }
    // the kid (.8 of 60 px) is about 48 px tall; the icon's bottom is within 8 px above the head
    expect(
      300 - lowest,
      inInclusiveRange(40, 53),
      reason: 'icon bottom $lowest',
    );
    expect(highest, lessThan(lowest));
  });

  test('a kid drawn before the sprite pack loaded is replaced by the composed child once it is there', () {
    final after = render(
      'family_house_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
    );
    final before = render(
      'family_house_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
      pack: false,
    );
    var changed = 0;
    for (var y = 240; y < 302; y++) {
      for (var x = 80; x < 140; x++) {
        if (before.pix[y * 216 + x] != after.pix[y * 216 + x]) changed++;
      }
    }
    expect(changed, greaterThan(150), reason: 'the child body is composed');
    // and again without the pack: the cache must not keep the composed one either
    final again = render(
      'family_house_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
      pack: false,
    );
    expect(again.pix, before.pix);
  });

  test('kidSprite keys on the figure: another look gives another sprite, the same look the same one', () {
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
