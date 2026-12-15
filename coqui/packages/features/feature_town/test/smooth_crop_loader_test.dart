import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _encodeRgbaPng(int width, int height, Uint8List rgba) {
  final crcTable = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    crcTable[n] = c;
  }
  int crc32(List<int> bytes) {
    var c = 0xffffffff;
    for (final b in bytes) {
      c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    }
    return c ^ 0xffffffff;
  }

  void writeChunk(BytesBuilder out, String type, List<int> data) {
    final hdr = ByteData(8)..setUint32(0, data.length);
    final t = ascii.encode(type);
    out.add([
      hdr.getUint8(0),
      hdr.getUint8(1),
      hdr.getUint8(2),
      hdr.getUint8(3),
      ...t,
      ...data,
    ]);
    final crc = ByteData(4)..setUint32(0, crc32([...t, ...data]));
    out.add(crc.buffer.asUint8List());
  }

  final raw = BytesBuilder();
  final rowBytes = width * 4;
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter = None
    raw.add(Uint8List.sublistView(rgba, y * rowBytes, (y + 1) * rowBytes));
  }
  final compressed = ZLibCodec().encode(raw.toBytes());

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);

  final out = BytesBuilder();
  out.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  writeChunk(out, 'IHDR', ihdr.buffer.asUint8List());
  writeChunk(out, 'IDAT', compressed);
  writeChunk(out, 'IEND', const []);
  return out.toBytes();
}

Uint8List _solidRgba(int w, int h, int r, int g, int b, int a) {
  final bytes = Uint8List(w * h * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = r;
    bytes[i + 1] = g;
    bytes[i + 2] = b;
    bytes[i + 3] = a;
  }
  return bytes;
}

