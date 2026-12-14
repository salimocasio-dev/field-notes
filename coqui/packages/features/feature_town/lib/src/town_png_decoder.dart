import 'dart:typed_data';

/// Decoded 8-bit RGBA PNG image with unpremultiplied straight RGBA bytes.
final class DecodedRgbaPng {
  const DecodedRgbaPng({
    required this.width,
    required this.height,
    required this.rgba,
  });

  final int width;
  final int height;
  final Uint8List rgba;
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

int _ieeeCrc32(Uint8List bytes, int start, int end) {
  var crc = 0xFFFFFFFF;
  for (var i = start; i < end; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Packs unpremultiplied `[r, g, b, a, ...]` bytes into `0xAABBGGRR` 32-bit
/// integers cleanly on both Dart VM and Dart Web.
Uint32List rgbaBytesToAbgr32(Uint8List rgba) {
  if (rgba.length % 4 != 0) {
    throw FormatException(
      'RGBA buffer length (${rgba.length}) must be a multiple of 4',
    );
  }
  final count = rgba.length ~/ 4;
  final out = Uint32List(count);
  for (var i = 0; i < count; i++) {
    final base = i * 4;
    final r = rgba[base];
    final g = rgba[base + 1];
    final b = rgba[base + 2];
    final a = rgba[base + 3];
    out[i] = ((a << 24) | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
  }
  return out;
}

/// Synchronously decodes an 8-bit non-interlaced RGBA PNG (`colorType == 6`)
/// without color-space conversion or alpha premultiplication.
DecodedRgbaPng decodeRgbaPng(
  Uint8List bytes, {
  int? expectedWidth,
  int? expectedHeight,
}) {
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
  var sawIhdr = false;
  var sawIend = false;
  final idatSlices = <Uint8List>[];
  var idatTotalLen = 0;

  while (offset < bytes.length) {
    if (offset + 12 > bytes.length) {
      throw const FormatException('Truncated PNG chunk header');
    }
    final chunkLen = bd.getUint32(offset);
    final t0 = bytes[offset + 4];
    final t1 = bytes[offset + 5];
    final t2 = bytes[offset + 6];
    final t3 = bytes[offset + 7];
    final dataStart = offset + 8;
    final dataEnd = dataStart + chunkLen;
    if (chunkLen > bytes.length || dataEnd + 4 > bytes.length) {
      throw const FormatException('Truncated PNG chunk data');
    }
    final expectedCrc = bd.getUint32(dataEnd);
    if (_ieeeCrc32(bytes, offset + 4, dataEnd) != expectedCrc) {
      final type = String.fromCharCodes([t0, t1, t2, t3]);
      throw FormatException('Invalid PNG CRC in chunk $type');
    }

    // IHDR = 73, 72, 68, 82
    if (t0 == 73 && t1 == 72 && t2 == 68 && t3 == 82) {
      if (sawIhdr || chunkLen != 13) {
        throw const FormatException('Invalid PNG IHDR chunk');
      }
      width = bd.getUint32(dataStart);
      height = bd.getUint32(dataStart + 4);
      final bitDepth = bytes[dataStart + 8];
      final colorType = bytes[dataStart + 9];
      final compression = bytes[dataStart + 10];
      final filter = bytes[dataStart + 11];
      final interlace = bytes[dataStart + 12];
      if (width <= 0 || height <= 0) {
        throw const FormatException('Invalid PNG dimensions');
      }
      if (bitDepth != 8 ||
          colorType != 6 ||
          compression != 0 ||
          filter != 0 ||
          interlace != 0) {
        throw const FormatException(
          'Expected an 8-bit non-interlaced RGBA PNG',
        );
      }
      if (expectedWidth != null && width != expectedWidth) {
        throw FormatException('Expected PNG width $expectedWidth, got $width');
      }
      if (expectedHeight != null && height != expectedHeight) {
        throw FormatException(
          'Expected PNG height $expectedHeight, got $height',
        );
      }
      sawIhdr = true;
    } else if (!sawIhdr) {
      throw const FormatException('PNG missing leading IHDR chunk');
    } else if (t0 == 73 && t1 == 68 && t2 == 65 && t3 == 84) {
      // IDAT = 73, 68, 65, 84
      if (chunkLen > 0) {
        idatSlices.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
        idatTotalLen += chunkLen;
      }
    } else if (t0 == 73 && t1 == 69 && t2 == 78 && t3 == 68) {
      // IEND = 73, 69, 78, 68
      if (chunkLen != 0) {
        throw const FormatException('Invalid non-empty PNG IEND chunk');
      }
      sawIend = true;
      offset = dataEnd + 4;
      break;
    }
    offset = dataEnd + 4;
  }

  if (!sawIhdr || !sawIend || idatTotalLen == 0) {
    throw const FormatException('Incomplete PNG (missing IHDR, IDAT, or IEND)');
  }

  final Uint8List zlibBytes;
  if (idatSlices.length == 1) {
    zlibBytes = idatSlices.first;
  } else {
    zlibBytes = Uint8List(idatTotalLen);
    var pos = 0;
    for (final slice in idatSlices) {
      zlibBytes.setRange(pos, pos + slice.length, slice);
      pos += slice.length;
    }
  }

  final stride = width * 4;
  final expectedRawLen = (1 + stride) * height;
  final raw = _decodeZlib(zlibBytes, expectedLength: expectedRawLen);
  if (raw.length != expectedRawLen) {
    throw FormatException(
      'Invalid RGBA PNG scanline length: expected $expectedRawLen, got ${raw.length}',
    );
  }

  final out = Uint8List(stride * height);
  var srcRowStart = 0;
  var dstRowStart = 0;
  for (var y = 0; y < height; y++) {
    final filterType = raw[srcRowStart];
    final scanStart = srcRowStart + 1;
    switch (filterType) {
      case 0:
        out.setRange(dstRowStart, dstRowStart + stride, raw, scanStart);
      case 1:
        for (var i = 0; i < stride; i++) {
          final left = i >= 4 ? out[dstRowStart + i - 4] : 0;
          out[dstRowStart + i] = (raw[scanStart + i] + left) & 0xFF;
        }
      case 2:
        if (y == 0) {
          out.setRange(dstRowStart, dstRowStart + stride, raw, scanStart);
        } else {
          final prevRowStart = dstRowStart - stride;
          for (var i = 0; i < stride; i++) {
            out[dstRowStart + i] =
                (raw[scanStart + i] + out[prevRowStart + i]) & 0xFF;
          }
        }
      case 3:
        final prevRowStart = dstRowStart - stride;
        for (var i = 0; i < stride; i++) {
          final left = i >= 4 ? out[dstRowStart + i - 4] : 0;
          final up = y > 0 ? out[prevRowStart + i] : 0;
          out[dstRowStart + i] =
              (raw[scanStart + i] + ((left + up) >> 1)) & 0xFF;
        }
      case 4:
        final prevRowStart = dstRowStart - stride;
        for (var i = 0; i < stride; i++) {
          final left = i >= 4 ? out[dstRowStart + i - 4] : 0;
          final up = y > 0 ? out[prevRowStart + i] : 0;
          final upLeft = (y > 0 && i >= 4) ? out[prevRowStart + i - 4] : 0;
          out[dstRowStart + i] =
              (raw[scanStart + i] + _paethPredictor(left, up, upLeft)) & 0xFF;
        }
      default:
        throw FormatException('Unsupported PNG scanline filter $filterType');
    }
    srcRowStart += 1 + stride;
    dstRowStart += stride;
  }

  return DecodedRgbaPng(width: width, height: height, rgba: out);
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

Uint8List _decodeZlib(Uint8List src, {required int expectedLength}) {
  if (src.length < 6) {
    throw const FormatException('Zlib stream too short');
  }
  final cmf = src[0];
  final flg = src[1];
  if ((cmf & 0x0F) != 8 || ((cmf >> 4) & 0x0F) > 7) {
    throw const FormatException('Unsupported zlib compression method');
  }
  if (((cmf << 8) | flg) % 31 != 0) {
    throw const FormatException('Invalid zlib header checksum');
  }
  if ((flg & 0x20) != 0) {
    throw const FormatException('Preset zlib dictionary is not supported');
  }

  final out = Uint8List(expectedLength);
  final reader = _DeflateBitReader(src, 2, src.length - 4);
  var outPos = 0;

  var bfinal = 0;
  do {
    bfinal = reader.readBits(1);
    final btype = reader.readBits(2);
    if (btype == 0) {
      reader.alignToByte();
      final len = reader.readAlignedUint16();
      final nlen = reader.readAlignedUint16();
      if ((len ^ 0xFFFF) != nlen) {
        throw const FormatException('Invalid stored DEFLATE block length');
      }
      if (outPos + len > expectedLength) {
        throw const FormatException('DEFLATE output exceeds expected size');
      }
      reader.readAlignedBytes(out, outPos, len);
      outPos += len;
    } else if (btype == 1) {
      outPos = _decodeCompressedBlock(
        reader,
        _fixedLitLenTable,
        _fixedDistTable,
        out,
        outPos,
        expectedLength,
      );
    } else if (btype == 2) {
      final (litLenTable, distTable) = _readDynamicTables(reader);
      outPos = _decodeCompressedBlock(
        reader,
        litLenTable,
        distTable,
        out,
        outPos,
        expectedLength,
      );
    } else {
      throw const FormatException('Reserved DEFLATE block type 3');
    }
  } while (bfinal == 0);

  // Verify Adler-32 checksum (last 4 bytes, big-endian).
  var s1 = 1;
  var s2 = 0;
  for (var i = 0; i < outPos; i++) {
    s1 += out[i];
    if (s1 >= 65521) s1 -= 65521;
    s2 += s1;
    if (s2 >= 65521) s2 -= 65521;
  }
  final expectedAdler = ((s2 << 16) | s1) & 0xFFFFFFFF;
  final tail = src.length - 4;
  final storedAdler =
      ((src[tail] << 24) |
          (src[tail + 1] << 16) |
          (src[tail + 2] << 8) |
          src[tail + 3]) &
      0xFFFFFFFF;
  if (expectedAdler != storedAdler) {
    throw const FormatException('Zlib Adler-32 checksum mismatch');
  }

  return outPos == expectedLength ? out : Uint8List.sublistView(out, 0, outPos);
}

const List<int> _codeLengthOrder = [
  16,
  17,
  18,
  0,
  8,
  7,
  9,
  6,
  10,
  5,
  11,
  4,
  12,
  3,
  13,
  2,
  14,
  1,
  15,
];

const List<int> _lengthBase = [
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  13,
  15,
  17,
  19,
  23,
  27,
  31,
  35,
  43,
  51,
  59,
  67,
  83,
  99,
  115,
  131,
  163,
  195,
  227,
  258,
];

const List<int> _lengthExtra = [
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  1,
  1,
  1,
  1,
  2,
  2,
  2,
  2,
  3,
  3,
  3,
  3,
  4,
  4,
  4,
  4,
  5,
  5,
  5,
  5,
  0,
];

const List<int> _distBase = [
  1,
  2,
  3,
  4,
  5,
  7,
  9,
  13,
  17,
  25,
  33,
  49,
  65,
  97,
  129,
  193,
  257,
  385,
  513,
  769,
  1025,
  1537,
  2049,
  3073,
  4097,
  6145,
  8193,
  12289,
  16385,
  24577,
];

const List<int> _distExtra = [
  0,
  0,
  0,
  0,
  1,
  1,
  2,
  2,
  3,
  3,
  4,
  4,
  5,
  5,
  6,
  6,
  7,
  7,
  8,
  8,
  9,
  9,
  10,
  10,
  11,
  11,
  12,
  12,
  13,
  13,
];

final _HuffmanTable _fixedLitLenTable = _buildFixedLitLenTable();
final _HuffmanTable _fixedDistTable = _buildFixedDistTable();

_HuffmanTable _buildFixedLitLenTable() {
  final lengths = Uint8List(288);
  lengths.fillRange(0, 144, 8);
  lengths.fillRange(144, 256, 9);
  lengths.fillRange(256, 280, 7);
  lengths.fillRange(280, 288, 8);
  return _HuffmanTable.fromLengths(lengths);
}

_HuffmanTable _buildFixedDistTable() {
  final lengths = Uint8List(32)..fillRange(0, 32, 5);
  return _HuffmanTable.fromLengths(lengths);
}

(_HuffmanTable, _HuffmanTable) _readDynamicTables(_DeflateBitReader reader) {
  final hlit = reader.readBits(5) + 257;
  final hdist = reader.readBits(5) + 1;
  final hclen = reader.readBits(4) + 4;
  if (hlit > 286 || hdist > 32) {
    throw const FormatException('Invalid dynamic Huffman alphabet size');
  }

  final clLengths = Uint8List(19);
  for (var i = 0; i < hclen; i++) {
    clLengths[_codeLengthOrder[i]] = reader.readBits(3);
  }
  final clTable = _HuffmanTable.fromLengths(clLengths);

  final total = hlit + hdist;
  final lengths = Uint8List(total);
  var i = 0;
  while (i < total) {
    final sym = clTable.decode(reader);
    if (sym < 16) {
      lengths[i++] = sym;
    } else {
      final int repeat;
      final int value;
      if (sym == 16) {
        if (i == 0) {
          throw const FormatException(
            'Invalid repeat code at start of lengths',
          );
        }
        value = lengths[i - 1];
        repeat = 3 + reader.readBits(2);
      } else if (sym == 17) {
        value = 0;
        repeat = 3 + reader.readBits(3);
      } else if (sym == 18) {
        value = 0;
        repeat = 11 + reader.readBits(7);
      } else {
        throw FormatException('Invalid code-length symbol $sym');
      }
      if (i + repeat > total) {
        throw const FormatException('Dynamic Huffman code lengths overflow');
      }
      lengths.fillRange(i, i + repeat, value);
      i += repeat;
    }
  }

  if (lengths[256] == 0) {
    throw const FormatException('DEFLATE block missing end-of-block symbol');
  }

  return (
    _HuffmanTable.fromLengths(Uint8List.sublistView(lengths, 0, hlit)),
    _HuffmanTable.fromLengths(Uint8List.sublistView(lengths, hlit, total)),
  );
}

int _decodeCompressedBlock(
  _DeflateBitReader reader,
  _HuffmanTable litLenTable,
  _HuffmanTable distTable,
  Uint8List out,
  int outPos,
  int expectedLength,
) {
  while (true) {
    final sym = litLenTable.decode(reader);
    if (sym < 256) {
      if (outPos >= expectedLength) {
        throw const FormatException('DEFLATE output exceeds expected size');
      }
      out[outPos++] = sym;
    } else if (sym == 256) {
      return outPos;
    } else {
      final lenIdx = sym - 257;
      if (lenIdx >= _lengthBase.length) {
        throw FormatException('Invalid DEFLATE length symbol $sym');
      }
      final length =
          _lengthBase[lenIdx] + reader.readBits(_lengthExtra[lenIdx]);
      final distSym = distTable.decode(reader);
      if (distSym >= _distBase.length) {
        throw FormatException('Invalid DEFLATE distance symbol $distSym');
      }
      final dist = _distBase[distSym] + reader.readBits(_distExtra[distSym]);
      if (dist <= 0 || dist > outPos) {
        throw FormatException('Invalid DEFLATE back-reference distance $dist');
      }
      if (outPos + length > expectedLength) {
        throw const FormatException('DEFLATE output exceeds expected size');
      }
      var srcIdx = outPos - dist;
      for (var k = 0; k < length; k++) {
        out[outPos++] = out[srcIdx++];
      }
    }
  }
}

final class _DeflateBitReader {
  _DeflateBitReader(this._src, this._pos, this._end);

  final Uint8List _src;
  int _pos;
  final int _end;
  int _bitBuf = 0;
  int _bitCount = 0;

  void ensureBits(int n) {
    while (_bitCount < n) {
      if (_pos >= _end) {
        throw const FormatException('Unexpected end of DEFLATE stream');
      }
      _bitBuf |= _src[_pos++] << _bitCount;
      _bitCount += 8;
    }
  }

  int peekBitsAllowShort(int n) {
    while (_bitCount < n && _pos < _end) {
      _bitBuf |= _src[_pos++] << _bitCount;
      _bitCount += 8;
    }
    return _bitBuf & ((1 << n) - 1);
  }

  void consumeBits(int n) {
    if (n > _bitCount) {
      throw const FormatException('Unexpected end of DEFLATE stream');
    }
    _bitBuf >>>= n;
    _bitCount -= n;
  }

  int readBits(int n) {
    if (n == 0) return 0;
    ensureBits(n);
    final val = _bitBuf & ((1 << n) - 1);
    _bitBuf >>>= n;
    _bitCount -= n;
    return val;
  }

  void alignToByte() {
    final drop = _bitCount & 7;
    if (drop > 0) {
      _bitBuf >>>= drop;
      _bitCount -= drop;
    }
  }

  int readAlignedUint16() {
    // Drain any buffered whole bytes first if aligned.
    if (_bitCount >= 16) {
      return readBits(16);
    }
    if (_bitCount == 8) {
      final lo = readBits(8);
      if (_pos >= _end) {
        throw const FormatException('Unexpected end of DEFLATE stream');
      }
      return lo | (_src[_pos++] << 8);
    }
    if (_pos + 2 > _end) {
      throw const FormatException('Unexpected end of DEFLATE stream');
    }
    final lo = _src[_pos++];
    final hi = _src[_pos++];
    return lo | (hi << 8);
  }

  void readAlignedBytes(Uint8List dst, int dstOffset, int length) {
    var outIdx = dstOffset;
    var remaining = length;
    while (_bitCount >= 8 && remaining > 0) {
      dst[outIdx++] = _bitBuf & 0xFF;
      _bitBuf >>>= 8;
      _bitCount -= 8;
      remaining--;
    }
    if (_pos + remaining > _end) {
      throw const FormatException('Unexpected end of DEFLATE stream');
    }
    if (remaining > 0) {
      dst.setRange(outIdx, outIdx + remaining, _src, _pos);
      _pos += remaining;
    }
  }
}

final class _HuffmanTable {
  _HuffmanTable._(
    this._fast,
    this._counts,
    this._symbols,
    this._maxBits,
    this._empty,
  );

  static const int _fastBits = 9;
  static const int _fastSize = 1 << _fastBits;

  final Int32List _fast;
  final Int32List _counts;
  final Int32List _symbols;
  final int _maxBits;
  final bool _empty;

  factory _HuffmanTable.fromLengths(Uint8List lengths) {
    const maxCodeBits = 15;
    final counts = Int32List(maxCodeBits + 1);
    var maxBits = 0;
    for (var i = 0; i < lengths.length; i++) {
      final len = lengths[i];
      if (len > maxCodeBits) {
        throw FormatException('Huffman code length $len exceeds 15');
      }
      if (len > 0) {
        counts[len]++;
        if (len > maxBits) maxBits = len;
      }
    }

    final fast = Int32List(_fastSize);
    if (maxBits == 0) {
      return _HuffmanTable._(fast, counts, Int32List(0), 0, true);
    }

    var left = 1;
    for (var len = 1; len <= maxCodeBits; len++) {
      left <<= 1;
      left -= counts[len];
      if (left < 0) {
        throw const FormatException('Oversubscribed Huffman code lengths');
      }
    }

    final offsets = Int32List(maxCodeBits + 1);
    var totalSyms = 0;
    for (var len = 1; len < maxCodeBits; len++) {
      totalSyms += counts[len];
      offsets[len + 1] = totalSyms;
    }
    totalSyms += counts[maxCodeBits];

    final symbols = Int32List(totalSyms);
    final nextCode = Int32List(maxCodeBits + 1);
    var code = 0;
    for (var bits = 1; bits <= maxCodeBits; bits++) {
      code = (code + counts[bits - 1]) << 1;
      nextCode[bits] = code;
    }

    for (var sym = 0; sym < lengths.length; sym++) {
      final len = lengths[sym];
      if (len == 0) continue;
      final idx = offsets[len]++;
      symbols[idx] = sym;
      if (len <= _fastBits) {
        final huffCode = nextCode[len]++;
        final rev = _reverseBits(huffCode, len);
        final entry = (len << 16) | sym;
        final step = 1 << len;
        for (var slot = rev; slot < _fastSize; slot += step) {
          fast[slot] = entry;
        }
      }
    }

    return _HuffmanTable._(fast, counts, symbols, maxBits, false);
  }

  static int _reverseBits(int v, int len) {
    var out = 0;
    for (var i = 0; i < len; i++) {
      out = (out << 1) | ((v >> i) & 1);
    }
    return out;
  }

  int decode(_DeflateBitReader reader) {
    if (_empty) {
      throw const FormatException('Cannot decode from empty Huffman table');
    }
    final peek = reader.peekBitsAllowShort(_fastBits);
    final fastEntry = _fast[peek];
    if (fastEntry != 0) {
      final len = fastEntry >>> 16;
      reader.consumeBits(len);
      return fastEntry & 0xFFFF;
    }

    var code = 0;
    var first = 0;
    var index = 0;
    for (var len = 1; len <= _maxBits; len++) {
      code |= reader.readBits(1);
      final count = _counts[len];
      if (code - count < first) {
        return _symbols[index + (code - first)];
      }
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw const FormatException('Invalid Huffman code in DEFLATE stream');
  }
}
