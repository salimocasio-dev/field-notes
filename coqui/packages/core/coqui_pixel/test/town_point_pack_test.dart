import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

typedef _Prop = ({String id, List<double> bounds, List<List<int>> points});

const _bounds = <double>[2, 3, -4, 6, 5, -2];
const _sample = [255, 255, 255, 22, 0];

_Prop _prop(
  String id, {
  List<double> bounds = _bounds,
  List<List<int>> points = const [_sample],
}) => (id: id, bounds: bounds, points: points);

Uint8List _pack(List<_Prop> props) {
  const tableStart = 1032;
  final tableSize = props.fold(0, (n, p) => n + 34 + p.id.length);
  final payloadSize = props.fold(0, (n, p) => n + 5 * p.points.length);
  final bytes = Uint8List(tableStart + tableSize + payloadSize);
  bytes.setAll(0, 'TPP1'.codeUnits);
  final data = ByteData.sublistView(bytes);
  data.setUint16(4, 1, Endian.little);
  data.setUint16(6, props.length, Endian.little);
  bytes.setAll(8 + 22 * 4, [200, 120, 80, 255]);
  bytes.setAll(8 + 255 * 4, [8, 16, 32, 255]);

  var cursor = tableStart, offset = tableStart + tableSize;
  for (final p in props) {
    data.setUint16(cursor, p.id.length, Endian.little);
    bytes.setAll(cursor + 2, p.id.codeUnits);
    cursor += 2 + p.id.length;
    for (final v in p.bounds) {
      data.setFloat32(cursor, v, Endian.little);
      cursor += 4;
    }
    data.setUint32(cursor, offset, Endian.little);
    data.setUint32(cursor + 4, p.points.length, Endian.little);
    cursor += 8;
    for (final point in p.points) {
      bytes.setAll(offset, point);
      offset += 5;
    }
  }
  return bytes;
}

int _index(PpEngine e, Projected p) => p.sy.truncate() * e.W + p.sx.truncate();

