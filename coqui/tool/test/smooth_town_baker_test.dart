import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:test/test.dart';

import '../bake_town_sprites.dart';
import '../pack_town_creator_sprites.dart';
import '../pack_town_world_sprites.dart';
import '../town_baker/glb_loader.dart';
import '../town_baker/math3d.dart';
import '../town_baker/palette.dart';
import '../town_baker/png_codec.dart';
import '../town_baker/rasterizer.dart';
import '../town_baker/sample_fixtures.dart';
import '../town_baker/skeleton.dart';
import '../town_baker/smooth_pack.dart';
import '../town_baker/smooth_sampling.dart';
import '../town_baker/town_runtime_color.dart';

const _fixtureDir = 'tool/test/fixtures/town_baker';

GlbMaterial _material({
  Vec4 factor = const Vec4(0.5, 0.6, 0.7, 1),
  String alphaMode = 'OPAQUE',
  DecodedPng? texture,
}) => GlbMaterial(
  name: '',
  baseColorFactor: factor,
  baseColorTexture: texture,
  alphaMode: alphaMode,
  alphaCutoff: 0.5,
  doubleSided: true,
);

SkinnedPrimitive _triangle(double z, int material) => SkinnedPrimitive(
  positions: Float32List.fromList([-2, 2, z, -2, -2, z, 2, 2, z]),
  normals: null,
  texCoords: null,
  indices: Uint32List.fromList([0, 1, 2]),
  materialIndex: material,
  dominantBoneNames: const ['', '', ''],
);

({Uint8List rgba, Uint8List? maskRgba, FrameAnchors anchors}) _render({
  required List<GlbMaterial> materials,
  required List<SkinnedPrimitive> primitives,
  required int ssaa,
}) => OrthoPixelRasterizer.rasterizeSmoothPose(
  model: GlbModel(
    nodes: const [],
    rootNodes: const [],
    meshes: const [],
    materials: materials,
    skins: const [],
    animations: const [],
  ),
  pose: EvaluatedPose(
    primitives: primitives,
    metrics: const PoseMetrics(
      feetY: -1,
      headCenter: Vec3(0, 1, 0),
      headTop: Vec3(0, 1.5, 0),
      headRadius: 0.5,
      leftHand: Vec3(-1, 0, 0),
      rightHand: Vec3(1, 0, 0),
      bbox3d: Bbox3d(min: Vec3(-2, -2, 0), max: Vec3(2, 2, 1)),
    ),
    worldMatrices: const [],
    jointNamesByNode: const {},
  ),
  camera: const OrthoCamera(
    cellWidth: 4,
    cellHeight: 4,
    pixelsPerMeter: 1,
    worldOriginX: 0,
    worldOriginZ: 0,
    groundWorldY: 0,
    groundPixelY: 2,
  ),
  direction: BakeDirection.front,
  classifier: PixelClassifier(
    category: AssetCategory.prop,
    assetId: 'prop_test',
  ),
  factor: ssaa,
  mask: false,
);

