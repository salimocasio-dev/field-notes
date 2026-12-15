import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'png_codec.dart';
import 'rasterizer.dart' show BakeDirection, OrthoCamera;
import 'smooth_pack.dart';

final _angledDirections = [
  for (final dir in BakeDirection.diagonalYaws) dir.id,
];

/// Categories of world sprites packed into the runtime town world bundle.
enum WorldSpriteCategory {
  ext('ext'),
  prop('prop'),
  veh('veh'),
  ani('ani');

  const WorldSpriteCategory(this.id);

  final String id;

  static WorldSpriteCategory parse(String raw) {
    for (final value in values) {
      if (value.id == raw) return value;
    }
    throw FormatException('Unknown world sprite category "$raw"');
  }
}

/// Classifies a sprite identifier into a [WorldSpriteCategory] by prefix.
///
/// Returns `null` for non-world assets (`body_`, `hair_`, `acc_`, etc.), which
/// are strictly excluded from the world sprite bundle.
WorldSpriteCategory? classifyWorldSpriteId(String id) {
  final lower = id.toLowerCase();
  if (lower.startsWith('ext_')) return WorldSpriteCategory.ext;
  if (lower.startsWith('prop_')) return WorldSpriteCategory.prop;
  if (lower.startsWith('veh_')) return WorldSpriteCategory.veh;
  if (lower.startsWith('ani_')) return WorldSpriteCategory.ani;
  return null;
}

/// Binary cell encoding stored in `town_world_sprites.bin`.
enum WorldSpriteEncoding {
  indexedRle('indexed_rle'),
  rgbaRle('rgba_rle');

  const WorldSpriteEncoding(this.id);

  final String id;

  static WorldSpriteEncoding parse(String raw) {
    for (final value in values) {
      if (value.id == raw) return value;
    }
    throw FormatException('Unknown world sprite encoding "$raw"');
  }
}

/// Format selection mode for packing world sprites.
enum PackFormatMode {
  auto('auto'),
  indexed('indexed'),
  rgba('rgba');

  const PackFormatMode(this.id);

  final String id;

  static PackFormatMode parse(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.id == normalized) return value;
    }
    throw FormatException('Unknown pack format mode "$raw"');
  }
}

/// Packs 8-bit channels into `0xAABBGGRR`, matching `CreatorSpritePack` and
/// the old CPU pixel engine's `Picture` buffers.
int packAbgr(int r, int g, int b, int a) =>
    (((a & 0xFF) << 24) | ((b & 0xFF) << 16) | ((g & 0xFF) << 8) | (r & 0xFF)) &
    0xFFFFFFFF;

/// Converts `png_codec.dart`'s `0xAARRGGBB` integer to `0xAABBGGRR`.
int argbToAbgr(int argb) => packAbgr(
  (argb >> 16) & 0xFF,
  (argb >> 8) & 0xFF,
  argb & 0xFF,
  (argb >> 24) & 0xFF,
);

/// Encodes palette index bytes into `[count (1..255), indexByte]` RLE pairs.
Uint8List encodeIndexedRle(Uint8List indices) {
  if (indices.isEmpty) return Uint8List(0);
  final out = BytesBuilder(copy: false);
  var i = 0;
  while (i < indices.length) {
    final value = indices[i];
    var run = 1;
    while (i + run < indices.length && run < 255 && indices[i + run] == value) {
      run++;
    }
    out.addByte(run);
    out.addByte(value);
    i += run;
  }
  return out.toBytes();
}

