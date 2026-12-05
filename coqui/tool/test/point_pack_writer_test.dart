import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:test/test.dart';

import '../bake_town_sprites.dart';
import '../town_baker/glb_loader.dart';
import '../town_baker/math3d.dart';
import '../town_baker/palette.dart';
import '../town_baker/png_codec.dart';
import '../town_baker/point_pack_writer.dart';
import '../town_baker/rasterizer.dart';
import '../town_baker/sample_fixtures.dart';
import '../town_baker/skeleton.dart';

typedef _Record = ({String id, List<double> bounds, int offset, int count});

/// Decode directly from the format, independently of the writer's constants.
List<_Record> _readRecords(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  expect(ascii.decode(bytes.take(4).toList()), 'TPP1');
  expect(data.getUint16(4, Endian.little), 1);
  final n = data.getUint16(6, Endian.little);
  expect(n, greaterThan(0));
  final entries = <_Record>[];
  var position = 1032;
  for (var i = 0; i < n; i++) {
    final idLength = data.getUint16(position, Endian.little);
    position += 2;
    final id = ascii.decode(bytes.sublist(position, position + idLength));
    position += idLength;
    final bounds = List.generate(
      6,
      (j) => data.getFloat32(position + j * 4, Endian.little),
    );
    entries.add((
      id: id,
      bounds: bounds,
      offset: data.getUint32(position + 24, Endian.little),
      count: data.getUint32(position + 28, Endian.little),
    ));
    position += 32;
  }
  for (final entry in entries) {
    expect(entry.offset, position);
    expect(entry.count, greaterThan(0));
    position += entry.count * 5;
  }
  expect(bytes.length, position);
  return entries;
}

Iterable<Uint8List> _points(Uint8List bytes, _Record entry) sync* {
  for (var i = 0; i < entry.count; i++) {
    final offset = entry.offset + 5 * i;
    yield Uint8List.sublistView(bytes, offset, offset + 5);
  }
}

List<int> _rgba(Uint8List bytes, int index) =>
    bytes.sublist(8 + 4 * index, 8 + 4 * index + 4);

ProcessResult _baker(List<String> args) => Process.runSync(
  Platform.resolvedExecutable,
  ['run', 'tool/bake_town_sprites.dart', ...args],
);

