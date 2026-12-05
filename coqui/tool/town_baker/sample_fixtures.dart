import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'math3d.dart';
import 'png_codec.dart';

class _MeshBuilder {
  final List<double> positions = [];
  final List<double> normals = [];
  final List<double> uvs = [];
  final List<int> joints = [];
  final List<double> weights = [];
  final List<int> indices = [];

  void addBox({
    required Vec3 min,
    required Vec3 max,
    int jointIndex = 0,
    (double, double, double, double) uv = const (0.0, 0.0, 1.0, 1.0),
    (double, double, double, double)? frontUv,
  }) {
    final x0 = min.x, y0 = min.y, z0 = min.z;
    final x1 = max.x, y1 = max.y, z1 = max.z;
    final faces = [
      (
        Vec3(x0, y0, z1),
        Vec3(x1, y0, z1),
        Vec3(x1, y1, z1),
        Vec3(x0, y1, z1),
        const Vec3(0, 0, 1),
        frontUv ?? uv,
      ),
      (
        Vec3(x1, y0, z0),
        Vec3(x0, y0, z0),
        Vec3(x0, y1, z0),
        Vec3(x1, y1, z0),
        const Vec3(0, 0, -1),
        uv,
      ),
      (
        Vec3(x1, y0, z1),
        Vec3(x1, y0, z0),
        Vec3(x1, y1, z0),
        Vec3(x1, y1, z1),
        const Vec3(1, 0, 0),
        uv,
      ),
      (
        Vec3(x0, y0, z0),
        Vec3(x0, y0, z1),
        Vec3(x0, y1, z1),
        Vec3(x0, y1, z0),
        const Vec3(-1, 0, 0),
        uv,
      ),
      (
        Vec3(x0, y1, z1),
        Vec3(x1, y1, z1),
        Vec3(x1, y1, z0),
        Vec3(x0, y1, z0),
        const Vec3(0, 1, 0),
        uv,
      ),
      (
        Vec3(x0, y0, z0),
        Vec3(x1, y0, z0),
        Vec3(x1, y0, z1),
        Vec3(x0, y0, z1),
        const Vec3(0, -1, 0),
        uv,
      ),
    ];
    for (final (a, b, c, d, n, (qu0, qv0, qu1, qv1)) in faces) {
      final base = positions.length ~/ 3;
      for (final p in [a, b, c, d]) {
        positions.addAll([p.x, p.y, p.z]);
        normals.addAll([n.x, n.y, n.z]);
        joints.addAll([jointIndex, 0, 0, 0]);
        weights.addAll([1.0, 0.0, 0.0, 0.0]);
      }
      uvs.addAll([qu0, qv1, qu1, qv1, qu1, qv0, qu0, qv0]);
      indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
    }
  }
}

class _GlbBuilder {
  final BytesBuilder _bin = BytesBuilder();
  final List<Map<String, dynamic>> _bufferViews = [];
  final List<Map<String, dynamic>> _accessors = [];

  int _pad4() {
    final len = _bin.length;
    final rem = len % 4;
    if (rem != 0) {
      for (var i = 0; i < 4 - rem; i++) {
        _bin.addByte(0);
      }
    }
    return _bin.length;
  }

  int addBufferView(Uint8List bytes, {int? target}) {
    final offset = _pad4();
    _bin.add(bytes);
    final bv = <String, dynamic>{
      'buffer': 0,
      'byteLength': bytes.length,
      'byteOffset': offset,
    };
    if (target != null) bv['target'] = target;
    _bufferViews.add(bv);
    return _bufferViews.length - 1;
  }

  int addFloatAccessor(
    List<double> values,
    String type, {
    int? target,
    bool includeMinMax = false,
  }) {
    final f = Float32List.fromList(values);
    final bv = addBufferView(f.buffer.asUint8List(), target: target);
    final comps = switch (type) {
      'SCALAR' => 1,
      'VEC2' => 2,
      'VEC3' => 3,
      'VEC4' => 4,
      'MAT4' => 16,
      _ => 1,
    };
    final count = values.length ~/ comps;
    final acc = <String, dynamic>{
      'bufferView': bv,
      'componentType': 5126,
      'count': count,
      'type': type,
    };
    if (includeMinMax && count > 0) {
      final minV = List<double>.filled(comps, double.infinity);
      final maxV = List<double>.filled(comps, -double.infinity);
      for (var i = 0; i < count; i++) {
        for (var c = 0; c < comps; c++) {
          final v = values[i * comps + c];
          if (v < minV[c]) minV[c] = v;
          if (v > maxV[c]) maxV[c] = v;
        }
      }
      acc['min'] = minV;
      acc['max'] = maxV;
    }
    _accessors.add(acc);
    return _accessors.length - 1;
  }

