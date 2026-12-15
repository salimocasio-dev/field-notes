import 'dart:io';
import 'dart:typed_data';

import 'png_codec.dart';
import 'rasterizer.dart';
import 'smooth_sampling.dart';

const smoothPngEncoding = 'rgba_png';
const smoothMaskEncoding = 'band_light_rgba8';

String smoothCellFilename(
  int row,
  int col,
  String layer, {
  bool mask = false,
}) => '${row}_${col}_$layer${mask ? '_mask' : ''}.png';

void checkBakeEncoding(Map root, bool smooth) {
  if (smooth) {
    final factor = root['ssaa'];
    if (root['version'] != 2 ||
        root['encoding'] != smoothPngEncoding ||
        factor is! int ||
        !supportedSsaa(factor)) {
      throw const FormatException('Expected a v2 --smooth or --ssaa bake');
    }
  } else if (root['version'] == 2 || root['encoding'] == smoothPngEncoding) {
    throw const FormatException('A v2 bake requires --smooth --angled');
  }
}

class SmoothBakePose {
  const SmoothBakePose({
    required this.startColumn,
    required this.frameCount,
    required this.fps,
    required this.frameDurationMs,
    required this.loop,
    required this.anchors,
  });

  final int startColumn;
  final int frameCount;
  final num fps;
  final num frameDurationMs;
  final bool loop;
  final Map<String, List<Map<String, dynamic>>> anchors;
}

/// A validated v2 grid. Each declared row, column and layer has a known PNG
/// path. PNG files are read one cell at a time as the packer consumes them.
class SmoothBakeAsset {
  SmoothBakeAsset(
    Directory root,
    this.id,
    Map<String, dynamic> entry, {
    required List<BakeDirection> views,
    required String category,
    required this.hasMask,
    bool hasHairLayers = false,
  }) {
    if (entry['category'] != category) {
      throw FormatException('$id must have category $category');
    }
    width = _integer(entry['cellWidth'], '$id.cellWidth', min: 1);
    height = _integer(entry['cellHeight'], '$id.cellHeight', min: 1);
    if (entry['cameraPitchDegrees'] != OrthoCamera.pitchDegrees) {
      throw FormatException(
        '$id must be baked at ${OrthoCamera.pitchDegrees}° pitch for --angled',
      );
    }
    final rows = entry['directions'];
    final yaws = _map(entry['directionYawDegrees'], '$id.directionYawDegrees');
    if (rows is! List ||
        rows.length != views.length ||
        rows.toSet().length != views.length ||
        yaws.length != views.length ||
        !views.every(
          (d) => rows.contains(d.id) && yaws[d.id] == d.yawDegrees,
        )) {
      throw FormatException('$id has invalid rows or direction yaw degrees');
    }
    directions = rows.cast<String>();
    final rawLayers = entry['layers'];
    layers = hasHairLayers ? const {'main', 'back', 'front'} : const {'main'};
    if (rawLayers is! List ||
        rawLayers.length != layers.length ||
        !layers.every(rawLayers.contains)) {
      throw FormatException('$id must have layers $layers');
    }
    if (hasMask
        ? entry['maskEncoding'] != smoothMaskEncoding
        : entry.containsKey('maskEncoding')) {
      throw FormatException('$id has an invalid mask encoding');
    }
    final path = entry['cellDirectory'];
    if (path is! String ||
        path.split('/').any((s) => s.isEmpty || s == '.' || s == '..') ||
        path.contains('\\') ||
        path.contains(':')) {
      throw FormatException('$id has an invalid cellDirectory');
    }
    directory = Directory('${root.path}/$path');
    final rawPoses = _map(entry['poses'], '$id.poses');
    if (rawPoses.isEmpty) throw FormatException('$id must have a pose');
    poses = {
      for (final e in rawPoses.entries)
        e.key: _parsePose(e.key, _map(e.value, '$id.${e.key}')),
    };
    final sorted = poses.values.toList()
      ..sort((a, b) => a.startColumn.compareTo(b.startColumn));
    var column = 0;
    for (final pose in sorted) {
      if (pose.startColumn != column) {
        throw FormatException('$id has missing or overlapping pose columns');
      }
      column += pose.frameCount;
    }
  }

  final String id;
  final bool hasMask;
  late final int width;
  late final int height;
  late final List<String> directions;
  late final Directory directory;
  late final Set<String> layers;
  late final Map<String, SmoothBakePose> poses;

  SmoothBakePose needPose(String pose) =>
      poses[pose] ?? (throw FormatException('$id has no pose $pose'));

