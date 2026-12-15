import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Packs 8-bit R, G, B, A channels into an integer `0xAARRGGBB`.
int rgba(int r, int g, int b, [int a = 255]) =>
    ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

int rgbaR(int c) => (c >> 16) & 0xFF;
int rgbaG(int c) => (c >> 8) & 0xFF;
int rgbaB(int c) => c & 0xFF;
int rgbaA(int c) => (c >> 24) & 0xFF;

class DecodedPng {
  const DecodedPng({
    required this.width,
    required this.height,
    required this.rgba,
    this.indices,
    this.paletteRgba,
  });

  final int width;
  final int height;
  final Uint8List rgba;
  final Uint8List? indices;
  final List<int>? paletteRgba;
}

const List<int> _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      if ((c & 1) != 0) {
        c = 0xEDB88320 ^ (c >>> 1);
      } else {
        c = c >>> 1;
      }
    }
    table[n] = c;
  }
  return table;
}

int ieeeCrc32(List<int> bytes, [int start = 0, int? end]) {
  final stop = end ?? bytes.length;
  var crc = 0xFFFFFFFF;
  for (var i = start; i < stop; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List _pngChunk(String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final out = Uint8List(12 + data.length);
  final bd = ByteData.sublistView(out);
  bd.setUint32(0, data.length);
  out.setRange(4, 8, typeBytes);
  out.setRange(8, 8 + data.length, data);
  final crc = ieeeCrc32(out, 4, 8 + data.length);
  bd.setUint32(8 + data.length, crc);
  return out;
}

Uint8List encodeRgbaPng(
  int width,
  int height,
  Uint8List rgbaBytes, {
  bool optimizeSize = false,
}) {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('PNG dimensions must be positive: ${width}x$height');
  }
  if (rgbaBytes.length < width * height * 4) {
    throw ArgumentError(
      'Expected ${width * height * 4} RGBA bytes, got ${rgbaBytes.length}',
    );
  }
  final stride = width * 4;
  final raw = Uint8List((1 + stride) * height);
  // Row scores estimate entropy, but changing filters can break repeated
  // strings between rows. Compare whole-image predictors on final packs only.
  final fixed = optimizeSize
      ? List.generate(5, (_) => Uint8List(raw.length))
      : const <Uint8List>[];
  final candidates = List.generate(4, (_) => Uint8List(stride));
  final [sub, up, average, paeth] = candidates;
  for (
    var src = 0, dst = 0;
    src < stride * height;
    src += stride, dst += stride + 1
  ) {
    var noneScore = 0,
        subScore = 0,
        upScore = 0,
        averageScore = 0,
        paethScore = 0;
    final previous = src - stride;
    for (var i = 0; i < stride; i++) {
      final value = rgbaBytes[src + i];
      final left = i >= 4 ? rgbaBytes[src + i - 4] : 0;
      final above = previous >= 0 ? rgbaBytes[previous + i] : 0;
      final upperLeft = previous >= 0 && i >= 4
          ? rgbaBytes[previous + i - 4]
          : 0;
      final subByte = (value - left) & 255;
      final upByte = (value - above) & 255;
      final averageByte = (value - ((left + above) >> 1)) & 255;
      final paethByte = (value - _paethPredictor(left, above, upperLeft)) & 255;
      sub[i] = subByte;
      up[i] = upByte;
      average[i] = averageByte;
      paeth[i] = paethByte;
      noneScore += _residualMagnitude(value);
      subScore += _residualMagnitude(subByte);
      upScore += _residualMagnitude(upByte);
      averageScore += _residualMagnitude(averageByte);
      paethScore += _residualMagnitude(paethByte);
    }
    for (var f = 0; f < fixed.length; f++) {
      fixed[f][dst] = f;
      fixed[f].setRange(
        dst + 1,
        dst + 1 + stride,
        f == 0 ? rgbaBytes : candidates[f - 1],
        f == 0 ? src : 0,
      );
    }
    // Break score ties in PNG filter order.
    final scores = [noneScore, subScore, upScore, averageScore, paethScore];
    var filter = 0;
    for (var i = 1; i < scores.length; i++) {
      if (scores[i] < scores[filter]) filter = i;
    }
    raw[dst] = filter;
    if (filter == 0) {
      raw.setRange(dst + 1, dst + 1 + stride, rgbaBytes, src);
    } else {
      raw.setRange(dst + 1, dst + 1 + stride, candidates[filter - 1]);
    }
  }
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final codec = ZLibCodec(level: 9);
  var compressed = codec.encode(raw);
  for (final candidate in fixed) {
    final encoded = codec.encode(candidate);
    if (encoded.length < compressed.length) compressed = encoded;
  }
  final out = BytesBuilder(copy: false)
    ..add(_pngSignature)
    ..add(_pngChunk('IHDR', Uint8List.sublistView(ihdr)))
    ..add(_pngChunk('IDAT', compressed))
    ..add(_pngChunk('IEND', const []));
  return out.toBytes();
}

// PNG filter residuals are bytes. Score their signed two's-complement values.
int _residualMagnitude(int byte) => byte < 128 ? byte : 256 - byte;

Uint8List encodeIndexedPng(
  int width,
  int height,
  Uint8List indices,
  List<int> paletteRgba,
) {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('PNG dimensions must be positive: ${width}x$height');
  }
  if (indices.length < width * height) {
    throw ArgumentError(
      'Expected ${width * height} index bytes, got ${indices.length}',
    );
  }
  if (paletteRgba.isEmpty || paletteRgba.length > 256) {
    throw ArgumentError(
      'Indexed PNG palette must have 1..256 entries, got ${paletteRgba.length}',
    );
  }

  final raw = Uint8List((1 + width) * height);
  for (var y = 0; y < height; y++) {
    final dst = y * (1 + width);
    raw[dst] = 0;
    final src = y * width;
    raw.setRange(dst + 1, dst + 1 + width, indices, src);
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 3)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);

  final plte = Uint8List(paletteRgba.length * 3);
  var lastAlphaIndex = -1;
  for (var i = 0; i < paletteRgba.length; i++) {
    final c = paletteRgba[i];
    plte[i * 3] = rgbaR(c);
    plte[i * 3 + 1] = rgbaG(c);
    plte[i * 3 + 2] = rgbaB(c);
    if (rgbaA(c) < 255) {
      lastAlphaIndex = i;
    }
  }

  final compressed = ZLibCodec(level: 6).encode(raw);
  final out = BytesBuilder(copy: false)
    ..add(_pngSignature)
    ..add(_pngChunk('IHDR', Uint8List.sublistView(ihdr)))
    ..add(_pngChunk('PLTE', plte));

  if (lastAlphaIndex >= 0) {
    final trns = Uint8List(lastAlphaIndex + 1);
    for (var i = 0; i <= lastAlphaIndex; i++) {
      trns[i] = rgbaA(paletteRgba[i]);
    }
    out.add(_pngChunk('tRNS', trns));
  }

  out
    ..add(_pngChunk('IDAT', compressed))
    ..add(_pngChunk('IEND', const []));
  return out.toBytes();
}