  int addUint16Accessor(List<int> values, String type, {int? target}) {
    final u = Uint16List.fromList(values);
    final bv = addBufferView(u.buffer.asUint8List(), target: target);
    final comps = type == 'VEC4' ? 4 : 1;
    _accessors.add({
      'bufferView': bv,
      'componentType': 5123,
      'count': values.length ~/ comps,
      'type': type,
    });
    return _accessors.length - 1;
  }

  int addUint8Vec4Accessor(
    List<int> values, {
    int? target,
    bool normalized = false,
  }) {
    final u = Uint8List.fromList(values);
    final bv = addBufferView(u, target: target);
    _accessors.add({
      'bufferView': bv,
      'componentType': 5121,
      'count': values.length ~/ 4,
      if (normalized) 'normalized': true,
      'type': 'VEC4',
    });
    return _accessors.length - 1;
  }

  Uint8List buildGlb(Map<String, dynamic> rootExtra) {
    _pad4();
    final binBytes = _bin.takeBytes();

    final root = <String, dynamic>{
      'asset': {'generator': 'coqui_town_baker_fixtures', 'version': '2.0'},
      'scene': 0,
      ...rootExtra,
      'bufferViews': _bufferViews,
      'accessors': _accessors,
      'buffers': [
        {'byteLength': binBytes.length},
      ],
    };

    var jsonBytes = utf8.encode(json.encode(root));
    final jsonRem = jsonBytes.length % 4;
    if (jsonRem != 0) {
      jsonBytes = Uint8List.fromList([
        ...jsonBytes,
        ...List<int>.filled(4 - jsonRem, 0x20),
      ]);
    }

    final totalLen = 12 + 8 + jsonBytes.length + 8 + binBytes.length;
    final out = Uint8List(totalLen);
    final bd = ByteData.sublistView(out);
    bd.setUint32(0, 0x46546C67, Endian.little);
    bd.setUint32(4, 2, Endian.little);
    bd.setUint32(8, totalLen, Endian.little);

    bd.setUint32(12, jsonBytes.length, Endian.little);
    bd.setUint32(16, 0x4E4F534A, Endian.little);
    out.setRange(20, 20 + jsonBytes.length, jsonBytes);

    final binChunkOff = 20 + jsonBytes.length;
    bd.setUint32(binChunkOff, binBytes.length, Endian.little);
    bd.setUint32(binChunkOff + 4, 0x004E4942, Endian.little);
    out.setRange(binChunkOff + 8, binChunkOff + 8 + binBytes.length, binBytes);
    return out;
  }
}

/// 16x16 body atlas PNG with 4 quadrants:
/// top-left: skin + dark eyes, top-right: shirt,
/// bottom-left: pants/skirt, bottom-right: shoes.
Uint8List _buildBodyAtlasPng({
  List<int> skinRgb = const [204, 148, 106],
  List<int> shirtRgb = const [42, 152, 156],
  List<int> pantsRgb = const [44, 60, 96],
  List<int> shoeRgb = const [88, 92, 102],
}) {
  const w = 16;
  const h = 16;
  final px = Uint8List(w * h * 4);

  void setPx(int x, int y, int r, int g, int b) {
    final i = (y * w + x) * 4;
    px[i] = r;
    px[i + 1] = g;
    px[i + 2] = b;
    px[i + 3] = 255;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (x < 8 && y < 8) {
        // Skin tone
        setPx(x, y, skinRgb[0], skinRgb[1], skinRgb[2]);
      } else if (x >= 8 && y < 8) {
        // Shirt
        setPx(x, y, shirtRgb[0], shirtRgb[1], shirtRgb[2]);
      } else if (x < 8 && y >= 8) {
        // Pants / skirt
        setPx(x, y, pantsRgb[0], pantsRgb[1], pantsRgb[2]);
      } else {
        // Shoes
        setPx(x, y, shoeRgb[0], shoeRgb[1], shoeRgb[2]);
      }
    }
  }
  // Crisp dark eyes & mouth inside face quadrant (0..7, 0..7)
  setPx(2, 3, 20, 16, 18);
  setPx(5, 3, 20, 16, 18);
  setPx(3, 5, 34, 22, 24);
  setPx(4, 5, 34, 22, 24);
  return encodeRgbaPng(w, h, px);
}

