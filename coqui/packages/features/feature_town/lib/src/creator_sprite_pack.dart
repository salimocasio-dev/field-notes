import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_town/src/creator_catalog.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// One decoded 48×64 palette-indexed sprite cell with head anchor metadata.
final class CreatorSpriteCell {
  const CreatorSpriteCell({
    required this.indices,
    required this.headX,
    required this.headY,
    required this.headRadiusPx,
    this.handX,
    this.handY,
  });

  final Uint8List indices;
  final double headX;
  final double headY;
  final double headRadiusPx;

  /// The right hand of this body frame, or null (gear cells, and bodies of a
  /// pack made before hands were packed: hand gear is then not drawn).
  final double? handX;
  final double? handY;
}

/// Decoded frames and palette for one body asset.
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
  });

  final String id;
  final Uint32List palette;
  final int idleFps;
  final int walkFps;
  final Map<CreatorDirection, List<CreatorSpriteCell>> idleFrames;
  final Map<CreatorDirection, List<CreatorSpriteCell>> walkFrames;
  final Map<CharacterDirection8, List<CreatorSpriteCell>>? idleFrames8;
  final Map<CharacterDirection8, List<CreatorSpriteCell>>? walkFrames8;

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
  });

  final Uint8List back;
  final Uint8List front;
  final double headX;
  final double headY;
  final double headRadiusPx;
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

/// Pure-Dart loader and RLE decoder for the packed Meshy Character Creator
/// sprite bundle (`creator_manifest.json` + `creator_sprites.bin`) and the
/// 8-direction 30°-pitched room bundle (`creator_angled_hd_manifest.json` +
/// `creator_angled_hd_sprites.bin`).
class CreatorSpritePack {
  CreatorSpritePack._({
    required this.cellWidth,
    required this.cellHeight,
    required this.supportedDirections,
    required this.cameraPitchDegrees,
    required this.bodies,
    required this.hairs,
    required this.gears,
  });

  static const String _pkgManifestKey =
      'packages/feature_town/assets/creator_manifest.json';
  static const String _localManifestKey = 'assets/creator_manifest.json';
  static const String _pkgBinKey =
      'packages/feature_town/assets/creator_sprites.bin';
  static const String _localBinKey = 'assets/creator_sprites.bin';

  static const String _pkgAngledManifestKey =
      'packages/feature_town/assets/creator_angled_hd_manifest.json';
  static const String _localAngledManifestKey =
      'assets/creator_angled_hd_manifest.json';
  static const String _pkgAngledBinKey =
      'packages/feature_town/assets/creator_angled_hd_sprites.bin';
  static const String _localAngledBinKey =
      'assets/creator_angled_hd_sprites.bin';

  static Future<CreatorSpritePack>? _cachedRootPack;
  static Future<CreatorSpritePack>? _cachedRootAngledPack;
  static CreatorSpritePack? _loadedAngledPack;

  final int cellWidth;
  final int cellHeight;
  final List<CharacterDirection8> supportedDirections;
  final double cameraPitchDegrees;
  final Map<String, CreatorBodyAsset> bodies;
  final Map<String, CreatorHairAsset> hairs;
  final Map<String, CreatorGearAsset> gears;

  bool get isAngled =>
      cameraPitchDegrees > 0 || supportedDirections.length == 8;

  /// The angled pack when it has already loaded from [rootBundle], else null.
  static CreatorSpritePack? get loadedAngledOrNull => _loadedAngledPack;

  /// Clears the cached default [rootBundle] packs (for unit tests).
  @visibleForTesting
  static void resetCacheForTest() {
    _cachedRootPack = null;
    _cachedRootAngledPack = null;
    _loadedAngledPack = null;
  }

  /// Loads and decodes the Character Creator sprite pack from [bundle] (or
  /// [rootBundle] when omitted, cached after first load).
  static Future<CreatorSpritePack> load({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedRootPack ??=
          _loadFromBundle(
            rootBundle,
            pkgManifestKey: _pkgManifestKey,
            localManifestKey: _localManifestKey,
            pkgBinKey: _pkgBinKey,
            localBinKey: _localBinKey,
          ).catchError((Object err, StackTrace st) {
            _cachedRootPack = null;
            throw err;
          });
    }
    return _loadFromBundle(
      bundle,
      pkgManifestKey: _pkgManifestKey,
      localManifestKey: _localManifestKey,
      pkgBinKey: _pkgBinKey,
      localBinKey: _localBinKey,
    );
  }

  /// Loads and decodes the 8-direction angled character pack from [bundle] (or
  /// [rootBundle] when omitted, cached after first load).
  static Future<CreatorSpritePack> loadAngled({AssetBundle? bundle}) {
    if (bundle == null || identical(bundle, rootBundle)) {
      return _cachedLoadAngled(rootBundle);
    }
    return _loadFromBundle(
      bundle,
      pkgManifestKey: _pkgAngledManifestKey,
      localManifestKey: _localAngledManifestKey,
      pkgBinKey: _pkgAngledBinKey,
      localBinKey: _localAngledBinKey,
    );
  }

