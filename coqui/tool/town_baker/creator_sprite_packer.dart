// Packs the baked character sheets (bodies, hairs, gear) into the Character
// Creator bundle: `creator_manifest.json` + `creator_sprites.bin`, the two
// files `feature_town` loads with `CreatorSpritePack`. Angled bakes go into
// the separate `creator_angled_manifest.json` + `creator_angled_sprites.bin`.
//
// Pure Dart (dart: libraries only). Reuses the PNG reader and the RLE encoder
// of the world sprite packer.
//
// The bundle is a plain cut of the baked sheets: each cell is stored as
// RLE `[count 1..255, index]` pairs, in the file order bodies (idle, then walk;
// each pose by manifest direction, then frames), hairs (per
// direction: back, then front) and gear (per direction). The palette of an
// asset is the PNG palette (PLTE + tRNS) as 0xAABBGGRR, `max(22, highest index
// used + 1)` entries long.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'png_codec.dart';
import 'rasterizer.dart' show BakeDirection, OrthoCamera;
import 'smooth_pack.dart';
import 'world_sprite_packer.dart';

/// The default pack's directions, in cell order.
const creatorDirections = ['front', 'right', 'back', 'left'];

/// The poses a body carries in the bundle, in file order.
const creatorPoses = ['idle', 'walk'];
const _smoothCreatorPoses = [...creatorPoses, 'run'];

/// The catalog, in the order of the shipped manifest, then the new assets.
const creatorBodyIds = [
  'body_child',
  'body_kid_overalls',
  'body_kid_dress',
  'body_kid_hoodie',
  'body_casual_tee',
  'body_casual_skirt',
  'body_cardigan',
  'body_hoodie',
  'body_work_shirt',
  'body_apron',
  'body_toddler',
  'body_coat_medical',
  'body_formal_suit',
  'body_formal_dress',
];
const creatorHairIds = [
  'hair_short_messy',
  'hair_side_part',
  'hair_fade',
  'hair_curly_afro',
  'hair_bob',
  'hair_wavy_mid',
  'hair_long_straight',
  'hair_bun',
  'hair_braids',
  'hair_ponytail',
];
const creatorGearIds = [
  'acc_glasses_round',
  'acc_cap',
  'acc_backpack',
  'acc_mustache',
  'acc_beard_short',
  'acc_glasses_rect',
  'acc_sunglasses',
  'acc_sunhat',
  'acc_beanie',
  'acc_tote_bag',
  'acc_briefcase',
];

/// Face gear has no head mount in the bake. It is drawn like head gear, but
/// takes the hair colour and is placed by the numbers below.
class FaceGear {
  const FaceGear(this.widthInRadii, this.down, this.side);

  /// The sprite's front width, in head radii.
  final double widthInRadii;

  /// How far below the head anchor the sprite's centre sits, in head radii.
  final double down;

  /// How far to the side the sprite's centre sits (right, left), in head radii.
  final double side;
}

const faceGear = {
  'acc_mustache': FaceGear(1.5, 0.5, 0.8),
  'acc_beard_short': FaceGear(1.9, 0.5, 0.2),
};

/// A hat sits on the head anchor with no extra offset, so its anchors carry the
/// look: the baked head radius is divided by [scale] (the app then draws the
/// hat [scale] times bigger than a plain head gear) and the source point moves
/// down by [up] pixels of an adult head (radius [_adultHead]) so the hat rides
/// that far up. The shift grows with the head, so a kid's hat rides higher.
class HatGear {
  const HatGear(this.scale, this.up);
  final double scale;
  final double up;
}

const hatGear = {
  'acc_sunhat': HatGear(1.45, 4),
  'acc_beanie': HatGear(1.05, 4.5),
};

/// Hand gear hangs from the right hand of the body (`handX`, `handY` of a body
/// cell). The value is the head radius in its anchors: an adult head radius of
/// 4.81 divided by the wanted scale (0.25 for the tote, 0.22 for the briefcase).
/// The grip point is the middle of the bag's box, two pixels below its top.
const handGear = {'acc_tote_bag': 19.24, 'acc_briefcase': 21.86};

/// The hair ponytail is drawn smaller and higher from the side and the back,
/// and has no back layer in the front view (the tail hides behind the head).
const _ponytailScale = 0.85;
const _ponytailRaise = 0.15;

/// The head radius of the adult bake, the base of the hat shifts above.
const _adultHead = 4.81;