Uint8List _buildCharacterRigGlb({
  required double scaleFactor,
  required double headScale,
  String? animName,
  bool walkCycle = false,
  bool runCycle = false,
  List<int> skinRgb = const [204, 148, 106],
  List<int> shirtRgb = const [42, 152, 156],
  List<int> pantsRgb = const [44, 60, 96],
  List<int> shoeRgb = const [88, 92, 102],
  bool skirt = false,
  bool overalls = false,
  bool longSleeve = false,
}) {
  // 24 bones in Armature (cm space, Armature scale = 0.01 * scaleFactor).
  final armScale = 0.01 * scaleFactor;
  // Relative rotations for LeftShoulder/RightShoulder to mimic Meshy twisted local axes!
  final lShoulderRot = const Quat(-0.5, -0.5, -0.5, 0.5).normalized();
  final rShoulderRot = const Quat(-0.5, 0.5, 0.5, 0.5).normalized();

  // Joint indices 0..23:
  // 0 Hips, 1 Spine02, 2 Spine01, 3 Spine, 4 neck, 5 Head, 6 head_end, 7 headfront,
  // 8 LeftShoulder, 9 LeftArm, 10 LeftForeArm, 11 LeftHand,
  // 12 RightShoulder, 13 RightArm, 14 RightForeArm, 15 RightHand,
  // 16 LeftUpLeg, 17 LeftLeg, 18 LeftFoot, 19 LeftToeBase,
  // 20 RightUpLeg, 21 RightLeg, 22 RightFoot, 23 RightToeBase
  ({String name, int parent, Vec3 t, Quat r}) b(
    String n,
    int p,
    double x,
    double y,
    double z, [
    Quat r = Quat.identity,
  ]) => (name: n, parent: p, t: Vec3(x, y, z), r: r);
  final bones = [
    b('Hips', -1, 0, 94, 0),
    b('Spine02', 0, 0, 11, 0),
    b('Spine01', 1, 0, 11, 0),
    b('Spine', 2, 0, 11, 0),
    b('neck', 3, 0, 8, 0),
    b('Head', 4, 0, 7, 0),
    b('head_end', 5, 0, 27 * headScale, 0),
    b('headfront', 5, 0, 8 * headScale, 14 * headScale),
    b('LeftShoulder', 3, 5, 4, 0, lShoulderRot),
    b('LeftArm', 8, 0, 14, 0),
    b('LeftForeArm', 9, 0, 22, 0),
    b('LeftHand', 10, 0, 22, 0),
    b('RightShoulder', 3, -5, 4, 0, rShoulderRot),
    b('RightArm', 12, 0, 14, 0),
    b('RightForeArm', 13, 0, 22, 0),
    b('RightHand', 14, 0, 22, 0),
    b('LeftUpLeg', 0, 9, -8, 0),
    b('LeftLeg', 16, 0, -40, 0),
    b('LeftFoot', 17, 0, -38, 0),
    b('LeftToeBase', 18, 0, -8, 12),
    b('RightUpLeg', 0, -9, -8, 0),
    b('RightLeg', 20, 0, -40, 0),
    b('RightFoot', 21, 0, -38, 0),
    b('RightToeBase', 22, 0, -8, 12),
  ];

  // Compute rest world matrices for bones (under Armature scale = armScale).
  final armatureMat = Mat4.fromTrs(
    Vec3.zero,
    Quat.identity,
    Vec3(armScale, armScale, armScale),
  );
  final boneWorld = List<Mat4>.filled(bones.length, Mat4.identity());
  for (var i = 0; i < bones.length; i++) {
    final b = bones[i];
    final local = Mat4.fromTrs(b.t, b.r, const Vec3(1, 1, 1));
    boneWorld[i] = (b.parent >= 0 ? boneWorld[b.parent] : armatureMat) * local;
  }

  // Inverse bind matrices = inverse(boneWorld).
  final ibmFloats = <double>[];
  for (var i = 0; i < bones.length; i++) {
    final inv = boneWorld[i].invert();
    ibmFloats.addAll(inv.m);
  }

  // Build articulated mesh in world space (meters).
  final mb = _MeshBuilder();
  final s = scaleFactor;
  final hs = headScale * s;

  // UV quadrants: skin, face, shirt, pants, shoes.
  const skinUv = (0.03, 0.03, 0.08, 0.08);
  const faceUv = (0.02, 0.02, 0.46, 0.46);
  const shirtUv = (0.6, 0.1, 0.9, 0.4);
  const pantsUv = (0.1, 0.6, 0.4, 0.9);
  const shoeUv = (0.6, 0.6, 0.9, 0.9);

  void part(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    int j,
    (double, double, double, double) uv, [
    (double, double, double, double)? fUv,
  ]) => mb.addBox(
    min: Vec3(x0, y0, z0),
    max: Vec3(x1, y1, z1),
    jointIndex: j,
    uv: uv,
    frontUv: fUv,
  );

  // Head (5) & Neck (4)
  final headCenterY = 1.42 * s + 0.135 * hs;
  part(
    -0.125 * hs,
    headCenterY - 0.135 * hs,
    -0.125 * hs,
    0.125 * hs,
    headCenterY + 0.135 * hs,
    0.125 * hs,
    5,
    skinUv,
    faceUv,
  );
  part(-0.05 * s, 1.35 * s, -0.05 * s, 0.05 * s, 1.42 * s, 0.05 * s, 4, skinUv);
  // Torso: Spine02 (1), Spine01 (2), Spine (3)
  part(
    -0.14 * s,
    0.98 * s,
    -0.09 * s,
    0.14 * s,
    1.12 * s,
    0.09 * s,
    1,
    overalls ? pantsUv : shirtUv,
  );
  part(
    -0.15 * s,
    1.12 * s,
    -0.095 * s,
    0.15 * s,
    1.24 * s,
    0.095 * s,
    2,
    overalls ? pantsUv : shirtUv,
  );
  part(
    -0.16 * s,
    1.24 * s,
    -0.10 * s,
    0.16 * s,
    1.35 * s,
    0.10 * s,
    3,
    shirtUv,
  );
  // Left Arm (9), LeftForeArm (10), LeftHand (11)
  part(
    0.16 * s,
    1.24 * s,
    -0.055 * s,
    0.41 * s,
    1.34 * s,
    0.055 * s,
    9,
    shirtUv,
  );
  part(
    0.41 * s,
    1.25 * s,
    -0.045 * s,
    0.63 * s,
    1.33 * s,
    0.045 * s,
    10,
    longSleeve ? shirtUv : skinUv,
  );
  part(
    0.63 * s,
    1.245 * s,
    -0.045 * s,
    0.73 * s,
    1.335 * s,
    0.045 * s,
    11,
    skinUv,
  );
  // Right Arm (13), RightForeArm (14), RightHand (15)
  part(
    -0.41 * s,
    1.24 * s,
    -0.055 * s,
    -0.16 * s,
    1.34 * s,
    0.055 * s,
    13,
    shirtUv,
  );
  part(
    -0.63 * s,
    1.25 * s,
    -0.045 * s,
    -0.41 * s,
    1.33 * s,
    0.045 * s,
    14,
    longSleeve ? shirtUv : skinUv,
  );
  part(
    -0.73 * s,
    1.245 * s,
    -0.045 * s,
    -0.63 * s,
    1.335 * s,
    0.045 * s,
    15,
    skinUv,
  );
  // Hips (0) & Left/Right Legs (16,17,18 & 20,21,22)
  part(
    (skirt ? -0.16 : -0.14) * s,
    0.86 * s,
    (skirt ? -0.11 : -0.09) * s,
    (skirt ? 0.16 : 0.14) * s,
    0.98 * s,
    (skirt ? 0.11 : 0.09) * s,
    0,
    pantsUv,
  );
  final lowerLegUv = skirt ? skinUv : pantsUv;
  if (skirt) {
    part(
      -0.17 * s,
      0.56 * s,
      -0.12 * s,
      0.17 * s,
      0.86 * s,
      0.12 * s,
      16,
      pantsUv,
    );
  } else {
    part(
      0.03 * s,
      0.46 * s,
      -0.07 * s,
      0.15 * s,
      0.86 * s,
      0.07 * s,
      16,
      pantsUv,
    );
  }
  part(
    0.035 * s,
    0.08 * s,
    -0.06 * s,
    0.145 * s,
    0.46 * s,
    0.06 * s,
    17,
    lowerLegUv,
  );
  part(0.03 * s, 0.0 * s, -0.06 * s, 0.15 * s, 0.08 * s, 0.13 * s, 18, shoeUv);
  if (!skirt) {
    part(
      -0.15 * s,
      0.46 * s,
      -0.07 * s,
      -0.03 * s,
      0.86 * s,
      0.07 * s,
      20,
      pantsUv,
    );
  }
  part(
    -0.145 * s,
    0.08 * s,
    -0.06 * s,
    -0.035 * s,
    0.46 * s,
    0.06 * s,
    21,
    lowerLegUv,
  );
  part(
    -0.15 * s,
    0.0 * s,
    -0.06 * s,
    -0.03 * s,
    0.08 * s,
    0.13 * s,
    22,
    shoeUv,
  );

  final gb = _GlbBuilder();
  final includeMesh = animName == null;
  var posAcc = 0;
  var uvAcc = 0;
  var jntAcc = 0;
  var wgtAcc = 0;
  var idxAcc = 0;
  var imgBv = 0;
  if (includeMesh) {
    posAcc = gb.addFloatAccessor(
      mb.positions,
      'VEC3',
      target: 34962,
      includeMinMax: true,
    );
    uvAcc = gb.addFloatAccessor(mb.uvs, 'VEC2', target: 34962);
    jntAcc = gb.addUint8Vec4Accessor(mb.joints, target: 34962);
    final wgtBytes = mb.weights
        .map((w) => (w * 255).round().clamp(0, 255))
        .toList();
    wgtAcc = gb.addUint8Vec4Accessor(wgtBytes, target: 34962, normalized: true);
    idxAcc = gb.addUint16Accessor(mb.indices, 'SCALAR', target: 34963);
    imgBv = gb.addBufferView(
      _buildBodyAtlasPng(
        skinRgb: skinRgb,
        shirtRgb: shirtRgb,
        pantsRgb: pantsRgb,
        shoeRgb: shoeRgb,
      ),
    );
  }
  final ibmAcc = gb.addFloatAccessor(ibmFloats, 'MAT4');

  // Build nodes: 0..23 bones, (optional 24 char1), Armature.
  final childrenByParent = List<List<int>>.generate(24, (_) => []);
  for (var i = 0; i < bones.length; i++) {
    final p = bones[i].parent;
    if (p >= 0) childrenByParent[p].add(i);
  }

  final nodesJson = <Map<String, dynamic>>[];
  for (var i = 0; i < bones.length; i++) {
    final b = bones[i];
    final m = <String, dynamic>{
      'name': b.name,
      'translation': [b.t.x, b.t.y, b.t.z],
      'rotation': [b.r.x, b.r.y, b.r.z, b.r.w],
    };
    if (childrenByParent[i].isNotEmpty) {
      m['children'] = childrenByParent[i];
    }
    nodesJson.add(m);
  }
  if (includeMesh) {
    nodesJson.add({'mesh': 0, 'name': 'char1', 'skin': 0}); // 24
    nodesJson.add({
      'children': [24, 0],
      'name': 'Armature',
      'scale': [armScale, armScale, armScale],
    }); // 25
  } else {
    nodesJson.add({
      'children': [0],
      'name': 'Armature',
      'scale': [armScale, armScale, armScale],
    }); // 24
  }
  final armatureNodeIdx = nodesJson.length - 1;

  final animationsJson = <Map<String, dynamic>>[];
  if (animName != null && (walkCycle || runCycle)) {
    final dur = walkCycle ? 1.0 : 0.6667;
    final times = [0.0, dur * 0.25, dur * 0.5, dur * 0.75, dur];
    final timeAcc = gb.addFloatAccessor(times, 'SCALAR', includeMinMax: true);

    final samplers = <Map<String, dynamic>>[];
    final channels = <Map<String, dynamic>>[];

    void addRotChannel(int boneIdx, List<Quat> worldQuats) {
      final parentIdx = bones[boneIdx].parent;
      final qParent = parentIdx >= 0
          ? boneWorld[parentIdx].extractRotation()
          : Quat.identity;
      final qLocalRest = bones[boneIdx].r;
      final flat = <double>[];
      for (final qw in worldQuats) {
        final ql = (qParent.conjugate() * qw * qParent * qLocalRest)
            .normalized();
        flat.addAll([ql.x, ql.y, ql.z, ql.w]);
      }
      final outAcc = gb.addFloatAccessor(flat, 'VEC4');
      final sIdx = samplers.length;
      samplers.add({
        'input': timeAcc,
        'interpolation': 'LINEAR',
        'output': outAcc,
      });
      channels.add({
        'sampler': sIdx,
        'target': {'node': boneIdx, 'path': 'rotation'},
      });
    }

    Quat rx(double d) => Quat.fromAxisAngle(Vec3.unitX, d * math.pi / 180.0);
    Quat rz(double d) => Quat.fromAxisAngle(Vec3.unitZ, d * math.pi / 180.0);

    final swing = walkCycle ? 28.0 : 45.0;
    final kneePeak = walkCycle ? 34.0 : 70.0;
    final armZ = walkCycle ? 68.0 : 62.0;

    // LeftArm (9), RightArm (13), LeftUpLeg (16), RightUpLeg (20), LeftLeg (17), RightLeg (21)
    addRotChannel(9, [
      for (final a in [0.0, swing * 0.8, 0.0, -swing * 0.8, 0.0])
        rx(a) * rz(-armZ),
    ]);
    addRotChannel(13, [
      for (final a in [0.0, -swing * 0.8, 0.0, swing * 0.8, 0.0])
        rx(a) * rz(armZ),
    ]);
    addRotChannel(16, [
      for (final a in [0.0, -swing, 0.0, swing, 0.0]) rx(a),
    ]);
    addRotChannel(20, [
      for (final a in [0.0, swing, 0.0, -swing, 0.0]) rx(a),
    ]);
    addRotChannel(17, [
      for (final a in [10.0, kneePeak, 10.0, 12.0, 10.0]) rx(a),
    ]);
    addRotChannel(21, [
      for (final a in [10.0, 12.0, 10.0, kneePeak, 10.0]) rx(a),
    ]);

    animationsJson.add({
      'channels': channels,
      'name': animName,
      'samplers': samplers,
    });
  }

  return gb.buildGlb({
    if (animationsJson.isNotEmpty) 'animations': animationsJson,
    if (includeMesh)
      'images': [
        {'bufferView': imgBv, 'mimeType': 'image/png'},
      ],
    if (includeMesh)
      'materials': [
        {
          'doubleSided': true,
          'name': 'Material_0',
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0},
            'metallicFactor': 0,
          },
        },
      ],
    if (includeMesh)
      'meshes': [
        {
          'name': 'char1',
          'primitives': [
            {
              'attributes': {
                'JOINTS_0': jntAcc,
                'POSITION': posAcc,
                'TEXCOORD_0': uvAcc,
                'WEIGHTS_0': wgtAcc,
              },
              'indices': idxAcc,
              'material': 0,
            },
          ],
        },
      ],
    'nodes': nodesJson,
    'scenes': [
      {
        'name': 'Scene',
        'nodes': [armatureNodeIdx],
      },
    ],
    'skins': [
      {
        'inverseBindMatrices': ibmAcc,
        'joints': List<int>.generate(24, (i) => i),
        'name': 'Armature',
      },
    ],
    if (includeMesh)
      'textures': [
        {'source': 0},
      ],
  });
}

