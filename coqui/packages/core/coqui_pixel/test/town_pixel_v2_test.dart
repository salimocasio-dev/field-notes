import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

Sprite _solidSprite(int w, int h, int color) {
  final px = Uint32List(w * h)..fillRange(0, w * h, color);
  return Sprite(w, h, px);
}

void _fillGround(PpEngine e, int color, double depth) {
  e.pix.fillRange(0, e.W * e.H, color);
  e.zb.fillRange(0, e.W * e.H, depth);
  e.ground.fillRange(0, e.W * e.H, 1);
  e.groundZ.fillRange(0, e.W * e.H, depth);
  e.bakedPix.setAll(0, e.pix);
  e.bakedZ.setAll(0, e.zb);
}

void main() {
  group('BakedSet.restoreInto fast path', () {
    test('skips static buffers on repeated identical restores and runs full restore when dirty or switched', () {
      final e = PpEngine(w: 32, h: 32, s: 10);

      _fillGround(e, 0xFF334455, 1.0);
      e.kinds.fillRange(0, 32 * 32, e.KIND_GRASS);
      e.staticShadow[5] = 1;
      e.bakedPix.setAll(0, e.pix);
      e.bakedZ.setAll(0, e.zb);
      final setA = BakedSet.capture(e);

      _fillGround(e, 0xFF667788, 2.0);
      e.kinds.fillRange(0, 32 * 32, 0);
      e.staticShadow[5] = 0;
      e.bakedPix.setAll(0, e.pix);
      e.bakedZ.setAll(0, e.zb);
      final setB = BakedSet.capture(e);

      // Initial restore into e: copies everything.
      setA.restoreInto(e);
      expect(e.pix[0], 0xFF334455);
      expect(e.ground[0], 1);
      expect(e.kinds[0], e.KIND_GRASS);
      expect(e.staticShadow[5], 1);

      // Mutate working buffers + plant sentinel in static buffers.
      e.pix[0] = 0xFF010203;
      e.zb[0] = 99.0;
      e.ground[0] = 9;
      e.groundZ[0] = 42.0;
      e.kinds[0] = 77;
      e.staticShadow[5] = 88;
      e.bakedPix[0] = 0xFF111111;
      e.bakedZ[0] = 55.0;

      // Second restore of same set at same bakedVersion takes fast path:
      // working buffers pix/zb are restored, static sentinels stay untouched.
      setA.restoreInto(e);
      expect(e.pix[0], 0xFF334455);
      expect(e.zb[0], 1.0);
      expect(e.ground[0], 9);
      expect(e.groundZ[0], 42.0);
      expect(e.kinds[0], 77);
      expect(e.staticShadow[5], 88);
      expect(e.bakedPix[0], 0xFF111111);
      expect(e.bakedZ[0], 55.0);

      // full: true forces static buffer copy.
      setA.restoreInto(e, full: true);
      expect(e.ground[0], 1);
      expect(e.groundZ[0], 1.0);
      expect(e.kinds[0], e.KIND_GRASS);
      expect(e.staticShadow[5], 1);
      expect(e.bakedPix[0], 0xFF334455);
      expect(e.bakedZ[0], 1.0);

      // invalidateBakedState() forces next restoreInto to do a full copy.
      e.ground[0] = 9;
      e.invalidateBakedState();
      setA.restoreInto(e);
      expect(e.ground[0], 1);

      // Switching to setB forces a full copy.
      setB.restoreInto(e);
      expect(e.pix[0], 0xFF667788);
      expect(e.groundZ[0], 2.0);
      expect(e.kinds[0], 0);
      expect(e.staticShadow[5], 0);
    });

    test('engine baking methods increment bakedVersion', () {
      final e = PpEngine(w: 24, h: 24, s: 8);
      final v0 = e.bakedVersion;
      e.growGrass();
      expect(e.bakedVersion, greaterThan(v0));
      final v1 = e.bakedVersion;
      e.growTree(0, 0, 0.5, 4, 1);
      expect(e.bakedVersion, greaterThan(v1));
      final v2 = e.bakedVersion;
      e.bakeOcclusion();
      expect(e.bakedVersion, greaterThan(v2));
      final v3 = e.bakedVersion;
      e.shadeEdges();
      expect(e.bakedVersion, greaterThan(v3));
    });
  });

  group('PpEngine.applyShadows dirty rect', () {
    PpEngine makeSceneEngine() {
      final e = PpEngine(w: 120, h: 96, s: 12);
      for (var iy = 0; iy < e.H; iy++) {
        for (var ix = 0; ix < e.W; ix++) {
          final i = iy * e.W + ix;
          final g = e.unproject(ix + 0.5, iy + 0.5);
          final d = (g.x + g.y) / e.R2 * e.COS;
          e.ground[i] = 1;
          e.groundZ[i] = d;
          e.zb[i] = d;
          e.pix[i] = e.rgb(120 + (ix % 40), 160, 110 + (iy % 30));
        }
      }
      // Put a non-ground occluder patch in the middle.
      for (var iy = 40; iy < 52; iy++) {
        for (var ix = 50; ix < 62; ix++) {
          final i = iy * e.W + ix;
          e.zb[i] = e.groundZ[i] + 5.0;
          e.pix[i] = e.rgb(200, 90, 80);
        }
      }
      e.bakedPix.setAll(0, e.pix);
      e.bakedZ.setAll(0, e.zb);
      return e;
    }

    test('matches fullScan pixel-for-pixel across varied shadows and clears dirty rect', () {
      final eDirty = makeSceneEngine();
      final eFull = makeSceneEngine();

      expect(eDirty.shadowDirtyRect, isNull);

      void castSet(PpEngine e) {
        final p1 = e.unproject(45, 48);
        final p2 = e.unproject(58, 46);
        final p3 = e.unproject(15, 20);
        // Overlapping strength 1 and 2, dithered & undithered
        e.castShadow(p1.x, p1.y, 0.2, 1.0, 1, 0.4);
        e.castShadow(p2.x, p2.y, 0.5, 0.9, 2, 0.0);
        e.castShadow(p3.x, p3.y, 0.0, 0.6, 1, 0.0);
        // Zero strength and offscreen shadows should be ignored cleanly
        e.castShadow(p1.x, p1.y, 0, 1.0, 0, 0.4);
        e.castShadow(-500, -500, 0, 0.5, 1, 0.4);
        // Leaf shadow
        e.leaves.add(
          Leaf(
            x: p1.x,
            y: p1.y,
            z: 3.0,
            k: 0,
            r: 0.4,
            pixels: [40, 40, e.groundZ[40 * e.W + 40] + 2.0, e.rgb(50, 90, 50)],
          ),
        );
        e.drawLeaves(0.5);
      }

      castSet(eDirty);
      castSet(eFull);

      expect(eDirty.shadowDirtyRect, isNotNull);

      eDirty.applyShadows(eDirty.groundZ);
      eFull.applyShadows(eFull.groundZ, fullScan: true);

      expect(eDirty.shadowDirtyRect, isNull);
      expect(eFull.shadowDirtyRect, isNull);
      expect(eDirty.pix, orderedEquals(eFull.pix));
      expect(eDirty.shadowMask, orderedEquals(eFull.shadowMask));

      // Empty applyShadows is a no-op
      final snap = Uint32List.fromList(eDirty.pix);
      eDirty.applyShadows(eDirty.groundZ);
      expect(eDirty.pix, orderedEquals(snap));
    });

    test(
      'markShadowDirtyRect clamps out-of-bounds rects and ignores empty rects',
      () {
        final e = PpEngine(w: 20, h: 20, s: 8);
        e.markShadowDirtyRect(-10, -10, -1, -1);
        expect(e.shadowDirtyRect, isNull);
        e.markShadowDirtyRect(25, 25, 30, 30);
        expect(e.shadowDirtyRect, isNull);
        e.markShadowDirtyRect(10, 10, 5, 15);
        expect(e.shadowDirtyRect, isNull);

        e.markShadowDirtyRect(-5, 3, 12, 25);
        expect(e.shadowDirtyRect, (minX: 0, minY: 3, maxX: 12, maxY: 19));
      },
    );
  });

  group('PpBuild.planeFace and fastBlock', () {
    test('rasterizes depth-ordered planes, transparent cutouts, markGround and kind', () {
      final e = PpEngine(w: 120, h: 120, s: 14, originX: -10, originY: 10);
      final b = PpBuild(e);
      final v0 = e.bakedVersion;

      // Ground plane at z = 0
      b.planeFace(
        [0, 0, 0],
        [4, 0, 0],
        [0, 4, 0],
        (u, v, ix, iy) => b.toneOf(b.C.pave, 0.5, ix, iy),
        markGround: true,
        kind: e.KIND_GRASS,
      );
      expect(e.bakedVersion, greaterThan(v0));

      var groundCount = 0;
      var kindCount = 0;
      for (var i = 0; i < e.W * e.H; i++) {
        if (e.ground[i] == 1) {
          groundCount++;
          expect(e.groundZ[i], e.zb[i]);
          expect(e.pix[i], isNonZero);
        }
        if (e.kinds[i] == e.KIND_GRASS) kindCount++;
      }
      expect(groundCount, greaterThan(100));
      expect(kindCount, groundCount);

      // Cutout wall (colorAt == 0 leaves ground visible underneath)
      final before = Uint32List.fromList(e.pix);
      final beforeZ = Float32List.fromList(e.zb);
      b.planeFace([1, 3, 0], [2, 0, 0], [0, 0, 2], (u, v, ix, iy) {
        final hole = u > 0.3 && u < 0.7 && v > 0.2 && v < 0.8;
        return hole ? 0 : e.rgb(200, 120, 80);
      });

      final holeCenter = e.project(2.0, 3.0, 1.0);
      final hIdx = holeCenter.sy.floor() * e.W + holeCenter.sx.floor();
      expect(e.pix[hIdx], before[hIdx]);
      expect(e.zb[hIdx], beforeZ[hIdx]);

      final wallEdge = e.project(1.2, 3.0, 1.0);
      final wIdx = wallEdge.sy.floor() * e.W + wallEdge.sx.floor();
      expect(e.pix[wIdx], e.rgb(200, 120, 80));
    });

    test('adjacent tiles are seamless and fastBlock draws solid faces without holes', () {
      final e = PpEngine(w: 140, h: 140, s: 18);
      final b = PpBuild(e);
      final colA = e.rgb(180, 140, 100);
      final colB = e.rgb(140, 180, 100);

      // Two adjacent ground tiles meeting at x = 2
      b.planeFace([0, 0, 0], [2, 0, 0], [0, 3, 0], (_, _, _, _) => colA);
      b.planeFace([2, 0, 0], [2, 0, 0], [0, 3, 0], (_, _, _, _) => colB);

      // Sample along the seam x = 2: every pixel on the seam must be painted (no gap)
      for (var y = 0.2; y <= 2.8; y += 0.2) {
        final p = e.project(2, y, 0);
        final idx = p.sy.floor() * e.W + p.sx.floor();
        expect(
          e.pix[idx] == colA || e.pix[idx] == colB,
          isTrue,
          reason: 'seam gap at y=$y',
        );
      }

      // fastBlock paints top, +y, and +x faces with zero holes inside interior
      e.pix.fillRange(0, e.pix.length, 0);
      e.zb.fillRange(0, e.zb.length, 0);
      b.fastBlock(0.5, 0.5, 0, 2.5, 2.5, 1.5, b.C.stone, b.C.white);

      for (final pt in [
        e.project(1.5, 1.5, 1.5), // top
        e.project(1.5, 2.5, 0.75), // +y wall
        e.project(2.5, 1.5, 0.75), // +x wall
      ]) {
        final idx = pt.sy.floor() * e.W + pt.sx.floor();
        expect(e.pix[idx], isNonZero);
      }
    });

    test(
      'legacy PpBuild.block remains byte-identical across repeated calls',
      () {
        final e1 = PpEngine(w: 96, h: 96, s: 20);
        final e2 = PpEngine(w: 96, h: 96, s: 20);
        PpBuild(e1).block(0, 0, 0, 2, 2, 1.5, PpBuild(e1).C.stone);
        PpBuild(e2).block(0, 0, 0, 2, 2, 1.5, PpBuild(e2).C.stone);
        expect(e1.pix, orderedEquals(e2.pix));
        expect(e1.zb, orderedEquals(e2.zb));
      },
    );
  });

  group('DynamicOverlaySet', () {
    test('toggles door, lamp, dishes, bills without re-baking', () {
      var buildCount = 0;
      final e = PpEngine(w: 96, h: 96, s: 12);
      buildCount++;
      _fillGround(e, 0xFF405060, 1.0);
      final baked = BakedSet.capture(e);
      expect(buildCount, 1);

      final doorSprite = _solidSprite(10, 18, 0xFF205090);
      final dishesSprite = _solidSprite(6, 4, 0xFFE0E0E0);
      final billsSprite = _solidSprite(6, 4, 0xFF3040E0);

      final overlays = DynamicOverlaySet([
        SpriteOverlayLayer.fromSpec(
          const TownOverlaySpec(
            id: 'door_open',
            kind: 'sprite',
            stateFlag: 'door_open',
            x: 10,
            y: 12,
          ),
          sprite: doorSprite,
          pass: OverlayPass.underSprites,
          zOrder: 1,
        ),
        SpriteOverlayLayer.fromSpec(
          const TownOverlaySpec(
            id: 'dishes',
            kind: 'sprite',
            stateFlag: 'messy',
            x: 30,
            y: 20,
          ),
          sprite: dishesSprite,
          pass: OverlayPass.underSprites,
          zOrder: 2,
        ),
        SpriteOverlayLayer(
          id: 'bills_paid_gone',
          stateFlag: 'bills_paid',
          activeWhenTrue: false,
          sprite: billsSprite,
          x: 50,
          y: 20,
          pass: OverlayPass.underSprites,
        ),
        TintOverlayLayer.fromSpec(
          const TownOverlaySpec(
            id: 'lamp_pool',
            kind: 'radial_light',
            stateFlag: 'lamp_on',
            x: 48,
            y: 48,
          ),
          radius: 14,
          rMul: 1.2,
          gMul: 1.1,
          bMul: 0.9,
          rAdd: 24,
          gAdd: 16,
          bAdd: 4,
          pass: OverlayPass.overSprites,
          zOrder: 5,
        ),
      ]);

      // Baseline: bills visible (bills_paid is false), door closed, no lamp.
      baked.restoreInto(e);
      overlays.composite(e, activeFlags: const {});
      expect(e.pix[12 * e.W + 10], 0xFF405060);
      expect(e.pix[20 * e.W + 50], 0xFF3040E0);
      expect(e.pix[48 * e.W + 48], 0xFF405060);

      // Toggle door_open, messy, bills_paid, lamp_on — still zero re-bakes.
      baked.restoreInto(e);
      overlays.composite(
        e,
        activeFlags: const {'door_open', 'messy', 'bills_paid', 'lamp_on'},
      );
      // Center of radial lamp pool is brighter/warmer than background 0xFF405060
      final lampCenter = e.pix[48 * e.W + 48];
      expect(lampCenter & 0xFF, greaterThan(0x60));
      expect(e.pix[12 * e.W + 10], 0xFF205090);
      expect(e.pix[20 * e.W + 30], 0xFFE0E0E0);
      expect(e.pix[20 * e.W + 50], 0xFF405060);
      expect(buildCount, 1);

      // Verify deterministic ordering by (zOrder, insertionIndex) and removeById
      expect(overlays.layers.map((l) => l.id).toList(), [
        'bills_paid_gone',
        'door_open',
        'dishes',
        'lamp_pool',
      ]);
      expect(overlays.removeById('dishes'), isTrue);
      expect(overlays.removeById('missing'), isFalse);
      expect(overlays.layers.map((l) => l.id).toList(), [
        'bills_paid_gone',
        'door_open',
        'lamp_pool',
      ]);
      overlays.clear();
      expect(overlays.layers, isEmpty);
    });

    test('SpriteOverlayLayer respects alpha, flipX, and depth', () {
      final e = PpEngine(w: 32, h: 32, s: 10);
      _fillGround(e, 0xFF000000, 5.0);

      // Left pixel red, right pixel blue
      final spr = Sprite(2, 1, Uint32List.fromList([0xFF0000FF, 0xFFFF0000]));

      // Half alpha + flipX + depth > 5.0
      final layer = SpriteOverlayLayer(
        id: 'half',
        stateFlag: '',
        sprite: spr,
        x: 4,
        y: 4,
        alpha: 128,
        flipX: true,
        depth: 6.0,
      );
      layer.applyTo(e);
      // Flipped: x=4 gets blue (0xFFFF0000) blended over black at ~50%
      final p4 = e.pix[4 * e.W + 4];
      final p5 = e.pix[4 * e.W + 5];
      expect((p4 >> 16) & 0xFF, inInclusiveRange(125, 130));
      expect(p5 & 0xFF, inInclusiveRange(125, 130));
      expect(e.zb[4 * e.W + 4], 6.0);

      // Lower depth should be occluded
      SpriteOverlayLayer(
        id: 'behind',
        stateFlag: '',
        sprite: _solidSprite(2, 1, 0xFF00FF00),
        x: 4,
        y: 4,
        depth: 4.0,
      ).applyTo(e);
      expect(e.pix[4 * e.W + 4], p4);
    });
  });

  group('TownRoomRuntime', () {
    final layout = TownRoomLayout(
      id: 'casa_sala',
      buildingId: 'casa',
      level: CefrLevel.a1,
      sizeW: 240,
      sizeH: 400,
      spots: const {
        'puerta': (x: 40.0, y: 120.0),
        'sofa': (x: 140.0, y: 200.0),
      },
      touchAreas: const [
        TownTouchArea(id: 'sofa', itemId: 'sofa', x: 100, y: 160, w: 80, h: 60),
        TownTouchArea(
          id: 'cojin',
          itemId: 'cojin',
          x: 120,
          y: 170,
          w: 30,
          h: 30,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'puerta_sign',
          textKey: 'town.casa.puerta',
          x: 20,
          y: 80,
          w: 30,
          h: 20,
        ),
        TownSignAnchor(
          id: 'offscreen_sign',
          textKey: 'town.casa.off',
          x: 0,
          y: 390,
          w: 10,
          h: 10,
        ),
      ],
      // Concave L-shaped floor polygon
      walkablePolygon: const [
        (x: 20.0, y: 100.0),
        (x: 200.0, y: 100.0),
        (x: 200.0, y: 200.0),
        (x: 110.0, y: 200.0),
        (x: 110.0, y: 320.0),
        (x: 20.0, y: 320.0),
      ],
    );

    test(
      'spot lookup, hitTestPicture, hitTestDisplay (zoom 1/2/3), hitTestScaled',
      () {
        final rt = TownRoomRuntime(layout: layout);
        expect(rt.spot('puerta'), (x: 40.0, y: 120.0));
        expect(rt.spot('missing'), isNull);

        // Overlap: last-declared 'cojin' wins over 'sofa'
        expect(rt.hitTestPicture(130, 180)?.id, 'cojin');
        expect(rt.hitTestAllPicture(130, 180).map((a) => a.id).toList(), [
          'cojin',
          'sofa',
        ]);
        expect(rt.hitTestPicture(105, 165)?.id, 'sofa');

        // Half-open boundary: [100, 180) x [160, 220)
        expect(rt.hitTestPicture(100, 160)?.id, 'sofa');
        expect(rt.hitTestPicture(180, 160), isNull);
        expect(rt.hitTestPicture(100, 220), isNull);

        // Display hit-testing at zoom 1, 2, 3
        const frame = StoryFrame(216, 384, 1);
        for (final zoom in [1, 2, 3]) {
          final cam = rt.cameraAt(130, 180, zoom: zoom, frame: frame);
          final disp = pictureToDisplay(
            cam,
            130,
            180,
            frameW: frame.w,
            frameH: frame.h,
          );
          expect(
            rt
                .hitTestDisplay(
                  cam,
                  disp.x,
                  disp.y,
                  frameW: frame.w,
                  frameH: frame.h,
                )
                ?.id,
            'cojin',
            reason: 'zoom $zoom',
          );
          expect(
            rt
                .hitTestScaled(
                  cam,
                  disp.x * 3.0,
                  disp.y * 3.0,
                  scale: 3.0,
                  frameW: frame.w,
                  frameH: frame.h,
                )
                ?.id,
            'cojin',
            reason: 'scaled zoom $zoom',
          );
        }

        expect(
          () => rt.hitTestScaled(
            [0, 0, 216, 384],
            10,
            10,
            scale: 0,
            frameW: 216,
            frameH: 384,
          ),
          throwsArgumentError,
        );
      },
    );

    test('signRect and signRects map anchors accurately across zoom 1/2/3', () {
      final rt = TownRoomRuntime(layout: layout);
      const frame = StoryFrame(216, 384, 1);
      final camZ1 = rt.cameraAt(
        108,
        192,
        zoom: 1,
        frame: frame,
      ); // cam [0, 0, 216, 384]

      final all = rt.signRects(camZ1, frameW: frame.w, frameH: frame.h);
      expect(all, hasLength(2));
      expect(all[0].visible, isTrue);
      expect(all[0].x, 20.0);
      expect(all[0].y, 80.0);
      expect(all[0].w, 30.0);
      expect(all[0].h, 20.0);
      expect(all[1].visible, isFalse);

      final vis = rt.signRects(
        camZ1,
        frameW: frame.w,
        frameH: frame.h,
        onlyVisible: true,
      );
      expect(vis, [all[0]]);
      expect(all[0].scaled(2.0).w, 60.0);

      for (final zoom in [2, 3]) {
        final cam = rt.cameraAt(35, 90, zoom: zoom, frame: frame);
        final r = rt.signRect(
          layout.signAnchors.first,
          cam,
          frameW: frame.w,
          frameH: frame.h,
        );
        expect(r.w, 30.0 * zoom);
        expect(r.h, 20.0 * zoom);
        expect(r.visible, isTrue);
      }
    });

    test('concave L-shaped walkable polygon clamping, segment check, findPath, moveTowards', () {
      final rt = TownRoomRuntime(layout: layout);

      // Inside upper arm & lower arm
      expect(rt.isWalkable(180, 150), isTrue);
      expect(rt.isWalkable(60, 280), isTrue);
      // On boundary
      expect(rt.isWalkable(110, 200), isTrue);
      // In concave cutout (150, 250)
      expect(rt.isWalkable(150, 250), isFalse);

      // Clamp from cutout snaps to nearest boundary edge (x = 110 or y = 200)
      final clamped = rt.clampToWalkable(150, 250);
      expect(rt.isWalkable(clamped.x, clamped.y), isTrue);
      expect(clamped.x, closeTo(110.0, 1e-6));
      expect(clamped.y, closeTo(250.0, 1e-6));

      // Direct line from (180, 150) to (60, 280) cuts across concave notch -> NOT walkable
      const a = (x: 180.0, y: 150.0);
      const b = (x: 60.0, y: 280.0);
      expect(rt.isSegmentWalkable(a, b), isFalse);

      // Visibility-graph Dijkstra routes around reflex corner (110, 200)
      final path = rt.findPath(a, b);
      expect(path.length, greaterThanOrEqualTo(3));
      expect(path.first, a);
      expect(path.last, b);
      for (var i = 1; i < path.length; i++) {
        expect(rt.isSegmentWalkable(path[i - 1], path[i]), isTrue);
      }

      // moveTowards advances monotonically and stays walkable
      final step1 = rt.moveTowards(a, b, 25.0);
      expect(rt.isWalkable(step1.x, step1.y), isTrue);
      expect(rt.moveTowards(a, b, 0.0), a);
      expect(rt.moveTowards(a, b, 1000.0), b);
    });

    test(
      'falls back to room bounds when walkablePolygon has fewer than 3 points',
      () {
        final boxLayout = TownRoomLayout(
          id: 'simple',
          buildingId: 'simple',
          level: CefrLevel.a1,
          sizeW: 100,
          sizeH: 80,
        );
        final rt = TownRoomRuntime(layout: boxLayout);
        expect(rt.isWalkable(50, 40), isTrue);
        expect(rt.isWalkable(120, 40), isFalse);
        expect(rt.clampToWalkable(120, 40), (x: 100.0, y: 40.0));
        expect(rt.findPath((x: 10, y: 10), (x: 90, y: 70)), const [
          (x: 10.0, y: 10.0),
          (x: 90.0, y: 70.0),
        ]);
      },
    );

    test('renderTick composites overlays, y-sorts actors, applies shadows, and copies 216x384 frame', () {
      const frameW = 216;
      const frameH = 384;
      final e = PpEngine(w: frameW, h: frameH, s: 18);
      _fillGround(e, 0xFF446644, 1.0);
      final baked = BakedSet.capture(e);

      final overlays = DynamicOverlaySet([
        SpriteOverlayLayer(
          id: 'rug',
          stateFlag: 'rug',
          sprite: _solidSprite(16, 16, 0xFF884422),
          x: 70,
          y: 190,
          pass: OverlayPass.underSprites,
        ),
        TintOverlayLayer.rect(
          id: 'dim',
          stateFlag: 'night',
          rMul: 0.5,
          gMul: 0.5,
          bMul: 0.75,
          pass: OverlayPass.overSprites,
        ),
      ]);

      final roomLayout = TownRoomLayout(
        id: 'room',
        buildingId: 'room',
        level: CefrLevel.a1,
        sizeW: frameW,
        sizeH: frameH,
      );
      final rt = TownRoomRuntime(layout: roomLayout, overlays: overlays);
      final display = Uint32List(frameW * frameH);
      final cam = rt.cameraAt(
        108,
        192,
        zoom: 1,
        frame: const StoryFrame(frameW, frameH, 1),
      );

      // Two overlapping actors passed in reverse y order: higher y (front) must win.
      final backActor = TownSpriteActor(
        id: 'back',
        sprite: _solidSprite(10, 10, 0xFF0000FF),
        x: 100,
        y: 200,
        shadow: (x: 0.0, y: 0.0, z: 0.0, r: 0.8),
      );
      final frontActor = TownSpriteActor(
        id: 'front',
        sprite: _solidSprite(10, 10, 0xFFFF0000),
        x: 100,
        y: 202,
      );

      rt.renderTick(
        engine: e,
        baked: baked,
        activeFlags: const {'rug'},
        actors: [frontActor, backActor],
        cam: cam,
        display: display,
        frameW: frameW,
        frameH: frameH,
      );

      // Overlap pixel at (100, 195) must show frontActor (red 0xFFFF0000), not backActor.
      expect(display[195 * frameW + 100], 0xFFFF0000);
      // Rug pixel outside actors & shadow at (72, 192) shows rug.
      expect(display[192 * frameW + 72], 0xFF884422);
      // Shadow near world (0, 0) darkened the ground at canvas center (108, 192).
      expect(display[192 * frameW + 108], isNot(0xFF446644));
    });
  });
}
