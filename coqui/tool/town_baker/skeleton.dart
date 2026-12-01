import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';

enum TownPoseId {
  idle('idle', 2, fps: 4, frameDurationMs: 250, loop: true),
  walk('walk', 6, fps: 10, frameDurationMs: 100, loop: true),
  run('run', 6, fps: 14, frameDurationMs: 71, loop: true),
  hungry('hungry', 2, fps: 4, frameDurationMs: 250, loop: true),
  tired('tired', 2, fps: 4, frameDurationMs: 250, loop: true),
  unwell('unwell', 2, fps: 4, frameDurationMs: 250, loop: true),
  slump('slump', 2, fps: 4, frameDurationMs: 250, loop: true),
  seated('seated', 2, fps: 4, frameDurationMs: 250, loop: true),
  mamaKneeling('mama_kneeling', 2, fps: 4, frameDurationMs: 250, loop: true);

  const TownPoseId(
    this.id,
    this.frameCount, {
    required this.fps,
    required this.frameDurationMs,
    required this.loop,
  });

  final String id;
  final int frameCount;
  final int fps;
  final int frameDurationMs;
  final bool loop;
}

class Bbox3d {
  const Bbox3d({required this.min, required this.max});

  final Vec3 min;
  final Vec3 max;

  Vec3 get size => max - min;
  Vec3 get center => (min + max) * 0.5;
}

class PoseMetrics {
  const PoseMetrics({
    required this.feetY,
    required this.headCenter,
    required this.headTop,
    required this.headRadius,
    required this.leftHand,
    required this.rightHand,
    required this.bbox3d,
  });

  final double feetY;
  final Vec3 headCenter;
  final Vec3 headTop;
  final double headRadius;
  final Vec3 leftHand;
  final Vec3 rightHand;
  final Bbox3d bbox3d;
}

class SkinnedPrimitive {
  const SkinnedPrimitive({
    required this.positions,
    required this.normals,
    required this.texCoords,
    required this.indices,
    required this.materialIndex,
    required this.dominantBoneNames,
  });

  /// World-space XYZ positions (3 floats per vertex).
  final Float32List positions;

  /// World-space XYZ normals (3 floats per vertex), or null for flat normals.
  final Float32List? normals;

  /// UV coords (2 floats per vertex) or null.
  final Float32List? texCoords;

  final Uint32List indices;
  final int materialIndex;

  /// Lowercase dominant bone name per vertex (empty if static/unskinned).
  final List<String> dominantBoneNames;
}

class EvaluatedPose {
  const EvaluatedPose({
    required this.primitives,
    required this.metrics,
    required this.worldMatrices,
    required this.jointNamesByNode,
  });

  final List<SkinnedPrimitive> primitives;
  final PoseMetrics metrics;
  final List<Mat4> worldMatrices;
  final Map<String, int> jointNamesByNode;
}

class ProceduralPoseSpec {
  const ProceduralPoseSpec({
    this.worldRotDeltas = const {},
    this.hipsWorldOffset = Vec3.zero,
  });

  /// Keyed by canonical lowercase bone name.
  final Map<String, Quat> worldRotDeltas;

  /// Offset in world meters applied to Hips (converted by inverse parent scale).
  final Vec3 hipsWorldOffset;
}

class SkeletonEvaluator {
  SkeletonEvaluator(this.model) {
    _parentIndex = List<int>.filled(model.nodes.length, -1);
    for (var i = 0; i < model.nodes.length; i++) {
      for (final c in model.nodes[i].children) {
        if (c >= 0 && c < model.nodes.length) {
          _parentIndex[c] = i;
        }
      }
      final lower = model.nodes[i].name.toLowerCase();
      _nodeByLowerName.putIfAbsent(lower, () => i);
    }

    _restWorld = _computeWorldMatrices(
      List<Mat4>.generate(
        model.nodes.length,
        (i) => model.nodes[i].localMatrix,
      ),
    );
    _parentRestWorld = List<Mat4>.generate(model.nodes.length, (i) {
      final p = _parentIndex[i];
      return p >= 0 ? _restWorld[p] : Mat4.identity();
    });
    _qParentRestWorld = List<Quat>.generate(
      model.nodes.length,
      (i) => _parentRestWorld[i].extractRotation(),
    );
    _parentRestScale = List<Vec3>.generate(
      model.nodes.length,
      (i) => _parentRestWorld[i].extractScale(),
    );

    final hipsIdx = findNodeIndex('hips');
    if (hipsIdx != null) {
      _hipsRestY = _restWorld[hipsIdx].transformPoint(Vec3.zero).y;
    } else {
      _hipsRestY = 0.94;
    }
  }