typedef _StaticPart = ({
  _MeshBuilder mesh,
  String matName,
  List<double> baseColorFactor,
  String alphaMode,
  bool doubleSided,
});

_StaticPart _part(
  List<List<double>> boxes,
  String matName,
  List<double> baseColorFactor, {
  String alphaMode = 'OPAQUE',
  bool doubleSided = false,
}) {
  final mb = _MeshBuilder();
  for (final b in boxes) {
    mb.addBox(min: Vec3(b[0], b[1], b[2]), max: Vec3(b[3], b[4], b[5]));
  }
  return (
    mesh: mb,
    matName: matName,
    baseColorFactor: baseColorFactor,
    alphaMode: alphaMode,
    doubleSided: doubleSided,
  );
}

Uint8List _buildStaticGlb({
  required String name,
  required List<_StaticPart> parts,
}) {
  final gb = _GlbBuilder();
  final primsJson = <Map<String, dynamic>>[];
  final matsJson = <Map<String, dynamic>>[];

  for (var i = 0; i < parts.length; i++) {
    final p = parts[i];
    final posAcc = gb.addFloatAccessor(
      p.mesh.positions,
      'VEC3',
      target: 34962,
      includeMinMax: true,
    );
    final normAcc = gb.addFloatAccessor(p.mesh.normals, 'VEC3', target: 34962);
    final idxAcc = gb.addUint16Accessor(
      p.mesh.indices,
      'SCALAR',
      target: 34963,
    );
    primsJson.add({
      'attributes': {'NORMAL': normAcc, 'POSITION': posAcc},
      'indices': idxAcc,
      'material': i,
    });
    matsJson.add({
      'alphaMode': p.alphaMode,
      'doubleSided': p.doubleSided,
      'name': p.matName,
      'pbrMetallicRoughness': {
        'baseColorFactor': p.baseColorFactor,
        'metallicFactor': 0,
      },
    });
  }

  return gb.buildGlb({
    'materials': matsJson,
    'meshes': [
      {'name': name, 'primitives': primsJson},
    ],
    'nodes': [
      {'mesh': 0, 'name': name},
    ],
    'scenes': [
      {
        'name': 'Scene',
        'nodes': [0],
      },
    ],
  });
}

