import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_specs.dart';
import 'package:feature_town/src/town_room_art.dart' show TownRoomArchetype;
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

TownRoomLayout named(String id) => TownRoomLayout(
  id: id,
  buildingId: 'x',
  level: CefrLevel.a1,
  sizeW: 216,
  sizeH: 384,
);

void main() {
  late TownShotContent content;

  setUpAll(() => content = TownShotContent.load('es'));

  test('outdoor kinds come from whole id words', () {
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
      named('parking_shop'),
      TownRoomArchetype.shop,
      townAuthoredRoomSpecs,
    );
    expect(shop.overlay, isNotNull, reason: 'a shop, not an open-air place');
  });

  test(
    'no NaN spot, no overlapping generic rows, no hole in the doorstep door',
    () {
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
          expect(
            k.e.zb[iy * TownRoomKit.W + a] > -1e8,
            isTrue,
            reason: '$a,$h',
          );
        }
      }
    },
  );

  test('no outdoor shell leaves a hole row', () {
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
        genericOutdoorSpec(named(id)),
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

  test('a generic home has a bed and a fridge only where they belong', () {
    Set<String> objects(TownRoomLayout l) => {
      for (final p in genericHomeSpec(l).placements) p.spriteId,
    };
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

  test(
    'a room named for another room is not the entry room; a shop stays a shop',
    () {
      Set<String> objs(String id) => {
        for (final p in genericHomeSpec(named(id)).placements) p.spriteId,
      };
      const both = ['prop_bed', 'prop_fridge'];
      expect(objs('home_living'), containsAll(both));
      expect(objs('home'), containsAll(both));
      expect(
        objs('home_bathroom'),
        isNot(anyOf(contains('prop_bed'), contains('prop_fridge'))),
      );
      expect(objs('home_bedroom'), contains('prop_bed'));
      expect(objs('home_bedroom'), isNot(contains('prop_fridge')));
      expect(objs('home_kitchen'), contains('prop_fridge'));
      expect(objs('home_kitchen'), isNot(contains('prop_bed')));
      for (final id in const ['beach_shop', 'park_kiosk', 'bus_snack_shop']) {
        final spec = resolveSpecFor(
          named(id),
          TownRoomArchetype.shop,
          townAuthoredRoomSpecs,
        );
        expect(spec.overlay, isNotNull, reason: '$id stays a shop');
      }
    },
  );
}
