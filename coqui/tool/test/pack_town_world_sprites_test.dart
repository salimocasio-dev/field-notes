// Tests for tool/pack_town_world_sprites.dart and
// tool/town_baker/world_sprite_packer.dart.
//
// Run at coqui/: dart test tool/test

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../bake_town_sprites.dart';
import '../town_baker/png_codec.dart';
import '../town_baker/world_sprite_packer.dart';

const _diagonalDirs = ['front_right', 'back_right', 'back_left', 'front_left'];

Directory _makeTempDir(String prefix) =>
    Directory.systemTemp.createTempSync(prefix);

List<int> _makePalette256(Map<int, int> entries) {
  final pal = List<int>.filled(256, rgba(0, 0, 0, 0));
  for (final e in entries.entries) {
    pal[e.key] = e.value;
  }
  return pal;
}

void _writeIndexedSheet(
  File target, {
  required int width,
  required int height,
  required Uint8List indices,
  required List<int> paletteRgba,
}) {
  target.parent.createSync(recursive: true);
  target.writeAsBytesSync(
    encodeIndexedPng(width, height, indices, paletteRgba),
  );
}

void _writeRgbaSheet(
  File target, {
  required int width,
  required int height,
  required Uint8List rgbaBytes,
}) {
  target.parent.createSync(recursive: true);
  target.writeAsBytesSync(encodeRgbaPng(width, height, rgbaBytes));
}

Map<String, dynamic> _makeDefaultPoseJson({
  int fps = 1,
  int frameCount = 1,
  int frameDurationMs = 1000,
  bool loop = false,
  int startColumn = 0,
  required Map<String, List<Map<String, dynamic>>> anchors,
}) => {
  'fps': fps,
  'frameCount': frameCount,
  'frameDurationMs': frameDurationMs,
  'loop': loop,
  'startColumn': startColumn,
  'anchors': anchors,
};

Map<String, dynamic> _anchor({
  required double feetX,
  required double feetY,
  required int x,
  required int y,
  required int w,
  required int h,
}) => {
  'feet': {'x': feetX, 'y': feetY},
  'bbox2d': {'x': x, 'y': y, 'width': w, 'height': h},
};

