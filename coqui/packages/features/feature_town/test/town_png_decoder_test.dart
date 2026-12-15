import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:feature_town/src/town_png_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (0xEDB88320 ^ (crc >>> 1)) : (crc >>> 1);
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

int _adler32(List<int> bytes) {
  var s1 = 1;
  var s2 = 0;
  for (final b in bytes) {
    s1 = (s1 + b) % 65521;
    s2 = (s2 + s1) % 65521;
  }
  return ((s2 << 16) | s1) & 0xFFFFFFFF;
}

List<int> _u32be(int v) => [
  (v >>> 24) & 0xFF,
  (v >>> 16) & 0xFF,
  (v >>> 8) & 0xFF,
  v & 0xFF,
];

Uint8List _chunk(String type, List<int> data) {
  final t = ascii.encode(type);
  final body = <int>[...t, ...data];
  final crc = _crc32(body);
  return Uint8List.fromList([..._u32be(data.length), ...body, ..._u32be(crc)]);
}

Uint8List _buildPngWithZlib(int width, int height, List<int> zlibBytes) {
  final ihdr = <int>[
    ..._u32be(width),
    ..._u32be(height),
    8, // bit depth
    6, // color type RGBA
    0, // compression
    0, // filter
    0, // interlace
  ];
  return Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ..._chunk('IHDR', ihdr),
    ..._chunk('IDAT', zlibBytes),
    ..._chunk('IEND', const <int>[]),
  ]);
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

Uint8List _encodeFilteredScanlines(
  int width,
  int height,
  Uint8List rgba,
  List<int> filterPerRow,
) {
  final rowBytes = width * 4;
  final out = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    final filter = filterPerRow[y];
    out.addByte(filter);
    final rowStart = y * rowBytes;
    final prevStart = (y - 1) * rowBytes;
    for (var x = 0; x < rowBytes; x++) {
      final raw = rgba[rowStart + x];
      final left = x >= 4 ? rgba[rowStart + x - 4] : 0;
      final up = y > 0 ? rgba[prevStart + x] : 0;
      final upLeft = (y > 0 && x >= 4) ? rgba[prevStart + x - 4] : 0;
      final encoded = switch (filter) {
        0 => raw,
        1 => (raw - left) & 0xFF,
        2 => (raw - up) & 0xFF,
        3 => (raw - ((left + up) >> 1)) & 0xFF,
        4 => (raw - _paethPredictor(left, up, upLeft)) & 0xFF,
        _ => throw ArgumentError('Unsupported test filter: $filter'),
      };
      out.addByte(encoded);
    }
  }
  return out.toBytes();
}

Uint8List _storedZlib(Uint8List raw) {
  // Single non-compressed DEFLATE block (BFINAL=1, BTYPE=00) if <= 65535 bytes.
  final len = raw.length;
  final nlen = (~len) & 0xFFFF;
  final adler = _adler32(raw);
  return Uint8List.fromList([
    0x78,
    0x01,
    0x01, // BFINAL=1, BTYPE=00
    len & 0xFF,
    (len >> 8) & 0xFF,
    nlen & 0xFF,
    (nlen >> 8) & 0xFF,
    ...raw,
    ..._u32be(adler),
  ]);
}

/// Minimal bit-writer (LSB first within bytes, DEFLATE convention) for fixed
/// Huffman (BTYPE=01) tests.
class _BitWriter {
  final List<int> bytes = [];
  int _cur = 0;
  int _bitPos = 0;

  void writeBitsLsb(int value, int count) {
    for (var i = 0; i < count; i++) {
      if (((value >> i) & 1) != 0) {
        _cur |= (1 << _bitPos);
      }
      _bitPos++;
      if (_bitPos == 8) {
        bytes.add(_cur);
        _cur = 0;
        _bitPos = 0;
      }
    }
  }

  void writeCodeMsb(int code, int len) {
    for (var i = len - 1; i >= 0; i--) {
      writeBitsLsb((code >> i) & 1, 1);
    }
  }

  Uint8List finish() {
    if (_bitPos > 0) {
      bytes.add(_cur);
    }
    return Uint8List.fromList(bytes);
  }
}

