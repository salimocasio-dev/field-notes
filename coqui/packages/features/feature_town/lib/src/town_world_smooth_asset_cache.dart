import 'dart:convert';
import 'dart:typed_data';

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

  /// Clears the cached root assets only if it still points to [failed],
  /// allowing downstream manifest validation errors to force a fresh reload on
  /// retry without evicting a newer in-flight load.
  static void invalidateIfIdentical(Future<TownWorldSmoothAssets> failed) {
    if (identical(_cachedRootAssets, failed)) {
      _cachedRootAssets = null;
    }
  }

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
    final existing = _cachedRootAssets;
    if (existing != null) return existing;
    late final Future<TownWorldSmoothAssets> pending;
    pending = _loadFromBundle(bundle).catchError((Object err, StackTrace st) {
      invalidateIfIdentical(pending);
      Error.throwWithStackTrace(err, st);
    });
    _cachedRootAssets = pending;
    return pending;
  }

  /// Loads the shared bundle through [bundle] and passes it to [decode],
  /// invalidating the shared cache entry if [decode] throws so retries reload.
  static Future<T> loadAndDecodeCached<T>(
    AssetBundle bundle,
    T Function(Map<String, dynamic> manifest, Uint8List binBytes) decode,
  ) async {
    final sharedFuture = loadCached(bundle);
    final assets = await sharedFuture;
    try {
      return decode(assets.manifest, assets.binBytes);
    } on Object {
      invalidateIfIdentical(sharedFuture);
      rethrow;
    }
  }

  static Future<TownWorldSmoothAssets> _loadFromBundle(
    AssetBundle bundle,
  ) async {
    final manifestFuture = _loadStringWithFallback(
      bundle,
      _pkgManifestKey,
      _localManifestKey,
    );
    final binFuture = _loadBytesWithFallback(bundle, _pkgBinKey, _localBinKey);
    await Future.wait<Object>([manifestFuture, binFuture]);
    final manifestJson = await manifestFuture;
    final bin = await binFuture;
    final root = jsonDecode(manifestJson) as Map<String, dynamic>;
    final binBytes = bin.buffer.asUint8List(
      bin.offsetInBytes,
      bin.lengthInBytes,
    );
    return (manifest: root, binBytes: binBytes);
  }

  static Future<String> _loadStringWithFallback(
    AssetBundle bundle,
    String primaryKey,
    String fallbackKey,
  ) async {
    try {
      return await bundle.loadString(primaryKey);
    } on Object {
      // Fallback to package-local asset key in standalone package tests.
      return await bundle.loadString(fallbackKey);
    }
  }

  static Future<ByteData> _loadBytesWithFallback(
    AssetBundle bundle,
    String primaryKey,
    String fallbackKey,
  ) async {
    try {
      return await bundle.load(primaryKey);
    } on Object {
      return await bundle.load(fallbackKey);
    }
  }
}
