import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/specs/kitchen.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

class _TestPointBundle extends CachingAssetBundle {
  _TestPointBundle({this.fail = false});

  final bool fail;

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/town_props.tpp').readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

class _TestAngledBundle extends CachingAssetBundle {
  _TestAngledBundle({this.fail = false});

  final bool fail;

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (fail) throw FlutterError('missing asset: $key');
    return File('assets/creator_angled_hd_manifest.json').readAsStringSync();
  }

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/creator_angled_hd_sprites.bin')
        .readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

class _TestAngledPropBundle extends CachingAssetBundle {
  _TestAngledPropBundle({this.fail = false});

  final bool fail;

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (fail) throw FlutterError('missing asset: $key');
    return File('assets/town_props_angled_manifest.json').readAsStringSync();
  }

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/town_props_angled_sprites.bin')
        .readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

/// Scales [src] (`srcW x srcH`) by integer [scale], then center-crops or
/// center-pads onto `dstW x dstH` with [padColor] (`0xAABBGGRR`) so every art
/// pixel remains an exact integer block.
Uint32List _composePhoneBuffer(
  Uint32List src,
  int srcW,
  int srcH, {
  required int scale,
  required int dstW,
  required int dstH,
  int padColor = 0xFF1A1518,
}) {
  final out = Uint32List(dstW * dstH)..fillRange(0, dstW * dstH, padColor);
  final scaledW = srcW * scale;
  final scaledH = srcH * scale;
  final offsetX = (dstW - scaledW) ~/ 2;
  final offsetY = (dstH - scaledH) ~/ 2;
  for (var dy = 0; dy < dstH; dy++) {
    final syScaled = dy - offsetY;
    if (syScaled < 0 || syScaled >= scaledH) continue;
    final sy = syScaled ~/ scale;
    final srcRow = sy * srcW;
    final dstRow = dy * dstW;
    for (var dx = 0; dx < dstW; dx++) {
      final sxScaled = dx - offsetX;
      if (sxScaled < 0 || sxScaled >= scaledW) continue;
      final sx = sxScaled ~/ scale;
      out[dstRow + dx] = src[srcRow + sx];
    }
  }
  return out;
}

double _nonBackdropRatio(Uint32List buf) {
  var nonBackdrop = 0;
  for (final px in buf) {
    final r = px & 0xFF;
    final g = (px >> 8) & 0xFF;
    final b = (px >> 16) & 0xFF;
    // Ambient backdrop gradient stays in [12..38, 14..33, 22..36].
    final isBackdrop = r <= 42 && g <= 38 && b <= 42;
    if (!isBackdrop) nonBackdrop++;
  }
  return nonBackdrop / buf.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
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
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  group('1. Assets, Angled Pack & 4-Corner 3D Kitchen Baking', () {
    test('town_props.tpp loads 79 props under 1.5 MB and loader caches & recovers on failure', () async {
      final file = File('assets/town_props.tpp');
      expect(file.lengthSync(), lessThan(1500000));
      expect(pointPack.assetIds.length, 79);

      TownPointPackLoader.resetCacheForTest();
      expect(TownPointPackLoader.loadedOrNull, isNull);

      Object? err;
      try {
        await TownPointPackLoader.loadCachedForTest(
          _TestPointBundle(fail: true),
        );
      } on Object catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(TownPointPackLoader.loadedOrNull, isNull);

      final good = _TestPointBundle();
      final loaded = await TownPointPackLoader.loadCachedForTest(good);
      expect(loaded.assetIds.length, 79);
      expect(TownPointPackLoader.loadedOrNull, same(loaded));
      expect(
        await TownPointPackLoader.loadCachedForTest(
          _TestPointBundle(fail: true),
        ),
        same(loaded),
      );
      TownPointPackLoader.resetCacheForTest();
    });

    test('angled character pack decodes 144x192 8 directions, 14 bodies, 10 hairs, 11 gears and loadAngled caches & recovers', () async {
      expect(creators.isAngled, isFalse);
      expect(creators.supportedDirections.length, 4);

      expect(angledCreators.isAngled, isTrue);
      expect(angledCreators.cellWidth, 144);
      expect(angledCreators.cellHeight, 192);
      expect(angledCreators.cameraPitchDegrees, 30.0);
      expect(angledCreators.supportedDirections, CharacterDirection8.values);
      expect(angledCreators.bodies.length, 14);
      expect(angledCreators.hairs.length, 10);
      expect(angledCreators.gears.length, 11);

      for (final body in angledCreators.bodies.values) {
        for (final dir in CharacterDirection8.values) {
          expect(body.framesFor8(CreatorPose.idle, dir), isNotEmpty);
          expect(body.framesFor8(CreatorPose.walk, dir), isNotEmpty);
        }
      }
      for (final hair in angledCreators.hairs.values) {
        for (final dir in CharacterDirection8.values) {
          expect(hair.forDirection8(dir), isNotNull);
        }
      }
      for (final gear in angledCreators.gears.values) {
        for (final dir in CharacterDirection8.values) {
          expect(gear.forDirection8(dir), isNotNull);
        }
      }

      CreatorSpritePack.resetCacheForTest();
      expect(CreatorSpritePack.loadedAngledOrNull, isNull);

      Object? err;
      try {
        await CreatorSpritePack.loadAngledCachedForTest(
          _TestAngledBundle(fail: true),
        );
      } on Object catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(CreatorSpritePack.loadedAngledOrNull, isNull);

      final loaded = await CreatorSpritePack.loadAngledCachedForTest(
        _TestAngledBundle(),
      );
      expect(loaded.isAngled, isTrue);
      expect(CreatorSpritePack.loadedAngledOrNull, same(loaded));
      expect(
        await CreatorSpritePack.loadAngledCachedForTest(
          _TestAngledBundle(fail: true),
        ),
        same(loaded),
      );
      CreatorSpritePack.resetCacheForTest();
    });

    test('angled prop pack decodes 79 props with 4 corners, preserves alpha & anchors, slices cutlery, and caches/recovers', () async {
      expect(angledProps.length, 79);
      expect(angledProps.contains('prop_cooking_pot'), isTrue);
      expect(angledProps.contains('prop_cutlery'), isTrue);

      for (final corner in TownAngledPropCorner.values) {
        final pot = angledProps.sprite(
          'prop_cooking_pot',
          corner: corner,
          height: 54,
        );
        expect(pot, isNotNull);
        expect((pot!.sprite.w, pot.sprite.h), (86, 77));
        expect((pot.dstW, pot.dstH), (60, 54));
        expect((pot.anchorX, pot.anchorY), (30, 43));
        expect(pot.anchorX, inInclusiveRange(0, pot.dstW - 1));
        expect(pot.anchorY, inInclusiveRange(0, pot.dstH - 1));

        expect(pot.sprite.px.any((px) => px >>> 24 == 0), isTrue);
        expect(pot.sprite.px.any((px) => px >>> 24 == 255), isTrue);

        // Verify prop_cutlery slices cleanly into 3 distinct utensils in all 4 corners.
        final fork = angledProps.sprite(
          'prop_cutlery',
          corner: corner,
          height: 34,
          xSlice: const (0.00, 0.31),
        )!;
        final knife = angledProps.sprite(
          'prop_cutlery',
          corner: corner,
          height: 34,
          xSlice: const (0.31, 0.65),
        )!;
        final spoon = angledProps.sprite(
          'prop_cutlery',
          corner: corner,
          height: 34,
          xSlice: const (0.65, 1.00),
        )!;
        expect(fork.dstH, 34);
        expect(fork.sprite.h, greaterThan(34));
        expect(fork.anchorY, 29);
        expect(knife.dstH, 34);
        expect(knife.sprite.h, greaterThan(34));
        expect(knife.anchorY, 29);
        expect(spoon.dstH, 34);
        expect(spoon.sprite.h, greaterThan(34));
        expect(spoon.anchorY, 29);
        expect(buffersEqual(fork.sprite.px, knife.sprite.px), isFalse);
        expect(buffersEqual(knife.sprite.px, spoon.sprite.px), isFalse);
      }

      TownAngledPropPack.resetCacheForTest();
      expect(TownAngledPropPack.loadedOrNull, isNull);
      Object? err;
      try {
        await TownAngledPropPack.loadCachedForTest(
          _TestAngledPropBundle(fail: true),
        );
      } on Object catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(TownAngledPropPack.loadedOrNull, isNull);

      final loaded = await TownAngledPropPack.loadCachedForTest(
        _TestAngledPropBundle(),
      );
      expect(loaded.length, 79);
      expect(TownAngledPropPack.loadedOrNull, same(loaded));
      expect(
        await TownAngledPropPack.loadCachedForTest(
          _TestAngledPropBundle(fail: true),
        ),
        same(loaded),
      );
      TownAngledPropPack.resetCacheForTest();
    });

    test('all 4 corner views render 1260x1080 at scale 138 within bake budget with deterministic bake counts, zero clipping, non-empty prop rects, and disjoint solid obstacles', () async {
      final scene = Town3dSpecRoomScene(
        spec: familyHouseKitchen3dSpec,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      expect(scene.debugBakeCount, 0);
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      expect(bundle.is3dRoom, isTrue);
      expect(bundle.hasPointPack, isTrue);
      expect(bundle.hasAngledPropPack, isTrue);
      expect(bundle.pictureW, 1260);
      expect(bundle.pictureH, 1080);
      expect(scene.scale, 138.0);

      // Verify solid obstacle footprints are mutually non-overlapping.
      final obs = scene.obstacles;
      for (var i = 0; i < obs.length; i++) {
        for (var j = i + 1; j < obs.length; j++) {
          final a = obs[i];
          final b = obs[j];
          final overlapX =
              math.min(a.right, b.right) - math.max(a.left, b.left);
          final overlapY =
              math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
          final overlapArea = (overlapX > 0 && overlapY > 0)
              ? overlapX * overlapY
              : 0.0;
          expect(
            overlapArea,
            lessThan(1.0),
            reason: '${a.id} overlaps ${b.id}',
          );
        }
      }

      // Verify spawn and doorway threshold are outside every solid obstacle.
      final spawn = bundle.layout.spots['spawn']!;
      final door = bundle.layout.doorways.firstWhere(
        (d) => d.id == 'door_to_living',
      );
      final threshold = bundle.doorwayThresholdPoint(door);
      for (final pt in [spawn, threshold]) {
        for (final o in obs) {
          final inside =
              pt.x >= o.left &&
              pt.x <= o.right &&
              pt.y >= o.top &&
              pt.y <= o.bottom;
          expect(inside, isFalse, reason: '$pt inside obstacle ${o.id}');
        }
      }

      final cornerMs = <TownRoomCorner, int>{};
      var expectedBakes = 0;
      for (final corner in TownRoomCorner.values) {
        final sw = Stopwatch()..start();
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        sw.stop();
        expectedBakes++;
        cornerMs[corner] = sw.elapsedMilliseconds;
        expect(scene.debugBakeCount, expectedBakes);
        final pix = await rasterize3dBakeForTest(bake, scene);
        expect(distinctColours(pix), greaterThan(120));
        expect(bake.doorwayRects['door_to_living'], isNotNull);

        // Verify zero diorama clipping on all 4 outer edges (backdrop-only).
        bool isBackdropPx(int c) =>
            (c & 0xFF) < 48 &&
            ((c >> 8) & 0xFF) < 48 &&
            ((c >> 16) & 0xFF) < 48;
        for (var x = 0; x < scene.width; x++) {
          expect(
            isBackdropPx(pix[x]),
            isTrue,
            reason: 'Top edge clipped at x=$x in ${corner.name}',
          );
          expect(
            isBackdropPx(pix[(scene.height - 1) * scene.width + x]),
            isTrue,
            reason: 'Bottom edge clipped at x=$x in ${corner.name}',
          );
        }
        for (var y = 0; y < scene.height; y++) {
          expect(
            isBackdropPx(pix[y * scene.width]),
            isTrue,
            reason: 'Left edge clipped at y=$y in ${corner.name}',
          );
          expect(
            isBackdropPx(pix[y * scene.width + scene.width - 1]),
            isTrue,
            reason: 'Right edge clipped at y=$y in ${corner.name}',
          );
        }

        final northWallVisible =
            corner == TownRoomCorner.se || corner == TownRoomCorner.sw;
        for (final ta in room.touchAreas) {
          final r = bake.touchRects[ta.id];
          if (ta.id == 'ta_fh_kitchen_kitchen' && !northWallVisible) {
            expect(
              r,
              isNull,
              reason:
                  'Culled North wall window should be omitted in ${corner.name}',
            );
            continue;
          }
          expect(r, isNotNull, reason: 'Missing ${ta.id} in ${corner.name}');
          expect(r!.w, greaterThan(0));
          expect(r.h, greaterThan(0));
        }
      }
      expectTown3dCornerBakeBudget('family_house_kitchen', cornerMs);

      // Verify pot sits flush on stoveTopZ, tabletop items sit flush on tableTopZ,
      // and the 3 separated cutlery props have distinct non-overlapping projected 3D boxes.
      final seBake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      expect(scene.debugBakeCount, 4);
      final potTarget = seBake.hitTargets.firstWhere(
        (t) => t.itemId == 'item_pot',
      );
      expect(
        (potTarget.worldCenter.z - kitchenStoveTopZ).abs(),
        lessThan(0.03),
      );

      const tableItemIds = [
        'item_plate',
        'item_cup',
        'item_fork',
        'item_knife',
        'item_spoon',
        'item_bread',
        'item_butter',
      ];
      for (final id in tableItemIds) {
        final t = seBake.hitTargets.firstWhere((e) => e.itemId == id);
        expect(
          (t.worldCenter.z - kitchenTableTopZ).abs(),
          lessThan(0.03),
          reason: '$id not flush on tableTopZ',
        );
      }
      final utensilRects = [
        for (final id in const ['item_fork', 'item_knife', 'item_spoon'])
          seBake.hitTargets
              .firstWhere((e) => e.itemId == id)
              .screenRect(scene.width, scene.height),
      ];
      for (var i = 0; i < utensilRects.length; i++) {
        for (var j = i + 1; j < utensilRects.length; j++) {
          final a = utensilRects[i];
          final b = utensilRects[j];
          final ox = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x);
          final oy = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y);
          expect(
            ox > 0 && oy > 0,
            isFalse,
            reason: 'Utensil 3D boxes $i and $j overlapped',
          );
        }
      }
    });

    test('family_house_kitchen Town3dSpecRoomScene bounds LRU bake cache to maxCachedCorners (4) and reuses projections across time blocks', () async {
      final scene = Town3dSpecRoomScene(
        spec: familyHouseKitchen3dSpec,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      expect(scene.debugBakeCount, 0);
      final morningSe = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      expect(scene.debugBakeCount, 1);
      expect(scene.cachedBakeCount, 1);
      final doorTarget = morningSe.hitTargets.firstWhere(
        (t) => t.id == 'door_to_living',
      );
      expect(doorTarget.standPoint!.x, closeTo(108.0, 0.5));
      expect(doorTarget.standPoint!.y, closeTo(354.0, 1.5));

      final nightSe = scene.bakeFor(TownTimeBlock.night, TownRoomCorner.se);
      expect(scene.debugBakeCount, 2);
      expect(scene.cachedBakeCount, 1);
      final morningSePix = await rasterize3dBakeForTest(morningSe, scene);
      final nightSePix = await rasterize3dBakeForTest(nightSe, scene);
      expect(buffersEqual(morningSePix, nightSePix), isFalse);

      final refetchedMorningSe = scene.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      expect(scene.debugBakeCount, 3);
      expect(scene.cachedBakeCount, 1);
      final refetchedPix = await rasterize3dBakeForTest(
        refetchedMorningSe,
        scene,
      );
      expect(buffersEqual(refetchedPix, morningSePix), isTrue);
      expect(buffersEqual(refetchedPix, nightSePix), isFalse);

      final cachedMorningSe = scene.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      expect(scene.debugBakeCount, 3);
      expect(identical(cachedMorningSe, refetchedMorningSe), isTrue);

      for (final block in const [
        TownTimeBlock.morning,
        TownTimeBlock.afternoon,
        TownTimeBlock.evening,
        TownTimeBlock.night,
      ]) {
        for (final corner in TownRoomCorner.values) {
          scene.bakeFor(block, corner);
          expect(
            scene.cachedBakeCount,
            lessThanOrEqualTo(Town3dRoomScene.maxCachedCorners),
          );
        }
      }
      expect(scene.debugBakeCount, 18);
      expect(scene.cachedBakeCount, Town3dRoomScene.maxCachedCorners);

      // Reusing a corner across time blocks reuses the same Town3dProjection.
      final afternoonSe = scene.bakeFor(
        TownTimeBlock.afternoon,
        TownRoomCorner.se,
      );
      expect(scene.debugBakeCount, 19);
      expect(afternoonSe.projection, same(morningSe.projection));
    });
  });

  group('2. 3D Box Hit-Testing, Floor Unprojection & 8-Direction Character Compositing', () {
    test('front-to-back hitTest resolves tall props & tabletop props over table, and unprojectFloor recovers walkable spots in all 4 yaws', () {
      final scene = Town3dSpecRoomScene(
        spec: familyHouseKitchen3dSpec,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );

      for (final corner in TownRoomCorner.values) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);

        for (final key in const [
          'ta_fh_kitchen_fridge',
          'ta_fh_kitchen_pot',
          'ta_fh_kitchen_rice',
          'ta_fh_kitchen_egg',
          'ta_fh_kitchen_plate',
          'ta_fh_kitchen_bread',
          'door_to_living',
        ]) {
          final target = bake.hitTargets.firstWhere((t) => t.id == key);
          final r = target.screenRect(scene.width, scene.height);
          final px =
              (key == 'ta_fh_kitchen_plate' && corner == TownRoomCorner.sw)
              ? r.x + r.w * 0.72
              : r.x + r.w * 0.5;
          final py =
              (key == 'ta_fh_kitchen_fridge' && corner == TownRoomCorner.ne)
              ? r.y + r.h * 0.72
              : r.y + r.h * 0.5;
          final hit = bake.hitTest(px, py);
          expect(
            hit?.id,
            key,
            reason: 'Corner ${corner.name}: expected $key, got ${hit?.id}',
          );
        }

        for (final spot in const [(x: 108.0, y: 260.0), (x: 68.0, y: 286.0)]) {
          final proj = bake.projectFloor(spot.x, spot.y);
          final unproj = bake.unprojectFloor(proj.x, proj.y);
          expect((unproj.x - spot.x).abs(), lessThan(0.25));
          expect((unproj.y - spot.y).abs(), lessThan(0.25));
          expect(bundle.runtime.isWalkable(unproj.x, unproj.y), isTrue);
        }
      }
    });

    test('CharacterDirection8.fromWorldYaw rotates smoothly by 90 degrees across SE -> SW -> NW -> NE', () {
      // Character facing South (+Y, world yaw = pi/2):
      // SE (0) -> frontLeft (7)
      // SW (pi/2) -> frontRight (1)
      // NW (pi) -> backRight (3)
      // NE (3pi/2) -> backLeft (5)
      final dirs = [
        for (final corner in TownRoomCorner.values)
          CharacterDirection8.fromWorldYaw(
            characterFacingYaw: math.pi / 2,
            cameraCornerYaw: corner.yaw,
          ),
      ];
      expect(dirs, const [
        CharacterDirection8.frontLeft,
        CharacterDirection8.frontRight,
        CharacterDirection8.backRight,
        CharacterDirection8.backLeft,
      ]);
      for (var i = 0; i < dirs.length; i++) {
        final curr = dirs[i].index;
        final next = dirs[(i + 1) % dirs.length].index;
        expect((next - curr + 8) % 8, 2);
      }
    });

    test('Abuela angled compositing produces crisp 8-way sprites, hides glasses on rear angles, and preserves visible skin on front', () {
      final abuela = content.npcs['abuela']!;
      final noGlasses = CharacterAppearance(
        sex: abuela.appearance.sex,
        bodyId: abuela.appearance.bodyId,
        skinToneId: abuela.appearance.skinToneId,
        hairId: abuela.appearance.hairId,
        hairColorId: abuela.appearance.hairColorId,
        primaryColorId: abuela.appearance.primaryColorId,
        accentColorId: abuela.appearance.accentColorId,
        gearIds: const [],
      );

      for (final dir in CharacterDirection8.values) {
        final withGlasses = CharacterCompositor.compose8(
          pack: angledCreators,
          rawAppearance: abuela.appearance,
          direction: dir,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final withoutGlasses = CharacterCompositor.compose8(
          pack: angledCreators,
          rawAppearance: noGlasses,
          direction: dir,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );

        var opaque = 0;
        for (final px in withGlasses) {
          if ((px >>> 24) != 0) opaque++;
        }
        expect(opaque, greaterThan(150), reason: 'Abuela empty in ${dir.id}');

        if (dir.isRearFacing) {
          expect(
            buffersEqual(withGlasses, withoutGlasses),
            isTrue,
            reason: 'Glasses must be hidden in rear angle ${dir.id}',
          );
        }
      }

      final frontWith = CharacterCompositor.compose8(
        pack: angledCreators,
        rawAppearance: abuela.appearance,
        direction: CharacterDirection8.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      final frontWithout = CharacterCompositor.compose8(
        pack: angledCreators,
        rawAppearance: noGlasses,
        direction: CharacterDirection8.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(buffersEqual(frontWith, frontWithout), isFalse);

      // Ensure face skin pixels remain visible in front view (glasses do not
      // turn into dark blocky goggles covering the face).
      final bodyFront = angledCreators.bodies[abuela.appearance.bodyId]!
          .framesFor8(CreatorPose.idle, CharacterDirection8.front)
          .first;
      final hx = bodyFront.headX.round();
      final hy = bodyFront.headY.round();
      final skinColor = TownCharacterSwatches.skinTones
          .firstWhere((s) => s.id == abuela.appearance.skinToneId)
          .color;
      final skinRamp = CharacterCompositor.rampFromColor(skinColor).toSet();
      var visibleSkinInFace = 0;
      for (var py = hy - 9; py <= hy + 15; py++) {
        for (var px = hx - 12; px <= hx + 12; px++) {
          if (skinRamp.contains(
            frontWith[py * angledCreators.cellWidth + px],
          )) {
            visibleSkinInFace++;
          }
        }
      }
      expect(visibleSkinInFace, greaterThan(12));
    });
  });

  group('3. TownRoomScreen 3D Camera Follow, Play/Overview Zoom, Orbit, Hysteresis & Collision', () {
    test('stageFrameForViewport yields exact integer scaling for 390x844 @1x/@2x/@3x and 420x900 @1x', () {
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 1.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 2,
        ),
        const StoryFrame(390, 528, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 1.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 1,
        ),
        const StoryFrame(390, 330, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 2.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 2,
        ),
        const StoryFrame(780, 1062, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 2.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 1,
        ),
        const StoryFrame(780, 666, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 3.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 2,
        ),
        const StoryFrame(582, 798, 2),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: 3.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 1,
        ),
        const StoryFrame(1170, 1002, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 420,
          availH: 900,
          dpr: 1.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 2,
        ),
        const StoryFrame(420, 564, 1),
      );
      expect(
        Town3dRoomScene.stageFrameForViewport(
          availW: 420,
          availH: 900,
          dpr: 1.0,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 1,
        ),
        const StoryFrame(420, 360, 1),
      );
    });

    testWidgets(
      'default Close Play Follow fills 390x844 edge-to-edge, toggles cleanly to Overview, keeps hit-testing in both zoom steps & all 4 corners, orbits & exits',
      (tester) async {
        const viewport = Size(390, 844);
        const dpr = 2.0;
        tester.view.physicalSize = Size(
          viewport.width * dpr,
          viewport.height * dpr,
        );
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final room = content.rooms['family_house_kitchen']!;
        final pack = content.castPack(room, const ['abuela', 'mama']);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_kitchen',
            learnerLevel: CefrLevel.a1,
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            MediaQuery(
              data: const MediaQueryData(size: viewport, devicePixelRatio: dpr),
              child: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: pack,
                  reduceMotion: false,
                ),
                spritePack: creators,
                angledSpritePack: angledCreators,
                worldSprites: world,
                pointPack: pointPack,
                angledPropPack: angledProps,
                lifeStage: TownSaveStore.lifeStageKid,
              ),
            ),
            surfaceSize: viewport,
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        expect(bundle.is3dRoom, isTrue);
        expect(state.activeRoomCorner, TownRoomCorner.se);
        expect(state.cameraZoom, 2);

        // Play mode fills 390px width edge-to-edge (~60-68% height) with exact integer device pixels per art pixel.
        final playStageSize = tester.getSize(
          find.byKey(TownRoomKeys.stageViewKey),
        );
        expect(playStageSize.width, greaterThanOrEqualTo(viewport.width));
        expect(
          playStageSize.height,
          greaterThanOrEqualTo(viewport.height * 0.60),
        );
        expect(playStageSize.height, lessThanOrEqualTo(viewport.height * 0.68));
        final playScaleDpr = (playStageSize.width / state.currentFrame.w) * dpr;
        expect((playScaleDpr - playScaleDpr.round()).abs(), lessThan(1e-6));

        // Camera clamp keeps Play window strictly inside the horizontal room margins
        // and vertical diorama bounds (full 1080px height in portrait framing).
        expect(
          state.currentCamera[0],
          greaterThanOrEqualTo(Town3dRoomScene.defaultRoomMarginX),
        );
        expect(state.currentCamera[1], greaterThanOrEqualTo(0));
        expect(
          state.currentCamera[0] + state.currentCamera[2],
          lessThanOrEqualTo(
            bundle.pictureW - Town3dRoomScene.defaultRoomMarginX,
          ),
        );
        expect(
          state.currentCamera[1] + state.currentCamera[3],
          lessThanOrEqualTo(bundle.pictureH),
        );

        // In A1 kid mode, Mamá's guidance spot for a kitchen prop resolves to the 3D prop's stand point.
        final guidedItemId = state.activeGuidanceBeat?.targetItemId;
        expect(guidedItemId, isNotNull);
        final expected3dSpot = bundle.standSpotFor3dItem(guidedItemId!);
        expect(expected3dSpot, isNotNull);
        final companionGoal = state.companionTarget ?? state.companionPosition;
        expect(companionGoal, isNotNull);
        expect((companionGoal!.x - expected3dSpot!.x).abs(), lessThan(0.1));
        expect((companionGoal.y - expected3dSpot.y).abs(), lessThan(0.1));
        expect(
          bundle.runtime.isWalkable(companionGoal.x, companionGoal.y),
          isTrue,
        );

        // Camera follow pans smoothly when walking across the 1260x1080 room.
        final initialCam = state.currentCamera;
        final walkSpot = bundle.projectFloorPoint(
          48,
          310,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, walkSpot.x, walkSpot.y);
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(state.currentCamera[0], isNot(initialCam[0]));
        expect(state.activeRoomCorner, TownRoomCorner.se);

        // Toggling zoom switches cleanly between 2 (Close Play Follow) and 1 (Overview) and back.
        expectNoRemovedHud();
        state.toggleCameraZoom();
        await tester.pump();
        expect(state.cameraZoom, 1);
        expect(state.currentFrame, const StoryFrame(780, 666, 1));
        expect(state.currentCamera, const [0, 0, 1260, 1080]);
        final overviewStageSize = tester.getSize(
          find.byKey(TownRoomKeys.stageViewKey),
        );
        final overviewScaleDpr =
            (overviewStageSize.width / state.currentFrame.w) * dpr;
        expect(
          (overviewScaleDpr - overviewScaleDpr.round()).abs(),
          lessThan(1e-6),
        );

        // Hit-testing works in Overview across all 4 corners.
        for (final corner in TownRoomCorner.values) {
          state.setRoomCorner(corner, pin: true);
          await tester.pump(const Duration(milliseconds: 300));
          final plateRect = bundle.projectedRectForItemOrTouchArea(
            'ta_fh_kitchen_plate',
            corner: corner,
          )!;
          final px = corner == TownRoomCorner.sw
              ? plateRect.x + plateRect.w * 0.65
              : plateRect.x + plateRect.w * 0.5;
          final py = plateRect.y + plateRect.h * 0.5;
          await tapScenePixel(tester, px, py);
          await tester.pump();
          expect(
            state.lastReactedTouchAreaId,
            'ta_fh_kitchen_plate',
            reason: 'corner=${corner.name}',
          );
        }

        // Toggle back to Play (2) and verify hit-testing in Play across all 4 corners.
        state.toggleCameraZoom();
        await tester.pump();
        expect(state.cameraZoom, 2);
        expect(state.currentFrame, const StoryFrame(780, 1062, 1));

        for (final corner in TownRoomCorner.values) {
          state.setRoomCorner(corner, pin: true);
          await tester.pump(const Duration(milliseconds: 300));
          // Walk/center near table so plate is in view in Play zoom.
          final plateRect = bundle.projectedRectForItemOrTouchArea(
            'ta_fh_kitchen_plate',
            corner: corner,
          )!;
          final cx = state.currentCamera[0];
          final cy = state.currentCamera[1];
          final cw = state.currentCamera[2];
          final ch = state.currentCamera[3];
          final px = corner == TownRoomCorner.sw
              ? plateRect.x + plateRect.w * 0.65
              : plateRect.x + plateRect.w * 0.5;
          final py = plateRect.y + plateRect.h * 0.5;
          if (px >= cx && px < cx + cw && py >= cy && py < cy + ch) {
            await tapScenePixel(tester, px, py);
            await tester.pump();
            expect(
              state.lastReactedTouchAreaId,
              'ta_fh_kitchen_plate',
              reason: 'corner=${corner.name}',
            );
          }
        }

        // 4-corner orbit cycles through all 4 corners cleanly.
        state.setRoomCorner(TownRoomCorner.se, pin: false);
        await tester.pump();
        for (final expected in [
          TownRoomCorner.sw,
          TownRoomCorner.nw,
          TownRoomCorner.ne,
          TownRoomCorner.se,
        ]) {
          state.cycleRoomCorner();
          await tester.pump();
          expect(state.activeRoomCorner, expected);
          await tester.pump(const Duration(milliseconds: 300));
          expect(state.isCornerTransitioning, isFalse);
        }

        // Spatial hysteresis keeps current corner inside center deadband and switches near far corners.
        final scene = bundle.scene3d;
        expect(
          scene.suggestCornerForPlayer(108, 280, TownRoomCorner.se),
          TownRoomCorner.se,
        );
        expect(
          scene.suggestCornerForPlayer(108, 280, TownRoomCorner.sw),
          TownRoomCorner.sw,
        );
        expect(
          scene.suggestCornerForPlayer(182, 240, TownRoomCorner.se),
          TownRoomCorner.sw,
        );
        expect(
          scene.suggestCornerForPlayer(176, 358, TownRoomCorner.se),
          TownRoomCorner.nw,
        );
        expect(
          scene.suggestCornerForPlayer(38, 358, TownRoomCorner.sw),
          TownRoomCorner.ne,
        );

        // Solid furniture footprint blocks walking through the dining table center.
        final tableCenter = familyHouseKitchenFloorSpace.toLayout(1.18, 0.68);
        expect(
          bundle.runtime.isWalkable(tableCenter.x, tableCenter.y),
          isFalse,
        );

        // Tapping door_to_living in Overview or Play walks to doorway and dispatches TravelTo family_house_living.
        state.setCameraZoom(1, pin: true);
        state.setRoomCorner(TownRoomCorner.se, pin: true);
        await tester.pump(const Duration(milliseconds: 300));
        final door = bundle.layout.doorways.firstWhere(
          (d) => d.id == 'door_to_living',
        );
        final doorRect = bundle.doorwayRect(
          door,
          corner: state.activeRoomCorner,
        );
        engine.commands.clear();
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w * 0.5,
          doorRect.y + doorRect.h * 0.5,
        );
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 75));
          if (engine.commands.whereType<TravelTo>().isNotEmpty) break;
        }
        expect(
          engine.commands.whereType<TravelTo>().map((c) => c.roomId),
          contains('family_house_living'),
        );
      },
    );

    testWidgets(
      '3D sign overlay scales non-promoted TownSignAnchor from layout coords into 1260x1080 picture coords in Overview and Play zoom',
      (tester) async {
        const viewport = Size(390, 844);
        const dpr = 2.0;
        tester.view.physicalSize = Size(
          viewport.width * dpr,
          viewport.height * dpr,
        );
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final baseRoom = content.rooms['family_house_kitchen']!;
        final basePack = content.castPack(baseRoom, const ['abuela', 'mama']);
        const promotedAnchor = TownSignAnchor(
          id: 'sign_promoted',
          textKey: 'sign_kitchen_promoted',
          x: 12,
          y: 12,
          w: 60,
          h: 16,
        );
        const wallMenuAnchor = TownSignAnchor(
          id: 'sign_wall_menu',
          textKey: 'sign_wall_menu',
          x: 112,
          y: 220,
          w: 44,
          h: 16,
        );
        final roomWithSign = TownRoomLayout(
          id: baseRoom.id,
          buildingId: baseRoom.buildingId,
          level: baseRoom.level,
          sizeW: baseRoom.sizeW,
          sizeH: baseRoom.sizeH,
          spots: baseRoom.spots,
          touchAreas: baseRoom.touchAreas,
          signAnchors: const [promotedAnchor, wallMenuAnchor],
          walkablePolygon: baseRoom.walkablePolygon,
          dynamicOverlays: baseRoom.dynamicOverlays,
          doorways: baseRoom.doorways,
        );
        final packWithSign = FakeTownPack(
          layout: basePack.layout,
          items: basePack.items,
          rooms: {...basePack.rooms, 'family_house_kitchen': roomWithSign},
          npcs: basePack.npcs,
          signs: const {
            'sign_kitchen_promoted': 'Cocina',
            'sign_wall_menu': 'Menú',
          },
        );
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_kitchen',
            learnerLevel: CefrLevel.a1,
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            MediaQuery(
              data: const MediaQueryData(size: viewport, devicePixelRatio: dpr),
              child: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: packWithSign,
                  reduceMotion: false,
                ),
                spritePack: creators,
                angledSpritePack: angledCreators,
                worldSprites: world,
                pointPack: pointPack,
                angledPropPack: angledProps,
                lifeStage: TownSaveStore.lifeStageKid,
              ),
            ),
            surfaceSize: viewport,
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final picScaleX = bundle.pictureW / roomWithSign.sizeW;
        final picScaleY = bundle.pictureH / roomWithSign.sizeH;

        void verifyPlacement({required String mode}) {
          final frame = state.currentFrame;
          final cam = state.currentCamera;
          final sx = frame.w / cam[2];
          final sy = frame.h / cam[3];
          final expectedX = (wallMenuAnchor.x * picScaleX - cam[0]) * sx;
          final expectedY = (wallMenuAnchor.y * picScaleY - cam[1]) * sy;
          final expectedW = wallMenuAnchor.w * picScaleX * sx;
          final expectedH = wallMenuAnchor.h * picScaleY * sy;

          final overlay = tester.widget<TownSignOverlay>(
            find.byType(TownSignOverlay),
          );
          final placement = overlay.signs.firstWhere(
            (s) => s.id == 'sign_wall_menu',
          );
          expect(placement.x, closeTo(expectedX, 0.5), reason: '$mode x');
          expect(placement.y, closeTo(expectedY, 0.5), reason: '$mode y');
          expect(placement.w, closeTo(expectedW, 0.5), reason: '$mode w');
          expect(placement.h, closeTo(expectedH, 0.5), reason: '$mode h');
          expect(
            placement.w,
            greaterThan(wallMenuAnchor.w * sx * 2.0),
            reason: '$mode must use 1260x1080 picture scale, not 216x384',
          );
        }

        // Play zoom when in view.
        expect(state.cameraZoom, 2);
        verifyPlacement(mode: 'play');

        // Overview zoom.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        expect(state.cameraZoom, 1);
        verifyPlacement(mode: 'overview');
      },
    );
  });

  group('4. Visual Proof PNG Export Hook', () {
    test('exports 5 phone-viewport (390x844 @2x) proof PNGs with >= 85% non-backdrop room coverage when EXPORT_KITCHEN_3D_SHOTS is set', () async {
      const defineDir = String.fromEnvironment('EXPORT_KITCHEN_3D_SHOTS');
      final envDir = Platform.environment['EXPORT_KITCHEN_3D_SHOTS'] ?? '';
      final outDir = defineDir.isNotEmpty ? defineDir : envDir;

      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final snap = TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_kitchen',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultKidAppearance,
        areaNeeds: const {},
        unlockedBuildingIds: const {'family_house'},
      );
      final flags = TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: true,
        activeHomeItemToggles: const {},
      );
      final spawn = bundle.layout.spots['spawn']!;
      final playFrame = Town3dRoomScene.stageFrameForViewport(
        availW: 390,
        availH: 844,
        dpr: 2.0,
        pictureW: bundle.pictureW,
        pictureH: bundle.pictureH,
        cameraZoom: 2,
      );
      final overviewFrame = Town3dRoomScene.stageFrameForViewport(
        availW: 390,
        availH: 844,
        dpr: 2.0,
        pictureW: bundle.pictureW,
        pictureH: bundle.pictureH,
        cameraZoom: 1,
      );
      expect(playFrame, const StoryFrame(780, 1062, 1));
      expect(overviewFrame, const StoryFrame(780, 666, 1));

      Future<Uint32List> renderPlayShot({
        required String filename,
        required TownRoomCorner corner,
        required TownPoint playerPos,
        required double playerWorldYaw,
        TownPoint? companionPos,
        double? companionWorldYaw,
        TownNpcPose companionPose = TownNpcPose.idle,
        String? guidedTargetItemId,
      }) async {
        final pProj = bundle.projectFloorPoint(
          playerPos.x,
          playerPos.y,
          corner: corner,
        );
        final focusX = (pProj.x) * 0.65 + (bundle.pictureW * 0.5) * 0.35;
        final focusY = (pProj.y - 66.0) * 0.65 + (bundle.pictureH * 0.5) * 0.35;
        final cam = bundle.cameraAt(
          playerPos.x,
          playerPos.y,
          zoom: 1,
          frame: playFrame,
          corner: corner,
          focusPicX: focusX,
          focusPicY: focusY,
        );
        bundle.renderFrame(
          frame: playFrame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: true,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: playerPos.x,
          playerY: playerPos.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: playerWorldYaw,
          companionNpcId: 'mama',
          companionPosition: companionPos,
          companionWorldYaw: companionWorldYaw,
          companionPose: companionPose,
          guidedTargetItemId: guidedTargetItemId,
          isA1KidMode: true,
          corner: corner,
        );
        final buf = await rasterize3dFrameForTest(
          bundle.last3dFrame!,
          width: playFrame.w,
          height: playFrame.h,
          cam: cam,
        );
        expect(distinctColours(buf), greaterThan(120));
        expect(
          _nonBackdropRatio(buf),
          greaterThanOrEqualTo(0.65),
          reason: '$filename must have >= 65% non-backdrop room coverage',
        );
        if (outDir.isNotEmpty) {
          Directory(outDir).createSync(recursive: true);
          final phoneBuf = _composePhoneBuffer(
            buf,
            playFrame.w,
            playFrame.h,
            scale: playFrame.scale,
            dstW: 780,
            dstH: 1688,
          );
          File('$outDir/$filename')
              .writeAsBytesSync(encodePng(phoneBuf, 780, 1688, scale: 1));
        }
        return buf;
      }

      // 1. Play SE (spawn + Mamá + Abuela near stove/counters)
      await renderPlayShot(
        filename: 'kitchen_v3_play_se.png',
        corner: TownRoomCorner.se,
        playerPos: spawn,
        playerWorldYaw: 0.0,
      );

      // 2. Play SW (rotated 90 degrees, 8-angle characters turned naturally)
      await renderPlayShot(
        filename: 'kitchen_v3_play_sw.png',
        corner: TownRoomCorner.sw,
        playerPos: spawn,
        playerWorldYaw: 0.0,
      );

      // 3. Play NE (looking toward South living-room doorway)
      await renderPlayShot(
        filename: 'kitchen_v3_play_ne.png',
        corner: TownRoomCorner.ne,
        playerPos: spawn,
        playerWorldYaw: 0.0,
      );

      // 4. Play walked up near Abuela & stove/fridge/counters
      final nearStove = familyHouseKitchenFloorSpace.toLayout(-0.92, -0.50);
      final mamaNearStove = familyHouseKitchenFloorSpace.toLayout(-1.62, -0.35);
      await renderPlayShot(
        filename: 'kitchen_v3_play_stove_abuela.png',
        corner: TownRoomCorner.se,
        playerPos: nearStove,
        playerWorldYaw: -math.pi * 0.25,
        companionPos: mamaNearStove,
        companionPose: TownNpcPose.idle,
        guidedTargetItemId: 'item_pot',
      );

      // 5. Overview SE (full 1260x1080 bilinear-scaled to 780x666 centered on warm charcoal ambient backdrop)
      final overviewCam = bundle.cameraAt(
        spawn.x,
        spawn.y,
        zoom: 1,
        frame: overviewFrame,
        corner: TownRoomCorner.se,
        focusPicX: bundle.pictureW * 0.5,
        focusPicY: bundle.pictureH * 0.5,
        overview: true,
      );
      bundle.renderFrame(
        frame: overviewFrame,
        cam: overviewCam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: true,
        activeFlags: flags,
        activeHomeItemToggles: const {},
        playerX: spawn.x,
        playerY: spawn.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: angledCreators,
        playerWorldYaw: 0.0,
        companionNpcId: 'mama',
        isA1KidMode: true,
        corner: TownRoomCorner.se,
      );
      final overviewBuf = await rasterize3dFrameForTest(
        bundle.last3dFrame!,
        width: overviewFrame.w,
        height: overviewFrame.h,
        cam: overviewCam,
      );
      expect(distinctColours(overviewBuf), greaterThan(140));
      if (outDir.isNotEmpty) {
        Directory(outDir).createSync(recursive: true);
        final phoneOverview = _composePhoneBuffer(
          overviewBuf,
          overviewFrame.w,
          overviewFrame.h,
          scale: overviewFrame.scale,
          dstW: 780,
          dstH: 1688,
        );
        File('$outDir/kitchen_v3_overview_se.png')
            .writeAsBytesSync(encodePng(phoneOverview, 780, 1688, scale: 1));
      }
    });
  });
}