void main() {
  test('CreatorSpritePack restores cropped color+mask, supports shared offsets and uncropped v2 manifests', () {
    final bin = BytesBuilder();
    final croppedColor = _encodeRgbaPng(
      2,
      2,
      _solidRgba(2, 2, 0x11, 0x22, 0x33, 0xFF),
    );
    final croppedMask = _encodeRgbaPng(2, 2, _solidRgba(2, 2, 3, 200, 0, 255));
    final fullColor = _encodeRgbaPng(
      6,
      6,
      _solidRgba(6, 6, 0x44, 0x55, 0x66, 0x80),
    );
    final fullMask = _encodeRgbaPng(6, 6, _solidRgba(6, 6, 1, 255, 0, 255));

    final cOff = 0;
    bin.add(croppedColor);
    final mOff = bin.length;
    bin.add(croppedMask);
    final fcOff = bin.length;
    bin.add(fullColor);
    final fmOff = bin.length;
    bin.add(fullMask);

    Map<String, dynamic> cellRef({
      required bool cropped,
      int cx = 2,
      int cy = 1,
    }) => cropped
        ? {
            'offset': cOff,
            'length': croppedColor.length,
            'maskOffset': mOff,
            'maskLength': croppedMask.length,
            'width': 6,
            'height': 6,
            'cropX': cx,
            'cropY': cy,
            'cropWidth': 2,
            'cropHeight': 2,
            'headX': 3.0,
            'headY': 2.0,
            'headRadiusPx': 1.0,
          }
        : {
            'offset': fcOff,
            'length': fullColor.length,
            'maskOffset': fmOff,
            'maskLength': fullMask.length,
            'width': 6,
            'height': 6,
            'headX': 3.0,
            'headY': 2.0,
            'headRadiusPx': 1.0,
          };

    final manifest = {
      'version': 2,
      'encoding': 'rgba_png',
      'maskEncoding': 'band_light_rgba8',
      'cellWidth': 6,
      'cellHeight': 6,
      'directions': ['front', 'right', 'back', 'left'],
      'bodies': {
        'b_cropped': {
          'poses': {
            'idle': {
              'fps': 4,
              'front': [
                cellRef(cropped: true, cx: 2, cy: 1),
                cellRef(
                  cropped: true,
                  cx: 1,
                  cy: 3,
                ), // shared offset, different crop!
              ],
              'right': [cellRef(cropped: false)],
              'back': [cellRef(cropped: false)],
              'left': [cellRef(cropped: false)],
            },
            'walk': {
              'fps': 8,
              'front': [cellRef(cropped: false)],
              'right': [cellRef(cropped: false)],
              'back': [cellRef(cropped: false)],
              'left': [cellRef(cropped: false)],
            },
          },
        },
      },
      'hairs': {
        'h1': {
          'directions': {
            for (final d in ['front', 'right', 'back', 'left'])
              d: {
                'headX': 3.0,
                'headY': 2.0,
                'headRadiusPx': 1.0,
                'back': cellRef(cropped: d == 'front', cx: 3, cy: 2),
                'front': cellRef(cropped: false),
              },
          },
        },
      },
      'gears': {
        'g1': {
          'directions': {
            for (final d in ['front', 'right', 'back', 'left'])
              d: cellRef(cropped: d == 'front', cx: 1, cy: 1),
          },
        },
      },
    };

    final pack = CreatorSpritePack.decode(jsonEncode(manifest), bin.toBytes());
    final f0 = pack.bodies['b_cropped']!.framesFor8(
      CreatorPose.idle,
      CharacterDirection8.front,
    )[0];
    final f1 = pack.bodies['b_cropped']!.framesFor8(
      CreatorPose.idle,
      CharacterDirection8.front,
    )[1];
    final uncropped = pack.bodies['b_cropped']!.framesFor8(
      CreatorPose.idle,
      CharacterDirection8.right,
    )[0];

    expect(f0.smoothColorPixels.length, 36);
    expect(f0.smoothColorPixels[0], 0);
    expect(f0.smoothColorPixels[1 * 6 + 2], 0xFF332211);
    expect(f0.smoothColorPixels[2 * 6 + 3], 0xFF332211);
    expect(f0.smoothColorPixels[1 * 6 + 1], 0);

    // Mask outside crop must be opaque black (0, 0, 0, 255).
    expect(f0.smoothMaskRgba.sublist(0, 4), [0, 0, 0, 255]);
    final cropIdx = (1 * 6 + 2) * 4;
    expect(f0.smoothMaskRgba.sublist(cropIdx, cropIdx + 4), [3, 200, 0, 255]);

    // Shared-offset frame f1 restores to (1, 3) instead of (2, 1).
    expect(f1.smoothColorPixels[1 * 6 + 2], 0);
    expect(f1.smoothColorPixels[3 * 6 + 1], 0xFF332211);

    // Uncropped v2 fallback works without crop fields.
    expect(uncropped.smoothColorPixels[0], 0x80665544);
    expect(
      pack
          .gears['g1']!
          .directions8![CharacterDirection8.front]!
          .smoothColorPixels[1 * 6 + 1],
      0xFF332211,
    );

    // Invalid crop throws FormatException.
    final badManifest =
        jsonDecode(jsonEncode(manifest)) as Map<String, dynamic>;
    badManifest['gears']['g1']['directions']['front']['cropX'] = 5;
    expect(
      () => CreatorSpritePack.decode(jsonEncode(badManifest), bin.toBytes()),
      throwsFormatException,
    );
  });

  test('TownWorldSpritePack & TownAngledPropPack restore cropped PNGs, shared offsets, and uncropped v2 cells', () {
    final bin = BytesBuilder();
    final cropPng = _encodeRgbaPng(
      2,
      2,
      _solidRgba(2, 2, 0xAA, 0xBB, 0xCC, 0xFF),
    );
    final fullPng = _encodeRgbaPng(
      6,
      6,
      _solidRgba(6, 6, 0x10, 0x20, 0x30, 0xFF),
    );
    final cOff = 0;
    bin.add(cropPng);
    final fOff = bin.length;
    bin.add(fullPng);

    final worldManifest = {
      'version': 2,
      'encoding': 'rgba_png',
      'sprites': {
        'prop_test': {
          'cellWidth': 6,
          'cellHeight': 6,
          'poses': {
            'default': {
              'directions': {
                'front_right': [
                  {
                    'offset': cOff,
                    'length': cropPng.length,
                    'bbox': {'x': 1, 'y': 2, 'w': 2, 'h': 2},
                    'cropX': 1,
                    'cropY': 2,
                    'cropWidth': 2,
                    'cropHeight': 2,
                  },
                ],
                'back_right': [
                  {
                    'offset': cOff,
                    'length': cropPng.length,
                    'bbox': {'x': 3, 'y': 3, 'w': 2, 'h': 2},
                    'cropX': 3,
                    'cropY': 3,
                    'cropWidth': 2,
                    'cropHeight': 2,
                  },
                ],
                'back_left': [
                  {
                    'offset': fOff,
                    'length': fullPng.length,
                    'bbox': {'x': 0, 'y': 0, 'w': 6, 'h': 6},
                  },
                ],
              },
            },
          },
        },
      },
    };

    final bytes = bin.toBytes();
    final worldPack = TownWorldSpritePack.decode(
      jsonEncode(worldManifest),
      bytes,
    );
    final frontPixels = worldPack.native('prop_test', TownSpriteFacing.front)!;
    final rightPixels = worldPack.native('prop_test', TownSpriteFacing.right)!;
    final backPixels = worldPack.native('prop_test', TownSpriteFacing.back)!;
    expect(frontPixels.w, 2);
    expect(frontPixels.h, 2);
    expect(frontPixels.px.every((p) => p == 0xFFCCBBAA), isTrue);
    expect(rightPixels.px.every((p) => p == 0xFFCCBBAA), isTrue);
    expect(backPixels.w, 6);
    expect(backPixels.px[0], 0xFF302010);

    final propManifest = {
      'version': 2,
      'encoding': 'rgba_png',
      'sprites': {
        'angled_test': {
          'cellWidth': 6,
          'cellHeight': 6,
          'poses': {
            'default': {
              'directions': {
                'front_right': [
                  {
                    'offset': cOff,
                    'length': cropPng.length,
                    'ax': 2.0,
                    'ay': 3.0,
                    'cropX': 1,
                    'cropY': 2,
                    'cropWidth': 2,
                    'cropHeight': 2,
                  },
                ],
                'back_left': [
                  {
                    'offset': fOff,
                    'length': fullPng.length,
                    'ax': 3.0,
                    'ay': 5.0,
                  },
                ],
              },
            },
          },
        },
      },
    };

    final propPack = TownAngledPropPack.decode(jsonEncode(propManifest), bytes);
    final sCrop = propPack.sprite(
      'angled_test',
      corner: TownAngledPropCorner.frontRight,
    )!;
    final sFull = propPack.sprite(
      'angled_test',
      corner: TownAngledPropCorner.backLeft,
    )!;
    expect(sCrop.sprite.w, 2);
    expect(sCrop.sprite.h, 2);
    expect(sCrop.anchorX, 1);
    expect(sCrop.anchorY, 1);
    expect(sCrop.sprite.px.every((p) => p == 0xFFCCBBAA), isTrue);
    expect(sFull.sprite.w, 6);
    expect(sFull.sprite.px[0], 0xFF302010);
  });
}
