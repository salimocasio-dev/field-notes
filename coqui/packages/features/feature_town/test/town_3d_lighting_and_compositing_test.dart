import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui show ImageByteFormat, PictureRecorder;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _emptyFeedback = Town3dFeedbackState(
  itemSprites: {},
  needSprites: {},
  topNeed: null,
  playerProjX: 0,
  playerProjY: 0,
  playerSpriteH: 0,
  slumpOffsetY: 0,
  lockedRects: [],
  listeningRects: [],
  guidedRect: null,
  guidedPoolCenter: null,
  guidedPoolRadius: 0,
  guidedIsDoorway: false,
  guidedIsGable: false,
  guidedChevron: null,
  tappedRect: null,
  tappedIsGable: false,
  softOutlineRects: [],
  softOutlineGable: false,
  sparkleRect: null,
  tapBounceRect: null,
  tapBounceProgress: 0,
  tapRingPos: null,
  tapRingIsInteractive: false,
  tapRingProgress: 0,
  musicNoteRect: null,
  actorWants: [],
  activeNeedCueBubble: null,
  kidMicBubbleBounds: null,
  heldCorrection: null,
  counterPlaced: null,
  reduceMotion: false,
  idleEscalationStage: 0,
  animTick: 0,
  animTimeSeconds: 0,
);

const _defaultFloorSpace = Town3dFloorSpace(
  minLx: 0,
  maxLx: 100,
  minLy: 0,
  maxLy: 100,
  minWx: -3,
  maxWx: 3,
  minWy: -2.6,
  maxWy: 2.6,
);

bool _pointInPoly(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final xi = poly[i].dx;
    final yi = poly[i].dy;
    final xj = poly[j].dx;
    final yj = poly[j].dy;
    final intersect =
        ((yi > p.dy) != (yj > p.dy)) &&
        (p.dx < (xj - xi) * (p.dy - yi) / ((yj - yi) + 1e-12) + xi);
    if (intersect) inside = !inside;
  }
  return inside;
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final vx = b.dx - a.dx;
  final vy = b.dy - a.dy;
  final len2 = vx * vx + vy * vy;
  if (len2 <= 1e-12) return (p - a).distance;
  final t = (((p.dx - a.dx) * vx + (p.dy - a.dy) * vy) / len2).clamp(0.0, 1.0);
  final proj = Offset(a.dx + t * vx, a.dy + t * vy);
  return (p - proj).distance;
}

double _minDistToPolyEdge(Offset p, List<Offset> poly) {
  var best = double.infinity;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final d = _distToSegment(p, poly[j], poly[i]);
    if (d < best) best = d;
  }
  return best;
}

int _packAbgr(int a, int r, int g, int b) =>
    ((a & 0xFF) << 24) | ((b & 0xFF) << 16) | ((g & 0xFF) << 8) | (r & 0xFF);

