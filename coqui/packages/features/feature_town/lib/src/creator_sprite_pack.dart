import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/town_png_decoder.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

final Uint8List _emptyBytes = Uint8List(0);
final Uint32List _emptyPixels = Uint32List(0);

final class _SmoothCellCache {
  _SmoothCellCache({
    required this.bin,
    required this.colorOffset,
    required this.colorLength,
    required this.maskOffset,
    required this.maskLength,
    required this.width,
    required this.height,
    this.cropX = 0,
    this.cropY = 0,
    int? cropWidth,
    int? cropHeight,
  }) : cropWidth = cropWidth ?? width,
       cropHeight = cropHeight ?? height;

  final Uint8List bin;
  final int colorOffset;
  final int colorLength;
  final int maskOffset;
  final int maskLength;
  final int width;
  final int height;
  final int cropX;
  final int cropY;
  final int cropWidth;
  final int cropHeight;

  Uint32List? _colorPixels;
  Uint8List? _maskRgba;

  bool get _isCropped =>
      cropX != 0 || cropY != 0 || cropWidth != width || cropHeight != height;

  Uint32List get colorPixels {
    final cached = _colorPixels;
    if (cached != null) return cached;
    final slice = Uint8List.sublistView(
      bin,
      colorOffset,
      colorOffset + colorLength,
    );
    final decoded = decodeRgbaPng(
      slice,
      expectedWidth: cropWidth,
      expectedHeight: cropHeight,
    );
    final cropped = rgbaBytesToAbgr32(decoded.rgba);
    if (!_isCropped) {
      return _colorPixels = cropped;
    }
    final out = Uint32List(width * height);
    for (var y = 0; y < cropHeight; y++) {
      final srcRow = y * cropWidth;
      final dstRow = (cropY + y) * width + cropX;
      out.setRange(dstRow, dstRow + cropWidth, cropped, srcRow);
    }
    return _colorPixels = out;
  }

  Uint8List get maskRgba {
    final cached = _maskRgba;
    if (cached != null) return cached;
    final slice = Uint8List.sublistView(
      bin,
      maskOffset,
      maskOffset + maskLength,
    );
    final decoded = decodeRgbaPng(
      slice,
      expectedWidth: cropWidth,
      expectedHeight: cropHeight,
    );
    if (!_isCropped) {
      return _maskRgba = decoded.rgba;
    }
    final out = Uint8List(width * height * 4);
    for (var i = 3; i < out.length; i += 4) {
      out[i] = 255;
    }
    final srcRowBytes = cropWidth * 4;
    final dstRowBytes = width * 4;
    final dstXBytes = cropX * 4;
    for (var y = 0; y < cropHeight; y++) {
      final srcRow = y * srcRowBytes;
      final dstRow = (cropY + y) * dstRowBytes + dstXBytes;
      out.setRange(dstRow, dstRow + srcRowBytes, decoded.rgba, srcRow);
    }
    return _maskRgba = out;
  }
}

/// One sprite cell with head/hand anchor metadata.
///
/// Legacy v1 packs store palette [indices]; v2 smooth packs lazily decode and
/// cache [smoothColorPixels] (`0xAABBGGRR`) and [smoothMaskRgba]
/// (`band_light_rgba8`) on first read.
final class CreatorSpriteCell {
  const CreatorSpriteCell({
    required this.indices,
    required this.headX,
    required this.headY,
    required this.headRadiusPx,
    this.handX,
    this.handY,
  }) : _smooth = null;

  CreatorSpriteCell.smooth({
    required Uint8List bin,
    required int offset,
    required int length,
    required int maskOffset,
    required int maskLength,
    required int width,
    required int height,
    int cropX = 0,
    int cropY = 0,
    int? cropWidth,
    int? cropHeight,
    required this.headX,
    required this.headY,
    required this.headRadiusPx,
    this.handX,
    this.handY,
  }) : indices = _emptyBytes,
       _smooth = _SmoothCellCache(
         bin: bin,
         colorOffset: offset,
         colorLength: length,
         maskOffset: maskOffset,
         maskLength: maskLength,
         width: width,
         height: height,
         cropX: cropX,
         cropY: cropY,
         cropWidth: cropWidth,
         cropHeight: cropHeight,
       );

