import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// Decoded manifest map and raw sprite binary shared by `TownWorldSpritePack`
/// and `TownAngledPropPack`.
typedef TownWorldSmoothAssets = ({
  Map<String, dynamic> manifest,
  Uint8List binBytes,
});

/// Shared single-fetch loader and cache for the unified v2 smooth world bundle
/// (`town_world_smooth_angled_manifest.json` +
/// `town_world_smooth_angled_sprites.bin`).
///
/// Both `TownWorldSpritePack` and `TownAngledPropPack` read from the exact
/// same bundle files, so sharing the in-flight future ensures the 14 MB binary
/// and JSON manifest are fetched, decoded, and retained in memory only once even
/// when both packs start loading concurrently.
abstract final class TownWorldSmoothAssetCache {
  static const String _pkgManifestKey =
      'packages/feature_town/assets/town_world_smooth_angled_manifest.json';
  static const String _localManifestKey =
      'assets/town_world_smooth_angled_manifest.json';
  static const String _pkgBinKey =
      'packages/feature_town/assets/town_world_smooth_angled_sprites.bin';
  static const String _localBinKey =
      'assets/town_world_smooth_angled_sprites.bin';

  static Future<TownWorldSmoothAssets>? _cachedRootAssets;

  /// Clears the cached default [rootBundle] assets (for unit tests).
  static void resetCache() {
    _cachedRootAssets = null;
  }

  /// Clears the cached default [rootBundle] assets (for unit tests).
  @visibleForTesting
  static void resetForTest() => resetCache();

  /// Loads the parsed manifest and binary bytes from [bundle] (or [rootBundle],
  /// cached after the first load). A failed load clears the cache so the next
  /// call retries.
  static Future<TownWorldSmoothAssets> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return loadCached(rootBundle);
    }
    return _loadFromBundle(bundle);
  }

  /// Loads and caches the shared bundle through [bundle] (used by
  /// `TownWorldSpritePack` and `TownAngledPropPack` cached loaders).
  static Future<TownWorldSmoothAssets> loadCached(AssetBundle bundle) {
    return _cachedRootAssets ??= _loadFromBundle(bundle).then(
      (assets) => assets,
      onError: (Object err, StackTrace st) {
        _cachedRootAssets = null;
        Error.throwWithStackTrace(err, st);
      },
    );
  }

  /// Exercises the cached root-bundle loader against [bundle] in tests.
  @visibleForTesting
  static Future<TownWorldSmoothAssets> loadSharedForTest(AssetBundle bundle) =>
      loadCached(bundle);

  static Future<TownWorldSmoothAssets> _loadFromBundle(
    AssetBundle bundle,
  ) async {
    String manifestJson;
    try {
      manifestJson = await bundle.loadString(_pkgManifestKey);
    } on Object {
      // Fallback to package-local asset key in standalone package tests.
      manifestJson = await bundle.loadString(_localManifestKey);
    }
    ByteData bin;
    try {
      bin = await bundle.load(_pkgBinKey);
    } on Object {
      bin = await bundle.load(_localBinKey);
    }
    final root = jsonDecode(manifestJson) as Map<String, dynamic>;
    final binBytes = bin.buffer.asUint8List(
      bin.offsetInBytes,
      bin.lengthInBytes,
    );
    return (manifest: root, binBytes: binBytes);
  }
}
