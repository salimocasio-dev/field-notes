import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:feature_town/src/town_png_decoder.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/town_world_smooth_asset_cache.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The four 30°-pitched diagonal viewing corners baked in the unified angled
/// world bundle.
enum TownAngledPropCorner {
  frontRight('front_right'),
  backRight('back_right'),
  backLeft('back_left'),
  frontLeft('front_left');

  const TownAngledPropCorner(this.id);

  final String id;

  /// Resolves the baked prop corner for a prop facing [propFacingYaw] viewed
  /// from a diorama camera at [cameraCornerYaw].
  static TownAngledPropCorner fromWorldYaw({
    required double propFacingYaw,
    required double cameraCornerYaw,
  }) {
    final relYaw = (math.pi / 4) - (propFacingYaw - cameraCornerYaw);
    final q = (((relYaw / (math.pi / 2)).floor()) % 4 + 4) % 4;
    return TownAngledPropCorner.values[q];
  }
}

/// Native cropped texture and its logical draw size and ground anchor.
final class TownAngledPropSprite {
  const TownAngledPropSprite({
    required this.sprite,
    required this.dstW,
    required this.dstH,
    required this.anchorX,
    required this.anchorY,
  });

  final Sprite sprite;
  final int dstW;
  final int dstH;
  final int anchorX;
  final int anchorY;
}

enum _PropCellEncoding { indexedRle, rgbaRle, rgbaPng }

final class _AngledCornerCell {
  const _AngledCornerCell({
    required this.offset,
    required this.length,
    required this.ax,
    required this.ay,
    required this.cropX,
    required this.cropY,
    required this.cropWidth,
    required this.cropHeight,
  });

  final int offset;
  final int length;
  final double ax;
  final double ay;
  final int cropX;
  final int cropY;
  final int cropWidth;
  final int cropHeight;
}

final class _AngledPropAsset {
  const _AngledPropAsset({
    required this.id,
    required this.cellWidth,
    required this.cellHeight,
    required this.encoding,
    required this.palette,
    required this.corners,
  });

  final String id;
  final int cellWidth;
  final int cellHeight;
  final _PropCellEncoding encoding;
  final Uint32List palette;
  final Map<TownAngledPropCorner, _AngledCornerCell> corners;
}

final class _CroppedAngledCell {
  const _CroppedAngledCell({
    required this.sprite,
    required this.ax,
    required this.ay,
  });

  final Sprite sprite;
  final double ax;
  final double ay;
}

/// Pure-Dart loader and decoder for the 4-corner 30°-pitched smooth HD world
/// bundle (`town_world_smooth_angled_manifest.json` +
/// `town_world_smooth_angled_sprites.bin`), also supporting legacy RLE bundles
/// for synthetic unit tests.
class TownAngledPropPack {
  TownAngledPropPack._(this._bin, this._assets);

  static Future<TownAngledPropPack>? _cachedRootPack;
  static TownAngledPropPack? _loadedRoot;

  /// The root pack when it has already loaded, else null.
  static TownAngledPropPack? get loadedOrNull => _loadedRoot;

  final Uint8List _bin;
  final Map<String, _AngledPropAsset> _assets;
  final Map<String, _CroppedAngledCell> _cropped = {};
  final Map<
    (String, TownAngledPropCorner, (double, double)?),
    _CroppedAngledCell
  >
  _native = {};
  final Map<
    ((String, TownAngledPropCorner, (double, double)?), int?, int?),
    TownAngledPropSprite
  >
  _placements = {};

