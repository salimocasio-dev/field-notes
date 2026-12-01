import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'math3d.dart';
import 'png_codec.dart';

class GlbMaterial {
  const GlbMaterial({
    required this.name,
    required this.baseColorFactor,
    required this.baseColorTexture,
    required this.alphaMode,
    required this.alphaCutoff,
    required this.doubleSided,
  });

  final String name;
  final Vec4 baseColorFactor;
  final DecodedPng? baseColorTexture;
  final String alphaMode;
  final double alphaCutoff;
  final bool doubleSided;
}

class GlbPrimitive {
  const GlbPrimitive({
    required this.positions,
    required this.normals,
    required this.texCoords,
    required this.joints,
    required this.weights,
    required this.indices,
    required this.materialIndex,
  });

  /// Flat XYZ float list (3 floats per vertex).
  final Float32List positions;

  /// Flat XYZ float list (3 floats per vertex), or null if absent in GLB.
  final Float32List? normals;

  /// Flat UV float list (2 floats per vertex), or null if absent.
  final Float32List? texCoords;

  /// Flat 4-joint index list (4 ints per vertex), or null if not skinned.
  final Uint16List? joints;

  /// Flat 4-weight float list (4 floats per vertex), or null if not skinned.
  final Float32List? weights;

  /// Triangle vertex indices (length is a multiple of 3).
  final Uint32List indices;

  final int materialIndex;

  int get vertexCount => positions.length ~/ 3;
}

class GlbMesh {
  const GlbMesh({required this.name, required this.primitives});

  final String name;
  final List<GlbPrimitive> primitives;
}

class GlbNode {
  const GlbNode({
    required this.index,
    required this.name,
    required this.children,
    required this.meshIndex,
    required this.skinIndex,
    required this.hasMatrix,
    required this.localMatrix,
    required this.translation,
    required this.rotation,
    required this.scale,
  });

  final int index;
  final String name;
  final List<int> children;
  final int? meshIndex;
  final int? skinIndex;
  final bool hasMatrix;
  final Mat4 localMatrix;
  final Vec3 translation;
  final Quat rotation;
  final Vec3 scale;
}

class GlbSkin {
  const GlbSkin({
    required this.name,
    required this.joints,
    required this.inverseBindMatrices,
  });

  final String name;
  final List<int> joints;
  final List<Mat4> inverseBindMatrices;
}

class GlbAnimationSampler {
  const GlbAnimationSampler({
    required this.inputTimes,
    required this.outputValues,
    required this.interpolation,
    required this.componentsPerKey,
  });

  final Float32List inputTimes;
  final Float32List outputValues;
  final String interpolation;
  final int componentsPerKey;

  double get duration => inputTimes.isEmpty ? 0.0 : inputTimes.last;
}

class GlbAnimationChannel {
  const GlbAnimationChannel({
    required this.samplerIndex,
    required this.targetNode,
    required this.targetNodeName,
    required this.path,
  });

  final int samplerIndex;
  final int targetNode;
  final String targetNodeName;
  final String path;
}

class GlbAnimation {
  const GlbAnimation({
    required this.name,
    required this.samplers,
    required this.channels,
  });

  final String name;
  final List<GlbAnimationSampler> samplers;
  final List<GlbAnimationChannel> channels;

  double get duration {
    var maxT = 0.0;
    for (final s in samplers) {
      if (s.duration > maxT) maxT = s.duration;
    }
    return maxT;
  }
}

class GlbModel {
  const GlbModel({
    required this.nodes,
    required this.rootNodes,
    required this.meshes,
    required this.materials,
    required this.skins,
    required this.animations,
  });

  final List<GlbNode> nodes;
  final List<int> rootNodes;
  final List<GlbMesh> meshes;
  final List<GlbMaterial> materials;
  final List<GlbSkin> skins;
  final List<GlbAnimation> animations;
}

