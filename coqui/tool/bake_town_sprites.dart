import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'town_baker/contact_sheet.dart';
import 'town_baker/glb_loader.dart';
import 'town_baker/missing_assets.dart';
import 'town_baker/palette.dart';
import 'town_baker/png_codec.dart';
import 'town_baker/rasterizer.dart';
import 'town_baker/skeleton.dart';

class BakeConfig {
  const BakeConfig({
    required this.inputDir,
    required this.outputDir,
    this.contactSheets = false,
    this.auditMissing = false,
    this.cellSizeOverride,
    this.directions = const [
      BakeDirection.front,
      BakeDirection.right,
      BakeDirection.back,
      BakeDirection.left,
    ],
  });

  final Directory inputDir;
  final Directory outputDir;
  final bool contactSheets;
  final bool auditMissing;
  final ({int width, int height})? cellSizeOverride;
  final List<BakeDirection> directions;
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

bool isHeadAccessoryId(String id) {
  final tokens = id.toLowerCase().split('_');
  return tokens.any(_headAccessoryTokens.contains);
}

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

({int width, int height}) defaultCellSizeFor(AssetCategory category) {
  switch (category) {
    case AssetCategory.body:
    case AssetCategory.hair:
    case AssetCategory.accessory:
      return (width: 48, height: 64);
    case AssetCategory.prop:
    case AssetCategory.animal:
      return (width: 48, height: 48);
    case AssetCategory.vehicle:
    case AssetCategory.exterior:
      return (width: 96, height: 64);
  }
}

class _DiscoveredAssetSpec {
  const _DiscoveredAssetSpec({
    required this.id,
    required this.category,
    required this.primaryPath,
    this.walkPath,
    this.runPath,
  });

  final String id;
  final AssetCategory category;
  final String primaryPath;
  final String? walkPath;
  final String? runPath;
}

class _SingleAssetResult {
  const _SingleAssetResult({
    required this.id,
    required this.baked,
    required this.manifestJson,
    required this.spritePaths,
    this.bodyHeadRadius,
    this.bodyHeadRadiusPx,
    this.isChildBody = false,
  });

