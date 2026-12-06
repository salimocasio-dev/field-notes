import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_baker.dart';
import 'package:feature_town/src/town_room_visuals.dart';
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
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  /// [room] at half size (108 x 192), everything in it halved.
  TownRoomLayout half(TownRoomLayout room) => TownRoomLayout(
    id: room.id,
    buildingId: room.buildingId,
    level: room.level,
    sizeW: room.sizeW ~/ 2,
    sizeH: room.sizeH ~/ 2,
    spots: {
      for (final e in room.spots.entries)
        e.key: (x: e.value.x / 2, y: e.value.y / 2),
    },
    touchAreas: [
      for (final t in room.touchAreas)
        TownTouchArea(
          id: t.id,
          itemId: t.itemId,
          x: t.x / 2,
          y: t.y / 2,
          w: t.w / 2,
          h: t.h / 2,
        ),
    ],
  );

  Uint32List render(
    TownRoomVisualBundle b,
    TownRoomLayout lay, {
    Set<String> flags = const {},
    String? held,
    int tick = 0,
    TownTimeBlock block = TownTimeBlock.midday,
    String? guidedDoorwayId,
  }) {
    final w = b.pictureW;
    final h = b.pictureH;
    final engine = PpEngine(
      w: w,
      h: h,
      s: b.scene3d?.scale ?? 26,
      originX: b.scene3d?.originX ?? 0,
      originY: b.scene3d?.originY ?? 0,
    );
    final out = Uint32List(w * h);
    final pack = content.castPack(lay, const []);
    b.renderFrame(
      engine: engine,
      display: out,
      frame: StoryFrame(w, h, 1),
      cam: [0, 0, w, h],
      snapshot: TownSnapshot(
        currentBuildingId: lay.buildingId,
        currentRoomId: lay.id,
        timeBlock: block,
        townDay: 1,
        money: 1,
        appearance: CreatorCatalog.defaultKidAppearance,
      ),
      pack: pack,
      isHomeBuilding: true,
      activeFlags: flags,
      activeHomeItemToggles: const {},
      playerX: lay.sizeW * .5,
      playerY: lay.sizeH * .9,
      playerDirection: CreatorDirection.front,
      playerPose: CreatorPose.idle,
      animTick: tick,
      spritePack: creators,
      heldCorrectionItemId: held,
      guidedDoorwayId: guidedDoorwayId,
    );
    return out;
  }

  TownRoomVisualBundle build(TownRoomLayout lay) => TownRoomVisualBundle.build(
    layout: lay,
    pack: content.castPack(lay, const []),
    isHomeBuilding: true,
    worldSprites: world,
    initialBlock: TownTimeBlock.midday,
  );

  test(
    'at another size cues, life and chevrons are drawn where the room is',
    () {
      final lay = half(content.rooms['home_kitchen']!);
      final b = build(lay);
      final calm = render(b, lay);
      final hungry = render(b, lay, flags: {TownVisualFlags.needHungry});
      var changed = 0;
      for (var i = 0; i < calm.length; i++) {
        if (calm[i] != hungry[i]) changed++;
      }
      expect(changed, greaterThan(20), reason: 'the fridge opens');
      // Only the actively guided doorway chevron pulses at /2, never /4; unguided draws none.
      final chevrons = TownRoomBaker.bake(
        b.plan,
        TownTimeBlock.midday,
      ).chevrons;
      expect(chevrons, isNotEmpty);
      final guidedId = chevrons.first.doorwayId!;
      final t0 = render(b, lay, guidedDoorwayId: guidedId);
      final t2 = render(b, lay, tick: 2, guidedDoorwayId: guidedId);
      final unguided0 = render(b, lay);
      final unguided2 = render(b, lay, tick: 2);
      int movedNear(Uint32List a, Uint32List c, double cx, double cy) {
        var n = 0;
        for (var y = (cy - 8).round(); y <= (cy + 8).round(); y++) {
          for (var x = (cx - 8).round(); x <= (cx + 8).round(); x++) {
            if (x < 0 || y < 0 || x >= lay.sizeW || y >= lay.sizeH) continue;
            if (a[y * lay.sizeW + x] != c[y * lay.sizeW + x]) n++;
          }
        }
        return n;
      }

      for (final c in chevrons) {
        if (c.doorwayId == guidedId) {
          expect(
            movedNear(t0, t2, c.x / 2, c.y / 2),
            greaterThan(0),
            reason: 'guided chevron pulses at /2',
          );
          expect(
            movedNear(t0, t2, c.x / 4, c.y / 4),
            0,
            reason: 'nothing at /4',
          );
        }
        expect(
          movedNear(unguided0, unguided2, c.x / 2, c.y / 2),
          0,
          reason: 'unguided doorway draws no pulsing chevron',
        );
      }
    },
  );

  test('at another size the rim of a picked thing is where the thing is', () {
    final lay = half(content.rooms['home_kitchen']!);
    final b = build(lay);
    final ta = lay.touchAreas.firstWhere(
      (t) =>
          t.itemId != null &&
          b.plan.items.any((it) => it.itemIds.contains(t.itemId)),
    );
    final target = b.plan.items.firstWhere(
      (it) => it.itemIds.contains(ta.itemId),
    );
    final key = ta.itemId!;
    final plain = render(b, lay);
    final rimmed = render(b, lay, held: key);
    final r = target.rect;
    final x0 = r.x / 2 - 3, x1 = (r.x + r.w) / 2 + 3;
    final y0 = r.y / 2 - 3, y1 = (r.y + r.h) / 2 + 3;
    var inside = 0, outside = 0;
    for (var i = 0; i < plain.length; i++) {
      if (plain[i] == rimmed[i]) continue;
      final x = i % lay.sizeW, y = i ~/ lay.sizeW;
      if (x >= x0 && x <= x1 && y >= y0 && y <= y1) {
        inside++;
      } else {
        outside++;
      }
    }
    expect(inside, greaterThan(8));
    expect(
      inside,
      greaterThan(outside ~/ 20),
      reason: 'the rim is where it is',
    );
  });

  test('a lamp lights only when switched on, not when merely placed', () {
    final room = content.rooms['family_house_living']!;
    final b = build(room);
    final none = render(b, room, block: TownTimeBlock.afternoon);
    final placed = render(
      b,
      room,
      block: TownTimeBlock.afternoon,
      flags: {TownVisualFlags.homeItemPlacedFlag('item_lamp')},
    );
    expect(placed, none, reason: 'a placed lamp is not a lit one');
    final on = render(
      b,
      room,
      block: TownTimeBlock.afternoon,
      flags: {TownVisualFlags.homeItemActiveFlag('item_lamp')},
    );
    expect(on, isNot(none));
  });

  test(
    'a switched fan turns only while on; a switchless fan keeps turning',
    () {
      bool turns(String roomId, Set<String> flags) {
        final room = content.rooms[roomId]!;
        final b = build(room);
        final a = render(b, room, flags: flags, tick: 0);
        final c = render(b, room, flags: flags, tick: 2);
        final w = b.pictureW;
        final h = b.pictureH;
        final int x0;
        final int y0;
        final int x1;
        final int y1;
        if (b.is3dRoom) {
          final fanHead = b.scene3d!
              .bakeFor(TownTimeBlock.midday, TownRoomCorner.se)
              .engine
              .project(2.26, 2.06, 0.66);
          x0 = (fanHead.sx - 20).floor().clamp(0, w - 1);
          y0 = (fanHead.sy - 20).floor().clamp(0, h - 1);
          x1 = (fanHead.sx + 20).ceil().clamp(0, w);
          y1 = (fanHead.sy + 20).ceil().clamp(0, h);
        } else {
          final fan = b.plan.items
              .firstWhere((it) => it.animation == 'spin')
              .rect;
          x0 = fan.x.floor();
          y0 = fan.y.floor();
          x1 = (fan.x + fan.w).ceil();
          y1 = (fan.y + fan.h).ceil();
        }
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            if (a[y * w + x] != c[y * w + x]) return true;
          }
        }
        return false;
      }

      expect(turns('home_living', const {}), isFalse, reason: 'off: still');
      expect(turns('home_living', const {'home_fan_on'}), isTrue, reason: 'on');
      expect(turns('family_house_living', const {}), isTrue, reason: 'decor');
    },
  );

  test('before the pack loads, a touch area is still found by a tap', () {
    final lay = content.rooms['home_kitchen']!;
    final b = TownRoomVisualBundle.build(
      layout: lay,
      pack: content.castPack(lay, const []),
      isHomeBuilding: true,
      worldSprites: null,
    );
    expect(b.hasWorldSprites, isFalse);
    for (final ta in b.layout.touchAreas) {
      final hit = b.hitTest(ta.x + ta.w / 2, ta.y + ta.h / 2);
      expect(hit, isNotNull, reason: ta.id);
    }
  });
}
