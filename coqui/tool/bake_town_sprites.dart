import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'town_baker/contact_sheet.dart';
import 'town_baker/glb_loader.dart';
import 'town_baker/missing_assets.dart';
import 'town_baker/math3d.dart';
import 'town_baker/palette.dart';
import 'town_baker/png_codec.dart';
import 'town_baker/point_pack_writer.dart';
import 'town_baker/rasterizer.dart';
import 'town_baker/skeleton.dart';
import 'town_baker/smooth_outfit.dart';
import 'town_baker/smooth_pack.dart';
import 'town_baker/smooth_sampling.dart';
import 'town_baker/town_runtime_color.dart';

class BakeConfig {
  const BakeConfig({
    required this.inputDir,
    required this.outputDir,
    this.contactSheets = false,
    this.auditMissing = false,
    this.cellSizeOverride,
    this.directions = BakeDirection.cardinals,
    this.angledCharacters = false,
    this.angledProps = false,
    this.outline = 1,
    this.townRuntime = false,
    bool smooth = false,
    int? ssaa,
    this.walkFrames,
    this.idleFrames,
  }) : ssaa = ssaa ?? (smooth ? 2 : null);

  final Directory inputDir;
  final Directory outputDir;
  final bool contactSheets;
  final bool auditMissing;
  final ({int width, int height})? cellSizeOverride;
  final List<BakeDirection> directions;
  final bool angledCharacters;
  final bool angledProps;
  final int outline;
  final int? ssaa;
  final int? walkFrames;
  final int? idleFrames;

  final bool townRuntime;
  bool get smooth => ssaa != null;
}

class BakeResult {
  const BakeResult({
    required this.assetsBaked,
    required this.elapsedMs,
    required this.manifestPath,
    required this.spritePaths,
    required this.contactSheetPaths,
    this.missingReportPath,
  });

  final int assetsBaked;
  final int elapsedMs;
  final String manifestPath;
  final List<String> spritePaths;
  final List<String> contactSheetPaths;
  final String? missingReportPath;
}

AssetCategory categorizeAsset(String stem) {
  final lower = stem.toLowerCase();
  if (lower.startsWith('body_')) return AssetCategory.body;
  if (lower.startsWith('hair_')) return AssetCategory.hair;
  if (lower.startsWith('acc_')) return AssetCategory.accessory;
  if (lower.startsWith('veh_')) return AssetCategory.vehicle;
  if (lower.startsWith('ani_')) return AssetCategory.animal;
  if (lower.startsWith('prop_')) return AssetCategory.prop;
  if (lower.startsWith('ext_') || lower.startsWith('bldg_')) {
    return AssetCategory.exterior;
  }
  return AssetCategory.prop;
}

const Set<String> _headAccessoryTokens = {
  'glasses',
  'goggles',
  'sunglasses',
  'helmet',
  'hat',
  'sunhat',
  'cap',
  'beanie',
};

bool isHeadAccessoryId(String id) =>
    id.toLowerCase().split('_').any(_headAccessoryTokens.contains);

List<BakeDirection> _dedupeDirections(List<BakeDirection> directions) =>
    {...directions}.toList();

String semiTransparentRuleFor(AssetCategory category, String assetId) {
  if (category == AssetCategory.accessory) {
    final lower = assetId.toLowerCase();
    if (lower.contains('glasses') || lower.contains('goggle')) {
      return 'glasses_lens';
    }
    if (lower.contains('helmet_moto') || lower.contains('helmet')) {
      return 'helmet_visor';
    }
  }
  return 'none';
}

({int width, int height}) defaultCellSizeFor(AssetCategory category) =>
    switch (category) {
      AssetCategory.body ||
      AssetCategory.hair ||
      AssetCategory.accessory => (width: 48, height: 64),
      AssetCategory.prop || AssetCategory.animal => (width: 48, height: 48),
      AssetCategory.vehicle ||
      AssetCategory.exterior => (width: 96, height: 64),
    };

bool _isCharacter(AssetCategory category) => switch (category) {
  AssetCategory.body || AssetCategory.hair || AssetCategory.accessory => true,
  _ => false,
};

({int width, int height}) _smoothCellSize(AssetCategory category) =>
    _isCharacter(category)
    ? (width: 144, height: 192)
    : (width: 256, height: 256);

class _DiscoveredAssetSpec {
  const _DiscoveredAssetSpec({
    required this.id,
    required this.category,
    required this.primaryPath,
    this.dressPath,
    this.walkPath,
    this.runPath,
  });

  final String id;
  final AssetCategory category;
  final String primaryPath;
  final String? dressPath;
  String get baseId => id.replaceFirst(RegExp(r'_rigged$'), '');
  final String? walkPath;
  final String? runPath;
}

class _BakeSharedParams {
  _BakeSharedParams({
    required this.spritesDirPath,
    required this.config,
    required this.headMetrics,
  });

  final String spritesDirPath;
  final BakeConfig config;
  final _HeadMetrics headMetrics;

  bool get addOutline => config.outline == 1;

  int frameCount(TownPoseId pose) => switch (pose) {
    TownPoseId.idle when config.smooth => config.idleFrames ?? 6,
    TownPoseId.walk ||
    TownPoseId.run when config.smooth => config.walkFrames ?? 12,
    _ => pose.frameCount,
  };

  double frameDurationMs(TownPoseId pose) {
    final cycleMs = pose == TownPoseId.idle
        ? 2000
        : pose.frameDurationMs * pose.frameCount;
    return cycleMs / frameCount(pose);
  }
}

class _HeadMetrics {
  const _HeadMetrics({
    this.adultRadius = 0.135,
    this.adultRadiusPx = 4.65,
    this.childRadius = 0.136,
    this.childRadiusPx = 6.35,
    this.foundAdult = false,
    this.foundChild = false,
  });

  final double adultRadius;
  final double adultRadiusPx;
  final double childRadius;
  final double childRadiusPx;
  final bool foundAdult;
  final bool foundChild;

  _HeadMetrics merge(_SingleAssetResult res) {
    final r = res.bodyHeadRadius;
    final px = res.bodyHeadRadiusPx;
    if (r == null || px == null) return this;
    if (res.isChildBody && !foundChild) {
      return _HeadMetrics(
        adultRadius: adultRadius,
        adultRadiusPx: adultRadiusPx,
        childRadius: r,
        childRadiusPx: px,
        foundAdult: foundAdult,
        foundChild: true,
      );
    }
    if (!res.isChildBody && !foundAdult) {
      return _HeadMetrics(
        adultRadius: r,
        adultRadiusPx: px,
        childRadius: childRadius,
        childRadiusPx: childRadiusPx,
        foundAdult: true,
        foundChild: childHead(this),
      );
    }
    return this;
  }