DecodedPng decodePng(Uint8List bytes, {bool strictRgba = false}) {
  if (bytes.length < 8) {
    throw const FormatException('PNG too short');
  }
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != _pngSignature[i]) {
      throw const FormatException('Invalid PNG signature');
    }
  }

  final bd = ByteData.sublistView(bytes);
  var offset = 8;
  var width = 0;
  var height = 0;
  var bitDepth = 0;
  var colorType = 0;
  var interlaceMethod = 0;
  var sawIhdr = false;
  var sawIend = false;
  Uint8List? plteBytes;
  Uint8List? trnsBytes;
  final idatBuilder = BytesBuilder(copy: false);

  while (offset + 12 <= bytes.length) {
    final chunkLen = bd.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    final dataStart = offset + 8;
    final dataEnd = dataStart + chunkLen;
    if (dataEnd + 4 > bytes.length) {
      throw FormatException('Truncated PNG chunk $type');
    }
    if (strictRgba &&
        ((!sawIhdr && type != 'IHDR') ||
            (sawIhdr && type == 'IHDR') ||
            ieeeCrc32(bytes, offset + 4, dataEnd) != bd.getUint32(dataEnd))) {
      throw FormatException('Invalid PNG chunk $type');
    }
    if (type == 'IHDR') {
      if (chunkLen < 13) {
        throw const FormatException('Invalid IHDR length');
      }
      width = bd.getUint32(dataStart);
      height = bd.getUint32(dataStart + 4);
      bitDepth = bytes[dataStart + 8];
      colorType = bytes[dataStart + 9];
      final compression = bytes[dataStart + 10];
      final filter = bytes[dataStart + 11];
      interlaceMethod = bytes[dataStart + 12];
      if (compression != 0 || filter != 0) {
        throw FormatException('Unsupported PNG compression/filter');
      }
      if (interlaceMethod != 0 && interlaceMethod != 1) {
        throw FormatException('Unsupported PNG interlace $interlaceMethod');
      }
      if (strictRgba &&
          (chunkLen != 13 ||
              bitDepth != 8 ||
              colorType != 6 ||
              interlaceMethod != 0)) {
        throw const FormatException('Expected an 8-bit noninterlaced RGBA PNG');
      }
      sawIhdr = true;
    } else if (type == 'PLTE') {
      plteBytes = Uint8List.sublistView(bytes, dataStart, dataEnd);
    } else if (type == 'tRNS') {
      trnsBytes = Uint8List.sublistView(bytes, dataStart, dataEnd);
    } else if (type == 'IDAT') {
      idatBuilder.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
    } else if (type == 'IEND') {
      sawIend = chunkLen == 0 && dataEnd + 4 == bytes.length;
      break;
    }
    offset = dataEnd + 4;
  }

  if (!sawIhdr || width <= 0 || height <= 0) {
    throw const FormatException('Missing or invalid PNG IHDR');
  }

  if (strictRgba && (!sawIend || idatBuilder.isEmpty)) {
    throw const FormatException('Expected a complete PNG with IDAT and IEND');
  }

  final channels = switch (colorType) {
    0 => 1,
    2 => 3,
    3 => 1,
    4 => 2,
    6 => 4,
    _ => throw FormatException('Unsupported PNG colorType $colorType'),
  };

  final decompressed = Uint8List.fromList(zlib.decode(idatBuilder.takeBytes()));
  if (strictRgba && decompressed.length != (width * 4 + 1) * height) {
    throw const FormatException('Invalid RGBA PNG scanline length');
  }
  final bpp = math.max(1, (channels * bitDepth) ~/ 8);

  List<int>? paletteRgba;
  if (colorType == 3) {
    if (plteBytes == null) {
      throw const FormatException('Indexed PNG missing PLTE');
    }
    final count = plteBytes.length ~/ 3;
    paletteRgba = List<int>.generate(count, (i) {
      final r = plteBytes![i * 3];
      final g = plteBytes[i * 3 + 1];
      final b = plteBytes[i * 3 + 2];
      final a = (trnsBytes != null && i < trnsBytes.length)
          ? trnsBytes[i]
          : 255;
      return rgba(r, g, b, a);
    });
  }

  final outRgba = Uint8List(width * height * 4);
  final outIndices = colorType == 3 ? Uint8List(width * height) : null;

  int? trnsGray;
  if (colorType == 0 && trnsBytes != null && trnsBytes.length >= 2) {
    trnsGray = (trnsBytes[0] << 8) | trnsBytes[1];
  }
  int? trnsR, trnsG, trnsB;
  if (colorType == 2 && trnsBytes != null && trnsBytes.length >= 6) {
    trnsR = (trnsBytes[0] << 8) | trnsBytes[1];
    trnsG = (trnsBytes[2] << 8) | trnsBytes[3];
    trnsB = (trnsBytes[4] << 8) | trnsBytes[5];
  }

  void writePixel(int x, int y, Uint8List scanline, int pixelIdx) {
    final outIdx = (y * width + x) * 4;
    if (colorType == 3) {
      final idxVal = _readSample(scanline, pixelIdx, bitDepth);
      outIndices![y * width + x] = idxVal;
      final c = idxVal < paletteRgba!.length ? paletteRgba[idxVal] : 0;
      outRgba[outIdx] = rgbaR(c);
      outRgba[outIdx + 1] = rgbaG(c);
      outRgba[outIdx + 2] = rgbaB(c);
      outRgba[outIdx + 3] = rgbaA(c);
    } else if (colorType == 0) {
      final rawGray = _readSample(scanline, pixelIdx, bitDepth);
      final g = _scaleSampleTo8(rawGray, bitDepth);
      final a = (trnsGray != null && rawGray == trnsGray) ? 0 : 255;
      outRgba[outIdx] = g;
      outRgba[outIdx + 1] = g;
      outRgba[outIdx + 2] = g;
      outRgba[outIdx + 3] = a;
    } else if (colorType == 2) {
      final rawR = _readSample(scanline, pixelIdx * 3, bitDepth);
      final rawG = _readSample(scanline, pixelIdx * 3 + 1, bitDepth);
      final rawB = _readSample(scanline, pixelIdx * 3 + 2, bitDepth);
      final a =
          (trnsR != null && rawR == trnsR && rawG == trnsG && rawB == trnsB)
          ? 0
          : 255;
      outRgba[outIdx] = _scaleSampleTo8(rawR, bitDepth);
      outRgba[outIdx + 1] = _scaleSampleTo8(rawG, bitDepth);
      outRgba[outIdx + 2] = _scaleSampleTo8(rawB, bitDepth);
      outRgba[outIdx + 3] = a;
    } else if (colorType == 4) {
      final rawG = _readSample(scanline, pixelIdx * 2, bitDepth);
      final rawA = _readSample(scanline, pixelIdx * 2 + 1, bitDepth);
      final g = _scaleSampleTo8(rawG, bitDepth);
      outRgba[outIdx] = g;
      outRgba[outIdx + 1] = g;
      outRgba[outIdx + 2] = g;
      outRgba[outIdx + 3] = _scaleSampleTo8(rawA, bitDepth);
    } else {
      outRgba[outIdx] = _scaleSampleTo8(
        _readSample(scanline, pixelIdx * 4, bitDepth),
        bitDepth,
      );
      outRgba[outIdx + 1] = _scaleSampleTo8(
        _readSample(scanline, pixelIdx * 4 + 1, bitDepth),
        bitDepth,
      );
      outRgba[outIdx + 2] = _scaleSampleTo8(
        _readSample(scanline, pixelIdx * 4 + 2, bitDepth),
        bitDepth,
      );
      outRgba[outIdx + 3] = _scaleSampleTo8(
        _readSample(scanline, pixelIdx * 4 + 3, bitDepth),
        bitDepth,
      );
    }
  }

  var srcPos = 0;
  if (interlaceMethod == 0) {
    final rowBytes = (width * channels * bitDepth + 7) ~/ 8;
    var prev = Uint8List(rowBytes);
    for (var y = 0; y < height; y++) {
      final filterType = decompressed[srcPos++];
      final curr = Uint8List.fromList(
        Uint8List.sublistView(decompressed, srcPos, srcPos + rowBytes),
      );
      srcPos += rowBytes;
      _unfilterRow(filterType, curr, prev, bpp);
      for (var x = 0; x < width; x++) {
        writePixel(x, y, curr, x);
      }
      prev = curr;
    }
  } else {
    const startX = [0, 4, 0, 2, 0, 1, 0];
    const startY = [0, 0, 4, 0, 2, 0, 1];
    const stepX = [8, 8, 4, 4, 2, 2, 1];
    const stepY = [8, 8, 8, 4, 4, 2, 2];
    for (var pass = 0; pass < 7; pass++) {
      if (width <= startX[pass] || height <= startY[pass]) continue;
      final passW = (width - startX[pass] + stepX[pass] - 1) ~/ stepX[pass];
      final passH = (height - startY[pass] + stepY[pass] - 1) ~/ stepY[pass];
      final rowBytes = (passW * channels * bitDepth + 7) ~/ 8;
      var prev = Uint8List(rowBytes);
      for (var py = 0; py < passH; py++) {
        final filterType = decompressed[srcPos++];
        final curr = Uint8List.fromList(
          Uint8List.sublistView(decompressed, srcPos, srcPos + rowBytes),
        );
        srcPos += rowBytes;
        _unfilterRow(filterType, curr, prev, bpp);
        final y = startY[pass] + py * stepY[pass];
        for (var px = 0; px < passW; px++) {
          final x = startX[pass] + px * stepX[pass];
          writePixel(x, y, curr, px);
        }
        prev = curr;
      }
    }
  }

  return DecodedPng(
    width: width,
    height: height,
    rgba: outRgba,
    indices: outIndices,
    paletteRgba: paletteRgba,
  );
}

