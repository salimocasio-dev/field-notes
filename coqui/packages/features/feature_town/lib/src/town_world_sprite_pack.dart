import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_town/src/town_png_decoder.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:feature_town/src/town_world_smooth_asset_cache.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The four directions exposed by [TownWorldSpritePack].
enum TownSpriteFacing {
  front('front'),
  right('right'),
  back('back'),
  left('left');

  const TownSpriteFacing(this.id);

  final String id;

  String get angledId => switch (this) {
    TownSpriteFacing.front => 'front_right',
    TownSpriteFacing.right => 'back_right',
    TownSpriteFacing.back => 'back_left',
    TownSpriteFacing.left => 'front_left',
  };
}

/// Where one direction of a sprite lives in the binary, and its opaque bounding box inside the cell.
final class TownSpriteDirection {
  const TownSpriteDirection({
    required this.offset,
    required this.length,
    required this.bboxX,
    required this.bboxY,
    required this.bboxW,
    required this.bboxH,
    this.cropX = 0,
    this.cropY = 0,
    this.cropWidth = 0,
    this.cropHeight = 0,
  });

  final int offset;
  final int length;
  final int bboxX;
  final int bboxY;
  final int bboxW;
  final int bboxH;
  final int cropX;
  final int cropY;
  final int cropWidth;
  final int cropHeight;
}

/// One packed world sprite (`prop_*`, `ext_*`, `veh_*`, `ani_*`).
final class TownWorldSpriteAsset {
  const TownWorldSpriteAsset({
    required this.id,
    required this.cellWidth,
    required this.cellHeight,
    required this.rgba,
    required this.palette,
    required this.directions,
    this.isSmooth = false,
  });

  final String id;
  final int cellWidth;
  final int cellHeight;

  /// True for the `rgba_rle` encoding, false for `indexed_rle` or `rgba_png`.
  final bool rgba;

  /// True for v2 `rgba_png` smooth HD sprites (preserving full 8-bit alpha).
  final bool isSmooth;
  final Uint32List palette;
  final Map<TownSpriteFacing, TownSpriteDirection> directions;
}

/// Pure-Dart loader and decoder for the unified v2 smooth HD world sprites
/// (`town_world_smooth_angled_manifest.json` +
/// `town_world_smooth_angled_sprites.bin`), also supporting legacy v1 RLE
/// bundles for synthetic unit tests.
class TownWorldSpritePack {
  TownWorldSpritePack._(this._bin, this._assets);

  static Future<TownWorldSpritePack>? _cachedRootPack;
  static TownWorldSpritePack? _loadedRoot;

  /// The root pack when it has already loaded, else null: a screen built after the first load has it at once.
  static TownWorldSpritePack? get loadedOrNull => _loadedRoot;

  final Uint8List _bin;
  final Map<String, TownWorldSpriteAsset> _assets;
  final Map<String, TownPixels> _cells = {};
  final Map<String, Sprite> _scaled = {};

