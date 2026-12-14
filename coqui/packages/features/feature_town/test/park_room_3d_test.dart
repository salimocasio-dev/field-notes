import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repo_root.dart';
import 'town_shots_support.dart';

int _pixelHash(Uint32List pix) {
  var h = 0x811c9dc5;
  for (var i = 0; i < pix.length; i += 17) {
    h = ((h ^ pix[i]) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late TownShotContent content;

  setUpAll(() {
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  group('El parque 3D outdoor scenery (park_path & park_grounds)', () {
    test('park.dart uses outdoor shell with zero walls and zero photo easels', () {
      final parkSource = File(
        '${repoRoot().path}/coqui/packages/features/feature_town/lib/src/rooms/specs/park.dart',
      ).readAsStringSync();
      expect(parkSource.contains('drawGeneric3dDisplayEasel'), isFalse);
      expect(parkSource.contains('Town3dShell.outdoor'), isTrue);

      for (final roomId in const ['park_path', 'park_grounds']) {
        final room = content.rooms[roomId]!;
        final scene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: room,
          itemsById: content.pack.items,
        );
        expect(scene, isA<Town3dSpecRoomScene>(), reason: roomId);
        final spec = (scene as Town3dSpecRoomScene).spec;
        expect(spec.shell?.kind, Town3dShellKind.outdoor, reason: roomId);
        expect(spec.shell?.northWall, isFalse);
        expect(spec.shell?.southWall, isFalse);
        expect(spec.shell?.westWall, isFalse);
        expect(spec.shell?.eastWall, isFalse);
      }

      // Empty-touchArea synthetic layouts still build cleanly.
      for (final roomId in const ['park_path', 'park_grounds']) {
        final emptyScene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: TownRoomLayout(
            id: roomId,
            buildingId: 'town_park',
            level: CefrLevel.a1,
            sizeW: 216,
            sizeH: 384,
          ),
        );
        expect(emptyScene, isA<Town3dSpecRoomScene>());
      }
    });

    test('renders lush park grass, pond water & glints, night lamp pool, deterministic 4-corner bakes, and 100% hit-testing', () async {
      for (final roomId in const ['park_path', 'park_grounds']) {
        final room = content.rooms[roomId]!;
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: content.pack,
          isHomeBuilding: false,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        final scene = bundle.scene3d as Town3dSpecRoomScene;

        final spawn = bundle.layout.spots['spawn']!;
        for (final entry in bundle.layout.spots.entries) {
          expect(
            bundle.runtime.isWalkable(entry.value.x, entry.value.y),
            isTrue,
            reason: '$roomId spot ${entry.key} must be walkable',
          );
          expect(
            bundle.runtime.findPath(spawn, entry.value),
            isNotEmpty,
            reason: '$roomId spot ${entry.key} must be reachable',
          );
        }

        final seBake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
        final sePix = await rasterize3dBakeForTest(seBake, scene);

        // Verify lush green meadow grass & foliage pixels are abundant.
        var greenCount = 0;
        var bluePondCount = 0;
        for (final px in sePix) {
          final r = px & 0xFF;
          final g = (px >>> 8) & 0xFF;
          final b = (px >>> 16) & 0xFF;
          if (g > r + 15 && g > b + 15) greenCount++;
          if (b > r + 35 && b > g) bluePondCount++;
        }
        expect(greenCount, greaterThan(25000), reason: '$roomId green meadow');
        if (roomId == 'park_grounds') {
          expect(
            bluePondCount,
            greaterThan(3000),
            reason: 'park_grounds blue pond water',
          );
          final postOps = scene.resolveDynamicPostOps(seBake, const {
            'time_morning',
          }, 2);
          expect(postOps, isNotEmpty, reason: 'park_grounds water glints');
        }

        final nightBake = scene.bakeFor(TownTimeBlock.night, TownRoomCorner.se);
        final nightPostOps = scene.resolveDynamicPostOps(nightBake, const {
          'time_night',
        }, 0);
        expect(
          nightPostOps,
          isNotEmpty,
          reason: '$roomId night lamp light pool',
        );

        // Verify deterministic 4-corner bakes and 100% hit-testing.
        for (final corner in TownRoomCorner.values) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          for (final ta in bundle.layout.touchAreas) {
            final rect = bake.touchRects[ta.id]!;
            final hit = bake.hitTest(
              rect.x + rect.w * 0.5,
              rect.y + rect.h * 0.5,
              includeDoorways: false,
            );
            expect(hit?.touchAreaId, ta.id, reason: '$roomId $corner ${ta.id}');
          }
          for (final d in room.doorways) {
            final rect = bake.doorwayRects[d.id]!;
            final hit = bake.hitTest(
              rect.x + rect.w * 0.5,
              rect.y + rect.h * 0.5,
              includeDoorways: true,
            );
            expect(hit?.doorwayId, d.id, reason: '$roomId $corner ${d.id}');
          }
        }

        final repeatScene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: room,
          itemsById: content.pack.items,
        );
        final repeatPix = await rasterize3dBakeForTest(
          repeatScene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
          repeatScene,
        );
        expect(_pixelHash(repeatPix), _pixelHash(sePix));
      }
    });
  });
}