int _readSample(Uint8List row, int sampleIdx, int bitDepth) {
  if (bitDepth == 8) {
    return row[sampleIdx];
  } else if (bitDepth == 16) {
    final i = sampleIdx * 2;
    return (row[i] << 8) | row[i + 1];
  } else {
    final samplesPerByte = 8 ~/ bitDepth;
    final byteIdx = sampleIdx ~/ samplesPerByte;
    final sub = sampleIdx % samplesPerByte;
    final shift = 8 - bitDepth * (sub + 1);
    final mask = (1 << bitDepth) - 1;
    return (row[byteIdx] >> shift) & mask;
  }
}

int _scaleSampleTo8(int val, int bitDepth) {
  if (bitDepth == 8) return val;
  if (bitDepth == 16) return (val >> 8) & 0xFF;
  final maxVal = (1 << bitDepth) - 1;
  return (val * 255) ~/ maxVal;
}

void _unfilterRow(int filterType, Uint8List curr, Uint8List prev, int bpp) {
  switch (filterType) {
    case 0:
      return;
    case 1:
      for (var i = bpp; i < curr.length; i++) {
        curr[i] = (curr[i] + curr[i - bpp]) & 0xFF;
      }
      return;
    case 2:
      for (var i = 0; i < curr.length; i++) {
        curr[i] = (curr[i] + prev[i]) & 0xFF;
      }
      return;
    case 3:
      for (var i = 0; i < curr.length; i++) {
        final a = i >= bpp ? curr[i - bpp] : 0;
        final b = prev[i];
        curr[i] = (curr[i] + ((a + b) >> 1)) & 0xFF;
      }
      return;
    case 4:
      for (var i = 0; i < curr.length; i++) {
        final a = i >= bpp ? curr[i - bpp] : 0;
        final b = prev[i];
        final c = i >= bpp ? prev[i - bpp] : 0;
        curr[i] = (curr[i] + _paethPredictor(a, b, c)) & 0xFF;
      }
      return;
    default:
      throw FormatException('Unsupported PNG filter type $filterType');
  }
}

int _paethPredictor(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}