Uint8List _buildHairBobGlb() => _buildStaticGlb(
  name: 'hair_bob',
  parts: [
    _part(
      [
        [-0.16, 0.08, -0.16, 0.16, 0.17, 0.16],
        [-0.16, -0.16, -0.17, 0.16, 0.14, -0.08],
        [0.12, -0.14, -0.12, 0.17, 0.14, 0.10],
        [-0.17, -0.14, -0.12, -0.12, 0.14, 0.10],
        [-0.14, 0.05, 0.11, 0.14, 0.15, 0.16],
      ],
      'HairMat',
      [0.22, 0.15, 0.12, 1.0],
      doubleSided: true,
    ),
  ],
);

Uint8List _buildGlassesRoundGlb() => _buildStaticGlb(
  name: 'acc_glasses_round',
  parts: [
    _part(
      [
        [-0.11, -0.02, 0.14, -0.02, 0.04, 0.155],
        [0.02, -0.02, 0.14, 0.11, 0.04, 0.155],
        [-0.02, 0.005, 0.14, 0.02, 0.025, 0.155],
        [0.11, 0.0, -0.04, 0.13, 0.02, 0.15],
        [-0.13, 0.0, -0.04, -0.11, 0.02, 0.15],
      ],
      'FrameMat',
      [0.16, 0.14, 0.18, 1.0],
      doubleSided: true,
    ),
    _part(
      [
        [-0.10, -0.01, 0.156, -0.03, 0.03, 0.164],
        [0.03, -0.01, 0.156, 0.10, 0.03, 0.164],
      ],
      'LensGlass',
      [0.68, 0.86, 0.96, 0.45],
      alphaMode: 'BLEND',
      doubleSided: true,
    ),
  ],
);