  final Uint8List indices;
  final _SmoothCellCache? _smooth;
  final double headX;
  final double headY;
  final double headRadiusPx;

  /// The right hand of this body frame, or null (gear cells, and bodies of a
  /// pack made before hands were packed: hand gear is then not drawn).
  final double? handX;
  final double? handY;

  bool get isSmooth => _smooth != null;

  /// Decoded `0xAABBGGRR` pixels for v2 smooth cells (lazily decoded).
  Uint32List get smoothColorPixels => _smooth?.colorPixels ?? _emptyPixels;

  /// Decoded `band_light_rgba8` mask bytes for v2 smooth cells (lazily decoded).
  Uint8List get smoothMaskRgba => _smooth?.maskRgba ?? _emptyBytes;
}

/// Decoded frames, cadence, and palette for one body asset.
final class CreatorBodyAsset {
  const CreatorBodyAsset({
    required this.id,
    required this.palette,
    required this.idleFps,
    required this.walkFps,
    required this.idleFrames,
    required this.walkFrames,
    this.idleFrames8,
    this.walkFrames8,
    double? idleFrameDurationMs,
    double? walkFrameDurationMs,
  }) : _idleFrameDurationMs = idleFrameDurationMs ?? 0.0,
       _walkFrameDurationMs = walkFrameDurationMs ?? 0.0;

  final String id;
  final Uint32List palette;
  final int idleFps;
  final int walkFps;
  final double _idleFrameDurationMs;
  final double _walkFrameDurationMs;
  final Map<CreatorDirection, List<CreatorSpriteCell>> idleFrames;
  final Map<CreatorDirection, List<CreatorSpriteCell>> walkFrames;
  final Map<CharacterDirection8, List<CreatorSpriteCell>>? idleFrames8;
  final Map<CharacterDirection8, List<CreatorSpriteCell>>? walkFrames8;

  double get idleFrameDurationMs => _idleFrameDurationMs > 0
      ? _idleFrameDurationMs
      : (idleFps > 0 ? 1000.0 / idleFps : 250.0);

  double get walkFrameDurationMs => _walkFrameDurationMs > 0
      ? _walkFrameDurationMs
      : (walkFps > 0 ? 1000.0 / walkFps : 100.0);

  double frameDurationMsFor(CreatorPose pose) =>
      pose == CreatorPose.walk ? walkFrameDurationMs : idleFrameDurationMs;

  int frameCountFor(CreatorPose pose) {
    final map8 = pose == CreatorPose.walk ? walkFrames8 : idleFrames8;
    if (map8 != null && map8.isNotEmpty) {
      for (final list in map8.values) {
        if (list.isNotEmpty) return list.length;
      }
    }
    final map4 = pose == CreatorPose.walk ? walkFrames : idleFrames;
    if (map4.isNotEmpty) {
      for (final list in map4.values) {
        if (list.isNotEmpty) return list.length;
      }
    }
    return pose == CreatorPose.walk ? 6 : 2;
  }

  List<CreatorSpriteCell> framesFor(
    CreatorPose pose,
    CreatorDirection direction,
  ) =>
      (pose == CreatorPose.walk ? walkFrames : idleFrames)[direction] ??
      const [];

  List<CreatorSpriteCell> framesFor8(
    CreatorPose pose,
    CharacterDirection8 direction,
  ) {
    final map8 = pose == CreatorPose.walk ? walkFrames8 : idleFrames8;
    final exact = map8?[direction];
    if (exact != null && exact.isNotEmpty) return exact;
    return framesFor(pose, direction.toCardinal());
  }
}

/// One direction's split back/front hair cells and head anchor.
final class CreatorHairDirectionData {
  const CreatorHairDirectionData({
    required this.back,
    required this.front,
    required this.headX,
    required this.headY,
    required this.headRadiusPx,
  }) : _backSmooth = null,
       _frontSmooth = null;