  final GlbModel model;
  late final List<int> _parentIndex;
  late final List<Mat4> _restWorld;
  late final List<Mat4> _parentRestWorld;
  late final List<Quat> _qParentRestWorld;
  late final List<Vec3> _parentRestScale;
  late final double _hipsRestY;
  final Map<String, int> _nodeByLowerName = {};

  double get hipsRestY => _hipsRestY;

  int? findNodeIndex(String lowerName) =>
      _nodeByLowerName[lowerName.toLowerCase()];

  List<Mat4> _computeWorldMatrices(List<Mat4> localMatrices) {
    final world = List<Mat4>.filled(model.nodes.length, Mat4.identity());
    void visit(int idx, Mat4 parentWorld) {
      final w = parentWorld * localMatrices[idx];
      world[idx] = w;
      for (final c in model.nodes[idx].children) {
        if (c >= 0 && c < model.nodes.length) {
          visit(c, w);
        }
      }
    }

    for (final r in model.rootNodes) {
      if (r >= 0 && r < model.nodes.length) {
        visit(r, Mat4.identity());
      }
    }
    return world;
  }

  EvaluatedPose evaluateRest() =>
      evaluateProcedural(const ProceduralPoseSpec());

  EvaluatedPose evaluateProcedural(ProceduralPoseSpec spec) {
    final locals = List<Mat4>.generate(model.nodes.length, (i) {
      final n = model.nodes[i];
      final lower = n.name.toLowerCase();
      var t = n.translation;
      var r = n.rotation;
      final s = n.scale;

      final worldDelta = spec.worldRotDeltas[lower];
      if (worldDelta != null) {
        final qParent = _qParentRestWorld[i];
        r = (qParent.conjugate() * worldDelta * qParent * n.rotation)
            .normalized();
      }
      if (lower == 'hips' && spec.hipsWorldOffset.lengthSquared > 1e-12) {
        final ps = _parentRestScale[i];
        final sx = ps.x.abs() > 1e-8 ? ps.x : 1.0;
        final sy = ps.y.abs() > 1e-8 ? ps.y : 1.0;
        final sz = ps.z.abs() > 1e-8 ? ps.z : 1.0;
        t = Vec3(
          t.x + spec.hipsWorldOffset.x / sx,
          t.y + spec.hipsWorldOffset.y / sy,
          t.z + spec.hipsWorldOffset.z / sz,
        );
      }

      if (worldDelta == null &&
          (lower != 'hips' || spec.hipsWorldOffset.lengthSquared <= 1e-12) &&
          n.hasMatrix) {
        return n.localMatrix;
      }
      return Mat4.fromTrs(t, r, s);
    });

    final world = _computeWorldMatrices(locals);
    return _skinAndMeasure(world);
  }

