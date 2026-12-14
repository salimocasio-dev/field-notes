import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart' show StoryFrame;
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  Future<RenderedRoom> render(
    String id,
    TownTimeBlock block, {
    String? counter,
    String? held,
    ({double x, double y})? at,
    Map<NeedArea, NeedSeverity> needs = const {},
    bool pack = true,
    List<String>? cast,
    StoryFrame? frame,
  }) => renderRoomAsync(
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

  test('feedback is never behind a cut-out: the counter badge is whole', () async {
    final plain = await render('colmado_interior', TownTimeBlock.midday);
    final placed = await render(
      'colmado_interior',
      TownTimeBlock.midday,
      counter: 'item_apple',
    );
    final spot = placed.bundle.layout.spots['counter']!;
    final p = placed.bundle.projectFloorPoint(
      spot.x,
      spot.y,
      block: TownTimeBlock.midday,
    );
    const size = 60;
    final left = (p.x - 30.0).clamp(8.0, 1260.0 - size - 8.0).round();
    final top = (p.y - 108.0).clamp(8.0, 1080.0 - size - 8.0).round();
    var changedNearSpot = 0;
    for (var y = top; y < top + size; y++) {
      for (var x = left; x < left + size; x++) {
        if (plain.pix[y * 1260 + x] != placed.pix[y * 1260 + x]) {
          changedNearSpot++;
        }
      }
    }
    expect(
      changedNearSpot,
      greaterThan(2500),
      reason:
          'counterPlacedItemId must visibly paint the 60x60 badge over counter',
    );
  });

  test(
    'feedback is never behind a cut-out: the held badge in colmado is whole',
    () async {
      final plain = await render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const ['colmado_clerk'],
      );
      final held = await render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const ['colmado_clerk'],
        held: 'item_apple',
      );
      var changed = 0;
      for (var i = 0; i < plain.pix.length; i++) {
        if (plain.pix[i] != held.pix[i]) changed++;
      }
      expect(
        changed,
        greaterThan(2500),
        reason: 'the counter and shelving must not cover the 60x60 held badge',
      );
    },
  );

  test(
    'feedback is never behind a cut-out: held badge and need icon are whole',
    () async {
      for (final id in const ['home_living', 'colmado_interior']) {
        final block = id == 'colmado_interior'
            ? TownTimeBlock.midday
            : TownTimeBlock.evening;
        final plain = await render(id, block);
        final held = await render(id, block, held: 'item_apple');
        var changed = 0;
        for (var i = 0; i < plain.pix.length; i++) {
          if (plain.pix[i] != held.pix[i]) changed++;
        }
        expect(
          changed,
          greaterThan(2500),
          reason: '$id: the 60x60 held badge is whole',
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
        final none = await render(e.key, block, at: e.value);
        final hungry = await render(
          e.key,
          block,
          at: e.value,
          needs: const {NeedArea.hungry: NeedSeverity.high},
        );
        var changed = 0;
        for (var i = 0; i < none.pix.length; i++) {
          if (none.pix[i] != hungry.pix[i]) changed++;
        }
        expect(
          changed,
          greaterThan(500),
          reason: '${e.key}: the need icon is whole above everything',
        );
      }
    },
  );

  test('the need icon of a child sits just above the head', () async {
    final plain = await render(
      'home_living',
      TownTimeBlock.evening,
      at: (x: 108.0, y: 300.0),
    );
    final hungry = await render(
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
    expect(
      feet.y.round() - lowest,
      inInclusiveRange(130, 175),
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