  /// Exercises the cached root-bundle angled loader against [bundle] in tests.
  @visibleForTesting
  static Future<CreatorSpritePack> loadAngledCachedForTest(
    AssetBundle bundle,
  ) => _cachedLoadAngled(bundle);

  static Future<CreatorSpritePack> _cachedLoadAngled(AssetBundle bundle) {
    return _cachedRootAngledPack ??=
        _loadFromBundle(
          bundle,
          pkgManifestKey: _pkgAngledManifestKey,
          localManifestKey: _localAngledManifestKey,
          pkgBinKey: _pkgAngledBinKey,
          localBinKey: _localAngledBinKey,
        ).then(
          (pack) {
            _loadedAngledPack = pack;
            return pack;
          },
          onError: (Object err, StackTrace st) {
            _cachedRootAngledPack = null;
            Error.throwWithStackTrace(err, st);
          },
        );
  }

  static Future<CreatorSpritePack> _loadFromBundle(
    AssetBundle bundle, {
    required String pkgManifestKey,
    required String localManifestKey,
    required String pkgBinKey,
    required String localBinKey,
  }) async {
    final manifestStr = await _loadStringWithFallback(
      bundle,
      pkgManifestKey,
      localManifestKey,
    );
    final binData = await _loadBytesWithFallback(
      bundle,
      pkgBinKey,
      localBinKey,
    );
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

  /// Decodes a pack directly from raw JSON manifest text and RLE binary bytes.
  static CreatorSpritePack decode(String manifestJson, Uint8List binBytes) {
    final root = jsonDecode(manifestJson) as Map<String, dynamic>;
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
      final palette = _decodePalette(bJson['palette'] as List<dynamic>);
      final poses = bJson['poses'] as Map<String, dynamic>;
      final idleJson = poses['idle'] as Map<String, dynamic>;
      final walkJson = poses['walk'] as Map<String, dynamic>;

      final idle8 = _decodeBodyPose8(
        idleJson,
        binBytes,
        cellSize,
        supportedDirections,
      );
      final walk8 = _decodeBodyPose8(
        walkJson,
        binBytes,
        cellSize,
        supportedDirections,
      );

      bodies[entry.key] = CreatorBodyAsset(
        id: entry.key,
        palette: palette,
        idleFps: (idleJson['fps'] as num).toInt(),
        walkFps: (walkJson['fps'] as num).toInt(),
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
      final palette = _decodePalette(hJson['palette'] as List<dynamic>);
      final dirsJson = hJson['directions'] as Map<String, dynamic>;
      final dirs8 = <CharacterDirection8, CreatorHairDirectionData>{};
      for (final dir in supportedDirections) {
        final dJson = dirsJson[dir.id] as Map<String, dynamic>;
        final backRef = dJson['back'] as Map<String, dynamic>;
        final frontRef = dJson['front'] as Map<String, dynamic>;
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
      final palette = _decodePalette(gJson['palette'] as List<dynamic>);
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
        dirs8[dir] = CreatorSpriteCell(
          indices: _decodeRle(
            binBytes,
            (dJson['offset'] as num).toInt(),
            (dJson['length'] as num).toInt(),
            cellSize,
          ),
          headX: (dJson['headX'] as num).toDouble(),
          headY: (dJson['headY'] as num).toDouble(),
          headRadiusPx: (dJson['headRadiusPx'] as num).toDouble(),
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
      supportedDirections: supportedDirections,
      cameraPitchDegrees: cameraPitchDegrees,
      bodies: Map.unmodifiable(bodies),
      hairs: Map.unmodifiable(hairs),
      gears: Map.unmodifiable(gears),
    );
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
    int cellSize,
    List<CharacterDirection8> directions,
  ) {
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
          _decodeCell(item as Map<String, dynamic>, binBytes, cellSize),
      ]);
    }
    return Map.unmodifiable(out);
  }

  static CreatorSpriteCell _decodeCell(
    Map<String, dynamic> cellJson,
    Uint8List binBytes,
    int cellSize,
  ) {
    final offset = (cellJson['offset'] as num).toInt();
    final length = (cellJson['length'] as num).toInt();
    return CreatorSpriteCell(
      indices: _decodeRle(binBytes, offset, length, cellSize),
      headX: (cellJson['headX'] as num).toDouble(),
      headY: (cellJson['headY'] as num).toDouble(),
      headRadiusPx: (cellJson['headRadiusPx'] as num).toDouble(),
      handX: (cellJson['handX'] as num?)?.toDouble(),
      handY: (cellJson['handY'] as num?)?.toDouble(),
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