Uint8List _fixedHuffmanZlib(Uint8List raw) {
  final bw = _BitWriter();
  bw.writeBitsLsb(1, 1); // BFINAL=1
  bw.writeBitsLsb(1, 2); // BTYPE=01 (fixed Huffman)
  for (final sym in raw) {
    if (sym <= 143) {
      bw.writeCodeMsb(0x30 + sym, 8);
    } else {
      bw.writeCodeMsb(0x190 + (sym - 144), 9);
    }
  }
  bw.writeCodeMsb(0, 7); // End-of-block symbol 256 -> 0000000 (7 bits)
  final deflated = bw.finish();
  final adler = _adler32(raw);
  return Uint8List.fromList([0x78, 0x9C, ...deflated, ..._u32be(adler)]);
}

void main() {
  group('decodeRgbaPng', () {
    test('decodes all 5 PNG scanline filters without premultiplication', () {
      const width = 4;
      const height = 5;
      final rgba = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          // Intentionally keep RGB > alpha on low-alpha pixels to prove
          // straight unpremultiplied preservation (crucial for band masks).
          rgba[i] = (x * 61 + y * 29 + 150) & 0xFF;
          rgba[i + 1] = (x * 37 + y * 53 + 20) & 0xFF;
          rgba[i + 2] = (x * 19 + y * 71 + 5) & 0xFF;
          rgba[i + 3] = (y == 0 && x == 0)
              ? 0
              : (y == 1 && x == 1)
              ? 1
              : (x == 3 ? 255 : (40 + y * 35 + x * 17) & 0xFF);
        }
      }

      // Row 0..4 each exercise filter 0 (None), 1 (Sub), 2 (Up), 3 (Average), 4 (Paeth).
      final scanlines = _encodeFilteredScanlines(width, height, rgba, [
        0,
        1,
        2,
        3,
        4,
      ]);

      // 1) Stored DEFLATE (BTYPE=00)
      final pngStored = _buildPngWithZlib(
        width,
        height,
        _storedZlib(scanlines),
      );
      final decStored = decodeRgbaPng(
        pngStored,
        expectedWidth: 4,
        expectedHeight: 5,
      );
      expect(decStored.width, 4);
      expect(decStored.height, 5);
      expect(decStored.rgba, equals(rgba));

      // 2) Fixed Huffman DEFLATE (BTYPE=01)
      final pngFixed = _buildPngWithZlib(
        width,
        height,
        _fixedHuffmanZlib(scanlines),
      );
      final decFixed = decodeRgbaPng(pngFixed);
      expect(decFixed.rgba, equals(rgba));

      // 3) System zlib dynamic/compressed DEFLATE (BTYPE=10 on repetitive data)
      final repetitive = Uint8List(16 * 16 * 4);
      for (var i = 0; i < repetitive.length; i += 4) {
        repetitive[i] = (i ~/ 4) % 5;
        repetitive[i + 1] = ((i ~/ 4) * 13) & 0xFF;
        repetitive[i + 2] = 0;
        repetitive[i + 3] = (i % 16 == 0) ? 0 : 200;
      }
      final repScanlines = _encodeFilteredScanlines(
        16,
        16,
        repetitive,
        List<int>.generate(16, (y) => y % 5),
      );
      final compressed = Uint8List.fromList(zlib.encode(repScanlines));
      final pngDyn = _buildPngWithZlib(16, 16, compressed);
      final decDyn = decodeRgbaPng(
        pngDyn,
        expectedWidth: 16,
        expectedHeight: 16,
      );
      expect(decDyn.rgba, equals(repetitive));
    });

    test('rgbaBytesToAbgr32 packs AABBGGRR cleanly and checks length', () {
      final abgr = rgbaBytesToAbgr32(
        Uint8List.fromList([0x11, 0x22, 0x33, 0x44, 0xFF, 0x00, 0x80, 0x01]),
      );
      expect(abgr, equals(Uint32List.fromList([0x44332211, 0x018000FF])));
      expect(
        () => rgbaBytesToAbgr32(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });

    test('rejects invalid signatures, headers, checksums, and dimensions', () {
      final valid = _buildPngWithZlib(
        1,
        1,
        _storedZlib(Uint8List.fromList([0, 10, 20, 30, 40])),
      );

      // Bad signature
      final badSig = Uint8List.fromList(valid)..[0] = 0;
      expect(() => decodeRgbaPng(badSig), throwsFormatException);

      // Truncated bytes
      expect(
        () => decodeRgbaPng(Uint8List.sublistView(valid, 0, 12)),
        throwsFormatException,
      );

      // Dimension expectation mismatch
      expect(
        () => decodeRgbaPng(valid, expectedWidth: 2),
        throwsFormatException,
      );
      expect(
        () => decodeRgbaPng(valid, expectedHeight: 2),
        throwsFormatException,
      );

      // Corrupt Adler-32 checksum in zlib stream
      final rawScan = Uint8List.fromList([0, 10, 20, 30, 40]);
      final badZlib = _storedZlib(rawScan);
      badZlib[badZlib.length - 1] ^= 0x01;
      final badAdlerPng = _buildPngWithZlib(1, 1, badZlib);
      expect(() => decodeRgbaPng(badAdlerPng), throwsFormatException);

      // Corrupt IDAT CRC
      final badCrc = Uint8List.fromList(valid);
      badCrc[badCrc.length - 15] ^= 0xFF;
      expect(() => decodeRgbaPng(badCrc), throwsFormatException);
    });

    test(
      'decodes real color + mask PNG slices from v2 smooth .bin bundles',
      () {
        final creatorManifest = jsonDecode(
          File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final creatorBin = File('assets/creator_smooth_angled_sprites.bin')
            .readAsBytesSync();
        final bodies = creatorManifest['bodies'] as Map<String, dynamic>;
        final firstBody = bodies.values.first as Map<String, dynamic>;
        final poses = firstBody['poses'] as Map<String, dynamic>;
        final walk = poses['walk'] as Map<String, dynamic>;
        final frames = walk['front'] as List<dynamic>;
        final cell = frames.first as Map<String, dynamic>;

        final w = creatorManifest['cellWidth'] as int;
        final h = creatorManifest['cellHeight'] as int;
        final cropW = (cell['cropWidth'] as num?)?.toInt() ?? w;
        final cropH = (cell['cropHeight'] as num?)?.toInt() ?? h;
        final cOff = cell['offset'] as int;
        final cLen = cell['length'] as int;
        final mOff = cell['maskOffset'] as int;
        final mLen = cell['maskLength'] as int;

        final color = decodeRgbaPng(
          Uint8List.sublistView(creatorBin, cOff, cOff + cLen),
          expectedWidth: cropW,
          expectedHeight: cropH,
        );
        final mask = decodeRgbaPng(
          Uint8List.sublistView(creatorBin, mOff, mOff + mLen),
          expectedWidth: cropW,
          expectedHeight: cropH,
        );
        expect(color.rgba.length, cropW * cropH * 4);
        expect(mask.rgba.length, cropW * cropH * 4);

        // Verify smooth alpha (both translucent AA pixels and band mask R in 0..4).
        var hasSemiAlpha = false;
        final bands = <int>{};
        for (var i = 0; i < color.rgba.length; i += 4) {
          final a = color.rgba[i + 3];
          if (a > 0 && a < 255) hasSemiAlpha = true;
          if (a > 0) bands.add(mask.rgba[i]);
        }
        expect(hasSemiAlpha, isTrue);
        expect(bands.any((b) => b >= 1 && b <= 4), isTrue);

        // Also verify a world prop PNG slice from town_world_smooth_angled_sprites.bin.
        final worldManifest = jsonDecode(
          File('assets/town_world_smooth_angled_manifest.json')
              .readAsStringSync(),
        ) as Map<String, dynamic>;
        final worldBin = File('assets/town_world_smooth_angled_sprites.bin')
            .readAsBytesSync();
        final sprites = worldManifest['sprites'] as Map<String, dynamic>;
        final coqui = sprites['ani_coqui'] as Map<String, dynamic>;
        final coquiPoses = coqui['poses'] as Map<String, dynamic>;
        final coquiDefault = coquiPoses['default'] as Map<String, dynamic>;
        final coquiDirs = coquiDefault['directions'] as Map<String, dynamic>;
        final frontRightList = coquiDirs['front_right'] as List<dynamic>;
        final frontRight = frontRightList.first as Map<String, dynamic>;
        final wOff = frontRight['offset'] as int;
        final wLen = frontRight['length'] as int;
        final coquiFullW = coqui['cellWidth'] as int;
        final coquiFullH = coqui['cellHeight'] as int;
        final coquiCropW =
            (frontRight['cropWidth'] as num?)?.toInt() ?? coquiFullW;
        final coquiCropH =
            (frontRight['cropHeight'] as num?)?.toInt() ?? coquiFullH;
        final worldDec = decodeRgbaPng(
          Uint8List.sublistView(worldBin, wOff, wOff + wLen),
          expectedWidth: coquiCropW,
          expectedHeight: coquiCropH,
        );
        expect(worldDec.width, coquiCropW);
        expect(worldDec.height, coquiCropH);
        expect(worldDec.width, lessThanOrEqualTo(256));
        expect(worldDec.height, lessThanOrEqualTo(256));
      },
    );

    test('creator_smooth_angled_sprites.bin omits unused run pose and has zero dead bytes', () {
      final creatorManifest = jsonDecode(
        File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final creatorBin = File('assets/creator_smooth_angled_sprites.bin')
          .readAsBytesSync();
      expect(creatorBin.length, lessThan(25 * 1024 * 1024));

      final directions = (creatorManifest['directions'] as List<dynamic>)
          .cast<String>();
      final slices = <({int offset, int length})>[];
      void collectPair(Map<String, dynamic> cell) {
        final offset = (cell['offset'] as num).toInt();
        final length = (cell['length'] as num).toInt();
        final maskOffset = (cell['maskOffset'] as num).toInt();
        final maskLength = (cell['maskLength'] as num).toInt();
        expect(length, greaterThan(0));
        expect(maskLength, greaterThan(0));
        slices.add((offset: offset, length: length));
        slices.add((offset: maskOffset, length: maskLength));
      }

      final bodies = creatorManifest['bodies'] as Map<String, dynamic>;
      for (final entry in bodies.entries) {
        final body = entry.value as Map<String, dynamic>;
        final poses = body['poses'] as Map<String, dynamic>;
        expect(
          poses.containsKey('run'),
          isFalse,
          reason: '${entry.key} must not pack unused run pose',
        );
        expect(poses.keys.toSet(), {'idle', 'walk'});
        for (final poseEntry in poses.entries) {
          final pose = poseEntry.value as Map<String, dynamic>;
          for (final dir in directions) {
            final frames = pose[dir] as List<dynamic>;
            for (final cell in frames) {
              collectPair(cell as Map<String, dynamic>);
            }
          }
        }
      }

      final hairs = creatorManifest['hairs'] as Map<String, dynamic>;
      for (final hair in hairs.values.cast<Map<String, dynamic>>()) {
        final dirs = hair['directions'] as Map<String, dynamic>;
        for (final hd in dirs.values.cast<Map<String, dynamic>>()) {
          collectPair(hd['back'] as Map<String, dynamic>);
          collectPair(hd['front'] as Map<String, dynamic>);
        }
      }

      final gears = creatorManifest['gears'] as Map<String, dynamic>;
      for (final gear in gears.values.cast<Map<String, dynamic>>()) {
        final dirs = gear['directions'] as Map<String, dynamic>;
        for (final cell in dirs.values.cast<Map<String, dynamic>>()) {
          collectPair(cell);
        }
      }

      final uniqueSlices = slices.toSet().toList()
        ..sort((a, b) => a.offset.compareTo(b.offset));
      var cursor = 0;
      for (final slice in uniqueSlices) {
        expect(slice.offset, cursor);
        cursor += slice.length;
      }
      expect(cursor, creatorBin.length);
    });
  });
}