Uint8List _buildHelmetMotoGlb() => _buildStaticGlb(
  name: 'acc_helmet_moto',
  parts: [
    _part(
      [
        [-0.16, 0.07, -0.16, 0.16, 0.18, 0.16],
        [-0.16, -0.13, -0.17, 0.16, 0.08, -0.07],
        [0.12, -0.13, -0.11, 0.17, 0.08, 0.12],
        [-0.17, -0.13, -0.11, -0.12, 0.08, 0.12],
        [-0.14, -0.13, 0.09, 0.14, -0.05, 0.17],
      ],
      'HelmetShell',
      [0.85, 0.22, 0.20, 1.0],
      doubleSided: true,
    ),
    _part(
      [
        [-0.13, -0.05, 0.145, 0.13, 0.075, 0.172],
      ],
      'HelmetVisor',
      [0.18, 0.24, 0.34, 0.58],
      alphaMode: 'BLEND',
      doubleSided: true,
    ),
  ],
);

Uint8List _buildPropMugGlb() => _buildStaticGlb(
  name: 'prop_mug',
  parts: [
    _part(
      [
        [-0.06, 0.0, -0.06, 0.06, 0.12, 0.06],
        [0.06, 0.03, -0.015, 0.10, 0.09, 0.015],
      ],
      'Ceramic',
      [0.92, 0.88, 0.80, 1.0],
    ),
  ],
);

