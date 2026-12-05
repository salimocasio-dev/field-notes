import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// The six glTF-space bounds of a TPP1 prop, in meters (+Y up).
typedef TownPointBounds = ({
  double minX,
  double minY,
  double minZ,
  double maxX,
  double maxY,
  double maxZ,
});

/// The dominant signed glTF-space normal, in TPP1 wire order.
enum TownPointNormal {
  positiveX,
  negativeX,
  positiveY,
  negativeY,
  positiveZ,
  negativeZ,
}

/// One decoded glTF-space sample and its indices into the palette and normal table.
typedef TownPointSample = ({
  double x,
  double y,
  double z,
  int paletteIndex,
  TownPointNormal normal,
});

/// A validated, immutable TPP1 v1 point pack.
final class TownPointPack {
  TownPointPack._(this.palette, this._props);

  /// Reads TPP1 v1 or throws [FormatException]. Offsets are relative to [bytes],
  /// including when it is a view into a larger buffer.
  factory TownPointPack.read(Uint8List bytes) {
    const tableStart = 8 + 256 * 4;
    const recordTail = 6 * 4 + 2 * 4;
    const minRecord = 2 + 1 + recordTail;

    if (bytes.length < tableStart ||
        bytes[0] != 0x54 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x50 ||
        bytes[3] != 0x31) {
      throw const FormatException('Invalid TPP1 header');
    }
    final header = ByteData.sublistView(bytes);
    if (header.getUint16(4, Endian.little) != 1) {
      throw const FormatException('Unsupported TPP1 version');
    }
    final propCount = header.getUint16(6, Endian.little);
    final length = bytes.length;
    if (propCount == 0 ||
        propCount > (length - tableStart) ~/ (minRecord + _pointSize) ||
        length > math.min(25000 * propCount, 1500000)) {
      throw const FormatException('Invalid TPP1 prop count or file size');
    }

    // Retain one private copy. Props read only validated data, even if the caller
    // later reuses its buffer.
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final palette = Uint32List(256);
    for (var i = 0; i < palette.length; i++) {
      // The bytes are R, G, B, A, so reading LE yields engine 0xAABBGGRR.
      palette[i] = data.getUint32(8 + i * 4, Endian.little);
    }
    final colors = palette.asUnmodifiableView();
    final props = <String, TownPointProp>{};
    var cursor = tableStart;
    String? previous;
    for (var i = 0; i < propCount; i++) {
      if (length - cursor < minRecord) {
        throw FormatException('Truncated TPP1 table record', null, cursor);
      }
      final idLength = data.getUint16(cursor, Endian.little);
      cursor += 2;
      if (idLength == 0 || idLength > length - cursor - recordTail) {
        throw FormatException('Invalid TPP1 asset ID length', null, cursor);
      }
      final id = ascii.decode(
        Uint8List.sublistView(data, cursor, cursor + idLength),
      );
      if (previous != null && previous.compareTo(id) >= 0) {
        throw FormatException(
          'TPP1 asset IDs must be sorted and unique',
          null,
          cursor,
        );
      }
      previous = id;
      cursor += idLength;

      double bound(int i) => data.getFloat32(cursor + 4 * i, Endian.little);
      final minX = bound(0), minY = bound(1), minZ = bound(2);
      final maxX = bound(3), maxY = bound(4), maxZ = bound(5);
      if (!minX.isFinite ||
          !minY.isFinite ||
          !minZ.isFinite ||
          !maxX.isFinite ||
          !maxY.isFinite ||
          !maxZ.isFinite ||
          minX > maxX ||
          minY > maxY ||
          minZ > maxZ) {
        throw FormatException('Invalid TPP1 bounds for $id', null, cursor);
      }
      final offset = data.getUint32(cursor + 24, Endian.little);
      final count = data.getUint32(cursor + 28, Endian.little);
      cursor += recordTail;
      if (offset > length ||
          count == 0 ||
          count > (length - offset) ~/ _pointSize) {
        throw FormatException(
          'Invalid TPP1 payload range for $id',
          null,
          offset,
        );
      }
      props[id] = TownPointProp._(
        id,
        (
          minX: minX,
          minY: minY,
          minZ: minZ,
          maxX: maxX,
          maxY: maxY,
          maxZ: maxZ,
        ),
        colors,
        data,
        offset,
        count,
      );
    }

    for (final prop in props.values) {
      if (prop._offset != cursor) {
        throw FormatException(
          'Noncontiguous TPP1 payload for ${prop.assetId}',
          null,
          cursor,
        );
      }
      final b = prop.bounds;
      final zeroX = b.minX == b.maxX,
          zeroY = b.minY == b.maxY,
          zeroZ = b.minZ == b.maxZ;
      final end = cursor + prop.pointCount * _pointSize;
      for (; cursor < end; cursor += _pointSize) {
        final slot = data.getUint8(cursor + 3);
        if ((zeroX && data.getUint8(cursor) != 0) ||
            (zeroY && data.getUint8(cursor + 1) != 0) ||
            (zeroZ && data.getUint8(cursor + 2) != 0) ||
            slot < 22 ||
            (colors[slot] >>> 24) != 255 ||
            data.getUint8(cursor + 4) >= TownPointNormal.values.length) {
          throw FormatException(
            'Invalid TPP1 point for ${prop.assetId}',
            null,
            cursor,
          );
        }
      }
    }
    if (cursor != length) {
      throw FormatException('Trailing bytes after TPP1 payloads', null, cursor);
    }
    return TownPointPack._(colors, props);
  }

  /// The immutable shared palette in the engine's packed 0xAABBGGRR format.
  final Uint32List palette;
  final Map<String, TownPointProp> _props;

  /// Asset IDs in the order they appear in the table.
  Iterable<String> get assetIds => _props.keys;

  /// Looks up an asset by its exact, case-sensitive ID.
  TownPointProp? operator [](String assetId) => _props[assetId];
}

const _pointSize = 5;

/// One validated prop that keeps its samples packed until they are read.
final class TownPointProp {
  TownPointProp._(
    this.assetId,
    this.bounds,
    this.palette,
    this._data,
    this._offset,
    this.pointCount,
  );

  final String assetId;
  final TownPointBounds bounds;
  final Uint32List palette;
  final ByteData _data;
  final int _offset;
  final int pointCount;

  /// Decodes one sample using the glTF-space bounds and the TPP1 quantization.
  TownPointSample pointAt(int index) {
    RangeError.checkValidIndex(index, this, 'index', pointCount);
    final p = _offset + index * _pointSize;
    final b = bounds;
    return (
      x: b.minX + _data.getUint8(p) * (b.maxX - b.minX) / 255,
      y: b.minY + _data.getUint8(p + 1) * (b.maxY - b.minY) / 255,
      z: b.minZ + _data.getUint8(p + 2) * (b.maxZ - b.minZ) / 255,
      paletteIndex: _data.getUint8(p + 3),
      normal: TownPointNormal.values[_data.getUint8(p + 4)],
    );
  }
}