  CreatorHairDirectionData.smooth({
    required Uint8List bin,
    required int backOffset,
    required int backLength,
    required int backMaskOffset,
    required int backMaskLength,
    required int frontOffset,
    required int frontLength,
    required int frontMaskOffset,
    required int frontMaskLength,
    required int width,
    required int height,
    int? backWidth,
    int? backHeight,
    int backCropX = 0,
    int backCropY = 0,
    int? backCropWidth,
    int? backCropHeight,
    int? frontWidth,
    int? frontHeight,
    int frontCropX = 0,
    int frontCropY = 0,
    int? frontCropWidth,
    int? frontCropHeight,
    required this.headX,
    required this.headY,
    required this.headRadiusPx,
  }) : back = _emptyBytes,
       front = _emptyBytes,
       _backSmooth = _SmoothCellCache(
         bin: bin,
         colorOffset: backOffset,
         colorLength: backLength,
         maskOffset: backMaskOffset,
         maskLength: backMaskLength,
         width: backWidth ?? width,
         height: backHeight ?? height,
         cropX: backCropX,
         cropY: backCropY,
         cropWidth: backCropWidth,
         cropHeight: backCropHeight,
       ),
       _frontSmooth = _SmoothCellCache(
         bin: bin,
         colorOffset: frontOffset,
         colorLength: frontLength,
         maskOffset: frontMaskOffset,
         maskLength: frontMaskLength,
         width: frontWidth ?? width,
         height: frontHeight ?? height,
         cropX: frontCropX,
         cropY: frontCropY,
         cropWidth: frontCropWidth,
         cropHeight: frontCropHeight,
       );

  final Uint8List back;
  final Uint8List front;
  final _SmoothCellCache? _backSmooth;
  final _SmoothCellCache? _frontSmooth;
  final double headX;
  final double headY;
  final double headRadiusPx;

  bool get isSmooth => _backSmooth != null && _frontSmooth != null;

  Uint32List get smoothBackColorPixels =>
      _backSmooth?.colorPixels ?? _emptyPixels;
  Uint8List get smoothBackMaskRgba => _backSmooth?.maskRgba ?? _emptyBytes;
  Uint32List get smoothFrontColorPixels =>
      _frontSmooth?.colorPixels ?? _emptyPixels;
  Uint8List get smoothFrontMaskRgba => _frontSmooth?.maskRgba ?? _emptyBytes;
}

/// Decoded hair asset across supported directions.
final class CreatorHairAsset {
  const CreatorHairAsset({
    required this.id,
    required this.palette,
    required this.directions,
    this.directions8,
  });

  final String id;
  final Uint32List palette;
  final Map<CreatorDirection, CreatorHairDirectionData> directions;
  final Map<CharacterDirection8, CreatorHairDirectionData>? directions8;

  CreatorHairDirectionData? forDirection(CreatorDirection direction) =>
      directions[direction];

  CreatorHairDirectionData? forDirection8(CharacterDirection8 direction) =>
      directions8?[direction] ?? directions[direction.toCardinal()];
}

/// Mount point type for starter gear overlays.
enum CreatorGearMount { head, face, hat, hand, backpack }

/// Decoded starter gear asset across supported directions.
final class CreatorGearAsset {
  const CreatorGearAsset({
    required this.id,
    required this.mount,
    required this.palette,
    required this.directions,
    this.directions8,
  });

  final String id;
  final CreatorGearMount mount;
  final Uint32List palette;
  final Map<CreatorDirection, CreatorSpriteCell> directions;
  final Map<CharacterDirection8, CreatorSpriteCell>? directions8;

  CreatorSpriteCell? forDirection(CreatorDirection direction) =>
      directions[direction];

  CreatorSpriteCell? forDirection8(CharacterDirection8 direction) =>
      directions8?[direction] ?? directions[direction.toCardinal()];
}

/// Shared walk/idle frame index cadence for room visuals, NPC poses, and
/// `RoomFrameRenderer` idle-tick gating.
abstract final class CreatorAnimationTiming {
  static int walkFrameCount(CreatorSpritePack? pack, {String? bodyId}) {
    final body = _resolveBody(pack, bodyId);
    final count = body?.frameCountFor(CreatorPose.walk) ?? 6;
    return count > 0 ? count : 6;
  }

  static int idleFrameCount(CreatorSpritePack? pack, {String? bodyId}) {
    final body = _resolveBody(pack, bodyId);
    final count = body?.frameCountFor(CreatorPose.idle) ?? 2;
    return count > 0 ? count : 2;
  }