/// The palette slots of the accent colours (gear) and of the hair colour.
const _accentSlot = 14;
const _hairSlot = 6;
const _slotCount = 4;

const _legacyCellSize = (width: 48, height: 64);
const _minPalette = 22;

class CreatorPackError implements Exception {
  CreatorPackError(this.message);
  final String message;
  @override
  String toString() => message;
}

class CreatorPack {
  CreatorPack(this.manifestJson, this.bin, {this.cellSize = _legacyCellSize});

  /// The manifest, compact JSON with no trailing newline.
  final String manifestJson;
  final Uint8List bin;
  final ({int width, int height}) cellSize;
}

typedef _CreatorCell = ({Uint8List? indices, SmoothPngCell? png});

class _Source {
  _Source(this.dir, this.entry);
  final Directory dir;
  final Map<String, dynamic> entry;
}

/// True when [out] or one of its parents holds a `pubspec.yaml`.
bool outputInsidePackage(Directory out) {
  var dir = out.absolute;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) return true;
    final parent = dir.parent;
    if (parent.path == dir.path) return false;
    dir = parent;
  }
}

/// Packs the catalog from [inputs] (baked folders; a later folder wins per
/// asset). Ids in [exclude] are left out. A `_rigged` suffix on a baked id is
/// ignored. Set [angled] to pack the eight yaws baked at 30° pitch.
/// For [smooth] packs, [poses] selects body poses in idle, walk, run order.
CreatorPack packCreatorSprites(
  List<Directory> inputs, {
  Set<String> exclude = const {},
  bool angled = false,
  bool smooth = false,
  Set<String>? poses,
}) {
  try {
    return _packCreatorSprites(
      inputs,
      exclude: exclude,
      angled: angled,
      smooth: smooth,
      poses: poses,
    );
  } on FormatException catch (error) {
    throw CreatorPackError(error.message);
  }
}