  static bool childHead(_HeadMetrics m) => m.foundChild;
}

class _SingleAssetResult {
  const _SingleAssetResult({
    required this.id,
    required this.category,
    this.baked,
    required this.manifestJson,
    required this.spritePaths,
    this.bodyHeadRadius,
    this.bodyHeadRadiusPx,
    this.isChildBody = false,
  });

  final String id;
  final AssetCategory category;
  final BakedAssetData? baked;
  final Map<String, dynamic> manifestJson;
  final List<String> spritePaths;
  final double? bodyHeadRadius;
  final double? bodyHeadRadiusPx;
  final bool isChildBody;
}

List<_DiscoveredAssetSpec> _discoverAssets(Directory inputDir) {
  final glbs =
      inputDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.glb'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final byStem = <String, File>{};
  final byLowerStem = <String, File>{};
  for (final f in glbs) {
    final name = f.uri.pathSegments.last;
    final stem = name.substring(0, name.length - 4);
    final lower = stem.toLowerCase();
    final existing = byLowerStem[lower];
    if (existing != null) {
      throw ArgumentError(
        'Duplicate GLB stem "$stem": ${existing.path} conflicts with ${f.path}',
      );
    }
    byLowerStem[lower] = f;
    byStem[stem] = f;
  }

  final companionRegExp = RegExp(r'^(.+?)_(walk|walking|run|running)$');
  final companionMap = <String, Map<String, File>>{};
  final primaryStems = <String>[];

  for (final stem in byStem.keys) {
    final m = companionRegExp.firstMatch(stem);
    if (m != null) {
      final base = m.group(1)!;
      final kind = m.group(2)!;
      if (byStem.containsKey('${base}_rigged') || byStem.containsKey(base)) {
        companionMap.putIfAbsent(base, () => {})[kind] = byStem[stem]!;
        continue;
      }
    }
    primaryStems.add(stem);
  }
  primaryStems.sort();

  final assets = <_DiscoveredAssetSpec>[];
  for (final stem in primaryStems) {
    final base = stem.endsWith('_rigged')
        ? stem.substring(0, stem.length - 7)
        : stem;
    final companions = companionMap[base];
    assets.add(
      _DiscoveredAssetSpec(
        id: stem,
        category: categorizeAsset(stem),
        primaryPath: byStem[stem]!.path,
        walkPath: (companions?['walk'] ?? companions?['walking'])?.path,
        runPath: (companions?['run'] ?? companions?['running'])?.path,
      ),
    );
  }

  assets.sort((a, b) {
    final pa = a.category == AssetCategory.body ? 0 : 1;
    final pb = b.category == AssetCategory.body ? 0 : 1;
    return pa != pb ? pa.compareTo(pb) : a.id.compareTo(b.id);
  });
  return assets;
}

Uint8List _assembleSpriteSheet({
  required List<List<Uint8List>> gridColsByRow,
  required int cellWidth,
  required int cellHeight,
  required List<int> paletteRgba,
}) {
  final rows = gridColsByRow.length;
  final cols = rows > 0 ? gridColsByRow.first.length : 1;
  final sheetW = cols * cellWidth;
  final sheetH = rows * cellHeight;
  final sheetIndices = Uint8List(sheetW * sheetH);

  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      final cell = gridColsByRow[r][c];
      for (var y = 0; y < cellHeight; y++) {
        sheetIndices.setRange(
          (r * cellHeight + y) * sheetW + c * cellWidth,
          (r * cellHeight + y) * sheetW + (c + 1) * cellWidth,
          cell,
          y * cellWidth,
        );
      }
    }
  }
  return encodeIndexedPng(sheetW, sheetH, sheetIndices, paletteRgba);
}

dynamic _sortJsonKeys(dynamic value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final k in keys) k: _sortJsonKeys(value[k])};
  }
  if (value is List) return value.map(_sortJsonKeys).toList();
  return value;
}

double _round2(double v) => double.parse(v.toStringAsFixed(2));
double _round4(double v) => double.parse(v.toStringAsFixed(4));

double _estimateSourceInnerRadius(String id, Bbox3d bbox) {
  final lower = id.toLowerCase();
  if (lower.contains('glasses') || lower.contains('goggle')) {
    return math.max(0.03, 0.48 * bbox.size.x);
  }
  return math.max(0.03, 0.39 * math.max(bbox.size.x, bbox.size.z));
}

Map<String, dynamic> _paletteSlotsFor(AssetCategory category) =>
    switch (category) {
      AssetCategory.body => {
        'accent': [14, 17],
        'fixed': [22, 255],
        'glassesLens': [18, 19],
        'hair': [6, 9],
        'helmetVisor': [20, 21],
        'outline': 1,
        'primary': [10, 13],
        'skin': [2, 5],
        'transparent': 0,
      },
      AssetCategory.hair => {
        'fixed': [22, 255],
        'hair': [6, 9],
        'outline': 1,
        'transparent': 0,
      },
      _ => {
        'accent': [14, 17],
        'fixed': [22, 255],
        'glassesLens': [18, 19],
        'helmetVisor': [20, 21],
        'outline': 1,
        'transparent': 0,
      },
    };

BakedFrameData _overrideHeadRadiusPx(RasterizedCell cell, double radiusPx) =>
    BakedFrameData(
      indices: cell.indices,
      anchors: FrameAnchors(
        feet: cell.anchors.feet,
        head: cell.anchors.head,
        headRadiusPx: radiusPx,
        handLeft: cell.anchors.handLeft,
        handRight: cell.anchors.handRight,
        bbox2d: cell.anchors.bbox2d,
      ),
    );

/// Writes each resolved cell immediately. Only file paths and anchor metadata
/// travel back from an isolate in a smooth bake.
class _SmoothCellWriter {
  _SmoothCellWriter(this.item, this.params, this.camera, this.dirs)
    : directory = Directory('${params.spritesDirPath}/${item.id}')
        ..createSync(recursive: true);

  final _DiscoveredAssetSpec item;
  final _BakeSharedParams params;
  final OrthoCamera camera;
  final List<BakeDirection> dirs;
  final Directory directory;
  final paths = <String>[];