  static int playerFrameIndex(
    CreatorSpritePack? pack, {
    required CreatorPose pose,
    required int animTick,
    String? bodyId,
  }) {
    if (pose == CreatorPose.walk) {
      final count = walkFrameCount(pack, bodyId: bodyId);
      return count >= 8 ? animTick % count : (animTick ~/ 2) % count;
    }
    final count = idleFrameCount(pack, bodyId: bodyId);
    return (animTick ~/ 3) % count;
  }

  static int npcFrameIndex(
    CreatorSpritePack? pack, {
    required bool walking,
    required int animTick,
    String? bodyId,
  }) {
    if (walking) {
      final count = walkFrameCount(pack, bodyId: bodyId);
      return count >= 8 ? animTick % count : (animTick ~/ 2) % count;
    }
    final count = idleFrameCount(pack, bodyId: bodyId);
    return count >= 4 ? (animTick ~/ 4) % count : (animTick ~/ 5) % count;
  }

  static CreatorBodyAsset? _resolveBody(
    CreatorSpritePack? pack,
    String? bodyId,
  ) {
    if (pack == null || pack.bodies.isEmpty) return null;
    if (bodyId != null) {
      final match = pack.bodies[bodyId];
      if (match != null) return match;
    }
    return pack.bodies.values.first;
  }
}

/// Pure-Dart loader and decoder for the unified 8-direction 30°-pitched v2
/// smooth HD Character Creator bundle (`creator_smooth_angled_manifest.json` +
/// `creator_smooth_angled_sprites.bin`), also supporting legacy v1 RLE packs
/// for synthetic unit tests.
class CreatorSpritePack {
  CreatorSpritePack._({
    required this.cellWidth,
    required this.cellHeight,
    required this.isSmooth,
    required this.supportedDirections,
    required this.cameraPitchDegrees,
    required this.bodies,
    required this.hairs,
    required this.gears,
  });

  static const String _pkgManifestKey =
      'packages/feature_town/assets/creator_smooth_angled_manifest.json';
  static const String _localManifestKey =
      'assets/creator_smooth_angled_manifest.json';
  static const String _pkgBinKey =
      'packages/feature_town/assets/creator_smooth_angled_sprites.bin';
  static const String _localBinKey = 'assets/creator_smooth_angled_sprites.bin';

  static Future<CreatorSpritePack>? _cachedRootPack;
  static CreatorSpritePack? _loadedPack;

  final int cellWidth;
  final int cellHeight;
  final bool isSmooth;
  final List<CharacterDirection8> supportedDirections;
  final double cameraPitchDegrees;
  final Map<String, CreatorBodyAsset> bodies;
  final Map<String, CreatorHairAsset> hairs;
  final Map<String, CreatorGearAsset> gears;

  bool get isAngled =>
      cameraPitchDegrees > 0 || supportedDirections.length == 8;

  /// The pack when it has already loaded from [rootBundle], else null.
  static CreatorSpritePack? get loadedOrNull => _loadedPack;

  /// Alias for [loadedOrNull] since the unified smooth pack is 8-direction angled.
  static CreatorSpritePack? get loadedAngledOrNull => _loadedPack;

