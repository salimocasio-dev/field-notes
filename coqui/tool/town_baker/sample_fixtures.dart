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
    double uMin = 0.0,
    double vMin = 0.0,
    double uMax = 1.0,
    double vMax = 1.0,
    double frontUMin = 0.0,
    double frontVMin = 0.0,
    double frontUMax = 1.0,
    double frontVMax = 1.0,
  }) {
    final x0 = min.x, y0 = min.y, z0 = min.z;
    final x1 = max.x, y1 = max.y, z1 = max.z;

    void quad(
      Vec3 a,
      Vec3 b,
      Vec3 c,
      Vec3 d,
      Vec3 n,
      double qu0,
      double qv0,
      double qu1,
      double qv1,
    ) {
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

    // +Z Front
    quad(
      Vec3(x0, y0, z1),
      Vec3(x1, y0, z1),
      Vec3(x1, y1, z1),
      Vec3(x0, y1, z1),
      const Vec3(0, 0, 1),
      frontUMin,
      frontVMin,
      frontUMax,
      frontVMax,
    );
    // -Z Back
    quad(
      Vec3(x1, y0, z0),
      Vec3(x0, y0, z0),
      Vec3(x0, y1, z0),
      Vec3(x1, y1, z0),
      const Vec3(0, 0, -1),
      uMin,
      vMin,
      uMax,
      vMax,
    );
    // +X Left
    quad(
      Vec3(x1, y0, z1),
      Vec3(x1, y0, z0),
      Vec3(x1, y1, z0),
      Vec3(x1, y1, z1),
      const Vec3(1, 0, 0),
      uMin,
      vMin,
      uMax,
      vMax,
    );
    // -X Right
    quad(
      Vec3(x0, y0, z0),
      Vec3(x0, y0, z1),
      Vec3(x0, y1, z1),
      Vec3(x0, y1, z0),
      const Vec3(-1, 0, 0),
      uMin,
      vMin,
      uMax,
      vMax,
    );
    // +Y Top
    quad(
      Vec3(x0, y1, z1),
      Vec3(x1, y1, z1),
      Vec3(x1, y1, z0),
      Vec3(x0, y1, z0),
      const Vec3(0, 1, 0),
      uMin,
      vMin,
      uMax,
      vMax,
    );
    // -Y Bottom
    quad(
      Vec3(x0, y0, z0),
      Vec3(x1, y0, z0),
      Vec3(x1, y0, z1),
      Vec3(x0, y0, z1),
      const Vec3(0, -1, 0),
      uMin,
      vMin,
      uMax,
      vMax,
    );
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
/// top-left: skin + dark eyes, top-right: teal shirt,
/// bottom-left: navy pants, bottom-right: grey shoes.
Uint8List _buildBodyAtlasPng() {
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
        setPx(x, y, 204, 148, 106);
      } else if (x >= 8 && y < 8) {
        // Teal shirt
        setPx(x, y, 42, 152, 156);
      } else if (x < 8 && y >= 8) {
        // Navy pants
        setPx(x, y, 44, 60, 96);
      } else {
        // Grey shoes
        setPx(x, y, 88, 92, 102);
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

class _BoneDef {
  const _BoneDef(this.name, this.parent, this.t, [this.r = Quat.identity]);
  final String name;
  final int parent;
  final Vec3 t;
  final Quat r;
}

Uint8List _buildCharacterRigGlb({
  required double scaleFactor,
  required double headScale,
  String? animName,
  bool walkCycle = false,
  bool runCycle = false,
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
  final bones = <_BoneDef>[
    const _BoneDef('Hips', -1, Vec3(0, 94, 0)),
    const _BoneDef('Spine02', 0, Vec3(0, 11, 0)),
    const _BoneDef('Spine01', 1, Vec3(0, 11, 0)),
    const _BoneDef('Spine', 2, Vec3(0, 11, 0)),
    const _BoneDef('neck', 3, Vec3(0, 8, 0)),
    const _BoneDef('Head', 4, Vec3(0, 7, 0)),
    _BoneDef('head_end', 5, Vec3(0, 27 * headScale, 0)),
    _BoneDef('headfront', 5, Vec3(0, 8 * headScale, 14 * headScale)),
    _BoneDef('LeftShoulder', 3, Vec3(5, 4, 0), lShoulderRot),
    _BoneDef('LeftArm', 8, Vec3(0, 14, 0)),
    const _BoneDef('LeftForeArm', 9, Vec3(0, 22, 0)),
    const _BoneDef('LeftHand', 10, Vec3(0, 22, 0)),
    _BoneDef('RightShoulder', 3, Vec3(-5, 4, 0), rShoulderRot),
    _BoneDef('RightArm', 12, Vec3(0, 14, 0)),
    const _BoneDef('RightForeArm', 13, Vec3(0, 22, 0)),
    const _BoneDef('RightHand', 14, Vec3(0, 22, 0)),
    const _BoneDef('LeftUpLeg', 0, Vec3(9, -8, 0)),
    const _BoneDef('LeftLeg', 16, Vec3(0, -40, 0)),
    const _BoneDef('LeftFoot', 17, Vec3(0, -38, 0)),
    const _BoneDef('LeftToeBase', 18, Vec3(0, -8, 12)),
    const _BoneDef('RightUpLeg', 0, Vec3(-9, -8, 0)),
    const _BoneDef('RightLeg', 20, Vec3(0, -40, 0)),
    const _BoneDef('RightFoot', 21, Vec3(0, -38, 0)),
    const _BoneDef('RightToeBase', 22, Vec3(0, -8, 12)),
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

  // Skin UV quadrant: (0.1..0.4, 0.1..0.4); Face front UV: (0.0..0.48, 0.0..0.48)
  // Shirt UV quadrant: (0.6..0.9, 0.1..0.4)
  // Pants UV quadrant: (0.1..0.4, 0.6..0.9)
  // Shoes UV quadrant: (0.6..0.9, 0.6..0.9)

  // Head box (joint 5)
  final headCenterY = 1.42 * s + 0.135 * hs;
  mb.addBox(
    min: Vec3(-0.125 * hs, headCenterY - 0.135 * hs, -0.125 * hs),
    max: Vec3(0.125 * hs, headCenterY + 0.135 * hs, 0.125 * hs),
    jointIndex: 5,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.02,
    frontVMin: 0.02,
    frontUMax: 0.46,
    frontVMax: 0.46,
  );
  // Neck (joint 4)
  mb.addBox(
    min: Vec3(-0.05 * s, 1.35 * s, -0.05 * s),
    max: Vec3(0.05 * s, 1.42 * s, 0.05 * s),
    jointIndex: 4,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.03,
    frontVMin: 0.03,
    frontUMax: 0.08,
    frontVMax: 0.08,
  );
  // Torso: Spine02 (1), Spine01 (2), Spine (3)
  mb.addBox(
    min: Vec3(-0.14 * s, 0.98 * s, -0.09 * s),
    max: Vec3(0.14 * s, 1.12 * s, 0.09 * s),
    jointIndex: 1,
    uMin: 0.6,
    vMin: 0.1,
    uMax: 0.9,
    vMax: 0.4,
    frontUMin: 0.6,
    frontVMin: 0.1,
    frontUMax: 0.9,
    frontVMax: 0.4,
  );
  mb.addBox(
    min: Vec3(-0.15 * s, 1.12 * s, -0.095 * s),
    max: Vec3(0.15 * s, 1.24 * s, 0.095 * s),
    jointIndex: 2,
    uMin: 0.6,
    vMin: 0.1,
    uMax: 0.9,
    vMax: 0.4,
    frontUMin: 0.6,
    frontVMin: 0.1,
    frontUMax: 0.9,
    frontVMax: 0.4,
  );
  mb.addBox(
    min: Vec3(-0.16 * s, 1.24 * s, -0.10 * s),
    max: Vec3(0.16 * s, 1.35 * s, 0.10 * s),
    jointIndex: 3,
    uMin: 0.6,
    vMin: 0.1,
    uMax: 0.9,
    vMax: 0.4,
    frontUMin: 0.6,
    frontVMin: 0.1,
    frontUMax: 0.9,
    frontVMax: 0.4,
  );

  // Left Arm (9), LeftForeArm (10), LeftHand (11)
  mb.addBox(
    min: Vec3(0.16 * s, 1.24 * s, -0.055 * s),
    max: Vec3(0.41 * s, 1.34 * s, 0.055 * s),
    jointIndex: 9,
    uMin: 0.6,
    vMin: 0.1,
    uMax: 0.9,
    vMax: 0.4,
    frontUMin: 0.6,
    frontVMin: 0.1,
    frontUMax: 0.9,
    frontVMax: 0.4,
  );
  mb.addBox(
    min: Vec3(0.41 * s, 1.25 * s, -0.045 * s),
    max: Vec3(0.63 * s, 1.33 * s, 0.045 * s),
    jointIndex: 10,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.03,
    frontVMin: 0.03,
    frontUMax: 0.08,
    frontVMax: 0.08,
  );
  mb.addBox(
    min: Vec3(0.63 * s, 1.245 * s, -0.045 * s),
    max: Vec3(0.73 * s, 1.335 * s, 0.045 * s),
    jointIndex: 11,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.03,
    frontVMin: 0.03,
    frontUMax: 0.08,
    frontVMax: 0.08,
  );

  // Right Arm (13), RightForeArm (14), RightHand (15)
  mb.addBox(
    min: Vec3(-0.41 * s, 1.24 * s, -0.055 * s),
    max: Vec3(-0.16 * s, 1.34 * s, 0.055 * s),
    jointIndex: 13,
    uMin: 0.6,
    vMin: 0.1,
    uMax: 0.9,
    vMax: 0.4,
    frontUMin: 0.6,
    frontVMin: 0.1,
    frontUMax: 0.9,
    frontVMax: 0.4,
  );
  mb.addBox(
    min: Vec3(-0.63 * s, 1.25 * s, -0.045 * s),
    max: Vec3(-0.41 * s, 1.33 * s, 0.045 * s),
    jointIndex: 14,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.03,
    frontVMin: 0.03,
    frontUMax: 0.08,
    frontVMax: 0.08,
  );
  mb.addBox(
    min: Vec3(-0.73 * s, 1.245 * s, -0.045 * s),
    max: Vec3(-0.63 * s, 1.335 * s, 0.045 * s),
    jointIndex: 15,
    uMin: 0.03,
    vMin: 0.03,
    uMax: 0.08,
    vMax: 0.08,
    frontUMin: 0.03,
    frontVMin: 0.03,
    frontUMax: 0.08,
    frontVMax: 0.08,
  );

  // Hips (0) + Legs (16,17,18 & 20,21,22)
  mb.addBox(
    min: Vec3(-0.14 * s, 0.86 * s, -0.09 * s),
    max: Vec3(0.14 * s, 0.98 * s, 0.09 * s),
    jointIndex: 0,
    uMin: 0.1,
    vMin: 0.6,
    uMax: 0.4,
    vMax: 0.9,
    frontUMin: 0.1,
    frontVMin: 0.6,
    frontUMax: 0.4,
    frontVMax: 0.9,
  );
  // LeftUpLeg (16), LeftLeg (17), LeftFoot (18)
  mb.addBox(
    min: Vec3(0.03 * s, 0.46 * s, -0.07 * s),
    max: Vec3(0.15 * s, 0.86 * s, 0.07 * s),
    jointIndex: 16,
    uMin: 0.1,
    vMin: 0.6,
    uMax: 0.4,
    vMax: 0.9,
    frontUMin: 0.1,
    frontVMin: 0.6,
    frontUMax: 0.4,
    frontVMax: 0.9,
  );
  mb.addBox(
    min: Vec3(0.035 * s, 0.08 * s, -0.06 * s),
    max: Vec3(0.145 * s, 0.46 * s, 0.06 * s),
    jointIndex: 17,
    uMin: 0.1,
    vMin: 0.6,
    uMax: 0.4,
    vMax: 0.9,
    frontUMin: 0.1,
    frontVMin: 0.6,
    frontUMax: 0.4,
    frontVMax: 0.9,
  );
  mb.addBox(
    min: Vec3(0.03 * s, 0.0 * s, -0.06 * s),
    max: Vec3(0.15 * s, 0.08 * s, 0.13 * s),
    jointIndex: 18,
    uMin: 0.6,
    vMin: 0.6,
    uMax: 0.9,
    vMax: 0.9,
    frontUMin: 0.6,
    frontVMin: 0.6,
    frontUMax: 0.9,
    frontVMax: 0.9,
  );

  // RightUpLeg (20), RightLeg (21), RightFoot (22)
  mb.addBox(
    min: Vec3(-0.15 * s, 0.46 * s, -0.07 * s),
    max: Vec3(-0.03 * s, 0.86 * s, 0.07 * s),
    jointIndex: 20,
    uMin: 0.1,
    vMin: 0.6,
    uMax: 0.4,
    vMax: 0.9,
    frontUMin: 0.1,
    frontVMin: 0.6,
    frontUMax: 0.4,
    frontVMax: 0.9,
  );
  mb.addBox(
    min: Vec3(-0.145 * s, 0.08 * s, -0.06 * s),
    max: Vec3(-0.035 * s, 0.46 * s, 0.06 * s),
    jointIndex: 21,
    uMin: 0.1,
    vMin: 0.6,
    uMax: 0.4,
    vMax: 0.9,
    frontUMin: 0.1,
    frontVMin: 0.6,
    frontUMax: 0.4,
    frontVMax: 0.9,
  );
  mb.addBox(
    min: Vec3(-0.15 * s, 0.0 * s, -0.06 * s),
    max: Vec3(-0.03 * s, 0.08 * s, 0.13 * s),
    jointIndex: 22,
    uMin: 0.6,
    vMin: 0.6,
    uMax: 0.9,
    vMax: 0.9,
    frontUMin: 0.6,
    frontVMin: 0.6,
    frontUMax: 0.9,
    frontVMax: 0.9,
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
    imgBv = gb.addBufferView(_buildBodyAtlasPng());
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

    // LeftArm (9) & RightArm (13) lowered + swinging
    addRotChannel(9, [
      rx(0) * rz(-armZ),
      rx(swing * 0.8) * rz(-armZ),
      rx(0) * rz(-armZ),
      rx(-swing * 0.8) * rz(-armZ),
      rx(0) * rz(-armZ),
    ]);
    addRotChannel(13, [
      rx(0) * rz(armZ),
      rx(-swing * 0.8) * rz(armZ),
      rx(0) * rz(armZ),
      rx(swing * 0.8) * rz(armZ),
      rx(0) * rz(armZ),
    ]);
    // LeftUpLeg (16) & RightUpLeg (20)
    addRotChannel(16, [rx(0), rx(-swing), rx(0), rx(swing), rx(0)]);
    addRotChannel(20, [rx(0), rx(swing), rx(0), rx(-swing), rx(0)]);
    // LeftLeg (17) & RightLeg (21)
    addRotChannel(17, [rx(10), rx(kneePeak), rx(10), rx(12), rx(10)]);
    addRotChannel(21, [rx(10), rx(12), rx(10), rx(kneePeak), rx(10)]);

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

Uint8List _buildStaticGlb({
  required String name,
  required List<
    ({
      _MeshBuilder mesh,
      String matName,
      List<double> baseColorFactor,
      String alphaMode,
      bool doubleSided,
    })
  >
  parts,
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

Uint8List _buildHairBobGlb() {
  final mb = _MeshBuilder();
  // Hollow head cavity centered at (0, 0, 0) with inner radius ~0.13m:
  // Crown cap (above head)
  mb.addBox(
    min: const Vec3(-0.16, 0.08, -0.16),
    max: const Vec3(0.16, 0.17, 0.16),
  );
  // Back drape (behind head: z in [-0.17, -0.08], extends below jaw)
  mb.addBox(
    min: const Vec3(-0.16, -0.16, -0.17),
    max: const Vec3(0.16, 0.14, -0.08),
  );
  // Left side bob lock
  mb.addBox(
    min: const Vec3(0.12, -0.14, -0.12),
    max: const Vec3(0.17, 0.14, 0.10),
  );
  // Right side bob lock
  mb.addBox(
    min: const Vec3(-0.17, -0.14, -0.12),
    max: const Vec3(-0.12, 0.14, 0.10),
  );
  // Front bangs (in front of forehead: z in [0.11, 0.16], y in [0.05, 0.15])
  mb.addBox(
    min: const Vec3(-0.14, 0.05, 0.11),
    max: const Vec3(0.14, 0.15, 0.16),
  );

  return _buildStaticGlb(
    name: 'hair_bob',
    parts: [
      (
        mesh: mb,
        matName: 'HairMat',
        baseColorFactor: [0.22, 0.15, 0.12, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: true,
      ),
    ],
  );
}

Uint8List _buildGlassesRoundGlb() {
  final frame = _MeshBuilder();
  // Bridge & rims around eye level (z ~ 0.145)
  frame.addBox(
    min: const Vec3(-0.11, -0.02, 0.14),
    max: const Vec3(-0.02, 0.04, 0.155),
  );
  frame.addBox(
    min: const Vec3(0.02, -0.02, 0.14),
    max: const Vec3(0.11, 0.04, 0.155),
  );
  frame.addBox(
    min: const Vec3(-0.02, 0.005, 0.14),
    max: const Vec3(0.02, 0.025, 0.155),
  );
  // Side temples
  frame.addBox(
    min: const Vec3(0.11, 0.0, -0.04),
    max: const Vec3(0.13, 0.02, 0.15),
  );
  frame.addBox(
    min: const Vec3(-0.13, 0.0, -0.04),
    max: const Vec3(-0.11, 0.02, 0.15),
  );

  final lens = _MeshBuilder();
  // Semi-transparent lenses slightly in front of frame inner openings
  lens.addBox(
    min: const Vec3(-0.10, -0.01, 0.156),
    max: const Vec3(-0.03, 0.03, 0.164),
  );
  lens.addBox(
    min: const Vec3(0.03, -0.01, 0.156),
    max: const Vec3(0.10, 0.03, 0.164),
  );

  return _buildStaticGlb(
    name: 'acc_glasses_round',
    parts: [
      (
        mesh: frame,
        matName: 'FrameMat',
        baseColorFactor: [0.16, 0.14, 0.18, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: true,
      ),
      (
        mesh: lens,
        matName: 'LensGlass',
        baseColorFactor: [0.68, 0.86, 0.96, 0.45],
        alphaMode: 'BLEND',
        doubleSided: true,
      ),
    ],
  );
}

Uint8List _buildHelmetMotoGlb() {
  final shell = _MeshBuilder();
  // Top dome, back, sides, chin bar (leaving front face opening for visor)
  shell.addBox(
    min: const Vec3(-0.16, 0.07, -0.16),
    max: const Vec3(0.16, 0.18, 0.16),
  );
  shell.addBox(
    min: const Vec3(-0.16, -0.13, -0.17),
    max: const Vec3(0.16, 0.08, -0.07),
  );
  shell.addBox(
    min: const Vec3(0.12, -0.13, -0.11),
    max: const Vec3(0.17, 0.08, 0.12),
  );
  shell.addBox(
    min: const Vec3(-0.17, -0.13, -0.11),
    max: const Vec3(-0.12, 0.08, 0.12),
  );
  shell.addBox(
    min: const Vec3(-0.14, -0.13, 0.09),
    max: const Vec3(0.14, -0.05, 0.17),
  );

  final visor = _MeshBuilder();
  // Front semi-transparent visor covering upper face
  visor.addBox(
    min: const Vec3(-0.13, -0.05, 0.145),
    max: const Vec3(0.13, 0.075, 0.172),
  );

  return _buildStaticGlb(
    name: 'acc_helmet_moto',
    parts: [
      (
        mesh: shell,
        matName: 'HelmetShell',
        baseColorFactor: [0.85, 0.22, 0.20, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: true,
      ),
      (
        mesh: visor,
        matName: 'HelmetVisor',
        baseColorFactor: [0.18, 0.24, 0.34, 0.58],
        alphaMode: 'BLEND',
        doubleSided: true,
      ),
    ],
  );
}

Uint8List _buildPropMugGlb() {
  final mb = _MeshBuilder();
  mb.addBox(
    min: const Vec3(-0.06, 0.0, -0.06),
    max: const Vec3(0.06, 0.12, 0.06),
  );
  mb.addBox(
    min: const Vec3(0.06, 0.03, -0.015),
    max: const Vec3(0.10, 0.09, 0.015),
  );
  return _buildStaticGlb(
    name: 'prop_mug',
    parts: [
      (
        mesh: mb,
        matName: 'Ceramic',
        baseColorFactor: [0.92, 0.88, 0.80, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: false,
      ),
    ],
  );
}

Uint8List _buildVehSedanGlb() {
  final body = _MeshBuilder();
  body.addBox(
    min: const Vec3(-0.9, 0.25, -2.0),
    max: const Vec3(0.9, 0.85, 2.0),
  );
  body.addBox(
    min: const Vec3(-0.78, 0.85, -1.0),
    max: const Vec3(0.78, 1.38, 0.7),
  );

  final wheels = _MeshBuilder();
  for (final z in [-1.25, 1.25]) {
    for (final x in [-0.92, 0.72]) {
      wheels.addBox(
        min: Vec3(x, 0.0, z - 0.28),
        max: Vec3(x + 0.20, 0.56, z + 0.28),
      );
    }
  }

  return _buildStaticGlb(
    name: 'veh_car_sedan',
    parts: [
      (
        mesh: body,
        matName: 'CarPaint',
        baseColorFactor: [0.18, 0.56, 0.78, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: false,
      ),
      (
        mesh: wheels,
        matName: 'Rubber',
        baseColorFactor: [0.16, 0.16, 0.20, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: false,
      ),
    ],
  );
}

Uint8List _buildAniCoquiGlb() {
  final frog = _MeshBuilder();
  // Body & head
  frog.addBox(
    min: const Vec3(-0.10, 0.04, -0.12),
    max: const Vec3(0.10, 0.16, 0.12),
  );
  // Hind legs
  frog.addBox(
    min: const Vec3(-0.15, 0.0, -0.14),
    max: const Vec3(-0.08, 0.09, -0.02),
  );
  frog.addBox(
    min: const Vec3(0.08, 0.0, -0.14),
    max: const Vec3(0.15, 0.09, -0.02),
  );
  // Front legs
  frog.addBox(
    min: const Vec3(-0.12, 0.0, 0.04),
    max: const Vec3(-0.07, 0.08, 0.11),
  );
  frog.addBox(
    min: const Vec3(0.07, 0.0, 0.04),
    max: const Vec3(0.12, 0.08, 0.11),
  );

  final eyes = _MeshBuilder();
  eyes.addBox(
    min: const Vec3(-0.08, 0.15, 0.05),
    max: const Vec3(-0.03, 0.20, 0.11),
  );
  eyes.addBox(
    min: const Vec3(0.03, 0.15, 0.05),
    max: const Vec3(0.08, 0.20, 0.11),
  );

  return _buildStaticGlb(
    name: 'ani_coqui',
    parts: [
      (
        mesh: frog,
        matName: 'FrogSkin',
        baseColorFactor: [0.62, 0.44, 0.24, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: false,
      ),
      (
        mesh: eyes,
        matName: 'FrogEyes',
        baseColorFactor: [0.12, 0.10, 0.10, 1.0],
        alphaMode: 'OPAQUE',
        doubleSided: false,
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