  FrameAnchors write({
    required GlbModel model,
    required EvaluatedPose pose,
    required BakeDirection direction,
    required PixelClassifier classifier,
    required int column,
    double yShift = 0,
    HairLayerFilter filter = HairLayerFilter.all,
    HairMountAnalysis? hairMount,
  }) {
    final row = dirs.indexOf(direction);
    final layer = switch (filter) {
      HairLayerFilter.all => 'main',
      HairLayerFilter.backOnly => 'back',
      HairLayerFilter.frontOnly => 'front',
    };
    final cell = OrthoPixelRasterizer.rasterizeSmoothPose(
      model: model,
      pose: pose,
      camera: camera,
      direction: direction,
      classifier: classifier,
      factor: params.config.ssaa!,
      mask: _isCharacter(item.category),
      yShift: yShift,
      hairFilter: filter,
      hairSplitViewZ: hairMount == null
          ? null
          : direction.rotate(Vec3(0, 0, hairMount.frontSplitViewZ)).z,
      headCenterOverride: hairMount?.headCenter,
      flipYaw180: hairMount?.flipYaw180 ?? false,
    );
    void writePng(Uint8List rgba, {bool mask = false}) {
      final path =
          '${directory.path}/${smoothCellFilename(row, column, layer, mask: mask)}';
      File(path).writeAsBytesSync(
        encodeRgbaPng(camera.cellWidth, camera.cellHeight, rgba),
      );
      paths.add(path);
    }

    if (params.config.townRuntime) {
      applyTownRuntimeColor(
        item.category,
        item.baseId,
        cell.rgba,
        cell.maskRgba,
      );
    }
    writePng(cell.rgba);
    if (cell.maskRgba case final mask?) writePng(mask, mask: true);
    return cell.anchors;
  }

  Map<String, dynamic> get manifestFields => {
    'cellDirectory': 'sprites/${item.id}',
    'layers': item.category == AssetCategory.hair
        ? ['main', 'back', 'front']
        : ['main'],
    if (_isCharacter(item.category)) 'maskEncoding': smoothMaskEncoding,
  };
}