void main() {
  group('world_sprite_packer', () {
    test('packs all 4 categories indexed_rle with exact ABGR and excludes char', () {
      final tmp = _makeTempDir('world_pack_cat_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final bakedDir = Directory('${tmp.path}/baked')..createSync();
      final outDir = Directory('${tmp.path}/out');

      // Distinct R != G != B channels so channel swaps would fail immediately.
      final pal = _makePalette256({
        0: rgba(0, 0, 0, 0),
        1: rgba(0x11, 0x22, 0x33, 0xFF),
        2: rgba(0xAA, 0x55, 0x10, 0xFF),
        3: rgba(0x20, 0xB0, 0xF0, 0x80),
        // Unused high palette entries to verify trimming.
        200: rgba(0xFE, 0xED, 0xFA, 0xFF),
      });

      final ids = [
        'ext_bakery',
        'prop_mug',
        'veh_car',
        'ani_coqui',
        'body_casual_tee',
        'hair_bob',
        'acc_glasses',
      ];
      final assets = <String, dynamic>{};

      for (final id in ids) {
        // 4x4 cell, 2 directions stacked vertically => 4x8 sheet.
        final indices = Uint8List(4 * 8);
        // Front row (y=0..3): put distinct pixel pattern.
        indices[0 * 4 + 1] = 1;
        indices[1 * 4 + 2] = 2;
        indices[2 * 4 + 1] = id == 'ani_coqui' ? 3 : 2;
        // Back row (y=4..7): put index 1 at (3, 3) => row 7 col 3.
        indices[7 * 4 + 3] = 1;

        _writeIndexedSheet(
          File('${bakedDir.path}/sprites/$id.png'),
          width: 4,
          height: 8,
          indices: indices,
          paletteRgba: pal,
        );

        assets[id] = {
          'category': id.split('_').first,
          'cellWidth': 4,
          'cellHeight': 4,
          'directions': ['front', 'back'],
          'sheet': 'sprites/$id.png',
          'poses': {
            'default': _makeDefaultPoseJson(
              anchors: {
                'front': [
                  _anchor(feetX: 2.0, feetY: 3.0, x: 1, y: 0, w: 2, h: 3),
                ],
                'back': [
                  _anchor(feetX: 3.0, feetY: 3.0, x: 3, y: 3, w: 1, h: 1),
                ],
              },
            ),
          },
        };
      }

      File('${bakedDir.path}/manifest.json').writeAsStringSync(
        jsonEncode({
          'version': 1,
          'directions': ['front', 'back'],
          'assets': assets,
        }),
      );

      final result = packTownWorldSprites(
        WorldSpritePackConfig(inputDir: bakedDir, outputDir: outDir),
      );

      expect(result.spriteCount, 4);
      expect(result.categoryCounts, {
        WorldSpriteCategory.ext: 1,
        WorldSpriteCategory.prop: 1,
        WorldSpriteCategory.veh: 1,
        WorldSpriteCategory.ani: 1,
      });
      expect(result.totalCells, 8);

      final manifestStr = File(result.manifestPath).readAsStringSync();
      final binBytes = File(result.binaryPath).readAsBytesSync();
      final decoded = PackedTownWorldSprites.decode(manifestStr, binBytes);

      expect(decoded.version, 1);
      expect(decoded.colorFormat, 'aabbggrr');
      expect(decoded.spriteCount, 4);
      expect(decoded.sprites.keys.toSet(), {
        'ani_coqui',
        'ext_bakery',
        'prop_mug',
        'veh_car',
      });
      expect(decoded.sprites.containsKey('body_casual_tee'), isFalse);
      expect(decoded.sprites.containsKey('hair_bob'), isFalse);
      expect(decoded.sprites.containsKey('acc_glasses'), isFalse);

      // Verify palette trimming and exact 0xAABBGGRR pixels.
      final mug = decoded.sprites['prop_mug']!;
      expect(mug.encoding, WorldSpriteEncoding.indexedRle);
      expect(mug.palette!.length, 3); // Max used index was 2 -> length 3.
      final mugFront = mug.poses['default']!.directions['front']![0];
      expect(mugFront.opaquePixels, 3);
      expect(mugFront.pixelsAbgr[0 * 4 + 0], 0x00000000);
      expect(mugFront.pixelsAbgr[0 * 4 + 1], packAbgr(0x11, 0x22, 0x33, 0xFF));
      expect(mugFront.pixelsAbgr[1 * 4 + 2], packAbgr(0xAA, 0x55, 0x10, 0xFF));
      expect(mugFront.pixelsAbgr[2 * 4 + 1], packAbgr(0xAA, 0x55, 0x10, 0xFF));

      final ani = decoded.sprites['ani_coqui']!;
      expect(ani.palette!.length, 4); // Used index 3 -> length 4.
      final aniFront = ani.poses['default']!.directions['front']![0];
      expect(aniFront.pixelsAbgr[2 * 4 + 1], packAbgr(0x20, 0xB0, 0xF0, 0x80));
    });

    test('packs non-indexed RGBA PNGs via rgba_rle in auto and explicit rgba', () {
      final tmp = _makeTempDir('world_pack_rgba_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final inDir = Directory('${tmp.path}/in')..createSync();
      // 3x2 RGBA image with semi-transparent pixel and distinct R != G != B.
      final rgbaBytes = Uint8List.fromList([
        0, 0, 0, 0, // (0,0) transparent
        0x12, 0x34, 0x56, 0xFF, // (1,0) opaque
        0x12, 0x34, 0x56, 0xFF, // (2,0) repeated run
        0xFE, 0xDC, 0xBA, 0x7F, // (0,1) semi-transparent
        0, 0, 0, 0, // (1,1)
        0x01, 0x80, 0xEF, 0xFF, // (2,1)
      ]);
      _writeRgbaSheet(
        File('${inDir.path}/prop_lantern.png'),
        width: 3,
        height: 2,
        rgbaBytes: rgbaBytes,
      );

      final outAuto = Directory('${tmp.path}/out_auto');
      final resAuto = packTownWorldSprites(
        WorldSpritePackConfig(inputDir: inDir, outputDir: outAuto),
      );
      final decodedAuto = PackedTownWorldSprites.decode(
        File(resAuto.manifestPath).readAsStringSync(),
        File(resAuto.binaryPath).readAsBytesSync(),
      );
      final sprite = decodedAuto.sprites['prop_lantern']!;
      expect(sprite.encoding, WorldSpriteEncoding.rgbaRle);
      expect(sprite.palette, isNull);
      final cell = sprite.poses['default']!.directions['front']![0];
      expect(cell.opaquePixels, 4);
      expect(cell.pixelsAbgr[0], 0);
      expect(cell.pixelsAbgr[1], packAbgr(0x12, 0x34, 0x56, 0xFF));
      expect(cell.pixelsAbgr[2], packAbgr(0x12, 0x34, 0x56, 0xFF));
      expect(cell.pixelsAbgr[3], packAbgr(0xFE, 0xDC, 0xBA, 0x7F));
      expect(cell.pixelsAbgr[5], packAbgr(0x01, 0x80, 0xEF, 0xFF));

      // Also verify forcing --format rgba on an indexed PNG works identically.
      final indexedDir = Directory('${tmp.path}/indexed')..createSync();
      final pal = _makePalette256({
        0: rgba(0, 0, 0, 0),
        1: rgba(0x33, 0x66, 0x99, 0xFF),
      });
      _writeIndexedSheet(
        File('${indexedDir.path}/ext_shed.png'),
        width: 2,
        height: 2,
        indices: Uint8List.fromList([0, 1, 1, 0]),
        paletteRgba: pal,
      );
      final outForcedRgba = Directory('${tmp.path}/out_forced_rgba');
      final resForced = packTownWorldSprites(
        WorldSpritePackConfig(
          inputDir: indexedDir,
          outputDir: outForcedRgba,
          formatMode: PackFormatMode.rgba,
        ),
      );
      final decodedForced = PackedTownWorldSprites.decode(
        File(resForced.manifestPath).readAsStringSync(),
        File(resForced.binaryPath).readAsBytesSync(),
      );
      final shed = decodedForced.sprites['ext_shed']!;
      expect(shed.encoding, WorldSpriteEncoding.rgbaRle);
      expect(shed.palette, isNull);
      expect(
        shed.poses['default']!.directions['front']![0].pixelsAbgr[1],
        packAbgr(0x33, 0x66, 0x99, 0xFF),
      );

      // And forcing --format indexed on a non-indexed RGBA PNG fails.
      expect(
        () => packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: inDir,
            outputDir: Directory('${tmp.path}/out_fail_idx'),
            formatMode: PackFormatMode.indexed,
          ),
        ),
        throwsFormatException,
      );
    });

    test('slices multi-pose, multi-frame, multi-direction sprite sheets', () {
      final tmp = _makeTempDir('world_pack_multipose_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final bakedDir = Directory('${tmp.path}/baked')..createSync();
      final outDir = Directory('${tmp.path}/out');

      // 2x2 cell; pose 'idle' at col 0 (2 frames), pose 'walk' at col 2 (3 frames).
      // Total columns = 5 => sheetWidth = 10; 4 directions => sheetHeight = 8.
      const cellW = 2;
      const cellH = 2;
      const sheetW = 10;
      const sheetH = 8;
      final pal = _makePalette256({
        0: rgba(0, 0, 0, 0),
        for (var i = 1; i <= 25; i++) i: rgba(i * 10, i * 5, 255 - i * 4, 255),
      });

      final sheet = Uint8List(sheetW * sheetH);
      // Encode unique palette index = 1 + dirIndex * 5 + colIndex at pixel (0,0) of each cell.
      for (var dirIdx = 0; dirIdx < 4; dirIdx++) {
        for (var col = 0; col < 5; col++) {
          final x0 = col * cellW;
          final y0 = dirIdx * cellH;
          sheet[y0 * sheetW + x0] = 1 + dirIdx * 5 + col;
        }
      }
      _writeIndexedSheet(
        File('${bakedDir.path}/sprites/veh_scooter.png'),
        width: sheetW,
        height: sheetH,
        indices: sheet,
        paletteRgba: pal,
      );

      final dirs = ['front', 'right', 'back', 'left'];
      File('${bakedDir.path}/manifest.json').writeAsStringSync(
        jsonEncode({
          'version': 1,
          'directions': dirs,
          'assets': {
            'veh_scooter': {
              'category': 'vehicle',
              'cellWidth': cellW,
              'cellHeight': cellH,
              'directions': dirs,
              'sheet': 'sprites/veh_scooter.png',
              'poses': {
                'idle': _makeDefaultPoseJson(
                  fps: 4,
                  frameCount: 2,
                  frameDurationMs: 250,
                  loop: true,
                  startColumn: 0,
                  anchors: const {},
                ),
                'walk': _makeDefaultPoseJson(
                  fps: 8,
                  frameCount: 3,
                  frameDurationMs: 125,
                  loop: true,
                  startColumn: 2,
                  anchors: const {},
                ),
              },
            },
          },
        }),
      );

      final result = packTownWorldSprites(
        WorldSpritePackConfig(inputDir: bakedDir, outputDir: outDir),
      );
      expect(result.totalCells, 4 * (2 + 3));

      final decoded = PackedTownWorldSprites.decode(
        File(result.manifestPath).readAsStringSync(),
        File(result.binaryPath).readAsBytesSync(),
      );
      final scooter = decoded.sprites['veh_scooter']!;
      expect(scooter.poses.keys.toList(), ['idle', 'walk']);
      final idle = scooter.poses['idle']!;
      expect(idle.fps, 4);
      expect(idle.frameCount, 2);
      expect(idle.frameDurationMs, 250);
      expect(idle.loop, isTrue);

      final walk = scooter.poses['walk']!;
      expect(walk.fps, 8);
      expect(walk.frameCount, 3);
      expect(walk.frameDurationMs, 125);
      expect(walk.loop, isTrue);

      for (var dirIdx = 0; dirIdx < dirs.length; dirIdx++) {
        final dir = dirs[dirIdx];
        for (var f = 0; f < 2; f++) {
          final cell = idle.directions[dir]![f];
          final expectedIdx = 1 + dirIdx * 5 + f;
          expect(cell.indices![0], expectedIdx);
          expect(cell.pixelsAbgr[0], argbToAbgr(pal[expectedIdx]));
        }
        for (var f = 0; f < 3; f++) {
          final cell = walk.directions[dir]![f];
          final expectedIdx = 1 + dirIdx * 5 + (2 + f);
          expect(cell.indices![0], expectedIdx);
          expect(cell.pixelsAbgr[0], argbToAbgr(pal[expectedIdx]));
        }
      }
    });

    test(
      'preserves manifest anchors/bbox and computes fallback when absent',
      () {
        final tmp = _makeTempDir('world_pack_anchors_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final bakedDir = Directory('${tmp.path}/baked')..createSync();
        final pal = _makePalette256({
          0: rgba(0, 0, 0, 0),
          1: rgba(0xFF, 0x00, 0x00, 0xFF),
        });

        final sheet = Uint8List(8 * 16);
        sheet[0] = 1; // front
        sheet[8 * 8 + 1] = 1; // back
        _writeIndexedSheet(
          File('${bakedDir.path}/sprites/ext_kiosk.png'),
          width: 8,
          height: 16,
          indices: sheet,
          paletteRgba: pal,
        );

        File('${bakedDir.path}/manifest.json').writeAsStringSync(
          jsonEncode({
            'version': 1,
            'assets': {
              'ext_kiosk': {
                'category': 'exterior',
                'cellWidth': 8,
                'cellHeight': 8,
                'directions': ['front', 'back'],
                'sheet': 'sprites/ext_kiosk.png',
                'poses': {
                  'default': _makeDefaultPoseJson(
                    anchors: {
                      'front': [
                        _anchor(
                          feetX: 2.75,
                          feetY: 6.25,
                          x: 0,
                          y: 0,
                          w: 3,
                          h: 4,
                        ),
                      ],
                      'back': [
                        _anchor(feetX: 5.5, feetY: 7.5, x: 1, y: 0, w: 2, h: 2),
                      ],
                    },
                  ),
                },
              },
            },
          }),
        );

        final resManifest = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: bakedDir,
            outputDir: Directory('${tmp.path}/out_m'),
          ),
        );
        final decManifest = PackedTownWorldSprites.decode(
          File(resManifest.manifestPath).readAsStringSync(),
          File(resManifest.binaryPath).readAsBytesSync(),
        );
        final kiosk = decManifest.sprites['ext_kiosk']!;
        expect(kiosk.ax, 2.75);
        expect(kiosk.ay, 6.25);
        final backCell = kiosk.poses['default']!.directions['back']![0];
        expect(backCell.ax, 5.5);
        expect(backCell.ay, 7.5);
        expect(backCell.bbox.x, 1);
        expect(backCell.bbox.y, 0);
        expect(backCell.bbox.w, 2);
        expect(backCell.bbox.h, 2);

        // Standalone PNG without manifest.json: opaque pixels from x=2..5, y=1..4 in 8x6.
        final standaloneDir = Directory('${tmp.path}/standalone')..createSync();
        final standaloneIdx = Uint8List(8 * 6);
        standaloneIdx[1 * 8 + 2] = 1;
        standaloneIdx[4 * 8 + 5] = 1;
        _writeIndexedSheet(
          File('${standaloneDir.path}/prop_bench.png'),
          width: 8,
          height: 6,
          indices: standaloneIdx,
          paletteRgba: pal,
        );

        final resStandalone = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: standaloneDir,
            outputDir: Directory('${tmp.path}/out_s'),
          ),
        );
        final decStandalone = PackedTownWorldSprites.decode(
          File(resStandalone.manifestPath).readAsStringSync(),
          File(resStandalone.binaryPath).readAsBytesSync(),
        );
        final bench = decStandalone.sprites['prop_bench']!;
        expect(bench.cellWidth, 8);
        expect(bench.cellHeight, 6);
        expect(bench.ax, 4.0); // (2 + 5 + 1) / 2.0
        expect(bench.ay, 4.0); // maxY
        final benchCell = bench.poses['default']!.directions['front']![0];
        expect(benchCell.bbox.x, 2);
        expect(benchCell.bbox.y, 1);
        expect(benchCell.bbox.w, 4);
        expect(benchCell.bbox.h, 4);
        expect(benchCell.opaquePixels, 2);
      },
    );

    test(
      'validates non-empty alpha coverage and fails on transparent cell',
      () {
        final tmp = _makeTempDir('world_pack_alpha_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final inDir = Directory('${tmp.path}/in')..createSync();
        final pal = _makePalette256({
          0: rgba(0, 0, 0, 0),
          1: rgba(0xFF, 0xFF, 0xFF, 0xFF),
        });
        _writeIndexedSheet(
          File('${inDir.path}/prop_empty.png'),
          width: 4,
          height: 4,
          indices: Uint8List(16), // All transparent.
          paletteRgba: pal,
        );

        expect(
          () => packTownWorldSprites(
            WorldSpritePackConfig(
              inputDir: inDir,
              outputDir: Directory('${tmp.path}/out_fail'),
            ),
          ),
          throwsFormatException,
        );
      },
    );

    test(
      'produces byte-for-byte deterministic output across shuffled key orders',
      () {
        final tmp = _makeTempDir('world_pack_det_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final dirA = Directory('${tmp.path}/a')..createSync();
        final dirB = Directory('${tmp.path}/b')..createSync();
        final pal = _makePalette256({
          0: rgba(0, 0, 0, 0),
          1: rgba(0x10, 0x20, 0x30, 0xFF),
          2: rgba(0x40, 0x50, 0x60, 0xFF),
        });

        for (final dir in [dirA, dirB]) {
          _writeIndexedSheet(
            File('${dir.path}/sprites/prop_a.png'),
            width: 2,
            height: 2,
            indices: Uint8List.fromList([0, 1, 2, 0]),
            paletteRgba: pal,
          );
          _writeIndexedSheet(
            File('${dir.path}/sprites/ani_b.png'),
            width: 2,
            height: 2,
            indices: Uint8List.fromList([1, 0, 0, 2]),
            paletteRgba: pal,
          );
        }

        File('${dirA.path}/manifest.json').writeAsStringSync(
          jsonEncode({
            'version': 1,
            'directions': ['front'],
            'assets': {
              'prop_a': {
                'sheet': 'sprites/prop_a.png',
                'cellWidth': 2,
                'cellHeight': 2,
                'directions': ['front'],
                'poses': {
                  'walk': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                  'default': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                },
              },
              'ani_b': {
                'sheet': 'sprites/ani_b.png',
                'cellWidth': 2,
                'cellHeight': 2,
                'directions': ['front'],
                'poses': {
                  'default': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                },
              },
            },
          }),
        );

        // Reverse asset & pose key ordering in manifest B.
        File('${dirB.path}/manifest.json').writeAsStringSync(
          jsonEncode({
            'assets': {
              'ani_b': {
                'poses': {
                  'default': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                },
                'directions': ['front'],
                'cellHeight': 2,
                'cellWidth': 2,
                'sheet': 'sprites/ani_b.png',
              },
              'prop_a': {
                'poses': {
                  'default': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                  'walk': _makeDefaultPoseJson(
                    startColumn: 0,
                    anchors: const {},
                  ),
                },
                'directions': ['front'],
                'cellHeight': 2,
                'cellWidth': 2,
                'sheet': 'sprites/prop_a.png',
              },
            },
            'directions': ['front'],
            'version': 1,
          }),
        );

        final resA = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: dirA,
            outputDir: Directory('${tmp.path}/out_a'),
          ),
        );
        final resB = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: dirB,
            outputDir: Directory('${tmp.path}/out_b'),
          ),
        );

        expect(
          File(resA.manifestPath).readAsBytesSync(),
          equals(File(resB.manifestPath).readAsBytesSync()),
        );
        expect(
          File(resA.binaryPath).readAsBytesSync(),
          equals(File(resB.binaryPath).readAsBytesSync()),
        );
      },
    );

    test(
      'resolves parent manifest from sprites/ and rejects path traversal',
      () {
        final tmp = _makeTempDir('world_pack_resolve_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final bakedDir = Directory('${tmp.path}/baked')..createSync();
        final spritesDir = Directory('${bakedDir.path}/sprites')..createSync();
        final pal = _makePalette256({
          0: rgba(0, 0, 0, 0),
          1: rgba(0x55, 0x66, 0x77, 0xFF),
        });
        _writeIndexedSheet(
          File('${spritesDir.path}/prop_cup.png'),
          width: 2,
          height: 2,
          indices: Uint8List.fromList([0, 1, 0, 0]),
          paletteRgba: pal,
        );
        File('${bakedDir.path}/manifest.json').writeAsStringSync(
          jsonEncode({
            'version': 1,
            'assets': {
              'prop_cup': {
                'cellWidth': 2,
                'cellHeight': 2,
                'directions': ['front'],
                'sheet': 'sprites/prop_cup.png',
                'poses': {'default': _makeDefaultPoseJson(anchors: const {})},
              },
            },
          }),
        );

        final resRoot = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: bakedDir,
            outputDir: Directory('${tmp.path}/out_root'),
          ),
        );
        final resSprites = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: spritesDir,
            outputDir: Directory('${tmp.path}/out_sprites'),
          ),
        );

        expect(
          File(resRoot.manifestPath).readAsBytesSync(),
          equals(File(resSprites.manifestPath).readAsBytesSync()),
        );
        expect(
          File(resRoot.binaryPath).readAsBytesSync(),
          equals(File(resSprites.binaryPath).readAsBytesSync()),
        );

        // Reject '..' traversal in sheet path.
        File('${bakedDir.path}/manifest.json').writeAsStringSync(
          jsonEncode({
            'version': 1,
            'assets': {
              'prop_cup': {
                'cellWidth': 2,
                'cellHeight': 2,
                'directions': ['front'],
                'sheet': '../outside.png',
                'poses': {'default': _makeDefaultPoseJson(anchors: const {})},
              },
            },
          }),
        );
        expect(
          () => packTownWorldSprites(
            WorldSpritePackConfig(
              inputDir: bakedDir,
              outputDir: Directory('${tmp.path}/out_traversal'),
            ),
          ),
          throwsFormatException,
        );
      },
    );

    test(
      'integrates end-to-end with bakeTownCatalog on town_baker fixtures',
      () {
        final fixturesDir = Directory('tool/test/fixtures/town_baker');
        expect(fixturesDir.existsSync(), isTrue);

        final tmp = _makeTempDir('world_pack_e2e_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final bakedOut = Directory('${tmp.path}/baked');
        final packedOut = Directory('${tmp.path}/packed');

        bakeTownCatalog(BakeConfig(inputDir: fixturesDir, outputDir: bakedOut));
        final packRes = packTownWorldSprites(
          WorldSpritePackConfig(inputDir: bakedOut, outputDir: packedOut),
        );

        expect(packRes.spriteCount, 3);
        expect(packRes.categoryCounts, {
          WorldSpriteCategory.ext: 0,
          WorldSpriteCategory.prop: 1,
          WorldSpriteCategory.veh: 1,
          WorldSpriteCategory.ani: 1,
        });

        final decoded = PackedTownWorldSprites.decode(
          File(packRes.manifestPath).readAsStringSync(),
          File(packRes.binaryPath).readAsBytesSync(),
        );
        expect(decoded.sprites.keys.toSet(), {
          'ani_coqui',
          'prop_mug',
          'veh_car_sedan',
        });
        for (final sprite in decoded.sprites.values) {
          for (final pose in sprite.poses.values) {
            for (final frames in pose.directions.values) {
              for (final cell in frames) {
                expect(cell.opaquePixels, greaterThan(0));
              }
            }
          }
        }
      },
    );

    test('rejects corrupt binary and RLE payloads cleanly', () {
      final bin = Uint8List.fromList([2, 1, 2, 1]);
      expect(() => decodeIndexedRle(bin, -1, 2, 4), throwsRangeError);
      expect(() => decodeIndexedRle(bin, 0, 5, 4), throwsRangeError);
      expect(() => decodeIndexedRle(bin, 0, 3, 4), throwsFormatException);
      expect(
        () => decodeIndexedRle(Uint8List.fromList([0, 1]), 0, 2, 4),
        throwsFormatException,
      );
      expect(
        () => decodeIndexedRle(Uint8List.fromList([3, 1]), 0, 2, 4),
        throwsFormatException,
      );

      final rgbaBin = Uint8List.fromList([4, 1, 2, 3, 4]);
      expect(() => decodeRgbaRleToAbgr(rgbaBin, 0, 6, 4), throwsRangeError);
      expect(
        () => decodeRgbaRleToAbgr(rgbaBin, 0, 4, 4),
        throwsFormatException,
      );
      expect(
        () => decodeRgbaRleToAbgr(Uint8List.fromList([0, 1, 2, 3, 4]), 0, 5, 4),
        throwsFormatException,
      );
      expect(
        () => decodeRgbaRleToAbgr(Uint8List.fromList([3, 1, 2, 3, 4]), 0, 5, 4),
        throwsFormatException,
      );

      // Out-of-range palette index in PackedTownWorldSprites.decode.
      final badBin = Uint8List.fromList([4, 9]);
      final badManifest = jsonEncode({
        'version': 1,
        'colorFormat': 'aabbggrr',
        'spriteCount': 1,
        'categoryCounts': {'ext': 0, 'prop': 1, 'veh': 0, 'ani': 0},
        'binaryByteLength': badBin.length,
        'directions': ['front'],
        'sprites': {
          'prop_bad': {
            'id': 'prop_bad',
            'category': 'prop',
            'encoding': 'indexed_rle',
            'cellWidth': 2,
            'cellHeight': 2,
            'ax': 1.0,
            'ay': 1.0,
            'directions': ['front'],
            'palette': [0, 0xFFFFFFFF],
            'poses': {
              'default': {
                'fps': 1,
                'frameCount': 1,
                'frameDurationMs': 1000,
                'loop': false,
                'directions': {
                  'front': [
                    {
                      'offset': 0,
                      'length': 2,
                      'ax': 1.0,
                      'ay': 1.0,
                      'bbox': {'x': 0, 'y': 0, 'w': 2, 'h': 2},
                      'opaquePixels': 4,
                    },
                  ],
                },
              },
            },
          },
        },
      });
      expect(
        () => PackedTownWorldSprites.decode(badManifest, badBin),
        throwsFormatException,
      );
    });

    test(
      'angled CLI packs a mixed bake and round-trips all four yaws',
      () async {
        final tmp = _makeTempDir('world_pack_angled_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final baked = Directory('${tmp.path}/baked');
        final output = Directory('${tmp.path}/output');
        bakeTownCatalog(
          BakeConfig(
            inputDir: Directory('tool/test/fixtures/town_baker'),
            outputDir: baked,
            angledProps: true,
            outline: 0,
            cellSizeOverride: (width: 96, height: 96),
          ),
        );
        final file = File('${baked.path}/manifest.json');
        final manifest =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final assets = manifest['assets'] as Map<String, dynamic>;
        final mug = assets['prop_mug'] as Map;
        final mugFile = File('${baked.path}/${mug['sheet']}');
        final mugPng = decodePng(mugFile.readAsBytesSync());
        const cellSize = 96 * 96;
        const newRows = [2, 0, 3, 1];
        mug['directions'] = [for (final row in newRows) _diagonalDirs[row]];
        _writeIndexedSheet(
          mugFile,
          width: mugPng.width,
          height: mugPng.height,
          indices: Uint8List.fromList([
            for (final row in newRows)
              ...mugPng.indices!.getRange(row * cellSize, (row + 1) * cellSize),
          ]),
          paletteRgba: mugPng.paletteRgba!,
        );
        file.writeAsStringSync(jsonEncode(manifest));

        final run = await Process.run(Platform.resolvedExecutable, [
          'run',
          'tool/pack_town_world_sprites.dart',
          '--input',
          baked.path,
          '--output',
          output.path,
          '--angled',
        ]);
        expect(run.exitCode, 0, reason: '${run.stderr}');
        expect(
          output.listSync().map((f) => f.uri.pathSegments.last),
          unorderedEquals([
            'town_props_angled_manifest.json',
            'town_props_angled_sprites.bin',
          ]),
        );
        final packedJson = File(
          '${output.path}/town_props_angled_manifest.json',
        ).readAsStringSync();
        final metadata = jsonDecode(packedJson) as Map<String, dynamic>;
        expect(metadata['cameraPitchDegrees'], 30);
        expect(metadata['directions'], _diagonalDirs);
        final decoded = PackedTownWorldSprites.decode(
          packedJson,
          File('${output.path}/town_props_angled_sprites.bin')
              .readAsBytesSync(),
        );
        expect(
          decoded.sprites.keys,
          unorderedEquals(['prop_mug', 'ani_coqui']),
        );
        for (final sprite in decoded.sprites.values) {
          expect(sprite.cellWidth, 96);
          expect(sprite.cellHeight, 96);
          expect(sprite.directions, _diagonalDirs);
          final asset = assets[sprite.id] as Map;
          final png = decodePng(
            File('${baked.path}/${asset['sheet']}').readAsBytesSync(),
          );
          for (final direction in _diagonalDirs) {
            final sourceRow = (asset['directions'] as List).indexOf(direction);
            final start = sourceRow * cellSize;
            final source = png.indices!.sublist(start, start + cellSize);
            final cell = sprite.poses['default']!.directions[direction]!.single;
            final feet =
                asset['poses']['default']['anchors'][direction][0]['feet']
                    as Map;
            expect(cell.indices, source, reason: '${sprite.id} $direction');
            expect(
              cell.pixelsAbgr,
              source.map((index) => argbToAbgr(png.paletteRgba![index])),
            );
            expect((cell.ax, cell.ay), (feet['x'], feet['y']));
          }
        }

        // A category filter keeps excluded angled entries out of validation.
        (assets['ani_coqui'] as Map).remove('cameraPitchDegrees');
        file.writeAsStringSync(jsonEncode(manifest));
        final narrowed = packTownWorldSprites(
          WorldSpritePackConfig(
            inputDir: baked,
            outputDir: output,
            categories: const {
              WorldSpriteCategory.prop,
              WorldSpriteCategory.veh,
            },
            angled: true,
            formatMode: PackFormatMode.rgba,
          ),
        );
        expect(narrowed.spriteCount, 1);
        expect(narrowed.totalCells, 4);
        expect(narrowed.categoryCounts[WorldSpriteCategory.prop], 1);
      },
    );

    test(
      'angled packing requires a manifest and valid per-asset pitch and rows',
      () {
        final tmp = _makeTempDir('world_pack_angled_invalid_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final input = Directory('${tmp.path}/input')..createSync();
        final output = Directory('${tmp.path}/output');
        final config = WorldSpritePackConfig(
          inputDir: input,
          outputDir: output,
          angled: true,
        );
        Matcher messageContaining(String fragment) => isA<FormatException>()
            .having((e) => e.message, 'message', contains(fragment));
        expect(
          () => packTownWorldSprites(config),
          throwsA(messageContaining('requires a baked manifest')),
        );

        final sheet = File('${input.path}/sprites/prop_mug.png');
        _writeIndexedSheet(
          sheet,
          width: 1,
          height: 4,
          indices: Uint8List.fromList([1, 1, 1, 1]),
          paletteRgba: [0, rgba(10, 20, 30, 255)],
        );
        final cases = [
          (null, _diagonalDirs, 'cameraPitchDegrees missing'),
          (25, _diagonalDirs, 'cameraPitchDegrees 25'),
          (30, _diagonalDirs.take(3).toList(), 'four diagonal directions'),
          (30, [..._diagonalDirs.take(3), 'front'], 'four diagonal directions'),
          (30, [..._diagonalDirs, 'front'], 'four diagonal directions'),
          (
            30,
            [..._diagonalDirs.take(3), _diagonalDirs.first],
            'duplicate directions',
          ),
        ];
        for (final (pitch, dirs, error) in cases) {
          File('${input.path}/manifest.json').writeAsStringSync(
            jsonEncode({
              'cameraPitchDegrees': 30,
              'directions': _diagonalDirs,
              'assets': {
                'prop_mug': {
                  'cellWidth': 1,
                  'cellHeight': 1,
                  'directions': dirs,
                  'cameraPitchDegrees': ?pitch,
                  'poses': {'default': <String, dynamic>{}},
                },
              },
            }),
          );
          expect(
            () => packTownWorldSprites(config),
            throwsA(
              allOf(messageContaining('prop_mug'), messageContaining(error)),
            ),
          );
          expect(output.existsSync(), isFalse);
        }
      },
    );

    test('CLI subprocess runs --help, bad-arg exit 2, and full pack', () {
      final helpProc = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/pack_town_world_sprites.dart',
        '--help',
      ]);
      expect(helpProc.exitCode, 0);
      expect(helpProc.stdout.toString(), contains('--input'));

      final badProc = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/pack_town_world_sprites.dart',
        '--unknown-flag',
      ]);
      expect(badProc.exitCode, 2);

      final tmp = _makeTempDir('world_pack_cli_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final inDir = Directory('${tmp.path}/in')..createSync();
      final outDir = Directory('${tmp.path}/out');
      final pal = _makePalette256({
        0: rgba(0, 0, 0, 0),
        1: rgba(0x10, 0x80, 0x40, 0xFF),
      });
      _writeIndexedSheet(
        File('${inDir.path}/ext_house.png'),
        width: 2,
        height: 2,
        indices: Uint8List.fromList([0, 1, 1, 0]),
        paletteRgba: pal,
      );

      final runProc = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'tool/pack_town_world_sprites.dart',
        '--input',
        inDir.path,
        '--output',
        outDir.path,
      ]);
      expect(runProc.exitCode, 0, reason: '${runProc.stderr}');
      expect(runProc.stdout.toString(), contains('Packed 1 world sprites'));
      expect(
        File('${outDir.path}/town_world_manifest.json').existsSync(),
        isTrue,
      );
      expect(
        File('${outDir.path}/town_world_sprites.bin').existsSync(),
        isTrue,
      );
    });
  });
}
