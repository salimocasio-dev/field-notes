// Tests for tool/bake_town_sprites.dart and tool/town_baker/*.
//
// Run at coqui/: dart test tool/test

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../bake_town_sprites.dart';
import '../town_baker/contact_sheet.dart';
import '../town_baker/glb_loader.dart';
import '../town_baker/math3d.dart';
import '../town_baker/palette.dart';
import '../town_baker/png_codec.dart';
import '../town_baker/rasterizer.dart';
import '../town_baker/sample_fixtures.dart';
import '../town_baker/skeleton.dart';

Uint8List _buildCustomFilteredPng({
  required int width,
  required int height,
  required int colorType,
  required int bitDepth,
  required int interlaceMethod,
  required List<int> filterTypesPerRow,
  required Uint8List rawScanlines,
}) {
  // Helper to construct arbitrary PNG filter/interlace cases for decoder tests.
  Uint8List chunk(String type, List<int> data) {
    final out = Uint8List(12 + data.length);
    final bd = ByteData.sublistView(out);
    bd.setUint32(0, data.length);
    out.setRange(4, 8, type.codeUnits);
    out.setRange(8, 8 + data.length, data);
    bd.setUint32(8 + data.length, ieeeCrc32(out, 4, 8 + data.length));
    return out;
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, bitDepth)
    ..setUint8(9, colorType)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, interlaceMethod);

  final compressed = ZLibCodec(level: 6).encode(rawScanlines);
  final out = BytesBuilder()
    ..add(const [137, 80, 78, 71, 13, 10, 26, 10])
    ..add(chunk('IHDR', Uint8List.sublistView(ihdr)))
    ..add(chunk('IDAT', compressed))
    ..add(chunk('IEND', const []));
  return out.toBytes();
}

FrameAnchors _parseAnchors(Map<String, dynamic> j) {
  PixelPoint pt(String k) =>
      PixelPoint((j[k]['x'] as num).toDouble(), (j[k]['y'] as num).toDouble());
  return FrameAnchors(
    feet: pt('feet'),
    head: pt('head'),
    headRadiusPx: (j['headRadiusPx'] as num).toDouble(),
    handLeft: pt('handLeft'),
    handRight: pt('handRight'),
    bbox2d: PixelRect(
      x: j['bbox2d']['x'] as int,
      y: j['bbox2d']['y'] as int,
      width: j['bbox2d']['width'] as int,
      height: j['bbox2d']['height'] as int,
    ),
  );
}

Uint8List _firstCell(DecodedPng sheet, int cellW, int cellH) =>
    Uint8List(cellW * cellH)..setAll(0, [
      for (var y = 0; y < cellH; y++)
        ...sheet.indices!.sublist(y * sheet.width, y * sheet.width + cellW),
    ]);

void _expectIndependentTopBottomSwap(
  List<int> pal, {
  String primaryKey = 'shirt_gold',
  String accentKey = 'accent_plum',
}) {
  final primaryRamp = TownPalettes.primaryRamps[primaryKey]!;
  final accentRamp = TownPalettes.accentRamps[accentKey]!;
  final pSwap = applyPaletteSwap(pal, primaryRamp: primaryRamp);
  final aSwap = applyPaletteSwap(pal, accentRamp: accentRamp);
  for (var i = 10; i <= 13; i++) {
    expect(pSwap[i], primaryRamp[i - 10]);
    expect(aSwap[i], pal[i]);
  }
  for (var i = 14; i <= 17; i++) {
    expect(aSwap[i], accentRamp[i - 14]);
    expect(pSwap[i], pal[i]);
  }
  for (var i = 2; i <= 5; i++) {
    expect(pSwap[i], pal[i]);
    expect(aSwap[i], pal[i]);
  }
  for (var i = 22; i < 256; i++) {
    expect(pSwap[i], pal[i]);
    expect(aSwap[i], pal[i]);
  }
}

void _expectGlbSemanticallyEqual(GlbModel diskGlb, GlbModel genGlb) {
  expect(diskGlb.rootNodes, equals(genGlb.rootNodes));
  expect(diskGlb.nodes.length, equals(genGlb.nodes.length));
  for (var i = 0; i < genGlb.nodes.length; i++) {
    expect(diskGlb.nodes[i].name, equals(genGlb.nodes[i].name));
    expect(diskGlb.nodes[i].children, equals(genGlb.nodes[i].children));
    expect(diskGlb.nodes[i].meshIndex, equals(genGlb.nodes[i].meshIndex));
    expect(diskGlb.nodes[i].skinIndex, equals(genGlb.nodes[i].skinIndex));
  }
  expect(diskGlb.meshes.length, equals(genGlb.meshes.length));
  for (var mi = 0; mi < genGlb.meshes.length; mi++) {
    final gm = genGlb.meshes[mi], dm = diskGlb.meshes[mi];
    expect(dm.primitives.length, equals(gm.primitives.length));
    for (var pi = 0; pi < gm.primitives.length; pi++) {
      final gp = gm.primitives[pi], dp = dm.primitives[pi];
      expect(dp.positions, equals(gp.positions));
      expect(dp.normals, equals(gp.normals));
      expect(dp.texCoords, equals(gp.texCoords));
      expect(dp.indices, equals(gp.indices));
      expect(dp.materialIndex, equals(gp.materialIndex));
    }
  }
  expect(diskGlb.skins.length, equals(genGlb.skins.length));
  for (var si = 0; si < genGlb.skins.length; si++) {
    expect(
      diskGlb.skins[si].joints.length,
      equals(genGlb.skins[si].joints.length),
    );
    expect(
      diskGlb.skins[si].joints.map((j) => diskGlb.nodes[j].name).toList(),
      equals(genGlb.skins[si].joints.map((j) => genGlb.nodes[j].name).toList()),
    );
  }
  expect(diskGlb.animations.length, equals(genGlb.animations.length));
  for (var ai = 0; ai < genGlb.animations.length; ai++) {
    expect(diskGlb.animations[ai].name, equals(genGlb.animations[ai].name));
    expect(
      diskGlb.animations[ai].channels.length,
      equals(genGlb.animations[ai].channels.length),
    );
    expect(
      diskGlb.animations[ai].duration,
      closeTo(genGlb.animations[ai].duration, 1e-6),
    );
  }
  expect(diskGlb.materials.length, equals(genGlb.materials.length));
  for (var mati = 0; mati < genGlb.materials.length; mati++) {
    final gm = genGlb.materials[mati], dm = diskGlb.materials[mati];
    expect(dm.name, equals(gm.name));
    expect(dm.alphaMode, equals(gm.alphaMode));
    expect(dm.baseColorFactor.x, closeTo(gm.baseColorFactor.x, 1e-6));
    expect(dm.baseColorFactor.y, closeTo(gm.baseColorFactor.y, 1e-6));
    expect(dm.baseColorFactor.z, closeTo(gm.baseColorFactor.z, 1e-6));
    expect(dm.baseColorFactor.w, closeTo(gm.baseColorFactor.w, 1e-6));
    if (gm.baseColorTexture == null) {
      expect(dm.baseColorTexture, isNull);
    } else {
      expect(dm.baseColorTexture!.width, equals(gm.baseColorTexture!.width));
      expect(dm.baseColorTexture!.height, equals(gm.baseColorTexture!.height));
      expect(dm.baseColorTexture!.rgba, equals(gm.baseColorTexture!.rgba));
    }
  }
}