Map<String, dynamic> _json(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

DecodedPng _restore(Uint8List bin, Map cell, {bool mask = false}) {
  final offset = cell[mask ? 'maskOffset' : 'offset'] as int;
  final length = cell[mask ? 'maskLength' : 'length'] as int;
  final width = cell['width'] as int, height = cell['height'] as int;
  final x = cell['cropX'] as int, y = cell['cropY'] as int;
  final image = decodePng(
    Uint8List.sublistView(bin, offset, offset + length),
    strictRgba: true,
  );
  expect(image.width, cell['cropWidth']);
  expect(image.height, cell['cropHeight']);
  expect(x, inInclusiveRange(0, width - image.width));
  expect(y, inInclusiveRange(0, height - image.height));
  if (!mask) {
    final rect = rgbaBounds(image.rgba, image.width).rect;
    expect((rect.x, rect.y), (0, 0));
    if (rect.width == 0) {
      expect((x, y, image.width, image.height), (0, 0, 1, 1));
    } else {
      expect((rect.width, rect.height), (image.width, image.height));
    }
  }
  final rgba = Uint8List(width * height * 4);
  if (mask) {
    for (var i = 3; i < rgba.length; i += 4) {
      rgba[i] = 255;
    }
  }
  for (var row = 0; row < image.height; row++) {
    final start = ((y + row) * width + x) * 4;
    rgba.setRange(
      start,
      start + image.width * 4,
      image.rgba,
      row * image.width * 4,
    );
  }
  return DecodedPng(width: width, height: height, rgba: rgba);
}

Iterable<int> _channel(DecodedPng image, int channel) sync* {
  for (var i = channel; i < image.rgba.length; i += 4) {
    yield image.rgba[i];
  }
}

void _checkSliceOffsets(List<Map> cells, int total, {bool mask = false}) {
  var end = 0;
  final lengths = <int, int>{};
  void check(int offset, int length) {
    if (lengths.containsKey(offset)) {
      expect(length, lengths[offset]);
    } else {
      expect(offset, end);
      expect(length, greaterThan(0));
      lengths[offset] = length;
      end += length;
    }
  }

  for (final cell in cells) {
    check(cell['offset'] as int, cell['length'] as int);
    if (mask) {
      check(cell['maskOffset'] as int, cell['maskLength'] as int);
    }
  }
  expect(end, total);
}

int _filterZeroPngLength(int width, int height, Uint8List pixels) {
  final stride = width * 4;
  final scanlines = Uint8List((stride + 1) * height);
  for (var y = 0; y < height; y++) {
    final start = y * (stride + 1) + 1;
    scanlines.setRange(start, start + stride, pixels, y * stride);
  }
  // Signature, 13-byte IHDR and three 12-byte chunk wrappers.
  return 57 + ZLibCodec(level: 9).encode(scanlines).length;
}

void main() {
  group('Town runtime color', () {
    test('world RGB rounds within one byte and preserves every alpha', () {
      final original = Uint8List.fromList([
        for (var value = 0; value < 256; value++) ...[
          value,
          255 - value,
          (value + 37) % 256,
          value,
        ],
      ]);
      for (final category in [
        AssetCategory.animal,
        AssetCategory.exterior,
        AssetCategory.prop,
        AssetCategory.vehicle,
      ]) {
        final rgba = Uint8List.fromList(original);
        applyTownRuntimeColor(category, category.id, rgba, null);
        for (var pixel = 0; pixel < rgba.length; pixel += 4) {
          for (var channel = 0; channel < 3; channel++) {
            final offset = pixel + channel;
            final value = original[offset];
            final reason = '${category.id}, channel $channel, input $value';
            expect(
              (rgba[offset] - value).abs(),
              lessThanOrEqualTo(1),
              reason: reason,
            );
            expect(rgba[offset] % 3, 0, reason: reason);
          }
          expect(rgba[pixel + 3], original[pixel + 3]);
        }
      }
    });

    test('preserves fixed RGB, mask bytes, accessory RGBA, and alpha', () {
      final original = Uint8List.fromList([
        ...[11, 79, 215, 92],
        ...[70, 81, 95, 0],
        ...[63, 59, 43, 1],
        ...[88, 41, 61, 128],
        ...[208, 172, 44, 255],
      ]);
      final originalMask = Uint8List.fromList([
        ...[smoothFixedBand, 137, 42, 17],
        ...[smoothSkinBand, 61, 27, 83],
        ...[smoothHairBand, 218, 7, 255],
        ...[smoothPrimaryBand, 55, 28, 245],
        ...[smoothAccentBand, 42, 14, 64],
      ]);
      final rgba = Uint8List.fromList(original);

      final mask = Uint8List.fromList(originalMask);
      applyTownRuntimeColor(AssetCategory.body, 'body_child', rgba, mask);
      expect(rgba.take(4), original.take(4));
      expect(mask, originalMask);
      for (var alpha = 3; alpha < rgba.length; alpha += 4) {
        expect(rgba[alpha], original[alpha]);
      }

      for (final accessoryMask in [null, mask]) {
        rgba.setAll(0, original);
        applyTownRuntimeColor(
          AssetCategory.accessory,
          'acc_glasses_round',
          rgba,
          accessoryMask,
        );
        expect(rgba, original);
        expect(mask, originalMask);
      }
    });

    test(
      'dark eye candidates require all three channels below 65 and no skin',
      () {
        for (final (band, r, g, b, isEye) in [
          (smoothHairBand, 64, 64, 64, true),
          (smoothHairBand, 65, 64, 64, false),
          (smoothHairBand, 64, 65, 64, false),
          (smoothHairBand, 64, 64, 65, false),
          (smoothPrimaryBand, 30, 40, 50, true),
          (smoothAccentBand, 30, 40, 50, true),
          (smoothSkinBand, 30, 40, 50, false),
          (smoothFixedBand, 30, 40, 50, true),
        ]) {
          final rgba = Uint8List.fromList([r, g, b, 137]);
          final mask = Uint8List.fromList([band, 127, 0, 255]);
          applyTownRuntimeColor(AssetCategory.body, 'body_child', rgba, mask);
          expect(
            band != smoothSkinBand && rgba.take(3).every((value) => value < 65),
            isEye,
            reason: 'band $band, RGB ($r, $g, $b)',
          );
        }
      },
    );

    test('glasses retain the hoodie pupil and both brightness cutoffs', () {
      // body_hoodie idle/front frame 0, (75, 52), is the sole right pupil.
      for (final (band, r, g, b) in [
        (smoothSkinBand, 64, 32, 15),
        (smoothSkinBand, 95, 32, 32),
        (smoothSkinBand, 64, 48, 48),
        (smoothSkinBand, 64, 64, 64),
        (smoothPrimaryBand, 120, 120, 119),
        (smoothPrimaryBand, 120, 120, 120),
      ]) {
        final original = Uint8List.fromList([r, g, b, 255]);
        final rgba = Uint8List.fromList(original);
        final mask = Uint8List.fromList([band, 82, 0, 255]);
        applyTownRuntimeColor(AssetCategory.body, 'body_hoodie', rgba, mask);
        final cutoff = band == smoothSkinBand ? 160 : 360;
        expect(rgba[0] + rgba[1] + rgba[2] < cutoff, r + g + b < cutoff);
        if (band == smoothSkinBand && r + g + b < cutoff) {
          expect(rgba, original);
        }
      }
    });

    test('overalls keep the strict blue denim test on the primary band', () {
      for (final (id, band, r, b, isDenim) in [
        ('body_kid_overalls', smoothPrimaryBand, 90, 102, false),
        ('body_kid_overalls', smoothPrimaryBand, 90, 103, true),
        ('body_kid_overalls', smoothPrimaryBand, 30, 43, true),
        ('body_kid_overalls', smoothPrimaryBand, 103, 90, false),
        ('body_kid_overalls', smoothAccentBand, 90, 103, false),
        ('body_child', smoothPrimaryBand, 90, 103, false),
      ]) {
        final rgba = Uint8List.fromList([r, 45, b, 192]);
        final mask = Uint8List.fromList([band, 127, 0, 255]);
        applyTownRuntimeColor(AssetCategory.body, id, rgba, mask);
        expect(
          rgba[2] > rgba[0] + 12,
          isDenim,
          reason: '$id, band $band, red $r, blue $b',
        );
      }
    });

    test(
      'runtime swatches reproduce all tinted samples at every mask light',
      () {
        // Mirror Town's mask and swatch calculation without importing the feature.
        const swatches = {
          smoothSkinBand: [185, 135, 93],
          smoothHairBand: [66, 31, 21],
          smoothPrimaryBand: [230, 72, 32],
          smoothAccentBand: [32, 91, 219],
        };
        const colors = [
          [0, 0, 0],
          [30, 45, 43],
          [64, 64, 64],
          [65, 64, 64],
          [64, 65, 64],
          [64, 64, 65],
          [90, 150, 102],
          [90, 150, 103],
          [230, 255, 6],
          [255, 255, 255],
        ];
        final rgba = Uint8List.fromList([
          for (final band in swatches.keys)
            for (final rgb in colors)
              for (var light = 0; light < 256; light++) ...[
                ...rgb,
                (light + band * 47) % 256,
              ],
        ]);
        final mask = Uint8List.fromList([
          for (final band in swatches.keys)
            for (final _ in colors)
              for (var light = 0; light < 256; light++) ...[
                band,
                light,
                0,
                255,
              ],
        ]);

        Uint8List recolor(Uint8List input, Uint8List mask, bool splitDenim) {
          final result = Uint8List(input.length);
          for (var i = 0; i < input.length; i += 4) {
            final alpha = input[i + 3];
            if (alpha == 0) continue;
            final band = mask[i];
            final denim =
                splitDenim &&
                band == smoothPrimaryBand &&
                input[i + 2] > input[i] + 12;
            final swatch = swatches[denim ? smoothAccentBand : band]!;
            final light = 2 * mask[i + 1] / 255;
            result.setAll(i, [
              for (final channel in swatch)
                (channel * light).round().clamp(0, 255),
              alpha,
            ]);
          }
          return result;
        }

        for (final (category, id, splitDenim) in [
          (AssetCategory.body, 'body_child', false),
          (AssetCategory.body, 'body_kid_overalls', true),
          (AssetCategory.hair, 'hair_short_messy', false),
        ]) {
          final runtimeRgba = Uint8List.fromList(rgba);
          final runtimeMask = Uint8List.fromList(mask);
          applyTownRuntimeColor(category, id, runtimeRgba, runtimeMask);
          expect(runtimeRgba, isNot(equals(rgba)), reason: id);
          expect(runtimeMask, mask, reason: id);
          expect(
            recolor(runtimeRgba, runtimeMask, splitDenim),
            recolor(rgba, mask, splitDenim),
            reason: id,
          );
        }
      },
    );

    test('bake CLI rejects --town-runtime without smooth mode', () {
      final temp = Directory.systemTemp.createTempSync('town-runtime-options-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final output = Directory('${temp.path}/baked');
      final result = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/bake_town_sprites.dart',
        '--input',
        temp.path,
        '--output',
        output.path,
        '--town-runtime',
      ]);
      expect(result.exitCode, 2, reason: '${result.stderr}');
      expect(
        result.stderr,
        contains('--town-runtime requires --smooth or --ssaa'),
      );
      expect(output.existsSync(), isFalse);
    });
  });

  test('scores all five PNG filters against unfiltered rows and breaks ties by filter number', () {
    const rows = [
      [108, 3, 166, 40, 30, 81, 10, 33],
      [237, 32, 66, 176, 255, 41, 98, 97],
      [238, 70, 123, 228, 167, 198, 7, 114],
      [149, 152, 57, 177, 156, 17, 215, 179],
      [165, 225, 155, 198, 73, 117, 37, 31],
    ];
    final pixels = Uint8List.fromList([for (final row in rows) ...row]);
    final png = encodeRgbaPng(2, 5, pixels);
    // The sole IDAT chunk follows the 33-byte signature and IHDR.
    final idatEnd = 41 + ByteData.sublistView(png).getUint32(33);
    final scanlines = zlib.decode(Uint8List.sublistView(png, 41, idatEnd));
    expect([for (var y = 0; y < 5; y++) scanlines[y * 9]], [0, 1, 2, 3, 4]);
    expect(decodePng(png, strictRgba: true).rgba, pixels);
  });

  test('adaptive RGBA filtering compresses a gradient better than filter 0 at level 9', () {
    const width = 192, height = 128;
    final pixels = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        pixels[i] = x + 2 * y;
        pixels[i + 1] = 3 * x + y;
        pixels[i + 2] = 5 * x + 7 * y;
        pixels[i + 3] = x + y;
      }
    }
    final png = encodeRgbaPng(width, height, pixels);
    expect(
      png.length,
      lessThan(_filterZeroPngLength(width, height, pixels) ~/ 4),
    );
    expect(decodePng(png, strictRgba: true).rgba, pixels);
    expect(encodeRgbaPng(width, height, pixels), png);
  });

  test(
    'cropping preserves transparent holes and partial alpha byte for byte',
    () {
      const width = 5, height = 4;
      final color = Uint8List(width * height * 4);
      final mask = Uint8List(width * height * 4);
      for (var i = 3; i < mask.length; i += 4) {
        mask[i] = 255;
      }
      final emptyMask = Uint8List.fromList(mask);
      color.setAll((width + 1) * 4, [
        23,
        51,
        80,
        1,
        24,
        99,
        7,
        0,
        8,
        7,
        6,
        173,
      ]);
      mask.setAll((width + 1) * 4, [
        1,
        40,
        0,
        255,
        0,
        88,
        0,
        255,
        4,
        123,
        0,
        255,
      ]);
      final bin = BytesBuilder(copy: false);
      final writer = SmoothPackWriter(bin);
      Map<String, int> append(Uint8List rgba, Uint8List mask) => writer.append(
        SmoothPngCell(
          color: rgba,
          mask: mask,
          width: width,
          height: height,
          visible: rgbaBounds(rgba, width),
        ),
      );
      final cropped = append(color, mask);
      final clear = Uint8List(width * height * 4);
      final empty = append(clear, emptyMask);
      final bytes = bin.takeBytes();
      expect(
        (
          cropped['cropX'],
          cropped['cropY'],
          cropped['cropWidth'],
          cropped['cropHeight'],
        ),
        (1, 1, 3, 1),
      );
      expect(_restore(bytes, cropped).rgba, color);
      expect(_restore(bytes, cropped, mask: true).rgba, mask);
      expect(_restore(bytes, empty).rgba, clear);
      expect(_restore(bytes, empty, mask: true).rgba, emptyMask);
      _checkSliceOffsets([cropped, empty], bytes.length, mask: true);
    },
  );

  test(
    'wrapped texel-center bilinear sampling multiplies all four factors',
    () {
      final material = _material(
        factor: const Vec4(0.5, 0.25, 1, 0.5),
        texture: DecodedPng(
          width: 2,
          height: 2,
          rgba: Uint8List.fromList([
            40,
            80,
            120,
            200,
            120,
            160,
            200,
            120,
            80,
            120,
            160,
            160,
            160,
            200,
            240,
            80,
          ]),
        ),
      );
      expect(sampleMaterialColor(material, 0, 0), (20, 20, 120, 100));
      expect(sampleMaterialColor(material, 0, 0, smooth: true), (
        50,
        35,
        180,
        70,
      ));
      expect(sampleSmoothMaterial(material, 0.25, 0.25), (20, 20, 120, 100));
      expect(sampleSmoothMaterial(material, 0.5, 0.5), (50, 35, 180, 70));
      expect(sampleSmoothMaterial(material, 0, 0), (50, 35, 180, 70));
      expect(sampleSmoothMaterial(material, 1, -1), (50, 35, 180, 70));
      expect(sampleSmoothMaterial(material, -0.25, 1.25), (60, 40, 200, 60));
    },
  );

  for (final (factor, edgeAlpha) in [(2, 191), (4, 159)]) {
    test('${factor}x SSAA yields straight RGBA and output-space anchors', () {
      final result = _render(
        materials: [_material()],
        primitives: [_triangle(0, 0)],
        ssaa: factor,
      );
      expect(result.rgba[3], 255);
      expect(result.rgba[(1 * 4 + 2) * 4 + 3], edgeAlpha);
      expect(result.rgba[(3 * 4 + 3) * 4 + 3], 0);
      expect(
        result.rgba.sublist((1 * 4 + 2) * 4, (1 * 4 + 2) * 4 + 3),
        result.rgba.sublist(0, 3),
      );
      expect(result.anchors.feet.toJson(), {'x': 2, 'y': 3});
      expect(result.anchors.headRadiusPx, 0.5);
      expect(result.anchors.bbox2d.toJson(), {
        'x': 0,
        'y': 0,
        'width': 4,
        'height': 4,
      });
    });
  }

  test(
    'MASK discards coverage, OPAQUE ignores alpha, BLEND sorts by depth',
    () {
      final opaque = _material(factor: const Vec4(0, 0, 1, 0));
      final blend = _material(
        factor: const Vec4(1, 0, 0, 0.25),
        alphaMode: 'BLEND',
      );
      final discard = _material(
        factor: const Vec4(0, 1, 0, 0.49),
        alphaMode: 'MASK',
      );
      final keep = _material(
        factor: const Vec4(0, 1, 0, 0.5),
        alphaMode: 'MASK',
      );
      final materials = [opaque, blend, discard, keep];
      final mixed = _render(
        materials: materials,
        primitives: [_triangle(1, 1), _triangle(2, 2), _triangle(0, 0)],
        ssaa: 4,
      );
      final reordered = _render(
        materials: materials,
        primitives: [_triangle(0, 0), _triangle(2, 2), _triangle(1, 1)],
        ssaa: 4,
      );
      expect(mixed.rgba, reordered.rgba);
      expect(mixed.rgba[0], greaterThan(0));
      expect(mixed.rgba[1], 0);
      expect(mixed.rgba[2], greaterThan(mixed.rgba[0]));
      expect(mixed.rgba[3], 255);
      final masked = _render(
        materials: materials,
        primitives: [_triangle(2, 3), _triangle(1, 1)],
        ssaa: 2,
      );
      expect(masked.rgba.sublist(0, 4), [0, greaterThan(0), 0, 255]);
      final translucent = _render(
        materials: materials,
        primitives: [_triangle(1, 1)],
        ssaa: 2,
      );
      expect(translucent.rgba[3], 64);
    },
  );

  test(
    'smooth light is continuous and masks average the dominant visible band',
    () {
      final shades = {
        for (var i = 0; i < 16; i++)
          (smoothLightMultiplier(
                    Vec3(math.sin(i / 20), 0, math.cos(i / 20)),
                    Vec3.unitY,
                  ) *
                  127.5)
              .round(),
      };
      expect(shades.length, greaterThan(12));

      final samples = SmoothSampleBuffer(1, 1, 2, mask: true);
      void write(int i, int band, double light, {double alpha = 1}) {
        samples.write(
          i,
          depth: 0,
          r: 120,
          g: 40,
          b: 20,
          alpha: alpha,
          band: band,
          light: light,
        );
      }

      write(0, smoothSkinBand, 0.5);
      write(1, smoothFixedBand, 0.7, alpha: 0.5);
      write(2, smoothSkinBand, 1.5);
      write(3, smoothHairBand, 0.7);
      final resolved = samples.resolve();
      expect(resolved.rgba, [120, 40, 20, 223]);
      expect(resolved.maskRgba, [1, 128, 0, 255]);
    },
  );

  test('evaluates companion clips at frame/count and creates a full breathing cycle', () {
    GlbModel fixture(String id) =>
        loadGlb(File('$_fixtureDir/$id.glb').readAsBytesSync());
    final rig = SkeletonEvaluator(fixture('body_casual_tee_rigged'));
    final clip = fixture('body_casual_tee_walk').animations.first;
    final at = rig.evaluatePose(
      TownPoseId.walk,
      11,
      walkAnim: clip,
      frameCount: 12,
    );
    final reference = rig.evaluateAnimation(clip, clip.duration * 11 / 12);
    final start = rig.evaluateAnimation(clip, 0);
    expect(at.primitives.first.positions, reference.primitives.first.positions);
    expect(
      at.primitives.first.positions,
      isNot(start.primitives.first.positions),
    );
    final bob = [
      for (var i = 0; i < 6; i++)
        rig
            .proceduralSpecForPose(TownPoseId.idle, i, frameCount: 6)
            .hipsWorldOffset
            .y,
    ];
    expect(bob[0], 0);
    expect(bob[1], lessThan(bob[2]));
    expect(bob[2], lessThan(bob[3]));
    expect(bob[5], closeTo(bob[1], 1e-8));
    expect(
      rig
          .proceduralSpecForPose(TownPoseId.run, 4, frameCount: 8)
          .hipsWorldOffset
          .y,
      rig
          .proceduralSpecForPose(TownPoseId.run, 6, frameCount: 12)
          .hipsWorldOffset
          .y,
    );
  });

  test('Dress shares the Casual rig and covers the moving thighs in both views', () {
    final temp = Directory.systemTemp.createTempSync('smooth-outfits-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final input = Directory('${temp.path}/models')..createSync();
    final output = Directory('${temp.path}/baked');
    File('${input.path}/body_kid_dress.glb').writeAsBytesSync(
      buildTestBodyGlb(skirt: true, topRgb: const [208, 60, 43]),
    );
    final config = BakeConfig(
      inputDir: input,
      outputDir: output,
      smooth: true,
      angledCharacters: true,
      walkFrames: 8,
      idleFrames: 4,
      cellSizeOverride: (width: 72, height: 96),
    );
    expect(() => bakeTownCatalog(config), throwsArgumentError);
    File('${input.path}/body_child_rigged.glb')
        .writeAsBytesSync(buildTestBodyGlb(scaleFactor: 0.68, headScale: 1.48));
    File('$_fixtureDir/body_casual_tee_walk.glb')
        .copySync('${input.path}/body_child_walk.glb');
    File('$_fixtureDir/hair_bob.glb')
        .copySync('${input.path}/hair_short_messy.glb');
    final assets = _json(File(bakeTownCatalog(config).manifestPath))['assets'];
    final child = assets['body_child_rigged'], dress = assets['body_kid_dress'];
    final hair = assets['hair_short_messy'];
    Uint8List read(
      Map asset,
      int row,
      int col, {
      String layer = 'main',
      bool mask = false,
    }) => decodePng(
      File(
        '${output.path}/${asset['cellDirectory']}/${smoothCellFilename(row, col, layer, mask: mask)}',
      ).readAsBytesSync(),
    ).rgba;
    for (final (row, dir) in BakeDirection.eightYaws.indexed) {
      final whole = read(hair, row, 0);
      final front = read(hair, row, 0, layer: 'front');
      final back = read(hair, row, 0, layer: 'back');
      final headY =
          hair['poses']['default']['anchors'][dir.id][0]['head']['y'] as num;
      final end = headY.floor() * 72 * 4;
      expect(whole.take(end).any((byte) => byte != 0), isTrue);
      expect(front.take(end), whole.take(end), reason: 'crown at ${dir.id}');
      expect(back.take(end), everyElement(0));
      for (final pose in ['idle', 'walk']) {
        final spec = dress['poses'][pose];
        for (var f = 0; f < spec['frameCount']; f++) {
          final a = spec['anchors'][dir.id][f];
          final b = child['poses'][pose]['anchors'][dir.id][f];
          for (final k in [
            'feet',
            'head',
            'headRadiusPx',
            'handRight',
            'handLeft',
          ]) {
            expect(a[k], b[k], reason: '$pose/${dir.id}/$f $k');
          }
          if (dir != BakeDirection.front && dir != BakeDirection.back) continue;
          final col = (spec['startColumn'] as int) + f;
          final center = (a['feet']['x'] as num).round();
          int hem(Map asset) {
            final pixels = read(asset, row, col, mask: true);
            var bottom = -1;
            for (var x = center - 2; x <= center + 2; x++) {
              var foundPants = false;
              var count = 0;
              for (var y = 0; y < 96; y++) {
                final band = pixels[4 * (y * 72 + x)];
                if (band == smoothAccentBand) foundPants = true;
                if (band == smoothPrimaryBand) {
                  expect(
                    foundPants,
                    isFalse,
                    reason: 'pants above hem at $pose/${dir.id}/$f ($x,$y)',
                  );
                  count++;
                  bottom = math.max(bottom, y);
                }
              }
              expect(count, greaterThan(2));
            }
            return bottom;
          }

          expect(hem(dress), greaterThan(hem(child)));
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('v2 fixture catalog', () {
    late Directory temp;
    late Directory input;
    late Directory baked;
    late Map<String, dynamic> manifest;
    const includedCreator = {
      'body_casual_tee',
      'body_child',
      'hair_bob',
      'hair_ponytail',
      'acc_glasses_round',
      'acc_mustache',
      'acc_sunhat',
      'acc_tote_bag',
    };
    final exclude = {
      ...creatorBodyIds,
      ...creatorHairIds,
      ...creatorGearIds,
    }.difference(includedCreator);

    BakeConfig config(Directory destination) => BakeConfig(
      inputDir: input,
      outputDir: destination,
      smooth: true,
      cellSizeOverride: (width: 36, height: 48),
      walkFrames: 8,
      idleFrames: 4,
      angledProps: true,
      angledCharacters: true,
    );
    Map asset(String id) => manifest['assets'][id] as Map;
    File sourceCell(
      String id,
      int row,
      int col, {
      String layer = 'main',
      bool mask = false,
    }) => File(
      '${baked.path}/${asset(id)['cellDirectory']}/${smoothCellFilename(row, col, layer, mask: mask)}',
    );

    setUpAll(() {
      temp = Directory.systemTemp.createTempSync('town-smooth-test-');
      input = Directory('${temp.path}/models')..createSync();
      baked = Directory('${temp.path}/baked');
      for (final f in Directory(_fixtureDir).listSync().whereType<File>()) {
        f.copySync('${input.path}/${f.uri.pathSegments.last}');
      }
      for (final (from, into) in [
        ('prop_mug', 'ext_fixture'),
        ('hair_bob', 'hair_ponytail'),
        ('prop_mug', 'acc_mustache'),
        ('prop_mug', 'acc_sunhat'),
        ('prop_mug', 'acc_tote_bag'),
      ]) {
        File('$_fixtureDir/$from.glb').copySync('${input.path}/$into.glb');
      }
      bakeTownCatalog(config(baked));
      manifest = _json(File('${baked.path}/manifest.json'));
    });

    tearDownAll(() => temp.deleteSync(recursive: true));

    test('writes all body poses, independent bands, head mounts and output timings', () {
      expect(manifest['version'], 2);
      expect(manifest['ssaa'], 2);
      final body = asset('body_casual_tee_rigged');
      expect(body['directions'], BakeDirection.eightYaws.map((d) => d.id));
      final poses = body['poses'] as Map;
      expect(poses.keys, unorderedEquals(TownPoseId.values.map((p) => p.id)));
      expect(poses['idle']['frameCount'], 4);
      expect(poses['idle']['frameDurationMs'], 500);
      expect(poses['walk']['startColumn'], 4);
      expect(poses['walk']['frameCount'], 8);
      expect(poses['walk']['frameDurationMs'], 75);
      expect(poses['run']['startColumn'], 12);
      expect(poses['run']['frameCount'], 8);
      expect(poses['run']['frameDurationMs'] * 8, 426);
      expect(poses['seated']['frameCount'], 2);
      for (final pose in poses.values.cast<Map>()) {
        for (final row in (pose['anchors'] as Map).values.cast<List>()) {
          expect(row.length, pose['frameCount']);
        }
      }
      final front = decodePng(
        sourceCell(
          'body_casual_tee_rigged',
          0,
          0,
          mask: true,
        ).readAsBytesSync(),
      );
      expect(_channel(front, 0).toSet(), containsAll([0, 1, 3, 4]));
      expect(_channel(front, 1).toSet().length, greaterThan(8));
      expect(_channel(front, 2).toSet(), {0});
      expect(_channel(front, 3).toSet(), {255});
      expect(asset('hair_bob')['headMount'], isA<Map>());
      for (final id in ['acc_glasses_round', 'acc_helmet_moto']) {
        final fixedAlphas = <int>{};
        for (var row = 0; row < BakeDirection.eightYaws.length; row++) {
          final color = decodePng(sourceCell(id, row, 0).readAsBytesSync());
          final mask = decodePng(
            sourceCell(id, row, 0, mask: true).readAsBytesSync(),
          );
          for (var i = 0; i < color.rgba.length; i += 4) {
            if (mask.rgba[i] == smoothFixedBand) {
              fixedAlphas.add(color.rgba[i + 3]);
            }
          }
        }
        expect(fixedAlphas, contains(inInclusiveRange(1, 254)), reason: id);
      }
    });

    test('jobs 1 and 3 write identical manifests and every PNG byte', () async {
      final parallel = Directory('${temp.path}/parallel');
      await bakeTownCatalogAsync(config(parallel), jobs: 3);
      final files = baked.listSync(recursive: true).whereType<File>();
      for (final file in files) {
        final relative = file.path.substring(baked.path.length);
        expect(
          File('${parallel.path}$relative').readAsBytesSync(),
          file.readAsBytesSync(),
          reason: relative,
        );
      }
    });

    test('packs all four world categories as contiguous PNGs and preserves anchors', () {
      WorldSpritePackResult pack(
        String name, {
        Set<WorldSpriteCategory>? categories,
      }) => packTownWorldSprites(
        WorldSpritePackConfig(
          inputDir: baked,
          outputDir: Directory('${temp.path}/$name'),
          angled: true,
          smooth: true,
          categories: categories ?? WorldSpriteCategory.values.toSet(),
        ),
      );
      final a = pack('world');
      final b = pack('world-repeat');
      final data = _json(File(a.manifestPath));
      final bytes = File(a.binaryPath).readAsBytesSync();
      expect(
        a.manifestPath,
        endsWith('town_world_smooth_angled_manifest.json'),
      );
      expect(a.spriteCount, 4);
      expect(a.totalCells, 16);
      expect(a.categoryCounts.values, everyElement(1));
      expect(data['version'], 2);
      expect(data['encoding'], smoothPngEncoding);
      expect(
        File(b.manifestPath).readAsBytesSync(),
        File(a.manifestPath).readAsBytesSync(),
      );
      expect(File(b.binaryPath).readAsBytesSync(), bytes);
      final cells = <Map>[];
      for (final id in [
        'ani_coqui',
        'ext_fixture',
        'prop_mug',
        'veh_car_sedan',
      ]) {
        final poses = data['sprites'][id]['poses'] as Map;
        final original = asset(id)['poses']['default']['anchors'];
        for (final (i, dir) in BakeDirection.diagonalYaws.indexed) {
          final cell = poses['default']['directions'][dir.id][0] as Map;
          cells.add(cell);
          expect(cell['anchors'], original[dir.id][0]);
          expect(cell['ax'], original[dir.id][0]['feet']['x']);
          expect(cell['ay'], original[dir.id][0]['feet']['y']);
          final bbox = original[dir.id][0]['bbox2d'] as Map;
          expect(cell['bbox'], {
            'x': bbox['x'],
            'y': bbox['y'],
            'w': bbox['width'],
            'h': bbox['height'],
          });
          expect(
            _restore(bytes, cell).rgba,
            decodePng(sourceCell(id, i, 0).readAsBytesSync()).rgba,
          );
        }
      }
      _checkSliceOffsets(cells, bytes.length);
      final extOnly = pack('world-ext', categories: {WorldSpriteCategory.ext});
      expect(extOnly.categoryCounts[WorldSpriteCategory.ext], 1);
      expect(extOnly.spriteCount, 1);
    });

    test(
      'creator PNGs round trip with poses, mounts, layers and face hair remap',
      () {
        CreatorPack pack() => packCreatorSprites(
          [baked],
          exclude: exclude,
          angled: true,
          smooth: true,
        );
        final a = pack(), b = pack();
        expect(a.manifestJson, b.manifestJson);
        expect(a.bin, b.bin);
        final data = jsonDecode(a.manifestJson);
        expect(data['version'], 2);
        expect(data['maskEncoding'], smoothMaskEncoding);
        expect((data['cellWidth'], data['cellHeight']), (36, 48));
        final cells = <Map>[];
        for (final id in ['body_child', 'body_casual_tee']) {
          final body = data['bodies'][id]['poses'] as Map;
          expect(body.keys, ['idle', 'walk', 'run']);
          for (final pose in body.keys) {
            final source = asset('${id}_rigged')['poses'][pose];
            expect(body[pose]['frameDurationMs'], source['frameDurationMs']);
            for (final (row, dir) in BakeDirection.eightYaws.indexed) {
              final frames = body[pose][dir.id] as List;
              expect(frames.length, source['frameCount']);
              for (final (frame, cell) in frames.cast<Map>().indexed) {
                cells.add(cell);
                expect(cell['anchors'], source['anchors'][dir.id][frame]);
                expect(cell['headX'], cell['anchors']['head']['x']);
                expect(cell['headY'], cell['anchors']['head']['y']);
                expect(cell['handX'], cell['anchors']['handRight']['x']);
                expect(cell['handY'], cell['anchors']['handRight']['y']);
                final bbox = cell['anchors']['bbox2d'];
                expect(
                  (
                    cell['cropX'],
                    cell['cropY'],
                    cell['cropWidth'],
                    cell['cropHeight'],
                  ),
                  (bbox['x'], bbox['y'], bbox['width'], bbox['height']),
                );
                final col = (source['startColumn'] as int) + frame;
                expect(
                  _restore(a.bin, cell).rgba,
                  decodePng(
                    sourceCell('${id}_rigged', row, col).readAsBytesSync(),
                  ).rgba,
                );
                expect(
                  _restore(a.bin, cell, mask: true).rgba,
                  decodePng(
                    sourceCell(
                      '${id}_rigged',
                      row,
                      col,
                      mask: true,
                    ).readAsBytesSync(),
                  ).rgba,
                );
              }
            }
          }
        }
        Map? blankTail;
        var independentHairCrops = false;
        for (final id in ['hair_bob', 'hair_ponytail']) {
          final dirs = data['hairs'][id]['directions'] as Map;
          for (final (row, dir) in BakeDirection.eightYaws.indexed) {
            final back = dirs[dir.id]['back'] as Map;
            final front = dirs[dir.id]['front'] as Map;
            independentHairCrops |= [
              'cropX',
              'cropY',
              'cropWidth',
              'cropHeight',
            ].any((key) => back[key] != front[key]);
            for (final layer in ['back', 'front']) {
              final cell = dirs[dir.id][layer] as Map;
              cells.add(cell);
              final color = _restore(a.bin, cell);
              final mask = _restore(a.bin, cell, mask: true);
              if (id == 'hair_ponytail' && layer == 'back' && row == 0) {
                blankTail = cell;
                expect(color.rgba, everyElement(0));
                expect(_channel(mask, 0).toSet(), {0});
                expect(_channel(mask, 1).toSet(), {0});
                expect(_channel(mask, 2).toSet(), {0});
                expect(_channel(mask, 3).toSet(), {255});
              } else {
                expect(
                  color.rgba,
                  decodePng(
                    sourceCell(id, row, 0, layer: layer).readAsBytesSync(),
                  ).rgba,
                );
                expect(
                  mask.rgba,
                  decodePng(
                    sourceCell(
                      id,
                      row,
                      0,
                      layer: layer,
                      mask: true,
                    ).readAsBytesSync(),
                  ).rgba,
                );
              }
            }
          }
          if (id == 'hair_ponytail') {
            final bakedRadius =
                asset(
                      id,
                    )['poses']['default']['anchors']['right'][0]['headRadiusPx']
                    as num;
            expect(
              dirs['right']['headRadiusPx'],
              closeTo(bakedRadius / 0.85, 0.01),
            );
          }
        }
        expect(independentHairCrops, isTrue);
        final gears = data['gears'] as Map;
        expect(gears['acc_glasses_round']['mount'], 'head');
        expect(gears['acc_mustache']['mount'], 'face');
        expect(gears['acc_sunhat']['mount'], 'hat');
        expect(gears['acc_tote_bag']['mount'], 'hand');
        for (final id in gears.keys.cast<String>()) {
          final dirs = gears[id]['directions'] as Map;
          for (final (row, dir) in BakeDirection.eightYaws.indexed) {
            final cell = dirs[dir.id] as Map;
            cells.add(cell);
            final color = _restore(a.bin, cell);
            final mask = _restore(a.bin, cell, mask: true);
            if (id == 'acc_mustache' && dir == BakeDirection.back) {
              expect(color.rgba, everyElement(0));
              expect(cell['offset'], blankTail!['offset']);
              expect(cell['maskOffset'], blankTail['maskOffset']);
              continue;
            }
            expect(
              color.rgba,
              decodePng(sourceCell(id, row, 0).readAsBytesSync()).rgba,
            );
            final originalMask = decodePng(
              sourceCell(id, row, 0, mask: true).readAsBytesSync(),
            ).rgba;
            if (id == 'acc_mustache') {
              for (var i = 0; i < originalMask.length; i += 4) {
                if (originalMask[i] == smoothAccentBand) {
                  originalMask[i] = smoothHairBand;
                }
              }
              expect(_channel(mask, 0).toSet(), {0, smoothHairBand});
              if (dir == BakeDirection.front) {
                expect(
                  cell['headRadiusPx'],
                  closeTo((cell['cropWidth'] as int) / 1.5, 0.01),
                );
              }
            }
            expect(mask.rgba, originalMask);
          }
        }
        _checkSliceOffsets(cells, a.bin.length, mask: true);
      },
    );

    test(
      'rejects version mixing, bad pitch/rows, wrong dimensions and masks',
      () {
        final world = Directory('${temp.path}/invalid');
        final legacy = Directory('${temp.path}/legacy')..createSync();
        File('${legacy.path}/manifest.json')
            .writeAsStringSync('{"version":1,"assets":{}}');
        expect(
          () => packTownWorldSprites(
            WorldSpritePackConfig(inputDir: baked, outputDir: world),
          ),
          throwsFormatException,
        );
        expect(
          () => packCreatorSprites(
            [baked, legacy],
            exclude: exclude,
            angled: true,
            smooth: true,
          ),
          throwsA(isA<CreatorPackError>()),
        );
        final manifestFile = File('${baked.path}/manifest.json');
        final original = manifestFile.readAsStringSync();
        WorldSpritePackResult pack() => packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: baked,
            outputDir: world,
            angled: true,
            smooth: true,
          ),
        );
        try {
          for (final (key, invalid) in [
            ('cameraPitchDegrees', 0),
            (
              'directions',
              ['front_right', 'back_right', 'back_left', 'back_left'],
            ),
            ('cellWidth', 40),
          ]) {
            final changed = jsonDecode(original);
            changed['assets']['prop_mug'][key] = invalid;
            manifestFile.writeAsStringSync(jsonEncode(changed));
            expect(pack, throwsFormatException, reason: key);
          }
        } finally {
          manifestFile.writeAsStringSync(original);
        }
        final mask = sourceCell('acc_glasses_round', 0, 0, mask: true);
        final saved = mask.readAsBytesSync();
        try {
          final png = decodePng(saved);
          png.rgba[2] = 1;
          mask.writeAsBytesSync(encodeRgbaPng(png.width, png.height, png.rgba));
          expect(
            () => packCreatorSprites(
              [baked],
              exclude: exclude,
              angled: true,
              smooth: true,
            ),
            throwsA(
              isA<CreatorPackError>().having(
                (e) => e.message,
                'message',
                contains('band/light'),
              ),
            ),
          );
          mask.deleteSync();
          expect(
            () => packCreatorSprites(
              [baked],
              exclude: exclude,
              angled: true,
              smooth: true,
            ),
            throwsA(
              isA<CreatorPackError>().having(
                (e) => e.message,
                'message',
                contains('Missing smooth cell'),
              ),
            ),
          );
        } finally {
          mask.writeAsBytesSync(saved);
        }
      },
    );

    test('rejects meaningful color or mask data outside the crop', () {
      CreatorPack pack() => packCreatorSprites(
        [baked],
        exclude: exclude,
        angled: true,
        smooth: true,
        poses: {'idle'},
      );
      final colorFile = sourceCell('body_child_rigged', 0, 0);
      final maskFile = sourceCell('body_child_rigged', 0, 0, mask: true);
      final color = decodePng(colorFile.readAsBytesSync());
      final bbox = rgbaBounds(color.rgba, color.width).rect;
      expect(bbox.y, greaterThan(0));
      for (final (file, channel) in [(colorFile, 0), (maskFile, 1)]) {
        final saved = file.readAsBytesSync();
        final png = decodePng(saved);
        png.rgba[channel] = 1;
        try {
          file.writeAsBytesSync(encodeRgbaPng(png.width, png.height, png.rgba));
          expect(
            pack,
            throwsA(
              isA<CreatorPackError>().having(
                (error) => error.message,
                'message',
                contains('noncanonical crop padding'),
              ),
            ),
          );
        } finally {
          file.writeAsBytesSync(saved);
        }
      }
    });

    test('creator API selects body poses in canonical order and validates the selection', () {
      CreatorPack pack(Set<String> poses, {bool smooth = true}) =>
          packCreatorSprites(
            [baked],
            exclude: exclude,
            angled: true,
            smooth: smooth,
            poses: poses,
          );
      final selected = pack({'run', 'idle'});
      final repeat = pack({'idle', 'run'});
      expect(selected.manifestJson, repeat.manifestJson);
      expect(selected.bin, repeat.bin);
      final data = jsonDecode(selected.manifestJson);
      for (final body in (data['bodies'] as Map).values) {
        expect((body['poses'] as Map).keys, ['idle', 'run']);
      }
      expect((data['hairs'] as Map).length, 2);
      expect((data['gears'] as Map).length, 4);
      expect(() => pack({}), throwsA(isA<CreatorPackError>()));
      expect(() => pack({'idle', 'seated'}), throwsA(isA<CreatorPackError>()));
      expect(
        () => pack({'idle'}, smooth: false),
        throwsA(
          isA<CreatorPackError>().having(
            (error) => error.message,
            'message',
            contains('--poses requires --smooth'),
          ),
        ),
      );
    });

    test('pack CLIs write separate smooth outputs and creator selects idle and walk', () {
      final out = Directory('${temp.path}/cli');
      final world = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/pack_town_world_sprites.dart',
        '--input',
        baked.path,
        '--output',
        out.path,
        '--smooth',
        '--angled',
      ]);
      expect(world.exitCode, 0, reason: '${world.stderr}');
      final err = StringBuffer();
      expect(
        runPackTownCreatorSprites(
          [
            '--input',
            baked.path,
            '--output',
            out.path,
            '--exclude',
            exclude.join(','),
            '--smooth',
            '--angled',
            '--poses',
            ' walk, idle ',
          ],
          out: StringBuffer(),
          err: err,
        ),
        0,
        reason: '$err',
      );
      expect(
        out.listSync().map((f) => f.uri.pathSegments.last),
        unorderedEquals([
          'town_world_smooth_angled_manifest.json',
          'town_world_smooth_angled_sprites.bin',
          'creator_smooth_angled_manifest.json',
          'creator_smooth_angled_sprites.bin',
        ]),
      );
      final data = _json(
        File('${out.path}/creator_smooth_angled_manifest.json'),
      );
      for (final body in (data['bodies'] as Map).values) {
        expect((body['poses'] as Map).keys, ['idle', 'walk']);
      }
      for (final (options, code, message) in [
        (['--smooth', '--poses'], 2, '--poses needs a value'),
        (['--smooth', '--poses', '--help'], 2, '--poses needs a value'),
        (['--smooth', '--poses', ''], 1, '--poses must select'),
        (['--smooth', '--poses', 'idle,'], 1, '--poses must select'),
        (['--smooth', '--poses', 'swim'], 1, '--poses must select'),
        (['--poses', 'idle'], 1, '--poses requires --smooth'),
      ]) {
        final err = StringBuffer();
        final codeActual = runPackTownCreatorSprites(
          ['--input', baked.path, '--output', out.path, '--angled', ...options],
          out: StringBuffer(),
          err: err,
        );
        expect(codeActual, code, reason: '$err');
        expect('$err', contains(message));
      }
    });
  });

  test(
    'smooth options are opt-in, validate counts and reject contact sheets',
    () {
      final temp = Directory.systemTemp.createTempSync('town-smooth-options-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final input = Directory('${temp.path}/models')..createSync();
      final output = Directory('${temp.path}/bake');
      for (final config in [
        BakeConfig(inputDir: input, outputDir: output, ssaa: 3),
        BakeConfig(
          inputDir: input,
          outputDir: output,
          smooth: true,
          walkFrames: 13,
        ),
        BakeConfig(
          inputDir: input,
          outputDir: output,
          smooth: true,
          idleFrames: 3,
        ),
        BakeConfig(inputDir: input, outputDir: output, walkFrames: 9),
        BakeConfig(
          inputDir: input,
          outputDir: output,
          smooth: true,
          contactSheets: true,
        ),
      ]) {
        expect(() => bakeTownCatalog(config), throwsArgumentError);
        expect(output.existsSync(), isFalse);
      }
      File('$_fixtureDir/prop_mug.glb').copySync('${input.path}/prop_mug.glb');
      File('$_fixtureDir/hair_bob.glb').copySync('${input.path}/hair_bob.glb');
      final cli = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/bake_town_sprites.dart',
        '--input',
        input.path,
        '--output',
        output.path,
        '--ssaa',
        '4',
        '--directions',
        'front',
      ]);
      expect(cli.exitCode, 0, reason: '${cli.stderr}');
      final result = _json(File('${output.path}/manifest.json'));
      expect(result['ssaa'], 4);
      expect(result['assets']['prop_mug']['cellWidth'], 256);
      expect(result['assets']['prop_mug']['cellHeight'], 256);
      expect(result['assets']['hair_bob']['cellWidth'], 144);
      expect(result['assets']['hair_bob']['cellHeight'], 192);
      expect(result['assets']['prop_mug']['cameraPitchDegrees'], isNull);
    },
  );

  test('the default smooth bake takes 12 walk/run and six idle samples', () {
    final temp = Directory.systemTemp.createTempSync('town-smooth-defaults-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final input = Directory('${temp.path}/models')..createSync();
    File('$_fixtureDir/body_child_rigged.glb')
        .copySync('${input.path}/body_child_rigged.glb');
    final baked = bakeTownCatalog(
      BakeConfig(
        inputDir: input,
        outputDir: Directory('${temp.path}/baked'),
        smooth: true,
        cellSizeOverride: (width: 24, height: 32),
        directions: const [BakeDirection.front],
      ),
    );
    final poses = _json(
      File(baked.manifestPath),
    )['assets']['body_child_rigged']['poses'];
    expect(poses['idle']['frameCount'], 6);
    expect(poses['idle']['frameDurationMs'] * 6, closeTo(2000, 1e-8));
    expect(poses['walk']['frameCount'], 12);
    expect(poses['run']['frameCount'], 12);
  });
}