CreatorPack _packCreatorSprites(
  List<Directory> inputs, {
  required Set<String> exclude,
  required bool angled,
  required bool smooth,
  required Set<String>? poses,
}) {
  if (smooth && !angled) {
    throw CreatorPackError('--smooth requires --angled');
  }
  if (poses != null) {
    if (!smooth) throw CreatorPackError('--poses requires --smooth');
    if (poses.isEmpty || !poses.every(_smoothCreatorPoses.contains)) {
      throw CreatorPackError('--poses must select from idle,walk,run');
    }
  }
  final bodyPoses = smooth
      ? _smoothCreatorPoses.where((pose) => poses?.contains(pose) ?? true)
      : creatorPoses;
  final directions = angled
      ? [for (final yaw in BakeDirection.eightYaws) yaw.id]
      : creatorDirections;
  final sources = <String, _Source>{};
  for (final dir in inputs) {
    final file = File('${dir.path}/manifest.json');
    if (!file.existsSync()) {
      throw CreatorPackError('no manifest.json in ${dir.path}');
    }
    final root = jsonDecode(file.readAsStringSync());
    if (root is! Map<String, dynamic> ||
        root['assets'] is! Map<String, dynamic>) {
      throw CreatorPackError('invalid assets manifest in ${dir.path}');
    }
    checkBakeEncoding(root, smooth);
    final assets = root['assets'] as Map<String, dynamic>;
    for (final e in assets.entries) {
      final id = e.key.replaceFirst(RegExp(r'_rigged$'), '');
      final entry = e.value;
      if (entry is! Map<String, dynamic>) {
        throw CreatorPackError('invalid bake entry for $id in ${dir.path}');
      }
      sources[id] = _Source(dir, entry);
    }
  }

  DecodedPng? sheet(_Source s, String id, String key) {
    if (smooth) return null;
    final rel = s.entry[key];
    if (rel is! String) throw CreatorPackError('$id has no "$key" in its bake');
    final file = File('${s.dir.path}/$rel');
    if (!file.existsSync()) {
      throw CreatorPackError('missing sheet ${file.path}');
    }
    final decoded = decodePng(file.readAsBytesSync());
    if (decoded.indices == null || decoded.paletteRgba == null) {
      throw CreatorPackError('${file.path} is not an indexed PNG');
    }
    return decoded;
  }

  _Source need(String id) =>
      sources[id] ?? (throw CreatorPackError('missing asset $id'));

  final smoothAssets = <String, SmoothBakeAsset>{};
  ({int width, int height})? sharedSize;
  String? sizeSourceId;
  for (final id in [...creatorBodyIds, ...creatorHairIds, ...creatorGearIds]) {
    if (exclude.contains(id)) continue;
    final s = need(id);
    final w = s.entry['cellWidth'];
    final h = s.entry['cellHeight'];
    if (w is! int || h is! int || w <= 0 || h <= 0) {
      throw CreatorPackError(
        '$id in ${s.dir.path} must have positive integer cell dimensions, '
        'got ${w}x$h',
      );
    }
    final size = (width: w, height: h);
    sharedSize ??= size;
    sizeSourceId ??= id;
    if (size != sharedSize) {
      throw CreatorPackError(
        '$id is baked at ${w}x$h, '
        'the creator bundle needs ${sharedSize.width}x${sharedSize.height} '
        'to match $sizeSourceId',
      );
    }
    if (smooth) {
      final category = id.startsWith('body_')
          ? 'body'
          : (id.startsWith('hair_') ? 'hair' : 'accessory');
      smoothAssets[id] = SmoothBakeAsset(
        s.dir,
        id,
        s.entry,
        views: BakeDirection.eightYaws,
        category: category,
        hasMask: true,
        hasHairLayers: category == 'hair',
      );
      if (category != 'body' &&
          smoothAssets[id]!.needPose('default').frameCount != 1) {
        throw CreatorPackError('$id must have one default frame per row');
      }
      continue;
    }
    final pitch = s.entry['cameraPitchDegrees'];
    if (angled && pitch != OrthoCamera.pitchDegrees) {
      throw CreatorPackError(
        '$id in ${s.dir.path} has cameraPitchDegrees ${pitch ?? 'missing'}. '
        'Expected ${OrthoCamera.pitchDegrees} for --angled. '
        'Bake with --angled-characters.',
      );
    }
    final bakedDirections = s.entry['directions'];
    for (final d in directions) {
      if (bakedDirections is! List || !bakedDirections.contains(d)) {
        throw CreatorPackError('$id has no direction $d');
      }
    }
  }

  // An entirely excluded catalog keeps the original empty bundle dimensions.
  final cellSize = sharedSize ?? _legacyCellSize;
  final (width: cellWidth, height: cellHeight) = cellSize;
  final cellPixels = cellWidth * cellHeight;
  final bin = BytesBuilder(copy: false);
  final smoothBin = smooth ? SmoothPackWriter(bin) : null;
  var maxIndex = 0; // the highest palette index of the asset being packed

  Map<String, Object?> put(
    _CreatorCell source, {
    bool blank = false,
    bool face = false,
  }) {
    if (source.png case final png?) {
      return smoothBin!.append(png, blank: blank, face: face);
    }
    final orig = source.indices;
    final cell = blank
        ? Uint8List(cellPixels)
        : face
        ? Uint8List.fromList([
            for (final v in orig!)
              v >= _accentSlot && v < _accentSlot + _slotCount
                  ? v - _accentSlot + _hairSlot
                  : v,
          ])
        : orig!;
    for (final v in cell) {
      if (v > maxIndex) maxIndex = v;
    }
    final rle = encodeIndexedRle(cell);
    final out = {'offset': bin.length, 'length': rle.length};
    bin.add(rle);
    return out;
  }

  // The cell of direction [d] at column [col]. The row comes from the asset's
  // own `directions` list, not from an assumed order.
  _CreatorCell cellOf(
    _Source s,
    String id,
    DecodedPng? sheet,
    int col,
    String d, {
    String pose = 'default',
    int frame = 0,
    String layer = 'main',
  }) {
    if (smoothAssets[id] case final v2?) {
      return (indices: null, png: v2.cell(pose, d, frame, layer: layer));
    }
    final p = sheet!;
    final row = (s.entry['directions'] as List).indexOf(d);
    if ((col + 1) * cellWidth > p.width || (row + 1) * cellHeight > p.height) {
      throw CreatorPackError(
        '$id: the ${p.width}x${p.height} sheet is too small for the cell of '
        '$d at column $col',
      );
    }
    final out = Uint8List(cellPixels);
    for (var y = 0; y < cellHeight; y++) {
      final from = (row * cellHeight + y) * p.width + col * cellWidth;
      out.setRange(y * cellWidth, (y + 1) * cellWidth, p.indices!, from);
    }
    return (indices: out, png: null);
  }

  List<int> palette(DecodedPng p) {
    final length = maxIndex + 1 < _minPalette ? _minPalette : maxIndex + 1;
    return [
      for (var i = 0; i < length; i++)
        i < p.paletteRgba!.length ? argbToAbgr(p.paletteRgba![i]) : 0,
    ];
  }

  Map<String, Object?> anchor(Map a) {
    final head = a['head'] as Map;
    return {
      'headX': head['x'],
      'headY': head['y'],
      'headRadiusPx': a['headRadiusPx'],
    };
  }

  // Where the right hand is in a body frame, for gear that hangs from it.
  Map<String, Object?> hand(Map a, String id) {
    final h = a['handRight'];
    if (h is! Map) throw CreatorPackError('$id has no handRight anchor');
    return {'handX': h['x'], 'handY': h['y']};
  }

  double round2(double v) => (v * 100).round() / 100;

  Map<String, dynamic> anchorsOf(_Source s, String pose, String dir) =>
      ((s.entry['poses'] as Map)[pose] as Map)['anchors'][dir].first
          .cast<String, dynamic>();

  Map<String, Object?> body(String id) {
    final s = need(id);
    final p = sheet(s, id, 'sheet');
    maxIndex = 0;
    final poses = <String, Object?>{};
    for (final pose in bodyPoses) {
      final v2 = smoothAssets[id]?.needPose(pose);
      final q = (s.entry['poses'] as Map)[pose] as Map?;
      if (q == null) throw CreatorPackError('$id has no pose $pose');
      final byDir = <String, Object?>{
        'fps': q['fps'],
        if (v2 != null) ...{
          'frameCount': v2.frameCount,
          'frameDurationMs': v2.frameDurationMs,
          'loop': v2.loop,
        },
      };
      for (final d in directions) {
        final anchors = (q['anchors'] as Map)[d] as List;
        byDir[d] = [
          for (var f = 0; f < (q['frameCount'] as int); f++)
            {
              ...put(
                cellOf(
                  s,
                  id,
                  p,
                  (q['startColumn'] as int) + f,
                  d,
                  pose: pose,
                  frame: f,
                ),
              ),
              ...anchor((anchors[f] as Map).cast<String, dynamic>()),
              ...hand((anchors[f] as Map).cast<String, dynamic>(), id),
              if (smooth) 'anchors': anchors[f],
            },
        ];
      }
      poses[pose] = byDir;
    }
    return {if (!smooth) 'palette': palette(p!), 'poses': poses};
  }

  Map<String, Object?> hair(String id) {
    final s = need(id);
    final back = sheet(s, id, 'hairBackSheet');
    final front = sheet(s, id, 'hairFrontSheet');
    maxIndex = 0;
    final dirs = <String, Object?>{};
    final ponytail = id == 'hair_ponytail';
    for (final d in directions) {
      final a = anchor(anchorsOf(s, 'default', d));
      // Ease the correction halfway in at the two yaws next to the front.
      if (ponytail && d != 'front') {
        final frontDiagonal = d == 'front_right' || d == 'front_left';
        final scale = frontDiagonal ? (1 + _ponytailScale) / 2 : _ponytailScale;
        final raise = frontDiagonal ? _ponytailRaise / 2 : _ponytailRaise;
        final radius = round2((a['headRadiusPx'] as num) / scale);
        a['headRadiusPx'] = radius;
        a['headY'] = round2((a['headY'] as num) + raise * radius);
      }
      final hideBack = ponytail && d == 'front';
      // The angled pack requires the row even where the tail is hidden.
      final backCell = !hideBack || angled
          ? cellOf(s, id, back, 0, d, layer: 'back')
          : (indices: null, png: null);
      dirs[d] = {
        'back': put(backCell, blank: hideBack),
        'front': put(cellOf(s, id, front, 0, d, layer: 'front')),
        ...a,
      };
    }
    return {
      if (!smooth) 'palette': palette(front!),
      if (smooth && s.entry.containsKey('headMount'))
        'headMount': s.entry['headMount'],
      'directions': dirs,
    };
  }

  Map<String, Object?> gear(String id) {
    final s = need(id);
    final p = sheet(s, id, 'sheet');
    maxIndex = 0;
    final face = faceGear[id];
    final dirs = <String, Object?>{};
    if (face == null) {
      final hat = hatGear[id];
      final handRadius = handGear[id];
      final heightScale = cellHeight / _legacyCellSize.height;
      final radiusScale = math.min(
        cellWidth / _legacyCellSize.width,
        heightScale,
      );
      // Keep the grip offset integral at the legacy height for identical JSON.
      final num gripDepth = heightScale == 1 ? 2 : 2 * heightScale;
      for (final d in directions) {
        final baked = anchorsOf(s, 'default', d);
        final a = anchor(baked);
        if (hat != null) {
          final radius = round2((a['headRadiusPx'] as num) / hat.scale);
          a['headRadiusPx'] = radius;
          a['headY'] = round2(
            (a['headY'] as num) + hat.up / _adultHead * radius,
          );
        } else if (handRadius != null) {
          final box = (baked['bbox2d'] as Map).cast<String, num>();
          a['headX'] = box['x']! + box['width']! / 2 - 0.5;
          a['headY'] = box['y']! + gripDepth;
          a['headRadiusPx'] = round2(handRadius * radiusScale);
        }
        dirs[d] = {...put(cellOf(s, id, p, 0, d)), ...a};
      }
      return {
        'mount': id == 'acc_backpack'
            ? 'backpack'
            : hat != null
            ? 'hat'
            : handRadius != null
            ? 'hand'
            : 'head',
        if (!smooth) 'palette': palette(p!),
        if (smooth && s.entry.containsKey('headMount'))
          'headMount': s.entry['headMount'],
        'directions': dirs,
      };
    }

    // Face gear: the accent slots become the hair slots (cells and palette),
    // the back cell is empty, and the anchors place it on the face.
    // Box (x, y, width, height) of the visible pixels of a cell.
    List<int>? box(_CreatorCell source) {
      if (source.png case final png?) {
        final visible = png.visible;
        if (visible.count == 0) return null;
        final r = visible.rect;
        return [r.x, r.y, r.width, r.height];
      }
      final cell = source.indices!;
      var x0 = cellWidth, y0 = cellHeight, x1 = -1, y1 = -1;
      for (var i = 0; i < cell.length; i++) {
        if (cell[i] == 0) continue;
        final x = i % cellWidth, y = i ~/ cellWidth;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
      return x1 < 0 ? null : [x0, y0, x1 - x0 + 1, y1 - y0 + 1];
    }

    final frontCell = cellOf(s, id, p, 0, directions.first);
    final frontBox = box(frontCell);
    if (frontBox == null) throw CreatorPackError('$id has an empty front cell');
    final radius = frontBox[2] / face.widthInRadii;
    for (var r = 0; r < directions.length; r++) {
      final d = directions[r];
      final cell = r == 0 ? frontCell : cellOf(s, id, p, 0, d);
      final b = box(cell) ?? frontBox; // the back cell is blanked below
      final side = switch (d) {
        'right' => face.side,
        'left' => -face.side,
        'front_right' || 'back_right' => face.side * math.sqrt1_2,
        'front_left' || 'back_left' => -face.side * math.sqrt1_2,
        _ => 0.0,
      };
      final cx = b[0] + b[2] / 2 - 0.5;
      final cy = b[1] + b[3] / 2 - 0.5;
      dirs[d] = {
        ...put(cell, blank: d == 'back', face: true),
        'headX': round2(cx - side * radius),
        'headY': round2(cy - face.down * radius),
        'headRadiusPx': round2(radius),
      };
    }
    if (smooth) return {'mount': 'face', 'directions': dirs};
    final pal = palette(p!);
    for (var i = 0; i < _slotCount; i++) {
      pal[_hairSlot + i] = pal[_accentSlot + i];
    }
    return {'mount': 'face', 'palette': pal, 'directions': dirs};
  }

  Map<String, Object?> group(
    List<String> ids,
    Map<String, Object?> Function(String) make,
  ) => {
    for (final id in ids)
      if (!exclude.contains(id)) id: make(id),
  };

  // The order of writing is the order of the file: bodies, hairs, gear.
  final bodies = group(creatorBodyIds, body);
  final hairs = group(creatorHairIds, hair);
  final gears = group(creatorGearIds, gear);
  final manifest = <String, Object?>{
    'version': smooth ? 2 : 1,
    if (smooth) ...{
      'encoding': smoothPngEncoding,
      'maskEncoding': smoothMaskEncoding,
    },
    'cellWidth': cellWidth,
    'cellHeight': cellHeight,
    'directions': directions,
    if (angled) 'cameraPitchDegrees': OrthoCamera.pitchDegrees,
    'bodies': bodies,
    'hairs': hairs,
    'gears': gears,
  };
  return CreatorPack(jsonEncode(manifest), bin.takeBytes(), cellSize: cellSize);
}