double _luminance(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;

  setUpAll(() {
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
  });

  group('Town3dShell wall gradients, corner AO, and baseboard strips', () {
    test('emits vertical wall gradients, corner crease AO sorted after walls and before furniture, and baseboard shadow strips across all 4 corners', () {
      final scene = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'ao_wall_test',
          floorSpace: _defaultFloorSpace,
          safeSpots: const {},
          shell: const Town3dShell.home(),
          customGeometry: (e, b, corner, block, spec, targets) {
            // Furniture box in the corner to verify it sorts AFTER backWall ops.
            b.fastBlock(-2.4, -2.0, 0.0, -1.6, -1.2, 1.4, [160, 110, 80]);
          },
        ),
      );

      for (final corner in TownRoomCorner.values) {
        final bake = scene.bakeFor(TownTimeBlock.midday, corner);
        final interior = bake.canvasScene.interior;

        final backWallQuads = interior
            .whereType<Town3dQuadOp>()
            .where((op) => op.layer == Town3dDrawLayer.backWall)
            .toList();
        // 2 visible walls * (dado + upper) + 2 corner crease AO quads = 6.
        expect(backWallQuads.length, 6, reason: '$corner backWall quad count');

        final wallBands = backWallQuads
            .where(
              (op) =>
                  op.gradientColors != null &&
                  ((op.gradientColors![1].a * 255).round() == 255),
            )
            .toList();
        expect(wallBands.length, 4, reason: '$corner dado+upper wall bands');
        for (final band in wallBands) {
          expect(band.gradientColors, hasLength(2));
          expect(
            _luminance(band.gradientColors![1]),
            greaterThan(_luminance(band.gradientColors![0])),
            reason: '$corner upper wall gradient stop brighter than bottom',
          );
          expect(band.gradStart, isNotNull);
          expect(band.gradEnd, isNotNull);
        }

        final creaseAoOps = backWallQuads
            .where(
              (op) =>
                  op.gradientColors != null &&
                  ((op.gradientColors![1].a * 255).round() == 0),
            )
            .toList();
        expect(creaseAoOps.length, 2, reason: '$corner 2 corner crease AO ops');
        for (final crease in creaseAoOps) {
          expect(crease.gradStart!.dy, closeTo(crease.gradEnd!.dy, 1e-6));
          // Each crease AO must sort strictly after both bands of its own wall.
          final sameWallBands = wallBands.where(
            (band) =>
                (band.minCx - crease.minCx).abs() < 1e-4 &&
                    (band.maxCx - crease.maxCx).abs() < 1e-4 ||
                (band.minCy - crease.minCy).abs() < 1e-4 &&
                    (band.maxCy - crease.maxCy).abs() < 1e-4,
          );
          final creaseIdx = interior.indexOf(crease);
          for (final band in sameWallBands) {
            expect(
              creaseIdx,
              greaterThan(interior.indexOf(band)),
              reason: '$corner crease AO draws after its wall band',
            );
          }
        }

        final lastCreaseIdx = interior.lastIndexWhere(
          (op) => creaseAoOps.contains(op),
        );
        final furnitureIdx = interior.indexWhere((op) => op is Town3dBoxOp);

        expect(
          furnitureIdx,
          greaterThan(lastCreaseIdx),
          reason: '$corner furniture draws after backWall crease AO',
        );

        final baseboardStrips = bake.canvasScene.shadow
            .whereType<Town3dQuadOp>()
            .where(
              (op) =>
                  op.layer == Town3dDrawLayer.shadow &&
                  op.minZ == 0.0 &&
                  op.maxZ == 0.0 &&
                  op.gradientColors != null,
            )
            .toList();
        expect(
          baseboardStrips.length,
          2,
          reason: '$corner 2 baseboard floor-contact shadow strips',
        );
      }
    });
  });

  group('Town3dBoxOp top-edge bevel highlight', () {
    test('renders subtle warm top-edge highlight inside convex hull without spilling outside', () async {
      final scene = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'box_bevel_test',
          floorSpace: _defaultFloorSpace,
          safeSpots: const {},
          width: 400,
          height: 360,
          scale: 90,
          originY: 40,
          ceilingLampPool: null,
          customGeometry: (e, b, corner, block, spec, targets) {
            b.fastBlock(-0.7, -0.7, 0.0, 0.7, 0.7, 1.2, [90, 96, 110]);
          },
        ),
      );
      final bake = scene.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
      final boxOp = bake.canvasScene.interior.whereType<Town3dBoxOp>().single;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 400, 360));
      final cache = Town3dGpuImageCache();
      addTearDown(cache.dispose);
      final frame = Town3dFrameState(
        bake: bake,
        scene3d: scene,
        cam: [0, 0, 400, 360],
        dynamicPreOps: const [],
        actorOps: const [],
        dynamicPostOps: const [],
        sortedInteriorOps: [boxOp],
        dimLonely: false,
        feedback: _emptyFeedback,
      );
      Town3dRoomCanvasPainter(
        frame3d: () => frame,
        imageCache: cache,
      ).paint(canvas, const Size(400, 360));
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 360);
      final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      final px = bd!.buffer.asUint32List();

      // Compare pixels along the top leading edge (sideAQuad[3]..sideAQuad[2])
      // on a uniform-gray box: edge pixels are strictly brighter/warmer than
      // both top and side interiors due to the warm bevel highlight.
      const flatColor = Color.fromARGB(255, 80, 80, 80);
      final flatBox = Town3dBoxOp(
        layer: boxOp.layer,
        minCx: boxOp.minCx,
        maxCx: boxOp.maxCx,
        minCy: boxOp.minCy,
        maxCy: boxOp.maxCy,
        minZ: boxOp.minZ,
        maxZ: boxOp.maxZ,
        minSx: boxOp.minSx,
        maxSx: boxOp.maxSx,
        minSy: boxOp.minSy,
        maxSy: boxOp.maxSy,
        sortDepth: boxOp.sortDepth,
        order: boxOp.order,
        topQuad: boxOp.topQuad,
        sideAQuad: boxOp.sideAQuad,
        sideBQuad: boxOp.sideBQuad,
        topColor: flatColor,
        sideAColor: flatColor,
        sideBColor: flatColor,
      );
      final flatRec = ui.PictureRecorder();
      final flatCanvas = Canvas(flatRec, const Rect.fromLTWH(0, 0, 400, 360));
      final flatFrame = Town3dFrameState(
        bake: bake,
        scene3d: scene,
        cam: [0, 0, 400, 360],
        dynamicPreOps: const [],
        actorOps: const [],
        dynamicPostOps: const [],
        sortedInteriorOps: [flatBox],
        dimLonely: false,
        feedback: _emptyFeedback,
      );
      Town3dRoomCanvasPainter(
        frame3d: () => flatFrame,
        imageCache: cache,
      ).paint(flatCanvas, const Size(400, 360));
      final flatPic = flatRec.endRecording();
      final flatImg = await flatPic.toImage(400, 360);
      final flatBd = await flatImg.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      flatImg.dispose();
      flatPic.dispose();
      final flatPx = flatBd!.buffer.asUint32List();

      final topCenter = Offset(
        boxOp.topQuad!.map((p) => p.dx).reduce((a, b) => a + b) / 4.0,
        boxOp.topQuad!.map((p) => p.dy).reduce((a, b) => a + b) / 4.0,
      );
      final flatInteriorR =
          flatPx[topCenter.dy.round() * 400 + topCenter.dx.round()] & 0xFF;
      var maxFlatEdgeR = 0;
      for (var t = 0.2; t <= 0.8; t += 0.1) {
        final edgePt = Offset.lerp(
          boxOp.sideAQuad![3],
          boxOp.sideAQuad![2],
          t,
        )!;
        final r = flatPx[edgePt.dy.round() * 400 + edgePt.dx.round()] & 0xFF;
        if (r > maxFlatEdgeR) maxFlatEdgeR = r;
      }
      expect(maxFlatEdgeR, greaterThan(flatInteriorR));

      // Verify bevel never spills outside the box bounding box.
      for (var y = 0; y < 360; y++) {
        for (var x = 0; x < 400; x++) {
          if (x < boxOp.minSx.floor() - 1 ||
              x > boxOp.maxSx.ceil() + 1 ||
              y < boxOp.minSy.floor() - 1 ||
              y > boxOp.maxSy.ceil() + 1) {
            // Backdrop only: top-left corner reference pixel vs far pixel stays clean.
            expect(
              px[y * 400 + x] & 0xFF,
              lessThan(60),
              reason: 'unexpected bright spill at ($x, $y)',
            );
          }
        }
      }
    });
  });

  group('shadowBox directional polygon shadow and floor clipping', () {
    test('emits Town3dShadowPolyOp along (SHADOW_X, SHADOW_Y) and clips floor shadows inside floor polygon', () async {
      final scene = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'shadow_clip_test',
          floorSpace: _defaultFloorSpace,
          safeSpots: const {},
          width: 480,
          height: 420,
          scale: 80,
          originY: 40,
          ceilingLampPool: null,
          shell: const Town3dShell.shop(halfW: 2.0, halfD: 2.0),
          customGeometry: (e, b, corner, block, spec, targets) {
            // Tall box sitting right at the +X/+Y floor edge so its directional
            // shadow projects beyond the floor boundary if unclipped.
            b.shadowBox(1.5, -0.5, 2.0, 0.5, 1.8, 0.3);
          },
        ),
      );
      final bake = scene.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
      final shadowPoly = bake.canvasScene.shadow
          .whereType<Town3dShadowPolyOp>()
          .single;
      expect(shadowPoly.corners.length, inInclusiveRange(4, 6));
      expect(shadowPoly.gradStart, isNotNull);
      expect(shadowPoly.gradEnd, isNotNull);
      expect(shadowPoly.gradEnd!.dx, greaterThan(shadowPoly.gradStart!.dx));

      final floorOp = bake.canvasScene.floor
          .whereType<Town3dTiledFloorOp>()
          .single;
      final floorPoly = floorOp.floorCorners;

      // Render without the shadow op vs with the shadow op to isolate shadow delta.
      final withoutShadowBake = Town3dCornerBake(
        corner: bake.corner,
        block: bake.block,
        projection: bake.projection,
        floorSpace: bake.floorSpace,
        light: bake.light,
        hitTargets: bake.hitTargets,
        doorwayRects: bake.doorwayRects,
        touchRects: bake.touchRects,
        itemRects: bake.itemRects,
        canvasScene: Town3dCanvasScene(
          slab: bake.canvasScene.slab,
          floor: bake.canvasScene.floor,
          shadow: const [],
          interior: const [],
          overlay: const [],
          floorBounds: bake.canvasScene.floorBounds,
        ),
      );
      final withShadowOnlyBake = Town3dCornerBake(
        corner: bake.corner,
        block: bake.block,
        projection: bake.projection,
        floorSpace: bake.floorSpace,
        light: bake.light,
        hitTargets: bake.hitTargets,
        doorwayRects: bake.doorwayRects,
        touchRects: bake.touchRects,
        itemRects: bake.itemRects,
        canvasScene: Town3dCanvasScene(
          slab: bake.canvasScene.slab,
          floor: bake.canvasScene.floor,
          shadow: [shadowPoly],
          interior: const [],
          overlay: const [],
          floorBounds: bake.canvasScene.floorBounds,
        ),
      );

      final pxNoShadow = await rasterize3dBakeForTest(
        withoutShadowBake,
        scene,
        includeDynamic: false,
      );
      final pxWithShadow = await rasterize3dBakeForTest(
        withShadowOnlyBake,
        scene,
        includeDynamic: false,
      );

      var shadowPixelsInside = 0;
      var shadowPixelsOutside = 0;
      for (var y = 0; y < bake.height; y++) {
        for (var x = 0; x < bake.width; x++) {
          final i = y * bake.width + x;
          if (pxNoShadow[i] == pxWithShadow[i]) continue;
          final pt = Offset(x + 0.5, y + 0.5);
          if (_pointInPoly(pt, floorPoly)) {
            shadowPixelsInside++;
          } else if (_minDistToPolyEdge(pt, floorPoly) > 1.5) {
            shadowPixelsOutside++;
          }
        }
      }
      expect(shadowPixelsInside, greaterThan(40));
      expect(shadowPixelsOutside, 0);
    });
  });

  group('Window light shafts and floorSunPatch fallback', () {
    test('windowOpening projects angled panes that vary across morning/midday/afternoon, stay clipped to floor, and vanish at night', () async {
      final winScene = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'window_shaft_test',
          floorSpace: _defaultFloorSpace,
          safeSpots: const {},
          width: 480,
          height: 420,
          scale: 75,
          originY: 40,
          ceilingLampPool: null,
          shell: const Town3dShell.home(halfW: 2.2, halfD: 2.0),
          windowOpening: const Town3dWindowOpeningSpec(
            id: 'test_win',
            touchAreaId: 'test_win',
            minX: -1.6,
            maxX: -0.4,
            minY: -2.04,
            maxY: -1.96,
            minZ: 0.9,
            maxZ: 2.1,
            visibleCorners: {TownRoomCorner.se, TownRoomCorner.sw},
            leftShutterBox: Town3dWorldBox(
              minX: -1.9,
              minY: -2.0,
              minZ: 0.9,
              maxX: -1.62,
              maxY: -1.8,
              maxZ: 2.1,
            ),
            rightShutterBox: Town3dWorldBox(
              minX: -0.38,
              minY: -2.0,
              minZ: 0.9,
              maxX: -0.1,
              maxY: -1.8,
              maxZ: 2.1,
            ),
            standWorld: (x: 0.0, y: -1.2),
          ),
        ),
      );

      // Isolate floor + window light patch with identical light matrix by comparing
      // a no-window clone against the windowed scene on midday/morning/afternoon.
      final noWinScene = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'no_win_ref',
          floorSpace: _defaultFloorSpace,
          safeSpots: const {},
          width: 480,
          height: 420,
          scale: 75,
          originY: 40,
          ceilingLampPool: null,
          shell: const Town3dShell.home(halfW: 2.2, halfD: 2.0),
        ),
      );

      Future<Uint32List> paintFloorOnly(
        Town3dSpecRoomScene s,
        TownTimeBlock block,
      ) async {
        final full = s.bakeFor(block, TownRoomCorner.se);
        final floorOnly = Town3dCornerBake(
          corner: full.corner,
          block: full.block,
          projection: full.projection,
          floorSpace: full.floorSpace,
          light: full.light,
          hitTargets: full.hitTargets,
          doorwayRects: full.doorwayRects,
          touchRects: full.touchRects,
          itemRects: full.itemRects,
          canvasScene: Town3dCanvasScene(
            slab: full.canvasScene.slab,
            floor: full.canvasScene.floor,
            shadow: const [],
            interior: const [],
            overlay: const [],
            floorBounds: full.canvasScene.floorBounds,
          ),
        );
        return rasterize3dBakeForTest(floorOnly, s, includeDynamic: false);
      }

      final morningWin = await paintFloorOnly(winScene, TownTimeBlock.morning);
      final middayWin = await paintFloorOnly(winScene, TownTimeBlock.midday);
      final afternoonWin = await paintFloorOnly(
        winScene,
        TownTimeBlock.afternoon,
      );
      final morningNoWin = await paintFloorOnly(
        noWinScene,
        TownTimeBlock.morning,
      );
      final middayNoWin = await paintFloorOnly(
        noWinScene,
        TownTimeBlock.midday,
      );
      final afternoonNoWin = await paintFloorOnly(
        noWinScene,
        TownTimeBlock.afternoon,
      );
      final nightWin = await paintFloorOnly(winScene, TownTimeBlock.night);
      final nightNoWin = await paintFloorOnly(noWinScene, TownTimeBlock.night);

      // Night omits window sun patch completely.
      expect(nightWin, orderedEquals(nightNoWin));

      // Compare each time block against its own same-time no-window baseline and
      // verify sunlit deltas stay inside floor polygon and shift centroids.
      final floorPoly = winScene
          .bakeFor(TownTimeBlock.midday, TownRoomCorner.se)
          .canvasScene
          .floor
          .whereType<Town3dTiledFloorOp>()
          .single
          .floorCorners;

      Offset sunlitCentroid(
        Uint32List withWin,
        Uint32List withoutWin,
        String label,
      ) {
        var sunlitInside = 0;
        var sunlitOutside = 0;
        var sumX = 0.0;
        var sumY = 0.0;
        for (var y = 0; y < 420; y++) {
          for (var x = 0; x < 480; x++) {
            final i = y * 480 + x;
            if (withWin[i] == withoutWin[i]) continue;
            final pt = Offset(x + 0.5, y + 0.5);
            if (_pointInPoly(pt, floorPoly)) {
              sunlitInside++;
              sumX += pt.dx;
              sumY += pt.dy;
            } else if (_minDistToPolyEdge(pt, floorPoly) > 1.5) {
              sunlitOutside++;
            }
          }
        }
        expect(sunlitInside, greaterThan(100), reason: '$label inside floor');
        expect(sunlitOutside, 0, reason: '$label outside floor');
        return Offset(sumX / sunlitInside, sumY / sunlitInside);
      }

      final morningCentroid = sunlitCentroid(
        morningWin,
        morningNoWin,
        'morning',
      );
      final middayCentroid = sunlitCentroid(middayWin, middayNoWin, 'midday');
      final afternoonCentroid = sunlitCentroid(
        afternoonWin,
        afternoonNoWin,
        'afternoon',
      );

      // Morning, midday, and afternoon project sunlit panes to distinct floor positions.
      expect((morningCentroid - middayCentroid).distance, greaterThan(5.0));
      expect((afternoonCentroid - middayCentroid).distance, greaterThan(5.0));
      expect((morningCentroid - afternoonCentroid).distance, greaterThan(10.0));
    });

    test('family_house_front shutters block window light shaft and invalidate shared Town3dGpuImageCache across closed -> open -> closed, wrong_reset, and flag fallback', () async {
      final frontScene = createTown3dRoomScene(
        'family_house_front',
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      final bake = frontScene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final win = frontScene.windowOpening!;
      final w = bake.width;
      final h = bake.height;

      // Project the shutters' max screen Y and floor polygon so we sample strictly
      // floor pixels below the north wall/shutter silhouette where the window light lands.
      final shutterMaxSy = [
        for (final box in [win.leftShutterBox, win.rightShutterBox])
          for (final x in [box.minX, box.maxX])
            for (final y in [box.minY, box.maxY])
              for (final z in [box.minZ, box.maxZ])
                bake.projection.project(x, y, z).sy,
      ].reduce((a, b) => a > b ? a : b);
      final floorOp = bake.canvasScene.floor.reduce(
        (a, b) =>
            ((a.maxSx - a.minSx) * (a.maxSy - a.minSy)) >=
                ((b.maxSx - b.minSx) * (b.maxSy - b.minSy))
            ? a
            : b,
      );
      final floorPoly = switch (floorOp) {
        Town3dTiledFloorOp op => op.floorCorners,
        Town3dTexturedQuadOp op => [
          op.s0,
          op.s1,
          Offset(
            op.s1.dx + op.s2.dx - op.s0.dx,
            op.s1.dy + op.s2.dy - op.s0.dy,
          ),
          op.s2,
        ],
        Town3dQuadOp op => [op.p0, op.p1, op.p2, op.p3],
        _ => throw StateError('Unexpected floor op: $floorOp'),
      };

      // Sample the projected morning floor-shaft region in front of the north wall
      // (well below shutterMaxSy and clear of wall/shutter geometry).
      Offset projFloor(double wx, double wy) {
        final p = bake.projection.project(wx, wy, 0.0);
        return Offset(p.sx, p.sy);
      }

      final shaftBand = [
        projFloor(-2.7, -1.5),
        projFloor(-1.5, -1.5),
        projFloor(-1.5, -0.5),
        projFloor(-2.7, -0.5),
      ];
      final sampleIndices = <int>[];
      for (var y = shutterMaxSy.ceil() + 8; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final pt = Offset(x + 0.5, y + 0.5);
          if (_pointInPoly(pt, floorPoly) && _pointInPoly(pt, shaftBand)) {
            sampleIndices.add(y * w + x);
          }
        }
      }
      expect(sampleIndices, isNotEmpty);

      final cache = Town3dGpuImageCache();
      addTearDown(cache.dispose);
      Future<Uint32List> paintFront({
        required Map<String, String> propStates,
        required Set<String> activeFlags,
      }) async {
        final preE = Town3dCanvasEngine(bake.projection);
        frontScene.renderDynamicPreActors(
          preE,
          bake,
          activeFlags,
          0,
          propStates: propStates,
        );
        final preOps = preE.ops;
        final dynInterior = [
          for (final op in preOps)
            if (op.layer != Town3dDrawLayer.shadow &&
                op.layer != Town3dDrawLayer.floor &&
                op.layer != Town3dDrawLayer.slab &&
                op.layer != Town3dDrawLayer.overlay)
              op,
        ];
        final frame = Town3dFrameState(
          bake: bake,
          scene3d: frontScene,
          cam: [0, 0, w, h],
          propStates: propStates,
          windowShuttersClosed: win.areShuttersClosed(propStates, activeFlags),
          dynamicPreOps: preOps,
          actorOps: const [],
          dynamicPostOps: const [],
          sortedInteriorOps: mergeDynamicOpsIntoSorted(
            bake.canvasScene.interior,
            dynInterior,
          ),
          dimLonely: false,
          feedback: _emptyFeedback,
        );
        await cache.prewarm(frame.requiredGpuImages);
        final recorder = ui.PictureRecorder();
        Town3dRoomCanvasPainter(
          frame3d: () => frame,
          imageCache: cache,
        ).paint(Canvas(recorder), Size(w.toDouble(), h.toDouble()));
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(w, h);
          try {
            final bd = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            final bytes = bd!.buffer.asUint8List(
              bd.offsetInBytes,
              bd.lengthInBytes,
            );
            return Uint8List.fromList(bytes).buffer.asUint32List(0, w * h);
          } finally {
            image.dispose();
          }
        } finally {
          picture.dispose();
        }
      }

      final closed1 = await paintFront(
        propStates: const {'porch_shutters': 'closed'},
        activeFlags: const {'porch_shutters_closed'},
      );
      final open = await paintFront(
        propStates: const {'porch_shutters': 'open'},
        activeFlags: const {},
      );
      final closed2 = await paintFront(
        propStates: const {'porch_shutters': 'closed'},
        activeFlags: const {'porch_shutters_closed'},
      );
      final wrongReset = await paintFront(
        propStates: const {'porch_shutters': 'wrong_reset'},
        activeFlags: const {},
      );
      final flagOnlyClosed = await paintFront(
        propStates: const {},
        activeFlags: const {'porch_shutters_closed'},
      );

      int floorRedSum(Uint32List px) =>
          sampleIndices.fold<int>(0, (sum, i) => sum + (px[i] & 0xFF));

      // Open shutters cast a brighter sunlit shaft onto the sampled floor region.
      expect(floorRedSum(open), greaterThan(floorRedSum(closed1) + 500));

      // Transitioning closed -> open -> closed on one shared cache restores exact floor pixels.
      final closedSample1 = [for (final i in sampleIndices) closed1[i]];
      final closedSample2 = [for (final i in sampleIndices) closed2[i]];
      final wrongResetSample = [for (final i in sampleIndices) wrongReset[i]];
      final flagSample = [for (final i in sampleIndices) flagOnlyClosed[i]];

      expect(closedSample2, orderedEquals(closedSample1));
      expect(wrongResetSample, orderedEquals(closedSample1));
      expect(flagSample, orderedEquals(closedSample1));
    });

    test(
      'rooms without windowOpening fall back cleanly to floorSunPatch',
      () async {
        final fallbackScene = Town3dSpecRoomScene(
          spec: Town3dRoomSpec(
            roomId: 'sun_fallback_test',
            floorSpace: _defaultFloorSpace,
            safeSpots: const {},
            width: 400,
            height: 360,
            scale: 75,
            originY: 40,
            ceilingLampPool: null,
            shell: const Town3dShell.home(halfW: 2.0, halfD: 2.0),
            floorSunPatch: const (
              centerX: 0.0,
              centerY: 0.0,
              radiusX: 1.0,
              radiusY: 0.8,
            ),
          ),
        );
        final noPatchScene = Town3dSpecRoomScene(
          spec: Town3dRoomSpec(
            roomId: 'sun_none_test',
            floorSpace: _defaultFloorSpace,
            safeSpots: const {},
            width: 400,
            height: 360,
            scale: 75,
            originY: 40,
            ceilingLampPool: null,
            shell: const Town3dShell.home(halfW: 2.0, halfD: 2.0),
          ),
        );

        final withPatch = await rasterize3dBakeForTest(
          fallbackScene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
          fallbackScene,
          includeDynamic: false,
        );
        final withoutPatch = await rasterize3dBakeForTest(
          noPatchScene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
          noPatchScene,
          includeDynamic: false,
        );
        final afternoonPatch = await rasterize3dBakeForTest(
          fallbackScene.bakeFor(TownTimeBlock.afternoon, TownRoomCorner.se),
          fallbackScene,
          includeDynamic: false,
        );
        expect(withPatch, isNot(orderedEquals(withoutPatch)));
        expect(withPatch, isNot(orderedEquals(afternoonPatch)));
      },
    );
  });

  group('Floor grout/plank lines and GPU background picture cache reuse', () {
    test('Town3dTiledFloorOp emits wood-plank (home) and tile-grout (shop) lines and reuses cached ui.Picture', () async {
      final homeScene = Town3dSpecRoomScene(
        spec: const Town3dRoomSpec(
          roomId: 'home_grout',
          floorSpace: _defaultFloorSpace,
          safeSpots: {},
          shell: Town3dShell.home(),
        ),
      );
      final shopScene = Town3dSpecRoomScene(
        spec: const Town3dRoomSpec(
          roomId: 'shop_grout',
          floorSpace: _defaultFloorSpace,
          safeSpots: {},
          shell: Town3dShell.shop(),
        ),
      );

      final homeBake = homeScene.bakeFor(
        TownTimeBlock.midday,
        TownRoomCorner.se,
      );
      final shopBake = shopScene.bakeFor(
        TownTimeBlock.midday,
        TownRoomCorner.se,
      );

      final homeFloor = homeBake.canvasScene.floor
          .whereType<Town3dTiledFloorOp>()
          .single;
      final shopFloor = shopBake.canvasScene.floor
          .whereType<Town3dTiledFloorOp>()
          .single;

      expect(homeFloor.groutLines, isNotEmpty);
      expect(homeFloor.groutColor, isNotNull);
      expect(homeFloor.groutWidth, closeTo(0.85, 1e-6));

      expect(shopFloor.groutLines, isNotEmpty);
      expect(shopFloor.groutColor, isNotNull);
      expect(shopFloor.groutWidth, closeTo(0.9, 1e-6));

      // Verify Town3dGpuImageCache reuses exact same ui.Picture across paints.
      final cache = Town3dGpuImageCache();
      addTearDown(cache.dispose);
      final frame = Town3dFrameState(
        bake: homeBake,
        scene3d: homeScene,
        cam: [0, 0, homeBake.width, homeBake.height],
        dynamicPreOps: const [],
        actorOps: const [],
        dynamicPostOps: const [],
        sortedInteriorOps: homeBake.canvasScene.interior,
        dimLonely: false,
        feedback: _emptyFeedback,
      );

      void paintOnce() {
        final recorder = ui.PictureRecorder();
        Town3dRoomCanvasPainter(
          frame3d: () => frame,
          imageCache: cache,
        ).paint(Canvas(recorder), const Size(320, 270));
        recorder.endRecording().dispose();
      }

      paintOnce();
      final firstBg = cache.cachedBackground;
      expect(firstBg, isNotNull);
      paintOnce();
      expect(cache.cachedBackground, same(firstBg));
    });

    test(
      'Town3dShell guards non-positive and non-finite tileSize without hanging',
      () {
        for (final badSize in const [0.0, -0.5, double.nan]) {
          for (final shell in [
            Town3dShell.home(tileSize: badSize),
            Town3dShell.shop(tileSize: badSize),
            Town3dShell.outdoor(tileSize: badSize),
          ]) {
            final scene = Town3dSpecRoomScene(
              spec: Town3dRoomSpec(
                roomId: 'bad_tile_size',
                floorSpace: _defaultFloorSpace,
                safeSpots: const {},
                shell: shell,
              ),
            );
            final bake = scene.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
            final floorOp = bake.canvasScene.floor
                .whereType<Town3dTiledFloorOp>()
                .single;
            expect(floorOp.floorCorners, hasLength(4));
          }
        }
      },
    );
  });

  group('CharacterCompositor premultiplied bilinear sampling', () {
    test('produces smooth fractional edge alpha without dark halo, exact uniform interior, and honors minDstY & skipOutlineIndex', () {
      const w = 12;
      const h = 12;
      // Palette: 0 = transparent, 1 = dark outline (RGB 10,10,10), 2 = pure bright red (RGB 255,40,20).
      final palette = Uint32List.fromList([
        0,
        _packAbgr(255, 10, 10, 10),
        _packAbgr(255, 255, 40, 20),
      ]);
      final src = Uint8List(w * h);
      // 4x4 block at x=4..7, y=4..7 with outline index 1 on top row (y=4) and bright red (2) on y=5..7.
      for (var y = 4; y <= 7; y++) {
        for (var x = 4; x <= 7; x++) {
          src[y * w + x] = y == 4 ? 1 : 2;
        }
      }

      // 1. Fractional target shift with explicit bilinear: true produces smooth AA
      // edge with un-darkened RGB (zero dark halo against transparent neighbors).
      final dst = Uint32List(w * h);
      CharacterCompositor.compositeScaledForTest(
        dst: dst,
        w: w,
        h: h,
        srcIndices: src,
        srcPalette: palette,
        targetX: 6.5,
        targetY: 6.5,
        sourceX: 6.0,
        sourceY: 6.0,
        scale: 1.0,
        skipOutlineIndex: true,
        bilinear: true,
      );

      // 1b. Legacy w <= 64 defaults to crisp nearest-neighbor pixel-art compositing.
      final nnDst = Uint32List(w * h);
      CharacterCompositor.compositeScaledForTest(
        dst: nnDst,
        w: w,
        h: h,
        srcIndices: src,
        srcPalette: palette,
        targetX: 6.5,
        targetY: 6.5,
        sourceX: 6.0,
        sourceY: 6.0,
        scale: 1.0,
        skipOutlineIndex: true,
      );
      expect(
        nnDst.every((c) => c == 0 || ((c >>> 24) & 0xFF) == 255),
        isTrue,
        reason:
            'w <= 64 defaults to crisp nearest-neighbor without partial alpha',
      );

      // 1c. HD w > 64 defaults to smooth premultiplied bilinear sampling.
      const hdW = 72;
      const hdH = 12;
      final hdSrc = Uint8List(hdW * hdH);
      for (var y = 4; y <= 7; y++) {
        for (var x = 4; x <= 7; x++) {
          hdSrc[y * hdW + x] = y == 4 ? 1 : 2;
        }
      }
      final hdDst = Uint32List(hdW * hdH);
      CharacterCompositor.compositeScaledForTest(
        dst: hdDst,
        w: hdW,
        h: hdH,
        srcIndices: hdSrc,
        srcPalette: palette,
        targetX: 6.5,
        targetY: 6.5,
        sourceX: 6.0,
        sourceY: 6.0,
        scale: 1.0,
        skipOutlineIndex: true,
      );
      expect(
        hdDst.any((c) {
          final a = (c >>> 24) & 0xFF;
          return a > 0 && a < 255;
        }),
        isTrue,
        reason: 'w > 64 defaults to smooth premultiplied bilinear sampling',
      );

      // With skipOutlineIndex: true, row y=4 (index 1) must be ignored everywhere.
      // Let's check pixels where y=5..7 blend with transparent exterior:
      var foundFractionalAlpha = false;
      var foundExactInterior = false;
      for (var py = 0; py < h; py++) {
        for (var px = 0; px < w; px++) {
          final c = dst[py * w + px];
          final a = (c >>> 24) & 0xFF;
          if (a == 0) continue;
          final r = c & 0xFF;
          final g = (c >>> 8) & 0xFF;
          final b = (c >>> 16) & 0xFF;
          if (a > 0 && a < 255) {
            foundFractionalAlpha = true;
            // Zero dark halo: un-premultiplied RGB remains pure (255, 40, 20),
            // never darkened toward (0,0,0) or outline (10,10,10).
            expect(r, 255);
            expect(g, 40);
            expect(b, 20);
          } else if (a == 255) {
            foundExactInterior = true;
            expect(c, palette[2]);
          }
        }
      }
      expect(foundFractionalAlpha, isTrue);
      expect(foundExactInterior, isTrue);

      // 2. Verify minDstY clips upper rows cleanly.
      final clippedDst = Uint32List(w * h);
      CharacterCompositor.compositeScaledForTest(
        dst: clippedDst,
        w: w,
        h: h,
        srcIndices: src,
        srcPalette: palette,
        targetX: 6.5,
        targetY: 6.5,
        sourceX: 6.0,
        sourceY: 6.0,
        scale: 1.0,
        minDstY: 7,
        bilinear: true,
      );
      for (var py = 0; py < 7; py++) {
        for (var px = 0; px < w; px++) {
          expect(clippedDst[py * w + px], 0);
        }
      }
      expect(clippedDst.any((c) => c != 0), isTrue);
    });

    test('HD 144x192 compose8 with cap + hair + glasses + backpack succeeds cleanly', () {
      expect(angledCreators.cellWidth, 144);
      expect(angledCreators.cellHeight, 192);
      final appearance = CreatorCatalog.defaultKidAppearance.copyWith(
        hairId: 'hair_fade',
        gearIds: const ['acc_cap', 'acc_glasses_round', 'acc_backpack'],
      );
      for (final dir in CharacterDirection8.values) {
        final px = CharacterCompositor.compose8(
          pack: angledCreators,
          rawAppearance: appearance,
          direction: dir,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        expect(px.length, 144 * 192);
        expect(px.any((c) => (c >>> 24) > 0), isTrue, reason: '$dir non-empty');
      }
    });
  });
}