const int _glbMagic = 0x46546C67; // "glTF"
const int _chunkJson = 0x4E4F534A; // "JSON"
const int _chunkBin = 0x004E4942; // "BIN\0"

GlbModel loadGlb(Uint8List bytes, {bool decodeImages = true}) {
  if (bytes.length < 12) {
    throw const FormatException('GLB too short');
  }
  final bd = ByteData.sublistView(bytes);
  final magic = bd.getUint32(0, Endian.little);
  final version = bd.getUint32(4, Endian.little);
  final totalLen = bd.getUint32(8, Endian.little);
  if (magic != _glbMagic) {
    throw const FormatException('Invalid GLB magic');
  }
  if (version != 2) {
    throw FormatException('Unsupported glTF version $version');
  }
  if (totalLen > bytes.length) {
    throw const FormatException('Truncated GLB file');
  }

  Map<String, dynamic>? jsonRoot;
  Uint8List binChunk = Uint8List(0);

  var offset = 12;
  while (offset + 8 <= totalLen) {
    final chunkLen = bd.getUint32(offset, Endian.little);
    final chunkType = bd.getUint32(offset + 4, Endian.little);
    final dataStart = offset + 8;
    final dataEnd = dataStart + chunkLen;
    if (dataEnd > totalLen) {
      throw const FormatException('Truncated GLB chunk');
    }
    if (chunkType == _chunkJson && jsonRoot == null) {
      final text = utf8.decode(
        Uint8List.sublistView(bytes, dataStart, dataEnd),
      );
      jsonRoot = json.decode(text) as Map<String, dynamic>;
    } else if (chunkType == _chunkBin && binChunk.isEmpty) {
      binChunk = Uint8List.sublistView(bytes, dataStart, dataEnd);
    }
    offset = dataEnd;
  }

  if (jsonRoot == null) {
    throw const FormatException('GLB missing JSON chunk');
  }

  final bufferViews = (jsonRoot['bufferViews'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final accessors = (jsonRoot['accessors'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();

  // Decode embedded images.
  final imagesJson = (jsonRoot['images'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final decodedImages = <DecodedPng?>[];
  for (final img in imagesJson) {
    Uint8List? imgBytes;
    final bvIdx = img['bufferView'] as int?;
    if (bvIdx != null && bvIdx < bufferViews.length) {
      final bv = bufferViews[bvIdx];
      final bvOff = bv['byteOffset'] as int? ?? 0;
      final bvLen = bv['byteLength'] as int? ?? 0;
      if (bvOff + bvLen <= binChunk.length) {
        imgBytes = Uint8List.sublistView(binChunk, bvOff, bvOff + bvLen);
      }
    } else if (img['uri'] is String) {
      final uri = img['uri'] as String;
      const prefix = 'data:image/png;base64,';
      if (uri.startsWith(prefix)) {
        imgBytes = base64.decode(uri.substring(prefix.length));
      }
    }
    DecodedPng? png;
    if (decodeImages &&
        imgBytes != null &&
        imgBytes.length >= 8 &&
        imgBytes[0] == 137 &&
        imgBytes[1] == 80 &&
        imgBytes[2] == 78 &&
        imgBytes[3] == 71) {
      try {
        png = decodePng(imgBytes);
      } on FormatException {
        png = null;
      }
    }
    decodedImages.add(png);
  }

  final texturesJson = (jsonRoot['textures'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();

  // Parse materials.
  final materialsJson = (jsonRoot['materials'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final materials = <GlbMaterial>[];
  for (var i = 0; i < materialsJson.length; i++) {
    final m = materialsJson[i];
    final pbr = m['pbrMetallicRoughness'] as Map<String, dynamic>? ?? const {};
    final factorList = (pbr['baseColorFactor'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    final baseColorFactor = factorList != null && factorList.length >= 4
        ? Vec4(factorList[0], factorList[1], factorList[2], factorList[3])
        : const Vec4(1, 1, 1, 1);

    DecodedPng? baseColorTexture;
    final texRef = pbr['baseColorTexture'] as Map<String, dynamic>?;
    if (texRef != null) {
      final texIdx = texRef['index'] as int?;
      if (texIdx != null && texIdx < texturesJson.length) {
        final srcIdx = texturesJson[texIdx]['source'] as int?;
        if (srcIdx != null && srcIdx < decodedImages.length) {
          baseColorTexture = decodedImages[srcIdx];
        }
      }
    }
    materials.add(
      GlbMaterial(
        name: m['name'] as String? ?? 'mat_$i',
        baseColorFactor: baseColorFactor,
        baseColorTexture: baseColorTexture,
        alphaMode: m['alphaMode'] as String? ?? 'OPAQUE',
        alphaCutoff: (m['alphaCutoff'] as num?)?.toDouble() ?? 0.5,
        doubleSided: m['doubleSided'] as bool? ?? false,
      ),
    );
  }
  if (materials.isEmpty) {
    materials.add(
      const GlbMaterial(
        name: 'default',
        baseColorFactor: Vec4(0.8, 0.8, 0.8, 1.0),
        baseColorTexture: null,
        alphaMode: 'OPAQUE',
        alphaCutoff: 0.5,
        doubleSided: false,
      ),
    );
  }

  // Parse meshes.
  final meshesJson = (jsonRoot['meshes'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final meshes = <GlbMesh>[];
  for (var mi = 0; mi < meshesJson.length; mi++) {
    final meshJson = meshesJson[mi];
    final primsJson = (meshJson['primitives'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final primitives = <GlbPrimitive>[];
    for (final prim in primsJson) {
      final mode = prim['mode'] as int? ?? 4;
      if (mode != 4) continue;
      final attrs = (prim['attributes'] as Map<String, dynamic>? ?? const {});
      final posIdx = attrs['POSITION'] as int?;
      if (posIdx == null) continue;
      final positions = _readAccessorFloats(
        posIdx,
        accessors,
        bufferViews,
        binChunk,
      );
      final vertCount = positions.length ~/ 3;

      final normIdx = attrs['NORMAL'] as int?;
      final normals = normIdx != null
          ? _readAccessorFloats(normIdx, accessors, bufferViews, binChunk)
          : null;

      final uvIdx = attrs['TEXCOORD_0'] as int?;
      final texCoords = uvIdx != null
          ? _readAccessorFloats(uvIdx, accessors, bufferViews, binChunk)
          : null;

      final jointsIdx = attrs['JOINTS_0'] as int?;
      final joints = jointsIdx != null
          ? _readAccessorUint16(jointsIdx, accessors, bufferViews, binChunk)
          : null;

      final weightsIdx = attrs['WEIGHTS_0'] as int?;
      final weights = weightsIdx != null
          ? _readAccessorFloats(weightsIdx, accessors, bufferViews, binChunk)
          : null;

      final idxAcc = prim['indices'] as int?;
      final indices = idxAcc != null
          ? _readAccessorIndices(idxAcc, accessors, bufferViews, binChunk)
          : Uint32List.fromList(List<int>.generate(vertCount, (i) => i));

      final matIdx = (prim['material'] as int?) ?? 0;
      primitives.add(
        GlbPrimitive(
          positions: positions,
          normals: normals,
          texCoords: texCoords,
          joints: joints,
          weights: weights,
          indices: indices,
          materialIndex: matIdx.clamp(0, materials.length - 1),
        ),
      );
    }
    meshes.add(
      GlbMesh(
        name: meshJson['name'] as String? ?? 'mesh_$mi',
        primitives: primitives,
      ),
    );
  }

  // Parse nodes.
  final nodesJson = (jsonRoot['nodes'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final nodes = <GlbNode>[];
  final hasParent = List<bool>.filled(nodesJson.length, false);
  for (var ni = 0; ni < nodesJson.length; ni++) {
    final n = nodesJson[ni];
    final children = (n['children'] as List<dynamic>? ?? const [])
        .map((e) => e as int)
        .toList();
    for (final c in children) {
      if (c >= 0 && c < hasParent.length) {
        hasParent[c] = true;
      }
    }
    final matList = (n['matrix'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    final hasMatrix = matList != null && matList.length == 16;
    final tList = (n['translation'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    final rList = (n['rotation'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    final sList = (n['scale'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();

    final translation = tList != null && tList.length >= 3
        ? Vec3(tList[0], tList[1], tList[2])
        : Vec3.zero;
    final rotation = rList != null && rList.length >= 4
        ? Quat(rList[0], rList[1], rList[2], rList[3]).normalized()
        : Quat.identity;
    final scale = sList != null && sList.length >= 3
        ? Vec3(sList[0], sList[1], sList[2])
        : const Vec3(1, 1, 1);
    final localMatrix = hasMatrix
        ? Mat4.fromList(matList)
        : Mat4.fromTrs(translation, rotation, scale);

    nodes.add(
      GlbNode(
        index: ni,
        name: n['name'] as String? ?? 'node_$ni',
        children: children,
        meshIndex: n['mesh'] as int?,
        skinIndex: n['skin'] as int?,
        hasMatrix: hasMatrix,
        localMatrix: localMatrix,
        translation: translation,
        rotation: rotation,
        scale: scale,
      ),
    );
  }

  var rootNodes = <int>[];
  final scenesJson = (jsonRoot['scenes'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final defaultScene = jsonRoot['scene'] as int? ?? 0;
  if (scenesJson.isNotEmpty && defaultScene < scenesJson.length) {
    rootNodes =
        (scenesJson[defaultScene]['nodes'] as List<dynamic>? ?? const [])
            .map((e) => e as int)
            .toList();
  }
  if (rootNodes.isEmpty) {
    for (var i = 0; i < nodes.length; i++) {
      if (!hasParent[i]) rootNodes.add(i);
    }
  }

  // Parse skins.
  final skinsJson = (jsonRoot['skins'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final skins = <GlbSkin>[];
  for (var si = 0; si < skinsJson.length; si++) {
    final s = skinsJson[si];
    final joints = (s['joints'] as List<dynamic>? ?? const [])
        .map((e) => e as int)
        .toList();
    final ibmIdx = s['inverseBindMatrices'] as int?;
    final ibms = <Mat4>[];
    if (ibmIdx != null) {
      final flat = _readAccessorFloats(
        ibmIdx,
        accessors,
        bufferViews,
        binChunk,
      );
      for (var j = 0; j < joints.length; j++) {
        final off = j * 16;
        if (off + 16 <= flat.length) {
          ibms.add(Mat4.fromList(flat.sublist(off, off + 16)));
        } else {
          ibms.add(Mat4.identity());
        }
      }
    } else {
      for (var j = 0; j < joints.length; j++) {
        ibms.add(Mat4.identity());
      }
    }
    skins.add(
      GlbSkin(
        name: s['name'] as String? ?? 'skin_$si',
        joints: joints,
        inverseBindMatrices: ibms,
      ),
    );
  }

  // Parse animations.
  final animsJson = (jsonRoot['animations'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final animations = <GlbAnimation>[];
  for (var ai = 0; ai < animsJson.length; ai++) {
    final a = animsJson[ai];
    final samplersJson = (a['samplers'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final samplers = <GlbAnimationSampler>[];
    for (final s in samplersJson) {
      final inIdx = s['input'] as int;
      final outIdx = s['output'] as int;
      final inputTimes = _readAccessorFloats(
        inIdx,
        accessors,
        bufferViews,
        binChunk,
      );
      final outputValues = _readAccessorFloats(
        outIdx,
        accessors,
        bufferViews,
        binChunk,
      );
      final outType = accessors[outIdx]['type'] as String? ?? 'SCALAR';
      final comps = _typeComponentCount(outType);
      samplers.add(
        GlbAnimationSampler(
          inputTimes: inputTimes,
          outputValues: outputValues,
          interpolation: s['interpolation'] as String? ?? 'LINEAR',
          componentsPerKey: comps,
        ),
      );
    }

    final channelsJson = (a['channels'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final channels = <GlbAnimationChannel>[];
    for (final ch in channelsJson) {
      final target = ch['target'] as Map<String, dynamic>?;
      if (target == null) continue;
      final targetNode = target['node'] as int?;
      if (targetNode == null || targetNode < 0 || targetNode >= nodes.length) {
        continue;
      }
      channels.add(
        GlbAnimationChannel(
          samplerIndex: ch['sampler'] as int,
          targetNode: targetNode,
          targetNodeName: nodes[targetNode].name,
          path: target['path'] as String,
        ),
      );
    }
    animations.add(
      GlbAnimation(
        name: a['name'] as String? ?? 'anim_$ai',
        samplers: samplers,
        channels: channels,
      ),
    );
  }

  return GlbModel(
    nodes: nodes,
    rootNodes: rootNodes,
    meshes: meshes,
    materials: materials,
    skins: skins,
    animations: animations,
  );
}

int _typeComponentCount(String type) => switch (type) {
  'SCALAR' => 1,
  'VEC2' => 2,
  'VEC3' => 3,
  'VEC4' => 4,
  'MAT2' => 4,
  'MAT3' => 9,
  'MAT4' => 16,
  _ => throw FormatException('Unsupported accessor type $type'),
};

int _componentByteSize(int componentType) => switch (componentType) {
  5120 || 5121 => 1,
  5122 || 5123 => 2,
  5125 || 5126 => 4,
  _ => throw FormatException('Unsupported componentType $componentType'),
};

double _readComponentAsDouble(
  ByteData bd,
  int byteOffset,
  int componentType,
  bool normalized,
) {
  switch (componentType) {
    case 5120:
      final v = bd.getInt8(byteOffset);
      return normalized ? math.max(v / 127.0, -1.0) : v.toDouble();
    case 5121:
      final v = bd.getUint8(byteOffset);
      return normalized ? v / 255.0 : v.toDouble();
    case 5122:
      final v = bd.getInt16(byteOffset, Endian.little);
      return normalized ? math.max(v / 32767.0, -1.0) : v.toDouble();
    case 5123:
      final v = bd.getUint16(byteOffset, Endian.little);
      return normalized ? v / 65535.0 : v.toDouble();
    case 5125:
      final v = bd.getUint32(byteOffset, Endian.little);
      return v.toDouble();
    case 5126:
      return bd.getFloat32(byteOffset, Endian.little);
    default:
      throw FormatException('Unsupported componentType $componentType');
  }
}

int _readComponentAsInt(ByteData bd, int byteOffset, int componentType) {
  switch (componentType) {
    case 5120:
      return bd.getInt8(byteOffset);
    case 5121:
      return bd.getUint8(byteOffset);
    case 5122:
      return bd.getInt16(byteOffset, Endian.little);
    case 5123:
      return bd.getUint16(byteOffset, Endian.little);
    case 5125:
      return bd.getUint32(byteOffset, Endian.little);
    default:
      throw FormatException('Unsupported integer componentType $componentType');
  }
}

Float32List _readAccessorFloats(
  int accessorIndex,
  List<Map<String, dynamic>> accessors,
  List<Map<String, dynamic>> bufferViews,
  Uint8List binChunk,
) {
  final acc = accessors[accessorIndex];
  final count = acc['count'] as int;
  final type = acc['type'] as String;
  final numComps = _typeComponentCount(type);
  final compType = acc['componentType'] as int;
  final normalized = acc['normalized'] as bool? ?? false;
  final compSize = _componentByteSize(compType);

  final out = Float32List(count * numComps);
  final bvIdx = acc['bufferView'] as int?;
  if (bvIdx != null) {
    final bv = bufferViews[bvIdx];
    final baseOffset =
        (bv['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final stride = bv['byteStride'] as int? ?? (numComps * compSize);
    final bd = ByteData.sublistView(binChunk);
    for (var i = 0; i < count; i++) {
      final elemOffset = baseOffset + i * stride;
      for (var c = 0; c < numComps; c++) {
        out[i * numComps + c] = _readComponentAsDouble(
          bd,
          elemOffset + c * compSize,
          compType,
          normalized,
        );
      }
    }
  }

  final sparse = acc['sparse'] as Map<String, dynamic>?;
  if (sparse != null) {
    final sparseCount = sparse['count'] as int;
    final indicesSpec = sparse['indices'] as Map<String, dynamic>;
    final valuesSpec = sparse['values'] as Map<String, dynamic>;
    final idxBv = bufferViews[indicesSpec['bufferView'] as int];
    final idxCompType = indicesSpec['componentType'] as int;
    final idxCompSize = _componentByteSize(idxCompType);
    final idxBase =
        (idxBv['byteOffset'] as int? ?? 0) +
        (indicesSpec['byteOffset'] as int? ?? 0);
    final idxStride = idxBv['byteStride'] as int? ?? idxCompSize;

    final valBv = bufferViews[valuesSpec['bufferView'] as int];
    final valBase =
        (valBv['byteOffset'] as int? ?? 0) +
        (valuesSpec['byteOffset'] as int? ?? 0);
    final valStride = valBv['byteStride'] as int? ?? (numComps * compSize);
    final bd = ByteData.sublistView(binChunk);

    for (var si = 0; si < sparseCount; si++) {
      final targetIdx = _readComponentAsInt(
        bd,
        idxBase + si * idxStride,
        idxCompType,
      );
      final valOff = valBase + si * valStride;
      for (var c = 0; c < numComps; c++) {
        out[targetIdx * numComps + c] = _readComponentAsDouble(
          bd,
          valOff + c * compSize,
          compType,
          normalized,
        );
      }
    }
  }
  return out;
}

Uint16List _readAccessorUint16(
  int accessorIndex,
  List<Map<String, dynamic>> accessors,
  List<Map<String, dynamic>> bufferViews,
  Uint8List binChunk,
) {
  final acc = accessors[accessorIndex];
  final count = acc['count'] as int;
  final numComps = _typeComponentCount(acc['type'] as String);
  final compType = acc['componentType'] as int;
  final compSize = _componentByteSize(compType);
  final out = Uint16List(count * numComps);
  final bvIdx = acc['bufferView'] as int?;
  if (bvIdx != null) {
    final bv = bufferViews[bvIdx];
    final baseOffset =
        (bv['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final stride = bv['byteStride'] as int? ?? (numComps * compSize);
    final bd = ByteData.sublistView(binChunk);
    for (var i = 0; i < count; i++) {
      final elemOffset = baseOffset + i * stride;
      for (var c = 0; c < numComps; c++) {
        out[i * numComps + c] = _readComponentAsInt(
          bd,
          elemOffset + c * compSize,
          compType,
        );
      }
    }
  }
  return out;
}

Uint32List _readAccessorIndices(
  int accessorIndex,
  List<Map<String, dynamic>> accessors,
  List<Map<String, dynamic>> bufferViews,
  Uint8List binChunk,
) {
  final acc = accessors[accessorIndex];
  final count = acc['count'] as int;
  final compType = acc['componentType'] as int;
  final compSize = _componentByteSize(compType);
  final out = Uint32List(count);
  final bvIdx = acc['bufferView'] as int?;
  if (bvIdx != null) {
    final bv = bufferViews[bvIdx];
    final baseOffset =
        (bv['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
    final stride = bv['byteStride'] as int? ?? compSize;
    final bd = ByteData.sublistView(binChunk);
    for (var i = 0; i < count; i++) {
      out[i] = _readComponentAsInt(bd, baseOffset + i * stride, compType);
    }
  }
  return out;
}