  SmoothBakePose _parsePose(String name, Map<String, dynamic> raw) {
    final label = '$id.$name';
    final start = _integer(raw['startColumn'], '$label.startColumn');
    final count = _integer(raw['frameCount'], '$label.frameCount', min: 1);
    final fps = _finite(raw['fps'], '$label.fps');
    final duration = _finite(raw['frameDurationMs'], '$label.frameDurationMs');
    final loop = raw['loop'];
    if (fps <= 0 || duration <= 0 || loop is! bool) {
      throw FormatException('$label has invalid timing or loop flag');
    }
    final anchors = _map(raw['anchors'], '$label.anchors');
    if (anchors.length != directions.length) {
      throw FormatException('$label must have anchors for every row');
    }
    return SmoothBakePose(
      startColumn: start,
      frameCount: count,
      fps: fps,
      frameDurationMs: duration,
      loop: loop,
      anchors: {
        for (final dir in directions)
          dir: _parseFrames(anchors[dir], count, '$label.$dir'),
      },
    );
  }

  List<Map<String, dynamic>> _parseFrames(
    Object? raw,
    int count,
    String label,
  ) {
    if (raw is! List || raw.length != count) {
      throw FormatException('$label must have $count frame anchors');
    }
    return [
      for (var i = 0; i < raw.length; i++)
        _parseAnchors(_map(raw[i], '$label[$i]'), '$label[$i]'),
    ];
  }

  Map<String, dynamic> _parseAnchors(Map<String, dynamic> data, String label) {
    for (final point in ['feet', 'head', 'handLeft', 'handRight']) {
      final xy = _map(data[point], '$label.$point');
      final x = _finite(xy['x'], '$label.$point.x');
      final y = _finite(xy['y'], '$label.$point.y');
      if (point == 'feet' && (x < 0 || x > width || y < 0 || y > height)) {
        throw FormatException('$label has an out-of-bounds feet anchor');
      }
    }
    if (_finite(data['headRadiusPx'], '$label.headRadiusPx') < 0) {
      throw FormatException('$label has a negative head radius');
    }
    final bbox = _map(data['bbox2d'], '$label.bbox2d');
    final x = _integer(bbox['x'], '$label.bbox2d.x');
    final y = _integer(bbox['y'], '$label.bbox2d.y');
    final w = _integer(bbox['width'], '$label.bbox2d.width');
    final h = _integer(bbox['height'], '$label.bbox2d.height');
    if (x + w > width || y + h > height) {
      throw FormatException('$label has a visible box outside its cell');
    }
    return data;
  }

  SmoothPngCell cell(
    String pose,
    String dir,
    int frame, {
    String layer = 'main',
  }) {
    final row = directions.indexOf(dir);
    final spec = needPose(pose);
    if (row < 0 ||
        frame < 0 ||
        frame >= spec.frameCount ||
        !layers.contains(layer)) {
      throw FormatException('$id has no $layer cell for $pose/$dir/$frame');
    }
    final col = spec.startColumn + frame;
    final filename = smoothCellFilename(row, col, layer);
    final color = _read(filename);
    final visible = rgbaBounds(color, width);
    if (layer == 'main') {
      final bbox = spec.anchors[dir]![frame]['bbox2d'] as Map;
      final rect = visible.rect;
      if (bbox['x'] != rect.x ||
          bbox['y'] != rect.y ||
          bbox['width'] != rect.width ||
          bbox['height'] != rect.height) {
        throw FormatException(
          '$id $pose/$dir/$frame has a mismatched visible box',
        );
      }
    }

    Uint8List? mask;
    if (hasMask) {
      final maskFilename = smoothCellFilename(row, col, layer, mask: true);
      mask = _read(maskFilename);
      for (var i = 0; i < mask.length; i += 4) {
        final band = mask[i];
        if (band > smoothAccentBand ||
            mask[i + 2] != 0 ||
            mask[i + 3] != 255 ||
            (color[i + 3] == 0 && band != smoothFixedBand)) {
          throw FormatException(
            '$id has invalid band/light data in $maskFilename',
          );
        }
      }
    }
    _checkCropPadding(color, mask, visible.rect, filename);

    return SmoothPngCell(
      color: color,
      mask: mask,
      width: width,
      height: height,
      visible: visible,
    );
  }

