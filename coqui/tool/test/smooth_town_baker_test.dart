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
import '../town_baker/skeleton.dart';
import '../town_baker/smooth_pack.dart';
import '../town_baker/smooth_sampling.dart';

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

DecodedPng _slice(Uint8List bin, Map cell, {bool mask = false}) {
  final offset = cell[mask ? 'maskOffset' : 'offset'] as int;
  final length = cell[mask ? 'maskLength' : 'length'] as int;
  final image = decodePng(
    Uint8List.sublistView(bin, offset, offset + length),
    strictRgba: true,
  );
  expect(image.width, cell['width']);
  expect(image.height, cell['height']);
  return image;
}

Iterable<int> _channel(DecodedPng image, int channel) sync* {
  for (var i = channel; i < image.rgba.length; i += 4) {
    yield image.rgba[i];
  }
}

void _checkSliceOffsets(List<Map> cells, int total, {bool mask = false}) {
  var offset = 0;
  for (final cell in cells) {
    expect(cell['offset'], offset);
    offset += cell['length'] as int;
    if (mask) {
      expect(cell['maskOffset'], offset);
      offset += cell['maskLength'] as int;
    }
  }
  expect(offset, total);
}

void main() {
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
          expect(
            _slice(bytes, cell).rgba,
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
                expect(cell['handX'], cell['anchors']['handRight']['x']);
                final col = (source['startColumn'] as int) + frame;
                expect(
                  _slice(a.bin, cell).rgba,
                  decodePng(
                    sourceCell('${id}_rigged', row, col).readAsBytesSync(),
                  ).rgba,
                );
                expect(
                  _slice(a.bin, cell, mask: true).rgba,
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
        for (final id in ['hair_bob', 'hair_ponytail']) {
          final dirs = data['hairs'][id]['directions'] as Map;
          for (final (row, dir) in BakeDirection.eightYaws.indexed) {
            for (final layer in ['back', 'front']) {
              final cell = dirs[dir.id][layer] as Map;
              cells.add(cell);
              final color = _slice(a.bin, cell);
              final mask = _slice(a.bin, cell, mask: true);
              if (id == 'hair_ponytail' && layer == 'back' && row == 0) {
                expect(_channel(color, 3).toSet(), {0});
                expect(_channel(mask, 0).toSet(), {0});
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
        final gears = data['gears'] as Map;
        expect(gears['acc_glasses_round']['mount'], 'head');
        expect(gears['acc_mustache']['mount'], 'face');
        expect(gears['acc_sunhat']['mount'], 'hat');
        expect(gears['acc_tote_bag']['mount'], 'hand');
        for (final id in gears.keys) {
          final dirs = gears[id]['directions'] as Map;
          for (final dir in BakeDirection.eightYaws) {
            final cell = dirs[dir.id] as Map;
            cells.add(cell);
            if (id == 'acc_mustache') {
              final mask = _slice(a.bin, cell, mask: true);
              final visible = _channel(mask, 0).toSet();
              expect(
                visible,
                dir == BakeDirection.back ? {0} : {0, smoothHairBand},
              );
              final box = rgbaBounds(
                _slice(a.bin, cell).rgba,
                a.cellSize.width,
              );
              if (dir == BakeDirection.front) {
                expect(
                  cell['headRadiusPx'],
                  closeTo(box.rect.width / 1.5, 0.01),
                );
              } else if (dir == BakeDirection.back) {
                expect(box.count, 0);
              }
            }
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

    test('both pack CLIs write separate smooth output filenames', () {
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