  EvaluatedPose evaluateAnimation(GlbAnimation anim, double timeSeconds) {
    final dur = anim.duration;
    final t = dur > 1e-6 ? (timeSeconds % dur + dur) % dur : 0.0;

    final translations = List<Vec3>.generate(
      model.nodes.length,
      (i) => model.nodes[i].translation,
    );
    final rotations = List<Quat>.generate(
      model.nodes.length,
      (i) => model.nodes[i].rotation,
    );
    final scales = List<Vec3>.generate(
      model.nodes.length,
      (i) => model.nodes[i].scale,
    );
    final overridden = List<bool>.filled(model.nodes.length, false);

    // Track Hips baseline X/Z at t=0 so forward root motion stays centered.
    Vec3? hipsStartTranslation;
    var hipsNodeIdx = -1;

    for (final ch in anim.channels) {
      final nodeIdx = _nodeByLowerName[ch.targetNodeName.toLowerCase()];
      if (nodeIdx == null) continue;
      final sampler = anim.samplers[ch.samplerIndex];
      overridden[nodeIdx] = true;

      if (ch.path == 'translation') {
        final v = _sampleVec3(sampler, t);
        if (ch.targetNodeName.toLowerCase() == 'hips') {
          hipsNodeIdx = nodeIdx;
          hipsStartTranslation = _sampleVec3(sampler, 0.0);
        }
        translations[nodeIdx] = v;
      } else if (ch.path == 'rotation') {
        rotations[nodeIdx] = _sampleQuat(sampler, t);
      } else if (ch.path == 'scale') {
        scales[nodeIdx] = _sampleVec3(sampler, t);
      }
    }

    if (hipsNodeIdx >= 0 && hipsStartTranslation != null) {
      // Remove excessive horizontal drift while preserving subtle lateral sway.
      final cur = translations[hipsNodeIdx];
      final dx = cur.x - hipsStartTranslation.x;
      final dz = cur.z - hipsStartTranslation.z;
      if (dx.abs() > 15.0 || dz.abs() > 15.0) {
        translations[hipsNodeIdx] = Vec3(
          hipsStartTranslation.x,
          cur.y,
          hipsStartTranslation.z,
        );
      }
    }

    final locals = List<Mat4>.generate(model.nodes.length, (i) {
      if (!overridden[i] && model.nodes[i].hasMatrix) {
        return model.nodes[i].localMatrix;
      }
      return Mat4.fromTrs(translations[i], rotations[i], scales[i]);
    });

    final world = _computeWorldMatrices(locals);
    return _skinAndMeasure(world);
  }

  EvaluatedPose evaluatePose(
    TownPoseId pose,
    int frameIndex, {
    GlbAnimation? walkAnim,
    GlbAnimation? runAnim,
  }) {
    if (pose == TownPoseId.walk && walkAnim != null && walkAnim.duration > 0) {
      final t = (frameIndex / pose.frameCount) * walkAnim.duration;
      return evaluateAnimation(walkAnim, t);
    }
    if (pose == TownPoseId.run && runAnim != null && runAnim.duration > 0) {
      final t = (frameIndex / pose.frameCount) * runAnim.duration;
      return evaluateAnimation(runAnim, t);
    }
    return evaluateProcedural(proceduralSpecForPose(pose, frameIndex));
  }

  ProceduralPoseSpec proceduralSpecForPose(TownPoseId pose, int frameIndex) {
    const deg = math.pi / 180.0;
    Quat rx(double d) => Quat.fromAxisAngle(Vec3.unitX, d * deg);
    Quat ry(double d) => Quat.fromAxisAngle(Vec3.unitY, d * deg);
    Quat rz(double d) => Quat.fromAxisAngle(Vec3.unitZ, d * deg);

    final f = frameIndex % pose.frameCount;

    switch (pose) {
      case TownPoseId.idle:
        final breath = f == 0 ? 0.0 : 1.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, breath * 0.006 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine': rx(-breath * 1.5),
            'head': rx(breath * 1.0),
            'leftshoulder': rz(-4.0 - breath * 1.5),
            'rightshoulder': rz(4.0 + breath * 1.5),
            'leftarm': rx(-4.0) * rz(-68.0 - breath * 1.5),
            'rightarm': rx(-4.0) * rz(68.0 + breath * 1.5),
            'leftforearm': rz(4.0) * rx(-10.0),
            'rightforearm': rz(-4.0) * rx(-10.0),
          },
        );

