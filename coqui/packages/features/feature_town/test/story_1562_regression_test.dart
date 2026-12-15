import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_npc_layout.dart';
import 'package:feature_town/src/town_room_art.dart'
    show TownNpcPose, TownRoomArchetype;
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

bool _opsOverlapScreen(Town3dDrawOp a, Town3dDrawOp b) =>
    a.minSx < b.maxSx &&
    a.maxSx > b.minSx &&
    a.minSy < b.maxSy &&
    a.maxSy > b.minSy;

bool _pointInQuad(Offset p, List<Offset> q) {
  var sign = 0.0;
  for (var i = 0; i < q.length; i++) {
    final a = q[i];
    final b = q[(i + 1) % q.length];
    final cross = (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
    if (cross.abs() < 1e-6) continue;
    if (sign == 0.0) {
      sign = cross;
    } else if (cross * sign < 0) {
      return false;
    }
  }
  return true;
}

bool _boxQuadsHitRect(Town3dBoxOp box, Rect rect) {
  final quads = [?box.topQuad, ?box.sideAQuad, ?box.sideBQuad];
  final core = Rect.fromCenter(
    center: rect.center,
    width: rect.width * 0.5,
    height: rect.height * 0.5,
  );
  for (var iy = 0; iy <= 2; iy++) {
    final py = core.top + core.height * (iy / 2);
    for (var ix = 0; ix <= 2; ix++) {
      final px = core.left + core.width * (ix / 2);
      final pt = Offset(px, py);
      for (final q in quads) {
        if (_pointInQuad(pt, q)) return true;
      }
    }
  }
  return false;
}

bool _at(double value, double expected) => (value - expected).abs() < 0.005;

int _diffPixelsInRect(
  Uint32List a,
  Uint32List b,
  int width,
  int height, {
  required int x0,
  required int y0,
  required int x1,
  required int y1,
}) {
  final minX = x0.clamp(0, width);
  final maxX = x1.clamp(0, width);
  final minY = y0.clamp(0, height);
  final maxY = y1.clamp(0, height);
  var diff = 0;
  for (var y = minY; y < maxY; y++) {
    final rowOff = y * width;
    for (var x = minX; x < maxX; x++) {
      if (a[rowOff + x] != b[rowOff + x]) diff++;
    }
  }
  return diff;
}

FakeTownPack _loadPackWithLanguage(String langCode, Language language) {
  final content = TownShotContent.load(langCode);
  final dir = '${repoRoot().path}/content/town/$langCode';
  final signsFile = File('$dir/signs.json');
  final signs = <String, String>{};
  if (signsFile.existsSync()) {
    final raw =
        jsonDecode(signsFile.readAsStringSync()) as Map<String, dynamic>;
    for (final e in raw.entries) {
      if (e.value is String) signs[e.key] = e.value as String;
    }
  }
  return FakeTownPack(
    language: language,
    layout: content.pack.layout,
    items: content.pack.items,
    rooms: content.pack.rooms,
    npcs: content.npcs,
    signs: signs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownAngledPropPack angledProps;
  late TownShotContent esContent;
  late TownShotContent arContent;
  late FakeTownPack arPack;

  setUpAll(() {
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    esContent = TownShotContent.load('es');
    arContent = TownShotContent.load('ar');
    arPack = _loadPackWithLanguage('ar', arabicTestLanguage);
  });

  group('(a) family_house_front north wall/planter/roof occlusion', () {
    test('Mami at/walking to mama_door_spot and Player at window/planter/pot draw in front of back wall, frames, eave, roof, and planter box; planter soil/bushes/flowers draw in front of planter box', () async {
      final room = esContent.rooms['family_house_front']!;
      final packWithMama = esContent.castPack(room, ['mama']);
      final packNoNpcs = esContent.castPack(room, const []);

      Future<({TownRoomVisualBundle bundle, Uint32List pixels})> renderPorch({
        required FakeTownPack pack,
        required TownRoomCorner corner,
        required double playerWx,
        required double playerWy,
        TownPoint? mamaOverride,
        TownNpcPose mamaPose = TownNpcPose.idle,
      }) async {
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: pack,
          isHomeBuilding: true,
          angledPropPack: angledProps,
        );
        final playerLayout = bundle.scene3d.roomFloorSpace.toLayout(
          playerWx,
          playerWy,
        );
        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 100,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
        final cam = bundle.cameraAt(
          playerLayout.x,
          playerLayout.y,
          zoom: 1,
          frame: frame,
          corner: corner,
          overview: true,
        );
        final flags = TownVisualFlags.computeFlags(
          layout: bundle.layout,
          snapshot: snap,
          isHomeBuilding: true,
          activeHomeItemToggles: const {},
        );
        bundle.renderFrame(
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: true,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: playerLayout.x,
          playerY: playerLayout.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: corner.yaw + math.pi * 0.5,
          isA1KidMode: true,
          corner: corner,
          companionNpcId: pack.npcs.containsKey('mama') ? 'mama' : null,
          companionPosition: mamaOverride,
          companionPose: mamaPose,
        );
        final pixels = await rasterize3dFrameForTest(
          bundle.last3dFrame!,
          width: bundle.pictureW,
          height: bundle.pictureH,
          cam: cam,
        );
        return (bundle: bundle, pixels: pixels);
      }

      for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
        final baseline = await renderPorch(
          pack: packNoNpcs,
          corner: corner,
          playerWx: 0.4,
          playerWy: 1.8,
        );
        final frameData = baseline.bundle.last3dFrame!;
        final bake = frameData.bake;
        final statics = bake.canvasScene.interior;
        final dynamicInterior = [
          for (final op in frameData.dynamicPreOps)
            if (op.layer != Town3dDrawLayer.shadow &&
                op.layer != Town3dDrawLayer.floor &&
                op.layer != Town3dDrawLayer.slab &&
                op.layer != Town3dDrawLayer.overlay)
              op,
        ];

        // Planter box and its soil/foliage/flowers ordering.
        final planterBox = statics.whereType<Town3dBoxOp>().singleWhere(
          (op) => _at(op.minZ, 0.0) && _at(op.maxZ, 0.34),
        );
        final planterSoil = dynamicInterior
            .whereType<Town3dBoxOp>()
            .singleWhere((op) => _at(op.minZ, 0.34) && _at(op.maxZ, 0.40));
        final planterSpheres = dynamicInterior
            .whereType<Town3dSphereOp>()
            .where((op) => op.minZ >= 0.34 && op.maxZ <= 0.72)
            .toList();
        expect(planterSpheres.length, greaterThanOrEqualTo(8));

        final sortedCheck = mergeDynamicOpsIntoSorted(statics, dynamicInterior);
        final planterBoxIdx = sortedCheck.indexOf(planterBox);
        expect(
          sortedCheck.indexOf(planterSoil),
          greaterThan(planterBoxIdx),
          reason: 'Window planter soil must draw after planter box ($corner)',
        );
        for (final sphere in planterSpheres) {
          expect(
            sortedCheck.indexOf(sphere),
            greaterThan(planterBoxIdx),
            reason:
                'Window planter foliage/flowers must draw after planter box ($corner)',
          );
        }

        // Check Mami at mama_door_spot and walking from mama_spot -> mama_door_spot.
        final mamaStart = baseline.bundle.scene3d.roomSafeSpots['mama_spot']!;
        final mamaDoor =
            baseline.bundle.scene3d.roomSafeSpots['mama_door_spot']!;
        for (final t in const [0.25, 0.5, 0.75, 1.0]) {
          final mx = mamaStart.x + (mamaDoor.x - mamaStart.x) * t;
          final my = mamaStart.y + (mamaDoor.y - mamaStart.y) * t;
          final res = await renderPorch(
            pack: packWithMama,
            corner: corner,
            playerWx: 0.4,
            playerWy: 1.8,
            mamaOverride: (x: mx, y: my),
            mamaPose: t < 1.0 ? TownNpcPose.walk : TownNpcPose.idle,
          );
          final f = res.bundle.last3dFrame!;
          final mamaOps = f.actorOps
              .whereType<Town3dSpriteOp>()
              .where(
                (op) =>
                    op.layer == Town3dDrawLayer.interior &&
                    op.slotKey == 'actor:mama',
              )
              .toList();
          expect(mamaOps, hasLength(1), reason: 'Mami op at t=$t ($corner)');
          final mamaOp = mamaOps.single;
          final merged = mergeDynamicOpsIntoSorted(statics, [
            for (final op in f.dynamicPreOps)
              if (op.layer != Town3dDrawLayer.shadow &&
                  op.layer != Town3dDrawLayer.floor &&
                  op.layer != Town3dDrawLayer.slab &&
                  op.layer != Town3dDrawLayer.overlay)
                op,
            mamaOp,
          ]);
          final mamaIdx = merged.indexOf(mamaOp);
          final northEdgeCam = bake.projection.toCameraSpace(0.0, -2.30, 0.0);
          bool isNorthWallOrPlanterOp(Town3dDrawOp op) {
            if (op.layer == Town3dDrawLayer.backWall) return true;
            return corner == TownRoomCorner.se
                ? op.maxCy <= northEdgeCam.cy + 0.05
                : op.maxCx <= northEdgeCam.cx + 0.05;
          }

          for (var i = mamaIdx + 1; i < merged.length; i++) {
            final after = merged[i];
            if (_opsOverlapScreen(after, mamaOp) &&
                isNorthWallOrPlanterOp(after)) {
              fail(
                'North wall/planter/roof op $after drew after Mami at t=$t ($corner): '
                'minZ=${after.minZ}, maxZ=${after.maxZ}',
              );
            }
          }
          // Verify distinct head & torso pixels in rasterized image.
          final opH = mamaOp.maxSy - mamaOp.minSy;
          final headDiff = _diffPixelsInRect(
            res.pixels,
            baseline.pixels,
            res.bundle.pictureW,
            res.bundle.pictureH,
            x0: (mamaOp.minSx + 8).round(),
            y0: (mamaOp.minSy + opH * 0.08).round(),
            x1: (mamaOp.maxSx - 8).round(),
            y1: (mamaOp.minSy + opH * 0.35).round(),
          );
          final torsoDiff = _diffPixelsInRect(
            res.pixels,
            baseline.pixels,
            res.bundle.pictureW,
            res.bundle.pictureH,
            x0: (mamaOp.minSx + 8).round(),
            y0: (mamaOp.minSy + opH * 0.38).round(),
            x1: (mamaOp.maxSx - 8).round(),
            y1: (mamaOp.minSy + opH * 0.72).round(),
          );
          expect(
            headDiff,
            greaterThan(40),
            reason: 'Mami head pixels occluded at t=$t ($corner)',
          );
          expect(
            torsoDiff,
            greaterThan(60),
            reason: 'Mami torso pixels occluded at t=$t ($corner)',
          );
        }

        // Check Player at window (-1.82, -1.65), plant_window_box (-1.83, -1.75),
        // and plant_small_pot_1 (-2.04, -1.72).
        for (final (label, wx, wy) in const [
          ('window', -1.82, -1.65),
          ('plant_window_box', -1.83, -1.75),
          ('plant_small_pot_1', -2.04, -1.72),
        ]) {
          final res = await renderPorch(
            pack: packNoNpcs,
            corner: corner,
            playerWx: wx,
            playerWy: wy,
          );
          final f = res.bundle.last3dFrame!;
          final playerOp = f.actorOps.whereType<Town3dSpriteOp>().singleWhere(
            (op) =>
                op.layer == Town3dDrawLayer.interior &&
                op.slotKey == 'actor:player',
          );
          final merged = mergeDynamicOpsIntoSorted(statics, [
            for (final op in f.dynamicPreOps)
              if (op.layer != Town3dDrawLayer.shadow &&
                  op.layer != Town3dDrawLayer.floor &&
                  op.layer != Town3dDrawLayer.slab &&
                  op.layer != Town3dDrawLayer.overlay)
                op,
            playerOp,
          ]);
          final playerIdx = merged.indexOf(playerOp);
          final northEdgeCam = bake.projection.toCameraSpace(0.0, -2.30, 0.0);
          bool isNorthWallOrPlanterOp(Town3dDrawOp op) {
            if (op.layer == Town3dDrawLayer.backWall) return true;
            return corner == TownRoomCorner.se
                ? op.maxCy <= northEdgeCam.cy + 0.05
                : op.maxCx <= northEdgeCam.cx + 0.05;
          }

          for (var i = playerIdx + 1; i < merged.length; i++) {
            final after = merged[i];
            if (_opsOverlapScreen(after, playerOp) &&
                isNorthWallOrPlanterOp(after)) {
              fail(
                'North wall/planter/roof op $after drew after Player at $label ($corner): '
                'minZ=${after.minZ}, maxZ=${after.maxZ}',
              );
            }
          }
          final opH = playerOp.maxSy - playerOp.minSy;
          final headDiff = _diffPixelsInRect(
            res.pixels,
            baseline.pixels,
            res.bundle.pictureW,
            res.bundle.pictureH,
            x0: (playerOp.minSx + 8).round(),
            y0: (playerOp.minSy + opH * 0.08).round(),
            x1: (playerOp.maxSx - 8).round(),
            y1: (playerOp.minSy + opH * 0.35).round(),
          );
          final torsoDiff = _diffPixelsInRect(
            res.pixels,
            baseline.pixels,
            res.bundle.pictureW,
            res.bundle.pictureH,
            x0: (playerOp.minSx + 8).round(),
            y0: (playerOp.minSy + opH * 0.38).round(),
            x1: (playerOp.maxSx - 8).round(),
            y1: (playerOp.minSy + opH * 0.72).round(),
          );
          expect(
            headDiff,
            greaterThan(40),
            reason: 'Player head pixels occluded at $label ($corner)',
          );
          expect(
            torsoDiff,
            greaterThan(60),
            reason: 'Player torso pixels occluded at $label ($corner)',
          );
        }
      }
    });
  });

  group('(b) Arabic corner_shop_interior menu board vs shopkeeper baqqal', () {
    test('green wall header menu board is on backWall and draws behind baqqal at 390x844 and 1280x800', () async {
      final room = arContent.rooms['corner_shop_interior']!;
      final packWithClerk = arContent.castPack(room, ['baqqal']);
      final packNoClerk = arContent.castPack(room, const []);

      for (final (viewW, viewH) in const [(390, 844), (1280, 800)]) {
        Future<({TownRoomVisualBundle bundle, Uint32List pixels})> renderShop(
          FakeTownPack pack,
        ) async {
          final bundle = TownRoomVisualBundle.build(
            layout: room,
            pack: pack,
            isHomeBuilding: false,
            angledPropPack: angledProps,
          );
          final spawn = room.spots['spawn']!;
          final clerk = room.spots['clerk']!;
          final snap = TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 100,
            appearance: CreatorCatalog.defaultKidAppearance,
          );
          final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
          final cam = bundle.cameraAt(
            clerk.x,
            clerk.y,
            zoom: 1,
            frame: frame,
            corner: TownRoomCorner.se,
            overview: viewW >= bundle.pictureW,
            viewW: viewW,
            viewH: viewH,
          );
          final flags = TownVisualFlags.computeFlags(
            layout: bundle.layout,
            snapshot: snap,
            isHomeBuilding: false,
            activeHomeItemToggles: const {},
          );
          bundle.renderFrame(
            frame: frame,
            cam: cam,
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: flags,
            activeHomeItemToggles: const {},
            playerX: spawn.x,
            playerY: spawn.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
            angledSpritePack: angledCreators,
            playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
            isA1KidMode: true,
            corner: TownRoomCorner.se,
          );
          final pixels = await rasterize3dFrameForTest(
            bundle.last3dFrame!,
            width: viewW,
            height: viewH,
            cam: cam,
          );
          return (bundle: bundle, pixels: pixels);
        }

        final withClerk = await renderShop(packWithClerk);
        final noClerk = await renderShop(packNoClerk);
        final f = withClerk.bundle.last3dFrame!;
        final statics = f.bake.canvasScene.interior;

        final baqqalOp = f.actorOps.whereType<Town3dSpriteOp>().singleWhere(
          (op) =>
              op.layer == Town3dDrawLayer.interior &&
              op.slotKey == 'actor:baqqal',
        );
        final merged = mergeDynamicOpsIntoSorted(statics, [
          for (final op in f.dynamicPreOps)
            if (op.layer != Town3dDrawLayer.shadow &&
                op.layer != Town3dDrawLayer.floor &&
                op.layer != Town3dDrawLayer.slab &&
                op.layer != Town3dDrawLayer.overlay)
              op,
          baqqalOp,
        ]);

        // Locate the wall header sign ops by geometry (not by backWall layer,
        // which would also match the room shell's own north wall).
        final headerSignOps = merged
            .where(
              (op) =>
                  op.minZ >= 1.70 &&
                  op.maxZ <= 2.38 &&
                  op.minCy <= -2.65 &&
                  op.maxCy <= -2.60,
            )
            .toList();
        expect(
          headerSignOps.length,
          greaterThanOrEqualTo(2),
          reason:
              'Expected both frame block and panel face for wall header sign ($viewW x $viewH)',
        );
        for (final sign in headerSignOps) {
          expect(
            sign.layer,
            Town3dDrawLayer.backWall,
            reason:
                'Wall header sign op $sign must be on Town3dDrawLayer.backWall ($viewW x $viewH)',
          );
          expect(
            _opsOverlapScreen(sign, baqqalOp),
            isTrue,
            reason:
                'Wall header sign op $sign must overlap baqqal in screen space ($viewW x $viewH)',
          );
        }

        final baqqalIdx = merged.indexOf(baqqalOp);
        for (final sign in headerSignOps) {
          expect(
            merged.indexOf(sign),
            lessThan(baqqalIdx),
            reason:
                'Menu board op $sign must draw before baqqal ($viewW x $viewH)',
          );
        }

        // Map baqqal's head/face bounds and the header sign union bounds from
        // picture coords into viewW x viewH.
        final clerk = room.spots['clerk']!;
        final cam = withClerk.bundle.cameraAt(
          clerk.x,
          clerk.y,
          zoom: 1,
          frame: StoryFrame(
            withClerk.bundle.pictureW,
            withClerk.bundle.pictureH,
            1,
          ),
          corner: TownRoomCorner.se,
          overview: viewW >= withClerk.bundle.pictureW,
          viewW: viewW,
          viewH: viewH,
        );
        final scaleX = viewW / cam[2];
        final scaleY = viewH / cam[3];
        final opH = baqqalOp.maxSy - baqqalOp.minSy;
        final hx0 = ((baqqalOp.minSx + 8 - cam[0]) * scaleX).round();
        final hx1 = ((baqqalOp.maxSx - 8 - cam[0]) * scaleX).round();
        final hy0 = ((baqqalOp.minSy + opH * 0.06 - cam[1]) * scaleY).round();
        final hy1 = ((baqqalOp.minSy + opH * 0.36 - cam[1]) * scaleY).round();
        final headRect = Rect.fromLTRB(
          hx0.toDouble(),
          hy0.toDouble(),
          hx1.toDouble(),
          hy1.toDouble(),
        );
        final signMinSx = headerSignOps.map((op) => op.minSx).reduce(math.min);
        final signMaxSx = headerSignOps.map((op) => op.maxSx).reduce(math.max);
        final signMinSy = headerSignOps.map((op) => op.minSy).reduce(math.min);
        final signMaxSy = headerSignOps.map((op) => op.maxSy).reduce(math.max);
        final signUnionRect = Rect.fromLTRB(
          (signMinSx - cam[0]) * scaleX,
          (signMinSy - cam[1]) * scaleY,
          (signMaxSx - cam[0]) * scaleX,
          (signMaxSy - cam[1]) * scaleY,
        );
        final overlapRect = headRect.intersect(signUnionRect);
        expect(
          overlapRect.isEmpty,
          isFalse,
          reason:
              'baqqal headRect $headRect must intersect header sign $signUnionRect ($viewW x $viewH)',
        );
        final overlapDiff = _diffPixelsInRect(
          withClerk.pixels,
          noClerk.pixels,
          viewW,
          viewH,
          x0: overlapRect.left.floor(),
          y0: overlapRect.top.floor(),
          x1: overlapRect.right.ceil(),
          y1: overlapRect.bottom.ceil(),
        );
        final headDiff = _diffPixelsInRect(
          withClerk.pixels,
          noClerk.pixels,
          viewW,
          viewH,
          x0: hx0,
          y0: hy0,
          x1: hx1,
          y1: hy1,
        );
        expect(
          overlapDiff,
          greaterThanOrEqualTo(250),
          reason:
              'baqqal head pixels inside sign overlap rect ($overlapDiff) must paint over green menu board ($viewW x $viewH)',
        );
        expect(
          headDiff,
          greaterThanOrEqualTo(1000),
          reason:
              'baqqal head/face pixels ($headDiff) must render in front of green menu board ($viewW x $viewH)',
        );
      }
    });

    test('west-wall shop header sign in NE corner and generic home north window in SE corner are on backWall', () {
      final shopRoom = arContent.rooms['corner_shop_interior']!;
      final shopPack = arContent.castPack(shopRoom, const []);
      final shopBundle = TownRoomVisualBundle.build(
        layout: shopRoom,
        pack: shopPack,
        isHomeBuilding: false,
        angledPropPack: angledProps,
      );
      final shopNeBake = shopBundle.scene3d.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.ne,
      );
      final westWallSignOps = shopNeBake.canvasScene.interior
          .where(
            (op) =>
                op.minZ >= 1.70 &&
                op.maxZ <= 2.38 &&
                op.minCy <= -3.05 &&
                op.maxCy <= -3.00 &&
                op.minCx >= -0.90 &&
                op.maxCx <= 0.90,
          )
          .toList();
      expect(
        westWallSignOps.length,
        greaterThanOrEqualTo(2),
        reason: 'Expected west-wall header sign frame and panel blocks in NE corner',
      );
      for (final op in westWallSignOps) {
        expect(
          op.layer,
          Town3dDrawLayer.backWall,
          reason: 'West-wall shop header sign op $op must be on backWall',
        );
      }

      final arHomeRoom = arContent.rooms['home_living']!;
      final genericHomeScene = Town3dSpecRoomScene(
        spec: generic3dRoomSpec(
          arHomeRoom,
          TownRoomArchetype.home,
          itemsById: arContent.pack.items,
        ),
        angledPropPack: angledProps,
      );
      final homeSeBake = genericHomeScene.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      final northWindowOps = homeSeBake.canvasScene.interior
          .where(
            (op) =>
                op.minZ >= 1.10 &&
                op.maxZ <= 2.25 &&
                op.minCy <= -2.65 &&
                op.maxCy <= -2.60 &&
                op.minCx >= -0.80 &&
                op.maxCx <= 0.80,
          )
          .toList();
      expect(
        northWindowOps.length,
        greaterThanOrEqualTo(2),
        reason: 'Expected generic home north window frame and pane ops in SE corner',
      );
      for (final op in northWindowOps) {
        expect(
          op.layer,
          Town3dDrawLayer.backWall,
          reason: 'Generic home north window op $op must be on backWall',
        );
      }
    });
  });

  group('(c) colmado_interior cooler & right-shelf item visibility', () {
    test('ta_colmado_juice, ta_colmado_soda, and ta_colmado_bread are unoccluded in SE & SW by draw order and rasterized pixels', () async {
      final room = esContent.rooms['colmado_interior']!;
      final pack = esContent.castPack(room, const []);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: false,
        angledPropPack: angledProps,
      );
      final spawn = room.spots['spawn']!;
      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 100,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final flags = TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: false,
        activeHomeItemToggles: const {},
      );

      for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
        final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
        final cam = bundle.cameraAt(
          spawn.x,
          spawn.y,
          zoom: 1,
          frame: frame,
          corner: corner,
          overview: true,
        );
        bundle.renderFrame(
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: false,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: corner.yaw + math.pi * 0.5,
          isA1KidMode: true,
          corner: corner,
        );
        final f = bundle.last3dFrame!;
        final statics = f.bake.canvasScene.interior;
        final pixels = await rasterize3dFrameForTest(
          f,
          width: bundle.pictureW,
          height: bundle.pictureH,
          cam: cam,
        );

        final coolerC0 = f.bake.projection.toCameraSpace(2.22, -2.56, 0.0);
        final coolerC1 = f.bake.projection.toCameraSpace(3.20, -0.44, 0.0);
        final coolerMinCx = math.min(coolerC0.cx, coolerC1.cx);
        final coolerMaxCx = math.max(coolerC0.cx, coolerC1.cx);
        final coolerMinCy = math.min(coolerC0.cy, coolerC1.cy);
        final coolerMaxCy = math.max(coolerC0.cy, coolerC1.cy);
        bool isCoolerOrShelfPlank(Town3dBoxOp op) {
          final inCooler =
              op.maxCx > coolerMinCx - 0.05 &&
              op.minCx < coolerMaxCx + 0.05 &&
              op.maxCy > coolerMinCy - 0.05 &&
              op.minCy < coolerMaxCy + 0.05;
          final isHorizontalShelfPlank = op.maxSx - op.minSx > 300;
          return inCooler || isHorizontalShelfPlank;
        }

        for (final (areaId, propToken) in const [
          ('ta_colmado_juice', 'prop_glass_juice'),
          ('ta_colmado_soda', 'prop_iced_drink'),
          ('ta_colmado_bread', 'prop_bread'),
        ]) {
          final target = f.bake.hitTargets.singleWhere(
            (t) => t.touchAreaId == areaId,
          );
          final r = target.screenRect(bundle.pictureW, bundle.pictureH);
          final targetRect = Rect.fromLTWH(r.x, r.y, r.w, r.h);
          final propOp = statics.whereType<Town3dSpriteOp>().singleWhere(
            (op) => op.cacheKey.contains(propToken),
          );
          final propIdx = statics.indexOf(propOp);
          for (var i = propIdx + 1; i < statics.length; i++) {
            final after = statics[i];
            if (after is Town3dBoxOp &&
                isCoolerOrShelfPlank(after) &&
                _boxQuadsHitRect(after, targetRect)) {
              fail(
                'Cooler/shelf box op cx=[${after.minCx}..${after.maxCx}] '
                'cy=[${after.minCy}..${after.maxCy}] z=[${after.minZ}..${after.maxZ}] '
                'drew over $areaId ($propToken) in ${corner.name}',
              );
            }
          }

          // Verify rasterized pixels inside target rect show actual item pixels,
          // not the solid teal cooler canopy/header (R~28..64, G~100..150, B~115..165).
          final x0 = r.x.floor().clamp(0, bundle.pictureW - 1);
          final x1 = (r.x + r.w).ceil().clamp(0, bundle.pictureW);
          final y0 = r.y.floor().clamp(0, bundle.pictureH - 1);
          final y1 = (r.y + r.h).ceil().clamp(0, bundle.pictureH);
          var distinct = <int>{};
          var nonTealCount = 0;
          for (var y = y0; y < y1; y++) {
            for (var x = x0; x < x1; x++) {
              final c = pixels[y * bundle.pictureW + x];
              distinct.add(c);
              final cr = c & 0xFF;
              final cg = (c >> 8) & 0xFF;
              final cb = (c >> 16) & 0xFF;
              final isTealCanopy =
                  cr >= 20 &&
                  cr <= 75 &&
                  cg >= 85 &&
                  cg <= 155 &&
                  cb >= 100 &&
                  cb <= 175 &&
                  cb > cr + 40;
              if (!isTealCanopy) nonTealCount++;
            }
          }
          expect(
            distinct.length,
            greaterThan(6),
            reason: '$areaId must render textured item pixels ($corner)',
          );
          expect(
            nonTealCount,
            greaterThan(((x1 - x0) * (y1 - y0)) ~/ 2),
            reason: '$areaId must not be covered by teal cooler beam ($corner)',
          );
        }
      }
    });
  });

  group('(d) colmado_interior actor visibility & no-teleport', () {
    test('player standing at cooler & right-shelf standWorld points draws in front of displays in SE view', () async {
      final room = esContent.rooms['colmado_interior']!;
      final pack = esContent.castPack(room, const []);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: false,
        angledPropPack: angledProps,
      );
      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 100,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final flags = TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: false,
        activeHomeItemToggles: const {},
      );
      final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
      final spawn = room.spots['spawn']!;
      final baseCam = bundle.cameraAt(
        spawn.x,
        spawn.y,
        zoom: 1,
        frame: frame,
        corner: TownRoomCorner.se,
        overview: true,
      );
      bundle.renderFrame(
        frame: frame,
        cam: baseCam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: false,
        activeFlags: flags,
        activeHomeItemToggles: const {},
        playerX: spawn.x,
        playerY: spawn.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: angledCreators,
        playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
        isA1KidMode: true,
        corner: TownRoomCorner.se,
      );
      final baselinePixels = await rasterize3dFrameForTest(
        bundle.last3dFrame!,
        width: bundle.pictureW,
        height: bundle.pictureH,
        cam: baseCam,
      );
      final bake = bundle.last3dFrame!.bake;
      final statics = bake.canvasScene.interior;

      for (final areaId in const [
        'ta_colmado_juice',
        'ta_colmado_soda',
        'ta_colmado_cheese',
        'ta_colmado_bread',
        'ta_colmado_cake',
      ]) {
        final target = bake.hitTargets.singleWhere(
          (t) => t.touchAreaId == areaId,
        );
        final stand = target.standPoint!;
        expect(
          bundle.scene3d.isDisfavoredApproachPoint(stand),
          isFalse,
          reason: '$areaId standPoint must not be in disfavored pocket',
        );
        bundle.renderFrame(
          frame: frame,
          cam: baseCam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: false,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: stand.x,
          playerY: stand.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
          isA1KidMode: true,
          corner: TownRoomCorner.se,
        );
        final f = bundle.last3dFrame!;
        final playerOp = f.actorOps.whereType<Town3dSpriteOp>().singleWhere(
          (op) =>
              op.layer == Town3dDrawLayer.interior &&
              op.slotKey == 'actor:player',
        );
        final merged = mergeDynamicOpsIntoSorted(statics, [
          for (final op in f.dynamicPreOps)
            if (op.layer != Town3dDrawLayer.shadow &&
                op.layer != Town3dDrawLayer.floor &&
                op.layer != Town3dDrawLayer.slab &&
                op.layer != Town3dDrawLayer.overlay)
              op,
          playerOp,
        ]);
        final playerIdx = merged.indexOf(playerOp);
        bool isCoolerCounterOrShelf(Town3dBoxOp op) {
          final inCooler = op.maxCx >= 2.20 && op.minCy <= -0.44;
          final inCounterOrShelves = op.minCy <= -0.90;
          return inCooler || inCounterOrShelves;
        }

        for (var i = playerIdx + 1; i < merged.length; i++) {
          final after = merged[i];
          if (after is Town3dBoxOp &&
              after.maxZ > 0.20 &&
              isCoolerCounterOrShelf(after) &&
              _opsOverlapScreen(after, playerOp)) {
            fail(
              'Display box op cx=[${after.minCx}..${after.maxCx}] '
              'cy=[${after.minCy}..${after.maxCy}] z=[${after.minZ}..${after.maxZ}] '
              'occluded player standing at $areaId',
            );
          }
        }
        final pixels = await rasterize3dFrameForTest(
          f,
          width: bundle.pictureW,
          height: bundle.pictureH,
          cam: baseCam,
        );
        final opH = playerOp.maxSy - playerOp.minSy;
        final headDiff = _diffPixelsInRect(
          pixels,
          baselinePixels,
          bundle.pictureW,
          bundle.pictureH,
          x0: (playerOp.minSx + 8).round(),
          y0: (playerOp.minSy + opH * 0.08).round(),
          x1: (playerOp.maxSx - 8).round(),
          y1: (playerOp.minSy + opH * 0.35).round(),
        );
        final torsoDiff = _diffPixelsInRect(
          pixels,
          baselinePixels,
          bundle.pictureW,
          bundle.pictureH,
          x0: (playerOp.minSx + 8).round(),
          y0: (playerOp.minSy + opH * 0.38).round(),
          x1: (playerOp.maxSx - 8).round(),
          y1: (playerOp.minSy + opH * 0.72).round(),
        );
        expect(
          headDiff,
          greaterThan(40),
          reason: 'Player head occluded at $areaId',
        );
        expect(
          torsoDiff,
          greaterThan(60),
          reason: 'Player torso occluded at $areaId',
        );
      }
    });

    test('TownNpcLayout.reserve never teleports Mami across beverage_cooler and walking frames keep Mami fixed without jump', () {
      final room = esContent.rooms['colmado_interior']!;
      final pack = esContent.castPack(room, ['mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: false,
        angledPropPack: angledProps,
      );
      final bake = bundle.scene3d.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );

      // Place initialSpot right in front of the cooler/counter edge and
      // place the player overlapping so reserve() must search candidates.
      final nearCooler = bundle.scene3d.roomFloorSpace.toLayout(1.90, -0.20);
      final layoutPos = TownNpcLayout(bundle, bake, nearCooler);
      final reserved = layoutPos.reserve(nearCooler, 96.0, 138.0, fixed: false);
      expect(
        bundle.runtime.isSegmentWalkable(nearCooler, reserved),
        isTrue,
        reason: 'TownNpcLayout.reserve must never teleport across an obstacle',
      );
      expect(
        bundle.scene3d.isDisfavoredApproachPoint(reserved),
        isFalse,
        reason: 'TownNpcLayout.reserve must avoid disfavored approach pockets',
      );

      // Focused obstacle & disfavored-pocket guard checks in colmado_interior:
      // 1) At (1.60, -0.30) in front of beverage_cooler, the nearest
      //    candidates point into avoidCompanionPocket (wx >= 1.25 &&
      //    wy <= -0.44). Since #1564 that pocket is solid floor
      //    (`behind_cooler_alley*`), so reserve() must stay in front.
      final besideCooler = bundle.scene3d.roomFloorSpace.toLayout(1.60, -0.30);
      final besideLayout = TownNpcLayout(bundle, bake, besideCooler);
      final besideReserved = besideLayout.reserve(
        besideCooler,
        96.0,
        138.0,
        fixed: false,
      );
      expect(
        besideReserved,
        isNot(besideCooler),
        reason: 'Player overlaps initialSpot so reserve(fixed: false) must relocate',
      );
      expect(
        bundle.runtime.isSegmentWalkable(besideCooler, besideReserved),
        isTrue,
        reason: 'TownNpcLayout.reserve must not cross obstacles',
      );
      expect(
        bundle.scene3d.isDisfavoredApproachPoint(besideReserved),
        isFalse,
        reason: 'TownNpcLayout.reserve must not land in avoidCompanionPocket',
      );

      // 2) At (0.0, -0.70) in front of shop_counter with player at (0.0, -0.50),
      //    (0, +30) is < 28px from player so without isSegmentWalkable,
      //    reserve() picks (0, -30) teleporting across shop_counter.
      final frontCounter = bundle.scene3d.roomFloorSpace.toLayout(0.0, -0.70);
      final counterPlayer = bundle.scene3d.roomFloorSpace.toLayout(0.0, -0.50);
      final counterLayout = TownNpcLayout(bundle, bake, counterPlayer);
      final counterReserved = counterLayout.reserve(
        frontCounter,
        96.0,
        138.0,
        fixed: false,
      );
      expect(
        counterReserved,
        isNot(frontCounter),
        reason: 'Player overlaps initialSpot in front of counter so reserve must relocate',
      );
      expect(
        bundle.runtime.isSegmentWalkable(frontCounter, counterReserved),
        isTrue,
        reason: 'TownNpcLayout.reserve must never teleport across shop_counter',
      );
      expect(
        bundle.scene3d.isDisfavoredApproachPoint(counterReserved),
        isFalse,
        reason: 'TownNpcLayout.reserve must avoid disfavored pockets',
      );

      // Verify walking frames (player walking or companion walking) keep Mami
      // at initialSpot without sideways teleport jump.
      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 100,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final flags = TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: false,
        activeHomeItemToggles: const {},
      );
      final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
      final cam = bundle.cameraAt(
        nearCooler.x,
        nearCooler.y,
        zoom: 1,
        frame: frame,
        corner: TownRoomCorner.se,
        overview: true,
      );
      for (final (pPose, cPose) in const [
        (CreatorPose.walk, TownNpcPose.idle),
        (CreatorPose.idle, TownNpcPose.walk),
      ]) {
        final spots = <String, TownPoint>{};
        bundle.renderFrame(
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: false,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: nearCooler.x,
          playerY: nearCooler.y,
          playerDirection: CreatorDirection.front,
          playerPose: pPose,
          animTick: 1,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
          isA1KidMode: true,
          corner: TownRoomCorner.se,
          companionNpcId: 'mama',
          companionPosition: nearCooler,
          companionPose: cPose,
          npcSpotsOut: spots,
        );
        expect(spots['mama']?.x, closeTo(nearCooler.x, 0.5));
        expect(spots['mama']?.y, closeTo(nearCooler.y, 0.5));
      }
    });
  });

  group('(e) Resting door icon discs avoid character heads', () {
    test('resting doorway disc nudges clear of overlapping character rect while unobstructed resting discs remain anchored', () {
      final doors = esContent.rooms['family_house_living']!.doorways;
      final charRect = const Rect.fromLTWH(74, 210, 56, 130);
      // Case 1: Overhead is clear -> strict upward nudge (dx = 0, dy < charRect.top).
      final slots = RoomDoorwayLayout.placeDoorTags(
        anchors: [
          (
            doorway: doors[0],
            threshold: const Offset(100, 260),
            state: NocheTagState.rest,
            screenDir: TownDoorwayDirection.north,
            openChipWidth: 116.0,
          ),
          (
            doorway: doors[1],
            threshold: const Offset(280, 260),
            state: NocheTagState.rest,
            screenDir: TownDoorwayDirection.north,
            openChipWidth: 116.0,
          ),
          (
            doorway: doors[2],
            threshold: const Offset(220, 178),
            state: NocheTagState.named,
            screenDir: TownDoorwayDirection.east,
            openChipWidth: 120.0,
          ),
        ],
        visLeft: 0,
        visRight: 390,
        visTop: 0,
        visBottom: 844,
        hudTopClear: 60,
        bottomClear: 700,
        dir: TextDirection.ltr,
        characterRects: [charRect],
      );

      final nudgedCenter = Offset(
        slots[0].slotLeft + NocheTag.iconCentreInset,
        slots[0].slotTop + NocheTag.iconCentreInset,
      );
      final nudgedDisc = Rect.fromCenter(
        center: nudgedCenter,
        width: NocheSize.chipHeight + 4.0,
        height: NocheSize.chipHeight + 4.0,
      );
      expect(nudgedDisc.overlaps(charRect), isFalse);
      expect(nudgedCenter.dx, closeTo(100.0, 0.5));
      expect(nudgedCenter.dy, lessThan(charRect.top));
      expect(slots[0].slotLeft, greaterThanOrEqualTo(0.0));
      expect(slots[0].slotTop, greaterThanOrEqualTo(60.0));

      // Unobstructed resting doorway stays anchored on its threshold.
      expect(slots[1].slotLeft + NocheTag.iconCentreInset, closeTo(280.0, 0.5));
      expect(slots[1].slotTop + NocheTag.iconCentreInset, closeTo(260.0, 0.5));

      // Neighboring doorways stay separated from the nudged resting disc.
      final slot0Touch = Rect.fromLTWH(
        slots[0].slotLeft,
        slots[0].slotTop,
        slots[0].slotWidth,
        NocheSize.touch,
      );
      final slot2Touch = Rect.fromLTWH(
        slots[2].slotLeft,
        slots[2].slotTop,
        slots[2].slotWidth,
        NocheSize.touch,
      );
      expect(slot0Touch.overlaps(slot2Touch), isFalse);

      // Case 2: Overhead blocked by another doorway -> falls back to horizontal/diagonal clear spot.
      final blockedOverhead = RoomDoorwayLayout.placeDoorTags(
        anchors: [
          (
            doorway: doors[0],
            threshold: const Offset(100, 260),
            state: NocheTagState.rest,
            screenDir: TownDoorwayDirection.north,
            openChipWidth: 116.0,
          ),
          (
            doorway: doors[1],
            threshold: const Offset(140, 178),
            state: NocheTagState.named,
            screenDir: TownDoorwayDirection.east,
            openChipWidth: 120.0,
          ),
        ],
        visLeft: 0,
        visRight: 390,
        visTop: 0,
        visBottom: 844,
        hudTopClear: 60,
        bottomClear: 700,
        dir: TextDirection.ltr,
        characterRects: [charRect],
      );
      final fallbackCenter = Offset(
        blockedOverhead[0].slotLeft + NocheTag.iconCentreInset,
        blockedOverhead[0].slotTop + NocheTag.iconCentreInset,
      );
      final fallbackDisc = Rect.fromCenter(
        center: fallbackCenter,
        width: NocheSize.chipHeight + 4.0,
        height: NocheSize.chipHeight + 4.0,
      );
      expect(fallbackDisc.overlaps(charRect), isFalse);
      expect(
        Rect.fromLTWH(
          blockedOverhead[0].slotLeft,
          blockedOverhead[0].slotTop,
          blockedOverhead[0].slotWidth,
          NocheSize.touch,
        ).overlaps(
          Rect.fromLTWH(
            blockedOverhead[1].slotLeft,
            blockedOverhead[1].slotTop,
            blockedOverhead[1].slotWidth,
            NocheSize.touch,
          ),
        ),
        isFalse,
      );
    });
  });

  group('(f) Arabic Shop items modal RTL row alignment', () {
    testWidgets(
      'spans full card width under both LTR-ambient and RTL-ambient at 390x844',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final snap = TownSnapshot(
          currentBuildingId: 'corner_shop',
          currentRoomId: 'corner_shop_interior',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 100,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final shopItems = TownRoomItemsDrawer.shoppableHomeItems(arPack, snap);
        expect(shopItems, isNotEmpty);
        final firstItem = shopItems.first;

        for (final ambientDir in const [TextDirection.ltr, TextDirection.rtl]) {
          await tester.pumpWidget(
            wrapRoom(
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
                child: SingleChildScrollView(
                  child: TownRoomItemsDrawer(
                    snapshot: snap,
                    pack: arPack,
                    isHome: false,
                    dir: TextDirection.rtl,
                    locale: const Locale('ar'),
                    activeHomeItemToggles: const {},
                    onBuyItem: (_) {},
                    onPlaceHomeItem: (_) {},
                    onUseHomeItem: (_) {},
                    onClose: () {},
                  ),
                ),
              ),
              textDirection: ambientDir,
              surfaceSize: const Size(390, 844),
            ),
          );
          await tester.pump();

          final titleRect = tester.getRect(
            find.text(TownWording.shopItemsButton),
          );
          final closeRect = tester.getRect(
            find.bySemanticsLabel(TownWording.closeLabel),
          );
          final itemRect = tester.getRect(find.text(firstItem.lemma));
          final buyRect = tester.getRect(
            find.byKey(TownRoomKeys.buyItemKey(firstItem.id)),
          );

          if (ambientDir == TextDirection.ltr) {
            expect(
              (itemRect.left - titleRect.left).abs(),
              lessThan(2.0),
              reason: 'LTR-ambient item lemma should align to start (left)',
            );
            expect(
              (buyRect.right - closeRect.right).abs(),
              lessThan(2.0),
              reason: 'LTR-ambient Buy button should align to end (right)',
            );
            expect(
              buyRect.left - itemRect.right,
              greaterThan(120.0),
              reason: 'Row must span full width instead of center-bunching',
            );
          } else {
            expect(
              (itemRect.right - titleRect.right).abs(),
              lessThan(2.0),
              reason: 'RTL-ambient item lemma should align to start (right)',
            );
            expect(
              (buyRect.left - closeRect.left).abs(),
              lessThan(2.0),
              reason: 'RTL-ambient Buy button should align to end (left)',
            );
            expect(
              itemRect.left - buyRect.right,
              greaterThan(120.0),
              reason: 'Row must span full width instead of center-bunching',
            );
          }
        }
      },
    );
  });
}