  final String id;
  final BakedAssetData baked;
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
      final hasRigged =
          byStem.containsKey('${base}_rigged') || byStem.containsKey(base);
      if (hasRigged) {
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

  // Sort bodies first so adult/child head metrics are measured before hair/gear.
  assets.sort((a, b) {
    final pa = a.category == AssetCategory.body ? 0 : 1;
    final pb = b.category == AssetCategory.body ? 0 : 1;
    if (pa != pb) return pa.compareTo(pb);
    return a.id.compareTo(b.id);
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
        final dstOff = (r * cellHeight + y) * sheetW + c * cellWidth;
        final srcOff = y * cellWidth;
        sheetIndices.setRange(dstOff, dstOff + cellWidth, cell, srcOff);
      }
    }
  }
  return encodeIndexedPng(sheetW, sheetH, sheetIndices, paletteRgba);
}

dynamic _sortJsonKeys(dynamic value) {
  if (value is Map<String, dynamic>) {
    final sorted = <String, dynamic>{};
    final keys = value.keys.toList()..sort();
    for (final k in keys) {
      sorted[k] = _sortJsonKeys(value[k]);
    }
    return sorted;
  }
  if (value is List) {
    return value.map(_sortJsonKeys).toList();
  }
  return value;
}

double _estimateSourceInnerRadius(String id, Bbox3d bbox) {
  final lower = id.toLowerCase();
  if (lower.contains('glasses') || lower.contains('goggle')) {
    return math.max(0.03, 0.48 * bbox.size.x);
  }
  return math.max(0.03, 0.39 * math.max(bbox.size.x, bbox.size.z));
}

_SingleAssetResult _bakeSingleAsset({
  required _DiscoveredAssetSpec item,
  required String spritesDirPath,
  required ({int width, int height})? cellSizeOverride,
  required List<BakeDirection> directions,
  required double adultHeadRadius,
  required double adultHeadRadiusPx,
  required double childHeadRadius,
  required double childHeadRadiusPx,
}) {
  final model = loadGlb(File(item.primaryPath).readAsBytesSync());
  final evaluator = SkeletonEvaluator(model);
  final size = cellSizeOverride ?? defaultCellSizeFor(item.category);
  final cellW = size.width;
  final cellH = size.height;
  final semiRule = semiTransparentRuleFor(item.category, item.id);

  final GlbAnimation? walkAnim = item.walkPath != null
      ? loadGlb(
          File(item.walkPath!).readAsBytesSync(),
          decodeImages: false,
        ).animations.firstOrNull
      : null;
  final GlbAnimation? runAnim = item.runPath != null
      ? loadGlb(
          File(item.runPath!).readAsBytesSync(),
          decodeImages: false,
        ).animations.firstOrNull
      : null;

  if (item.category == AssetCategory.body) {
    final idlePose = evaluator.evaluatePose(TownPoseId.idle, 0);
    final camera = OrthoCamera.forCharacter(
      idleBbox: idlePose.metrics.bbox3d,
      cellWidth: cellW,
      cellHeight: cellH,
    );
    final profile = calibrateBodyColors(model, idlePose);
    final classifier = PixelClassifier(
      category: AssetCategory.body,
      assetId: item.id,
      bodyProfile: profile,
    );
    final quantizer = FixedPaletteQuantizer();

    final hr = idlePose.metrics.headRadius;
    final hrPx = hr * camera.pixelsPerMeter;
    final lowerId = item.id.toLowerCase();
    final isChild =
        lowerId.contains('child') ||
        lowerId.contains('kid') ||
        lowerId.contains('toddler');

    final rawCells =
        <
          TownPoseId,
          Map<BakeDirection, List<({RawCellBuffer raw, FrameAnchors anchors})>>
        >{};

    for (final poseId in TownPoseId.values) {
      final dirMap =
          <BakeDirection, List<({RawCellBuffer raw, FrameAnchors anchors})>>{};
      for (final dir in directions) {
        dirMap[dir] = [];
      }
      for (var f = 0; f < poseId.frameCount; f++) {
        final evaluated = evaluator.evaluatePose(
          poseId,
          f,
          walkAnim: walkAnim,
          runAnim: runAnim,
        );
        final yShift = idlePose.metrics.bbox3d.min.y - evaluated.metrics.feetY;
        for (final dir in directions) {
          final raw = RawCellBuffer(cellW, cellH);
          final preAnchors = OrthoPixelRasterizer.rasterizePose(
            model: model,
            pose: evaluated,
            camera: camera,
            direction: dir,
            classifier: classifier,
            outBuffer: raw,
            quantizer: quantizer,
            yShift: yShift,
          );
          dirMap[dir]!.add((raw: raw, anchors: preAnchors));
        }
      }
      rawCells[poseId] = dirMap;
    }

    final basePal = TownPalettes.buildBasePalette(
      skinRamp: profile.skinRamp,
      primaryRamp: profile.primaryRamp,
      accentRamp: profile.accentRamp,
    );
    final lookup = quantizer.buildPalette(basePal);

    final finalizedFrames =
        <String, Map<BakeDirection, List<BakedFrameData>>>{};
    final gridByDir = List<List<Uint8List>>.generate(
      directions.length,
      (_) => [],
    );
    final posesManifest = <String, dynamic>{};

    var colStart = 0;
    for (final poseId in TownPoseId.values) {
      final poseDirMap = <BakeDirection, List<BakedFrameData>>{};
      final dirAnchorsJson = <String, dynamic>{};
      for (var di = 0; di < directions.length; di++) {
        final dir = directions[di];
        final frameList = <BakedFrameData>[];
        final anchorsList = <Map<String, dynamic>>[];
        for (final entry in rawCells[poseId]![dir]!) {
          final finalized = OrthoPixelRasterizer.finalizeCell(
            raw: entry.raw,
            lookup: lookup,
            preAnchors: entry.anchors,
          );
          frameList.add(
            BakedFrameData(
              indices: finalized.indices,
              anchors: finalized.anchors,
            ),
          );
          gridByDir[di].add(finalized.indices);
          anchorsList.add(finalized.anchors.toJson());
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

    final sheetBytes = _assembleSpriteSheet(
      gridColsByRow: gridByDir,
      cellWidth: cellW,
      cellHeight: cellH,
      paletteRgba: lookup.paletteRgba,
    );
    final relSheet = 'sprites/${item.id}.png';
    final sheetFile = File('$spritesDirPath/${item.id}.png')
      ..writeAsBytesSync(sheetBytes);

    return _SingleAssetResult(
      id: item.id,
      baked: BakedAssetData(
        id: item.id,
        category: item.category,
        cellWidth: cellW,
        cellHeight: cellH,
        directions: directions,
        paletteRgba: lookup.paletteRgba,
        frames: finalizedFrames,
      ),
      manifestJson: {
        'category': item.category.id,
        'cellHeight': cellH,
        'cellWidth': cellW,
        'directions': directions.map((d) => d.id).toList(),
        'headRadius': double.parse(hr.toStringAsFixed(4)),
        'headRadiusPx': double.parse(hrPx.toStringAsFixed(2)),
        'paletteSlots': {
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
        'poses': posesManifest,
        'semiTransparentRule': semiRule,
        'sheet': relSheet,
      },
      spritePaths: [sheetFile.path],
      bodyHeadRadius: hr,
      bodyHeadRadiusPx: hrPx,
      isChildBody: isChild,
    );
  }

  if (item.category == AssetCategory.hair) {
    final restPose = evaluator.evaluateRest();
    final bbox = restPose.metrics.bbox3d;
    final sourceInnerRadius = _estimateSourceInnerRadius(item.id, bbox);
    final camera = OrthoCamera.forHeadMount(
      bbox: bbox,
      targetHeadRadiusPx: adultHeadRadiusPx,
      sourceInnerRadius: sourceInnerRadius,
      cellWidth: cellW,
      cellHeight: cellH,
    );
    final classifier = PixelClassifier(
      category: AssetCategory.hair,
      assetId: item.id,
      maxModelZ: math.max(0.05, bbox.max.z),
    );
    final quantizer = FixedPaletteQuantizer();

    final rawAll =
        <BakeDirection, ({RawCellBuffer raw, FrameAnchors anchors})>{};
    final rawBack =
        <BakeDirection, ({RawCellBuffer raw, FrameAnchors anchors})>{};
    final rawFront =
        <BakeDirection, ({RawCellBuffer raw, FrameAnchors anchors})>{};

    for (final dir in directions) {
      for (final entry in [
        (filter: HairLayerFilter.all, map: rawAll),
        (filter: HairLayerFilter.backOnly, map: rawBack),
        (filter: HairLayerFilter.frontOnly, map: rawFront),
      ]) {
        final raw = RawCellBuffer(cellW, cellH);
        final pre = OrthoPixelRasterizer.rasterizePose(
          model: model,
          pose: restPose,
          camera: camera,
          direction: dir,
          classifier: classifier,
          outBuffer: raw,
          quantizer: quantizer,
          hairFilter: entry.filter,
          hairSplitViewZ: 0.0,
        );
        entry.map[dir] = (raw: raw, anchors: pre);
      }
    }

    final lookup = quantizer.buildPalette(TownPalettes.buildBasePalette());
    final gridAll = <List<Uint8List>>[];
    final gridBack = <List<Uint8List>>[];
    final gridFront = <List<Uint8List>>[];
    final framesDefault = <BakeDirection, List<BakedFrameData>>{};
    final backFrames = <BakeDirection, BakedFrameData>{};
    final frontFrames = <BakeDirection, BakedFrameData>{};
    final anchorsJson = <String, dynamic>{};

    for (final dir in directions) {
      final cAll = OrthoPixelRasterizer.finalizeCell(
        raw: rawAll[dir]!.raw,
        lookup: lookup,
        preAnchors: rawAll[dir]!.anchors,
      );
      final cBack = OrthoPixelRasterizer.finalizeCell(
        raw: rawBack[dir]!.raw,
        lookup: lookup,
        preAnchors: rawBack[dir]!.anchors,
      );
      final cFront = OrthoPixelRasterizer.finalizeCell(
        raw: rawFront[dir]!.raw,
        lookup: lookup,
        preAnchors: rawFront[dir]!.anchors,
      );
      final fixedHeadRadius = sourceInnerRadius * camera.pixelsPerMeter;
      BakedFrameData withMountRadius(RasterizedCell c) => BakedFrameData(
        indices: c.indices,
        anchors: FrameAnchors(
          feet: c.anchors.feet,
          head: c.anchors.head,
          headRadiusPx: fixedHeadRadius,
          handLeft: c.anchors.handLeft,
          handRight: c.anchors.handRight,
          bbox2d: c.anchors.bbox2d,
        ),
      );

      final fAll = withMountRadius(cAll);
      framesDefault[dir] = [fAll];
      backFrames[dir] = withMountRadius(cBack);
      frontFrames[dir] = withMountRadius(cFront);
      gridAll.add([cAll.indices]);
      gridBack.add([cBack.indices]);
      gridFront.add([cFront.indices]);
      anchorsJson[dir.id] = [fAll.anchors.toJson()];
    }

    final fMain = File('$spritesDirPath/${item.id}.png')
      ..writeAsBytesSync(
        _assembleSpriteSheet(
          gridColsByRow: gridAll,
          cellWidth: cellW,
          cellHeight: cellH,
          paletteRgba: lookup.paletteRgba,
        ),
      );
    final fBack = File('$spritesDirPath/${item.id}_back.png')
      ..writeAsBytesSync(
        _assembleSpriteSheet(
          gridColsByRow: gridBack,
          cellWidth: cellW,
          cellHeight: cellH,
          paletteRgba: lookup.paletteRgba,
        ),
      );
    final fFront = File('$spritesDirPath/${item.id}_front.png')
      ..writeAsBytesSync(
        _assembleSpriteSheet(
          gridColsByRow: gridFront,
          cellWidth: cellW,
          cellHeight: cellH,
          paletteRgba: lookup.paletteRgba,
        ),
      );

    final adultScale = adultHeadRadius / sourceInnerRadius;
    final childScale = childHeadRadius / sourceInnerRadius;

    return _SingleAssetResult(
      id: item.id,
      baked: BakedAssetData(
        id: item.id,
        category: item.category,
        cellWidth: cellW,
        cellHeight: cellH,
        directions: directions,
        paletteRgba: lookup.paletteRgba,
        frames: {'default': framesDefault},
        hairBackFrames: backFrames,
        hairFrontFrames: frontFrames,
        sourceInnerRadius: sourceInnerRadius,
        adultHeadScale: adultScale,
        childHeadScale: childScale,
      ),
      manifestJson: {
        'category': item.category.id,
        'cellHeight': cellH,
        'cellWidth': cellW,
        'directions': directions.map((d) => d.id).toList(),
        'hairBackSheet': 'sprites/${item.id}_back.png',
        'hairFrontSheet': 'sprites/${item.id}_front.png',
        'headMount': {
          'adultHeadRadiusPx': double.parse(
            adultHeadRadiusPx.toStringAsFixed(2),
          ),
          'adultScale': double.parse(adultScale.toStringAsFixed(4)),
          'childHeadRadiusPx': double.parse(
            childHeadRadiusPx.toStringAsFixed(2),
          ),
          'childScale': double.parse(childScale.toStringAsFixed(4)),
          'sourceInnerRadius': double.parse(
            sourceInnerRadius.toStringAsFixed(4),
          ),
        },
        'paletteSlots': {
          'fixed': [22, 255],
          'hair': [6, 9],
          'outline': 1,
          'transparent': 0,
        },
        'poses': {
          'default': {
            'anchors': anchorsJson,
            'fps': 1,
            'frameCount': 1,
            'frameDurationMs': 1000,
            'loop': false,
            'startColumn': 0,
          },
        },
        'semiTransparentRule': semiRule,
        'sheet': 'sprites/${item.id}.png',
      },
      spritePaths: [fMain.path, fBack.path, fFront.path],
    );
  }

  // Accessories, props, animals, vehicles, exteriors.
  final restPose = evaluator.evaluateRest();
  final bbox = restPose.metrics.bbox3d;
  final isHeadAccessory =
      item.category == AssetCategory.accessory && isHeadAccessoryId(item.id);
  final sourceInnerRadius = _estimateSourceInnerRadius(item.id, bbox);
  final camera = isHeadAccessory
      ? OrthoCamera.forHeadMount(
          bbox: bbox,
          targetHeadRadiusPx: adultHeadRadiusPx,
          sourceInnerRadius: sourceInnerRadius,
          cellWidth: cellW,
          cellHeight: cellH,
        )
      : OrthoCamera.forStaticBounds(
          bbox: bbox,
          cellWidth: cellW,
          cellHeight: cellH,
        );
  final classifier = PixelClassifier(
    category: item.category,
    assetId: item.id,
    maxModelZ: math.max(0.05, bbox.max.z),
  );
  final quantizer = FixedPaletteQuantizer();

  final rawByDir =
      <BakeDirection, ({RawCellBuffer raw, FrameAnchors anchors})>{};
  for (final dir in directions) {
    final raw = RawCellBuffer(cellW, cellH);
    final pre = OrthoPixelRasterizer.rasterizePose(
      model: model,
      pose: restPose,
      camera: camera,
      direction: dir,
      classifier: classifier,
      outBuffer: raw,
      quantizer: quantizer,
    );
    rawByDir[dir] = (raw: raw, anchors: pre);
  }

  final lookup = quantizer.buildPalette(TownPalettes.buildBasePalette());
  final grid = <List<Uint8List>>[];
  final framesDefault = <BakeDirection, List<BakedFrameData>>{};
  final anchorsJson = <String, dynamic>{};

  for (final dir in directions) {
    final c = OrthoPixelRasterizer.finalizeCell(
      raw: rawByDir[dir]!.raw,
      lookup: lookup,
      preAnchors: rawByDir[dir]!.anchors,
    );
    final radiusPx = isHeadAccessory
        ? sourceInnerRadius * camera.pixelsPerMeter
        : c.anchors.headRadiusPx;
    final frameData = BakedFrameData(
      indices: c.indices,
      anchors: FrameAnchors(
        feet: c.anchors.feet,
        head: c.anchors.head,
        headRadiusPx: radiusPx,
        handLeft: c.anchors.handLeft,
        handRight: c.anchors.handRight,
        bbox2d: c.anchors.bbox2d,
      ),
    );
    framesDefault[dir] = [frameData];
    grid.add([c.indices]);
    anchorsJson[dir.id] = [frameData.anchors.toJson()];
  }

  final fSheet = File('$spritesDirPath/${item.id}.png')
    ..writeAsBytesSync(
      _assembleSpriteSheet(
        gridColsByRow: grid,
        cellWidth: cellW,
        cellHeight: cellH,
        paletteRgba: lookup.paletteRgba,
      ),
    );

  final adultScale = adultHeadRadius / sourceInnerRadius;
  final childScale = childHeadRadius / sourceInnerRadius;

  return _SingleAssetResult(
    id: item.id,
    baked: BakedAssetData(
      id: item.id,
      category: item.category,
      cellWidth: cellW,
      cellHeight: cellH,
      directions: directions,
      paletteRgba: lookup.paletteRgba,
      frames: {'default': framesDefault},
      sourceInnerRadius: sourceInnerRadius,
      adultHeadScale: adultScale,
      childHeadScale: childScale,
    ),
    manifestJson: {
      'category': item.category.id,
      'cellHeight': cellH,
      'cellWidth': cellW,
      'directions': directions.map((d) => d.id).toList(),
      if (isHeadAccessory)
        'headMount': {
          'adultHeadRadiusPx': double.parse(
            adultHeadRadiusPx.toStringAsFixed(2),
          ),
          'adultScale': double.parse(adultScale.toStringAsFixed(4)),
          'childHeadRadiusPx': double.parse(
            childHeadRadiusPx.toStringAsFixed(2),
          ),
          'childScale': double.parse(childScale.toStringAsFixed(4)),
          'sourceInnerRadius': double.parse(
            sourceInnerRadius.toStringAsFixed(4),
          ),
        },
      'paletteSlots': {
        'accent': [14, 17],
        'fixed': [22, 255],
        'glassesLens': [18, 19],
        'helmetVisor': [20, 21],
        'outline': 1,
        'transparent': 0,
      },
      'poses': {
        'default': {
          'anchors': anchorsJson,
          'fps': 1,
          'frameCount': 1,
          'frameDurationMs': 1000,
          'loop': false,
          'startColumn': 0,
        },
      },
      'semiTransparentRule': semiRule,
      'sheet': 'sprites/${item.id}.png',
    },
    spritePaths: [fSheet.path],
  );
}

BakeResult _finalizeCatalogOutput({
  required BakeConfig config,
  required List<_SingleAssetResult> results,
  required Stopwatch stopwatch,
}) {
  // Sort deterministically by asset id for stable manifest/spritePaths/contactSheets.
  final sorted = List<_SingleAssetResult>.from(results)
    ..sort((a, b) {
      final pa = a.baked.category == AssetCategory.body ? 0 : 1;
      final pb = b.baked.category == AssetCategory.body ? 0 : 1;
      if (pa != pb) return pa.compareTo(pb);
      return a.id.compareTo(b.id);
    });

  final bakedAssets = <BakedAssetData>[];
  final spritePaths = <String>[];
  final manifestAssets = <String, dynamic>{};

  for (final r in sorted) {
    bakedAssets.add(r.baked);
    spritePaths.addAll(r.spritePaths);
    manifestAssets[r.id] = r.manifestJson;
  }

  final manifestObj = _sortJsonKeys({
    'assets': manifestAssets,
    'assetCount': bakedAssets.length,
    'directions': config.directions.map((d) => d.id).toList(),
    'paletteIndexContract': {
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
    'version': 1,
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
    assetsBaked: bakedAssets.length,
    elapsedMs: stopwatch.elapsedMilliseconds,
    manifestPath: manifestFile.path,
    spritePaths: spritePaths,
    contactSheetPaths: contactSheetPaths,
    missingReportPath: missingPath,
  );
}

BakeResult bakeTownCatalog(BakeConfig config) {
  final sw = Stopwatch()..start();
  if (!config.inputDir.existsSync()) {
    throw FileSystemException(
      'Input directory does not exist',
      config.inputDir.path,
    );
  }

  final directions = _dedupeDirections(config.directions);
  final effectiveConfig = BakeConfig(
    inputDir: config.inputDir,
    outputDir: config.outputDir,
    contactSheets: config.contactSheets,
    auditMissing: config.auditMissing,
    cellSizeOverride: config.cellSizeOverride,
    directions: directions,
  );

  effectiveConfig.outputDir.createSync(recursive: true);
  final spritesDir = Directory('${effectiveConfig.outputDir.path}/sprites')
    ..createSync(recursive: true);

  final discovered = _discoverAssets(effectiveConfig.inputDir);
  final results = <_SingleAssetResult>[];

  var adultHeadRadius = 0.135;
  var adultHeadRadiusPx = 4.65;
  var childHeadRadius = 0.136;
  var childHeadRadiusPx = 6.35;
  var foundAdult = false;
  var foundChild = false;

  for (final item in discovered) {
    final res = _bakeSingleAsset(
      item: item,
      spritesDirPath: spritesDir.path,
      cellSizeOverride: effectiveConfig.cellSizeOverride,
      directions: directions,
      adultHeadRadius: adultHeadRadius,
      adultHeadRadiusPx: adultHeadRadiusPx,
      childHeadRadius: childHeadRadius,
      childHeadRadiusPx: childHeadRadiusPx,
    );
    results.add(res);
    if (res.bodyHeadRadius != null && res.bodyHeadRadiusPx != null) {
      if (res.isChildBody && !foundChild) {
        childHeadRadius = res.bodyHeadRadius!;
        childHeadRadiusPx = res.bodyHeadRadiusPx!;
        foundChild = true;
      } else if (!res.isChildBody && !foundAdult) {
        adultHeadRadius = res.bodyHeadRadius!;
        adultHeadRadiusPx = res.bodyHeadRadiusPx!;
        foundAdult = true;
      }
    }
  }

  return _finalizeCatalogOutput(
    config: effectiveConfig,
    results: results,
    stopwatch: sw,
  );
}

Future<_SingleAssetResult> _runBakeAssetInIsolate({
  required String id,
  required AssetCategory category,
  required String primaryPath,
  required String? walkPath,
  required String? runPath,
  required String spritesDirPath,
  required ({int width, int height})? cellSizeOverride,
  required List<BakeDirection> directions,
  required double adultHeadRadius,
  required double adultHeadRadiusPx,
  required double childHeadRadius,
  required double childHeadRadiusPx,
}) {
  return Isolate.run(
    () => _bakeSingleAsset(
      item: _DiscoveredAssetSpec(
        id: id,
        category: category,
        primaryPath: primaryPath,
        walkPath: walkPath,
        runPath: runPath,
      ),
      spritesDirPath: spritesDirPath,
      cellSizeOverride: cellSizeOverride,
      directions: directions,
      adultHeadRadius: adultHeadRadius,
      adultHeadRadiusPx: adultHeadRadiusPx,
      childHeadRadius: childHeadRadius,
      childHeadRadiusPx: childHeadRadiusPx,
    ),
  );
}

Future<List<_SingleAssetResult>> _runBatchInIsolates({
  required List<_DiscoveredAssetSpec> items,
  required int jobs,
  required String spritesDirPath,
  required ({int width, int height})? cellSizeOverride,
  required List<BakeDirection> directions,
  required double adultHeadRadius,
  required double adultHeadRadiusPx,
  required double childHeadRadius,
  required double childHeadRadiusPx,
}) async {
  if (items.isEmpty) return const [];
  if (jobs <= 1 || items.length == 1) {
    return [
      for (final item in items)
        _bakeSingleAsset(
          item: item,
          spritesDirPath: spritesDirPath,
          cellSizeOverride: cellSizeOverride,
          directions: directions,
          adultHeadRadius: adultHeadRadius,
          adultHeadRadiusPx: adultHeadRadiusPx,
          childHeadRadius: childHeadRadius,
          childHeadRadiusPx: childHeadRadiusPx,
        ),
    ];
  }

  final out = List<_SingleAssetResult?>.filled(items.length, null);
  var nextIndex = 0;

  Future<void> workerLoop() async {
    while (true) {
      final idx = nextIndex++;
      if (idx >= items.length) return;
      final item = items[idx];
      out[idx] = await _runBakeAssetInIsolate(
        id: item.id,
        category: item.category,
        primaryPath: item.primaryPath,
        walkPath: item.walkPath,
        runPath: item.runPath,
        spritesDirPath: spritesDirPath,
        cellSizeOverride: cellSizeOverride,
        directions: directions,
        adultHeadRadius: adultHeadRadius,
        adultHeadRadiusPx: adultHeadRadiusPx,
        childHeadRadius: childHeadRadius,
        childHeadRadiusPx: childHeadRadiusPx,
      );
    }
  }

  final workerCount = math.min(jobs, items.length);
  await Future.wait(List.generate(workerCount, (_) => workerLoop()));
  return out.cast<_SingleAssetResult>();
}

Future<BakeResult> bakeTownCatalogAsync(
  BakeConfig config, {
  int jobs = 1,
}) async {
  if (jobs <= 1) {
    return bakeTownCatalog(config);
  }
  final sw = Stopwatch()..start();
  if (!config.inputDir.existsSync()) {
    throw FileSystemException(
      'Input directory does not exist',
      config.inputDir.path,
    );
  }

  final directions = _dedupeDirections(config.directions);
  final effectiveConfig = BakeConfig(
    inputDir: config.inputDir,
    outputDir: config.outputDir,
    contactSheets: config.contactSheets,
    auditMissing: config.auditMissing,
    cellSizeOverride: config.cellSizeOverride,
    directions: directions,
  );

  effectiveConfig.outputDir.createSync(recursive: true);
  final spritesDir = Directory('${effectiveConfig.outputDir.path}/sprites')
    ..createSync(recursive: true);

  final discovered = _discoverAssets(effectiveConfig.inputDir);
  final bodies = discovered
      .where((a) => a.category == AssetCategory.body)
      .toList();
  final others = discovered
      .where((a) => a.category != AssetCategory.body)
      .toList();

  var adultHeadRadius = 0.135;
  var adultHeadRadiusPx = 4.65;
  var childHeadRadius = 0.136;
  var childHeadRadiusPx = 6.35;
  var foundAdult = false;
  var foundChild = false;

  final bodyResults = await _runBatchInIsolates(
    items: bodies,
    jobs: jobs,
    spritesDirPath: spritesDir.path,
    cellSizeOverride: effectiveConfig.cellSizeOverride,
    directions: directions,
    adultHeadRadius: adultHeadRadius,
    adultHeadRadiusPx: adultHeadRadiusPx,
    childHeadRadius: childHeadRadius,
    childHeadRadiusPx: childHeadRadiusPx,
  );

  for (final res in bodyResults) {
    if (res.bodyHeadRadius != null && res.bodyHeadRadiusPx != null) {
      if (res.isChildBody && !foundChild) {
        childHeadRadius = res.bodyHeadRadius!;
        childHeadRadiusPx = res.bodyHeadRadiusPx!;
        foundChild = true;
      } else if (!res.isChildBody && !foundAdult) {
        adultHeadRadius = res.bodyHeadRadius!;
        adultHeadRadiusPx = res.bodyHeadRadiusPx!;
        foundAdult = true;
      }
    }
  }

  final otherResults = await _runBatchInIsolates(
    items: others,
    jobs: jobs,
    spritesDirPath: spritesDir.path,
    cellSizeOverride: effectiveConfig.cellSizeOverride,
    directions: directions,
    adultHeadRadius: adultHeadRadius,
    adultHeadRadiusPx: adultHeadRadiusPx,
    childHeadRadius: childHeadRadius,
    childHeadRadiusPx: childHeadRadiusPx,
  );

  return _finalizeCatalogOutput(
    config: effectiveConfig,
    results: [...bodyResults, ...otherResults],
    stopwatch: sw,
  );
}

void _printUsage() {
  stdout.writeln('''
Pure-Dart Meshy GLB-to-Pixel Sprite Baker

Usage:
  dart run tool/bake_town_sprites.dart --input <dir> --output <dir> [options]

Options:
  --input <dir>         Input directory scanned recursively for .glb files
  --output <dir>        Output directory for sprites/, manifest.json, and reports
  --contact-sheets      Generate visual verification contact sheets in contact_sheets/
  --audit-missing       Write missing_assets_report.json (0 credits spent)
  --cell-size <WxH>     Override default cell size (e.g. 48x64)
  --directions <csv>    Comma-separated directions (default: front,right,back,left)
  --jobs <n>            Parallel worker isolates (default: min(4, CPU cores))
  -h, --help            Show this help message
''');
}

Future<void> main(List<String> args) async {
  String? inputPath;
  String? outputPath;
  var contactSheets = false;
  var auditMissing = false;
  var jobs = math.min(4, math.max(1, Platform.numberOfProcessors));
  ({int width, int height})? cellOverride;
  var directions = const [
    BakeDirection.front,
    BakeDirection.right,
    BakeDirection.back,
    BakeDirection.left,
  ];

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '-h':
      case '--help':
        _printUsage();
        return;
      case '--input':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --input requires a directory path.');
          exit(2);
        }
        inputPath = args[++i];
      case '--output':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --output requires a directory path.');
          exit(2);
        }
        outputPath = args[++i];
      case '--contact-sheets':
        contactSheets = true;
      case '--audit-missing':
        auditMissing = true;
      case '--jobs':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --jobs requires a positive integer.');
          exit(2);
        }
        final parsedJobs = int.tryParse(args[++i]);
        if (parsedJobs == null || parsedJobs <= 0) {
          stderr.writeln('Error: --jobs must be a positive integer.');
          exit(2);
        }
        jobs = parsedJobs;
      case '--cell-size':
        if (i + 1 >= args.length) {
          stderr.writeln('Error: --cell-size requires WxH.');
          exit(2);
        }
        final parts = args[++i].toLowerCase().split('x');
        if (parts.length != 2) {
          stderr.writeln('Error: --cell-size must be WxH (e.g. 48x64).');
          exit(2);
        }
        final w = int.tryParse(parts[0]);
        final h = int.tryParse(parts[1]);
        if (w == null || h == null || w <= 0 || h <= 0) {
          stderr.writeln('Error: invalid --cell-size dimensions.');
          exit(2);
        }
        cellOverride = (width: w, height: h);
      case '--directions':
        if (i + 1 >= args.length) {
          stderr.writeln(
            'Error: --directions requires a comma-separated list.',
          );
          exit(2);
        }
        directions = _dedupeDirections(
          args[++i]
              .split(',')
              .where((s) => s.trim().isNotEmpty)
              .map(BakeDirection.parse)
              .toList(),
        );
        if (directions.isEmpty) {
          stderr.writeln('Error: --directions cannot be empty.');
          exit(2);
        }
      default:
        stderr.writeln('Error: unknown argument "$arg".');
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

  final result = await bakeTownCatalogAsync(
    BakeConfig(
      inputDir: Directory(inputPath),
      outputDir: Directory(outputPath),
      contactSheets: contactSheets,
      auditMissing: auditMissing,
      cellSizeOverride: cellOverride,
      directions: directions,
    ),
    jobs: jobs,
  );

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