  /// Clears the cached default [rootBundle] pack (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _loadedPack = null;
  }

  /// Loads and decodes the unified Character Creator sprite pack from [bundle]
  /// (or [rootBundle] when omitted, cached after first load).
  static Future<CreatorSpritePack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoad(rootBundle);
    }
    return _loadFromBundle(bundle);
  }

  /// Alias for [load]; both point to the single unified smooth angled pack.
  static Future<CreatorSpritePack> loadAngled({AssetBundle? bundle}) =>
      load(bundle: bundle);

  /// Exercises the cached root-bundle loader against [bundle] in tests.
  @visibleForTesting
  static Future<CreatorSpritePack> loadCachedForTest(AssetBundle bundle) =>
      _cachedLoad(bundle);

  /// Exercises the cached root-bundle loader against [bundle] in tests.
  @visibleForTesting
  static Future<CreatorSpritePack> loadAngledCachedForTest(
    AssetBundle bundle,
  ) => _cachedLoad(bundle);

  static Future<CreatorSpritePack> _cachedLoad(AssetBundle bundle) {
    return _cachedRootPack ??= _loadFromBundle(bundle).then(
      (pack) {
        _loadedPack = pack;
        return pack;
      },
      onError: (Object err, StackTrace st) {
        _cachedRootPack = null;
        Error.throwWithStackTrace(err, st);
      },
    );
  }

  static Future<CreatorSpritePack> _loadFromBundle(AssetBundle bundle) async {
    final manifestFuture = _loadStringWithFallback(
      bundle,
      _pkgManifestKey,
      _localManifestKey,
    );
    final binFuture = _loadBytesWithFallback(bundle, _pkgBinKey, _localBinKey);
    await Future.wait<Object>([manifestFuture, binFuture]);
    final manifestStr = await manifestFuture;
    final binData = await binFuture;
    final binBytes = binData.buffer.asUint8List(
      binData.offsetInBytes,
      binData.lengthInBytes,
    );
    return decode(manifestStr, binBytes);
  }

  static Future<String> _loadStringWithFallback(
    AssetBundle bundle,
    String primaryKey,
    String fallbackKey,
  ) async {
    try {
      return await bundle.loadString(primaryKey);
    } on Object {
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

  /// Decodes a pack from raw JSON manifest text and binary bytes.
  ///
  /// Supports v2 `rgba_png` + `band_light_rgba8` packs (cells decode lazily on
  /// first pixel/mask read) as well as legacy v1 indexed RLE packs.
  static CreatorSpritePack decode(String manifestJson, Uint8List binBytes) {
    final root = jsonDecode(manifestJson) as Map<String, dynamic>;
    final version = (root['version'] as num?)?.toInt() ?? 1;
    final encoding = root['encoding'] as String?;
    final maskEncoding = root['maskEncoding'] as String?;
    final isSmooth = version == 2 && encoding == 'rgba_png';
    if (version == 2) {
      if (encoding != 'rgba_png' || maskEncoding != 'band_light_rgba8') {
        throw FormatException(
          'Unsupported v2 creator encoding "$encoding" / "$maskEncoding"',
        );
      }
    } else if (version != 1) {
      throw FormatException('Unsupported creator manifest version $version');
    }

    final cellW = (root['cellWidth'] as num).toInt();
    final cellH = (root['cellHeight'] as num).toInt();
    final cellSize = cellW * cellH;

    final rawDirections = root['directions'] as List<dynamic>?;
    final supportedDirections = rawDirections == null
        ? const [
            CharacterDirection8.front,
            CharacterDirection8.right,
            CharacterDirection8.back,
            CharacterDirection8.left,
          ]
        : List<CharacterDirection8>.unmodifiable([
            for (final d in rawDirections)
              CharacterDirection8.byId(d as String) ??
                  (throw FormatException('Unknown direction id "$d"')),
          ]);
    if (supportedDirections.isEmpty) {
      throw const FormatException(
        'Creator manifest directions must not be empty',
      );
    }
    final cameraPitchDegrees =
        (root['cameraPitchDegrees'] as num?)?.toDouble() ?? 0.0;

    final rawBodies = root['bodies'] as Map<String, dynamic>;
    if (rawBodies.isEmpty) {
      throw const FormatException(
        'Creator manifest must define at least one body',
      );
    }
    final bodies = <String, CreatorBodyAsset>{};
    for (final entry in rawBodies.entries) {
      final bJson = entry.value as Map<String, dynamic>;
      final palette = isSmooth
          ? _emptyPixels
          : _decodePalette(bJson['palette'] as List<dynamic>);
      final poses = bJson['poses'] as Map<String, dynamic>;
      final idleJson = poses['idle'] as Map<String, dynamic>;
      final walkJson = poses['walk'] as Map<String, dynamic>;

      final idle8 = _decodeBodyPose8(
        idleJson,
        binBytes,
        cellW,
        cellH,
        cellSize,
        supportedDirections,
        isSmooth: isSmooth,
      );
      final walk8 = _decodeBodyPose8(
        walkJson,
        binBytes,
        cellW,
        cellH,
        cellSize,
        supportedDirections,
        isSmooth: isSmooth,
      );

      final idleFpsNum = (idleJson['fps'] as num).toDouble();
      final walkFpsNum = (walkJson['fps'] as num).toDouble();

      final idleDurationMs =
          (idleJson['frameDurationMs'] as num?)?.toDouble() ??
          (idleFpsNum > 0 ? 1000.0 / idleFpsNum : 250.0);
      final walkDurationMs =
          (walkJson['frameDurationMs'] as num?)?.toDouble() ??
          (walkFpsNum > 0 ? 1000.0 / walkFpsNum : 100.0);

      bodies[entry.key] = CreatorBodyAsset(
        id: entry.key,
        palette: palette,
        idleFps: idleFpsNum.round().clamp(1, 120),
        walkFps: walkFpsNum.round().clamp(1, 120),
        idleFrameDurationMs: idleDurationMs,
        walkFrameDurationMs: walkDurationMs,
        idleFrames: _cardinalMapFrom8(idle8),
        walkFrames: _cardinalMapFrom8(walk8),
        idleFrames8: idle8,
        walkFrames8: walk8,
      );
    }

    final rawHairs = root['hairs'] as Map<String, dynamic>;
    final hairs = <String, CreatorHairAsset>{};
    for (final entry in rawHairs.entries) {
      final hJson = entry.value as Map<String, dynamic>;
      final palette = isSmooth
          ? _emptyPixels
          : _decodePalette(hJson['palette'] as List<dynamic>);
      final dirsJson = hJson['directions'] as Map<String, dynamic>;
      final dirs8 = <CharacterDirection8, CreatorHairDirectionData>{};
      for (final dir in supportedDirections) {
        final dJson = dirsJson[dir.id] as Map<String, dynamic>;
        final backRef = dJson['back'] as Map<String, dynamic>;
        final frontRef = dJson['front'] as Map<String, dynamic>;
        if (isSmooth) {
          final backOffset = (backRef['offset'] as num).toInt();
          final backLength = (backRef['length'] as num).toInt();
          final backMaskOffset = (backRef['maskOffset'] as num).toInt();
          final backMaskLength = (backRef['maskLength'] as num).toInt();
          final frontOffset = (frontRef['offset'] as num).toInt();
          final frontLength = (frontRef['length'] as num).toInt();
          final frontMaskOffset = (frontRef['maskOffset'] as num).toInt();
          final frontMaskLength = (frontRef['maskLength'] as num).toInt();
          final backWidth = (backRef['width'] as num?)?.toInt() ?? cellW;
          final backHeight = (backRef['height'] as num?)?.toInt() ?? cellH;
          final frontWidth = (frontRef['width'] as num?)?.toInt() ?? cellW;
          final frontHeight = (frontRef['height'] as num?)?.toInt() ?? cellH;
          final backCrop = _parseCrop(backRef, backWidth, backHeight);
          final frontCrop = _parseCrop(frontRef, frontWidth, frontHeight);
          _validateSlice(binBytes.length, backOffset, backLength);
          _validateSlice(binBytes.length, backMaskOffset, backMaskLength);
          _validateSlice(binBytes.length, frontOffset, frontLength);
          _validateSlice(binBytes.length, frontMaskOffset, frontMaskLength);
          dirs8[dir] = CreatorHairDirectionData.smooth(
            bin: binBytes,
            backOffset: backOffset,
            backLength: backLength,
            backMaskOffset: backMaskOffset,
            backMaskLength: backMaskLength,
            frontOffset: frontOffset,
            frontLength: frontLength,
            frontMaskOffset: frontMaskOffset,
            frontMaskLength: frontMaskLength,
            width: backWidth,
            height: backHeight,
            backWidth: backWidth,
            backHeight: backHeight,
            backCropX: backCrop.cropX,
            backCropY: backCrop.cropY,
            backCropWidth: backCrop.cropWidth,
            backCropHeight: backCrop.cropHeight,
            frontWidth: frontWidth,
            frontHeight: frontHeight,
            frontCropX: frontCrop.cropX,
            frontCropY: frontCrop.cropY,
            frontCropWidth: frontCrop.cropWidth,
            frontCropHeight: frontCrop.cropHeight,
            headX: (dJson['headX'] as num).toDouble(),
            headY: (dJson['headY'] as num).toDouble(),
            headRadiusPx: (dJson['headRadiusPx'] as num).toDouble(),
          );
        } else {
          dirs8[dir] = CreatorHairDirectionData(
            back: _decodeRle(
              binBytes,
              (backRef['offset'] as num).toInt(),
              (backRef['length'] as num).toInt(),
              cellSize,
            ),
            front: _decodeRle(
              binBytes,
              (frontRef['offset'] as num).toInt(),
              (frontRef['length'] as num).toInt(),
              cellSize,
            ),
            headX: (dJson['headX'] as num).toDouble(),
            headY: (dJson['headY'] as num).toDouble(),
            headRadiusPx: (dJson['headRadiusPx'] as num).toDouble(),
          );
        }
      }
      hairs[entry.key] = CreatorHairAsset(
        id: entry.key,
        palette: palette,
        directions: _cardinalMapFrom8(dirs8),
        directions8: Map.unmodifiable(dirs8),
      );
    }

    final rawGears = root['gears'] as Map<String, dynamic>;
    final gears = <String, CreatorGearAsset>{};
    for (final entry in rawGears.entries) {
      final gJson = entry.value as Map<String, dynamic>;
      final palette = isSmooth
          ? _emptyPixels
          : _decodePalette(gJson['palette'] as List<dynamic>);
      final mount = switch (gJson['mount']) {
        'backpack' => CreatorGearMount.backpack,
        'face' => CreatorGearMount.face,
        'hat' => CreatorGearMount.hat,
        'hand' => CreatorGearMount.hand,
        _ => CreatorGearMount.head,
      };
      final dirsJson = gJson['directions'] as Map<String, dynamic>;
      final dirs8 = <CharacterDirection8, CreatorSpriteCell>{};
      for (final dir in supportedDirections) {
        final dJson = dirsJson[dir.id] as Map<String, dynamic>;
        dirs8[dir] = _decodeCell(
          dJson,
          binBytes,
          cellW,
          cellH,
          cellSize,
          isSmooth: isSmooth,
        );
      }
      gears[entry.key] = CreatorGearAsset(
        id: entry.key,
        mount: mount,
        palette: palette,
        directions: _cardinalMapFrom8(dirs8),
        directions8: Map.unmodifiable(dirs8),
      );
    }

    return CreatorSpritePack._(
      cellWidth: cellW,
      cellHeight: cellH,
      isSmooth: isSmooth,
      supportedDirections: supportedDirections,
      cameraPitchDegrees: cameraPitchDegrees,
      bodies: Map.unmodifiable(bodies),
      hairs: Map.unmodifiable(hairs),
      gears: Map.unmodifiable(gears),
    );
  }

  static ({int cropX, int cropY, int cropWidth, int cropHeight}) _parseCrop(
    Map<String, dynamic> json,
    int width,
    int height,
  ) {
    final cropX = (json['cropX'] as num?)?.toInt() ?? 0;
    final cropY = (json['cropY'] as num?)?.toInt() ?? 0;
    final cropWidth = (json['cropWidth'] as num?)?.toInt() ?? width;
    final cropHeight = (json['cropHeight'] as num?)?.toInt() ?? height;
    if (cropWidth <= 0 ||
        cropHeight <= 0 ||
        cropX < 0 ||
        cropY < 0 ||
        cropX + cropWidth > width ||
        cropY + cropHeight > height) {
      throw FormatException(
        'Invalid creator crop ($cropX, $cropY, $cropWidth, $cropHeight) for cell ${width}x$height',
      );
    }
    return (
      cropX: cropX,
      cropY: cropY,
      cropWidth: cropWidth,
      cropHeight: cropHeight,
    );
  }

  static void _validateSlice(int binLen, int offset, int length) {
    if (offset < 0 || length <= 0 || offset + length > binLen) {
      throw RangeError(
        'PNG slice [$offset..${offset + length}) out of bounds ($binLen)',
      );
    }
  }

  static Map<CreatorDirection, T> _cardinalMapFrom8<T>(
    Map<CharacterDirection8, T> map8,
  ) {
    final out = <CreatorDirection, T>{};
    for (final dir in CreatorDirection.values) {
      final val = map8[CharacterDirection8.fromCardinal(dir)];
      if (val != null) {
        out[dir] = val;
      }
    }
    return Map.unmodifiable(out);
  }

  static Uint32List _decodePalette(List<dynamic> raw) {
    final list = Uint32List(raw.length);
    for (var i = 0; i < raw.length; i++) {
      list[i] = (raw[i] as num).toInt();
    }
    return list;
  }

  static Map<CharacterDirection8, List<CreatorSpriteCell>> _decodeBodyPose8(
    Map<String, dynamic> poseJson,
    Uint8List binBytes,
    int cellW,
    int cellH,
    int cellSize,
    List<CharacterDirection8> directions, {
    required bool isSmooth,
  }) {
    final out = <CharacterDirection8, List<CreatorSpriteCell>>{};
    for (final dir in directions) {
      final list = poseJson[dir.id] as List<dynamic>?;
      if (list == null || list.isEmpty) {
        throw FormatException(
          'Creator manifest body pose is missing frames for direction ${dir.id}',
        );
      }
      out[dir] = List<CreatorSpriteCell>.unmodifiable([
        for (final item in list)
          _decodeCell(
            item as Map<String, dynamic>,
            binBytes,
            cellW,
            cellH,
            cellSize,
            isSmooth: isSmooth,
          ),
      ]);
    }
    return Map.unmodifiable(out);
  }

  static CreatorSpriteCell _decodeCell(
    Map<String, dynamic> cellJson,
    Uint8List binBytes,
    int cellW,
    int cellH,
    int cellSize, {
    required bool isSmooth,
  }) {
    final offset = (cellJson['offset'] as num).toInt();
    final length = (cellJson['length'] as num).toInt();
    final headX = (cellJson['headX'] as num).toDouble();
    final headY = (cellJson['headY'] as num).toDouble();
    final headRadiusPx = (cellJson['headRadiusPx'] as num).toDouble();
    final handX = (cellJson['handX'] as num?)?.toDouble();
    final handY = (cellJson['handY'] as num?)?.toDouble();
    if (isSmooth) {
      final maskOffset = (cellJson['maskOffset'] as num).toInt();
      final maskLength = (cellJson['maskLength'] as num).toInt();
      final w = (cellJson['width'] as num?)?.toInt() ?? cellW;
      final h = (cellJson['height'] as num?)?.toInt() ?? cellH;
      final crop = _parseCrop(cellJson, w, h);
      _validateSlice(binBytes.length, offset, length);
      _validateSlice(binBytes.length, maskOffset, maskLength);
      return CreatorSpriteCell.smooth(
        bin: binBytes,
        offset: offset,
        length: length,
        maskOffset: maskOffset,
        maskLength: maskLength,
        width: w,
        height: h,
        cropX: crop.cropX,
        cropY: crop.cropY,
        cropWidth: crop.cropWidth,
        cropHeight: crop.cropHeight,
        headX: headX,
        headY: headY,
        headRadiusPx: headRadiusPx,
        handX: handX,
        handY: handY,
      );
    }
    return CreatorSpriteCell(
      indices: _decodeRle(binBytes, offset, length, cellSize),
      headX: headX,
      headY: headY,
      headRadiusPx: headRadiusPx,
      handX: handX,
      handY: handY,
    );
  }

  static Uint8List _decodeRle(
    Uint8List bin,
    int offset,
    int length,
    int cellSize,
  ) {
    if (offset < 0 || length < 0 || offset + length > bin.length) {
      throw RangeError(
        'RLE slice [$offset..${offset + length}) out of bounds (${bin.length})',
      );
    }
    if (length.isOdd) {
      throw FormatException('Odd RLE slice length $length at offset $offset');
    }
    final out = Uint8List(cellSize);
    var outPos = 0;
    final end = offset + length;
    for (var i = offset; i < end; i += 2) {
      final count = bin[i];
      final value = bin[i + 1];
      if (count == 0 || outPos + count > cellSize) {
        throw FormatException(
          'Invalid RLE run count=$count at outPos=$outPos (cellSize=$cellSize)',
        );
      }
      out.fillRange(outPos, outPos + count, value);
      outPos += count;
    }
    if (outPos != cellSize) {
      throw FormatException(
        'RLE slice at $offset decoded $outPos bytes, expected $cellSize',
      );
    }
    return out;
  }
}