void main() {
  final fixtures = Directory('tool/test/fixtures/town_baker');

  test(
    'TPP1 uses transformed bounds, sorted IDs, RGBA and surface interiors',
    () {
      final model = buildTestPointPropGlb();
      final mug = File('${fixtures.path}/prop_mug.glb');
      final first = encodePointPack({
        'z_mug': mug.readAsBytesSync,
        'a_table': () => model,
      });
      final second = encodePointPack({
        'a_table': () => model,
        'z_mug': mug.readAsBytesSync,
      });
      expect(second, first);

      final entries = _readRecords(first);
      expect(entries.map((e) => e.id), ['a_table', 'z_mug']);
      expect(entries.first.bounds, [3, 2, -4, 5, 3, -2]);
      expect(_rgba(first, 0), [0, 0, 0, 0]);
      expect(_rgba(first, 1), [28, 24, 38, 255]);
      final normals = <int>{};
      for (final entry in entries) {
        for (final point in _points(first, entry)) {
          expect(point[3], inInclusiveRange(22, 255));
          expect(_rgba(first, point[3])[3], 255);
          expect(point[4], inInclusiveRange(0, 5));
          if (entry == entries.first) {
            switch (point[4]) {
              case 2:
                expect(point[1], 255);
                expect(_rgba(first, point[3]), [255, 0, 0, 255]);
              case 4:
                expect(point[2], 255);
                expect(_rgba(first, point[3]), [0, 0, 255, 255]);
              default:
                fail('Unexpected normal code ${point[4]}');
            }
          } else {
            normals.add(point[4]);
          }
        }
      }
      expect(normals, {0, 1, 2, 3, 4, 5});
      expect(
        _points(first, entries.first).any(
          (p) => p[4] == 2 && p[0] > 0 && p[0] < 255 && p[2] > 0 && p[2] < 255,
        ),
        isTrue,
      );
    },
  );

  test(
    'area weighting survives uneven tessellation and respects texture masks',
    () {
      for (final strips in [1, 60]) {
        final glb = buildTestPointPropGlb(topStrips: strips);
        final bytes = encodePointPack({'prop': () => glb}, density: 100);
        final entry = _readRecords(bytes).single;
        final points = _points(bytes, entry);
        expect(
          points.where((p) => p[4] == 2).length / entry.count,
          closeTo(2 / 3, 0.003),
        );
      }
      final masked = buildTestPointPropGlb(
        textured: true,
        topOnly: true,
        topStrips: 24,
      );
      final bytes = encodePointPack({'flat': () => masked}, density: 100);
      final entry = _readRecords(bytes).single;
      expect(entry.bounds, [3, 3, -4, 5, 3, -2]);
      expect(entry.count, inInclusiveRange(175, 225));
      for (final point in _points(bytes, entry)) {
        expect(_rgba(bytes, point[3]), [110, 100, 40, 255]);
        expect(point[0], lessThanOrEqualTo(128));
        expect(point[1], 0);
        expect(point[4], 2);
      }
    },
  );

  test(
    'caps extreme density at both complete file limits and keeps small props',
    () {
      final glb = buildTestPointPropGlb();
      final one = encodePointPack({'a': () => glb}, density: 1e300);
      expect(one.length, inInclusiveRange(24996, 25000));
      _readRecords(one);
      final mug = File('${fixtures.path}/prop_mug.glb').readAsBytesSync();
      final catalog = encodePointPack({
        for (var i = 0; i < 60; i++) 'large_$i': () => glb,
        'tiny': () => mug,
      }, density: 1e300);
      expect(catalog.length, inInclusiveRange(1500000 - 61 * 5, 1500000));
      final records = _readRecords(catalog);
      expect(records.length, 61);
      expect(records.last.id, 'tiny');
      expect(records.last.count, lessThan(records.first.count ~/ 10));

      final sparse = encodePointPack({'tiny': () => mug}, density: 0.000001);
      expect(_readRecords(sparse).single.count, 1);
      expect(sparse.length, 1032 + 34 + 'tiny'.length + 5);
    },
  );

  test(
    'rejects empty, malformed, fully masked and oversize mandatory data',
    () {
      final glb = buildTestPointPropGlb();
      final opaqueMiss = buildTestPointPropGlb(
        textured: true,
        topOnly: true,
        allMasked: true,
      );
      expect(() => encodePointPack({}), throwsFormatException);
      expect(
        () => encodePointPack({'bad': () => Uint8List(12)}),
        throwsFormatException,
      );
      expect(() => encodePointPack({'é': () => glb}), throwsFormatException);
      expect(
        () => encodePointPack({'mask': () => opaqueMiss}),
        throwsFormatException,
      );
      expect(
        () => encodePointPack({'a': () => glb}, density: double.infinity),
        throwsArgumentError,
      );
      expect(
        () => encodePointPack({
          'a' * 24900: () => throw StateError('must validate before loading'),
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('budget'),
          ),
        ),
      );
    },
  );

  test(
    'offline point-pack command discovers GLBs and writes only a valid pack',
    () {
      final output = Directory.systemTemp.createTempSync('town_point_pack_');
      addTearDown(() => output.deleteSync(recursive: true));
      final pack = File('${output.path}/props.tpp');
      final args = [
        'point-pack',
        '--input',
        fixtures.path,
        '--output',
        pack.path,
      ];
      final good = _baker([...args, '--density', '1000']);
      expect(good.exitCode, 0, reason: '${good.stderr}');
      final bytes = pack.readAsBytesSync();
      expect(_readRecords(bytes).single.id, 'prop_mug');
      expect(output.listSync(), hasLength(1));

      final bad = _baker([...args, '--density', 'NaN']);
      expect(bad.exitCode, 2);
      expect(pack.readAsBytesSync(), bytes);

      final mixed = Directory('${output.path}/mixed')..createSync();
      File('${fixtures.path}/prop_mug.glb')
          .copySync('${mixed.path}/prop_mug.glb');
      final body = File('${fixtures.path}/body_child_rigged.glb')
          .copySync('${mixed.path}/body_child_rigged.glb');
      final original = body.readAsBytesSync();
      final overwrite = _baker([
        'point-pack',
        '--input',
        mixed.path,
        '--output',
        body.path,
      ]);
      expect(overwrite.exitCode, 2);
      expect(body.readAsBytesSync(), original);
    },
  );

  test(
    '30 degree projection shows a horizontal surface and transforms depth',
    () {
      final model = loadGlb(buildTestPointPropGlb(topOnly: true));
      final pose = SkeletonEvaluator(model).evaluateRest(sceneOnly: true);
      final bbox = pose.metrics.bbox3d;
      final pitched = OrthoCamera.forTiltedBounds(
        bbox: bbox,
        origin: bbox.center,
        cellWidth: 48,
        cellHeight: 64,
      );
      final level = OrthoCamera.forStaticBounds(
        bbox: bbox,
        cellWidth: 48,
        cellHeight: 64,
      );
      final v = pitched.dirToView(const Vec3(0, 1, 1), BakeDirection.front);
      expect(v.y, closeTo(math.sqrt(3) / 2 - 0.5, 1e-12));
      expect(v.z, closeTo(math.sqrt(3) / 2 + 0.5, 1e-12));
      final diagonal = pitched.dirToView(Vec3.unitZ, BakeDirection.frontRight);
      expect(diagonal.x, closeTo(math.sqrt(0.5), 1e-12));
      expect(diagonal.y, closeTo(-0.5 * math.sqrt(0.5), 1e-12));

      int covered(OrthoCamera camera, BakeDirection direction) {
        final raw = RawCellBuffer(48, 64);
        OrthoPixelRasterizer.rasterizePose(
          model: model,
          pose: pose,
          camera: camera,
          direction: direction,
          classifier: PixelClassifier(
            category: AssetCategory.prop,
            assetId: 'top',
          ),
          outBuffer: raw,
          quantizer: FixedPaletteQuantizer(),
        );
        return raw.a.where((alpha) => alpha != 0).length;
      }

      expect(covered(level, BakeDirection.front), 0);
      for (final dir in BakeDirection.eightYaws) {
        expect(covered(pitched, dir), greaterThan(100), reason: dir.id);
      }
    },
  );

  test('normal CLI bakes eight grounded character views and keeps static assets identical', () {
    final dir = Directory.systemTemp.createTempSync('town_angled_sprites_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final angled = Directory('${dir.path}/angled');
    final legacy = Directory('${dir.path}/legacy');
    final result = _baker([
      '--input',
      fixtures.path,
      '--output',
      angled.path,
      '--angled-characters',
      '--jobs',
      '2',
      '--contact-sheets',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    bakeTownCatalog(BakeConfig(inputDir: fixtures, outputDir: legacy));
    Map<String, dynamic> manifest(Directory parent) =>
        jsonDecode(File('${parent.path}/manifest.json').readAsStringSync())
            as Map<String, dynamic>;
    final old = manifest(legacy);
    final updated = manifest(angled);
    final oldAssets = old['assets'] as Map<String, dynamic>;
    final newAssets = updated['assets'] as Map<String, dynamic>;
    final dirs = [
      'front',
      'front_right',
      'right',
      'back_right',
      'back',
      'back_left',
      'left',
      'front_left',
    ];
    expect(updated['directions'], ['front', 'right', 'back', 'left']);
    expect(old['directions'], updated['directions']);
    for (final id in ['prop_mug', 'veh_car_sedan', 'ani_coqui']) {
      expect(newAssets[id], oldAssets[id]);
      expect(
        File('${angled.path}/sprites/$id.png').readAsBytesSync(),
        File('${legacy.path}/sprites/$id.png').readAsBytesSync(),
      );
    }

    for (final id in [
      'body_casual_tee_rigged',
      'hair_bob',
      'acc_glasses_round',
    ]) {
      final asset = newAssets[id];
      expect(asset['directions'], dirs);
      expect(asset['cameraPitchDegrees'], 30);
      expect(asset['directionYawDegrees'], {
        for (var i = 0; i < dirs.length; i++) dirs[i]: 45 * i,
      });
      final sheet = decodePng(
        File('${angled.path}/${asset['sheet']}').readAsBytesSync(),
      );
      expect(sheet.height, (asset['cellHeight'] as int) * 8);
    }
    final hair = newAssets['hair_bob'];
    for (final layer in ['hairFrontSheet', 'hairBackSheet']) {
      final image = decodePng(
        File('${angled.path}/${hair[layer]}').readAsBytesSync(),
      );
      expect(image.height, 8 * (hair['cellHeight'] as int));
      expect(image.indices!.any((p) => p > 1), isTrue);
    }

    final body = newAssets['body_casual_tee_rigged'];
    final oldBody = oldAssets['body_casual_tee_rigged'];
    expect(oldBody['directions'], updated['directions']);
    expect(oldBody.containsKey('cameraPitchDegrees'), isFalse);
    final w = body['cellWidth'] as int;
    final h = body['cellHeight'] as int;
    final poses = body['poses'] as Map<String, dynamic>;
    for (final pose in poses.values) {
      final anchors = pose['anchors'] as Map<String, dynamic>;
      expect(anchors.keys, unorderedEquals(dirs));
      for (final frames in anchors.values) {
        for (final frame in frames as List<dynamic>) {
          final bbox = frame['bbox2d'];
          expect(bbox['x'], greaterThan(0));
          expect(bbox['y'], greaterThan(0));
          expect(bbox['width'], greaterThan(0));
          expect(bbox['height'], greaterThan(0));
          expect(bbox['x'] + bbox['width'], lessThan(w));
          expect(bbox['y'] + bbox['height'], lessThan(h));
        }
      }
    }
    final idle = poses['idle']['anchors'];
    expect(
      idle['front_right'][0]['handLeft'],
      isNot(idle['front'][0]['handLeft']),
    );
    expect(
      idle['front_right'][0]['headRadiusPx'],
      idle['front'][0]['headRadiusPx'],
    );
    expect(
      poses['idle']['anchors']['front'][0]['feet']['y'],
      isNot(oldBody['poses']['idle']['anchors']['front'][0]['feet']['y']),
    );
  });
}