  /// Clears the cached default [rootBundle] pack and shared smooth asset
  /// buffer (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _loadedRoot = null;
    TownWorldSmoothAssetCache.resetCache();
  }

  /// Loads and decodes the pack from [bundle] (or [rootBundle], cached after the first load). A load that fails is
  /// not remembered: the next call tries again.
  static Future<TownWorldSpritePack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoad(rootBundle);
    }
    return _loadFromBundle(bundle, sharedCache: false);
  }

  /// The root-bundle path of [load] with another bundle, so a test can make the first load fail.
  @visibleForTesting
  static Future<TownWorldSpritePack> loadCachedForTest(AssetBundle bundle) =>
      _cachedLoad(bundle);

  static Future<TownWorldSpritePack> _cachedLoad(AssetBundle bundle) {
    final existing = _cachedRootPack;
    if (existing != null) return existing;
    late final Future<TownWorldSpritePack> pending;
    pending = _loadFromBundle(bundle, sharedCache: true)
        .then((pack) {
          _loadedRoot = pack;
          return pack;
        })
        .catchError((Object err, StackTrace st) {
          if (identical(_cachedRootPack, pending)) {
            _cachedRootPack = null;
          }
          Error.throwWithStackTrace(err, st);
        });
    _cachedRootPack = pending;
    return pending;
  }

  static Future<TownWorldSpritePack> _loadFromBundle(
    AssetBundle bundle, {
    required bool sharedCache,
  }) async {
    if (sharedCache) {
      return TownWorldSmoothAssetCache.loadAndDecodeCached(
        bundle,
        decodeParsed,
      );
    }
    final assets = await TownWorldSmoothAssetCache.load(bundle: bundle);
    return decodeParsed(assets.manifest, assets.binBytes);
  }

  /// Decodes a pack from the manifest text and the binary bytes. Only the index is read here; cells decode lazily.
  static TownWorldSpritePack decode(String manifestJson, Uint8List binBytes) =>
      decodeParsed(jsonDecode(manifestJson) as Map<String, dynamic>, binBytes);

  /// Decodes a pack from an already-parsed manifest map and binary bytes.
  static TownWorldSpritePack decodeParsed(
    Map<String, dynamic> root,
    Uint8List binBytes,
  ) {
    final raw = root['sprites'] as Map<String, dynamic>;
    if (raw.isEmpty) {
      throw const FormatException('World manifest must define a sprite');
    }
    final rootEncoding = root['encoding'] as String?;
    final assets = <String, TownWorldSpriteAsset>{};
    for (final entry in raw.entries) {
      final j = entry.value as Map<String, dynamic>;
      final encoding = (j['encoding'] as String?) ?? rootEncoding ?? '';
      if (encoding != 'indexed_rle' &&
          encoding != 'rgba_rle' &&
          encoding != 'rgba_png') {
        throw FormatException('Unknown world sprite encoding "$encoding"');
      }
      final isSmooth = encoding == 'rgba_png';
      final pal = (j['palette'] as List<dynamic>?) ?? const [];
      final palette = Uint32List(pal.length);
      for (var i = 0; i < pal.length; i++) {
        palette[i] = (pal[i] as num).toInt();
      }
      final cellWidth = (j['cellWidth'] as num).toInt();
      final cellHeight = (j['cellHeight'] as num).toInt();
      final poses = j['poses'] as Map<String, dynamic>;
      final pose =
          (poses['default'] ?? poses.values.first) as Map<String, dynamic>;
      final dirsJson = pose['directions'] as Map<String, dynamic>;
      final dirs = <TownSpriteFacing, TownSpriteDirection>{};
      for (final f in TownSpriteFacing.values) {
        final rawList = isSmooth
            ? (dirsJson[f.angledId] ?? dirsJson[f.id])
            : dirsJson[f.id];
        final list = rawList as List<dynamic>?;
        if (list == null || list.isEmpty) continue;
        final c = list.first as Map<String, dynamic>;
        dirs[f] = _parseDirection(c, cellWidth, cellHeight);
      }
      if (isSmooth && dirs[TownSpriteFacing.front] == null) {
        final fallback =
            (dirsJson['front_right'] ??
                    (dirsJson.values.isNotEmpty ? dirsJson.values.first : null))
                as List<dynamic>?;
        if (fallback != null && fallback.isNotEmpty) {
          final c = fallback.first as Map<String, dynamic>;
          dirs[TownSpriteFacing.front] = _parseDirection(
            c,
            cellWidth,
            cellHeight,
          );
        }
      }
      if (dirs[TownSpriteFacing.front] == null) {
        throw FormatException('World sprite ${entry.key} has no front facing');
      }
      assets[entry.key] = TownWorldSpriteAsset(
        id: entry.key,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        rgba: encoding == 'rgba_rle',
        isSmooth: isSmooth,
        palette: palette,
        directions: Map.unmodifiable(dirs),
      );
    }
    return TownWorldSpritePack._(binBytes, Map.unmodifiable(assets));
  }

  static TownSpriteDirection _parseDirection(
    Map<String, dynamic> c,
    int cellWidth,
    int cellHeight,
  ) {
    final bbox = c['bbox'] as Map<String, dynamic>;
    final cropX = (c['cropX'] as num?)?.toInt() ?? 0;
    final cropY = (c['cropY'] as num?)?.toInt() ?? 0;
    final cropWidth = (c['cropWidth'] as num?)?.toInt() ?? cellWidth;
    final cropHeight = (c['cropHeight'] as num?)?.toInt() ?? cellHeight;
    if (cropWidth <= 0 ||
        cropHeight <= 0 ||
        cropX < 0 ||
        cropY < 0 ||
        cropX + cropWidth > cellWidth ||
        cropY + cropHeight > cellHeight) {
      throw FormatException(
        'Invalid world sprite crop ($cropX, $cropY, $cropWidth, $cropHeight) for cell ${cellWidth}x$cellHeight',
      );
    }
    return TownSpriteDirection(
      offset: (c['offset'] as num).toInt(),
      length: (c['length'] as num).toInt(),
      bboxX: (bbox['x'] as num).toInt(),
      bboxY: (bbox['y'] as num).toInt(),
      bboxW: (bbox['w'] as num).toInt(),
      bboxH: (bbox['h'] as num).toInt(),
      cropX: cropX,
      cropY: cropY,
      cropWidth: cropWidth,
      cropHeight: cropHeight,
    );
  }

  bool contains(String id) => _assets.containsKey(id);

  /// Every sprite id in the pack.
  Iterable<String> get ids => _assets.keys;

  /// The decoded, opaque-bbox crop of one direction at its native size (cached), or null for an unknown id.
  /// A missing direction falls back to the front.
  TownPixels? native(
    String id, [
    TownSpriteFacing facing = TownSpriteFacing.front,
  ]) {
    final asset = _assets[id];
    if (asset == null) return null;
    final dir =
        asset.directions[facing] ?? asset.directions[TownSpriteFacing.front]!;
    final usedFacing = asset.directions.containsKey(facing)
        ? facing
        : TownSpriteFacing.front;
    return _cells.putIfAbsent('$id|${usedFacing.id}', () {
      final cell = _decodeCell(asset, dir);
      final cw = asset.cellWidth, ch = asset.cellHeight;
      var x0 = cw, y0 = ch, x1 = -1, y1 = -1;
      for (var y = 0; y < ch; y++) {
        for (var x = 0; x < cw; x++) {
          final i = y * cw + x;
          final c = cell[i];
          final alpha = (c >>> 24) & 0xFF;
          if (asset.isSmooth) {
            if (alpha == 0) continue;
          } else {
            if (alpha < 128) {
              cell[i] = 0;
              continue;
            }
            cell[i] = c | 0xFF000000;
          }
          if (x < x0) x0 = x;
          if (x > x1) x1 = x;
          if (y < y0) y0 = y;
          if (y > y1) y1 = y;
        }
      }
      if (x1 < x0) return TownPixels(1, 1, Uint32List(1));
      final w = x1 - x0 + 1, h = y1 - y0 + 1;
      final out = Uint32List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          out[y * w + x] = cell[(y0 + y) * cw + x0 + x];
        }
      }
      return TownPixels(w, h, out);
    });
  }

  /// The native opaque size of one direction, or null for an unknown id.
  ({int w, int h})? nativeSize(
    String id, [
    TownSpriteFacing facing = TownSpriteFacing.front,
  ]) {
    final n = native(id, facing);
    return n == null ? null : (w: n.w, h: n.h);
  }

  /// The opaque-bbox crop scaled so the bbox is [height] tall (or [width] wide), bottom-centre anchored: the sprite's
  /// bottom row is the ground and its middle column is the anchor. With neither, the native size. Cached by key.
  Sprite? sprite(
    String id, {
    TownSpriteFacing facing = TownSpriteFacing.front,
    int? height,
    int? width,
  }) {
    final key = '$id|${facing.id}|${height ?? ''}|${width ?? ''}';
    final hit = _scaled[key];
    if (hit != null) return hit;
    final asset = _assets[id];
    final src = native(id, facing);
    if (asset == null || src == null) return null;
    TownPixels out = src;
    if (height != null || width != null) {
      final f = height != null ? height / src.h : width! / src.w;
      final tw = height != null ? (src.w * f).round() : width!;
      final th = height ?? (src.h * f).round();
      final targetW = tw < 1 ? 1 : tw;
      final targetH = th < 1 ? 1 : th;
      out = asset.isSmooth
          ? TownSpriteScaler.smoothScale(src, targetW, targetH)
          : TownSpriteScaler.scale(src, targetW, targetH);
    }
    final s = Sprite(out.w, out.h, out.px);
    _scaled[key] = s;
    return s;
  }

  Uint32List _decodeCell(TownWorldSpriteAsset a, TownSpriteDirection d) {
    final size = a.cellWidth * a.cellHeight;
    final bin = _bin;
    if (d.offset < 0 || d.length < 0 || d.offset + d.length > bin.length) {
      throw RangeError(
        'Cell slice [${d.offset}..${d.offset + d.length}) out of bounds (${bin.length})',
      );
    }
    if (a.isSmooth) {
      final cropW = d.cropWidth > 0 ? d.cropWidth : a.cellWidth;
      final cropH = d.cropHeight > 0 ? d.cropHeight : a.cellHeight;
      final slice = Uint8List.sublistView(bin, d.offset, d.offset + d.length);
      final decoded = decodeRgbaPng(
        slice,
        expectedWidth: cropW,
        expectedHeight: cropH,
      );
      final cropped = rgbaBytesToAbgr32(decoded.rgba);
      if (d.cropX == 0 &&
          d.cropY == 0 &&
          cropW == a.cellWidth &&
          cropH == a.cellHeight) {
        return cropped;
      }
      final out = Uint32List(size);
      for (var y = 0; y < cropH; y++) {
        final srcRow = y * cropW;
        final dstRow = (d.cropY + y) * a.cellWidth + d.cropX;
        out.setRange(dstRow, dstRow + cropW, cropped, srcRow);
      }
      return out;
    }
    final out = Uint32List(size);
    var pos = 0;
    final end = d.offset + d.length;
    if (a.rgba) {
      if (d.length % 5 != 0) {
        throw FormatException(
          'RGBA RLE slice length ${d.length} at ${d.offset} is not a multiple of 5',
        );
      }
      for (var i = d.offset; i < end; i += 5) {
        final count = bin[i];
        if (count == 0 || pos + count > size) {
          throw FormatException('Invalid RGBA RLE run $count at $pos ($size)');
        }
        final v =
            ((bin[i + 4] << 24) |
                (bin[i + 3] << 16) |
                (bin[i + 2] << 8) |
                bin[i + 1]) &
            0xFFFFFFFF;
        out.fillRange(pos, pos + count, v);
        pos += count;
      }
    } else {
      if (d.length.isOdd) {
        throw FormatException(
          'Odd RLE slice length ${d.length} at ${d.offset}',
        );
      }
      for (var i = d.offset; i < end; i += 2) {
        final count = bin[i];
        final index = bin[i + 1];
        if (count == 0 || pos + count > size) {
          throw FormatException('Invalid RLE run $count at $pos ($size)');
        }
        if (index >= a.palette.length) {
          throw FormatException(
            'Palette index $index out of range for ${a.id}',
          );
        }
        out.fillRange(pos, pos + count, a.palette[index]);
        pos += count;
      }
    }
    if (pos != size) {
      throw FormatException(
        'RLE slice at ${d.offset} decoded $pos pixels, expected $size',
      );
    }
    return out;
  }
}