_SingleAssetResult _bakeSingleAsset(
  _DiscoveredAssetSpec item,
  _BakeSharedParams params,
) {
  final model = loadGlb(File(item.primaryPath).readAsBytesSync());
  final evaluator = SkeletonEvaluator(model);
  final config = params.config;
  final size =
      config.cellSizeOverride ??
      (config.smooth
          ? _smoothCellSize(item.category)
          : defaultCellSizeFor(item.category));
  final cellW = size.width;
  final cellH = size.height;
  final angledDirections = switch (item.category) {
    AssetCategory.body || AssetCategory.hair || AssetCategory.accessory =>
      config.angledCharacters ? BakeDirection.eightYaws : null,
    AssetCategory.prop || AssetCategory.animal =>
      config.angledProps ? BakeDirection.diagonalYaws : null,
    AssetCategory.vehicle || AssetCategory.exterior =>
      config.smooth && config.angledProps ? BakeDirection.diagonalYaws : null,
  };
  final tilted = angledDirections != null;
  final dirs = angledDirections ?? config.directions;
  final cameraMetadata = {
    'directions': dirs.map((d) => d.id).toList(),
    if (tilted) 'cameraPitchDegrees': OrthoCamera.pitchDegrees,
    if (tilted)
      'directionYawDegrees': {for (final d in dirs) d.id: d.yawDegrees},
  };
  final hm = params.headMetrics;
  final semiRule = semiTransparentRuleFor(item.category, item.id);

  GlbAnimation? loadAnim(String? path) => path != null
      ? loadGlb(
          File(path).readAsBytesSync(),
          decodeImages: false,
        ).animations.firstOrNull
      : null;

  if (item.category == AssetCategory.body) {
    final walkAnim = loadAnim(item.walkPath);
    final runAnim = loadAnim(item.runPath);
    EvaluatedPose evaluateFrame(TownPoseId pose, int frame) =>
        evaluator.evaluatePose(
          pose,
          frame,
          walkAnim: walkAnim,
          runAnim: runAnim,
          frameCount: config.smooth ? params.frameCount(pose) : null,
        );
    final idlePose = evaluateFrame(TownPoseId.idle, 0);
    final idleBbox = idlePose.metrics.bbox3d;
    final OrthoCamera camera;
    if (tilted || config.smooth) {
      // Include every grounded frame in the fit so extended limbs and deep
      // poses stay inside the cell without changing scale between frames.
      var min = idleBbox.min;
      var max = idleBbox.max;
      for (final pose in TownPoseId.values) {
        for (var f = 0; f < params.frameCount(pose); f++) {
          final m = evaluateFrame(pose, f).metrics;
          final shift = Vec3(0, idleBbox.min.y - m.feetY, 0);
          min = Vec3.min(min, m.bbox3d.min + shift);
          max = Vec3.max(max, m.bbox3d.max + shift);
          for (final anchor in [m.headCenter, m.leftHand, m.rightHand]) {
            min = Vec3.min(min, anchor + shift);
            max = Vec3.max(max, anchor + shift);
          }
        }
      }
      camera = OrthoCamera.fitBounds(
        tilted: tilted,
        bbox: Bbox3d(min: min, max: max),
        origin: Vec3(idleBbox.center.x, idleBbox.min.y, idleBbox.center.z),
        cellWidth: cellW,
        cellHeight: cellH,
      );
    } else {
      camera = OrthoCamera.forCharacter(
        idleBbox: idleBbox,
        cellWidth: cellW,
        cellHeight: cellH,
      );
    }
    final profile = calibrateBodyColors(model, idlePose, smooth: config.smooth);
    List<int>? dressRgb;
    if (item.dressPath case final path?) {
      final dress = loadGlb(File(path).readAsBytesSync());
      dressRgb = calibrateBodyColors(
        dress,
        SkeletonEvaluator(dress).evaluateRest(),
        smooth: true,
      ).primaryRgb;
    }
    final classifier = PixelClassifier(
      category: AssetCategory.body,
      smoothPrimaryRgb: dressRgb,
      assetId: item.id,
      bodyProfile: profile,
    );
    final hr = idlePose.metrics.headRadius;
    final hrPx = hr * camera.pixelsPerMeter;
    final lowerId = item.id.toLowerCase();
    final isChild =
        lowerId.contains('child') ||
        lowerId.contains('kid') ||
        lowerId.contains('toddler');

    final bodyMetadata = {
      'category': item.category.id,
      'cellHeight': cellH,
      'cellWidth': cellW,
      ...cameraMetadata,
      'headRadius': _round4(hr),
      'headRadiusPx': _round2(hrPx),
      'semiTransparentRule': semiRule,
    };

    if (config.smooth) {
      final writer = _SmoothCellWriter(item, params, camera, dirs);
      final poses = <String, dynamic>{};
      var column = 0;
      for (final pose in TownPoseId.values) {
        final count = params.frameCount(pose);
        final duration = params.frameDurationMs(pose);
        final anchors = <String, List<Map<String, dynamic>>>{
          for (final dir in dirs) dir.id: [],
        };
        for (var f = 0; f < count; f++) {
          final evaluated = fitSmoothHem(evaluateFrame(pose, f), item.baseId);
          final yShift = idleBbox.min.y - evaluated.metrics.feetY;
          for (final dir in dirs) {
            anchors[dir.id]!.add(
              writer
                  .write(
                    model: model,
                    pose: evaluated,
                    direction: dir,
                    classifier: classifier,
                    column: column + f,
                    yShift: yShift,
                  )
                  .toJson(),
            );
          }
        }
        poses[pose.id] = {
          'anchors': anchors,
          'fps': 1000 / duration,
          'frameCount': count,
          'frameDurationMs': duration,
          'loop': pose.loop,
          'startColumn': column,
        };
        column += count;
      }
      return _SingleAssetResult(
        id: item.id,
        category: item.category,
        manifestJson: {
          ...bodyMetadata,
          ...writer.manifestFields,
          'poses': poses,
        },
        spritePaths: writer.paths,
        bodyHeadRadius: hr,
        bodyHeadRadiusPx: hrPx,
        isChildBody: isChild,
      );
    }

    final quantizer = FixedPaletteQuantizer();
    final rawCells =
        <
          TownPoseId,
          Map<BakeDirection, List<({RawCellBuffer raw, FrameAnchors anchors})>>
        >{};

    for (final poseId in TownPoseId.values) {
      final dirMap = {
        for (final dir in dirs)
          dir: <({RawCellBuffer raw, FrameAnchors anchors})>[],
      };
      for (var f = 0; f < poseId.frameCount; f++) {
        final evaluated = evaluateFrame(poseId, f);
        final yShift = idlePose.metrics.bbox3d.min.y - evaluated.metrics.feetY;
        for (final dir in dirs) {
          final raw = RawCellBuffer(cellW, cellH);
          final pre = OrthoPixelRasterizer.rasterizePose(
            model: model,
            pose: evaluated,
            camera: camera,
            direction: dir,
            classifier: classifier,
            outBuffer: raw,
            quantizer: quantizer,
            yShift: yShift,
          );
          dirMap[dir]!.add((raw: raw, anchors: pre));
        }
      }
      rawCells[poseId] = dirMap;
    }

    final lookup = quantizer.buildPalette(
      TownPalettes.buildBasePalette(
        skinRamp: profile.skinRamp,
        primaryRamp: profile.primaryRamp,
        accentRamp: profile.accentRamp,
      ),
    );
    final finalizedFrames =
        <String, Map<BakeDirection, List<BakedFrameData>>>{};
    final gridByDir = List<List<Uint8List>>.generate(dirs.length, (_) => []);
    final posesManifest = <String, dynamic>{};

    var colStart = 0;
    for (final poseId in TownPoseId.values) {
      final poseDirMap = <BakeDirection, List<BakedFrameData>>{};
      final dirAnchorsJson = <String, dynamic>{};
      for (var di = 0; di < dirs.length; di++) {
        final dir = dirs[di];
        final frameList = <BakedFrameData>[];
        final anchorsList = <Map<String, dynamic>>[];
        for (final entry in rawCells[poseId]![dir]!) {
          final fin = OrthoPixelRasterizer.finalizeCell(
            addOutline: params.addOutline,
            raw: entry.raw,
            lookup: lookup,
            preAnchors: entry.anchors,
          );
          frameList.add(
            BakedFrameData(indices: fin.indices, anchors: fin.anchors),
          );
          gridByDir[di].add(fin.indices);
          anchorsList.add(fin.anchors.toJson());
        }
        poseDirMap[dir] = frameList;
        dirAnchorsJson[dir.id] = anchorsList;
      }
      finalizedFrames[poseId.id] = poseDirMap;
      posesManifest[poseId.id] = {
        'anchors': dirAnchorsJson,
        'fps': poseId.fps,
        'frameCount': poseId.frameCount,
        'frameDurationMs': poseId.frameDurationMs,
        'loop': poseId.loop,
        'startColumn': colStart,
      };
      colStart += poseId.frameCount;
    }

    final sheetPath = '${params.spritesDirPath}/${item.id}.png';
    File(sheetPath).writeAsBytesSync(
      _assembleSpriteSheet(
        gridColsByRow: gridByDir,
        cellWidth: cellW,
        cellHeight: cellH,
        paletteRgba: lookup.paletteRgba,
      ),
    );

    return _SingleAssetResult(
      id: item.id,
      category: item.category,
      baked: BakedAssetData(
        id: item.id,
        category: item.category,
        cellWidth: cellW,
        cellHeight: cellH,
        directions: dirs,
        paletteRgba: lookup.paletteRgba,
        frames: finalizedFrames,
      ),
      manifestJson: {
        ...bodyMetadata,
        'paletteSlots': _paletteSlotsFor(item.category),
        'poses': posesManifest,
        'sheet': 'sprites/${item.id}.png',
      },
      spritePaths: [sheetPath],
      bodyHeadRadius: hr,
      bodyHeadRadiusPx: hrPx,
      isChildBody: isChild,
    );
  }

  // Hair, accessories, props, animals, vehicles, exteriors.
  final restPose = evaluator.evaluateRest();
  final bbox = restPose.metrics.bbox3d;
  final isHair = item.category == AssetCategory.hair;
  final isHeadAccessory =
      item.category == AssetCategory.accessory && isHeadAccessoryId(item.id);
  final useHeadMount = isHair || isHeadAccessory;
  final hairMount = isHair ? analyzeHairMount(restPose) : null;
  final sourceInnerRadius = hairMount != null
      ? hairMount.sourceInnerRadius
      : _estimateSourceInnerRadius(item.id, bbox);
  final headScale = config.smooth ? math.min(cellW / 48, cellH / 64) : 1.0;
  final adultRadiusPx = hm.adultRadiusPx * (hm.foundAdult ? 1.0 : headScale);
  final childRadiusPx = hm.childRadiusPx * (hm.foundChild ? 1.0 : headScale);
  final camera = tilted
      ? OrthoCamera.forTiltedBounds(
          bbox: bbox,
          origin: hairMount?.headCenter ?? bbox.center,
          cellWidth: cellW,
          cellHeight: cellH,
          maxPixelsPerMeter: useHeadMount
              ? adultRadiusPx / math.max(0.02, sourceInnerRadius)
              : double.infinity,
        )
      : useHeadMount
      ? OrthoCamera.forHeadMount(
          bbox: bbox,
          targetHeadRadiusPx: adultRadiusPx,
          sourceInnerRadius: sourceInnerRadius,
          cellWidth: cellW,
          cellHeight: cellH,
          headCenterOverride: hairMount?.headCenter,
        )
      : OrthoCamera.forStaticBounds(
          bbox: bbox,
          cellWidth: cellW,
          cellHeight: cellH,
        );
  final classifier = PixelClassifier(
    category: item.category,
    assetId: config.smooth ? item.baseId : item.id,
    maxModelZ: math.max(0.05, bbox.max.z),
  );
  final filters = isHair
      ? const [
          HairLayerFilter.all,
          HairLayerFilter.backOnly,
          HairLayerFilter.frontOnly,
        ]
      : const [HairLayerFilter.all];

  final adultScale = hm.adultRadius / sourceInnerRadius;
  final childScale = hm.childRadius / sourceInnerRadius;
  final staticMetadata = {
    'category': item.category.id,
    'cellHeight': cellH,
    'cellWidth': cellW,
    ...cameraMetadata,
    if (useHeadMount)
      'headMount': {
        'adultHeadRadiusPx': _round2(adultRadiusPx),
        'adultScale': _round4(adultScale),
        'childHeadRadiusPx': _round2(childRadiusPx),
        'childScale': _round4(childScale),
        'sourceInnerRadius': _round4(sourceInnerRadius),
      },
    'semiTransparentRule': semiRule,
  };
  Map<String, dynamic> defaultPose(Map<String, dynamic> anchors) => {
    'default': {
      'anchors': anchors,
      'fps': 1,
      'frameCount': 1,
      'frameDurationMs': 1000,
      'loop': false,
      'startColumn': 0,
    },
  };

  if (config.smooth) {
    final writer = _SmoothCellWriter(item, params, camera, dirs);
    final anchors = <String, dynamic>{};
    for (final dir in dirs) {
      for (final filter in filters) {
        final frame = writer.write(
          model: model,
          pose: restPose,
          direction: dir,
          classifier: classifier,
          column: 0,
          filter: filter,
          hairMount: hairMount,
        );
        if (filter == HairLayerFilter.all) {
          anchors[dir.id] = [
            {
              ...frame.toJson(),
              if (useHeadMount)
                'headRadiusPx': _round2(
                  sourceInnerRadius * camera.pixelsPerMeter,
                ),
            },
          ];
        }
      }
    }
    return _SingleAssetResult(
      id: item.id,
      category: item.category,
      manifestJson: {
        ...staticMetadata,
        ...writer.manifestFields,
        'poses': defaultPose(anchors),
      },
      spritePaths: writer.paths,
    );
  }

  final quantizer = FixedPaletteQuantizer();
  final rawByFilter =
      <
        HairLayerFilter,
        Map<BakeDirection, ({RawCellBuffer raw, FrameAnchors anchors})>
      >{for (final f in filters) f: {}};

  for (final dir in dirs) {
    final splitViewZ = hairMount == null
        ? null
        : dir.rotate(Vec3(0, 0, hairMount.frontSplitViewZ)).z;
    for (final filter in filters) {
      final raw = RawCellBuffer(cellW, cellH);
      final pre = OrthoPixelRasterizer.rasterizePose(
        model: model,
        pose: restPose,
        camera: camera,
        direction: dir,
        classifier: classifier,
        outBuffer: raw,
        quantizer: quantizer,
        hairFilter: filter,
        hairSplitViewZ: splitViewZ,
        headCenterOverride: hairMount?.headCenter,
        flipYaw180: hairMount?.flipYaw180 ?? false,
      );
      rawByFilter[filter]![dir] = (raw: raw, anchors: pre);
    }
  }

  final lookup = quantizer.buildPalette(TownPalettes.buildBasePalette());
  final framesDefault = <BakeDirection, List<BakedFrameData>>{};
  final backFrames = isHair ? <BakeDirection, BakedFrameData>{} : null;
  final frontFrames = isHair ? <BakeDirection, BakedFrameData>{} : null;
  final grids = <HairLayerFilter, List<List<Uint8List>>>{
    for (final f in filters) f: [],
  };
  final anchorsJson = <String, dynamic>{};

  for (final dir in dirs) {
    for (final filter in filters) {
      final rawEntry = rawByFilter[filter]![dir]!;
      final c = OrthoPixelRasterizer.finalizeCell(
        addOutline: params.addOutline,
        raw: rawEntry.raw,
        lookup: lookup,
        preAnchors: rawEntry.anchors,
      );
      final radiusPx = useHeadMount
          ? sourceInnerRadius * camera.pixelsPerMeter
          : c.anchors.headRadiusPx;
      final fd = _overrideHeadRadiusPx(c, radiusPx);
      grids[filter]!.add([c.indices]);
      if (filter == HairLayerFilter.all) {
        framesDefault[dir] = [fd];
        anchorsJson[dir.id] = [fd.anchors.toJson()];
      } else if (filter == HairLayerFilter.backOnly) {
        backFrames![dir] = fd;
      } else {
        frontFrames![dir] = fd;
      }
    }
  }

  final writtenPaths = <String>[];
  String writeLayerSheet(HairLayerFilter filter, String suffix) {
    final path = '${params.spritesDirPath}/${item.id}$suffix.png';
    File(path).writeAsBytesSync(
      _assembleSpriteSheet(
        gridColsByRow: grids[filter]!,
        cellWidth: cellW,
        cellHeight: cellH,
        paletteRgba: lookup.paletteRgba,
      ),
    );
    writtenPaths.add(path);
    return 'sprites/${item.id}$suffix.png';
  }

  final relMain = writeLayerSheet(HairLayerFilter.all, '');
  final relBack = isHair
      ? writeLayerSheet(HairLayerFilter.backOnly, '_back')
      : null;
  final relFront = isHair
      ? writeLayerSheet(HairLayerFilter.frontOnly, '_front')
      : null;

  return _SingleAssetResult(
    id: item.id,
    category: item.category,
    baked: BakedAssetData(
      id: item.id,
      category: item.category,
      cellWidth: cellW,
      cellHeight: cellH,
      directions: dirs,
      paletteRgba: lookup.paletteRgba,
      frames: {'default': framesDefault},
      hairBackFrames: backFrames,
      hairFrontFrames: frontFrames,
      sourceInnerRadius: sourceInnerRadius,
      adultHeadScale: adultScale,
      childHeadScale: childScale,
    ),
    manifestJson: {
      ...staticMetadata,
      'hairBackSheet': ?relBack,
      'hairFrontSheet': ?relFront,
      'paletteSlots': _paletteSlotsFor(item.category),
      'poses': defaultPose(anchorsJson),
      'sheet': relMain,
    },
    spritePaths: writtenPaths,
  );
}

