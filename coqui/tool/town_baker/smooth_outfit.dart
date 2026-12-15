import 'dart:math' as math;
import 'dart:typed_data';

import 'glb_loader.dart';
import 'math3d.dart';
import 'palette.dart';
import 'skeleton.dart';

/// The exported shirts and trousers share a seam. Independent thigh weights
/// pull the trousers through it during a stride. Fit the cloth around the
/// *posed* hips and thighs before projection, so even the diagonal views share
/// a single hem and hands still occlude it through the ordinary depth test.
EvaluatedPose fitSmoothHem(EvaluatedPose pose, String assetId) {
  final dress = assetId == 'body_kid_dress';
  if (!dress && assetId != 'body_child' && assetId != 'body_casual_tee') {
    return pose;
  }
  Vec3? joint(String name) {
    final index = pose.jointNamesByNode[name];
    return index == null
        ? null
        : pose.worldMatrices[index].transformPoint(Vec3.zero);
  }

  final hip = joint('hips');
  final left = joint('leftleg');
  final right = joint('rightleg');
  if (hip == null || left == null || right == null) return pose;
  final thigh = (hip.distanceTo(left) + hip.distanceTo(right)) / 2;
  if (thigh < 1e-6) return pose;
  // The two tee seams lie about a fifth of the way down the thigh.
  // The dress flares from the same waist and ends just above the knees.
  final bottom = hip.y - (dress ? 0.88 : 0.29) * thigh;
  final waist = hip.y + 0.10 * thigh;

  // Horizontal support planes bound all triangles clipped to the cloth's
  // vertical interval. Include intersections on long edges, even if neither
  // end is inside. A small clearance keeps the surfaces strictly separated.
  const sides = 32;
  const step = 2 * math.pi / sides;
  final normals = [
    for (var i = 0; i < sides; i++)
      Vec3(math.cos(i * step), 0, math.sin(i * step)),
  ];
  final support = List<double>.filled(sides, 0);
  void include(Vec3 point) {
    final d = point - hip;
    for (var i = 0; i < sides; i++) {
      support[i] = math.max(support[i], normals[i].dot(d));
    }
  }

  for (final prim in pose.primitives) {
    final positions = prim.positions;
    Vec3 point(int i) =>
        Vec3(positions[3 * i], positions[3 * i + 1], positions[3 * i + 2]);
    bool inGarment(int i) =>
        switch (boneRegionFromName(prim.dominantBoneNames[i])) {
          BoneRegion.hips ||
          BoneRegion.torso ||
          BoneRegion.upperLeg ||
          BoneRegion.lowerLeg => true,
          _ => false,
        };
    for (var t = 0; t < prim.indices.length; t += 3) {
      for (var k = 0; k < 3; k++) {
        final i = prim.indices[t + k];
        final j = prim.indices[t + (k + 1) % 3];
        if (!inGarment(i) || !inGarment(j)) continue;
        final a = point(i), b = point(j);
        if (a.y >= bottom && a.y <= waist) include(a);
        if (a.y == b.y) continue;
        for (final y in [bottom, waist]) {
          if ((a.y < y) != (b.y < y)) {
            include(Vec3.lerp(a, b, (y - a.y) / (b.y - a.y)));
          }
        }
      }
    }
  }
  if (support.contains(0)) return pose;
  final positions = <double>[], shading = <double>[];
  final indices = <int>[];
  void ring(double y, double scale, double extra) {
    final start = positions.length ~/ 3;
    for (var i = 0; i < sides; i++) {
      final j = (i + 1) % sides;
      final a = normals[i], b = normals[j];
      final da = support[i] * scale + extra * thigh;
      final db = support[j] * scale + extra * thigh;
      // Intersection of adjacent support planes.
      final x = (da * b.z - db * a.z) / math.sin(step);
      final z = (db * a.x - da * b.x) / math.sin(step);
      positions.addAll([hip.x + x, y, hip.z + z]);
      final n = (a + b).normalized();
      shading.addAll([n.x, dress ? 0.18 : 0.04, n.z]);
      if (start > 0) {
        final l = start + i, r = start + j;
        indices.addAll([l - sides, r - sides, l, l, r - sides, r]);
      }
    }
  }

  ring(waist + thigh * 0.13, 0.78, 0); // tuck under the shirt
  ring(waist, 1, 0.025);
  ring(bottom, 1, dress ? 0.20 : 0.03);
  return EvaluatedPose(
    primitives: [
      ...pose.primitives,
      SmoothHem(
        positions: Float32List.fromList(positions),
        normals: Float32List.fromList(shading),
        indices: Uint32List.fromList(indices),
      ),
    ],
    metrics: pose.metrics,
    worldMatrices: pose.worldMatrices,
    jointNamesByNode: pose.jointNamesByNode,
  );
}

/// The hem uses the shirt swatch, with its own continuously shaded normals.
class SmoothHem extends SkinnedPrimitive {
  static const material = GlbMaterial(
    name: 'hem',
    baseColorFactor: Vec4(1, 1, 1, 1),
    baseColorTexture: null,
    alphaMode: 'OPAQUE',
    alphaCutoff: 0.5,
    doubleSided: true,
  );

  SmoothHem({
    required super.positions,
    required super.normals,
    required super.indices,
  }) : super(
         materialIndex: 0,
         texCoords: null,
         dominantBoneNames: List.filled(positions.length ~/ 3, 'spine'),
       );
}