  /// Clears the cached default [rootBundle] pack and shared smooth asset
  /// buffer (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _loadedRoot = null;
    TownWorldSmoothAssetCache.resetCache();
  }

  /// Loads and decodes the pack from [bundle] (or [rootBundle], cached after
  /// the first load). A failed load is not remembered so the next call retries.
  static Future<TownAngledPropPack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoad(rootBundle);
    }
    return _loadFromBundle(bundle, sharedCache: false);
  }

  /// Exercises the cached root-bundle loader against [bundle] in tests.
  @visibleForTesting
  static Future<TownAngledPropPack> loadCachedForTest(AssetBundle bundle) =>
      _cachedLoad(bundle);

  static Future<TownAngledPropPack> _cachedLoad(AssetBundle bundle) {
    final existing = _cachedRootPack;
    if (existing != null) return existing;
    late final Future<TownAngledPropPack> pending;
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

  static Future<TownAngledPropPack> _loadFromBundle(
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

  /// Decodes a pack from manifest JSON text and binary bytes. Only the index is
  /// parsed here; corner cells decode and crop lazily on demand.
  static TownAngledPropPack decode(String manifestJson, Uint8List binBytes) =>
      decodeParsed(jsonDecode(manifestJson) as Map<String, dynamic>, binBytes);

  /// Decodes a pack from an already-parsed manifest map and binary bytes.
  static TownAngledPropPack decodeParsed(
    Map<String, dynamic> root,
    Uint8List binBytes,
  ) {
    final raw = root['sprites'] as Map<String, dynamic>?;
    if (raw == null || raw.isEmpty) {
      throw const FormatException(
        'Angled prop manifest must define at least one sprite',
      );
    }
    final rootEncoding = root['encoding'] as String?;
    final assets = <String, _AngledPropAsset>{};
    for (final entry in raw.entries) {
      final j = entry.value as Map<String, dynamic>;
      final encodingStr = (j['encoding'] as String?) ?? rootEncoding ?? '';
      final encoding = switch (encodingStr) {
        'rgba_png' => _PropCellEncoding.rgbaPng,
        'rgba_rle' => _PropCellEncoding.rgbaRle,
        'indexed_rle' => _PropCellEncoding.indexedRle,
        _ => throw FormatException(
          'Unknown angled prop encoding "$encodingStr"',
        ),
      };
      final pal = (j['palette'] as List<dynamic>?) ?? const [];
      final palette = Uint32List(pal.length);
      for (var i = 0; i < pal.length; i++) {
        palette[i] = (pal[i] as num).toInt() & 0xFFFFFFFF;
      }
      final cellWidth = (j['cellWidth'] as num).toInt();
      final cellHeight = (j['cellHeight'] as num).toInt();
      final defaultAx = (j['ax'] as num?)?.toDouble() ?? 0.0;
      final defaultAy = (j['ay'] as num?)?.toDouble() ?? 0.0;
      final poses = j['poses'] as Map<String, dynamic>;
      final pose =
          (poses['default'] ?? poses.values.first) as Map<String, dynamic>;
      final dirsJson = pose['directions'] as Map<String, dynamic>;
      final corners = <TownAngledPropCorner, _AngledCornerCell>{};
      for (final corner in TownAngledPropCorner.values) {
        final list = dirsJson[corner.id] as List<dynamic>?;
        if (list == null || list.isEmpty) continue;
        final c = list.first as Map<String, dynamic>;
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
            'Invalid angled prop crop ($cropX, $cropY, $cropWidth, $cropHeight) for ${entry.key} (${cellWidth}x$cellHeight)',
          );
        }
        corners[corner] = _AngledCornerCell(
          offset: (c['offset'] as num).toInt(),
          length: (c['length'] as num).toInt(),
          ax: (c['ax'] as num?)?.toDouble() ?? defaultAx,
          ay: (c['ay'] as num?)?.toDouble() ?? defaultAy,
          cropX: cropX,
          cropY: cropY,
          cropWidth: cropWidth,
          cropHeight: cropHeight,
        );
      }
      if (corners.isEmpty) {
        throw FormatException(
          'Angled prop ${entry.key} has no corner directions',
        );
      }
      assets[entry.key] = _AngledPropAsset(
        id: entry.key,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        encoding: encoding,
        palette: palette,
        corners: Map.unmodifiable(corners),
      );
    }
    return TownAngledPropPack._(binBytes, Map.unmodifiable(assets));
  }

  /// Whether [id] exists in this pack.
  bool contains(String id) => _assets.containsKey(id);

  /// Every sprite ID in this pack.
  Iterable<String> get ids => _assets.keys;

  /// Number of sprite assets in this pack.
  int get length => _assets.length;

  _CroppedAngledCell? _croppedCell(String id, TownAngledPropCorner corner) {
    final asset = _assets[id];
    if (asset == null) return null;
    final usedCorner = asset.corners.containsKey(corner)
        ? corner
        : (asset.corners.containsKey(TownAngledPropCorner.frontRight)
              ? TownAngledPropCorner.frontRight
              : asset.corners.keys.first);
    final cell = asset.corners[usedCorner]!;
    return _cropped.putIfAbsent('$id|${usedCorner.id}', () {
      final raw = _decodeCell(asset, cell);
      final cw = asset.cellWidth;
      final ch = asset.cellHeight;
      var x0 = cw;
      var y0 = ch;
      var x1 = -1;
      var y1 = -1;
      for (var y = 0; y < ch; y++) {
        final row = y * cw;
        for (var x = 0; x < cw; x++) {
          final c = raw[row + x];
          if (((c >>> 24) & 0xFF) == 0) continue;
          if (x < x0) x0 = x;
          if (x > x1) x1 = x;
          if (y < y0) y0 = y;
          if (y > y1) y1 = y;
        }
      }
      if (x1 < x0) {
        return _CroppedAngledCell(
          sprite: Sprite(1, 1, Uint32List(1)),
          ax: 0.0,
          ay: 0.0,
        );
      }
      final w = x1 - x0 + 1;
      final h = y1 - y0 + 1;
      final out = Uint32List(w * h);
      for (var y = 0; y < h; y++) {
        final srcRow = (y0 + y) * cw + x0;
        final dstRow = y * w;
        for (var x = 0; x < w; x++) {
          out[dstRow + x] = raw[srcRow + x];
        }
      }
      return _CroppedAngledCell(
        sprite: Sprite(w, h, out),
        ax: cell.ax - x0,
        ay: cell.ay - y0,
      );
    });
  }

  /// Returns the native texture and logical placement for [id] at [corner].
  ///
  /// When [xSlice] is provided (e.g., to extract one utensil from
  /// `prop_cutlery`), horizontal slice bounds are mirrored on `backRight` /
  /// `backLeft` corners, trimmed to the slice's non-transparent bounding box,
  /// and assigned local base anchor `(subW * 0.5, subH * 0.86)`.
  TownAngledPropSprite? sprite(
    String id, {
    required TownAngledPropCorner corner,
    int? height,
    int? width,
    (double, double)? xSlice,
  }) {
    final nativeKey = (id, corner, xSlice);
    final key = (nativeKey, height, width);
    final hit = _placements[key];
    if (hit != null) return hit;

    final cropped = _croppedCell(id, corner);
    if (cropped == null) return null;
    final native = _native.putIfAbsent(
      nativeKey,
      () => xSlice == null ? cropped : _slice(cropped, corner, xSlice),
    );
    final src = native.sprite;
    final int tw;
    final int th;
    if (height != null && width != null) {
      tw = math.max(1, width);
      th = math.max(1, height);
    } else if (height != null) {
      th = math.max(1, height);
      tw = math.max(1, (src.w * th / src.h).round());
    } else if (width != null) {
      tw = math.max(1, width);
      th = math.max(1, (src.h * tw / src.w).round());
    } else {
      tw = src.w;
      th = src.h;
    }

    final anchorX = (native.ax * tw / src.w).round().clamp(0, tw - 1);
    final anchorY = (native.ay * th / src.h).round().clamp(0, th - 1);
    final result = TownAngledPropSprite(
      sprite: src,
      dstW: tw,
      dstH: th,
      anchorX: anchorX,
      anchorY: anchorY,
    );
    _placements[key] = result;
    return result;
  }

  static _CroppedAngledCell _slice(
    _CroppedAngledCell cropped,
    TownAngledPropCorner corner,
    (double, double) xSlice,
  ) {
    final src = cropped.sprite;
    final (s0, s1) =
        (corner == TownAngledPropCorner.backRight ||
            corner == TownAngledPropCorner.backLeft)
        ? (1.0 - xSlice.$2, 1.0 - xSlice.$1)
        : xSlice;
    final bands = <({int x0, int x1})>[];
    var inBand = false;
    var bandStart = 0;
    for (var x = 0; x < src.w; x++) {
      var colNonEmpty = false;
      for (var y = 0; y < src.h; y++) {
        if (((src.px[y * src.w + x] >>> 24) & 0xFF) > 0) {
          colNonEmpty = true;
          break;
        }
      }
      if (colNonEmpty && !inBand) {
        inBand = true;
        bandStart = x;
      } else if (!colNonEmpty && inBand) {
        inBand = false;
        bands.add((x0: bandStart, x1: x));
      }
    }
    if (inBand) {
      bands.add((x0: bandStart, x1: src.w));
    }

    ({int x0, int x1})? pickedBand;
    if (bands.length > 1) {
      final targetMid = (s0 + s1) * 0.5;
      var bestDist = double.infinity;
      for (final b in bands) {
        final mid = (b.x0 + b.x1) * 0.5 / src.w;
        if (mid >= s0 && mid <= s1) {
          final dist = (mid - targetMid).abs();
          if (dist < bestDist) {
            bestDist = dist;
            pickedBand = b;
          }
        }
      }
    }

    final sliceX0 = pickedBand?.x0 ?? (s0 * src.w).floor().clamp(0, src.w - 1);
    final sliceX1 =
        pickedBand?.x1 ?? (s1 * src.w).ceil().clamp(sliceX0 + 1, src.w);
    var sx0 = src.w;
    var sy0 = src.h;
    var sx1 = -1;
    var sy1 = -1;
    for (var y = 0; y < src.h; y++) {
      final row = y * src.w;
      for (var x = sliceX0; x < sliceX1; x++) {
        if (((src.px[row + x] >>> 24) & 0xFF) == 0) continue;
        if (x < sx0) sx0 = x;
        if (x > sx1) sx1 = x;
        if (y < sy0) sy0 = y;
        if (y > sy1) sy1 = y;
      }
    }
    if (sx1 >= sx0) {
      final subW = sx1 - sx0 + 1;
      final subH = sy1 - sy0 + 1;
      final subPx = Uint32List(subW * subH);
      for (var y = 0; y < subH; y++) {
        final srcRow = (sy0 + y) * src.w + sx0;
        final dstRow = y * subW;
        for (var x = 0; x < subW; x++) {
          subPx[dstRow + x] = src.px[srcRow + x];
        }
      }
      return _CroppedAngledCell(
        sprite: Sprite(subW, subH, subPx),
        ax: subW * 0.5,
        ay: subH * 0.86,
      );
    }
    return cropped;
  }

  Uint32List _decodeCell(_AngledPropAsset a, _AngledCornerCell c) {
    final size = a.cellWidth * a.cellHeight;
    final bin = _bin;
    if (c.offset < 0 || c.length < 0 || c.offset + c.length > bin.length) {
      throw RangeError(
        'Cell slice [${c.offset}..${c.offset + c.length}) out of bounds (${bin.length})',
      );
    }
    if (a.encoding == _PropCellEncoding.rgbaPng) {
      final slice = Uint8List.sublistView(bin, c.offset, c.offset + c.length);
      final decoded = decodeRgbaPng(
        slice,
        expectedWidth: c.cropWidth,
        expectedHeight: c.cropHeight,
      );
      final cropped = rgbaBytesToAbgr32(decoded.rgba);
      if (c.cropX == 0 &&
          c.cropY == 0 &&
          c.cropWidth == a.cellWidth &&
          c.cropHeight == a.cellHeight) {
        return cropped;
      }
      final out = Uint32List(size);
      for (var y = 0; y < c.cropHeight; y++) {
        final srcRow = y * c.cropWidth;
        final dstRow = (c.cropY + y) * a.cellWidth + c.cropX;
        out.setRange(dstRow, dstRow + c.cropWidth, cropped, srcRow);
      }
      return out;
    }

    final out = Uint32List(size);
    var pos = 0;
    final end = c.offset + c.length;
    if (a.encoding == _PropCellEncoding.rgbaRle) {
      if (c.length % 5 != 0) {
        throw FormatException(
          'RGBA RLE slice length ${c.length} at ${c.offset} is not a multiple of 5',
        );
      }
      for (var i = c.offset; i < end; i += 5) {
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
      if (c.length.isOdd) {
        throw FormatException(
          'Odd RLE slice length ${c.length} at ${c.offset}',
        );
      }
      for (var i = c.offset; i < end; i += 2) {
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
        'RLE slice at ${c.offset} decoded $pos pixels, expected $size',
      );
    }
    return out;
  }
}
