import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';
import 'palette.dart';
import 'png_codec.dart';
import 'skeleton.dart';

const defaultPointDensity = 2400.0;

const _headerBytes = 1032;
const _tableRecordBytes = 34;
const _pointBytes = 5;
const _averageBudgetBytes = 25000;
const _catalogBudgetBytes = 1500000;

/// Encodes TPP1 from local GLBs. Each callback must return the same GLB on
/// both passes. One model is decoded at a time, and candidate sample counts
/// are bounded by the file budget before sampling begins.
Uint8List encodePointPack(
  Map<String, Uint8List Function()> props, {
  double density = defaultPointDensity,
}) {
  if (!density.isFinite || density <= 0) {
    throw ArgumentError.value(
      density,
      'density',
      'Must be finite and positive',
    );
  }
  if (props.isEmpty || props.length > 0xffff) {
    throw const FormatException('TPP1 requires between 1 and 65535 props');
  }
  final ids = props.keys.toList()..sort();
  var tableEnd = _headerBytes;
  for (final id in ids) {
    if (id.isEmpty || id.length > 0xffff || id.codeUnits.any((c) => c > 0x7f)) {
      throw const FormatException(
        'TPP1 asset IDs must contain 1..65535 ASCII bytes',
      );
    }
    tableEnd += _tableRecordBytes + id.length;
  }
  final budget = math.min(
    _averageBudgetBytes * ids.length,
    _catalogBudgetBytes,
  );
  final pointCapacity = (budget - tableEnd) ~/ _pointBytes;
  if (pointCapacity < ids.length) {
    throw FormatException(
      'TPP1 mandatory header, table and one point per prop exceed the '
      '$budget-byte budget',
    );
  }

  final areas = <double>[];
  var totalArea = 0.0;
  for (final id in ids) {
    final (_, pose) = _loadProp(id, props[id]!, decodeImages: false);
    var area = 0.0;
    for (final triangle in _triangles(pose)) {
      area += triangle.area;
    }
    if (area <= 0) {
      throw FormatException('TPP1 prop "$id" has no nondegenerate triangles');
    }
    areas.add(area);
    totalArea += area;
  }

  final extraCapacity = pointCapacity - ids.length;
  final effectiveDensity = math.min(density, extraCapacity / totalArea);
  var remainingExtras = extraCapacity;
  final quantizer = FixedPaletteQuantizer();
  final baked = <({Bbox3d bounds, Uint8List samples})>[];
  var fileSize = tableEnd;
  for (var i = 0; i < ids.length; i++) {
    final id = ids[i];
    final extra = math.min(
      remainingExtras,
      (areas[i] * effectiveDensity).floor(),
    );
    remainingExtras -= extra;
    final (model, pose) = _loadProp(id, props[id]!, decodeImages: true);
    final measured = pose.metrics.bbox3d;
    // Quantize against the same float32 bounds the reader will reconstruct.
    final limits = Float32List.fromList([
      measured.min.x,
      measured.min.y,
      measured.min.z,
      measured.max.x,
      measured.max.y,
      measured.max.z,
    ]);
    final bounds = Bbox3d(
      min: Vec3(limits[0], limits[1], limits[2]),
      max: Vec3(limits[3], limits[4], limits[5]),
    );
    final samples = _sample(
      model,
      pose,
      areas[i],
      extra + 1,
      bounds,
      quantizer,
    );
    if (samples.isEmpty) {
      throw FormatException('TPP1 prop "$id" has no sampleable opaque surface');
    }
    baked.add((bounds: bounds, samples: samples));
    fileSize += samples.length ~/ _sampleBytes * _pointBytes;
  }

  final palette = quantizer.buildPalette(TownPalettes.buildBasePalette());
  final bytes = Uint8List(fileSize);
  final out = ByteData.sublistView(bytes);
  const little = Endian.little;
  bytes.setRange(0, 4, 'TPP1'.codeUnits);
  out.setUint16(4, 1, little);
  out.setUint16(6, ids.length, little);
  for (var i = 0; i < palette.paletteRgba.length; i++) {
    final color = palette.paletteRgba[i];
    bytes.setAll(8 + i * 4, [
      rgbaR(color),
      rgbaG(color),
      rgbaB(color),
      rgbaA(color),
    ]);
  }

  var record = _headerBytes;
  var payload = tableEnd;
  for (var i = 0; i < ids.length; i++) {
    final id = ids[i];
    final (:bounds, :samples) = baked[i];
    final count = samples.length ~/ _sampleBytes;
    out.setUint16(record, id.length, little);
    record += 2;
    bytes.setRange(record, record + id.length, id.codeUnits);
    record += id.length;
    for (final v in [bounds.min, bounds.max]) {
      out.setFloat32(record, v.x, little);
      out.setFloat32(record + 4, v.y, little);
      out.setFloat32(record + 8, v.z, little);
      record += 12;
    }
    out.setUint32(record, payload, little);
    out.setUint32(record + 4, count, little);
    record += 8;
    for (var j = 0; j < samples.length; j += _sampleBytes) {
      bytes[payload++] = samples[j];
      bytes[payload++] = samples[j + 1];
      bytes[payload++] = samples[j + 2];
      bytes[payload++] = palette.indexForRgb(
        samples[j + 3],
        samples[j + 4],
        samples[j + 5],
      );
      bytes[payload++] = samples[j + 6];
    }
  }
  return bytes;
}

