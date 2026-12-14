import 'dart:io';
import 'dart:math' as math;

import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestAngledPropBundle extends CachingAssetBundle {
  _TestAngledPropBundle({
    this.fail = false,
    this.yieldOnLoad = false,
    this.invalidManifestCalls = 0,
  });

  final bool fail;
  final bool yieldOnLoad;
  int invalidManifestCalls;
  int loadStringCalls = 0;
  int loadCalls = 0;

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    loadStringCalls++;
    if (yieldOnLoad) await Future<void>.delayed(Duration.zero);
    if (fail) throw FlutterError('missing asset: $key');
    if (invalidManifestCalls > 0) {
      invalidManifestCalls--;
      return '{"sprites":{}}';
    }
    return File('assets/town_world_smooth_angled_manifest.json')
        .readAsStringSync();
  }

  @override
  Future<ByteData> load(String key) async {
    loadCalls++;
    if (yieldOnLoad) await Future<void>.delayed(Duration.zero);
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/town_world_smooth_angled_sprites.bin')
        .readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

bool columnHasAlpha(Sprite sprite, int x) {
  for (var y = 0; y < sprite.h; y++) {
    if (sprite.px[y * sprite.w + x] >>> 24 != 0) return true;
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownAngledPropPack angledProps;

  setUpAll(() {
    angledProps = TownAngledPropPack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
  });

  test('decodes 99 world sprites with 4 diagonal corners, preserves smooth AA alpha and resolves logical sizes and anchors', () {
    expect(angledProps.length, 99);
    expect(angledProps.ids.length, 99);
    expect(angledProps.contains('prop_cooking_pot'), isTrue);
    expect(angledProps.contains('prop_cutlery'), isTrue);
    expect(angledProps.contains('ani_coqui'), isTrue);
    expect(angledProps.contains('ext_apartment_home'), isTrue);
    expect(angledProps.contains('veh_car_sedan'), isTrue);
    expect(angledProps.contains('prop_nonexistent'), isFalse);

    for (final corner in TownAngledPropCorner.values) {
      final nativePot = angledProps.sprite('prop_cooking_pot', corner: corner);
      final pot = angledProps.sprite(
        'prop_cooking_pot',
        corner: corner,
        height: 54,
      );
      expect(pot!.sprite, same(nativePot!.sprite));
      expect((pot.sprite.w, pot.sprite.h), (176, 158));
      expect((pot.dstW, pot.dstH), (60, 54));
      expect((pot.anchorX, pot.anchorY), (30, 43));

      final wide = angledProps.sprite(
        'prop_cooking_pot',
        corner: corner,
        width: 120,
      )!;
      expect(wide.sprite, same(pot.sprite));
      expect((wide.dstW, wide.dstH), (120, 108));
      expect((wide.anchorX, wide.anchorY), (60, 87));
      final tiny = angledProps.sprite(
        'prop_cooking_pot',
        corner: corner,
        width: 0,
        height: 0,
      )!;
      expect(tiny.sprite, same(pot.sprite));
      expect((tiny.dstW, tiny.dstH, tiny.anchorX, tiny.anchorY), (1, 1, 0, 0));

      expect(
        pot.sprite.px.where((px) => px >>> 24 != 0).length,
        greaterThan(15000),
      );
      expect(
        pot.sprite.px.any((px) {
          final a = px >>> 24;
          return a > 0 && a < 255;
        }),
        isTrue,
      );
      expect(pot.sprite.px.any((px) => px >>> 24 == 0), isTrue);

      // Verify caching returns the identical instance for the same parameters.
      expect(
        angledProps.sprite('prop_cooking_pot', corner: corner, height: 54),
        same(pot),
      );
    }
  });

  test('slices prop_cutlery into 3 distinct utensils across all 4 corners with mirrored back slices', () {
    List<int> bandStarts(Sprite sprite) => [
      for (var x = 0; x < sprite.w; x++)
        if (columnHasAlpha(sprite, x) &&
            (x == 0 || !columnHasAlpha(sprite, x - 1)))
          x,
    ];

    const slices = [(0.00, 0.31), (0.31, 0.65), (0.65, 1.00)];
    for (final corner in TownAngledPropCorner.values) {
      final full = angledProps.sprite('prop_cutlery', corner: corner)!.sprite;
      final bands = bandStarts(full);
      expect(bands, hasLength(3));
      final mirrored =
          corner == TownAngledPropCorner.backLeft ||
          corner == TownAngledPropCorner.backRight;
      for (var i = 0; i < slices.length; i++) {
        final utensil = angledProps.sprite(
          'prop_cutlery',
          corner: corner,
          height: 30,
          xSlice: slices[i],
        )!;
        final big = angledProps.sprite(
          'prop_cutlery',
          corner: corner,
          height: 120,
          xSlice: slices[i],
        )!;
        final sprite = utensil.sprite;
        expect(big.sprite, same(sprite));
        expect(sprite.h, greaterThan(30));
        expect(bandStarts(sprite), [0], reason: '$corner slice $i');
        expect(utensil.dstH, 30);
        expect(utensil.dstW, (sprite.w * 30 / sprite.h).round());
        expect(utensil.anchorX, (utensil.dstW * 0.5).round());
        expect(utensil.anchorY, 26);
        final left = bands[mirrored ? 2 - i : i];
        var top = 0;
        while (!full.px
            .sublist(top * full.w + left, top * full.w + left + sprite.w)
            .any((pixel) => pixel >>> 24 != 0)) {
          top++;
        }
        expect(sprite.px, [
          for (var y = top; y < top + sprite.h; y++)
            ...full.px.sublist(y * full.w + left, y * full.w + left + sprite.w),
        ]);
      }
    }
  });

  test(
    'native crop preserves partial alpha through scaling and fallback corners',
    () {
      final pack = TownAngledPropPack.decode(
        '''{"sprites":{"plate":{
        "encoding":"rgba_rle","cellWidth":4,"cellHeight":1,
        "poses":{"default":{"directions":{"front_right":[
          {"offset":0,"length":20,"ax":1.49,"ay":0.5}
        ]}}}
      }}}''',
        Uint8List.fromList([
          1,
          0,
          0,
          0,
          0,
          1,
          40,
          60,
          80,
          64,
          1,
          80,
          60,
          40,
          255,
          1,
          0,
          0,
          0,
          0,
        ]),
      );
      final small = pack.sprite(
        'plate',
        corner: TownAngledPropCorner.frontRight,
        height: 1,
      )!;
      final stretched = pack.sprite(
        'plate',
        corner: TownAngledPropCorner.backLeft,
        width: 8,
        height: 4,
      )!;
      expect(stretched.sprite, same(small.sprite));
      expect(stretched.sprite.px.map((px) => px >>> 24), [64, 255]);
      expect((small.anchorX, small.anchorY), (0, 0));
      expect((stretched.anchorX, stretched.anchorY), (2, 2));
    },
  );

  test(
    'TownAngledPropCorner.fromWorldYaw rotates smoothly across camera corners',
    () {
      final corners = [
        for (final camYaw in const [0.0, math.pi / 2, math.pi, 3 * math.pi / 2])
          TownAngledPropCorner.fromWorldYaw(
            propFacingYaw: math.pi / 2,
            cameraCornerYaw: camYaw,
          ),
      ];
      expect(corners, const [
        TownAngledPropCorner.frontLeft,
        TownAngledPropCorner.frontRight,
        TownAngledPropCorner.backRight,
        TownAngledPropCorner.backLeft,
      ]);
    },
  );

  test(
    'load caches root bundle and recovers cleanly after a failed load',
    () async {
      TownAngledPropPack.resetCacheForTest();
      expect(TownAngledPropPack.loadedOrNull, isNull);

      Object? err;
      try {
        await TownAngledPropPack.loadCachedForTest(
          _TestAngledPropBundle(fail: true),
        );
      } on Object catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(TownAngledPropPack.loadedOrNull, isNull);

      final loaded = await TownAngledPropPack.loadCachedForTest(
        _TestAngledPropBundle(),
      );
      expect(loaded.length, 99);
      expect(TownAngledPropPack.loadedOrNull, same(loaded));
      expect(
        await TownAngledPropPack.loadCachedForTest(
          _TestAngledPropBundle(fail: true),
        ),
        same(loaded),
      );
      TownAngledPropPack.resetCacheForTest();
      TownWorldSpritePack.resetCacheForTest();
    },
  );

  test('shares a single manifest and binary load when TownWorldSpritePack and TownAngledPropPack load concurrently', () async {
    TownWorldSpritePack.resetCacheForTest();
    TownAngledPropPack.resetCacheForTest();

    final bundle = _TestAngledPropBundle(yieldOnLoad: true);
    final results = await Future.wait([
      TownWorldSpritePack.loadCachedForTest(bundle),
      TownAngledPropPack.loadCachedForTest(bundle),
    ]);

    final worldPack = results[0] as TownWorldSpritePack;
    final angledPack = results[1] as TownAngledPropPack;

    expect(bundle.loadStringCalls, 1);
    expect(bundle.loadCalls, 1);

    for (final id in const [
      'prop_cooking_pot',
      'ani_coqui',
      'veh_car_sedan',
      'ext_apartment_home',
    ]) {
      expect(worldPack.sprite(id), isNotNull, reason: 'world $id');
      expect(
        angledPack.sprite(id, corner: TownAngledPropCorner.frontRight),
        isNotNull,
        reason: 'angled $id',
      );
    }

    TownWorldSpritePack.resetCacheForTest();
    TownAngledPropPack.resetCacheForTest();
  });

  test('invalidates shared cache when manifest validation fails so concurrent and retry loads succeed', () async {
    TownWorldSpritePack.resetCacheForTest();
    TownAngledPropPack.resetCacheForTest();

    final bundle = _TestAngledPropBundle(
      yieldOnLoad: true,
      invalidManifestCalls: 1,
    );

    final firstResults = await Future.wait([
      TownWorldSpritePack.loadCachedForTest(bundle)
          .then<Object?>((pack) => pack, onError: (Object e) => e),
      TownAngledPropPack.loadCachedForTest(bundle)
          .then<Object?>((pack) => pack, onError: (Object e) => e),
    ]);
    expect(firstResults[0], isA<FormatException>());
    expect(firstResults[1], isA<FormatException>());
    expect(TownWorldSpritePack.loadedOrNull, isNull);
    expect(TownAngledPropPack.loadedOrNull, isNull);
    expect(bundle.loadStringCalls, 1);

    final retryResults = await Future.wait([
      TownWorldSpritePack.loadCachedForTest(bundle),
      TownAngledPropPack.loadCachedForTest(bundle),
    ]);
    final worldPack = retryResults[0] as TownWorldSpritePack;
    final angledPack = retryResults[1] as TownAngledPropPack;
    expect(worldPack.ids.length, 99);
    expect(angledPack.length, 99);
    expect(TownWorldSpritePack.loadedOrNull, same(worldPack));
    expect(TownAngledPropPack.loadedOrNull, same(angledPack));
    expect(bundle.loadStringCalls, 2);

    TownWorldSpritePack.resetCacheForTest();
    TownAngledPropPack.resetCacheForTest();
  });
}
