import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The four directions the world sprites are baked in.
enum TownSpriteFacing {
  front('front'),
  right('right'),
  back('back'),
  left('left');

  const TownSpriteFacing(this.id);

  final String id;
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
  });

  final int offset;
  final int length;
  final int bboxX;
  final int bboxY;
  final int bboxW;
  final int bboxH;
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
  });

  final String id;
  final int cellWidth;
  final int cellHeight;

  /// True for the `rgba_rle` encoding, false for `indexed_rle`.
  final bool rgba;
  final Uint32List palette;
  final Map<TownSpriteFacing, TownSpriteDirection> directions;
}

/// Pure-Dart loader and RLE decoder for the packed Meshy world sprites (`town_world_manifest.json` +
/// `town_world_sprites.bin`), with a scaled-sprite cache.
class TownWorldSpritePack {
  TownWorldSpritePack._(this._bin, this._assets);

  static const String _pkgManifestKey =
      'packages/feature_town/assets/town_world_manifest.json';
  static const String _localManifestKey = 'assets/town_world_manifest.json';
  static const String _pkgBinKey =
      'packages/feature_town/assets/town_world_sprites.bin';
  static const String _localBinKey = 'assets/town_world_sprites.bin';

  static Future<TownWorldSpritePack>? _cachedRootPack;
  static TownWorldSpritePack? _loadedRoot;

  /// The root pack when it has already loaded, else null: a screen built after the first load has it at once.
  static TownWorldSpritePack? get loadedOrNull => _loadedRoot;

  final Uint8List _bin;
  final Map<String, TownWorldSpriteAsset> _assets;
  final Map<String, TownPixels> _cells = {};
  final Map<String, Sprite> _scaled = {};

  /// Clears the cached default [rootBundle] pack (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _loadedRoot = null;
  }

  /// Loads and decodes the pack from [bundle] (or [rootBundle], cached after the first load). A load that fails is
  /// not remembered: the next call tries again.
  static Future<TownWorldSpritePack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoad(rootBundle);
    }
    return _loadFromBundle(bundle);
  }

  /// The root-bundle path of [load] with another bundle, so a test can make the first load fail.
  @visibleForTesting
  static Future<TownWorldSpritePack> loadCachedForTest(AssetBundle bundle) =>
      _cachedLoad(bundle);

  static Future<TownWorldSpritePack> _cachedLoad(AssetBundle bundle) {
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

  static Future<TownWorldSpritePack> _loadFromBundle(AssetBundle bundle) async {
    String manifest;
    try {
      manifest = await bundle.loadString(_pkgManifestKey);
    } on Object {
      manifest = await bundle.loadString(_localManifestKey);
    }
    ByteData bin;
    try {
      bin = await bundle.load(_pkgBinKey);
    } on Object {
      bin = await bundle.load(_localBinKey);
    }
    return decode(
      manifest,
      bin.buffer.asUint8List(bin.offsetInBytes, bin.lengthInBytes),
    );
  }

  /// Decodes a pack from the manifest text and the binary bytes. Only the index is read here; cells decode lazily.
  static TownWorldSpritePack decode(String manifestJson, Uint8List binBytes) {
    final root = jsonDecode(manifestJson) as Map<String, dynamic>;
    final raw = root['sprites'] as Map<String, dynamic>;
    if (raw.isEmpty) {
      throw const FormatException('World manifest must define a sprite');
    }
    final assets = <String, TownWorldSpriteAsset>{};
    for (final entry in raw.entries) {
      final j = entry.value as Map<String, dynamic>;
      final encoding = j['encoding'] as String;
      if (encoding != 'indexed_rle' && encoding != 'rgba_rle') {
        throw FormatException('Unknown world sprite encoding "$encoding"');
      }
      final pal = (j['palette'] as List<dynamic>?) ?? const [];
      final palette = Uint32List(pal.length);
      for (var i = 0; i < pal.length; i++) {
        palette[i] = (pal[i] as num).toInt();
      }
      final poses = j['poses'] as Map<String, dynamic>;
      final pose =
          (poses['default'] ?? poses.values.first) as Map<String, dynamic>;
      final dirsJson = pose['directions'] as Map<String, dynamic>;
      final dirs = <TownSpriteFacing, TownSpriteDirection>{};
      for (final f in TownSpriteFacing.values) {
        final list = dirsJson[f.id] as List<dynamic>?;
        if (list == null || list.isEmpty) continue;
        final c = list.first as Map<String, dynamic>;
        final bbox = c['bbox'] as Map<String, dynamic>;
        dirs[f] = TownSpriteDirection(
          offset: (c['offset'] as num).toInt(),
          length: (c['length'] as num).toInt(),
          bboxX: (bbox['x'] as num).toInt(),
          bboxY: (bbox['y'] as num).toInt(),
          bboxW: (bbox['w'] as num).toInt(),
          bboxH: (bbox['h'] as num).toInt(),
        );
      }
      if (dirs[TownSpriteFacing.front] == null) {
        throw FormatException('World sprite ${entry.key} has no front facing');
      }
      assets[entry.key] = TownWorldSpriteAsset(
        id: entry.key,
        cellWidth: (j['cellWidth'] as num).toInt(),
        cellHeight: (j['cellHeight'] as num).toInt(),
        rgba: encoding == 'rgba_rle',
        palette: palette,
        directions: Map.unmodifiable(dirs),
      );
    }
    return TownWorldSpritePack._(binBytes, Map.unmodifiable(assets));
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
      // Alpha is made all-or-nothing, then the cell is cropped to its true opaque bounding box.
      final cw = asset.cellWidth, ch = asset.cellHeight;
      var x0 = cw, y0 = ch, x1 = -1, y1 = -1;
      for (var y = 0; y < ch; y++) {
        for (var x = 0; x < cw; x++) {
          final i = y * cw + x;
          final c = cell[i];
          if (((c >> 24) & 0xFF) < 128) {
            cell[i] = 0;
            continue;
          }
          cell[i] = c | 0xFF000000;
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
    final src = native(id, facing);
    if (src == null) return null;
    TownPixels out = src;
    if (height != null || width != null) {
      final f = height != null ? height / src.h : width! / src.w;
      final tw = height != null ? (src.w * f).round() : width!;
      final th = height ?? (src.h * f).round();
      out = TownSpriteScaler.scale(src, tw < 1 ? 1 : tw, th < 1 ? 1 : th);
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
        'RLE slice [${d.offset}..${d.offset + d.length}) out of bounds (${bin.length})',
      );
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
            (bin[i + 4] << 24) |
            (bin[i + 3] << 16) |
            (bin[i + 2] << 8) |
            bin[i + 1];
        out.fillRange(pos, pos + count, v & 0xFFFFFFFF);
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