void main() {
  final fixturesDir = Directory('tool/test/fixtures/town_baker');

  group('png_codec', () {
    test('RGBA encode/decode roundtrip', () {
      const w = 8;
      const h = 6;
      final rgbaBytes = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          rgbaBytes[i] = (x * 31) & 0xFF;
          rgbaBytes[i + 1] = (y * 41) & 0xFF;
          rgbaBytes[i + 2] = ((x + y) * 19) & 0xFF;
          rgbaBytes[i + 3] = (x + y) % 2 == 0 ? 255 : 140;
        }
      }
      final png = encodeRgbaPng(w, h, rgbaBytes);
      final decoded = decodePng(png);
      expect(decoded.width, w);
      expect(decoded.height, h);
      expect(decoded.rgba, equals(rgbaBytes));
    });

    test(
      'Indexed PLTE+tRNS encode/decode preserves exact indices and alpha',
      () {
        const w = 4;
        const h = 4;
        final palette = List<int>.filled(256, rgba(0, 0, 0, 255));
        palette[0] = rgba(0, 0, 0, 0);
        palette[1] = rgba(28, 24, 38, 255);
        palette[18] = rgba(175, 220, 245, 110);
        palette[20] = rgba(45, 60, 85, 145);

        final indices = Uint8List.fromList([
          0,
          1,
          18,
          20,
          1,
          18,
          20,
          0,
          18,
          20,
          0,
          1,
          20,
          0,
          1,
          18,
        ]);
        final png = encodeIndexedPng(w, h, indices, palette);
        final decoded = decodePng(png);
        expect(decoded.width, w);
        expect(decoded.height, h);
        expect(decoded.indices, equals(indices));
        expect(decoded.paletteRgba, isNotNull);
        expect(rgbaA(decoded.paletteRgba![0]), 0);
        expect(rgbaA(decoded.paletteRgba![1]), 255);
        expect(rgbaA(decoded.paletteRgba![18]), 110);
        expect(rgbaA(decoded.paletteRgba![20]), 145);
      },
    );

    test('Decodes all 5 PNG filter types (None, Sub, Up, Average, Paeth)', () {
      const w = 4;
      const h = 5;
      // Ground-truth RGB image: 4x5
      final truth = Uint8List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 3;
          truth[i] = (10 + x * 40 + y * 17) & 0xFF;
          truth[i + 1] = (20 + x * 25 + y * 31) & 0xFF;
          truth[i + 2] = (30 + x * 13 + y * 47) & 0xFF;
        }
      }
      final stride = w * 3;
      const bpp = 3;
      final filtered = BytesBuilder();
      int paeth(int a, int b, int c) {
        final p = a + b - c;
        final pa = (p - a).abs();
        final pb = (p - b).abs();
        final pc = (p - c).abs();
        if (pa <= pb && pa <= pc) return a;
        if (pb <= pc) return b;
        return c;
      }

      for (var y = 0; y < h; y++) {
        final ft = y; // 0..4
        filtered.addByte(ft);
        for (var i = 0; i < stride; i++) {
          final xVal = truth[y * stride + i];
          final a = i >= bpp ? truth[y * stride + i - bpp] : 0;
          final b = y > 0 ? truth[(y - 1) * stride + i] : 0;
          final c = (y > 0 && i >= bpp) ? truth[(y - 1) * stride + i - bpp] : 0;
          final enc = switch (ft) {
            0 => xVal,
            1 => (xVal - a) & 0xFF,
            2 => (xVal - b) & 0xFF,
            3 => (xVal - ((a + b) >> 1)) & 0xFF,
            4 => (xVal - paeth(a, b, c)) & 0xFF,
            _ => xVal,
          };
          filtered.addByte(enc);
        }
      }

      final png = _buildCustomFilteredPng(
        width: w,
        height: h,
        colorType: 2,
        bitDepth: 8,
        interlaceMethod: 0,
        filterTypesPerRow: [0, 1, 2, 3, 4],
        rawScanlines: filtered.toBytes(),
      );
      final decoded = decodePng(png);
      expect(decoded.width, w);
      expect(decoded.height, h);
      for (var p = 0; p < w * h; p++) {
        expect(decoded.rgba[p * 4], truth[p * 3]);
        expect(decoded.rgba[p * 4 + 1], truth[p * 3 + 1]);
        expect(decoded.rgba[p * 4 + 2], truth[p * 3 + 2]);
        expect(decoded.rgba[p * 4 + 3], 255);
      }
    });

    test('Decodes Adam7 interlaced RGBA PNG', () {
      const w = 4;
      const h = 4;
      const startX = [0, 4, 0, 2, 0, 1, 0];
      const startY = [0, 0, 4, 0, 2, 0, 1];
      const stepX = [8, 8, 4, 4, 2, 2, 1];
      const stepY = [8, 8, 8, 4, 4, 2, 2];

      final raw = BytesBuilder();
      for (var pass = 0; pass < 7; pass++) {
        if (w <= startX[pass] || h <= startY[pass]) continue;
        final pw = (w - startX[pass] + stepX[pass] - 1) ~/ stepX[pass];
        final ph = (h - startY[pass] + stepY[pass] - 1) ~/ stepY[pass];
        for (var py = 0; py < ph; py++) {
          raw.addByte(0);
          final y = startY[pass] + py * stepY[pass];
          for (var px = 0; px < pw; px++) {
            final x = startX[pass] + px * stepX[pass];
            raw.add([x * 50, y * 60, 120, 255]);
          }
        }
      }

      final png = _buildCustomFilteredPng(
        width: w,
        height: h,
        colorType: 6,
        bitDepth: 8,
        interlaceMethod: 1,
        filterTypesPerRow: const [],
        rawScanlines: raw.toBytes(),
      );
      final decoded = decodePng(png);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          expect(decoded.rgba[i], x * 50);
          expect(decoded.rgba[i + 1], y * 60);
          expect(decoded.rgba[i + 2], 120);
          expect(decoded.rgba[i + 3], 255);
        }
      }
    });
  });

  group('fixtures & skeleton poses', () {
    test('sample_fixtures.dart reproduces checked-in fixtures (< 80 KB)', () {
      final generated = generateSampleFixtures();
      final generatedAgain = generateSampleFixtures();
      expect(generated.length, 10);
      expect(generatedAgain.keys, equals(generated.keys));

      final diskFiles = fixturesDir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      expect(diskFiles, equals(generated.keys.toSet()));

      var totalBytes = 0;
      for (final entry in generated.entries) {
        final name = entry.key;
        // Same-platform byte-for-byte determinism.
        expect(
          generatedAgain[name],
          equals(entry.value),
          reason: 'Non-deterministic fixture bytes for $name',
        );

        final file = File('${fixturesDir.path}/$name');
        expect(file.existsSync(), isTrue, reason: 'Missing $name');
        final diskBytes = file.readAsBytesSync();
        totalBytes += diskBytes.length;

        // OS-independent semantic GLB equivalence (handles macOS vs Linux libz).
        _expectGlbSemanticallyEqual(loadGlb(diskBytes), loadGlb(entry.value));
      }
      expect(totalBytes, lessThan(80 * 1024));
    });

    test('24-bone skinning evaluates all 9 poses cleanly', () {
      final adult = loadGlb(
        File('${fixturesDir.path}/body_casual_tee_rigged.glb')
            .readAsBytesSync(),
      );
      final walk = loadGlb(
        File('${fixturesDir.path}/body_casual_tee_walk.glb').readAsBytesSync(),
      );
      final run = loadGlb(
        File('${fixturesDir.path}/body_casual_tee_run.glb').readAsBytesSync(),
      );
      final child = loadGlb(
        File('${fixturesDir.path}/body_child_rigged.glb').readAsBytesSync(),
      );

      expect(adult.skins.first.joints.length, 24);
      final evalAdult = SkeletonEvaluator(adult);
      final evalChild = SkeletonEvaluator(child);

      final idlePose = evalAdult.evaluatePose(TownPoseId.idle, 0);
      final childIdle = evalChild.evaluatePose(TownPoseId.idle, 0);
      final slumpPose = evalAdult.evaluatePose(TownPoseId.slump, 0);
      final seatedPose = evalAdult.evaluatePose(TownPoseId.seated, 0);
      final kneelPose = evalAdult.evaluatePose(TownPoseId.mamaKneeling, 0);
      final walkPose = evalAdult.evaluatePose(
        TownPoseId.walk,
        1,
        walkAnim: walk.animations.first,
      );
      final runPose = evalAdult.evaluatePose(
        TownPoseId.run,
        1,
        runAnim: run.animations.first,
      );

      // Kneeling drops Mama's head toward child height, slump & seated drop Hips.
      expect(
        kneelPose.metrics.headCenter.y,
        lessThan(idlePose.metrics.headCenter.y - 0.30),
      );
      expect(
        (kneelPose.metrics.headCenter.y - childIdle.metrics.headCenter.y).abs(),
        lessThan(0.25),
      );

      final hipsIdx = evalAdult.findNodeIndex('hips')!;
      final idleHipsY = idlePose.worldMatrices[hipsIdx].m[13];
      final slumpHipsY = slumpPose.worldMatrices[hipsIdx].m[13];
      final seatedHipsY = seatedPose.worldMatrices[hipsIdx].m[13];
      expect(slumpHipsY, lessThan(idleHipsY * 0.72));
      expect(seatedHipsY, lessThan(idleHipsY * 0.78));

      // Verify walk and run move legs/hands away from idle.
      expect(
        walkPose.metrics.leftHand.distanceTo(idlePose.metrics.leftHand),
        greaterThan(0.02),
      );
      expect(
        runPose.metrics.leftHand.distanceTo(idlePose.metrics.leftHand),
        greaterThan(0.03),
      );

      // Evaluate remaining poses without NaN.
      for (final p in [
        TownPoseId.hungry,
        TownPoseId.tired,
        TownPoseId.unwell,
      ]) {
        final ep = evalAdult.evaluatePose(p, 0);
        expect(ep.metrics.headCenter.y.isFinite, isTrue);
        expect(ep.metrics.bbox3d.size.y, greaterThan(1.0));
      }
    });
  });

  group('full fixture catalog bake & invariants', () {
    late Directory outA;
    late Directory outB;
    late BakeResult resA;

    setUpAll(() {
      outA = Directory.systemTemp.createTempSync('town_bake_a_');
      outB = Directory.systemTemp.createTempSync('town_bake_b_');
      resA = bakeTownCatalog(
        BakeConfig(
          inputDir: fixturesDir,
          outputDir: outA,
          contactSheets: true,
          auditMissing: true,
        ),
      );
      bakeTownCatalog(
        BakeConfig(
          inputDir: fixturesDir,
          outputDir: outB,
          contactSheets: true,
          auditMissing: true,
        ),
      );
    });

    tearDownAll(() {
      if (outA.existsSync()) outA.deleteSync(recursive: true);
      if (outB.existsSync()) outB.deleteSync(recursive: true);
    });

    test('bakes all 8 primary catalog assets fast & deterministically', () {
      // 10 GLBs pair body_casual_tee_rigged with _walk and _run => 8 primary models.
      expect(resA.assetsBaked, 8);
      expect(resA.elapsedMs, lessThan(10000));

      final filesA =
          outA
              .listSync(recursive: true)
              .whereType<File>()
              .map((f) => f.path.substring(outA.path.length + 1))
              .toList()
            ..sort();
      final filesB =
          outB
              .listSync(recursive: true)
              .whereType<File>()
              .map((f) => f.path.substring(outB.path.length + 1))
              .toList()
            ..sort();
      expect(filesA, equals(filesB));

      for (final rel in filesA) {
        final aBytes = File('${outA.path}/$rel').readAsBytesSync();
        final bBytes = File('${outB.path}/$rel').readAsBytesSync();
        expect(aBytes, equals(bBytes), reason: 'Non-deterministic file $rel');
      }
    });

    test('palette-indexed sheets enforce outline, skin/hair/garment/fixed masks, and O(1) swap', () {
      final bodyBytes = File('${outA.path}/sprites/body_casual_tee_rigged.png')
          .readAsBytesSync();
      final bodyPng = decodePng(bodyBytes);
      expect(bodyPng.indices, isNotNull);
      expect(bodyPng.paletteRgba, isNotNull);
      final indices = bodyPng.indices!;
      final pal = bodyPng.paletteRgba!;

      final used = <int>{};
      for (final idx in indices) {
        used.add(idx);
      }

      expect(used.contains(PaletteIndices.transparent), isTrue);
      expect(used.contains(PaletteIndices.outline), isTrue);
      expect(used.any((i) => i >= 2 && i <= 5), isTrue); // skin
      expect(used.any((i) => i >= 10 && i <= 13), isTrue); // primary shirt
      expect(used.any((i) => i >= 14 && i <= 17), isTrue); // accent pants
      expect(used.any((i) => i >= 22), isTrue); // dark eyes & shoes

      // Check dark eye pixels stay in fixed indices (>= 22) and survive O(1) skin swap.
      final darkFixedIndices = used.where((i) {
        if (i < 22) return false;
        final c = pal[i];
        return (0.299 * rgbaR(c) + 0.587 * rgbaG(c) + 0.114 * rgbaB(c)) < 58;
      }).toList();
      expect(darkFixedIndices, isNotEmpty);

      final swapped = applyPaletteSwap(
        pal,
        skinRamp: TownPalettes.skinRamps['skin_deep'],
        primaryRamp: TownPalettes.primaryRamps['shirt_coral'],
      );
      expect(swapped[2], TownPalettes.skinRamps['skin_deep']![0]);
      expect(swapped[10], TownPalettes.primaryRamps['shirt_coral']![0]);
      for (final fixedIdx in darkFixedIndices) {
        expect(swapped[fixedIdx], equals(pal[fixedIdx]));
      }

      // Verify hair uses hair band 6..9.
      final hairPng = decodePng(
        File('${outA.path}/sprites/hair_bob.png').readAsBytesSync(),
      );
      final hairIndices = hairPng.indices!.toSet();
      expect(hairIndices.any((i) => i >= 6 && i <= 9), isTrue);
    });

    test('glasses lens (18..19) and helmet visor (20..21) carry semi-transparent tRNS alpha', () {
      final glassesPng = decodePng(
        File('${outA.path}/sprites/acc_glasses_round.png').readAsBytesSync(),
      );
      final gUsed = glassesPng.indices!.toSet();
      final gPal = glassesPng.paletteRgba!;
      expect(gUsed.any((i) => i == 18 || i == 19), isTrue);
      for (final idx in gUsed.where((i) => i == 18 || i == 19)) {
        final a = rgbaA(gPal[idx]);
        expect(a, greaterThan(0));
        expect(a, lessThan(255));
      }

      final helmetPng = decodePng(
        File('${outA.path}/sprites/acc_helmet_moto.png').readAsBytesSync(),
      );
      final hUsed = helmetPng.indices!.toSet();
      final hPal = helmetPng.paletteRgba!;
      expect(hUsed.any((i) => i == 20 || i == 21), isTrue);
      for (final idx in hUsed.where((i) => i == 20 || i == 21)) {
        final a = rgbaA(hPal[idx]);
        expect(a, greaterThan(0));
        expect(a, lessThan(255));
      }
    });

    test('manifest computes adult & child headMount scales and split hair layers composite cleanly', () {
      final manifest = json.decode(
        File(resA.manifestPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      final assets = manifest['assets'] as Map<String, dynamic>;
      final hairMeta = assets['hair_bob'] as Map<String, dynamic>;
      final headMount = hairMeta['headMount'] as Map<String, dynamic>;
      expect(headMount['adultScale'], greaterThan(0.5));
      expect(headMount['childScale'], greaterThan(0.5));
      expect(
        headMount['childHeadRadiusPx'],
        greaterThan(headMount['adultHeadRadiusPx']),
      );

      final backPng = decodePng(
        File('${outA.path}/sprites/hair_bob_back.png').readAsBytesSync(),
      );
      final frontPng = decodePng(
        File('${outA.path}/sprites/hair_bob_front.png').readAsBytesSync(),
      );
      expect(backPng.indices!.any((i) => i > 1), isTrue);
      expect(frontPng.indices!.any((i) => i > 1), isTrue);

      // Composite hair_back -> body -> hair_front -> glasses on both adult & child.
      for (final bodyId in ['body_casual_tee_rigged', 'body_child_rigged']) {
        final bodyPng = decodePng(
          File('${outA.path}/sprites/$bodyId.png').readAsBytesSync(),
        );
        final bodyMeta = assets[bodyId] as Map<String, dynamic>;
        final idleAnchors =
            ((bodyMeta['poses'] as Map)['idle'] as Map)['anchors'] as Map;
        final frontAnchorJson =
            (idleAnchors['front'] as List).first as Map<String, dynamic>;
        final hairAnchorJson =
            (((hairMeta['poses'] as Map)['default'] as Map)['anchors']
                    as Map)['front']
                as List;
        final hA = hairAnchorJson.first as Map<String, dynamic>;

        final composed = composeCharacterCell(
          bodyFrame: BakedFrameData(
            indices: _firstCell(bodyPng, 48, 64),
            anchors: _parseAnchors(frontAnchorJson),
          ),
          cellW: 48,
          cellH: 64,
          bodyPalette: bodyPng.paletteRgba!,
          hairBack: BakedFrameData(
            indices: _firstCell(backPng, 48, 64),
            anchors: _parseAnchors(hA),
          ),
          hairFront: BakedFrameData(
            indices: _firstCell(frontPng, 48, 64),
            anchors: _parseAnchors(hA),
          ),
          hairPalette: backPng.paletteRgba!,
          hairW: 48,
          hairH: 64,
        );
        var opaqueCount = 0;
        for (var i = 3; i < composed.length; i += 4) {
          if (composed[i] == 255) opaqueCount++;
        }
        expect(opaqueCount, greaterThan(150));
      }
    });

    test('contact sheets and missing assets audit report are valid', () {
      expect(resA.contactSheetPaths.length, 3);
      for (final p in resA.contactSheetPaths) {
        final f = File(p);
        expect(f.existsSync(), isTrue);
        final dec = decodePng(f.readAsBytesSync());
        expect(dec.width, greaterThan(100));
        expect(dec.height, greaterThan(100));
      }

      expect(resA.missingReportPath, isNotNull);
      final report = json.decode(
        File(resA.missingReportPath!).readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(report['creditsSpent'], 0);
      expect(report['requiresSalimApproval'], isTrue);
      final waves = report['missingWaves'] as List<dynamic>;
      expect(waves.length, 4);
      final waveIds = waves.map((w) => (w as Map)['waveId']).toSet();
      expect(
        waveIds,
        containsAll([
          'kid_toddler_bodies',
          'home_pr_props',
          'exteriors_architecture_nature',
          'wave2_cleanups',
        ]),
      );
    });

    test('manifest emits frame timings and semiTransparentRule per asset', () {
      final manifest = json.decode(
        File(resA.manifestPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      final assets = manifest['assets'] as Map<String, dynamic>;

      final bodyMeta = assets['body_casual_tee_rigged'] as Map<String, dynamic>;
      expect(bodyMeta['semiTransparentRule'], 'none');
      final bodyPoses = bodyMeta['poses'] as Map<String, dynamic>;
      for (final poseId in TownPoseId.values) {
        final p = bodyPoses[poseId.id] as Map<String, dynamic>;
        expect(p['fps'], poseId.fps);
        expect(p['frameDurationMs'], poseId.frameDurationMs);
        expect(p['loop'], poseId.loop);
      }
      expect((bodyPoses['idle'] as Map)['fps'], 4);
      expect((bodyPoses['idle'] as Map)['frameDurationMs'], 250);
      expect((bodyPoses['idle'] as Map)['loop'], isTrue);
      expect((bodyPoses['walk'] as Map)['fps'], 10);
      expect((bodyPoses['walk'] as Map)['frameDurationMs'], 100);
      expect((bodyPoses['run'] as Map)['fps'], 14);
      expect((bodyPoses['run'] as Map)['frameDurationMs'], 71);

      final glassesMeta = assets['acc_glasses_round'] as Map<String, dynamic>;
      expect(glassesMeta['semiTransparentRule'], 'glasses_lens');
      final glassesDefault =
          (glassesMeta['poses'] as Map)['default'] as Map<String, dynamic>;
      expect(glassesDefault['fps'], 1);
      expect(glassesDefault['frameDurationMs'], 1000);
      expect(glassesDefault['loop'], isFalse);

      final helmetMeta = assets['acc_helmet_moto'] as Map<String, dynamic>;
      expect(helmetMeta['semiTransparentRule'], 'helmet_visor');

      final propMeta = assets['prop_mug'] as Map<String, dynamic>;
      expect(propMeta['semiTransparentRule'], 'none');
    });

    test('parallel bakeTownCatalogAsync(jobs: 2) is byte-for-byte identical to jobs: 1', () async {
      final outParallel = Directory.systemTemp.createTempSync('town_bake_p2_');
      try {
        final resParallel = await bakeTownCatalogAsync(
          BakeConfig(
            inputDir: fixturesDir,
            outputDir: outParallel,
            contactSheets: true,
            auditMissing: true,
          ),
          jobs: 2,
        );
        expect(resParallel.assetsBaked, resA.assetsBaked);

        final filesSerial =
            outA
                .listSync(recursive: true)
                .whereType<File>()
                .map((f) => f.path.substring(outA.path.length + 1))
                .toList()
              ..sort();
        final filesParallel =
            outParallel
                .listSync(recursive: true)
                .whereType<File>()
                .map((f) => f.path.substring(outParallel.path.length + 1))
                .toList()
              ..sort();
        expect(filesParallel, equals(filesSerial));

        for (final rel in filesSerial) {
          final aBytes = File('${outA.path}/$rel').readAsBytesSync();
          final pBytes = File('${outParallel.path}/$rel').readAsBytesSync();
          expect(pBytes, equals(aBytes), reason: 'Parallel mismatch on $rel');
        }
      } finally {
        if (outParallel.existsSync()) outParallel.deleteSync(recursive: true);
      }
    });

    test(
      'isHeadAccessoryId matches head-wear tokens without false positives',
      () {
        expect(isHeadAccessoryId('acc_Helmet_x'), isTrue);
        expect(isHeadAccessoryId('acc_cape'), isFalse);
        expect(isHeadAccessoryId('acc_cap'), isTrue);
        expect(isHeadAccessoryId('acc_sunhat'), isTrue);
      },
    );

    test('duplicate GLB stems across subdirectories throws ArgumentError', () {
      final dupIn = Directory.systemTemp.createTempSync('town_dup_in_');
      final dupOut = Directory.systemTemp.createTempSync('town_dup_out_');
      try {
        final propBytes = File('${fixturesDir.path}/prop_mug.glb')
            .readAsBytesSync();
        Directory('${dupIn.path}/a').createSync(recursive: true);
        Directory('${dupIn.path}/b').createSync(recursive: true);
        File('${dupIn.path}/a/prop_mug.glb').writeAsBytesSync(propBytes);
        File('${dupIn.path}/b/Prop_Mug.glb').writeAsBytesSync(propBytes);

        expect(
          () => bakeTownCatalog(BakeConfig(inputDir: dupIn, outputDir: dupOut)),
          throwsA(isA<ArgumentError>()),
        );
      } finally {
        if (dupIn.existsSync()) dupIn.deleteSync(recursive: true);
        if (dupOut.existsSync()) dupOut.deleteSync(recursive: true);
      }
    });

    test('duplicate directions are de-duplicated with single-row output', () {
      final dedupeIn = Directory.systemTemp.createTempSync('town_dedupe_in_');
      final dedupeOut = Directory.systemTemp.createTempSync('town_dedupe_out_');
      try {
        File('${dedupeIn.path}/prop_mug.glb').writeAsBytesSync(
          File('${fixturesDir.path}/prop_mug.glb').readAsBytesSync(),
        );
        final res = bakeTownCatalog(
          BakeConfig(
            inputDir: dedupeIn,
            outputDir: dedupeOut,
            directions: const [BakeDirection.front, BakeDirection.front],
          ),
        );
        final manifest = json.decode(
          File(res.manifestPath).readAsStringSync(),
        ) as Map<String, dynamic>;
        expect(manifest['directions'], equals(['front']));
        final mugPng = decodePng(
          File('${dedupeOut.path}/sprites/prop_mug.png').readAsBytesSync(),
        );
        expect(mugPng.width, 48);
        expect(mugPng.height, 48);
      } finally {
        if (dedupeIn.existsSync()) dedupeIn.deleteSync(recursive: true);
        if (dedupeOut.existsSync()) dedupeOut.deleteSync(recursive: true);
      }
    });

    test('independent primary & accent palette swapping on fixture adult and kid bodies', () {
      for (final id in ['body_casual_tee_rigged', 'body_child_rigged']) {
        _expectIndependentTopBottomSwap(
          decodePng(File('${outA.path}/sprites/$id.png').readAsBytesSync())
              .paletteRgba!,
        );
      }
    });
  });

  test(
    'high-res angled props and characters keep category-specific yaws',
    () async {
      final root = Directory.systemTemp.createTempSync('town_bake_angled_');
      addTearDown(() => root.deleteSync(recursive: true));
      final noOutlineDir = Directory('${root.path}/no_outline');
      final outlineDir = Directory('${root.path}/outline');
      final cliDir = Directory('${root.path}/cli');
      BakeConfig config(Directory out, {int outline = 1}) => BakeConfig(
        inputDir: fixturesDir,
        outputDir: out,
        cellSizeOverride: (width: 96, height: 96),
        angledCharacters: true,
        angledProps: true,
        outline: outline,
        directions: const [BakeDirection.right],
      );

      bakeTownCatalog(config(outlineDir));
      final noOutline = bakeTownCatalog(config(noOutlineDir, outline: 0));
      final cli = await Process.run(Platform.resolvedExecutable, [
        'run',
        'tool/bake_town_sprites.dart',
        '--input',
        fixturesDir.path,
        '--output',
        cliDir.path,
        '--cell-size',
        '96x96',
        '--angled-characters',
        '--angled-props',
        '--outline',
        '0',
        '--directions',
        'right',
        '--jobs',
        '2',
      ]);
      expect(cli.exitCode, 0, reason: '${cli.stderr}');
      final manifestText = File(noOutline.manifestPath).readAsStringSync();
      expect(
        File('${cliDir.path}/manifest.json').readAsStringSync(),
        manifestText,
      );
      final manifest = jsonDecode(manifestText) as Map<String, dynamic>;
      final assets = manifest['assets'] as Map<String, dynamic>;
      const corners = ['front_right', 'back_right', 'back_left', 'front_left'];
      final characterYaws = BakeDirection.eightYaws
          .map((dir) => dir.id)
          .toList();
      for (final entry in assets.entries) {
        final asset = entry.value as Map<String, dynamic>;
        final expectedDirs = switch (categorizeAsset(entry.key)) {
          AssetCategory.prop || AssetCategory.animal => corners,
          AssetCategory.body ||
          AssetCategory.hair ||
          AssetCategory.accessory => characterYaws,
          _ => const ['right'],
        };
        expect(asset['directions'], expectedDirs, reason: entry.key);
        expect(
          asset['cameraPitchDegrees'],
          expectedDirs.length == 1 ? isNull : 30,
        );
        expect(asset['cellWidth'], 96);
        expect(asset['cellHeight'], 96);
        expect(asset['paletteSlots']['outline'], PaletteIndices.outline);
        for (final key in ['sheet', 'hairBackSheet', 'hairFrontSheet']) {
          final path = asset[key] as String?;
          if (path == null) continue;
          final pixels = File('${noOutlineDir.path}/$path').readAsBytesSync();
          expect(
            File('${cliDir.path}/$path').readAsBytesSync(),
            pixels,
            reason: path,
          );
          final png = decodePng(pixels);
          expect(png.height, 96 * expectedDirs.length);
          expect(
            png.indices,
            isNot(contains(PaletteIndices.outline)),
            reason: path,
          );
        }
      }
      final mug = assets['prop_mug'] as Map;
      expect(mug['directionYawDegrees'], {
        'front_right': 45.0,
        'back_right': 135.0,
        'back_left': 225.0,
        'front_left': 315.0,
      });
      final sheet = mug['sheet'] as String;
      final outlined = decodePng(
        File('${outlineDir.path}/$sheet').readAsBytesSync(),
      );
      final plain = decodePng(
        File('${noOutlineDir.path}/$sheet').readAsBytesSync(),
      );
      expect(plain.width, 96);
      expect(plain.height, 96 * corners.length);
      for (final (row, dir) in corners.indexed) {
        final start = row * 96 * 96;
        final end = start + 96 * 96;
        final raw = plain.indices!.sublist(start, end);
        final withOutline = outlined.indices!.sublist(start, end);
        expect(
          raw.any((index) => index > PaletteIndices.outline),
          isTrue,
          reason: dir,
        );
        expect(withOutline, contains(PaletteIndices.outline), reason: dir);
        expect(
          withOutline.map(
            (index) => index == PaletteIndices.outline ? 0 : index,
          ),
          raw,
          reason: dir,
        );
      }
    },
  );

  test('rejects outline values outside 0 or 1', () async {
    expect(
      () => bakeTownCatalog(
        BakeConfig(inputDir: fixturesDir, outputDir: fixturesDir, outline: 2),
      ),
      throwsArgumentError,
    );
    final cli = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/bake_town_sprites.dart',
      '--outline',
      '2',
    ]);
    expect(cli.exitCode, 2);
    expect(cli.stderr, contains('--outline must be 0 or 1'));
  });

  group('warm-top skirt classification & kid/top-bottom palette slots', () {
    test('PixelClassifier keeps warm coral and beige torso tops in primary, bare limbs/head in skin, and eyes fixed', () {
      const dummyMat = GlbMaterial(
        name: 'BodyMat',
        baseColorFactor: Vec4(1, 1, 1, 1),
        baseColorTexture: null,
        alphaMode: 'OPAQUE',
        alphaCutoff: 0.5,
        doubleSided: true,
      );

      final skinRgb = [194, 117, 68];
      for (final topRgb in [
        [234, 87, 76], // warm coral
        [212, 165, 122], // warm beige/peach close to skin
      ]) {
        final profile = BodyColorProfile(
          skinRgb: skinRgb,
          primaryRgb: topRgb,
          accentRgb: const [38, 45, 85],
          skinRamp: rampFromBaseRgb(skinRgb[0], skinRgb[1], skinRgb[2]),
          primaryRamp: rampFromBaseRgb(topRgb[0], topRgb[1], topRgb[2]),
          accentRamp: rampFromBaseRgb(38, 45, 85),
        );
        final classifier = PixelClassifier(
          category: AssetCategory.body,
          assetId: 'body_casual_skirt_rigged',
          bodyProfile: profile,
        );

        PaletteBand band(List<int> rgb, BoneRegion region, [double z = 0.05]) =>
            classifier.classifyBand(
              r: rgb[0],
              g: rgb[1],
              b: rgb[2],
              a: 255,
              material: dummyMat,
              boneRegion: region,
              modelZ: z,
            );

        // Warm top on torso (spine01/spine02) must classify as primary, never skin.
        expect(boneRegionFromName('spine01'), BoneRegion.torso);
        expect(boneRegionFromName('spine02'), BoneRegion.torso);
        expect(band(topRgb, BoneRegion.torso), PaletteBand.primary);

        // Bare head, neck, hand, lowerArm, lowerLeg matching skinRgb -> skin.
        for (final boneName in [
          'head',
          'neck',
          'lefthand',
          'leftforearm',
          'leftleg',
        ]) {
          expect(
            band(skinRgb, boneRegionFromName(boneName)),
            PaletteBand.skin,
            reason: 'Expected $boneName with skinRgb to classify as skin',
          );
        }

        // Dark eye pixels on head stay fixed.
        expect(
          band(const [20, 16, 18], BoneRegion.head, 0.1),
          PaletteBand.fixed,
        );
      }
    });

    test('full bake of warm-coral skirt and kid bodies populates primary (10..13) and accent (14..17) cleanly', () {
      final tmpIn = Directory.systemTemp.createTempSync('town_skirt_in_');
      final tmpOut = Directory.systemTemp.createTempSync('town_skirt_out_');
      try {
        File('${tmpIn.path}/body_casual_skirt_rigged.glb').writeAsBytesSync(
          buildTestBodyGlb(
            skinRgb: const [194, 117, 68],
            topRgb: const [234, 87, 76],
            bottomRgb: const [38, 45, 85],
            skirt: true,
          ),
        );
        File('${tmpIn.path}/body_kid_dress_rigged.glb').writeAsBytesSync(
          buildTestBodyGlb(
            scaleFactor: 0.68,
            headScale: 1.48,
            skinRgb: const [204, 148, 106],
            topRgb: const [212, 165, 122],
            bottomRgb: const [116, 60, 102],
            skirt: true,
          ),
        );
        File('${tmpIn.path}/body_kid_overalls_rigged.glb').writeAsBytesSync(
          buildTestBodyGlb(
            scaleFactor: 0.68,
            headScale: 1.48,
            skinRgb: const [196, 140, 98],
            topRgb: const [226, 176, 52],
            bottomRgb: const [44, 60, 96],
            overalls: true,
          ),
        );
        File('${tmpIn.path}/body_kid_hoodie_rigged.glb').writeAsBytesSync(
          buildTestBodyGlb(
            scaleFactor: 0.68,
            headScale: 1.48,
            skinRgb: const [148, 94, 60],
            topRgb: const [222, 92, 78],
            bottomRgb: const [64, 68, 82],
            longSleeve: true,
          ),
        );
        File('${tmpIn.path}/body_child_rigged.glb').writeAsBytesSync(
          File('${fixturesDir.path}/body_child_rigged.glb').readAsBytesSync(),
        );

        final res = bakeTownCatalog(
          BakeConfig(
            inputDir: tmpIn,
            outputDir: tmpOut,
            directions: const [BakeDirection.front],
          ),
        );
        expect(res.assetsBaked, 5);

        // Check front idle cell of body_casual_skirt_rigged.
        final skirtPng = decodePng(
          File('${tmpOut.path}/sprites/body_casual_skirt_rigged.png')
              .readAsBytesSync(),
        );
        final skirtCell = _firstCell(skirtPng, 48, 64);
        var skinCount = 0;
        var primaryCount = 0;
        var accentCount = 0;
        var torsoPrimaryCount = 0;
        var torsoSkinCount = 0;
        for (var y = 0; y < 64; y++) {
          for (var x = 0; x < 48; x++) {
            final idx = skirtCell[y * 48 + x];
            final inTorsoBox = x >= 20 && x <= 27 && y >= 17 && y <= 26;
            if (idx >= 2 && idx <= 5) {
              skinCount++;
              if (inTorsoBox) torsoSkinCount++;
            } else if (idx >= 10 && idx <= 13) {
              primaryCount++;
              if (inTorsoBox) torsoPrimaryCount++;
            } else if (idx >= 14 && idx <= 17) {
              accentCount++;
            }
          }
        }
        expect(skinCount, greaterThan(20));
        expect(primaryCount, greaterThan(40));
        expect(accentCount, greaterThan(40));
        expect(torsoPrimaryCount, greaterThan(40));
        expect(torsoSkinCount, 0);

        // Check all kid bodies have both primary and accent slots populated.
        for (final id in [
          'body_child_rigged',
          'body_kid_dress_rigged',
          'body_kid_overalls_rigged',
          'body_kid_hoodie_rigged',
        ]) {
          final png = decodePng(
            File('${tmpOut.path}/sprites/$id.png').readAsBytesSync(),
          );
          final used = png.indices!.toSet();
          expect(
            used.any((i) => i >= 10 && i <= 13),
            isTrue,
            reason: '$id missing primary (10..13) pixels',
          );
          expect(
            used.any((i) => i >= 14 && i <= 17),
            isTrue,
            reason: '$id missing accent (14..17) pixels',
          );
        }

        // Independent primary and accent palette swapping on adult & kid bodies.
        for (final id in [
          'body_casual_skirt_rigged',
          'body_kid_dress_rigged',
        ]) {
          _expectIndependentTopBottomSwap(
            decodePng(File('${tmpOut.path}/sprites/$id.png').readAsBytesSync())
                .paletteRgba!,
            primaryKey: 'shirt_indigo',
            accentKey: 'accent_olive',
          );
        }
      } finally {
        if (tmpIn.existsSync()) tmpIn.deleteSync(recursive: true);
        if (tmpOut.existsSync()) tmpOut.deleteSync(recursive: true);
      }
    });
  });

  group('hair_ponytail yaw normalization & front/back depth split', () {
    for (final invertedYaw in [false, true]) {
      test(
        'ponytail (${invertedYaw ? "180-inverted" : "normal"} yaw) centers skull cap, keeps face open, and aims tail backward',
        () {
          final tmpIn = Directory.systemTemp.createTempSync('town_pony_in_');
          final tmpOut = Directory.systemTemp.createTempSync('town_pony_out_');
          try {
            File('${tmpIn.path}/body_casual_tee_rigged.glb').writeAsBytesSync(
              File('${fixturesDir.path}/body_casual_tee_rigged.glb')
                  .readAsBytesSync(),
            );
            File(
              '${tmpIn.path}/hair_ponytail.glb',
            ).writeAsBytesSync(buildTestPonytailGlb(invertedYaw: invertedYaw));

            final res = bakeTownCatalog(
              BakeConfig(inputDir: tmpIn, outputDir: tmpOut),
            );
            final manifest = json.decode(
              File(res.manifestPath).readAsStringSync(),
            ) as Map<String, dynamic>;
            final assets = manifest['assets'] as Map<String, dynamic>;
            final hairMeta = assets['hair_ponytail'] as Map<String, dynamic>;
            final hairAnchors =
                ((hairMeta['poses'] as Map)['default'] as Map)['anchors']
                    as Map<String, dynamic>;

            // Check analyzeHairMount flipYaw180 directly.
            final ponyModel = loadGlb(
              File('${tmpIn.path}/hair_ponytail.glb').readAsBytesSync(),
            );
            final ponyMount = analyzeHairMount(
              SkeletonEvaluator(ponyModel).evaluateRest(),
            );
            expect(ponyMount.flipYaw180, invertedYaw);

            final frontPng = decodePng(
              File('${tmpOut.path}/sprites/hair_ponytail_front.png')
                  .readAsBytesSync(),
            );
            final backPng = decodePng(
              File('${tmpOut.path}/sprites/hair_ponytail_back.png')
                  .readAsBytesSync(),
            );
            final fullPng = decodePng(
              File('${tmpOut.path}/sprites/hair_ponytail.png')
                  .readAsBytesSync(),
            );

            // Row 0: front, Row 1: right, Row 2: back, Row 3: left.
            Uint8List rowCell(DecodedPng png, int row) => Uint8List.fromList([
              for (var y = 0; y < 64; y++)
                ...png.indices!.sublist(
                  (row * 64 + y) * 48,
                  (row * 64 + y) * 48 + 48,
                ),
            ]);

            final frontFaceCell = rowCell(frontPng, 0);
            final backFaceCell = rowCell(backPng, 0);
            final frontHeadAnchor =
                (hairAnchors['front'] as List).first as Map<String, dynamic>;
            final fHx = ((frontHeadAnchor['head'] as Map)['x'] as num).round();
            final fHy = ((frontHeadAnchor['head'] as Map)['y'] as num).round();

            // Center of face in hair_ponytail_front.png must be transparent (0).
            for (var dy = -2; dy <= 2; dy++) {
              for (var dx = -2; dx <= 2; dx++) {
                expect(
                  frontFaceCell[(fHy + dy) * 48 + (fHx + dx)],
                  0,
                  reason: 'Front hair layer occluded face center at ($dx, $dy)',
                );
              }
            }

            // hair_ponytail_back.png front view has back shell / ponytail pixels.
            expect(
              backFaceCell.where((idx) => idx >= 6 && idx <= 9).length,
              greaterThan(20),
            );

            (int, int) xSpan(Uint8List cell) {
              var minX = 48, maxX = -1;
              for (var y = 0; y < 64; y++) {
                for (var x = 0; x < 48; x++) {
                  if (cell[y * 48 + x] > 1) {
                    if (x < minX) minX = x;
                    if (x > maxX) maxX = x;
                  }
                }
              }
              return (minX, maxX);
            }

            double headX(String dir) =>
                (((hairAnchors[dir] as List).first as Map)['head']['x'] as num)
                    .toDouble();

            // Right view (row 1): ponytail extends behind head (x < headX).
            final rHx = headX('right');
            final (rMinX, rMaxX) = xSpan(rowCell(fullPng, 1));
            expect(rHx - rMinX, greaterThan((rMaxX - rHx) + 3));

            // Left view (row 3): ponytail extends behind head (x > headX).
            final lHx = headX('left');
            final (lMinX, lMaxX) = xSpan(rowCell(fullPng, 3));
            expect(lMaxX - lHx, greaterThan((lHx - lMinX) + 3));

            // Compositing hair_ponytail onto body_casual_tee_rigged preserves visible
            // face skin AND dark eye pixels at the center of the head.
            final bodyPng = decodePng(
              File('${tmpOut.path}/sprites/body_casual_tee_rigged.png')
                  .readAsBytesSync(),
            );
            final bodyMeta =
                assets['body_casual_tee_rigged'] as Map<String, dynamic>;
            final bodyFrontAnchor =
                (((bodyMeta['poses'] as Map)['idle'] as Map)['anchors']
                        as Map)['front']
                    as List;
            final composed = composeCharacterCell(
              bodyFrame: BakedFrameData(
                indices: _firstCell(bodyPng, 48, 64),
                anchors: _parseAnchors(
                  bodyFrontAnchor.first as Map<String, dynamic>,
                ),
              ),
              cellW: 48,
              cellH: 64,
              bodyPalette: bodyPng.paletteRgba!,
              hairBack: BakedFrameData(
                indices: backFaceCell,
                anchors: _parseAnchors(frontHeadAnchor),
              ),
              hairFront: BakedFrameData(
                indices: frontFaceCell,
                anchors: _parseAnchors(frontHeadAnchor),
              ),
              hairPalette: backPng.paletteRgba!,
              hairW: 48,
              hairH: 64,
            );

            final bAnchor = _parseAnchors(
              bodyFrontAnchor.first as Map<String, dynamic>,
            );
            final bHx = bAnchor.head.x.round();
            final bHy = bAnchor.head.y.round();
            var visibleSkinInFace = 0;
            var visibleDarkEyeInFace = 0;
            for (var y = bHy - 4; y <= bHy + 4; y++) {
              for (var x = bHx - 4; x <= bHx + 4; x++) {
                final o = (y * 48 + x) * 4;
                if (composed[o + 3] < 200) continue;
                final r = composed[o];
                final g = composed[o + 1];
                final b = composed[o + 2];
                final luma = 0.299 * r + 0.587 * g + 0.114 * b;
                if (luma < 58) {
                  visibleDarkEyeInFace++;
                } else if (r > b + 30 && luma > 100) {
                  visibleSkinInFace++;
                }
              }
            }
            expect(visibleSkinInFace, greaterThan(10));
            expect(visibleDarkEyeInFace, greaterThan(0));
          } finally {
            if (tmpIn.existsSync()) tmpIn.deleteSync(recursive: true);
            if (tmpOut.existsSync()) tmpOut.deleteSync(recursive: true);
          }
        },
      );
    }
  });
}