      case TownPoseId.walk:
        final phase = (f / pose.frameCount) * 2.0 * math.pi;
        final s = math.sin(phase);
        final bob = math.cos(phase * 2.0) * 0.018 * _hipsRestY;
        final legA = -28.0 * s;
        final legB = 28.0 * s;
        final kneeA = math.max(0.0, s) * 32.0 + 8.0;
        final kneeB = math.max(0.0, -s) * 32.0 + 8.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, bob, 0),
          worldRotDeltas: {
            'hips': ry(4.0 * s),
            'spine01': ry(-4.0 * s) * rx(3.0),
            'leftarm': rx(24.0 * s) * rz(-68.0),
            'rightarm': rx(-24.0 * s) * rz(68.0),
            'leftforearm': rx(-14.0 - math.max(0.0, -s) * 14.0),
            'rightforearm': rx(-14.0 - math.max(0.0, s) * 14.0),
            'leftupleg': rx(legA),
            'rightupleg': rx(legB),
            'leftleg': rx(kneeA),
            'rightleg': rx(kneeB),
            'leftfoot': rx(-kneeA * 0.4),
            'rightfoot': rx(-kneeB * 0.4),
          },
        );

      case TownPoseId.run:
        final phase = (f / pose.frameCount) * 2.0 * math.pi;
        final s = math.sin(phase);
        final bob = -math.cos(phase * 2.0) * 0.032 * _hipsRestY;
        final legA = -46.0 * s - 8.0;
        final legB = 46.0 * s - 8.0;
        final kneeA = math.max(0.0, s) * 65.0 + 18.0;
        final kneeB = math.max(0.0, -s) * 65.0 + 18.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, bob, 0),
          worldRotDeltas: {
            'hips': ry(7.0 * s) * rx(8.0),
            'spine01': ry(-6.0 * s) * rx(10.0),
            'head': rx(-8.0),
            'leftarm': rx(42.0 * s) * rz(-62.0),
            'rightarm': rx(-42.0 * s) * rz(62.0),
            'leftforearm': rx(-65.0),
            'rightforearm': rx(-65.0),
            'leftupleg': rx(legA),
            'rightupleg': rx(legB),
            'leftleg': rx(kneeA),
            'rightleg': rx(kneeB),
            'leftfoot': rx(-18.0),
            'rightfoot': rx(-18.0),
          },
        );

      case TownPoseId.hungry:
        final sway = f == 0 ? 0.0 : 2.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.02 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8.0 + sway),
            'spine01': rx(10.0),
            'spine': rx(6.0),
            'head': rx(16.0 + sway) * rz(4.0),
            'leftarm': rx(-6.0) * rz(-70.0),
            'leftforearm': rx(-16.0),
            'rightarm': rx(-20.0) * rz(52.0),
            'rightforearm': rz(64.0) * rx(-72.0),
            'righthand': rz(15.0),
          },
        );

      case TownPoseId.tired:
        final droop = f == 0 ? 0.0 : 2.5;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.05 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8.0),
            'spine01': rx(10.0 + droop),
            'spine': rx(8.0),
            'head': rx(22.0 + droop),
            'leftshoulder': rz(-8.0),
            'rightshoulder': rz(8.0),
            'leftarm': rx(-8.0) * rz(-76.0),
            'rightarm': rx(-8.0) * rz(76.0),
            'leftforearm': rx(-8.0),
            'rightforearm': rx(-8.0),
            'leftupleg': rx(-12.0),
            'rightupleg': rx(-12.0),
            'leftleg': rx(22.0),
            'rightleg': rx(22.0),
            'leftfoot': rx(-10.0),
            'rightfoot': rx(-10.0),
          },
        );

      case TownPoseId.unwell:
        final shiver = f == 0 ? -2.0 : 2.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.04 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(9.0),
            'spine01': rx(11.0),
            'spine': rx(8.0) * ry(shiver),
            'head': rx(24.0) * rz(-5.0),
            'leftarm': rx(-28.0) * rz(-68.0),
            'leftforearm': rz(-54.0) * rx(-72.0),
            'rightarm': rx(-52.0) * rz(66.0),
            'rightforearm': rz(26.0) * rx(-92.0),
            'leftupleg': rx(-10.0),
            'rightupleg': rx(-10.0),
            'leftleg': rx(18.0),
            'rightleg': rx(18.0),
          },
        );

      case TownPoseId.slump:
        final nod = f == 0 ? 0.0 : 3.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.38 * _hipsRestY, 0),
          worldRotDeltas: {
            'hips': rx(10.0),
            'spine02': rx(14.0),
            'spine01': rx(16.0),
            'spine': rx(14.0),
            'head': rx(26.0 + nod),
            'leftshoulder': rz(-10.0),
            'rightshoulder': rz(10.0),
            'leftarm': rx(-12.0) * rz(-74.0),
            'rightarm': rx(-12.0) * rz(74.0),
            'leftforearm': rx(-18.0),
            'rightforearm': rx(-18.0),
            'leftupleg': rx(-68.0),
            'rightupleg': rx(-68.0),
            'leftleg': rx(102.0),
            'rightleg': rx(102.0),
            'leftfoot': rx(-34.0),
            'rightfoot': rx(-34.0),
          },
        );

      case TownPoseId.seated:
        final breath = f == 0 ? 0.0 : 1.5;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.28 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine01': rx(4.0 + breath),
            'head': rx(2.0 - breath),
            'leftarm': rx(-30.0) * rz(-66.0),
            'rightarm': rx(-30.0) * rz(66.0),
            'leftforearm': rz(-18.0) * rx(-32.0),
            'rightforearm': rz(18.0) * rx(-32.0),
            'leftupleg': rx(-85.0),
            'rightupleg': rx(-85.0),
            'leftleg': rx(85.0),
            'rightleg': rx(85.0),
          },
        );

      case TownPoseId.mamaKneeling:
        final reach = f == 0 ? 0.0 : 3.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.42 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8.0),
            'spine01': rx(8.0),
            'spine': rx(6.0),
            'head': rx(-10.0),
            'leftarm': rx(-30.0 - reach) * rz(-54.0),
            'rightarm': rx(-30.0 - reach) * rz(54.0),
            'leftforearm': rz(-12.0) * rx(-34.0),
            'rightforearm': rz(12.0) * rx(-34.0),
            'leftupleg': rx(-75.0),
            'leftleg': rx(86.0),
            'leftfoot': rx(-11.0),
            'rightupleg': rx(8.0),
            'rightleg': rx(95.0),
            'rightfoot': rx(28.0),
          },
        );
    }
  }

  EvaluatedPose _skinAndMeasure(List<Mat4> world) {
    final skinnedPrims = <SkinnedPrimitive>[];

    var minX = double.infinity;
    var minY = double.infinity;
    var minZ = double.infinity;
    var maxX = -double.infinity;
    var maxY = -double.infinity;
    var maxZ = -double.infinity;

    for (var ni = 0; ni < model.nodes.length; ni++) {
      final node = model.nodes[ni];
      final meshIdx = node.meshIndex;
      if (meshIdx == null || meshIdx >= model.meshes.length) continue;

      final mesh = model.meshes[meshIdx];
      final skin =
          node.skinIndex != null && node.skinIndex! < model.skins.length
          ? model.skins[node.skinIndex!]
          : null;

      List<Mat4>? skinMatrices;
      List<String>? jointLowerNames;
      if (skin != null) {
        skinMatrices = List<Mat4>.generate(skin.joints.length, (j) {
          final jNode = skin.joints[j];
          return world[jNode] * skin.inverseBindMatrices[j];
        });
        jointLowerNames = List<String>.generate(
          skin.joints.length,
          (j) => model.nodes[skin.joints[j]].name.toLowerCase(),
        );
      }

      for (final prim in mesh.primitives) {
        final vCount = prim.vertexCount;
        final outPos = Float32List(vCount * 3);
        final outNorm = prim.normals != null ? Float32List(vCount * 3) : null;
        final domBones = List<String>.filled(vCount, '');

        if (skinMatrices != null &&
            prim.joints != null &&
            prim.weights != null) {
          final jData = prim.joints!;
          final wData = prim.weights!;
          final inPos = prim.positions;
          final inNorm = prim.normals;

          for (var v = 0; v < vCount; v++) {
            final pBase = v * 3;
            final jBase = v * 4;
            final px = inPos[pBase];
            final py = inPos[pBase + 1];
            final pz = inPos[pBase + 2];

            var sx = 0.0;
            var sy = 0.0;
            var sz = 0.0;
            var nx = 0.0;
            var ny = 0.0;
            var nz = 0.0;
            var totalW = 0.0;
            var bestW = -1.0;
            var bestJoint = 0;

            for (var k = 0; k < 4; k++) {
              final w = wData[jBase + k];
              if (w <= 1e-6) continue;
              final ji = jData[jBase + k];
              if (ji >= skinMatrices.length) continue;
              final m = skinMatrices[ji].m;
              totalW += w;
              if (w > bestW) {
                bestW = w;
                bestJoint = ji;
              }
              sx += w * (m[0] * px + m[4] * py + m[8] * pz + m[12]);
              sy += w * (m[1] * px + m[5] * py + m[9] * pz + m[13]);
              sz += w * (m[2] * px + m[6] * py + m[10] * pz + m[14]);
              if (inNorm != null) {
                final inx = inNorm[pBase];
                final iny = inNorm[pBase + 1];
                final inz = inNorm[pBase + 2];
                nx += w * (m[0] * inx + m[4] * iny + m[8] * inz);
                ny += w * (m[1] * inx + m[5] * iny + m[9] * inz);
                nz += w * (m[2] * inx + m[6] * iny + m[10] * inz);
              }
            }

            if (totalW > 1e-6) {
              if ((totalW - 1.0).abs() > 1e-4) {
                sx /= totalW;
                sy /= totalW;
                sz /= totalW;
              }
              domBones[v] = jointLowerNames![bestJoint];
            } else {
              final wp = world[ni].transformPoint(Vec3(px, py, pz));
              sx = wp.x;
              sy = wp.y;
              sz = wp.z;
              if (inNorm != null) {
                final wn = world[ni].transformDirection(
                  Vec3(inNorm[pBase], inNorm[pBase + 1], inNorm[pBase + 2]),
                );
                nx = wn.x;
                ny = wn.y;
                nz = wn.z;
              }
            }

            outPos[pBase] = sx;
            outPos[pBase + 1] = sy;
            outPos[pBase + 2] = sz;
            if (sx < minX) minX = sx;
            if (sy < minY) minY = sy;
            if (sz < minZ) minZ = sz;
            if (sx > maxX) maxX = sx;
            if (sy > maxY) maxY = sy;
            if (sz > maxZ) maxZ = sz;

            if (outNorm != null) {
              final len = math.sqrt(nx * nx + ny * ny + nz * nz);
              if (len > 1e-8) {
                outNorm[pBase] = nx / len;
                outNorm[pBase + 1] = ny / len;
                outNorm[pBase + 2] = nz / len;
              } else {
                outNorm[pBase] = 0;
                outNorm[pBase + 1] = 1;
                outNorm[pBase + 2] = 0;
              }
            }
          }
        } else {
          final wm = world[ni];
          final inPos = prim.positions;
          final inNorm = prim.normals;
          for (var v = 0; v < vCount; v++) {
            final pBase = v * 3;
            final wp = wm.transformPoint(
              Vec3(inPos[pBase], inPos[pBase + 1], inPos[pBase + 2]),
            );
            outPos[pBase] = wp.x;
            outPos[pBase + 1] = wp.y;
            outPos[pBase + 2] = wp.z;
            if (wp.x < minX) minX = wp.x;
            if (wp.y < minY) minY = wp.y;
            if (wp.z < minZ) minZ = wp.z;
            if (wp.x > maxX) maxX = wp.x;
            if (wp.y > maxY) maxY = wp.y;
            if (wp.z > maxZ) maxZ = wp.z;

            if (outNorm != null && inNorm != null) {
              final wn = wm
                  .transformDirection(
                    Vec3(inNorm[pBase], inNorm[pBase + 1], inNorm[pBase + 2]),
                  )
                  .normalized();
              outNorm[pBase] = wn.x;
              outNorm[pBase + 1] = wn.y;
              outNorm[pBase + 2] = wn.z;
            }
          }
        }

        skinnedPrims.add(
          SkinnedPrimitive(
            positions: outPos,
            normals: outNorm,
            texCoords: prim.texCoords,
            indices: prim.indices,
            materialIndex: prim.materialIndex,
            dominantBoneNames: domBones,
          ),
        );
      }
    }

    if (!minX.isFinite) {
      minX = minY = minZ = 0;
      maxX = maxY = maxZ = 0;
    }
    final bbox = Bbox3d(
      min: Vec3(minX, minY, minZ),
      max: Vec3(maxX, maxY, maxZ),
    );

    Vec3 jointPos(String lowerName, Vec3 fallback) {
      final idx = _nodeByLowerName[lowerName];
      if (idx == null) return fallback;
      return world[idx].transformPoint(Vec3.zero);
    }

    final hasHeadJoint = _nodeByLowerName['head'] != null;
    final headBase = jointPos(
      'head',
      hasHeadJoint || (minY >= -0.05 && maxY > 1.0)
          ? Vec3(bbox.center.x, maxY * 0.84, bbox.center.z)
          : bbox.center,
    );
    final headEnd = jointPos(
      'head_end',
      hasHeadJoint || (minY >= -0.05 && maxY > 1.0)
          ? Vec3(headBase.x, maxY, headBase.z)
          : Vec3(bbox.center.x, maxY, bbox.center.z),
    );
    final headCenter = hasHeadJoint
        ? Vec3.lerp(headBase, headEnd, 0.45)
        : bbox.center;

    // Estimate headRadius from head_end or Head-weighted vertices.
    var headRadius = 0.5 * headBase.distanceTo(headEnd);
    if (_nodeByLowerName['head_end'] == null) {
      var maxHeadDist = 0.0;
      for (final sp in skinnedPrims) {
        for (var v = 0; v < sp.dominantBoneNames.length; v++) {
          if (sp.dominantBoneNames[v] == 'head') {
            final p = Vec3(
              sp.positions[v * 3],
              sp.positions[v * 3 + 1],
              sp.positions[v * 3 + 2],
            );
            final d = p.distanceTo(headCenter);
            if (d > maxHeadDist) maxHeadDist = d;
          }
        }
      }
      if (maxHeadDist > 0.02) headRadius = maxHeadDist;
    }
    if (headRadius < 0.03) {
      headRadius = math.max(0.05, bbox.size.y * 0.08);
    }

    final leftHand = jointPos(
      'lefthand',
      Vec3(maxX, bbox.center.y, bbox.center.z),
    );
    final rightHand = jointPos(
      'righthand',
      Vec3(minX, bbox.center.y, bbox.center.z),
    );

    final metrics = PoseMetrics(
      feetY: minY,
      headCenter: headCenter,
      headTop: headEnd,
      headRadius: headRadius,
      leftHand: leftHand,
      rightHand: rightHand,
      bbox3d: bbox,
    );

    return EvaluatedPose(
      primitives: skinnedPrims,
      metrics: metrics,
      worldMatrices: world,
      jointNamesByNode: Map<String, int>.unmodifiable(_nodeByLowerName),
    );
  }
}