BakeResult _finalizeCatalogOutput({
  required BakeConfig config,
  required List<_SingleAssetResult> results,
  required Stopwatch stopwatch,
}) {
  final sorted = List<_SingleAssetResult>.from(results)
    ..sort((a, b) {
      final pa = a.category == AssetCategory.body ? 0 : 1;
      final pb = b.category == AssetCategory.body ? 0 : 1;
      return pa != pb ? pa.compareTo(pb) : a.id.compareTo(b.id);
    });

  final bakedAssets = <BakedAssetData>[];
  final spritePaths = <String>[];
  final manifestAssets = <String, dynamic>{};

  for (final r in sorted) {
    if (r.baked case final baked?) bakedAssets.add(baked);
    spritePaths.addAll(r.spritePaths);
    manifestAssets[r.id] = r.manifestJson;
  }

  final manifestObj = _sortJsonKeys({
    'assets': manifestAssets,
    'assetCount': sorted.length,
    'directions': config.directions.map((d) => d.id).toList(),
    if (config.smooth) ...{
      'encoding': smoothPngEncoding,
      'ssaa': config.ssaa,
      if (config.townRuntime) 'townRuntime': true,
    } else
      'paletteIndexContract': _paletteSlotsFor(AssetCategory.body),
    'version': config.smooth ? 2 : 1,
  });

  final manifestFile = File(
    '${config.outputDir.path}/manifest.json',
  )..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifestObj));

  final contactSheetPaths = <String>[];
  if (config.contactSheets) {
    final csDir = Directory('${config.outputDir.path}/contact_sheets')
      ..createSync(recursive: true);
    final bodies = bakedAssets
        .where((a) => a.category == AssetCategory.body)
        .toList();
    final hair = bakedAssets
        .where((a) => a.category == AssetCategory.hair)
        .firstOrNull;
    final glasses = bakedAssets
        .where(
          (a) =>
              a.category == AssetCategory.accessory &&
              a.id.toLowerCase().contains('glasses'),
        )
        .firstOrNull;
    final helmet = bakedAssets
        .where(
          (a) =>
              a.category == AssetCategory.accessory &&
              a.id.toLowerCase().contains('helmet'),
        )
        .firstOrNull;

    if (bodies.isNotEmpty) {
      final pFile = File('${csDir.path}/poses_contact_sheet.png')
        ..writeAsBytesSync(buildPosesContactSheet(bodies.first));
      final aFile = File('${csDir.path}/hair_gear_alignment_sheet.png')
        ..writeAsBytesSync(
          buildHairGearAlignmentSheet(
            bodies: bodies,
            hair: hair,
            glasses: glasses,
            helmet: helmet,
          ),
        );
      final sFile = File('${csDir.path}/palette_swaps_sheet.png')
        ..writeAsBytesSync(
          buildPaletteSwapsSheet(body: bodies.first, hair: hair),
        );
      contactSheetPaths.addAll([pFile.path, aFile.path, sFile.path]);
    }
  }

  String? missingPath;
  if (config.auditMissing) {
    final report = _sortJsonKeys(auditMissingAssets(config.inputDir));
    final rFile = File('${config.outputDir.path}/missing_assets_report.json')
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    missingPath = rFile.path;
  }

  stopwatch.stop();
  return BakeResult(
    assetsBaked: sorted.length,
    elapsedMs: stopwatch.elapsedMilliseconds,
    manifestPath: manifestFile.path,
    spritePaths: spritePaths,
    contactSheetPaths: contactSheetPaths,
    missingReportPath: missingPath,
  );
}

