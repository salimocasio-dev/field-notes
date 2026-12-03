import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_specs.dart';
import 'package:feature_town/src/town_room_art.dart' show TownRoomArchetype;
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
  }) {
    final engine = PpEngine(w: lay.sizeW, h: lay.sizeH, s: 26);
    final out = Uint32List(lay.sizeW * lay.sizeH);
    final pack = content.castPack(lay, const []);
    b.renderFrame(
      engine: engine,
      display: out,
      frame: StoryFrame(lay.sizeW, lay.sizeH, 1),
      cam: [0, 0, lay.sizeW, lay.sizeH],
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

  test('at another size the need cues, the room life and the chevrons are still drawn, where the room is', () {
    final lay = half(content.rooms['home_kitchen']!);
    final b = build(lay);
    final calm = render(b, lay);
    final hungry = render(b, lay, flags: {TownVisualFlags.needHungry});
    var changed = 0;
    for (var i = 0; i < calm.length; i++) {
      if (calm[i] != hungry[i]) changed++;
    }
    expect(changed, greaterThan(20), reason: 'the fridge opens');
    // the doorway arrow pulses
    final a = render(b, lay);
    final c = render(b, lay, tick: 2);
    var pulse = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != c[i]) pulse++;
    }
    expect(pulse, greaterThan(0), reason: 'something moves with the tick');
  });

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

  test('a lamp throws its light only when it is switched on, not when it is merely placed', () {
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

  test('outdoor kinds come from whole id words: business, parking, comfort, season are not a bus, a park, a fort, a sea', () {
    expect(outdoorKindOf('bus_stop_platform'), OutdoorKind.busStop);
    expect(outdoorKindOf('park_path'), OutdoorKind.park);
    expect(outdoorKindOf('fort_wall'), OutdoorKind.fort);
    expect(outdoorKindOf('beach_shore'), OutdoorKind.beach);
    for (final id in const [
      'business_office',
      'parking_lot',
      'comfort_room',
      'season_hall',
    ]) {
      expect(namedOutdoorKind(id), isNull, reason: id);
      expect(outdoorKindOf(id), OutdoorKind.plaza, reason: id);
    }
    final shop = resolveSpecFor(
      TownRoomLayout(
        id: 'parking_shop',
        buildingId: 'x',
        level: CefrLevel.a1,
        sizeW: 216,
        sizeH: 384,
      ),
      TownRoomArchetype.shop,
      townAuthoredRoomSpecs,
    );
    expect(shop.overlay, isNotNull, reason: 'a shop, not an open-air place');
  });

  test('no spot is a NaN, the generic home rows do not overlap, the doorstep door has no hole', () {
    final home = genericHomeSpec(content.rooms['family_house_bedroom']!);
    final slots = home.slots;
    for (var i = 0; i < slots.length; i++) {
      for (var j = i + 1; j < slots.length; j++) {
        final overlap =
            (slots[i].x - slots[j].x).abs() < 12 &&
            (slots[i].y - slots[j].y).abs() < 12;
        expect(overlap, isFalse, reason: 'slots $i and $j overlap');
      }
    }
    for (final spec in [
      ...townAuthoredRoomSpecs.values,
      genericShopSpec(content.rooms['colmado_interior']!),
    ]) {
      for (final e in spec.spots.entries) {
        expect(e.value.x?.isNaN ?? false, isFalse, reason: spec.id);
        expect(e.value.y.isNaN, isFalse, reason: spec.id);
      }
    }
    final k = TownRoomKit(TownTimeBlock.midday);
    townAuthoredRoomSpecs['home_doorstep']!.shell(k);
    k.shellDone();
    // the balcony door's lower pane: wall pixels, not a hole
    for (var h = 107; h < 111; h++) {
      for (var a = 124; a < 148; a++) {
        final iy = (k.y0 - h).round();
        expect(k.e.zb[iy * TownRoomKit.W + a] > -1e8, isTrue, reason: '$a,$h');
      }
    }
  });

  test('no outdoor shell leaves a hole row: the ground is drawn on every row from the horizon down', () {
    final specs = [
      for (final id in const [
        'family_house_front',
        'family_house_patio',
        'home_doorstep',
        'plaza_square',
      ])
        townAuthoredRoomSpecs[id]!,
      for (final id in const [
        'beach_shore',
        'park_path',
        'fort_wall',
        'bus_stop_platform',
        'town_plaza',
      ])
        genericOutdoorSpec(
          TownRoomLayout(
            id: id,
            buildingId: 'x',
            level: CefrLevel.a1,
            sizeW: 216,
            sizeH: 384,
          ),
        ),
    ];
    for (final spec in specs) {
      for (final block in TownTimeBlock.values) {
        final k = TownRoomKit(
          block,
          y0: spec.y0,
          xl: spec.xl,
          xr: spec.xr,
          vpY: spec.vpY,
          topY: spec.topY,
        );
        spec.shell(k);
        for (
          var y = (spec.floorTop ?? spec.y0).ceil();
          y < TownRoomKit.H;
          y++
        ) {
          expect(
            k.e.zb[y * TownRoomKit.W + 108] > -1e8,
            isTrue,
            reason: '${spec.id} $block: row $y is empty',
          );
        }
      }
    }
  });

  test('a generic home room has a bed only where one belongs and a fridge only in a kitchen or an entry room', () {
    Set<String> objects(TownRoomLayout l) => {
      for (final p in genericHomeSpec(l).placements) p.spriteId,
    };
    TownRoomLayout named(String id) => TownRoomLayout(
      id: id,
      buildingId: 'x',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
    );
    for (final lang in const ['fr', 'ar']) {
      final one = TownShotContent.load(lang).rooms['home_living']!;
      expect(
        objects(one),
        containsAll(['prop_bed', 'prop_fridge']),
        reason: lang,
      );
    }
    expect(objects(named('x_bedroom')), contains('prop_bed'));
    expect(objects(named('x_bedroom')), isNot(contains('prop_fridge')));
    expect(objects(named('x_kitchen')), contains('prop_fridge'));
    expect(objects(named('x_kitchen')), isNot(contains('prop_bed')));
    expect(objects(named('x_bathroom')), isNot(contains('prop_bed')));
    expect(objects(named('x_bathroom')), isNot(contains('prop_fridge')));
  });

  test('a fan with a switch turns only while it is on; a fan with no switch in its room keeps turning', () {
    bool turns(String roomId, Set<String> flags) {
      final room = content.rooms[roomId]!;
      final b = build(room);
      final fan = b.plan.items.firstWhere((it) => it.animation == 'spin').rect;
      final a = render(b, room, flags: flags, tick: 0);
      final c = render(b, room, flags: flags, tick: 2);
      for (var y = fan.y.floor(); y < (fan.y + fan.h).ceil(); y++) {
        for (var x = fan.x.floor(); x < (fan.x + fan.w).ceil(); x++) {
          if (a[y * room.sizeW + x] != c[y * room.sizeW + x]) return true;
        }
      }
      return false;
    }

    expect(turns('home_living', const {}), isFalse, reason: 'off: still');
    expect(turns('home_living', const {'home_fan_on'}), isTrue, reason: 'on');
    expect(turns('family_house_living', const {}), isTrue, reason: 'decor');
  });
}
