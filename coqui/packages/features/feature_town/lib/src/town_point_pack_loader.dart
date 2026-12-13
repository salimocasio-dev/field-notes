import 'dart:typed_data';

import 'package:feature_town/src/town_point_pack.dart' show TownPointPack;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// Loader and root-bundle cache for the packed 3D point-cloud props (`assets/town_props.tpp`).
abstract final class TownPointPackLoader {
  static const String _pkgKey = 'packages/feature_town/assets/town_props.tpp';
  static const String _localKey = 'assets/town_props.tpp';

  static Future<TownPointPack>? _cachedRootPack;
  static TownPointPack? _loadedRoot;

  /// The root pack when it has already loaded, else null.
  static TownPointPack? get loadedOrNull => _loadedRoot;

  /// Clears the cached default [rootBundle] pack (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _loadedRoot = null;
  }

  /// Decodes a TPP1 point pack directly from raw bytes.
  static TownPointPack decode(Uint8List bytes) => TownPointPack.read(bytes);

  /// Loads and decodes the pack from [bundle] (or [rootBundle], cached after the first load).
  /// A failed load is not cached so subsequent calls retry cleanly.
  static Future<TownPointPack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoad(rootBundle);
    }
    return _loadFromBundle(bundle);
  }

  /// Exercises the cached root-bundle path against [bundle] in tests.
  @visibleForTesting
  static Future<TownPointPack> loadCachedForTest(AssetBundle bundle) =>
      _cachedLoad(bundle);

  static Future<TownPointPack> _cachedLoad(AssetBundle bundle) {
    return _cachedRootPack ??= _loadFromBundle(bundle).then(
      (pack) {
        _loadedRoot = pack;
        return pack;
      },
      onError: (Object err, StackTrace st) {
        _cachedRootPack = null;
        Error.throwWithStackTrace(err, st);
      },
    );
  }

  static Future<TownPointPack> _loadFromBundle(AssetBundle bundle) async {
    ByteData data;
    try {
      data = await bundle.load(_pkgKey);
    } on Object {
      data = await bundle.load(_localKey);
    }
    return decode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }
}