({
  BakeConfig effectiveConfig,
  String spritesDirPath,
  List<_DiscoveredAssetSpec> bodies,
  List<_DiscoveredAssetSpec> others,
})
_prepareCatalog(BakeConfig config) {
  if (config.outline != 0 && config.outline != 1) {
    throw ArgumentError.value(config.outline, 'outline', 'Expected 0 or 1');
  }
  if (config.ssaa case final factor? when !supportedSsaa(factor)) {
    throw ArgumentError.value(factor, 'ssaa', 'Expected 2 or 4');
  }
  if (config.townRuntime && !config.smooth) {
    throw ArgumentError('--town-runtime requires --smooth or --ssaa');
  }
  if (config.smooth && config.contactSheets) {
    throw ArgumentError('Contact sheets require a legacy bake');
  }
  if (!config.smooth &&
      (config.walkFrames != null || config.idleFrames != null)) {
    throw ArgumentError('Custom frame counts require --smooth or --ssaa');
  }
  if (config.walkFrames case final count? when count < 8 || count > 12) {
    throw ArgumentError.value(count, 'walkFrames', 'Expected 8 through 12');
  }
  if (config.idleFrames case final count? when count < 4 || count > 6) {
    throw ArgumentError.value(count, 'idleFrames', 'Expected 4 through 6');
  }
  if (config.cellSizeOverride case final size?
      when size.width <= 0 || size.height <= 0) {
    throw ArgumentError.value(
      size,
      'cellSizeOverride',
      'Expected positive dimensions',
    );
  }
  if (config.directions.isEmpty) {
    throw ArgumentError('At least one direction is required');
  }
  if (!config.inputDir.existsSync()) {
    throw FileSystemException(
      'Input directory does not exist',
      config.inputDir.path,
    );
  }
  final effectiveConfig = BakeConfig(
    inputDir: config.inputDir,
    outputDir: config.outputDir,
    contactSheets: config.contactSheets,
    auditMissing: config.auditMissing,
    cellSizeOverride: config.cellSizeOverride,
    directions: _dedupeDirections(config.directions),
    angledCharacters: config.angledCharacters,
    angledProps: config.angledProps,
    outline: config.outline,
    ssaa: config.ssaa,
    townRuntime: config.townRuntime,
    walkFrames: config.walkFrames,
    idleFrames: config.idleFrames,
  );
  effectiveConfig.outputDir.createSync(recursive: true);
  final spritesDir = Directory('${effectiveConfig.outputDir.path}/sprites')
    ..createSync(recursive: true);
  final discovered = _discoverAssets(effectiveConfig.inputDir);
  if (config.smooth) {
    // Outfit changes must keep the exact same camera, joints and clips.
    final child = discovered.where((a) => a.baseId == 'body_child').firstOrNull;
    for (final (index, item) in discovered.indexed) {
      if (item.baseId != 'body_kid_dress') continue;
      if (child == null) {
        throw ArgumentError('Smooth body_kid_dress needs the body_child rig');
      }
      discovered[index] = _DiscoveredAssetSpec(
        id: item.id,
        primaryPath: child.primaryPath,
        category: item.category,
        walkPath: child.walkPath,
        runPath: child.runPath,
        dressPath: item.primaryPath,
      );
    }
  }
  return (
    effectiveConfig: effectiveConfig,
    spritesDirPath: spritesDir.path,
    bodies: discovered.where((a) => a.category == AssetCategory.body).toList(),
    others: discovered.where((a) => a.category != AssetCategory.body).toList(),
  );
}

