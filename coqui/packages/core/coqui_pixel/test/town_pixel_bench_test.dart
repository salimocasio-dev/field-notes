@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

Sprite _characterSprite(int w, int h, int color) {
  final px = Uint32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final inside = (x - w / 2).abs() < w * 0.38 && y >= 2;
      if (inside) px[y * w + x] = color;
    }
  }
  return Sprite(w, h, px);
}

void main() {
  test('overlay toggle + composite stays under 1.0 ms average without re-baking', () {
    const w = 216;
    const h = 384;
    var buildCount = 0;

    final e = PpEngine(w: w, h: h, s: 18, originY: 36);
    final b = PpBuild(e);

    void buildSet() {
      buildCount++;
      b.planeFace(
        [-4, -4, 0],
        [10, 0, 0],
        [0, 10, 0],
        (u, v, ix, iy) => b.toneOf(b.C.pave, 0.55, ix, iy),
        markGround: true,
      );
      b.fastBlock(-3, -3, 0, -1, 4, 2.5, b.C.stone, b.C.white);
      e.bakeOcclusion();
      e.shadeEdges();
      e.bakedPix.setAll(0, e.pix);
      e.bakedZ.setAll(0, e.zb);
    }

    buildSet();
    final baked = BakedSet.capture(e);
    expect(buildCount, 1);

    final doorOpen = _characterSprite(18, 32, 0xFF335577);
    final overlays = DynamicOverlaySet([
      SpriteOverlayLayer(
        id: 'door',
        stateFlag: 'door_open',
        sprite: doorOpen,
        x: 64,
        y: 120,
        pass: OverlayPass.underSprites,
      ),
      TintOverlayLayer.radialLight(
        id: 'lamp',
        stateFlag: 'lamp_on',
        cx: 112,
        cy: 180,
        radius: 56,
        rMul: 1.18,
        gMul: 1.10,
        bMul: 0.92,
        rAdd: 18,
        gAdd: 12,
        bAdd: 2,
        pass: OverlayPass.overSprites,
      ),
    ]);

    const flagsA = {'door_open', 'lamp_on'};
    const flagsB = <String>{};

    for (var i = 0; i < 40; i++) {
      baked.restoreInto(e);
      overlays.composite(e, activeFlags: i.isEven ? flagsA : flagsB);
    }

    var bestAvgMs = double.infinity;
    const iters = 200;
    for (var trial = 0; trial < 5; trial++) {
      final sw = Stopwatch()..start();
      for (var i = 0; i < iters; i++) {
        overlays.composite(e, activeFlags: i.isEven ? flagsA : flagsB);
      }
      sw.stop();
      final avgMs = sw.elapsedMicroseconds / 1000.0 / iters;
      if (avgMs < bestAvgMs) bestAvgMs = avgMs;
      if (bestAvgMs < 1.0) break;
    }

    // ignore: avoid_print
    print(
      'overlay composite avg=${bestAvgMs.toStringAsFixed(3)}ms (buildCount=$buildCount)',
    );
    expect(buildCount, 1);
    expect(bestAvgMs, lessThan(1.0));
  });

  test('216x384 Town room renderTick benchmark (4 actors + shadows + overlays) < 8.0 ms', () {
    const frameW = 216;
    const frameH = 384;
    final e = PpEngine(w: frameW, h: frameH, s: 18, originY: 36);
    final b = PpBuild(e);

    b.planeFace(
      [-5, -5, 0],
      [12, 0, 0],
      [0, 12, 0],
      (u, v, ix, iy) => b.toneOf(b.C.pave, 0.55, ix, iy),
      markGround: true,
    );
    b.fastBlock(-4, -4, 0, -2, 4, 3.0, b.C.stone, b.C.white);
    b.fastBlock(-2, -4, 0, 4, -2, 3.0, b.C.stone, b.C.white);
    b.fastBlock(1, 0.5, 0, 2.4, 2.0, 0.8, b.C.wood);
    e.bakeOcclusion();
    e.shadeEdges();
    e.bakedPix.setAll(0, e.pix);
    e.bakedZ.setAll(0, e.zb);
    final baked = BakedSet.capture(e);

    final doorSprite = _characterSprite(20, 34, 0xFF406080);
    final overlays = DynamicOverlaySet([
      SpriteOverlayLayer(
        id: 'door',
        stateFlag: 'door_open',
        sprite: doorSprite,
        x: 70,
        y: 130,
        pass: OverlayPass.underSprites,
      ),
      TintOverlayLayer.radialLight(
        id: 'lamp',
        stateFlag: 'lamp_on',
        cx: 120,
        cy: 200,
        radius: 60,
        rMul: 1.18,
        gMul: 1.10,
        bMul: 0.92,
        rAdd: 16,
        gAdd: 10,
        bAdd: 2,
        pass: OverlayPass.overSprites,
      ),
    ]);

    final layout = TownRoomLayout(
      id: 'bench_room',
      buildingId: 'bench',
      level: CefrLevel.a1,
      sizeW: frameW,
      sizeH: frameH,
    );
    final rt = TownRoomRuntime(layout: layout, overlays: overlays);
    final cam = rt.cameraAt(
      frameW / 2,
      frameH / 2,
      zoom: 1,
      frame: const StoryFrame(frameW, frameH, 1),
    );
    final display = Uint32List(frameW * frameH);

    final actorSprites = [
      _characterSprite(24, 36, 0xFF3366CC),
      _characterSprite(24, 36, 0xFFCC6633),
      _characterSprite(24, 36, 0xFF44AA66),
      _characterSprite(24, 36, 0xFFAA44AA),
    ];

    List<TownSpriteActor> actorsAt(int tick) => [
      for (var k = 0; k < 4; k++)
        TownSpriteActor(
          id: 'actor_$k',
          sprite: actorSprites[k],
          x: 60 + k * 28 + (tick % 12),
          y: 220 + k * 14 - (tick % 6),
          flipX: tick.isOdd && k.isEven,
          shadow: (x: -1.0 + k * 0.9, y: -0.5 + k * 0.6, z: 0.0, r: 0.55),
        ),
    ];

    const flags = {'door_open', 'lamp_on'};

    var bestAvgMs = double.infinity;
    var bestP95Ms = double.infinity;
    final sw = Stopwatch();

    for (var trial = 0; trial < 5; trial++) {
      // Warm up 20 ticks
      for (var i = 0; i < 20; i++) {
        rt.renderTick(
          engine: e,
          baked: baked,
          activeFlags: flags,
          actors: actorsAt(i),
          cam: cam,
          display: display,
          frameW: frameW,
          frameH: frameH,
        );
      }

      // Measure 60 ticks
      final timesUs = <int>[];
      for (var i = 0; i < 60; i++) {
        final actors = actorsAt(i + 20);
        sw
          ..reset()
          ..start();
        rt.renderTick(
          engine: e,
          baked: baked,
          activeFlags: flags,
          actors: actors,
          cam: cam,
          display: display,
          frameW: frameW,
          frameH: frameH,
        );
        sw.stop();
        timesUs.add(sw.elapsedMicroseconds);
      }

      final sorted = List<int>.of(timesUs)..sort();
      final avgMs = timesUs.reduce((a, b) => a + b) / timesUs.length / 1000.0;
      final p95Ms = sorted[(sorted.length * 0.95).ceil() - 1] / 1000.0;
      if (p95Ms < bestP95Ms) {
        bestP95Ms = p95Ms;
        bestAvgMs = avgMs;
      }
      if (bestAvgMs < 8.0 && bestP95Ms < 8.0) break;
    }

    // ignore: avoid_print
    print(
      'renderTick 216x384 avg=${bestAvgMs.toStringAsFixed(3)}ms p95=${bestP95Ms.toStringAsFixed(3)}ms',
    );
    expect(bestAvgMs, lessThan(8.0));
    expect(bestP95Ms, lessThan(8.0));
  });
}