Vec3 _sampleVec3(GlbAnimationSampler sampler, double time) {
  final times = sampler.inputTimes;
  final out = sampler.outputValues;
  if (times.isEmpty || out.length < 3) return Vec3.zero;
  if (times.length == 1 || time <= times.first) {
    final base = sampler.interpolation == 'CUBICSPLINE' ? 3 : 0;
    return Vec3(out[base], out[base + 1], out[base + 2]);
  }
  if (time >= times.last) {
    final k = times.length - 1;
    final base = sampler.interpolation == 'CUBICSPLINE' ? (k * 9 + 3) : (k * 3);
    return Vec3(out[base], out[base + 1], out[base + 2]);
  }

  var idx = 0;
  for (var i = 0; i < times.length - 1; i++) {
    if (time <= times[i + 1]) {
      idx = i;
      break;
    }
  }
  final t0 = times[idx];
  final t1 = times[idx + 1];
  final dt = t1 - t0;
  final u = dt > 1e-8 ? ((time - t0) / dt).clamp(0.0, 1.0) : 0.0;

  if (sampler.interpolation == 'STEP') {
    final base = idx * 3;
    return Vec3(out[base], out[base + 1], out[base + 2]);
  }
  if (sampler.interpolation == 'CUBICSPLINE') {
    final b0 = idx * 9;
    final b1 = (idx + 1) * 9;
    final u2 = u * u;
    final u3 = u2 * u;
    final h00 = 2 * u3 - 3 * u2 + 1;
    final h10 = u3 - 2 * u2 + u;
    final h01 = -2 * u3 + 3 * u2;
    final h11 = u3 - u2;
    return Vec3(
      h00 * out[b0 + 3] +
          h10 * dt * out[b0 + 6] +
          h01 * out[b1 + 3] +
          h11 * dt * out[b1],
      h00 * out[b0 + 4] +
          h10 * dt * out[b0 + 7] +
          h01 * out[b1 + 4] +
          h11 * dt * out[b1 + 1],
      h00 * out[b0 + 5] +
          h10 * dt * out[b0 + 8] +
          h01 * out[b1 + 5] +
          h11 * dt * out[b1 + 2],
    );
  }
  final b0 = idx * 3;
  final b1 = (idx + 1) * 3;
  return Vec3.lerp(
    Vec3(out[b0], out[b0 + 1], out[b0 + 2]),
    Vec3(out[b1], out[b1 + 1], out[b1 + 2]),
    u,
  );
}