BakeResult bakeTownCatalog(BakeConfig config) {
  final sw = Stopwatch()..start();
  final prep = _prepareCatalog(config);
  var headMetrics = const _HeadMetrics();

  final bodyResults = <_SingleAssetResult>[];
  for (final item in prep.bodies) {
    final res = _bakeSingleAsset(
      item,
      _BakeSharedParams(
        spritesDirPath: prep.spritesDirPath,
        config: prep.effectiveConfig,
        headMetrics: headMetrics,
      ),
    );
    bodyResults.add(res);
    headMetrics = headMetrics.merge(res);
  }

  final otherParams = _BakeSharedParams(
    spritesDirPath: prep.spritesDirPath,
    config: prep.effectiveConfig,
    headMetrics: headMetrics,
  );
  final otherResults = [
    for (final item in prep.others) _bakeSingleAsset(item, otherParams),
  ];

  return _finalizeCatalogOutput(
    config: prep.effectiveConfig,
    results: [...bodyResults, ...otherResults],
    stopwatch: sw,
  );
}

Future<_SingleAssetResult> _runBakeAssetInIsolate(
  _DiscoveredAssetSpec item,
  _BakeSharedParams params,
) => Isolate.run(() => _bakeSingleAsset(item, params));

Future<List<_SingleAssetResult>> _runBatchInIsolates(
  List<_DiscoveredAssetSpec> items,
  _BakeSharedParams params,
  int jobs,
) async {
  if (items.isEmpty) return const [];
  if (jobs <= 1 || items.length == 1) {
    return [for (final item in items) _bakeSingleAsset(item, params)];
  }
  final out = List<_SingleAssetResult?>.filled(items.length, null);
  var nextIndex = 0;

  Future<void> workerLoop() async {
    while (true) {
      final idx = nextIndex++;
      if (idx >= items.length) return;
      out[idx] = await _runBakeAssetInIsolate(items[idx], params);
    }
  }

  await Future.wait(
    List.generate(math.min(jobs, items.length), (_) => workerLoop()),
  );
  return out.cast<_SingleAssetResult>();
}

Future<BakeResult> bakeTownCatalogAsync(
  BakeConfig config, {
  int jobs = 1,
}) async {
  if (jobs <= 1) return bakeTownCatalog(config);
  final sw = Stopwatch()..start();
  final prep = _prepareCatalog(config);
  var headMetrics = const _HeadMetrics();

  final bodyResults = await _runBatchInIsolates(
    prep.bodies,
    _BakeSharedParams(
      spritesDirPath: prep.spritesDirPath,
      config: prep.effectiveConfig,
      headMetrics: headMetrics,
    ),
    jobs,
  );
  for (final res in bodyResults) {
    headMetrics = headMetrics.merge(res);
  }

  final otherResults = await _runBatchInIsolates(
    prep.others,
    _BakeSharedParams(
      spritesDirPath: prep.spritesDirPath,
      config: prep.effectiveConfig,
      headMetrics: headMetrics,
    ),
    jobs,
  );

  return _finalizeCatalogOutput(
    config: prep.effectiveConfig,
    results: [...bodyResults, ...otherResults],
    stopwatch: sw,
  );
}

void _printUsage() {
  stdout.writeln('''
Pure-Dart Meshy GLB-to-Pixel Sprite Baker

Usage:
  dart run tool/bake_town_sprites.dart --input <dir> --output <dir> [options]
  dart run tool/bake_town_sprites.dart point-pack --input <dir> --output <file> [--density <points/m²>]

Options:
  --input <dir>         Input directory scanned recursively for .glb files
  --output <dir>        Output directory for sprites/, manifest.json, and reports
  --contact-sheets      Generate visual verification contact sheets in contact_sheets/
  --audit-missing       Write missing_assets_report.json (0 credits spent)
  --cell-size <WxH>     Override default cell size (e.g. 48x64)
  --directions <csv>    Comma-separated directions (default: front,right,back,left)
  --angled-characters  Export bodies, hair and accessories at 30° pitch and 8 yaws
  --angled-props       Export props and animals at 30° pitch and 4 diagonal yaws
  --smooth             Export v2 RGBA cells with 2x supersampling per axis
  --town-runtime       Bake for Town swatches and compact world RGB (smooth only)
  --ssaa <2|4>         Set supersampling per axis and enable smooth mode
  --walk-frames <n>    Smooth walk and run frames, 8 through 12 (default: 12)
  --idle-frames <n>    Smooth breathing idle frames, 4 through 6 (default: 6)
  --outline <0|1>      Draw a 1-px dark outline in legacy mode (default: 1)
  --jobs <n>            Parallel worker isolates (default: min(4, CPU cores))
  -h, --help            Show this help message
''');
}