  void _checkCropPadding(
    Uint8List color,
    Uint8List? mask,
    PixelRect crop,
    String filename,
  ) {
    void checkRange(int start, int end) {
      for (var i = start; i < end; i += 4) {
        if ((color[i] | color[i + 1] | color[i + 2]) != 0 ||
            (mask != null && mask[i + 1] != 0)) {
          throw FormatException(
            '$id has noncanonical crop padding in $filename',
          );
        }
      }
    }

    for (var y = 0; y < height; y++) {
      final start = y * width * 4;
      final end = start + width * 4;
      if (y < crop.y || y >= crop.y + crop.height) {
        checkRange(start, end);
      } else {
        checkRange(start, start + crop.x * 4);
        checkRange(start + (crop.x + crop.width) * 4, end);
      }
    }
  }

  Uint8List _read(String filename) {
    final file = File('${directory.path}/$filename');
    if (!file.existsSync()) {
      throw FormatException('Missing smooth cell ${file.path}');
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length < 33 ||
        ByteData.sublistView(bytes).getUint32(16) != width ||
        ByteData.sublistView(bytes).getUint32(20) != height) {
      throw FormatException(
        '$id needs ${width}x$height PNG cells: ${file.path}',
      );
    }
    try {
      return decodePng(bytes, strictRgba: true).rgba;
    } on FormatException catch (error) {
      throw FormatException('${file.path}: ${error.message}');
    }
  }
}

class SmoothPngCell {
  const SmoothPngCell({
    required this.color,
    required this.mask,
    required this.width,
    required this.height,
    required this.visible,
  });

  final Uint8List color;
  final Uint8List? mask;
  final int width;
  final int height;
  final ({PixelRect rect, int count}) visible;

  Uint8List _crop(Uint8List pixels, PixelRect rect) {
    final stride = rect.width * 4;
    final cropped = Uint8List(stride * rect.height);
    for (var y = 0; y < rect.height; y++) {
      final start = ((rect.y + y) * width + rect.x) * 4;
      cropped.setRange(y * stride, (y + 1) * stride, pixels, start);
    }
    return cropped;
  }
}

/// Writes v2 slices into one pack. Byte-identical PNGs share an offset.
class SmoothPackWriter {
  SmoothPackWriter(this._bin);

  final BytesBuilder _bin;
  final _slices = <(int, int), List<({int offset, Uint8List bytes})>>{};

  int _appendPng(Uint8List png) {
    // The encoder's IDAT CRC precedes the 12-byte IEND chunk. Use it as a
    // lookup key and verify the whole PNG before reusing an offset.
    final crc = ByteData.sublistView(png).getUint32(png.length - 16);
    final matches = _slices.putIfAbsent((png.length, crc), () => []);
    for (final match in matches) {
      var i = 0;
      while (i < png.length && png[i] == match.bytes[i]) {
        i++;
      }
      if (i == png.length) return match.offset;
    }
    final offset = _bin.length;
    matches.add((offset: offset, bytes: png));
    _bin.add(png);
    return offset;
  }

  Map<String, int> append(
    SmoothPngCell cell, {
    bool blank = false,
    bool face = false,
  }) {
    final empty = blank || cell.visible.count == 0;
    final crop = empty
        ? const PixelRect(x: 0, y: 0, width: 1, height: 1)
        : cell.visible.rect;
    final color = empty ? Uint8List(4) : cell._crop(cell.color, crop);
    Uint8List encode(Uint8List rgba) =>
        encodeRgbaPng(crop.width, crop.height, rgba, optimizeSize: true);
    final colorBytes = encode(color);
    final offset = _appendPng(colorBytes);
    final sourceMask = cell.mask;
    Uint8List? maskBytes;
    if (sourceMask != null) {
      final pixels = empty
          ? Uint8List.fromList([0, 0, 0, 255])
          : cell._crop(sourceMask, crop);
      if (face) {
        for (var i = 0; i < pixels.length; i += 4) {
          if (pixels[i] == smoothAccentBand) pixels[i] = smoothHairBand;
        }
      }
      maskBytes = encode(pixels);
    }
    return {
      'offset': offset,
      'length': colorBytes.length,
      'width': cell.width,
      'height': cell.height,
      'cropX': crop.x,
      'cropY': crop.y,
      'cropWidth': crop.width,
      'cropHeight': crop.height,
      if (maskBytes != null) ...{
        'maskOffset': _appendPng(maskBytes),
        'maskLength': maskBytes.length,
      },
    };
  }
}

Map<String, dynamic> _map(Object? raw, String field) {
  if (raw is Map<String, dynamic>) return raw;
  throw FormatException('Expected an object for $field');
}

int _integer(Object? raw, String field, {int min = 0}) {
  if (raw is int && raw >= min) return raw;
  throw FormatException('Expected an integer >= $min for $field');
}

num _finite(Object? raw, String field) {
  if (raw is num && raw.isFinite) return raw;
  throw FormatException('Expected a finite number for $field');
}