/// Decodes `[count, indexByte]` RLE pairs with strict bounds and length checks.
Uint8List decodeIndexedRle(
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
  if (cellSize < 0) {
    throw FormatException('Invalid negative cellSize $cellSize');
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

/// Encodes [pixelCount] pixels from `[r, g, b, a, ...]` into 5-byte RLE runs
/// `[count (1..255), r, g, b, a]`.
Uint8List encodeRgbaRle(Uint8List rgbaBytes, int pixelCount) {
  if (pixelCount < 0) {
    throw ArgumentError.value(pixelCount, 'pixelCount', 'Must be non-negative');
  }
  final expectedBytes = pixelCount * 4;
  if (rgbaBytes.length < expectedBytes) {
    throw ArgumentError(
      'Expected at least $expectedBytes RGBA bytes for $pixelCount pixels, '
      'got ${rgbaBytes.length}',
    );
  }
  if (pixelCount == 0) return Uint8List(0);

  final out = BytesBuilder(copy: false);
  var pixel = 0;
  while (pixel < pixelCount) {
    final base = pixel * 4;
    final r = rgbaBytes[base];
    final g = rgbaBytes[base + 1];
    final b = rgbaBytes[base + 2];
    final a = rgbaBytes[base + 3];
    var run = 1;
    while (pixel + run < pixelCount && run < 255) {
      final next = (pixel + run) * 4;
      if (rgbaBytes[next] != r ||
          rgbaBytes[next + 1] != g ||
          rgbaBytes[next + 2] != b ||
          rgbaBytes[next + 3] != a) {
        break;
      }
      run++;
    }
    out
      ..addByte(run)
      ..addByte(r)
      ..addByte(g)
      ..addByte(b)
      ..addByte(a);
    pixel += run;
  }
  return out.toBytes();
}

/// Decodes `[count, r, g, b, a]` RLE runs into packed `0xAABBGGRR` pixels.
Uint32List decodeRgbaRleToAbgr(
  Uint8List bin,
  int offset,
  int length,
  int cellSize,
) {
  if (offset < 0 || length < 0 || offset + length > bin.length) {
    throw RangeError(
      'RGBA RLE slice [$offset..${offset + length}) out of bounds (${bin.length})',
    );
  }
  if (cellSize < 0) {
    throw FormatException('Invalid negative cellSize $cellSize');
  }
  if (length % 5 != 0) {
    throw FormatException(
      'RGBA RLE slice length $length at offset $offset is not a multiple of 5',
    );
  }
  final out = Uint32List(cellSize);
  var outPos = 0;
  final end = offset + length;
  for (var i = offset; i < end; i += 5) {
    final count = bin[i];
    if (count == 0 || outPos + count > cellSize) {
      throw FormatException(
        'Invalid RGBA RLE run count=$count at outPos=$outPos '
        '(cellSize=$cellSize)',
      );
    }
    final abgr = packAbgr(bin[i + 1], bin[i + 2], bin[i + 3], bin[i + 4]);
    out.fillRange(outPos, outPos + count, abgr);
    outPos += count;
  }
  if (outPos != cellSize) {
    throw FormatException(
      'RGBA RLE slice at $offset decoded $outPos pixels, expected $cellSize',
    );
  }
  return out;
}

/// Configuration for [packTownWorldSprites].
class WorldSpritePackConfig {
  const WorldSpritePackConfig({
    required this.inputDir,
    required this.outputDir,
    this.manifestFile,
    this.categories = const {
      WorldSpriteCategory.ext,
      WorldSpriteCategory.prop,
      WorldSpriteCategory.veh,
      WorldSpriteCategory.ani,
    },
    this.formatMode = PackFormatMode.auto,
    this.requireNonEmptyAlpha = true,
    this.angled = false,
    this.smooth = false,
  });

  final Directory inputDir;
  final Directory outputDir;
  final File? manifestFile;
  final Set<WorldSpriteCategory> categories;
  final PackFormatMode formatMode;
  final bool requireNonEmptyAlpha;
  final bool angled;
  final bool smooth;
}

/// Summary returned by [packTownWorldSprites].
class WorldSpritePackResult {
  const WorldSpritePackResult({
    required this.spriteCount,
    required this.categoryCounts,
    required this.totalCells,
    required this.manifestPath,
    required this.binaryPath,
    required this.manifestByteLength,
    required this.binaryByteLength,
    required this.elapsedMs,
  });

  final int spriteCount;
  final Map<WorldSpriteCategory, int> categoryCounts;
  final int totalCells;
  final String manifestPath;
  final String binaryPath;
  final int manifestByteLength;
  final int binaryByteLength;
  final int elapsedMs;
}

/// Tight opaque pixel bounding box in cell-local coordinates.
class PackedSpriteBbox {
  const PackedSpriteBbox({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final int x;
  final int y;
  final int w;
  final int h;
}

/// One decoded frame cell from a packed world sprite bundle.
class PackedWorldSpriteCell {
  const PackedWorldSpriteCell({
    required this.offset,
    required this.length,
    required this.ax,
    required this.ay,
    required this.bbox,
    required this.opaquePixels,
    required this.indices,
    required this.pixelsAbgr,
  });

  final int offset;
  final int length;
  final double ax;
  final double ay;
  final PackedSpriteBbox bbox;
  final int opaquePixels;
  final Uint8List? indices;
  final Uint32List pixelsAbgr;
}

/// One animation/state pose of a packed world sprite.
class PackedWorldSpritePose {
  const PackedWorldSpritePose({
    required this.id,
    required this.fps,
    required this.frameCount,
    required this.frameDurationMs,
    required this.loop,
    required this.directions,
  });

  final String id;
  final int fps;
  final int frameCount;
  final int frameDurationMs;
  final bool loop;
  final Map<String, List<PackedWorldSpriteCell>> directions;
}

/// One sprite entry inside [PackedTownWorldSprites].
class PackedWorldSprite {
  const PackedWorldSprite({
    required this.id,
    required this.category,
    required this.encoding,
    required this.cellWidth,
    required this.cellHeight,
    required this.ax,
    required this.ay,
    required this.directions,
    required this.palette,
    required this.poses,
  });

  final String id;
  final WorldSpriteCategory category;
  final WorldSpriteEncoding encoding;
  final int cellWidth;
  final int cellHeight;
  final double ax;
  final double ay;
  final List<String> directions;
  final Uint32List? palette;
  final Map<String, PackedWorldSpritePose> poses;
}

/// Decoded in-memory representation of `town_world_manifest.json` +
/// `town_world_sprites.bin`.
class PackedTownWorldSprites {
  const PackedTownWorldSprites._({
    required this.version,
    required this.colorFormat,
    required this.spriteCount,
    required this.categoryCounts,
    required this.binaryByteLength,
    required this.directions,
    required this.sprites,
  });

  final int version;
  final String colorFormat;
  final int spriteCount;
  final Map<WorldSpriteCategory, int> categoryCounts;
  final int binaryByteLength;
  final List<String> directions;
  final Map<String, PackedWorldSprite> sprites;

  /// Decodes and validates a packed world sprite bundle from raw JSON + binary.
  static PackedTownWorldSprites decode(
    String manifestJson,
    Uint8List binBytes,
  ) {
    final root = jsonDecode(manifestJson);
    if (root is! Map<String, dynamic>) {
      throw const FormatException('World sprite manifest root must be a map');
    }

    final version = _requireInt(root['version'], 'version');
    if (version != 1) {
      throw FormatException('Unsupported manifest version $version');
    }

    final colorFormat = _requireString(root['colorFormat'], 'colorFormat');
    if (colorFormat != 'aabbggrr') {
      throw FormatException('Unsupported colorFormat "$colorFormat"');
    }

    final binaryByteLength = _requireInt(
      root['binaryByteLength'],
      'binaryByteLength',
    );
    if (binaryByteLength != binBytes.length) {
      throw FormatException(
        'Manifest binaryByteLength ($binaryByteLength) does not match '
        'binBytes.length (${binBytes.length})',
      );
    }

    final spriteCount = _requireInt(root['spriteCount'], 'spriteCount');
    final rawCounts = _requireMap(root['categoryCounts'], 'categoryCounts');
    final categoryCounts = <WorldSpriteCategory, int>{
      for (final category in WorldSpriteCategory.values)
        category: _requireInt(
          rawCounts[category.id],
          'categoryCounts.${category.id}',
        ),
    };

    final directions = _requireStringList(root['directions'], 'directions');
    final rawSprites = _requireMap(root['sprites'], 'sprites');
    if (rawSprites.length != spriteCount) {
      throw FormatException(
        'Manifest spriteCount ($spriteCount) does not match sprites.length '
        '(${rawSprites.length})',
      );
    }

    final sprites = <String, PackedWorldSprite>{};
    for (final entry in rawSprites.entries) {
      final spriteId = entry.key;
      final spriteMap = _requireMap(entry.value, 'sprites.$spriteId');
      final declaredId = _requireString(
        spriteMap['id'],
        'sprites.$spriteId.id',
      );
      if (declaredId != spriteId) {
        throw FormatException(
          'Sprite key "$spriteId" mismatches embedded id "$declaredId"',
        );
      }

      final category = WorldSpriteCategory.parse(
        _requireString(spriteMap['category'], 'sprites.$spriteId.category'),
      );
      final encoding = WorldSpriteEncoding.parse(
        _requireString(spriteMap['encoding'], 'sprites.$spriteId.encoding'),
      );
      final cellWidth = _requireInt(
        spriteMap['cellWidth'],
        'sprites.$spriteId.cellWidth',
      );
      final cellHeight = _requireInt(
        spriteMap['cellHeight'],
        'sprites.$spriteId.cellHeight',
      );
      if (cellWidth <= 0 || cellHeight <= 0) {
        throw FormatException(
          'Sprite "$spriteId" has non-positive cell size '
          '${cellWidth}x$cellHeight',
        );
      }
      final cellSize = cellWidth * cellHeight;
      final spriteAx = _requireDouble(spriteMap['ax'], 'sprites.$spriteId.ax');
      final spriteAy = _requireDouble(spriteMap['ay'], 'sprites.$spriteId.ay');
      final spriteDirections = _requireStringList(
        spriteMap['directions'],
        'sprites.$spriteId.directions',
      );

      Uint32List? palette;
      if (encoding == WorldSpriteEncoding.indexedRle) {
        final rawPalette = spriteMap['palette'];
        if (rawPalette is! List ||
            rawPalette.isEmpty ||
            rawPalette.length > 256) {
          throw FormatException(
            'Indexed sprite "$spriteId" must define a palette of 1..256 entries',
          );
        }
        palette = Uint32List(rawPalette.length);
        for (var i = 0; i < rawPalette.length; i++) {
          palette[i] = _requireInt(
            rawPalette[i],
            'sprites.$spriteId.palette[$i]',
          );
        }
      }

      final rawPoses = _requireMap(
        spriteMap['poses'],
        'sprites.$spriteId.poses',
      );
      if (rawPoses.isEmpty) {
        throw FormatException('Sprite "$spriteId" must define at least 1 pose');
      }

      final poses = <String, PackedWorldSpritePose>{};
      for (final poseEntry in rawPoses.entries) {
        final poseId = poseEntry.key;
        final poseMap = _requireMap(
          poseEntry.value,
          'sprites.$spriteId.poses.$poseId',
        );
        final fps = _requireInt(
          poseMap['fps'],
          'sprites.$spriteId.poses.$poseId.fps',
        );
        final frameCount = _requireInt(
          poseMap['frameCount'],
          'sprites.$spriteId.poses.$poseId.frameCount',
        );
        final frameDurationMs = _requireInt(
          poseMap['frameDurationMs'],
          'sprites.$spriteId.poses.$poseId.frameDurationMs',
        );
        final loop = _requireBool(
          poseMap['loop'],
          'sprites.$spriteId.poses.$poseId.loop',
        );
        final rawPoseDirs = _requireMap(
          poseMap['directions'],
          'sprites.$spriteId.poses.$poseId.directions',
        );

        final poseDirections = <String, List<PackedWorldSpriteCell>>{};
        for (final dirId in spriteDirections) {
          final rawFrames = rawPoseDirs[dirId];
          if (rawFrames is! List || rawFrames.length != frameCount) {
            throw FormatException(
              'Sprite "$spriteId" pose "$poseId" direction "$dirId" expected '
              '$frameCount frames',
            );
          }

          final cells = <PackedWorldSpriteCell>[];
          for (var frameIdx = 0; frameIdx < rawFrames.length; frameIdx++) {
            final cellMap = _requireMap(
              rawFrames[frameIdx],
              'sprites.$spriteId.poses.$poseId.directions.$dirId[$frameIdx]',
            );
            final offset = _requireInt(cellMap['offset'], 'offset');
            final length = _requireInt(cellMap['length'], 'length');
            final ax = _requireDouble(cellMap['ax'], 'ax');
            final ay = _requireDouble(cellMap['ay'], 'ay');
            final opaquePixels = _requireInt(
              cellMap['opaquePixels'],
              'opaquePixels',
            );
            final bboxMap = _requireMap(cellMap['bbox'], 'bbox');
            final bbox = PackedSpriteBbox(
              x: _requireInt(bboxMap['x'], 'bbox.x'),
              y: _requireInt(bboxMap['y'], 'bbox.y'),
              w: _requireInt(bboxMap['w'], 'bbox.w'),
              h: _requireInt(bboxMap['h'], 'bbox.h'),
            );

            Uint8List? indices;
            late final Uint32List pixelsAbgr;
            if (encoding == WorldSpriteEncoding.indexedRle) {
              final decodedIndices = decodeIndexedRle(
                binBytes,
                offset,
                length,
                cellSize,
              );
              indices = decodedIndices;
              final pal = palette!;
              pixelsAbgr = Uint32List(cellSize);
              for (var p = 0; p < cellSize; p++) {
                final idx = decodedIndices[p];
                if (idx >= pal.length) {
                  throw FormatException(
                    'Sprite "$spriteId" pose "$poseId" dir "$dirId" frame '
                    '$frameIdx index $idx out of range (palette=${pal.length})',
                  );
                }
                pixelsAbgr[p] = pal[idx];
              }
            } else {
              pixelsAbgr = decodeRgbaRleToAbgr(
                binBytes,
                offset,
                length,
                cellSize,
              );
            }

            var decodedOpaque = 0;
            for (var p = 0; p < cellSize; p++) {
              if (((pixelsAbgr[p] >>> 24) & 0xFF) > 0) {
                decodedOpaque++;
              }
            }
            if (decodedOpaque != opaquePixels) {
              throw FormatException(
                'Sprite "$spriteId" pose "$poseId" dir "$dirId" frame '
                '$frameIdx opaquePixels mismatch: manifest=$opaquePixels, '
                'decoded=$decodedOpaque',
              );
            }

            cells.add(
              PackedWorldSpriteCell(
                offset: offset,
                length: length,
                ax: ax,
                ay: ay,
                bbox: bbox,
                opaquePixels: opaquePixels,
                indices: indices,
                pixelsAbgr: pixelsAbgr,
              ),
            );
          }
          poseDirections[dirId] = List<PackedWorldSpriteCell>.unmodifiable(
            cells,
          );
        }

        poses[poseId] = PackedWorldSpritePose(
          id: poseId,
          fps: fps,
          frameCount: frameCount,
          frameDurationMs: frameDurationMs,
          loop: loop,
          directions: Map<String, List<PackedWorldSpriteCell>>.unmodifiable(
            poseDirections,
          ),
        );
      }

      sprites[spriteId] = PackedWorldSprite(
        id: spriteId,
        category: category,
        encoding: encoding,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        ax: spriteAx,
        ay: spriteAy,
        directions: List<String>.unmodifiable(spriteDirections),
        palette: palette,
        poses: Map<String, PackedWorldSpritePose>.unmodifiable(poses),
      );
    }

    return PackedTownWorldSprites._(
      version: version,
      colorFormat: colorFormat,
      spriteCount: spriteCount,
      categoryCounts: Map<WorldSpriteCategory, int>.unmodifiable(
        categoryCounts,
      ),
      binaryByteLength: binaryByteLength,
      directions: List<String>.unmodifiable(directions),
      sprites: Map<String, PackedWorldSprite>.unmodifiable(sprites),
    );
  }
}

/// Packs all matching world sprites from [config.inputDir] into
/// `<outputDir>/town_world_manifest.json` and `<outputDir>/town_world_sprites.bin`.
/// The angled mode packs the four diagonal prop and animal views separately.
WorldSpritePackResult packTownWorldSprites(WorldSpritePackConfig config) {
  final sw = Stopwatch()..start();
  if (config.categories.isEmpty) {
    throw ArgumentError('categories must not be empty');
  }

  if (config.smooth && !config.angled) {
    throw const FormatException('--smooth requires --angled');
  }
  if (config.smooth && config.formatMode != PackFormatMode.auto) {
    throw const FormatException(
      '--smooth uses PNG cells and requires --format auto',
    );
  }

  final inputDir = _normalizeDir(config.inputDir);
  if (!inputDir.existsSync()) {
    throw FileSystemException('Input directory does not exist', inputDir.path);
  }

  final manifestFile = _resolveManifestFile(inputDir, config.manifestFile);
  if (config.angled && manifestFile == null) {
    throw const FormatException('--angled requires a baked manifest.json');
  }
  final categories = config.angled && !config.smooth
      ? config.categories.intersection({
          WorldSpriteCategory.prop,
          WorldSpriteCategory.ani,
        })
      : config.categories;
  final specs = manifestFile != null
      ? _loadSpecsFromManifest(
          manifestFile: manifestFile,
          inputDir: inputDir,
          categories: categories,
          angled: config.angled,
          smooth: config.smooth,
        )
      : _loadSpecsFromDirectory(inputDir: inputDir, categories: categories);

  if (specs.sprites.isEmpty) {
    throw FormatException(
      'No world sprites matching categories '
      '${categories.map((c) => c.id).toList()..sort()} found in '
      '${inputDir.path}',
    );
  }

  final binBuilder = BytesBuilder(copy: false);
  final smoothBin = config.smooth ? SmoothPackWriter(binBuilder) : null;
  final spritesJson = <String, dynamic>{};
  final categoryCounts = <WorldSpriteCategory, int>{
    for (final c in WorldSpriteCategory.values) c: 0,
  };
  var totalCells = 0;

  for (final spec in specs.sprites) {
    final smoothAsset = spec.smoothAsset;
    final packed = smoothAsset != null
        ? _packSmoothWorldSprite(
            asset: smoothAsset,
            category: spec.category,
            bin: smoothBin!,
            requireNonEmptyAlpha: config.requireNonEmptyAlpha,
          )
        : _packSingleSprite(
            spec: spec,
            formatMode: config.formatMode,
            requireNonEmptyAlpha: config.requireNonEmptyAlpha,
            binBuilder: binBuilder,
            directions: config.angled ? _angledDirections : spec.directions,
          );
    spritesJson[spec.id] = packed.manifestJson;
    categoryCounts[spec.category] = categoryCounts[spec.category]! + 1;
    totalCells += packed.cellCount;
  }

  final binBytes = binBuilder.takeBytes();
  final outDirections = config.angled
      ? _angledDirections
      : _resolveTopLevelDirections(specs.manifestDirections, specs.sprites);

  final manifestObj = _sortJsonKeys({
    'version': config.smooth ? 2 : 1,
    if (config.smooth)
      'encoding': smoothPngEncoding
    else
      'colorFormat': 'aabbggrr',
    'spriteCount': specs.sprites.length,
    'categoryCounts': {
      for (final c in WorldSpriteCategory.values) c.id: categoryCounts[c]!,
    },
    'binaryByteLength': binBytes.length,
    'directions': outDirections,
    if (config.angled) 'cameraPitchDegrees': OrthoCamera.pitchDegrees,
    'sprites': spritesJson,
  });

  final outputDir = _normalizeDir(config.outputDir)
    ..createSync(recursive: true);
  final prefix = config.smooth
      ? 'town_world_smooth_angled'
      : (config.angled ? 'town_props_angled' : 'town_world');
  final binFile = File('${outputDir.path}/${prefix}_sprites.bin')
    ..writeAsBytesSync(binBytes, flush: true);
  final manifestJsonText = jsonEncode(manifestObj);
  final outManifestFile = File('${outputDir.path}/${prefix}_manifest.json')
    ..writeAsStringSync(manifestJsonText, flush: true);

  sw.stop();
  return WorldSpritePackResult(
    spriteCount: specs.sprites.length,
    categoryCounts: Map<WorldSpriteCategory, int>.unmodifiable(categoryCounts),
    totalCells: totalCells,
    manifestPath: outManifestFile.path,
    binaryPath: binFile.path,
    manifestByteLength: outManifestFile.lengthSync(),
    binaryByteLength: binBytes.length,
    elapsedMs: sw.elapsedMilliseconds,
  );
}

({Map<String, dynamic> manifestJson, int cellCount}) _packSmoothWorldSprite({
  required SmoothBakeAsset asset,
  required WorldSpriteCategory category,
  required SmoothPackWriter bin,
  required bool requireNonEmptyAlpha,
}) {
  final poses = <String, dynamic>{};
  final poseIds = asset.poses.keys.toList()..sort();
  var total = 0;
  for (final id in poseIds) {
    final pose = asset.needPose(id);
    final rows = <String, List<Map<String, dynamic>>>{};
    for (final dir in _angledDirections) {
      final frames = <Map<String, dynamic>>[];
      for (var f = 0; f < pose.frameCount; f++) {
        final cell = asset.cell(id, dir, f);
        if (requireNonEmptyAlpha && cell.visible.count == 0) {
          throw FormatException('${asset.id} $id/$dir/$f has 0 visible pixels');
        }
        final anchors = pose.anchors[dir]![f];
        final feet = anchors['feet'] as Map;
        final rect = cell.visible.rect;
        frames.add({
          ...bin.append(cell),
          'anchors': anchors,
          'ax': feet['x'],
          'ay': feet['y'],
          'bbox': {'x': rect.x, 'y': rect.y, 'w': rect.width, 'h': rect.height},
          'opaquePixels': cell.visible.count,
        });
        total++;
      }
      rows[dir] = frames;
    }
    poses[id] = {
      'fps': pose.fps,
      'frameCount': pose.frameCount,
      'frameDurationMs': pose.frameDurationMs,
      'loop': pose.loop,
      'directions': rows,
    };
  }
  final anchor =
      asset
              .needPose(
                poses.containsKey('default') ? 'default' : poseIds.first,
              )
              .anchors[_angledDirections.first]!
              .first['feet']
          as Map;
  return (
    manifestJson: {
      'id': asset.id,
      'category': category.id,
      'encoding': smoothPngEncoding,
      'cellWidth': asset.width,
      'cellHeight': asset.height,
      'ax': anchor['x'],
      'ay': anchor['y'],
      'directions': _angledDirections,
      'poses': poses,
    },
    cellCount: total,
  );
}

class _PoseSpec {
  const _PoseSpec({
    required this.id,
    required this.fps,
    required this.frameCount,
    required this.frameDurationMs,
    required this.loop,
    required this.startColumn,
    required this.anchorsByDir,
  });

  final String id;
  final int fps;
  final int frameCount;
  final int frameDurationMs;
  final bool loop;
  final int startColumn;
  final Map<String, List<Map<String, dynamic>>> anchorsByDir;
}

class _WorldSpriteInputSpec {
  const _WorldSpriteInputSpec({
    required this.id,
    required this.category,
    this.sheetFile,
    this.smoothAsset,
    required this.cellWidth,
    required this.cellHeight,
    required this.directions,
    required this.poses,
  });

  final String id;
  final WorldSpriteCategory category;
  final File? sheetFile;
  final SmoothBakeAsset? smoothAsset;
  final int? cellWidth;
  final int? cellHeight;
  final List<String> directions;
  final List<_PoseSpec>? poses;
}

class _DiscoveredWorldSprites {
  const _DiscoveredWorldSprites({
    required this.manifestDirections,
    required this.sprites,
  });

  final List<String>? manifestDirections;
  final List<_WorldSpriteInputSpec> sprites;
}

Directory _normalizeDir(Directory dir) {
  var p = dir.path;
  while (p.length > 1 && (p.endsWith('/') || p.endsWith('\\'))) {
    p = p.substring(0, p.length - 1);
  }
  return Directory(p);
}

File? _resolveManifestFile(Directory inputDir, File? explicit) {
  if (explicit != null) {
    if (!explicit.existsSync()) {
      throw FileSystemException('Manifest file does not exist', explicit.path);
    }
    return explicit;
  }
  final direct = File('${inputDir.path}/manifest.json');
  if (direct.existsSync()) return direct;

  final parent = inputDir.parent;
  if (parent.path != inputDir.path) {
    final parentManifest = File('${parent.path}/manifest.json');
    if (parentManifest.existsSync()) return parentManifest;
  }
  return null;
}

File _resolveSheetFile({
  required Directory manifestDir,
  required Directory inputDir,
  required String sheetRel,
}) {
  if (sheetRel.isEmpty ||
      sheetRel.startsWith('/') ||
      sheetRel.startsWith('\\') ||
      RegExp(r'^[A-Za-z]:').hasMatch(sheetRel)) {
    throw FormatException('Invalid sheet path "$sheetRel"');
  }
  final segments = sheetRel
      .split(RegExp(r'[/\\]'))
      .where((s) => s.isNotEmpty)
      .toList();
  if (segments.isEmpty || segments.any((s) => s == '..')) {
    throw FormatException('Path traversal not allowed in sheet "$sheetRel"');
  }

  final primary = File('${manifestDir.path}/${segments.join('/')}');
  if (primary.existsSync()) return primary;

  final fallback = File('${inputDir.path}/${segments.last}');
  if (fallback.existsSync()) return fallback;

  throw FileSystemException('Sprite sheet PNG not found', primary.path);
}

_DiscoveredWorldSprites _loadSpecsFromManifest({
  required File manifestFile,
  required Directory inputDir,
  required Set<WorldSpriteCategory> categories,
  required bool angled,
  required bool smooth,
}) {
  final root = jsonDecode(manifestFile.readAsStringSync());
  if (root is! Map<String, dynamic>) {
    throw FormatException(
      'Invalid manifest JSON in ${manifestFile.path}: expected object',
    );
  }
  checkBakeEncoding(root, smooth);
  final rawAssets = root['assets'];
  if (rawAssets is! Map<String, dynamic>) {
    throw FormatException(
      'Manifest ${manifestFile.path} is missing "assets" object',
    );
  }

  List<String>? manifestDirections;
  final rawTopDirs = root['directions'];
  if (!angled && rawTopDirs is List && rawTopDirs.isNotEmpty) {
    manifestDirections = _requireStringList(rawTopDirs, 'directions');
  }

  final manifestDir = _normalizeDir(manifestFile.parent);
  WorldSpriteCategory? categoryOf(String id) =>
      smooth && id.toLowerCase().startsWith('bldg_')
      ? WorldSpriteCategory.ext
      : classifyWorldSpriteId(id);
  final ids = rawAssets.keys.where((id) {
    final category = categoryOf(id);
    return category != null && categories.contains(category);
  }).toList()..sort();

  final specs = <_WorldSpriteInputSpec>[];
  for (final id in ids) {
    final category = categoryOf(id)!;
    final asset = _requireMap(rawAssets[id], 'assets.$id');
    if (smooth) {
      final v2 = SmoothBakeAsset(
        manifestDir,
        id,
        asset,
        views: BakeDirection.diagonalYaws,
        category: switch (category) {
          WorldSpriteCategory.ext => 'exterior',
          WorldSpriteCategory.prop => 'prop',
          WorldSpriteCategory.veh => 'vehicle',
          WorldSpriteCategory.ani => 'animal',
        },
        hasMask: false,
      );
      specs.add(
        _WorldSpriteInputSpec(
          id: id,
          category: category,
          smoothAsset: v2,
          cellWidth: v2.width,
          cellHeight: v2.height,
          directions: v2.directions,
          poses: null,
        ),
      );
      continue;
    }
    final sheetRel = asset['sheet'] as String? ?? 'sprites/$id.png';
    final sheetFile = _resolveSheetFile(
      manifestDir: manifestDir,
      inputDir: inputDir,
      sheetRel: sheetRel,
    );

    final cellWidth = _requireInt(asset['cellWidth'], 'assets.$id.cellWidth');
    final cellHeight = _requireInt(
      asset['cellHeight'],
      'assets.$id.cellHeight',
    );
    if (cellWidth <= 0 || cellHeight <= 0) {
      throw FormatException(
        'Sprite "$id" has invalid cell dimensions ${cellWidth}x$cellHeight',
      );
    }

    final directions = _requireStringList(
      asset['directions'],
      'assets.$id.directions',
    );
    if (directions.toSet().length != directions.length) {
      throw FormatException(
        'Sprite "$id" has duplicate directions: $directions',
      );
    }
    if (angled) {
      final pitch = asset['cameraPitchDegrees'];
      if (pitch != OrthoCamera.pitchDegrees) {
        throw FormatException(
          'Sprite "$id" has cameraPitchDegrees ${pitch ?? 'missing'}. '
          'Expected ${OrthoCamera.pitchDegrees} for --angled. '
          'Bake with --angled-props.',
        );
      }
      if (directions.length != _angledDirections.length ||
          !_angledDirections.every(directions.contains)) {
        throw FormatException(
          'Sprite "$id" has directions $directions. '
          'Expected the four diagonal directions $_angledDirections for --angled.',
        );
      }
    }

    final rawPoses = _requireMap(asset['poses'], 'assets.$id.poses');
    if (rawPoses.isEmpty) {
      throw FormatException('Sprite "$id" must define at least one pose');
    }
    final poseKeys = rawPoses.keys.toList()..sort();
    final poses = <_PoseSpec>[];
    for (final poseKey in poseKeys) {
      final poseMap = _requireMap(
        rawPoses[poseKey],
        'assets.$id.poses.$poseKey',
      );
      final startColumn = (poseMap['startColumn'] as num?)?.toInt() ?? 0;
      final frameCount = (poseMap['frameCount'] as num?)?.toInt() ?? 1;
      final fps = (poseMap['fps'] as num?)?.toInt() ?? 1;
      final frameDurationMs =
          (poseMap['frameDurationMs'] as num?)?.toInt() ??
          (fps > 0 ? (1000 / fps).round() : 1000);
      final loop = poseMap['loop'] as bool? ?? false;

      if (startColumn < 0 || frameCount <= 0) {
        throw FormatException(
          'Sprite "$id" pose "$poseKey" has invalid startColumn=$startColumn '
          'or frameCount=$frameCount',
        );
      }

      final anchorsByDir = <String, List<Map<String, dynamic>>>{};
      final rawAnchors = poseMap['anchors'];
      if (rawAnchors is Map<String, dynamic>) {
        for (final dirEntry in rawAnchors.entries) {
          final list = dirEntry.value;
          if (list is List) {
            anchorsByDir[dirEntry.key] = [
              for (final item in list)
                if (item is Map<String, dynamic>) item,
            ];
          }
        }
      }

      poses.add(
        _PoseSpec(
          id: poseKey,
          fps: fps,
          frameCount: frameCount,
          frameDurationMs: frameDurationMs,
          loop: loop,
          startColumn: startColumn,
          anchorsByDir: anchorsByDir,
        ),
      );
    }

    specs.add(
      _WorldSpriteInputSpec(
        id: id,
        category: category,
        sheetFile: sheetFile,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        directions: directions,
        poses: poses,
      ),
    );
  }

  return _DiscoveredWorldSprites(
    manifestDirections: manifestDirections,
    sprites: specs,
  );
}

_DiscoveredWorldSprites _loadSpecsFromDirectory({
  required Directory inputDir,
  required Set<WorldSpriteCategory> categories,
}) {
  final searchDirs = <Directory>[inputDir];
  final nestedSprites = Directory('${inputDir.path}/sprites');
  if (nestedSprites.existsSync()) {
    searchDirs.add(nestedSprites);
  }

  final seenPaths = <String>{};
  final byId = <String, ({WorldSpriteCategory category, File file})>{};
  for (final dir in searchDirs) {
    final entries =
        dir
            .listSync(recursive: false, followLinks: false)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.png'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in entries) {
      final resolved = file.resolveSymbolicLinksSync();
      if (!seenPaths.add(resolved)) continue;
      final name = file.uri.pathSegments.last;
      final stem = name.substring(0, name.length - 4);
      final category = classifyWorldSpriteId(stem);
      if (category == null || !categories.contains(category)) continue;
      if (byId.containsKey(stem)) {
        throw FormatException(
          'Duplicate world sprite PNG for "$stem": '
          '${byId[stem]!.file.path} and ${file.path}',
        );
      }
      byId[stem] = (category: category, file: file);
    }
  }

  final ids = byId.keys.toList()..sort();
  return _DiscoveredWorldSprites(
    manifestDirections: null,
    sprites: [
      for (final id in ids)
        _WorldSpriteInputSpec(
          id: id,
          category: byId[id]!.category,
          sheetFile: byId[id]!.file,
          cellWidth: null,
          cellHeight: null,
          directions: const ['front'],
          poses: null,
        ),
    ],
  );
}

({Map<String, dynamic> manifestJson, int cellCount}) _packSingleSprite({
  required _WorldSpriteInputSpec spec,
  required PackFormatMode formatMode,
  required bool requireNonEmptyAlpha,
  required BytesBuilder binBuilder,
  required List<String> directions,
}) {
  final decoded = decodePng(spec.sheetFile!.readAsBytesSync());
  final cellWidth = spec.cellWidth ?? decoded.width;
  final cellHeight = spec.cellHeight ?? decoded.height;
  if (cellWidth <= 0 || cellHeight <= 0) {
    throw FormatException(
      'Sprite "${spec.id}" has invalid cell size ${cellWidth}x$cellHeight',
    );
  }
  if (decoded.height < spec.directions.length * cellHeight) {
    throw FormatException(
      'Sprite "${spec.id}" sheet height ${decoded.height} is smaller than '
      '${spec.directions.length} * $cellHeight',
    );
  }

  final hasIndexedData = decoded.indices != null && decoded.paletteRgba != null;
  final WorldSpriteEncoding encoding = switch (formatMode) {
    PackFormatMode.rgba => WorldSpriteEncoding.rgbaRle,
    PackFormatMode.indexed =>
      hasIndexedData
          ? WorldSpriteEncoding.indexedRle
          : throw FormatException(
              'Sprite "${spec.id}" (${spec.sheetFile!.path}) is not an indexed '
              'PNG, cannot pack with --format indexed',
            ),
    PackFormatMode.auto =>
      hasIndexedData
          ? WorldSpriteEncoding.indexedRle
          : WorldSpriteEncoding.rgbaRle,
  };

  final poses =
      spec.poses ??
      const [
        _PoseSpec(
          id: 'default',
          fps: 1,
          frameCount: 1,
          frameDurationMs: 1000,
          loop: false,
          startColumn: 0,
          anchorsByDir: {},
        ),
      ];

  final cellSize = cellWidth * cellHeight;
  var maxUsedIndex = 0;
  var totalCells = 0;
  final posesJson = <String, dynamic>{};

  for (final pose in poses) {
    if ((pose.startColumn + pose.frameCount) * cellWidth > decoded.width) {
      throw FormatException(
        'Sprite "${spec.id}" pose "${pose.id}" exceeds sheet width '
        '${decoded.width} (startColumn=${pose.startColumn}, '
        'frameCount=${pose.frameCount}, cellWidth=$cellWidth)',
      );
    }

    final poseDirectionsJson = <String, dynamic>{};
    for (final dirId in directions) {
      final dirAnchors = pose.anchorsByDir[dirId];
      final framesJson = <Map<String, dynamic>>[];
      final srcY0 = spec.directions.indexOf(dirId) * cellHeight;

      for (var frameIndex = 0; frameIndex < pose.frameCount; frameIndex++) {
        final srcX0 = (pose.startColumn + frameIndex) * cellWidth;

        var opaquePixels = 0;
        var minX = cellWidth;
        var minY = cellHeight;
        var maxX = -1;
        var maxY = -1;

        late final Uint8List encodedCell;
        if (encoding == WorldSpriteEncoding.indexedRle) {
          final srcIndices = decoded.indices!;
          final srcPalette = decoded.paletteRgba!;
          final cellIndices = Uint8List(cellSize);
          for (var y = 0; y < cellHeight; y++) {
            final rowStart = (srcY0 + y) * decoded.width + srcX0;
            for (var x = 0; x < cellWidth; x++) {
              final idx = srcIndices[rowStart + x];
              if (idx >= srcPalette.length) {
                throw FormatException(
                  'Sprite "${spec.id}" pose "${pose.id}" dir "$dirId" frame '
                  '$frameIndex references out-of-range palette index $idx '
                  '(palette length ${srcPalette.length})',
                );
              }
              if (idx > maxUsedIndex) {
                maxUsedIndex = idx;
              }
              cellIndices[y * cellWidth + x] = idx;
              if (rgbaA(srcPalette[idx]) > 0) {
                opaquePixels++;
                if (x < minX) minX = x;
                if (y < minY) minY = y;
                if (x > maxX) maxX = x;
                if (y > maxY) maxY = y;
              }
            }
          }
          encodedCell = encodeIndexedRle(cellIndices);
        } else {
          final srcRgba = decoded.rgba;
          final cellRgba = Uint8List(cellSize * 4);
          for (var y = 0; y < cellHeight; y++) {
            final rowStart = (srcY0 + y) * decoded.width + srcX0;
            for (var x = 0; x < cellWidth; x++) {
              final srcBase = (rowStart + x) * 4;
              final dstBase = (y * cellWidth + x) * 4;
              final r = srcRgba[srcBase];
              final g = srcRgba[srcBase + 1];
              final b = srcRgba[srcBase + 2];
              final a = srcRgba[srcBase + 3];
              cellRgba[dstBase] = r;
              cellRgba[dstBase + 1] = g;
              cellRgba[dstBase + 2] = b;
              cellRgba[dstBase + 3] = a;
              if (a > 0) {
                opaquePixels++;
                if (x < minX) minX = x;
                if (y < minY) minY = y;
                if (x > maxX) maxX = x;
                if (y > maxY) maxY = y;
              }
            }
          }
          encodedCell = encodeRgbaRle(cellRgba, cellSize);
        }

        if (requireNonEmptyAlpha && opaquePixels == 0) {
          throw FormatException(
            'Sprite "${spec.id}" pose "${pose.id}" dir "$dirId" frame '
            '$frameIndex has 0 opaque pixels',
          );
        }

        final anchorEntry =
            (dirAnchors != null && frameIndex < dirAnchors.length)
            ? dirAnchors[frameIndex]
            : null;
        final feetRaw = anchorEntry?['feet'];
        final double ax;
        final double ay;
        if (feetRaw is Map<String, dynamic>) {
          ax = _round2(_requireDouble(feetRaw['x'], 'feet.x'));
          ay = _round2(_requireDouble(feetRaw['y'], 'feet.y'));
        } else if (opaquePixels > 0) {
          ax = _round2((minX + maxX + 1) / 2.0);
          ay = maxY.toDouble();
        } else {
          ax = _round2(cellWidth / 2.0);
          ay = (cellHeight - 1).toDouble();
        }

        if (!ax.isFinite ||
            !ay.isFinite ||
            ax < 0 ||
            ax > cellWidth ||
            ay < 0 ||
            ay > cellHeight) {
          throw FormatException(
            'Sprite "${spec.id}" pose "${pose.id}" dir "$dirId" frame '
            '$frameIndex has out-of-bounds anchor ($ax, $ay) for '
            '${cellWidth}x$cellHeight',
          );
        }

        final bboxRaw = anchorEntry?['bbox2d'];
        final Map<String, int> bboxJson;
        if (bboxRaw is Map<String, dynamic>) {
          bboxJson = {
            'x': _requireInt(bboxRaw['x'], 'bbox2d.x'),
            'y': _requireInt(bboxRaw['y'], 'bbox2d.y'),
            'w': _requireInt(bboxRaw['width'], 'bbox2d.width'),
            'h': _requireInt(bboxRaw['height'], 'bbox2d.height'),
          };
        } else if (opaquePixels > 0) {
          bboxJson = {
            'x': minX,
            'y': minY,
            'w': maxX - minX + 1,
            'h': maxY - minY + 1,
          };
        } else {
          bboxJson = {'x': 0, 'y': 0, 'w': 0, 'h': 0};
        }

        final offset = binBuilder.length;
        binBuilder.add(encodedCell);
        totalCells++;

        framesJson.add({
          'offset': offset,
          'length': encodedCell.length,
          'ax': ax,
          'ay': ay,
          'bbox': bboxJson,
          'opaquePixels': opaquePixels,
        });
      }
      poseDirectionsJson[dirId] = framesJson;
    }

    posesJson[pose.id] = {
      'fps': pose.fps,
      'frameCount': pose.frameCount,
      'frameDurationMs': pose.frameDurationMs,
      'loop': pose.loop,
      'directions': poseDirectionsJson,
    };
  }

  final defaultPoseKey = posesJson.containsKey('default')
      ? 'default'
      : poses.first.id;
  final defaultPoseDirs =
      (posesJson[defaultPoseKey] as Map<String, dynamic>)['directions']
          as Map<String, dynamic>;
  final defaultDirKey = defaultPoseDirs.containsKey('front')
      ? 'front'
      : directions.first;
  final defaultCell =
      (defaultPoseDirs[defaultDirKey] as List<dynamic>).first
          as Map<String, dynamic>;

  final spriteJson = <String, dynamic>{
    'id': spec.id,
    'category': spec.category.id,
    'encoding': encoding.id,
    'cellWidth': cellWidth,
    'cellHeight': cellHeight,
    'ax': defaultCell['ax'],
    'ay': defaultCell['ay'],
    'directions': directions,
    'poses': posesJson,
  };

  if (encoding == WorldSpriteEncoding.indexedRle) {
    final srcPalette = decoded.paletteRgba!;
    spriteJson['palette'] = [
      for (var i = 0; i <= maxUsedIndex; i++) argbToAbgr(srcPalette[i]),
    ];
  }

  return (manifestJson: spriteJson, cellCount: totalCells);
}

List<String> _resolveTopLevelDirections(
  List<String>? manifestDirections,
  List<_WorldSpriteInputSpec> sprites,
) {
  if (manifestDirections != null && manifestDirections.isNotEmpty) {
    return manifestDirections;
  }
  const canonical = ['front', 'right', 'back', 'left'];
  final present = <String>{};
  for (final sprite in sprites) {
    present.addAll(sprite.directions);
  }
  final out = <String>[
    for (final dir in canonical)
      if (present.contains(dir)) dir,
  ];
  for (final sprite in sprites) {
    for (final dir in sprite.directions) {
      if (!out.contains(dir)) {
        out.add(dir);
      }
    }
  }
  return out;
}

double _round2(double value) => double.parse(value.toStringAsFixed(2));

dynamic _sortJsonKeys(dynamic value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final k in keys) k: _sortJsonKeys(value[k])};
  }
  if (value is List) return value.map(_sortJsonKeys).toList();
  return value;
}

Map<String, dynamic> _requireMap(Object? raw, String field) {
  if (raw is Map<String, dynamic>) return raw;
  throw FormatException('Expected object for "$field"');
}

int _requireInt(Object? raw, String field) {
  if (raw is int) return raw;
  if (raw is num && raw == raw.truncateToDouble()) return raw.toInt();
  throw FormatException('Expected integer for "$field", got $raw');
}

double _requireDouble(Object? raw, String field) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  throw FormatException('Expected finite number for "$field", got $raw');
}

bool _requireBool(Object? raw, String field) {
  if (raw is bool) return raw;
  throw FormatException('Expected boolean for "$field", got $raw');
}

String _requireString(Object? raw, String field) {
  if (raw is String && raw.isNotEmpty) return raw;
  throw FormatException('Expected non-empty string for "$field"');
}

List<String> _requireStringList(Object? raw, String field) {
  if (raw is! List || raw.isEmpty) {
    throw FormatException('Expected non-empty string list for "$field"');
  }
  final out = <String>[];
  for (var i = 0; i < raw.length; i++) {
    out.add(_requireString(raw[i], '$field[$i]'));
  }
  return out;
}