void _runPointPack(List<String> args) {
  final options = <String, String>{};
  for (var i = 0; i < args.length; i += 2) {
    final flag = args[i];
    if (flag == '-h' || flag == '--help') {
      _printUsage();
      return;
    }
    if (!const {'--input', '--output', '--density'}.contains(flag) ||
        i + 1 >= args.length ||
        args[i + 1].startsWith('--')) {
      throw FormatException(
        'Expected a point-pack option and value, got $flag',
      );
    }
    options[flag] = args[i + 1];
  }
  final input = options['--input'];
  final output = options['--output'];
  if (input == null || output == null) {
    throw const FormatException('point-pack requires --input and --output');
  }
  final density = double.tryParse(
    options['--density'] ?? '$defaultPointDensity',
  );
  if (density == null || !density.isFinite || density <= 0) {
    throw const FormatException('--density must be a finite positive number');
  }
  final outputFile = File(output);
  if (outputFile.existsSync() && output.toLowerCase().endsWith('.glb')) {
    throw const FormatException('Point pack output cannot replace a GLB');
  }
  final props = <String, Uint8List Function()>{};
  for (final asset in _discoverAssets(Directory(input))) {
    if (asset.category != AssetCategory.prop) continue;
    final source = File(asset.primaryPath);
    props[asset.id] = source.readAsBytesSync;
  }
  final bytes = encodePointPack(props, density: density);
  final parent = outputFile.parent..createSync(recursive: true);
  final temp = parent.createTempSync('.point-pack-');
  try {
    File('${temp.path}/pack')
      ..writeAsBytesSync(bytes)
      ..renameSync(output);
  } finally {
    temp.deleteSync(recursive: true);
  }
  stdout.writeln(
    'Packed ${props.length} props (${bytes.length} bytes) -> $output',
  );
}

Future<void> main(List<String> args) async {
  if (args.firstOrNull == 'point-pack') {
    try {
      _runPointPack(args.sublist(1));
    } on FormatException catch (error) {
      stderr.writeln('Error: ${error.message}');
      exitCode = 2;
    } on ArgumentError catch (error) {
      stderr.writeln('Error: ${error.message}');
      exitCode = 2;
    } on FileSystemException catch (error) {
      stderr.writeln('Error: $error');
      exitCode = 2;
    }
    return;
  }
  String? inputPath;
  String? outputPath;
  var contactSheets = false;
  var auditMissing = false;
  var jobs = math.min(4, math.max(1, Platform.numberOfProcessors));
  ({int width, int height})? cellOverride;
  var directions = BakeDirection.cardinals;
  var angledCharacters = false;
  var angledProps = false;
  var outline = 1;
  var smooth = false;
  var townRuntime = false;
  int? ssaa, walkFrames, idleFrames;

  String nextArg(int index, String flag) {
    if (index + 1 >= args.length) {
      stderr.writeln('Error: $flag requires an argument.');
      exit(2);
    }
    return args[index + 1];
  }

  int boundedInt(int index, String flag, int min, int max) {
    final parsed = int.tryParse(nextArg(index, flag));
    if (parsed == null || parsed < min || parsed > max) {
      stderr.writeln('Error: $flag must be an integer from $min through $max.');
      exit(2);
    }
    return parsed;
  }

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '-h':
      case '--help':
        _printUsage();
        return;
      case '--input':
        inputPath = nextArg(i++, '--input');
      case '--output':
        outputPath = nextArg(i++, '--output');
      case '--contact-sheets':
        contactSheets = true;
      case '--audit-missing':
        auditMissing = true;
      case '--jobs':
        final parsed = int.tryParse(nextArg(i++, '--jobs'));
        if (parsed == null || parsed <= 0) {
          stderr.writeln('Error: --jobs must be a positive integer.');
          exit(2);
        }
        jobs = parsed;
      case '--cell-size':
        final parts = nextArg(i++, '--cell-size').toLowerCase().split('x');
        final w = parts.length == 2 ? int.tryParse(parts[0]) : null;
        final h = parts.length == 2 ? int.tryParse(parts[1]) : null;
        if (w == null || h == null || w <= 0 || h <= 0) {
          stderr.writeln('Error: --cell-size must be positive WxH.');
          exit(2);
        }
        cellOverride = (width: w, height: h);
      case '--directions':
        directions = _dedupeDirections(
          nextArg(i++, '--directions')
              .split(',')
              .where((s) => s.trim().isNotEmpty)
              .map(BakeDirection.parse)
              .toList(),
        );
        if (directions.isEmpty) {
          stderr.writeln('Error: --directions cannot be empty.');
          exit(2);
        }
      case '--angled-characters':
        angledCharacters = true;
      case '--angled-props':
        angledProps = true;
      case '--town-runtime':
        townRuntime = true;
      case '--smooth':
        smooth = true;
      case '--ssaa':
        final factor = boundedInt(i++, '--ssaa', 2, 4);
        if (!supportedSsaa(factor)) {
          stderr.writeln('Error: --ssaa must be 2 or 4.');
          exit(2);
        }
        ssaa = factor;
      case '--walk-frames':
        walkFrames = boundedInt(i++, '--walk-frames', 8, 12);
      case '--idle-frames':
        idleFrames = boundedInt(i++, '--idle-frames', 4, 6);
      case '--outline':
        final value = nextArg(i++, '--outline');
        if (value != '0' && value != '1') {
          stderr.writeln('Error: --outline must be 0 or 1.');
          exit(2);
        }
        outline = int.parse(value);
      default:
        stderr.writeln('Error: unknown argument "${args[i]}".');
        _printUsage();
        exit(2);
    }
  }

  if (auditMissing && inputPath == null && outputPath != null) {
    final outDir = Directory(outputPath)..createSync(recursive: true);
    final report = _sortJsonKeys(auditMissingAssets(null));
    final rFile = File('${outDir.path}/missing_assets_report.json')
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    stdout.writeln('Wrote missing assets report: ${rFile.path}');
    return;
  }

  if (inputPath == null || outputPath == null) {
    stderr.writeln('Error: --input and --output are required.');
    _printUsage();
    exit(2);
  }

  final BakeResult result;
  try {
    result = await bakeTownCatalogAsync(
      BakeConfig(
        inputDir: Directory(inputPath),
        outputDir: Directory(outputPath),
        contactSheets: contactSheets,
        auditMissing: auditMissing,
        cellSizeOverride: cellOverride,
        directions: directions,
        angledCharacters: angledCharacters,
        angledProps: angledProps,
        outline: outline,
        smooth: smooth,
        townRuntime: townRuntime,
        ssaa: ssaa,
        walkFrames: walkFrames,
        idleFrames: idleFrames,
      ),
      jobs: jobs,
    );
  } on ArgumentError catch (error) {
    stderr.writeln('Error: ${error.message}');
    exitCode = 2;
    return;
  }

  stdout.writeln(
    'Baked ${result.assetsBaked} assets in ${result.elapsedMs} ms (jobs=$jobs) -> ${result.manifestPath}',
  );
  for (final p in result.contactSheetPaths) {
    stdout.writeln('Contact sheet: $p');
  }
  if (result.missingReportPath != null) {
    stdout.writeln('Missing audit: ${result.missingReportPath}');
  }
}
