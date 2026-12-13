import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/outdoor_kind.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_room_art.dart'
    show TownRoomArchetype, TownRoomArt;
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

TownRoomLayout _named(
  String id, {
  String buildingId = 'x',
  Map<String, TownPoint> spots = const {},
}) => TownRoomLayout(
  id: id,
  buildingId: buildingId,
  level: CefrLevel.a1,
  sizeW: 216,
  sizeH: 384,
  spots: spots,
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
    final shop = TownRoomArt.classifyArchetype(
      layout: _named('corner_shop', spots: const {'counter': (x: 108, y: 200)}),
      isHomeBuilding: false,
    );
    expect(shop, TownRoomArchetype.shop);
  });

  test(
    'all authored and generic 3D rooms have finite spots and non-empty bakes',
    () {
      final layouts = <TownRoomLayout>[
        ...content.rooms.values,
        _named('beach_shore'),
        _named('park_path'),
        _named('fort_wall'),
        _named('bus_stop_platform'),
        _named('town_plaza'),
      ];
      for (final lay in layouts) {
        final isHome =
            lay.buildingId == 'family_house' || lay.buildingId == 'home';
        final archetype = TownRoomArt.classifyArchetype(
          layout: lay,
          isHomeBuilding: isHome,
        );
        final scene = createTown3dRoomScene(
          lay.id,
          layout: lay,
          archetype: archetype,
        );
        for (final e in scene.roomSafeSpots.entries) {
          expect(e.value.x.isNaN, isFalse, reason: '${lay.id} ${e.key}');
          expect(e.value.y.isNaN, isFalse, reason: '${lay.id} ${e.key}');
        }
        final bake = scene.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
        expect(
          bake.canvasScene.floor.isNotEmpty ||
              bake.canvasScene.interior.isNotEmpty,
          isTrue,
          reason: '${lay.id} baked canvas ops',
        );
      }
    },
  );

  test('generic 3D template kinds match room archetypes cleanly', () {
    expect(
      generic3dTemplateKind(_named('beach_shore'), TownRoomArchetype.plaza),
      Town3dShellKind.outdoor,
    );
    expect(
      generic3dTemplateKind(_named('corner_shop'), TownRoomArchetype.shop),
      Town3dShellKind.shop,
    );
    expect(
      generic3dTemplateKind(_named('x_bedroom'), TownRoomArchetype.home),
      Town3dShellKind.home,
    );
    final livingSpec = generic3dRoomSpec(
      content.rooms['home_living']!,
      TownRoomArchetype.home,
    );
    expect(livingSpec.props, isNotEmpty);
  });

  test('outdoor scenes across time blocks bake cleanly with ground & sky', () {
    for (final id in const [
      'family_house_front',
      'family_house_patio',
      'home_doorstep',
      'plaza_square',
      'beach_shore',
      'park_path',
      'fort_wall',
      'bus_stop_platform',
    ]) {
      final lay = content.rooms[id] ?? _named(id);
      final scene = createTown3dRoomScene(
        id,
        layout: lay,
        archetype: TownRoomArt.classifyArchetype(
          layout: lay,
          isHomeBuilding:
              id.startsWith('family_house') || id == 'home_doorstep',
        ),
      );
      for (final block in TownTimeBlock.values) {
        final bake = scene.bakeFor(block, TownRoomCorner.se);
        expect(
          bake.canvasScene.floor.isNotEmpty ||
              bake.canvasScene.interior.isNotEmpty,
          isTrue,
          reason: '$id $block',
        );
      }
    }
  });
}