Quat _sampleQuat(GlbAnimationSampler sampler, double time) {
  final times = sampler.inputTimes;
  final out = sampler.outputValues;
  if (times.isEmpty || out.length < 4) return Quat.identity;
  if (times.length == 1 || time <= times.first) {
    final base = sampler.interpolation == 'CUBICSPLINE' ? 4 : 0;
    return Quat(
      out[base],
      out[base + 1],
      out[base + 2],
      out[base + 3],
    ).normalized();
  }
  if (time >= times.last) {
    final k = times.length - 1;
    final base = sampler.interpolation == 'CUBICSPLINE'
        ? (k * 12 + 4)
        : (k * 4);
    return Quat(
      out[base],
      out[base + 1],
      out[base + 2],
      out[base + 3],
    ).normalized();
  }

  var idx = 0;
  for (var i = 0; i < times.length - 1; i++) {
    if (time <= times[i + 1]) {
      idx = i;
      break;
    }
  }
  final t0 = times[idx];
  final t1 = times[idx + 1];
  final dt = t1 - t0;
  final u = dt > 1e-8 ? ((time - t0) / dt).clamp(0.0, 1.0) : 0.0;

  if (sampler.interpolation == 'STEP') {
    final base = idx * 4;
    return Quat(
      out[base],
      out[base + 1],
      out[base + 2],
      out[base + 3],
    ).normalized();
  }
  if (sampler.interpolation == 'CUBICSPLINE') {
    final b0 = idx * 12;
    final b1 = (idx + 1) * 12;
    final u2 = u * u;
    final u3 = u2 * u;
    final h00 = 2 * u3 - 3 * u2 + 1;
    final h10 = u3 - 2 * u2 + u;
    final h01 = -2 * u3 + 3 * u2;
    final h11 = u3 - u2;
    return Quat(
      h00 * out[b0 + 4] +
          h10 * dt * out[b0 + 8] +
          h01 * out[b1 + 4] +
          h11 * dt * out[b1],
      h00 * out[b0 + 5] +
          h10 * dt * out[b0 + 9] +
          h01 * out[b1 + 5] +
          h11 * dt * out[b1 + 1],
      h00 * out[b0 + 6] +
          h10 * dt * out[b0 + 10] +
          h01 * out[b1 + 6] +
          h11 * dt * out[b1 + 2],
      h00 * out[b0 + 7] +
          h10 * dt * out[b0 + 11] +
          h01 * out[b1 + 7] +
          h11 * dt * out[b1 + 3],
    ).normalized();
  }
  final b0 = idx * 4;
  final b1 = (idx + 1) * 4;
  return Quat.slerp(
    Quat(out[b0], out[b0 + 1], out[b0 + 2], out[b0 + 3]).normalized(),
    Quat(out[b1], out[b1 + 1], out[b1 + 2], out[b1 + 3]).normalized(),
    u,
  );
}