/// A top and one side, with unequal tessellation and optional cutout texture.
Uint8List buildTestPointPropGlb({
  int topStrips = 1,
  bool textured = false,
  bool allMasked = false,
  bool topOnly = false,
}) {
  final gb = _GlbBuilder();
  Map<String, dynamic> quadStrip(int strips, {required bool top}) {
    final positions = <double>[];
    final uvs = <double>[];
    final indices = <int>[];
    for (var i = 0; i < strips; i++) {
      final l = i / strips;
      final r = (i + 1) / strips;
      positions.addAll(
        top
            ? [l, 1, 1, r, 1, 1, r, 1, 0, l, 1, 0]
            : [l, 0, 1, r, 0, 1, r, 1, 1, l, 1, 1],
      );
      uvs.addAll([l, 0, r, 0, r, 1, l, 1]);
      final base = i * 4;
      indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
    }
    return {
      'attributes': {
        'POSITION': gb.addFloatAccessor(positions, 'VEC3'),
        'TEXCOORD_0': gb.addFloatAccessor(uvs, 'VEC2'),
      },
      'indices': gb.addUint16Accessor(indices, 'SCALAR'),
      'material': top ? 0 : 1,
    };
  }

  final primitives = [
    quadStrip(topStrips, top: true),
    if (!topOnly) quadStrip(1, top: false),
  ];
  final image = textured
      ? gb.addBufferView(
          encodeRgbaPng(
            2,
            1,
            Uint8List.fromList([
              220,
              100,
              40,
              allMasked ? 0 : 255,
              20,
              230,
              170,
              0,
            ]),
          ),
        )
      : null;
  return gb.buildGlb({
    'materials': [
      {
        if (textured) 'alphaMode': 'MASK',
        if (textured) 'alphaCutoff': 0.6,
        'pbrMetallicRoughness': {
          'baseColorFactor': textured ? [0.5, 1, 1, 1] : [1, 0, 0, 1],
          if (textured) 'baseColorTexture': {'index': 0},
        },
      },
      {
        'pbrMetallicRoughness': {
          'baseColorFactor': [0, 0, 1, 1],
        },
      },
    ],
    'meshes': [
      {'primitives': primitives},
    ],
    'nodes': [
      {
        'translation': [3, 2, -4],
        'children': [1],
      },
      {
        'mesh': 0,
        'scale': [2, 1, 2],
      },
      // The second scene is outside the exported scene.
      {
        'mesh': 0,
        'translation': [-50, -50, -50],
      },
    ],
    'scenes': [
      {
        'nodes': [0],
      },
      {
        'nodes': [2],
      },
    ],
    if (image != null)
      'images': [
        {'bufferView': image, 'mimeType': 'image/png'},
      ],
    if (image != null)
      'textures': [
        {'source': 0},
      ],
  });
}

Uint8List _buildVehSedanGlb() => _buildStaticGlb(
  name: 'veh_car_sedan',
  parts: [
    _part(
      [
        [-0.9, 0.25, -2.0, 0.9, 0.85, 2.0],
        [-0.78, 0.85, -1.0, 0.78, 1.38, 0.7],
      ],
      'CarPaint',
      [0.18, 0.56, 0.78, 1.0],
    ),
    _part(
      [
        for (final z in [-1.25, 1.25])
          for (final x in [-0.92, 0.72])
            [x, 0.0, z - 0.28, x + 0.20, 0.56, z + 0.28],
      ],
      'Rubber',
      [0.16, 0.16, 0.20, 1.0],
    ),
  ],
);

