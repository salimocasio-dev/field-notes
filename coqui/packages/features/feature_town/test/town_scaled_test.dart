import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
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

  Future<Uint32List> render(
    TownRoomVisualBundle b,
    TownRoomLayout lay, {
    Set<String> flags = const {},
    String? held,
    int tick = 0,
    TownTimeBlock block = TownTimeBlock.midday,
    String? guidedDoorwayId,
  }) async {
    final w = b.pictureW;
    final h = b.pictureH;
    final engine = b.is3dRoom
        ? null
        : PpEngine(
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
    if (b.is3dRoom) {
      return rasterize3dFrameForTest(b.last3dFrame!, width: w, height: h);
    }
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
    () async {
      final room = content.rooms['home_kitchen']!;
      final b = build(room);
      expect(b.is3dRoom, isTrue);
      // Verify 3D guided doorway chevron pulses cleanly at half frame size (630x540).
      final halfW = b.pictureW ~/ 2;
      final halfH = b.pictureH ~/ 2;
      Future<Uint32List> renderHalf({
        int tick = 0,
        String? guidedDoorwayId,
        String? held,
      }) async {
        b.renderFrame(
          frame: StoryFrame(halfW, halfH, 1),
          cam: [0, 0, b.pictureW, b.pictureH],
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: content.castPack(room, const []),
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: room.sizeW * .5,
          playerY: room.sizeH * .9,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: tick,
          spritePack: creators,
          heldCorrectionItemId: held,
          guidedDoorwayId: guidedDoorwayId,
        );
        return rasterize3dFrameForTest(
          b.last3dFrame!,
          width: halfW,
          height: halfH,
        );
      }

      final door = room.doorways.first;
      final tp = b.doorwayThresholdPoint(door);
      final proj = b.projectFloorPoint(tp.x, tp.y, block: TownTimeBlock.midday);
      final t0 = await renderHalf(guidedDoorwayId: door.id);
      final t2 = await renderHalf(tick: 2, guidedDoorwayId: door.id);
      final unguided0 = await renderHalf();
      final unguided2 = await renderHalf(tick: 2);

      int movedNear(Uint32List a, Uint32List c, double cx, double cy) {
        var n = 0;
        for (var y = (cy - 18).round(); y <= (cy + 18).round(); y++) {
          for (var x = (cx - 18).round(); x <= (cx + 18).round(); x++) {
            if (x < 0 || y < 0 || x >= halfW || y >= halfH) continue;
            if (a[y * halfW + x] != c[y * halfW + x]) n++;
          }
        }
        return n;
      }

      expect(
        movedNear(t0, t2, proj.x / 2, proj.y / 2),
        greaterThan(0),
        reason: 'guided 3D chevron pulses at /2',
      );
      expect(
        movedNear(t0, t2, proj.x / 4, proj.y / 4),
        0,
        reason: 'nothing at /4',
      );
      expect(
        movedNear(unguided0, unguided2, proj.x / 2, proj.y / 2),
        0,
        reason: 'unguided doorway draws no pulsing chevron',
      );
    },
  );

  test(
    'at another size the rim of a picked thing is where the thing is',
    () async {
      final room = content.rooms['home_kitchen']!;
      final b = build(room);
      final halfW = b.pictureW ~/ 2;
      final halfH = b.pictureH ~/ 2;
      Future<Uint32List> renderHalf({String? held}) async {
        b.renderFrame(
          frame: StoryFrame(halfW, halfH, 1),
          cam: [0, 0, b.pictureW, b.pictureH],
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: content.castPack(room, const []),
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: room.sizeW * .5,
          playerY: room.sizeH * .9,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          heldCorrectionItemId: held,
        );
        return rasterize3dFrameForTest(
          b.last3dFrame!,
          width: halfW,
          height: halfH,
        );
      }

      final ta = room.touchAreas.firstWhere((t) => t.itemId != null);
      final key = ta.itemId!;
      final plain = await renderHalf();
      final rimmed = await renderHalf(held: key);
      final r = b.projectedRectForItemOrTouchArea(
        ta.id,
        block: TownTimeBlock.midday,
      )!;
      final x0 = r.x / 2 - 4, x1 = (r.x + r.w) / 2 + 4;
      final y0 = r.y / 2 - 4, y1 = (r.y + r.h) / 2 + 4;
      var inside = 0;
      for (var i = 0; i < plain.length; i++) {
        if (plain[i] == rimmed[i]) continue;
        final x = i % halfW, y = i ~/ halfW;
        if (x >= x0 && x <= x1 && y >= y0 && y <= y1) {
          inside++;
        }
      }
      expect(inside, greaterThan(8));
    },
  );

  test('a lamp lights only when switched on, not when merely placed', () async {
    final room = content.rooms['family_house_living']!;
    final b = build(room);
    final none = await render(b, room, block: TownTimeBlock.afternoon);
    final placed = await render(
      b,
      room,
      block: TownTimeBlock.afternoon,
      flags: {TownVisualFlags.homeItemPlacedFlag('item_lamp')},
    );
    expect(placed, none, reason: 'a placed lamp is not a lit one');
    final on = await render(
      b,
      room,
      block: TownTimeBlock.afternoon,
      flags: {TownVisualFlags.homeItemActiveFlag('item_lamp')},
    );
    expect(on, isNot(none));
  });

  test(
    'a switched fan turns only while on; a switchless fan keeps turning',
    () async {
      Future<bool> turns(String roomId, Set<String> flags) async {
        final room = content.rooms[roomId]!;
        final b = build(room);
        final a = await render(b, room, flags: flags, tick: 0);
        final c = await render(b, room, flags: flags, tick: 2);
        final w = b.pictureW;
        final h = b.pictureH;
        final int x0;
        final int y0;
        final int x1;
        final int y1;
        if (b.is3dRoom) {
          final fanWorld = roomId == 'home_living'
              ? (2.38, 1.90, 0.66)
              : (2.26, 2.06, 0.66);
          final fanHead = b.scene3d!
              .bakeFor(TownTimeBlock.midday, TownRoomCorner.se)
              .projection
              .project(fanWorld.$1, fanWorld.$2, fanWorld.$3);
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

      expect(
        await turns('home_living', const {}),
        isFalse,
        reason: 'off: still',
      );
      expect(
        await turns('home_living', const {'home_fan_on'}),
        isTrue,
        reason: 'on',
      );
      expect(
        await turns('family_house_living', const {}),
        isTrue,
        reason: 'decor',
      );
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