void main() {
  group('TPP1', () {
    test('reads a nonzero-offset view and owns stable bytes and palette', () {
      final bytes = _pack([
        _prop(
          'A-door',
          points: [
            [0, 0, 0, 22, 1],
            [17, 54, 223, 255, 4],
          ],
        ),
        _prop(
          'z',
          bounds: [1, 2, 3, 1, 2, 3],
          points: [
            [0, 0, 0, 22, 5],
          ],
        ),
      ]);
      final buffer = Uint8List(bytes.length + 18)..setAll(7, bytes);
      final pack = TownPointPack.read(
        Uint8List.sublistView(buffer, 7, 7 + bytes.length),
      );
      buffer.fillRange(0, buffer.length, 0);

      expect(pack.assetIds, ['A-door', 'z']);
      expect(pack['a-door'], isNull);
      expect(pack.palette, hasLength(256));
      expect(pack.palette[22], 0xff5078c8);
      expect(pack.palette[255], 0xff201008);
      expect(() => pack.palette[22] = 0, throwsUnsupportedError);
      expect(
        () => pack.palette.buffer.asUint8List()[0] = 0,
        throwsUnsupportedError,
      );

      final door = pack['A-door']!;
      expect(identical(door.palette, pack['z']!.palette), isTrue);
      expect(identical(door.palette, pack.palette), isTrue);
      expect(door.assetId, 'A-door');
      expect(door.pointCount, 2);
      expect(door.bounds, (
        minX: 2.0,
        minY: 3.0,
        minZ: -4.0,
        maxX: 6.0,
        maxY: 5.0,
        maxZ: -2.0,
      ));
      expect(door.pointAt(0), (
        x: 2.0,
        y: 3.0,
        z: -4.0,
        paletteIndex: 22,
        normal: TownPointNormal.negativeX,
      ));
      expect(door.pointAt(1), (
        x: 2 + 17 * 4 / 255,
        y: 3 + 54 * 2 / 255,
        z: -4 + 223 * 2 / 255,
        paletteIndex: 255,
        normal: TownPointNormal.positiveZ,
      ));
      expect(door.pointAt(1), door.pointAt(1));
      expect(pack['z']!.pointAt(0), (
        x: 1.0,
        y: 2.0,
        z: 3.0,
        paletteIndex: 22,
        normal: TownPointNormal.negativeZ,
      ));
      expect(() => door.pointAt(-1), throwsRangeError);
      expect(() => door.pointAt(door.pointCount), throwsRangeError);
    });

    const firstID = 1034,
        firstBounds = 1035,
        firstOffset = 1059,
        firstCount = 1063,
        firstPoint = 1067;
    final mutations = <String, void Function(ByteData)>{
      'wrong magic': (d) => d.setUint8(3, 0x32),
      'wrong version': (d) => d.setUint16(4, 2, Endian.little),
      'big endian version': (d) => d.setUint16(4, 1, Endian.big),
      'zero props': (d) => d.setUint16(6, 0, Endian.little),
      'prop count beyond available bytes': (d) =>
          d.setUint16(6, 65535, Endian.little),
      'empty ID': (d) => d.setUint16(1032, 0, Endian.little),
      'ID longer than remaining bytes': (d) =>
          d.setUint16(1032, 65535, Endian.little),
      'non-ASCII ID': (d) => d.setUint8(firstID, 128),
      'NaN bound': (d) => d.setFloat32(firstBounds, double.nan, Endian.little),
      'infinite bound': (d) =>
          d.setFloat32(firstBounds + 12, double.infinity, Endian.little),
      'reversed bound': (d) => d.setFloat32(firstBounds, 7, Endian.little),
      'offset inside table': (d) =>
          d.setUint32(firstOffset, firstPoint - 1, Endian.little),
      'offset beyond EOF': (d) =>
          d.setUint32(firstOffset, 0xffffffff, Endian.little),
      'zero points': (d) => d.setUint32(firstCount, 0, Endian.little),
      'point count beyond available bytes': (d) =>
          d.setUint32(firstCount, 0xffffffff, Endian.little),
      'point uses reserved palette': (d) => d.setUint8(firstPoint + 3, 21),
      'point uses translucent palette entry': (d) =>
          d.setUint8(8 + 22 * 4 + 3, 254),
      'point uses transparent palette entry': (d) =>
          d.setUint8(firstPoint + 3, 23),
      'normal beyond table': (d) => d.setUint8(firstPoint + 4, 6),
      'nonzero qx on zero extent': (d) =>
          d.setFloat32(firstBounds + 12, 2, Endian.little),
      'nonzero qy on zero extent': (d) =>
          d.setFloat32(firstBounds + 16, 3, Endian.little),
      'nonzero qz on zero extent': (d) =>
          d.setFloat32(firstBounds + 20, -4, Endian.little),
    };
    for (final entry in mutations.entries) {
      test('rejects ${entry.key}', () {
        final bytes = _pack([_prop('a')]);
        entry.value(ByteData.sublistView(bytes));
        expect(() => TownPointPack.read(bytes), throwsFormatException);
      });
    }

    test('rejects truncation and trailing bytes', () {
      final bytes = _pack([_prop('a'), _prop('b')]);
      for (final length in [0, 7, 1031, firstPoint, bytes.length - 1]) {
        expect(
          () => TownPointPack.read(Uint8List.sublistView(bytes, 0, length)),
          throwsFormatException,
        );
      }
      final extra = Uint8List(bytes.length + 1)..setAll(0, bytes);
      expect(() => TownPointPack.read(extra), throwsFormatException);
    });

    test(
      'rejects duplicate or out-of-order IDs and payload gaps or overlaps',
      () {
        for (final ids in [
          ['a', 'a'],
          ['z', 'a'],
        ]) {
          expect(
            () => TownPointPack.read(_pack(ids.map(_prop).toList())),
            throwsFormatException,
          );
        }
        for (final delta in [-1, 1]) {
          final source = _pack([_prop('a'), _prop('b')]);
          final bytes = Uint8List(source.length + 1)..setAll(0, source);
          final data = ByteData.sublistView(bytes);
          const secondOffset = firstOffset + 35;
          data.setUint32(
            secondOffset,
            data.getUint32(secondOffset, Endian.little) + delta,
            Endian.little,
          );
          expect(() => TownPointPack.read(bytes), throwsFormatException);
        }
      },
    );

    test('enforces the per-prop and absolute byte budgets', () {
      final atLimit = _pack([
        _prop('door', points: List.filled(4786, _sample)),
      ]);
      expect(atLimit, hasLength(25000));
      expect(TownPointPack.read(atLimit)['door']!.pointCount, 4786);
      final tooManyPoints = _pack([
        _prop('door', points: List.filled(4787, _sample)),
      ]);
      expect(() => TownPointPack.read(tooManyPoints), throwsFormatException);

      final manyProps = _pack([
        for (var i = 0; i < 61; i++)
          _prop(
            i.toString().padLeft(3, '0'),
            points: List.filled(5000, _sample),
          ),
      ]);
      expect(manyProps.length, greaterThan(1500000));
      expect(() => TownPointPack.read(manyProps), throwsFormatException);
    });
  });

  group('drawPointProp', () {
    final prop = TownPointPack.read(_pack([_prop('door')]))['door']!;
    final turns = [
      (2, -1, 1, 0),
      (1, 2, 0, 1),
      (-2, 1, -1, 0),
      (-1, -2, 0, -1),
    ];
    for (var turn = 0; turn < turns.length; turn++) {
      test(
        'places, shades and stamps at quarter turn $turn with a raised floor',
        () {
          final yaw = turn * math.pi / 2;
          final (dx, dy, nx, ny) = turns[turn];
          final e = PpEngine(
            w: 220,
            h: 200,
            s: 15,
            yaw: yaw,
            shadowX: 1,
            shadowY: .5,
          );
          const x = 1.0, y = -2.0, floor = 4.0, scale = 1.5;
          final wx = x + dx * scale, wy = y + dy * scale, height = 2 * scale;
          final p = e.project(wx, wy, floor + height), i = _index(e, p);
          final shadow = e.project(wx + height, wy + .5 * height, floor);
          final si = _index(e, shadow);
          final wrongFloor = e.project(wx + height, wy + .5 * height, 0);
          final light = .6 + .4 * math.max(0, (-nx - .5 * ny) / 1.5);
          final color = e.rgb(200 * light, 120 * light, 80 * light);
          final under = p.d - 1, over = p.d + 1;
          e.zb.fillRange(0, e.zb.length, -100);
          e.zb[i] = under;
          e.ground[si] = 1;
          e.groundZ[si] = e.zb[si];
          e.pix[si] = 0xffffffff;

          e.drawPointProp(prop, x, y, floor, scale: scale, yaw: yaw);
          expect(e.pix[i], color);
          expect(e.zb[i], closeTo(p.d, 1e-6));
          expect(e.pix.where((value) => value != 0), hasLength(2));
          expect(e.shadowMask[si], 1);
          expect(e.shadowMask[_index(e, wrongFloor)], 0);
          final dirty = e.shadowDirtyRect!;
          for (var j = 0; j < e.shadowMask.length; j++) {
            if (e.shadowMask[j] == 0) continue;
            expect(j % e.W, inInclusiveRange(dirty.minX, dirty.maxX));
            expect(j ~/ e.W, inInclusiveRange(dirty.minY, dirty.maxY));
          }
          e.applyShadows(e.groundZ);
          expect(e.pix[si], isNot(0xffffffff));
          expect(e.shadowMask, everyElement(0));
          expect(e.shadowDirtyRect, isNull);

          e.zb[i] = over;
          e.pix[i] = 0xff332211;
          e.drawPointProp(
            prop,
            x,
            y,
            floor,
            scale: scale,
            yaw: yaw,
            castShadow: false,
          );
          expect(e.pix[i], 0xff332211);
          expect(e.shadowDirtyRect, isNull);
          expect(e.shadowMask, everyElement(0));
        },
      );
    }

    test(
      'maps all six glTF normals and shades independently of camera yaw',
      () {
        final factors = [
          .6,
          .6 + .4 / 1.5,
          .6 + .4 / 1.5,
          .6,
          .6 + .4 * .5 / 1.5,
          .6,
        ];
        for (final yaw in [0.0, math.pi / 2, math.pi]) {
          final e = PpEngine(
            w: 70,
            h: 60,
            s: 7,
            yaw: yaw,
            shadowX: 1,
            shadowY: .5,
          );
          for (var code = 0; code < factors.length; code++) {
            final p = TownPointPack.read(
              _pack([
                _prop(
                  'normal',
                  bounds: [0, 0, 0, 0, 0, 0],
                  points: [
                    [0, 0, 0, 22, code],
                  ],
                ),
              ]),
            )['normal']!;
            expect(p.pointAt(0).normal.index, code);
            final i = _index(e, e.project(1, 1, 1));
            e.zb[i] = -100;
            e.drawPointProp(p, 1, 1, 1, scale: 1, castShadow: false);
            final f = factors[code];
            expect(e.pix[i], e.rgb(200 * f, 120 * f, 80 * f));
          }
        }
      },
    );

    test('rejects zero, negative and nonfinite scale', () {
      final e = PpEngine(w: 20, h: 20, s: 4);
      for (final scale in [0.0, -1.0, double.infinity, double.nan]) {
        expect(
          () => e.drawPointProp(prop, 0, 0, 0, scale: scale),
          throwsArgumentError,
        );
      }
    });
  });
}