Uint8List _buildAniCoquiGlb() => _buildStaticGlb(
  name: 'ani_coqui',
  parts: [
    _part(
      [
        [-0.10, 0.04, -0.12, 0.10, 0.16, 0.12],
        [-0.15, 0.0, -0.14, -0.08, 0.09, -0.02],
        [0.08, 0.0, -0.14, 0.15, 0.09, -0.02],
        [-0.12, 0.0, 0.04, -0.07, 0.08, 0.11],
        [0.07, 0.0, 0.04, 0.12, 0.08, 0.11],
      ],
      'FrogSkin',
      [0.62, 0.44, 0.24, 1.0],
    ),
    _part(
      [
        [-0.08, 0.15, 0.05, -0.03, 0.20, 0.11],
        [0.03, 0.15, 0.05, 0.08, 0.20, 0.11],
      ],
      'FrogEyes',
      [0.12, 0.10, 0.10, 1.0],
    ),
  ],
);

/// Builds a synthetic rigged body GLB for unit tests.
Uint8List buildTestBodyGlb({
  double scaleFactor = 1.0,
  double headScale = 1.0,
  List<int> skinRgb = const [204, 148, 106],
  List<int> topRgb = const [42, 152, 156],
  List<int> bottomRgb = const [44, 60, 96],
  List<int> shoeRgb = const [88, 92, 102],
  bool skirt = false,
  bool overalls = false,
  bool longSleeve = false,
}) => _buildCharacterRigGlb(
  scaleFactor: scaleFactor,
  headScale: headScale,
  skinRgb: skinRgb,
  shirtRgb: topRgb,
  pantsRgb: bottomRgb,
  shoeRgb: shoeRgb,
  skirt: skirt,
  overalls: overalls,
  longSleeve: longSleeve,
);

/// Builds a synthetic ponytail hair GLB for unit tests.
Uint8List buildTestPonytailGlb({bool invertedYaw = false}) {
  List<double> zBox(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
  ) => invertedYaw ? [x0, y0, -z1, x1, y1, -z0] : [x0, y0, z0, x1, y1, z1];

  return _buildStaticGlb(
    name: 'hair_ponytail',
    parts: [
      _part(
        [
          // Top skull crown
          zBox(-0.16, 0.10, -0.16, 0.16, 0.18, 0.16),
          // Back wall behind the face cavity
          zBox(-0.15, -0.12, -0.17, 0.15, 0.14, -0.05),
          // Small inner back-wall ridge slightly past skull center to exercise frontSplitViewZ
          zBox(-0.04, -0.02, -0.05, 0.04, 0.04, 0.01),
          // Left and right temples on skull-cap side
          zBox(0.12, -0.10, -0.12, 0.17, 0.14, 0.11),
          zBox(-0.17, -0.10, -0.12, -0.12, 0.14, 0.11),
          // Upper front bangs
          zBox(-0.14, 0.10, 0.10, 0.14, 0.16, 0.16),
          // Rear ponytail tail extending past -Z (or +Z when inverted)
          zBox(-0.06, -0.14, -0.42, 0.06, 0.08, -0.15),
        ],
        'HairMat',
        [0.22, 0.15, 0.12, 1.0],
        doubleSided: true,
      ),
    ],
  );
}

Map<String, Uint8List> generateSampleFixtures() {
  return {
    'acc_glasses_round.glb': _buildGlassesRoundGlb(),
    'acc_helmet_moto.glb': _buildHelmetMotoGlb(),
    'ani_coqui.glb': _buildAniCoquiGlb(),
    'body_casual_tee_rigged.glb': _buildCharacterRigGlb(
      scaleFactor: 1.0,
      headScale: 1.0,
    ),
    'body_casual_tee_run.glb': _buildCharacterRigGlb(
      scaleFactor: 1.0,
      headScale: 1.0,
      animName: 'Armature|running|baselayer',
      runCycle: true,
    ),
    'body_casual_tee_walk.glb': _buildCharacterRigGlb(
      scaleFactor: 1.0,
      headScale: 1.0,
      animName: 'Armature|walking_man|baselayer',
      walkCycle: true,
    ),
    'body_child_rigged.glb': _buildCharacterRigGlb(
      scaleFactor: 0.68,
      headScale: 1.48,
    ),
    'hair_bob.glb': _buildHairBobGlb(),
    'prop_mug.glb': _buildPropMugGlb(),
    'veh_car_sedan.glb': _buildVehSedanGlb(),
  };
}

void writeSampleFixtures(Directory dir) {
  dir.createSync(recursive: true);
  final fixtures = generateSampleFixtures();
  final names = fixtures.keys.toList()..sort();
  for (final name in names) {
    File('${dir.path}/$name').writeAsBytesSync(fixtures[name]!);
  }
}

void main(List<String> args) {
  final outPath = args.isNotEmpty
      ? args.first
      : 'tool/test/fixtures/town_baker';
  final dir = Directory(outPath);
  writeSampleFixtures(dir);
  final totalBytes = dir.listSync().whereType<File>().fold<int>(
    0,
    (sum, f) => sum + f.lengthSync(),
  );
  stdout.writeln(
    'Wrote sample GLB fixtures to ${dir.path} ($totalBytes bytes total).',
  );
}
