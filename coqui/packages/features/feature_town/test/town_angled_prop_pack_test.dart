import 'dart:io';
import 'dart:math' as math;

import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestAngledPropBundle extends CachingAssetBundle {
  _TestAngledPropBundle({this.fail = false});

  final bool fail;

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (fail) throw FlutterError('missing asset: $key');
    return File('assets/town_props_angled_manifest.json').readAsStringSync();
  }

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/town_props_angled_sprites.bin')
        .readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownAngledPropPack angledProps;

  setUpAll(() {
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
  });

  test('decodes 79 props with 4 diagonal corners, preserves full alpha & anchors, and scales smoothly', () {
    expect(angledProps.length, 79);
    expect(angledProps.ids.length, 79);
    expect(angledProps.contains('prop_cooking_pot'), isTrue);
    expect(angledProps.contains('prop_cutlery'), isTrue);
    expect(angledProps.contains('prop_nonexistent'), isFalse);

    for (final corner in TownAngledPropCorner.values) {
      final nativePot = angledProps.sprite('prop_cooking_pot', corner: corner);
      final pot = angledProps.sprite(
        'prop_cooking_pot',
        corner: corner,
        height: 54,
      );
      expect(nativePot, isNotNull);
      expect(pot, isNotNull);
      expect(pot!.sprite.h, 54);
      expect(pot.anchorX, inInclusiveRange(0, pot.sprite.w - 1));
      expect(pot.anchorY, inInclusiveRange(0, pot.sprite.h - 1));

      // Verify proportional anchor scaling from native size.
      final expectedAx =
          (nativePot!.anchorX * pot.sprite.w / nativePot.sprite.w)
              .round()
              .clamp(0, pot.sprite.w - 1);
      final expectedAy = (nativePot.anchorY * pot.sprite.h / nativePot.sprite.h)
          .round()
          .clamp(0, pot.sprite.h - 1);
      expect((pot.anchorX - expectedAx).abs(), lessThanOrEqualTo(1));
      expect((pot.anchorY - expectedAy).abs(), lessThanOrEqualTo(1));

      // Verify smooth 8-bit anti-aliased edge alpha is preserved (not binary 0/255).
      var semiAlpha = 0;
      for (final px in pot.sprite.px) {
        final a = (px >>> 24) & 0xFF;
        if (a > 0 && a < 255) semiAlpha++;
      }
      expect(semiAlpha, greaterThan(0));

      // Verify caching returns the identical instance for the same parameters.
      expect(
        angledProps.sprite('prop_cooking_pot', corner: corner, height: 54),
        same(pot),
      );
    }
  });

  test('slices prop_cutlery into 3 distinct utensils across all 4 corners with mirrored back slices', () {
    int nonEmptyBandCount(dynamic sprite) {
      var bands = 0;
      var inBand = false;
      for (var x = 0; x < (sprite.w as int); x++) {
        var hasOpaque = false;
        for (var y = 0; y < (sprite.h as int); y++) {
          final px = sprite.px[y * (sprite.w as int) + x] as int;
          if (((px >>> 24) & 0xFF) != 0) {
            hasOpaque = true;
            break;
          }
        }
        if (hasOpaque && !inBand) {
          bands++;
          inBand = true;
        } else if (!hasOpaque) {
          inBand = false;
        }
      }
      return bands;
    }

    for (final corner in TownAngledPropCorner.values) {
      final fork = angledProps.sprite(
        'prop_cutlery',
        corner: corner,
        height: 30,
        xSlice: const (0.00, 0.31),
      )!;
      final knife = angledProps.sprite(
        'prop_cutlery',
        corner: corner,
        height: 30,
        xSlice: const (0.31, 0.65),
      )!;
      final spoon = angledProps.sprite(
        'prop_cutlery',
        corner: corner,
        height: 30,
        xSlice: const (0.65, 1.00),
      )!;

      expect(fork.sprite.h, 30);
      expect(knife.sprite.h, 30);
      expect(spoon.sprite.h, 30);
      expect(nonEmptyBandCount(fork.sprite), 1, reason: '$corner fork');
      expect(nonEmptyBandCount(knife.sprite), 1, reason: '$corner knife');
      expect(nonEmptyBandCount(spoon.sprite), 1, reason: '$corner spoon');
      expect(fork.anchorX, inInclusiveRange(0, fork.sprite.w - 1));
      expect(fork.anchorY, inInclusiveRange(0, fork.sprite.h - 1));
      expect(fork.sprite.px, isNot(equals(knife.sprite.px)));
      expect(knife.sprite.px, isNot(equals(spoon.sprite.px)));
      expect(fork.sprite.px, isNot(equals(spoon.sprite.px)));
    }
  });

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
      expect(loaded.length, 79);
      expect(TownAngledPropPack.loadedOrNull, same(loaded));
      expect(
        await TownAngledPropPack.loadCachedForTest(
          _TestAngledPropBundle(fail: true),
        ),
        same(loaded),
      );
      TownAngledPropPack.resetCacheForTest();
    },
  );
}