(GlbModel, EvaluatedPose) _loadProp(
  String id,
  Uint8List Function() read, {
  required bool decodeImages,
}) {
  final bytes = read();
  try {
    final model = loadGlb(bytes, decodeImages: decodeImages);
    final pose = SkeletonEvaluator(model).evaluateRest(sceneOnly: true);
    for (final p in pose.primitives) {
      if (p.positions.any((v) => !v.isFinite) ||
          p.indices.length % 3 != 0 ||
          p.indices.any((i) => i >= p.positions.length ~/ 3)) {
        throw const FormatException('invalid triangle geometry');
      }
      final uv = p.texCoords;
      if (uv != null &&
          (uv.length != p.positions.length ~/ 3 * 2 ||
              uv.any((v) => !v.isFinite))) {
        throw const FormatException('invalid texture coordinates');
      }
      final mat = model.materials[p.materialIndex];
      final base = mat.baseColorFactor;
      if (![
        base.x,
        base.y,
        base.z,
        base.w,
        mat.alphaCutoff,
      ].every((v) => v.isFinite)) {
        throw const FormatException('invalid material color or alpha cutoff');
      }
    }
    return (model, pose);
  } on FormatException catch (error) {
    throw FormatException('Invalid GLB for "$id": ${error.message}');
  } on ArgumentError catch (error) {
    throw FormatException('Invalid GLB data for "$id": $error');
  } on TypeError {
    throw FormatException('Invalid GLB field types for "$id"');
  } on StackOverflowError {
    throw FormatException('Invalid GLB node hierarchy for "$id"');
  }
}

class _Triangle {
  const _Triangle(
    this.primitive,
    this.i0,
    this.i1,
    this.i2,
    this.a,
    this.b,
    this.c,
    this.normal,
    this.area,
  );

  final SkinnedPrimitive primitive;
  final int i0, i1, i2;
  final Vec3 a, b, c, normal;
  final double area;
}

Iterable<_Triangle> _triangles(EvaluatedPose pose) sync* {
  for (final p in pose.primitives) {
    Vec3 vertex(int index) {
      final j = index * 3;
      return Vec3(p.positions[j], p.positions[j + 1], p.positions[j + 2]);
    }

    for (var t = 0; t < p.indices.length; t += 3) {
      final i0 = p.indices[t], i1 = p.indices[t + 1], i2 = p.indices[t + 2];
      final a = vertex(i0), b = vertex(i1), c = vertex(i2);
      final normal = (b - a).cross(c - a);
      final area = normal.length * 0.5;
      if (area > 0) yield _Triangle(p, i0, i1, i2, a, b, c, normal, area);
    }
  }
}

const _sampleBytes = 7; // XYZ, RGB, normal before palette quantization.

Uint8List _sample(
  GlbModel model,
  EvaluatedPose pose,
  double area,
  int count,
  Bbox3d bounds,
  FixedPaletteQuantizer quantizer,
) {
  final result = Uint8List(count * _sampleBytes);
  final size = bounds.size;
  var length = 0;

  void sampleStrata(int strata, {required bool findFirst}) {
    // Walking evenly spaced area strata gives large faces their proportional
    // share even when a neighboring face is split into many triangles.
    var index = 0;
    var areaEnd = 0.0;
    // Fixed PRNG with open-unit-interval draws for interior barycentric points.
    var state = findFirst ? 982451653 : 2463534242;
    double nextUnit() {
      state = (state ^ (state << 13)) & 0xffffffff;
      state ^= state >> 17;
      state = (state ^ (state << 5)) & 0xffffffff;
      return (state + 0.5) / 4294967296.0;
    }

    for (final triangle in _triangles(pose)) {
      areaEnd += triangle.area;
      final mat = model.materials[triangle.primitive.materialIndex];
      final uv = triangle.primitive.texCoords;
      final normal = _normalCode(triangle.normal);
      while (index < strata && ((index + 0.5) / strata) * area < areaEnd) {
        index++;
        final root = math.sqrt(nextUnit());
        final w0 = 1 - root;
        final w1 = root * nextUnit();
        final w2 = root - w1;

        double texCoord(int offset) => uv == null
            ? 0.0
            : w0 * uv[2 * triangle.i0 + offset] +
                  w1 * uv[2 * triangle.i1 + offset] +
                  w2 * uv[2 * triangle.i2 + offset];
        final (r, g, b, alpha) = sampleMaterialColor(
          mat,
          texCoord(0),
          texCoord(1),
        );
        if (!materialKeepsAlpha(mat, alpha)) continue;
        final p = triangle.a * w0 + triangle.b * w1 + triangle.c * w2;
        result[length++] = _quantize(p.x, bounds.min.x, size.x);
        result[length++] = _quantize(p.y, bounds.min.y, size.y);
        result[length++] = _quantize(p.z, bounds.min.z, size.z);
        result[length++] = r;
        result[length++] = g;
        result[length++] = b;
        result[length++] = normal;
        quantizer.recordRgb(r, g, b);
        if (findFirst) return;
      }
      if (index == strata) break;
    }
  }

  sampleStrata(count, findFirst: false);
  if (length == 0) {
    // A sparse alpha mask can miss every initial stratum at low density.
    sampleStrata(math.min(4096, math.max(64, count * 4)), findFirst: true);
  }
  return Uint8List.sublistView(result, 0, length);
}

int _quantize(double value, double min, double extent) =>
    extent == 0 ? 0 : (255 * (value - min) / extent).round().clamp(0, 255);

int _normalCode(Vec3 n) {
  final x = n.x.abs(), y = n.y.abs(), z = n.z.abs();
  if (x >= y && x >= z) return n.x >= 0 ? 0 : 1;
  if (y >= z) return n.y >= 0 ? 2 : 3;
  return n.z >= 0 ? 4 : 5;
}
