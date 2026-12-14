import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

/// A one-sprite pack by hand: a 2x2 cell, front only.
String _manifest({
  required String encoding,
  required int offset,
  required int length,
  List<int> palette = const [0, 0xFF0000FF],
}) => jsonEncode({
  'version': 1,
  'sprites': {
    'prop_test': {
      'cellWidth': 2,
      'cellHeight': 2,
      'encoding': encoding,
      'palette': palette,
      'poses': {
        'default': {
          'directions': {
            'front': [
              {
                'offset': offset,
                'length': length,
                'bbox': {'x': 0, 'y': 0, 'w': 2, 'h': 2},
              },
            ],
          },
        },
      },
    },
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TownWorldSpritePack decode', () {
    test('indexed_rle: runs expand through the palette, clear stays clear', () {
      // [1 x index 0] [3 x index 1]
      final pack = TownWorldSpritePack.decode(
        _manifest(encoding: 'indexed_rle', offset: 0, length: 4),
        Uint8List.fromList([1, 0, 3, 1]),
      );
      expect(pack.contains('prop_test'), isTrue);
      expect(pack.ids, ['prop_test']);
      final n = pack.native('prop_test')!;
      expect((n.w, n.h), (2, 2));
      expect(n.px.toList(), [0, 0xFF0000FF, 0xFF0000FF, 0xFF0000FF]);
    });

    test('rgba_rle: five-byte runs decode to 0xAABBGGRR', () {
      final pack = TownWorldSpritePack.decode(
        _manifest(
          encoding: 'rgba_rle',
          offset: 0,
          length: 10,
          palette: const [],
        ),
        Uint8List.fromList([2, 10, 20, 30, 255, 2, 0, 0, 0, 0]),
      );
      final n = pack.native('prop_test')!;
      // the clear pixels are cropped away: the opaque bbox is the top row
      expect((n.w, n.h), (2, 1));
      expect(n.px[0], 0xFF1E140A);
    });

    test('strict bounds: a slice past the end, an odd length, a zero run, a short cell', () {
      TownWorldSpritePack make(int offset, int length, List<int> bin) =>
          TownWorldSpritePack.decode(
            _manifest(encoding: 'indexed_rle', offset: offset, length: length),
            Uint8List.fromList(bin),
          );
      expect(
        () => make(2, 4, [1, 0, 3, 1]).native('prop_test'),
        throwsRangeError,
      );
      expect(
        () => make(0, 3, [1, 0, 3, 1]).native('prop_test'),
        throwsFormatException,
      );
      expect(
        () => make(0, 4, [0, 0, 4, 1]).native('prop_test'),
        throwsFormatException,
      );
      expect(
        () => make(0, 2, [3, 1]).native('prop_test'),
        throwsFormatException,
      );
      expect(
        () => make(0, 4, [1, 0, 3, 9]).native('prop_test'),
        throwsFormatException,
      );
    });

    test('an unknown encoding or an empty manifest is refused', () {
      expect(
        () => TownWorldSpritePack.decode(
          _manifest(encoding: 'zip', offset: 0, length: 0),
          Uint8List(0),
        ),
        throwsFormatException,
      );
      expect(
        () => TownWorldSpritePack.decode(
          jsonEncode({'sprites': {}}),
          Uint8List(0),
        ),
        throwsFormatException,
      );
    });
  });

  group('the packed world sprites', () {
    late TownWorldSpritePack pack;

    setUpAll(() async {
      TownWorldSpritePack.resetCacheForTest();
      pack = await TownWorldSpritePack.load();
    });

    test('99 sprites load through the asset bundle and are cached', () async {
      expect(pack.ids.length, 99);
      expect(identical(await TownWorldSpritePack.load(), pack), isTrue);
    });

    test('every sprite id has a display size and a decodable front', () {
      for (final id in pack.ids) {
        expect(TownPropCatalog.has(id), isTrue, reason: '$id has no size');
        expect(pack.native(id), isNotNull, reason: id);
      }
    });

    test('a sprite is cropped to its opaque bbox and scaled to the catalogue height', () {
      final fridge = pack.sprite('prop_fridge', height: 58)!;
      expect(fridge.h, 58);
      // bottom-centre anchored: the last row has visible pixels (with smooth AA alpha)
      var bottomVisible = 0;
      for (var x = 0; x < fridge.w; x++) {
        if ((fridge.px[(fridge.h - 1) * fridge.w + x] >>> 24) > 0) {
          bottomVisible++;
        }
      }
      expect(bottomVisible, greaterThan(0));
      final sofa = pack.sprite('prop_sofa', width: 70)!;
      expect(sofa.w, 70);
      expect(identical(pack.sprite('prop_sofa', width: 70), sofa), isTrue);
    });

    test('v2 smooth sprites preserve anti-aliased alpha through scaling', () {
      for (final id in const [
        'prop_apple',
        'prop_sofa',
        'prop_fridge',
        'ani_dog',
      ]) {
        final size = TownPropCatalog.sizeOf(id);
        final s = pack.sprite(id, height: size.height, width: size.width)!;
        expect(
          s.px.any((c) {
            final a = c >>> 24;
            return a > 0 && a < 255;
          }),
          isTrue,
          reason: '$id should preserve partial AA alpha',
        );
      }
    });

    test('the beds differ by facing and the frog stays native', () {
      expect(
        pack
            .sprite(
              'prop_bed',
              facing: TownSpriteFacing.right,
              width: TownPropCatalog.sizeOf(
                'prop_bed',
                TownSpriteFacing.right,
              ).width,
            )!
            .w,
        74,
      );
      expect(
        pack
            .sprite(
              'prop_bed',
              width: TownPropCatalog.sizeOf('prop_bed').width,
            )!
            .w,
        42,
      );
      final frog = pack.sprite('ani_coqui')!;
      expect((frog.w, frog.h), (163, 129));
      expect(TownPropCatalog.sizeOf('ani_coqui').height, isNull);
    });

    test(
      'an unknown id is null and a missing facing falls back to the front',
      () {
        expect(pack.contains('prop_nothing'), isFalse);
        expect(pack.sprite('prop_nothing'), isNull);
        expect(pack.native('prop_apple', TownSpriteFacing.left), isNotNull);
      },
    );
  });

  group('TownSpriteScaler', () {
    TownPixels square(int n, int c) =>
        TownPixels(n, n, Uint32List.fromList(List.filled(n * n, c)));

    test('the same size is returned as is', () {
      final s = square(4, 0xFF336699);
      expect(identical(TownSpriteScaler.scale(s, 4, 4), s), isTrue);
    });

    test(
      'down: area average, fully opaque or clear, edge darkened as an outline',
      () {
        final out = TownSpriteScaler.scale(square(16, 0xFF80C0FF), 6, 6);
        for (final c in out.px) {
          expect(c >> 24, 255);
        }
        // the middle keeps the colour, the rim is darker
        expect(out.px[2 * 6 + 2], 0xFF80C0FF);
        expect((out.px[0] & 255) < 0xFF, isTrue);
      },
    );

    test('a 1.2x scale-up keeps its own pixels: the outline is for reductions only', () {
      final out = TownSpriteScaler.scale(square(10, 0xFF80C0FF), 12, 12);
      expect(out.w, 12);
      expect(out.px.toSet(), {0xFF80C0FF}, reason: 'no darkened rim');
      // a real reduction of the same picture still gets its rim
      final down = TownSpriteScaler.scale(square(10, 0xFF80C0FF), 8, 8);
      expect(down.px.toSet().length, greaterThan(1));
    });

    test(
      'a half-covered pixel is clear below the threshold and opaque above',
      () {
        final px = Uint32List(16);
        for (var y = 0; y < 4; y++) {
          for (var x = 0; x < 4; x++) {
            px[y * 4 + x] = x < 2 ? 0xFFFFFFFF : 0;
          }
        }
        final out = TownSpriteScaler.areaDown(TownPixels(4, 4, px), 1, 1);
        // exactly half opaque counts as covered
        expect(out.px[0] >> 24, 255);
        px.fillRange(0, 16, 0);
        px[0] = 0xFFFFFFFF;
        expect(TownSpriteScaler.areaDown(TownPixels(4, 4, px), 1, 1).px[0], 0);
      },
    );

    test('up: EPX doubles and keeps hard edges', () {
      final s = TownPixels(
        2,
        2,
        Uint32List.fromList([0xFF0000FF, 0, 0, 0xFF0000FF]),
      );
      final e = TownSpriteScaler.epx(s);
      expect((e.w, e.h), (4, 4));
      for (final c in e.px) {
        expect(c == 0 || c == 0xFF0000FF, isTrue);
      }
      final up = TownSpriteScaler.scale(s, 7, 7);
      expect((up.w, up.h), (7, 7));
    });
  });
}
