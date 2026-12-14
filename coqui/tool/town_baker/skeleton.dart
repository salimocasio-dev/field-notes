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

  EvaluatedPose evaluateRest({bool sceneOnly = false}) {
    if (!sceneOnly) return evaluateProcedural(const ProceduralPoseSpec());
    final sceneNodes = <int>{};
    final pending = [...model.rootNodes];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (sceneNodes.add(node)) pending.addAll(model.nodes[node].children);
    }
    return _skinAndMeasure(_restWorld, sceneNodes: sceneNodes);
  }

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
    int? frameCount,
  }) {
    if (pose == TownPoseId.walk && walkAnim != null && walkAnim.duration > 0) {
      final t =
          (frameIndex / (frameCount ?? pose.frameCount)) * walkAnim.duration;
      return evaluateAnimation(walkAnim, t);
    }
    if (pose == TownPoseId.run && runAnim != null && runAnim.duration > 0) {
      final t =
          (frameIndex / (frameCount ?? pose.frameCount)) * runAnim.duration;
      return evaluateAnimation(runAnim, t);
    }
    return evaluateProcedural(
      proceduralSpecForPose(pose, frameIndex, frameCount: frameCount),
    );
  }

  ProceduralPoseSpec proceduralSpecForPose(
    TownPoseId pose,
    int frameIndex, {
    int? frameCount,
  }) {
    const deg = math.pi / 180.0;
    Quat rx(double d) => Quat.fromAxisAngle(Vec3.unitX, d * deg);
    Quat ry(double d) => Quat.fromAxisAngle(Vec3.unitY, d * deg);
    Quat rz(double d) => Quat.fromAxisAngle(Vec3.unitZ, d * deg);

    final count = frameCount ?? pose.frameCount;
    final f = frameIndex % count;
    final phase = f / count;

    switch (pose) {
      case TownPoseId.idle:
        final b = frameCount == null
            ? (f == 0 ? 0.0 : 1.0)
            : (1 - math.cos(phase * 2 * math.pi)) * 0.5;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, b * 0.006 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine': rx(-b * 1.5),
            'head': rx(b),
            'leftshoulder': rz(-4 - b * 1.5),
            'rightshoulder': rz(4 + b * 1.5),
            'leftarm': rx(-4) * rz(-68 - b * 1.5),
            'rightarm': rx(-4) * rz(68 + b * 1.5),
            'leftforearm': rz(4) * rx(-10),
            'rightforearm': rz(-4) * rx(-10),
          },
        );
      case TownPoseId.walk:
        final s = math.sin(phase * 2 * math.pi);
        final bob = math.cos(phase * 4 * math.pi) * 0.018 * _hipsRestY;
        final kA = math.max(0.0, s) * 32 + 8, kB = math.max(0.0, -s) * 32 + 8;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, bob, 0),
          worldRotDeltas: {
            'hips': ry(4 * s),
            'spine01': ry(-4 * s) * rx(3),
            'leftarm': rx(24 * s) * rz(-68),
            'rightarm': rx(-24 * s) * rz(68),
            'leftforearm': rx(-14 - math.max(0.0, -s) * 14),
            'rightforearm': rx(-14 - math.max(0.0, s) * 14),
            'leftupleg': rx(-28 * s),
            'rightupleg': rx(28 * s),
            'leftleg': rx(kA),
            'rightleg': rx(kB),
            'leftfoot': rx(-kA * 0.4),
            'rightfoot': rx(-kB * 0.4),
          },
        );
      case TownPoseId.run:
        final s = math.sin(phase * 2 * math.pi);
        final bob = -math.cos(phase * 4 * math.pi) * 0.032 * _hipsRestY;
        final kA = math.max(0.0, s) * 65 + 18, kB = math.max(0.0, -s) * 65 + 18;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, bob, 0),
          worldRotDeltas: {
            'hips': ry(7 * s) * rx(8),
            'spine01': ry(-6 * s) * rx(10),
            'head': rx(-8),
            'leftarm': rx(42 * s) * rz(-62),
            'rightarm': rx(-42 * s) * rz(62),
            'leftforearm': rx(-65),
            'rightforearm': rx(-65),
            'leftupleg': rx(-46 * s - 8),
            'rightupleg': rx(46 * s - 8),
            'leftleg': rx(kA),
            'rightleg': rx(kB),
            'leftfoot': rx(-18),
            'rightfoot': rx(-18),
          },
        );
      case TownPoseId.hungry:
        final sway = f == 0 ? 0.0 : 2.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.02 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8 + sway),
            'spine01': rx(10),
            'spine': rx(6),
            'head': rx(16 + sway) * rz(4),
            'leftarm': rx(-6) * rz(-70),
            'leftforearm': rx(-16),
            'rightarm': rx(-20) * rz(52),
            'rightforearm': rz(64) * rx(-72),
            'righthand': rz(15),
          },
        );
      case TownPoseId.tired:
        final droop = f == 0 ? 0.0 : 2.5;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.05 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8),
            'spine01': rx(10 + droop),
            'spine': rx(8),
            'head': rx(22 + droop),
            'leftshoulder': rz(-8),
            'rightshoulder': rz(8),
            'leftarm': rx(-8) * rz(-76),
            'rightarm': rx(-8) * rz(76),
            'leftforearm': rx(-8),
            'rightforearm': rx(-8),
            'leftupleg': rx(-12),
            'rightupleg': rx(-12),
            'leftleg': rx(22),
            'rightleg': rx(22),
            'leftfoot': rx(-10),
            'rightfoot': rx(-10),
          },
        );
      case TownPoseId.unwell:
        final shiver = f == 0 ? -2.0 : 2.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.04 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(9),
            'spine01': rx(11),
            'spine': rx(8) * ry(shiver),
            'head': rx(24) * rz(-5),
            'leftarm': rx(-28) * rz(-68),
            'leftforearm': rz(-54) * rx(-72),
            'rightarm': rx(-52) * rz(66),
            'rightforearm': rz(26) * rx(-92),
            'leftupleg': rx(-10),
            'rightupleg': rx(-10),
            'leftleg': rx(18),
            'rightleg': rx(18),
          },
        );
      case TownPoseId.slump:
        final nod = f == 0 ? 0.0 : 3.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.38 * _hipsRestY, 0),
          worldRotDeltas: {
            'hips': rx(10),
            'spine02': rx(14),
            'spine01': rx(16),
            'spine': rx(14),
            'head': rx(26 + nod),
            'leftshoulder': rz(-10),
            'rightshoulder': rz(10),
            'leftarm': rx(-12) * rz(-74),
            'rightarm': rx(-12) * rz(74),
            'leftforearm': rx(-18),
            'rightforearm': rx(-18),
            'leftupleg': rx(-68),
            'rightupleg': rx(-68),
            'leftleg': rx(102),
            'rightleg': rx(102),
            'leftfoot': rx(-34),
            'rightfoot': rx(-34),
          },
        );
      case TownPoseId.seated:
        final b = f == 0 ? 0.0 : 1.5;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.28 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine01': rx(4 + b),
            'head': rx(2 - b),
            'leftarm': rx(-30) * rz(-66),
            'rightarm': rx(-30) * rz(66),
            'leftforearm': rz(-18) * rx(-32),
            'rightforearm': rz(18) * rx(-32),
            'leftupleg': rx(-85),
            'rightupleg': rx(-85),
            'leftleg': rx(85),
            'rightleg': rx(85),
          },
        );
      case TownPoseId.mamaKneeling:
        final reach = f == 0 ? 0.0 : 3.0;
        return ProceduralPoseSpec(
          hipsWorldOffset: Vec3(0, -0.42 * _hipsRestY, 0),
          worldRotDeltas: {
            'spine02': rx(8),
            'spine01': rx(8),
            'spine': rx(6),
            'head': rx(-10),
            'leftarm': rx(-30 - reach) * rz(-54),
            'rightarm': rx(-30 - reach) * rz(54),
            'leftforearm': rz(-12) * rx(-34),
            'rightforearm': rz(12) * rx(-34),
            'leftupleg': rx(-75),
            'leftleg': rx(86),
            'leftfoot': rx(-11),
            'rightupleg': rx(8),
            'rightleg': rx(95),
            'rightfoot': rx(28),
          },
        );
    }
  }

  EvaluatedPose _skinAndMeasure(List<Mat4> world, {Set<int>? sceneNodes}) {
    final skinnedPrims = <SkinnedPrimitive>[];

    var minX = double.infinity;
    var minY = double.infinity;
    var minZ = double.infinity;
    var maxX = -double.infinity;
    var maxY = -double.infinity;
    var maxZ = -double.infinity;

    void updateBbox(double x, double y, double z) {
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (z < minZ) minZ = z;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
      if (z > maxZ) maxZ = z;
    }

    for (var ni = 0; ni < model.nodes.length; ni++) {
      if (sceneNodes != null && !sceneNodes.contains(ni)) continue;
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
        skinMatrices = List<Mat4>.generate(
          skin.joints.length,
          (j) => world[skin.joints[j]] * skin.inverseBindMatrices[j],
        );
        jointLowerNames = [
          for (final jNode in skin.joints)
            model.nodes[jNode].name.toLowerCase(),
        ];
      }

      for (final prim in mesh.primitives) {
        final vCount = prim.vertexCount;
        final outPos = Float32List(vCount * 3);
        final outNorm = prim.normals != null ? Float32List(vCount * 3) : null;
        final domBones = List<String>.filled(vCount, '');
        final inPos = prim.positions;
        final inNorm = prim.normals;

        if (skinMatrices != null &&
            prim.joints != null &&
            prim.weights != null) {
          final jData = prim.joints!;
          final wData = prim.weights!;
          for (var v = 0; v < vCount; v++) {
            final pBase = v * 3;
            final jBase = v * 4;
            final px = inPos[pBase],
                py = inPos[pBase + 1],
                pz = inPos[pBase + 2];
            var sx = 0.0, sy = 0.0, sz = 0.0, nx = 0.0, ny = 0.0, nz = 0.0;
            var totalW = 0.0, bestW = -1.0, bestJoint = 0;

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
                final inx = inNorm[pBase],
                    iny = inNorm[pBase + 1],
                    inz = inNorm[pBase + 2];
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
            updateBbox(sx, sy, sz);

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
          for (var v = 0; v < vCount; v++) {
            final pBase = v * 3;
            final wp = wm.transformPoint(
              Vec3(inPos[pBase], inPos[pBase + 1], inPos[pBase + 2]),
            );
            outPos[pBase] = wp.x;
            outPos[pBase + 1] = wp.y;
            outPos[pBase + 2] = wp.z;
            updateBbox(wp.x, wp.y, wp.z);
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

({int idx, double dt, double u, bool clamped, int base}) _sampleTiming(
  GlbAnimationSampler sampler,
  double time,
  int comps,
) {
  final times = sampler.inputTimes;
  final isCubic = sampler.interpolation == 'CUBICSPLINE';
  if (times.length == 1 || time <= times.first) {
    return (idx: 0, dt: 0, u: 0, clamped: true, base: isCubic ? comps : 0);
  }
  if (time >= times.last) {
    final k = times.length - 1;
    return (
      idx: k,
      dt: 0,
      u: 0,
      clamped: true,
      base: isCubic ? (k * comps * 3 + comps) : (k * comps),
    );
  }
  var idx = 0;
  for (var i = 0; i < times.length - 1; i++) {
    if (time <= times[i + 1]) {
      idx = i;
      break;
    }
  }
  final dt = times[idx + 1] - times[idx];
  final u = dt > 1e-8 ? ((time - times[idx]) / dt).clamp(0.0, 1.0) : 0.0;
  return (idx: idx, dt: dt, u: u, clamped: false, base: idx * comps);
}

List<double> _evalCubic(
  Float32List out,
  int idx,
  int comps,
  double dt,
  double u,
) {
  final b0 = idx * comps * 3;
  final b1 = (idx + 1) * comps * 3;
  final u2 = u * u;
  final u3 = u2 * u;
  final h00 = 2 * u3 - 3 * u2 + 1;
  final h10 = u3 - 2 * u2 + u;
  final h01 = -2 * u3 + 3 * u2;
  final h11 = u3 - u2;
  return [
    for (var c = 0; c < comps; c++)
      h00 * out[b0 + comps + c] +
          h10 * dt * out[b0 + comps * 2 + c] +
          h01 * out[b1 + comps + c] +
          h11 * dt * out[b1 + c],
  ];
}

Vec3 _sampleVec3(GlbAnimationSampler sampler, double time) {
  final out = sampler.outputValues;
  if (sampler.inputTimes.isEmpty || out.length < 3) return Vec3.zero;
  final s = _sampleTiming(sampler, time, 3);
  if (s.clamped || sampler.interpolation == 'STEP') {
    return Vec3(out[s.base], out[s.base + 1], out[s.base + 2]);
  }
  if (sampler.interpolation == 'CUBICSPLINE') {
    final v = _evalCubic(out, s.idx, 3, s.dt, s.u);
    return Vec3(v[0], v[1], v[2]);
  }
  final b0 = s.idx * 3;
  final b1 = (s.idx + 1) * 3;
  return Vec3.lerp(
    Vec3(out[b0], out[b0 + 1], out[b0 + 2]),
    Vec3(out[b1], out[b1 + 1], out[b1 + 2]),
    s.u,
  );
}

Quat _sampleQuat(GlbAnimationSampler sampler, double time) {
  final out = sampler.outputValues;
  if (sampler.inputTimes.isEmpty || out.length < 4) return Quat.identity;
  final s = _sampleTiming(sampler, time, 4);
  if (s.clamped || sampler.interpolation == 'STEP') {
    return Quat(
      out[s.base],
      out[s.base + 1],
      out[s.base + 2],
      out[s.base + 3],
    ).normalized();
  }
  if (sampler.interpolation == 'CUBICSPLINE') {
    final q = _evalCubic(out, s.idx, 4, s.dt, s.u);
    return Quat(q[0], q[1], q[2], q[3]).normalized();
  }
  final b0 = s.idx * 4;
  final b1 = (s.idx + 1) * 4;
  return Quat.slerp(
    Quat(out[b0], out[b0 + 1], out[b0 + 2], out[b0 + 3]).normalized(),
    Quat(out[b1], out[b1 + 1], out[b1 + 2], out[b1 + 3]).normalized(),
    s.u,
  );
}
