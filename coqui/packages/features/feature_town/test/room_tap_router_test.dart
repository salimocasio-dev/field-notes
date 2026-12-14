import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

/// A fully opaque figure standing with its feet at ([x], [y]).
TownDrawnFigure _figure(double x, double y) {
  const w = 40, h = 80;
  return (
    sprite: Sprite(w, h, Uint32List(w * h)..fillRange(0, w * h, 0xFF808080)),
    x: x,
    y: y,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownShotContent content;
  late TownWorldSpritePack world;
  late TownRoomVisualBundle porch;
  late TownRoomVisualBundle colmado;
  final targets = PorchRoomScript().targets;

  setUpAll(() {
    content = TownShotContent.load('es');
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    TownRoomVisualBundle build(String id, {required bool home}) {
      final room = content.rooms[id]!;
      return TownRoomVisualBundle.build(
        layout: room,
        pack: content.castPack(room, const ['mama']),
        isHomeBuilding: home,
        worldSprites: world,
      );
    }

    TownRoomLayout as2dLayout(TownRoomLayout src, String id) => TownRoomLayout(
      id: id,
      buildingId: src.buildingId,
      level: src.level,
      sizeW: src.sizeW,
      sizeH: src.sizeH,
      spots: src.spots,
      touchAreas: src.touchAreas,
      signAnchors: src.signAnchors,
      walkablePolygon: src.walkablePolygon,
      dynamicOverlays: src.dynamicOverlays,
      doorways: src.doorways,
    );

    porch = build('family_house_front', home: true);
    final colmado2d = as2dLayout(
      content.rooms['colmado_interior']!,
      'test_2d_colmado',
    );
    colmado = TownRoomVisualBundle.build(
      layout: colmado2d,
      pack: content.castPack(colmado2d, const ['mama']),
      isHomeBuilding: false,
      worldSprites: world,
    );
  });

  RoomTap classify(
    TownRoomVisualBundle bundle,
    TownPoint pic, {
    Map<String, TownDrawnFigure> drawn = const {},
    Map<String, TownPicRect> boxes = const {},
    Set<String>? listening,
    Map<String, RoomTarget>? withTargets,
    bool holding = false,
    TownPoint kid = (x: 0, y: 0),
    bool home = false,
    Map<String, bool> homeStates = const {},
    Set<String> surfaces = const {},
  }) => RoomTapRouter.classify(
    bundle: bundle,
    dx: pic.x.floor(),
    dy: pic.y.floor(),
    // the camera shows the whole picture 1:1, so a display pixel is a picture pixel
    cam: [0, 0, bundle.pictureW, bundle.pictureH],
    frameW: bundle.pictureW,
    frameH: bundle.pictureH,
    corner: TownRoomCorner.se,
    block: TownTimeBlock.morning,
    npcDrawn: drawn,
    npcHitRects: boxes,
    listeningOptionIds: listening,
    targets: withTargets,
    holdingThing: holding,
    kidPos: kid,
    isHome: home,
    homeItemStates: homeStates,
    surfacePropIds: surfaces,
  );

  TownPoint centreOf(TownRoomVisualBundle b, String key) {
    final r = b.projectedRectForItemOrTouchArea(key)!;
    return (x: r.x + r.w / 2, y: r.y + r.h / 2);
  }

  /// The first bound touch area of the porch whose centre really hits it.
  ({String id, TownPoint at})? visibleBound(bool Function(String) wanted) {
    for (final id in targets.keys.where(wanted)) {
      final r = porch.projectedRectForItemOrTouchArea(id);
      if (r == null) continue;
      final at = (x: r.x + r.w / 2, y: r.y + r.h / 2);
      final hit = porch.hitTest3d(at.x, at.y);
      if (hit?.touchAreaId == id && hit?.doorwayId == null) {
        return (id: id, at: at);
      }
    }
    return null;
  }

  group('3D rooms', () {
    test(
      'a bound thing is a script tap, and a plain prop without the script',
      () {
        final thing = visibleBound(
          (id) => targets[id]!.kind == RoomTargetKind.prop,
        );
        expect(thing, isNotNull);
        final tap = classify(porch, thing!.at, withTargets: targets);
        expect(tap, isA<RoomTapScript>());
        expect((tap as RoomTapScript).target.id, isNotEmpty);
        expect(tap.touchAreaId, thing.id);
        // script-bound areas beat the plain touch area at the same point
        expect(classify(porch, thing.at), isA<RoomTapProp>());
      },
    );

    test('a chair is a seat and a surface is a script tap', () {
      final seat = visibleBound(
        (id) => targets[id]!.kind == RoomTargetKind.chair,
      );
      expect(seat, isNotNull);
      expect(
        classify(porch, seat!.at, withTargets: targets),
        isA<RoomTapSeat>(),
      );
    });

    test('the door target and the doorway are door taps', () {
      final door = porch.layout.doorways.firstWhere(
        (d) => d.id == PorchRoomScript.livingDoorwayId,
      );
      final r = porch.doorwayRect(door);
      final tap = classify(porch, (
        x: r.x + r.w / 2,
        y: r.y + r.h / 2,
      ), withTargets: targets);
      expect(tap, isA<RoomTapDoor>());
      expect((tap as RoomTapDoor).doorway.id, door.id);
    });

    test(
      'a person in a fixture is tapped, but a surface and a door are not',
      () {
        const surfaces = {
          PorchRoomScript.sideTableSurfaceId,
          PorchRoomScript.waterBottleId,
          PorchRoomScript.waterGlassId,
          PorchRoomScript.mamaJuiceId,
        };
        TownPicRect boxAround(TownPoint at) =>
            (x: at.x - 30, y: at.y - 30, w: 60, h: 60);
        final window = visibleBound(
          (id) => targets[id]!.id == PorchRoomScript.shuttersFixtureId,
        );
        expect(window, isNotNull);
        final boxes = {'abuela': boxAround(window!.at)};
        // the shutters win without a person there ...
        expect(
          classify(porch, window.at, withTargets: targets, surfaces: surfaces),
          isA<RoomTapScript>(),
        );
        // ... and the person wins with one
        final npcTap = classify(
          porch,
          window.at,
          boxes: boxes,
          withTargets: targets,
          surfaces: surfaces,
        );
        expect(npcTap, isA<RoomTapNpc>());
        expect((npcTap as RoomTapNpc).npcId, 'abuela');
        // a thing on the table keeps its own tap under a person's box
        final bottle = visibleBound(
          (id) => targets[id]!.id == PorchRoomScript.waterBottleId,
        );
        expect(bottle, isNotNull);
        expect(
          classify(
            porch,
            bottle!.at,
            boxes: {'mama': boxAround(bottle.at)},
            withTargets: targets,
            surfaces: surfaces,
          ),
          isA<RoomTapScript>(),
        );
        // a door keeps its own tap too
        final door = porch.layout.doorways.firstWhere(
          (d) => d.id == PorchRoomScript.livingDoorwayId,
        );
        final r = porch.doorwayRect(door);
        final doorAt = (x: r.x + r.w / 2, y: r.y + r.h / 2);
        expect(
          classify(
            porch,
            doorAt,
            boxes: {'mama': boxAround(doorAt)},
            withTargets: targets,
            surfaces: surfaces,
          ),
          isA<RoomTapDoor>(),
        );
      },
    );

    test('a listening option beats a person standing on it', () {
      final area = porch.layout.touchAreas.firstWhere(
        (a) =>
            a.itemId != null &&
            porch.projectedRectForItemOrTouchArea(a.id) != null &&
            porch.hitTest3d(
                  centreOf(porch, a.id).x,
                  centreOf(porch, a.id).y,
                  allowedItemIds: {a.itemId!},
                  includeDoorways: false,
                ) !=
                null,
      );
      final at = centreOf(porch, area.id);
      final people = {'mama': _figure(at.x, at.y + 30)};
      final boxes = <String, TownPicRect>{
        'mama': (x: at.x - 20, y: at.y - 50, w: 40, h: 80),
      };
      final pick = classify(
        porch,
        at,
        drawn: people,
        boxes: boxes,
        listening: {area.itemId!},
      );
      expect(pick, isA<RoomTapProp>());
      expect((pick as RoomTapProp).listeningPick, isTrue);
      // without the prompt the person is tapped
      expect(
        classify(porch, at, drawn: people, boxes: boxes),
        isA<RoomTapNpc>(),
      );
      // a scripted room does not run the listening step
      expect(
        classify(
          porch,
          at,
          drawn: people,
          boxes: boxes,
          listening: {area.itemId!},
          withTargets: targets,
        ),
        isA<RoomTapNpc>(),
      );
    });

    test('a person box comes after the props, and the floor comes last', () {
      final prop = porch.layout.touchAreas.firstWhere(
        (a) =>
            porch.projectedRectForItemOrTouchArea(a.id) != null &&
            classify(porch, centreOf(porch, a.id)) is RoomTapProp,
      );
      final at = centreOf(porch, prop.id);
      final box = <String, TownPicRect>{
        'mama': (x: at.x - 5, y: at.y - 5, w: 10, h: 10),
      };
      // the box covers a prop: the prop wins
      expect(classify(porch, at, boxes: box), isA<RoomTapProp>());
      // the box over empty floor: the person
      final floor = classify(porch, const (x: 40.0, y: 60.0));
      expect(floor, isA<RoomTapFloor>());
      final emptyBox = <String, TownPicRect>{
        'mama': (x: 30, y: 50, w: 20, h: 20),
      };
      expect(
        classify(porch, const (x: 40.0, y: 60.0), boxes: emptyBox),
        isA<RoomTapNpc>(),
      );
    });

    test('the kid taps themselves only while holding something', () {
      // a kid spot whose body box holds no prop: bare floor
      ({TownPoint kid, TownPoint at})? bare;
      for (final spot in [
        ...porch.layout.spots.values,
        ...familyHouseFront3dSpec.safeSpots.values,
      ]) {
        final feet = porch.projectFloorPoint(spot.x, spot.y);
        final at = (x: feet.x, y: feet.y - 30);
        if (classify(porch, at, kid: (x: spot.x, y: spot.y)) is RoomTapFloor) {
          bare = (kid: (x: spot.x, y: spot.y), at: at);
          break;
        }
      }
      expect(bare, isNotNull);
      expect(
        classify(porch, bare!.at, kid: bare.kid, holding: true),
        isA<RoomTapSelf>(),
      );
      expect(classify(porch, bare.at, kid: bare.kid), isA<RoomTapFloor>());
    });

    test('a surface is a script tap', () {
      final table = visibleBound(
        (id) => targets[id]!.id == PorchRoomScript.sideTableSurfaceId,
      );
      expect(table, isNotNull);
      expect(
        classify(porch, table!.at, withTargets: targets),
        isA<RoomTapScript>(),
      );
    });

    test('a surface under the kid beats the kid: no self-tap, no drink', () {
      final table = visibleBound(
        (id) => targets[id]!.id == PorchRoomScript.sideTableSurfaceId,
      );
      expect(table, isNotNull);
      // The kid stands at the table, their body over the tap point.
      final feet = porch.unprojectFloor(table!.at.x, table.at.y + 40);
      final kid = (x: feet.x, y: feet.y);
      final kidScreen = porch.projectFloorPoint(kid.x, kid.y);
      expect((kidScreen.x - table.at.x).abs(), lessThan(38));
      expect(kidScreen.y - 120, lessThan(table.at.y));
      expect(kidScreen.y + 8, greaterThan(table.at.y));
      expect(
        classify(
          porch,
          table.at,
          withTargets: targets,
          holding: true,
          kid: kid,
        ),
        isA<RoomTapScript>(),
      );
    });

    test('the floor tap carries the unprojected floor point', () {
      final tap = classify(porch, const (x: 40.0, y: 60.0));
      expect(tap, isA<RoomTapFloor>());
      final expected = porch.unprojectFloor(40.5, 60.5);
      final got = (tap as RoomTapFloor).point;
      expect(got.x, closeTo(expected.x, 1e-6));
      expect(got.y, closeTo(expected.y, 1e-6));
    });
  });

  group('generic fallback 3D rooms', () {
    test(
      'arbitrary room id falls back to GPU 3D scene',
      () => expect(colmado.is3dRoom, isTrue),
    );

    test(
      'priority: listening, person, doorway, prop, box, home item, floor',
      () {
        final bake = colmado.scene3d.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final area = colmado.layout.touchAreas.firstWhere(
          (a) => a.itemId != null && bake.touchRects.containsKey(a.id),
        );
        final r = bake.touchRects[area.id]!;
        final at = (x: r.x + r.w / 2, y: r.y + r.h / 2);
        final people = {'mama': _figure(at.x, at.y + 30)};
        final boxes = <String, TownPicRect>{
          'mama': (x: at.x - 20, y: at.y - 50, w: 40, h: 80),
        };
        // 1 listening beats the person
        final pick = classify(
          colmado,
          at,
          drawn: people,
          boxes: boxes,
          listening: {area.itemId!},
        );
        expect(pick, isA<RoomTapProp>());
        expect((pick as RoomTapProp).listeningPick, isTrue);
        // 2 the person's drawn pixels beat the prop
        expect(
          classify(colmado, at, drawn: people, boxes: boxes),
          isA<RoomTapNpc>(),
        );
        // 4 the prop
        expect(classify(colmado, at), isA<RoomTapProp>());
      },
    );

    test('an in-world doorway is a door tap', () {
      final doorway = colmado.layout.doorways.first;
      final r = colmado.doorwayRect(doorway);
      final tap = classify(colmado, (x: r.x + r.w / 2, y: r.y + r.h / 2));
      expect(tap, isA<RoomTapDoor>());
    });

    test('a placed home item outside the touch areas, else the floor', () {
      final srcHome = content.rooms['home_living']!;
      final homeGeneric = TownRoomLayout(
        id: 'test_generic_home_living',
        buildingId: srcHome.buildingId,
        level: srcHome.level,
        sizeW: srcHome.sizeW,
        sizeH: srcHome.sizeH,
        spots: srcHome.spots,
        touchAreas: srcHome.touchAreas,
        signAnchors: srcHome.signAnchors,
        walkablePolygon: srcHome.walkablePolygon,
        dynamicOverlays: srcHome.dynamicOverlays,
        doorways: srcHome.doorways,
      );
      final base = content.castPack(homeGeneric, const []);
      final home = TownRoomVisualBundle.build(
        layout: homeGeneric,
        pack: FakeTownPack(
          layout: base.layout,
          items: {
            ...base.items,
            for (var i = 0; i < 5; i++)
              'zz_lamp$i': TownItem(
                id: 'zz_lamp$i',
                lemma: 'lamp',
                kind: ItemKind.word,
                level: CefrLevel.a1,
                tags: const {'lamp'},
              ),
          },
          rooms: base.rooms,
          npcs: const {},
        ),
        isHomeBuilding: true,
        worldSprites: world,
      );
      expect(home.placedItemRects, isNotEmpty);
      final states = {for (final id in home.placedItemRects.keys) id: true};
      RoomTapHomeItem? found;
      TownPoint? foundScreen;
      for (final e in home.placedItemRects.entries) {
        final r = e.value;
        final proj = home.projectFloorPoint(
          r.x + r.w / 2,
          r.y + r.h / 2,
          block: TownTimeBlock.morning,
        );
        final tap = classify(home, proj, home: true, homeStates: states);
        if (tap is RoomTapHomeItem) {
          found = tap;
          foundScreen = proj;
          break;
        }
      }
      expect(found, isNotNull);
      // an item that is not switched on is not tappable: the floor
      expect(
        classify(home, foundScreen!, home: true, homeStates: const {}),
        isNot(isA<RoomTapHomeItem>()),
      );
    });
  });
}
