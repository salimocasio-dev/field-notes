// Tests for tool/pack_town_creator_sprites.dart and
// tool/town_baker/creator_sprite_packer.dart, on small made-up baked folders.
//
// Run at coqui/:  dart test tool/test

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../pack_town_creator_sprites.dart';
import '../town_baker/png_codec.dart';
import '../town_baker/world_sprite_packer.dart';

const _dirs = ['front', 'right', 'back', 'left'];
const _legacySize = (width: 48, height: 64);
const _angledDirs = [
  'front',
  'front_right',
  'right',
  'back_right',
  'back',
  'back_left',
  'left',
  'front_left',
];

Map<String, Object?> _anchors(
  List<String> directions,
  double x,
  double y,
  double r, [
  int frames = 1,
  bool hands = false,
  Map<String, int>? bbox,
]) {
  double offset(int i) => directions.length == 8 ? i / 2 : 0;
  return {
    for (final (i, d) in directions.indexed)
      d: [
        for (var f = 0; f < frames; f++)
          {
            'head': {'x': x + offset(i), 'y': y},
            'headRadiusPx': r,
            if (hands)
              'handRight': {'x': 30.0 + f + offset(i), 'y': 40.0 + f / 2},
            'bbox2d': ?bbox,
          },
      ],
  };
}

/// The ids the first three bundles carried, in order, and the ones added since.
const _oldBodies = [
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
];
const _newIds = {
  'body_coat_medical',
  'body_formal_suit',
  'body_formal_dress',
  'hair_ponytail',
  'acc_glasses_rect',
  'acc_sunglasses',
  'acc_sunhat',
  'acc_beanie',
  'acc_tote_bag',
  'acc_briefcase',
};

/// A PNG of [cols] x [rows] cells where [fill] gives the index of a cell.
void _sheet(
  File file,
  int cols,
  int rows,
  int Function(int col, int row) fill, {
  ({int width, int height}) size = _legacySize,
  void Function(Uint8List px, int width)? paint,
}) {
  final (width: cellWidth, height: cellHeight) = size;
  final w = cols * cellWidth;
  final px = Uint8List(w * rows * cellHeight);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      for (var y = 0; y < cellHeight; y++) {
        final start = (r * cellHeight + y) * w + c * cellWidth;
        px.fillRange(start, start + cellWidth, fill(c, r));
      }
    }
  }
  paint?.call(px, w);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(
    encodeIndexedPng(w, rows * cellHeight, px, [
      for (var i = 0; i < 64; i++) rgba(i, 0, 255 - i, i == 0 ? 0 : 255),
    ]),
  );
}

/// Index 14..17 pixels in a box of a face-gear row.
void _faceBox(
  Uint8List px,
  int w,
  int yOffset,
  int x0,
  int y0,
  int bw,
  int bh,
) {
  for (var y = y0; y < y0 + bh; y++) {
    for (var x = x0; x < x0 + bw; x++) {
      px[(yOffset + y) * w + x] = 14;
    }
  }
  px[(yOffset + y0) * w + x0] = 15; // a second accent slot
}

/// Writes a baked folder with the whole catalog. [suffix] is added to ids.
/// [order] orders the rows of each sheet unless overridden by [assetOrders].
/// Each [angled] asset has eight directions and a pitch of 30 unless
/// overridden by [assetPitches].
/// [size] sets the sheet cell size. [cellSize] overrides an asset's declared
/// dimensions, [dropDirection] takes a direction
/// out of an asset's `directions`, [shortRows] gives a sheet fewer rows and
/// [shortCols] a body sheet fewer columns.
Directory _baked({
  String suffix = '',
  int base = 2,
  Set<String> skip = const {},
  int tallIndex = 0,
  bool angled = false,
  List<String>? order,
  Map<String, List<String>> assetOrders = const {},
  Map<String, int?> assetPitches = const {},
  ({int width, int height}) size = _legacySize,
  Map<String, List<int>> cellSize = const {},
  Map<String, String> dropDirection = const {},
  Map<String, int> shortRows = const {},
  Map<String, int> shortCols = const {},
}) {
  final dir = Directory.systemTemp.createTempSync('creator_baked_');
  final assets = <String, Object?>{};
  final directions = angled ? _angledDirs : _dirs;
  List<String> rowsFor(String id) => assetOrders[id] ?? order ?? directions;
  int canon(String d) => directions.indexOf(d);
  void add(String id, Map<String, Object?> entry) {
    final dimensions = cellSize[id] ?? [size.width, size.height];
    final pitch = assetPitches.containsKey(id)
        ? assetPitches[id]
        : angled
        ? 30
        : null;
    assets['$id$suffix'] = {
      'cellWidth': dimensions[0],
      'cellHeight': dimensions[1],
      'directions': [
        for (final d in rowsFor(id))
          if (dropDirection[id] != d) d,
      ],
      'cameraPitchDegrees': ?pitch,
      ...entry,
    };
  }

  for (final id in creatorBodyIds) {
    if (skip.contains(id)) continue;
    final rows = rowsFor(id);
    _sheet(
      File('${dir.path}/sprites/$id$suffix.png'),
      shortCols[id] ?? 4,
      shortRows[id] ?? rows.length,
      (c, r) => base + c + 4 * canon(rows[r]),
      size: size,
      paint: id == 'body_toddler' && tallIndex > 0
          ? (px, w) => px[0] = tallIndex
          : null,
    );
    add(id, {
      'sheet': 'sprites/$id$suffix.png',
      'poses': {
        'idle': {
          'fps': 4,
          'frameCount': 2,
          'startColumn': 0,
          'anchors': _anchors(directions, 24.5, 14.25, 9.5, 2, true),
        },
        'walk': {
          'fps': 10,
          'frameCount': 2,
          'startColumn': 2,
          'anchors': _anchors(directions, 24.5, 14.25, 9.5, 2, true),
        },
      },
    });
  }
  for (final id in creatorHairIds) {
    if (skip.contains(id)) continue;
    final rows = rowsFor(id);
    _sheet(
      File('${dir.path}/sprites/${id}_back.png'),
      1,
      shortRows[id] ?? rows.length,
      (c, r) => 2 + canon(rows[r]),
      size: size,
    );
    _sheet(
      File('${dir.path}/sprites/${id}_front.png'),
      1,
      shortRows[id] ?? rows.length,
      (c, r) => 6 + canon(rows[r]),
      size: size,
    );
    add(id, {
      'hairBackSheet': 'sprites/${id}_back.png',
      'hairFrontSheet': 'sprites/${id}_front.png',
      'poses': {
        'default': {'anchors': _anchors(directions, 24.0, 30.5, 4.75)},
      },
    });
  }
  for (final id in creatorGearIds) {
    if (skip.contains(id)) continue;
    final rows = rowsFor(id);
    _sheet(
      File('${dir.path}/sprites/$id$suffix.png'),
      1,
      shortRows[id] ?? rows.length,
      (c, r) => 0,
      size: size,
      paint: (px, w) {
        final rowCount = px.length ~/ (w * size.height);
        for (var r = 0; r < rowCount; r++) {
          final d = rows[r];
          if (faceGear.containsKey(id)) {
            final (x, y, bw, bh) = switch (d) {
              'front' || 'back' => (10, 30, 20, 10),
              'front_right' => (18, 31, 12, 8),
              'back_right' => (20, 32, 6, 6),
              'back_left' => (17, 29, 8, 6),
              'front_left' => (12, 30, 12, 8),
              _ => (20, 30, 8, 8),
            };
            _faceBox(
              px,
              w,
              r * size.height,
              x + size.width - _legacySize.width,
              y + size.height - _legacySize.height,
              bw,
              bh,
            );
          } else {
            px[(r * size.height + 5) * w + 5] = 2 + canon(d);
          }
        }
      },
    );
    add(id, {
      'sheet': 'sprites/$id$suffix.png',
      'poses': {
        'default': {
          'anchors': _anchors(
            directions,
            24.0,
            30.0,
            4.5,
            1,
            false,
            handGear.containsKey(id)
                ? {'x': 10, 'y': 20, 'width': 15, 'height': 10}
                : null,
          ),
        },
      },
    });
  }
  File('${dir.path}/manifest.json').writeAsStringSync(
    jsonEncode({'assetCount': assets.length, 'assets': assets}),
  );
  return dir;
}

List<int> _cell(CreatorPack pack, Map<String, dynamic> c) => decodeIndexedRle(
  pack.bin,
  c['offset'] as int,
  c['length'] as int,
  pack.cellSize.width * pack.cellSize.height,
);

Map<String, dynamic> _json(CreatorPack p) =>
    jsonDecode(p.manifestJson) as Map<String, dynamic>;

void main() {
  final temps = <Directory>[];
  Directory baked({
    String suffix = '',
    int base = 2,
    Set<String> skip = const {},
    int tallIndex = 0,
    bool angled = false,
    List<String>? order,
    Map<String, List<String>> assetOrders = const {},
    Map<String, int?> assetPitches = const {},
    ({int width, int height}) size = _legacySize,
    Map<String, List<int>> cellSize = const {},
    Map<String, String> dropDirection = const {},
    Map<String, int> shortRows = const {},
    Map<String, int> shortCols = const {},
  }) {
    final d = _baked(
      suffix: suffix,
      base: base,
      skip: skip,
      tallIndex: tallIndex,
      angled: angled,
      order: order,
      assetOrders: assetOrders,
      assetPitches: assetPitches,
      size: size,
      cellSize: cellSize,
      dropDirection: dropDirection,
      shortRows: shortRows,
      shortCols: shortCols,
    );
    temps.add(d);
    return d;
  }

  tearDown(() {
    for (final d in temps) {
      d.deleteSync(recursive: true);
    }
    temps.clear();
  });

  test('catalog order, and the cells come back in file order', () {
    final pack = packCreatorSprites([baked()]);
    final m = _json(pack);
    expect((m['bodies'] as Map).keys, creatorBodyIds);
    expect((m['hairs'] as Map).keys, creatorHairIds);
    expect((m['gears'] as Map).keys, creatorGearIds);
    expect(m['directions'], _dirs);
    expect(creatorBodyIds.sublist(9), [
      'body_apron',
      'body_toddler',
      'body_coat_medical',
      'body_formal_suit',
      'body_formal_dress',
    ]);
    expect(creatorHairIds.last, 'hair_ponytail');
    expect(creatorGearIds.sublist(3), [
      'acc_mustache',
      'acc_beard_short',
      'acc_glasses_rect',
      'acc_sunglasses',
      'acc_sunhat',
      'acc_beanie',
      'acc_tote_bag',
      'acc_briefcase',
    ]);
    expect(creatorBodyIds, hasLength(14));
    expect(creatorHairIds, hasLength(10));
    expect(creatorGearIds, hasLength(11));

    // Every cell, in the order of the file: offsets are contiguous.
    var next = 0;
    void take(Map<String, dynamic> c) {
      expect(c['offset'], next);
      next += c['length'] as int;
    }

    for (final b in (m['bodies'] as Map).values) {
      for (final pose in ['idle', 'walk']) {
        final p = (b as Map)['poses'][pose] as Map;
        for (final d in _dirs) {
          for (final f in p[d] as List) {
            take(f as Map<String, dynamic>);
          }
        }
      }
    }
    for (final h in (m['hairs'] as Map).values) {
      for (final d in _dirs) {
        final dd = (h as Map)['directions'][d] as Map<String, dynamic>;
        take(dd['back'] as Map<String, dynamic>);
        take(dd['front'] as Map<String, dynamic>);
      }
    }
    for (final g in (m['gears'] as Map).values) {
      for (final d in _dirs) {
        take((g as Map)['directions'][d] as Map<String, dynamic>);
      }
    }
    expect(next, pack.bin.length);
  });

  test(
    'without the new ids the old catalog is back, and only the hand differs',
    () {
      final pack = packCreatorSprites([baked()], exclude: _newIds);
      final m = _json(pack);
      expect((m['bodies'] as Map).keys, _oldBodies);
      expect((m['hairs'] as Map).keys, creatorHairIds.sublist(0, 9));
      expect((m['gears'] as Map).keys, [
        'acc_glasses_round',
        'acc_cap',
        'acc_backpack',
        'acc_mustache',
        'acc_beard_short',
      ]);
      // Take the hand fields away: a body cell is what it was before.
      for (final b in (m['bodies'] as Map).values) {
        for (final pose in ['idle', 'walk']) {
          for (final d in _dirs) {
            for (final c in ((b as Map)['poses'][pose][d] as List)) {
              final cell = c as Map<String, dynamic>;
              expect(cell.keys, containsAll(['handX', 'handY']));
              cell
                ..remove('handX')
                ..remove('handY');
              expect(cell.keys.toSet(), {
                'offset',
                'length',
                'headX',
                'headY',
                'headRadiusPx',
              });
            }
          }
        }
      }
      // The cells of the old ids are the same bytes with or without the new.
      final full = _json(packCreatorSprites([baked()]));
      final body = (m['bodies'] as Map)['body_cardigan'] as Map;
      expect(
        _cell(pack, body['poses']['walk']['right'][1]),
        _cell(
          packCreatorSprites([baked()]),
          (full['bodies'] as Map)['body_cardigan']['poses']['walk']['right'][1],
        ),
      );
    },
  );

  test('body cells carry the right hand of their frame', () {
    final m = _json(packCreatorSprites([baked()]));
    for (final id in ['body_child', 'body_formal_suit']) {
      final poses = ((m['bodies'] as Map)[id] as Map)['poses'] as Map;
      for (final pose in ['idle', 'walk']) {
        for (final d in _dirs) {
          final cells = poses[pose][d] as List;
          expect(cells[0]['handX'], 30.0);
          expect(cells[0]['handY'], 40.0);
          expect(cells[1]['handX'], 31.0);
          expect(cells[1]['handY'], 40.5);
        }
      }
    }
    // Hairs and gear carry no hand.
    final hair = ((m['hairs'] as Map)['hair_bob'] as Map)['directions'] as Map;
    expect(hair['front'].containsKey('handX'), isFalse);
  });

  test('a body with no handRight is an error that names it', () {
    final dir = baked();
    final file = File('${dir.path}/manifest.json');
    final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final poses = (j['assets']['body_child'] as Map)['poses'] as Map;
    (poses['idle']['anchors']['front'][0] as Map).remove('handRight');
    file.writeAsStringSync(jsonEncode(j));
    expect(
      () => packCreatorSprites([dir]),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(contains('body_child'), contains('handRight')),
        ),
      ),
    );
  });

  test('hats: mount hat, radius / scale, the source point moves down', () {
    final g = _json(packCreatorSprites([baked()]))['gears'] as Map;
    // Baked head (24.0, 30.0), radius 4.5.
    // Sunhat: 4.5 / 1.45 = 3.10; headY = 30 + 4 / 4.81 * 3.10 = 32.58.
    // Beanie: 4.5 / 1.05 = 4.29; headY = 30 + 4.5 / 4.81 * 4.29 = 34.01.
    for (final d in _dirs) {
      final sun = g['acc_sunhat']['directions'][d] as Map;
      expect(sun['headRadiusPx'], 3.1);
      expect(sun['headX'], 24.0);
      expect(sun['headY'], 32.58);
      final bean = g['acc_beanie']['directions'][d] as Map;
      expect(bean['headRadiusPx'], 4.29);
      expect(bean['headY'], 34.01);
    }
    expect((g['acc_sunhat'] as Map)['mount'], 'hat');
    expect((g['acc_beanie'] as Map)['mount'], 'hat');
    // Plain head gear is untouched.
    expect((g['acc_glasses_rect'] as Map)['mount'], 'head');
    expect((g['acc_sunglasses'] as Map)['mount'], 'head');
    expect(g['acc_glasses_rect']['directions']['front']['headY'], 30.0);
    expect(g['acc_sunglasses']['directions']['front']['headRadiusPx'], 4.5);
  });

  test('hand gear: grip at the box middle top + 2, a fixed radius', () {
    final g = _json(packCreatorSprites([baked()]))['gears'] as Map;
    // Box (10, 20, 15 x 10): headX = 10 + 7.5 - 0.5 = 17.0, headY = 20 + 2.
    for (final d in _dirs) {
      final tote = g['acc_tote_bag']['directions'][d] as Map;
      expect(tote['headX'], 17.0);
      expect(tote['headY'], allOf(isA<int>(), 22));
      expect(tote['headRadiusPx'], 19.24); // 4.81 / 0.25
      final case_ = g['acc_briefcase']['directions'][d] as Map;
      expect(case_['headX'], 17.0);
      expect(case_['headRadiusPx'], 21.86); // 4.81 / 0.22
    }
    expect((g['acc_tote_bag'] as Map)['mount'], 'hand');
    expect((g['acc_briefcase'] as Map)['mount'], 'hand');
  });

  test(
    'hair_ponytail: empty back layer in front, smaller and higher elsewhere',
    () {
      final pack = packCreatorSprites([baked()]);
      final h =
          ((_json(pack)['hairs'] as Map)['hair_ponytail'] as Map)['directions']
              as Map;
      // Baked head (24.0, 30.5), radius 4.75.
      expect(_cell(pack, h['front']['back']).toSet(), {0});
      expect(_cell(pack, h['front']['front']).toSet(), {6});
      expect(h['front']['headRadiusPx'], 4.75);
      expect(h['front']['headY'], 30.5);
      // 4.75 / 0.85 = 5.59; headY = 30.5 + 0.15 * 5.59 = 31.34.
      for (final d in ['right', 'back', 'left']) {
        expect(h[d]['headRadiusPx'], 5.59, reason: d);
        expect(h[d]['headY'], 31.34, reason: d);
        expect(h[d]['headX'], 24.0, reason: d);
        // Both layers of these views are cut as baked.
        expect(_cell(pack, h[d]['back']).toSet(), {2 + _dirs.indexOf(d)});
        expect(_cell(pack, h[d]['front']).toSet(), {6 + _dirs.indexOf(d)});
      }
      // Other hairs are not touched.
      final bob =
          ((_json(pack)['hairs'] as Map)['hair_bob'] as Map)['directions'];
      expect(bob['right']['headRadiusPx'], 4.75);
      expect(_cell(pack, bob['front']['back']).toSet(), {2});
    },
  );

  test('RLE round trip: each cell is the cell it should be', () {
    final pack = packCreatorSprites([baked()]);
    final m = _json(pack);
    final body = (m['bodies'] as Map)['body_child'] as Map;
    // fill(col, row) = 2 + col + 4 * row; idle uses columns 0..1, walk 2..3.
    for (var r = 0; r < 4; r++) {
      final idle = (body['poses']['idle'][_dirs[r]] as List);
      final walk = (body['poses']['walk'][_dirs[r]] as List);
      for (var f = 0; f < 2; f++) {
        expect(_cell(pack, idle[f]).toSet(), {2 + f + 4 * r});
        expect(_cell(pack, walk[f]).toSet(), {2 + 2 + f + 4 * r});
      }
      expect(body['poses']['idle']['fps'], 4);
      expect(body['poses']['walk']['fps'], 10);
    }
    final hair = (m['hairs'] as Map)['hair_bob']['directions'] as Map;
    for (var r = 0; r < 4; r++) {
      expect(_cell(pack, hair[_dirs[r]]['back']).toSet(), {2 + r});
      expect(_cell(pack, hair[_dirs[r]]['front']).toSet(), {6 + r});
    }
    expect(body['poses']['idle']['front'][0]['headX'], 24.5);
    expect(body['poses']['idle']['front'][0]['headY'], 14.25);
    expect(body['poses']['idle']['front'][0]['headRadiusPx'], 9.5);
  });

  test('palettes are 0xAABBGGRR, at least 22 long, longer when used', () {
    final pack = packCreatorSprites([baked(tallIndex: 30)]);
    final m = _json(pack);
    final bodies = m['bodies'] as Map;
    final child = (bodies['body_child'] as Map)['palette'] as List;
    expect(child, hasLength(22));
    expect(child[0], packAbgr(0, 0, 255, 0)); // transparent entry
    expect(child[3], packAbgr(3, 0, 252, 255));
    expect(((bodies['body_toddler'] as Map)['palette'] as List), hasLength(31));
  });

  test('a later input wins per asset; a _rigged suffix is ignored', () {
    final first = baked();
    final second = baked(
      suffix: '_rigged',
      base: 5,
      skip: {
        for (final id in creatorBodyIds)
          if (id != 'body_child') id,
        ...creatorHairIds,
        ...creatorGearIds,
      },
    );
    final pack = packCreatorSprites([first, second]);
    final m = _json(pack);
    final child = (m['bodies'] as Map)['body_child'] as Map;
    expect(_cell(pack, child['poses']['idle']['front'][0]).toSet(), {5});
    final tee = (m['bodies'] as Map)['body_casual_tee'] as Map;
    expect(_cell(pack, tee['poses']['idle']['front'][0]).toSet(), {2});
    // Order of the inputs matters.
    final reversed = packCreatorSprites([second, first]);
    final c2 = (_json(reversed)['bodies'] as Map)['body_child'] as Map;
    expect(_cell(reversed, c2['poses']['idle']['front'][0]).toSet(), {2});
  });

  test('exclude leaves ids out, even ones the inputs lack', () {
    final dir = baked(skip: {'body_apron', 'acc_beard_short'});
    final pack = packCreatorSprites(
      [dir],
      exclude: {'body_apron', 'acc_beard_short'},
    );
    final m = _json(pack);
    expect((m['bodies'] as Map).containsKey('body_apron'), isFalse);
    expect((m['gears'] as Map).containsKey('acc_beard_short'), isFalse);
    expect((m['bodies'] as Map), hasLength(13));
  });

  test('a missing asset is an error that names it', () {
    final dir = baked(skip: {'acc_cap'});
    expect(
      () => packCreatorSprites([dir]),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          contains('missing asset acc_cap'),
        ),
      ),
    );
  });

  test('ordinary gear keeps its mount; face gear is a face mount', () {
    final m = _json(packCreatorSprites([baked()]));
    final gears = m['gears'] as Map;
    expect((gears['acc_cap'] as Map)['mount'], 'head');
    expect((gears['acc_glasses_round'] as Map)['mount'], 'head');
    expect((gears['acc_backpack'] as Map)['mount'], 'backpack');
    expect((gears['acc_mustache'] as Map)['mount'], 'face');
    expect((gears['acc_beard_short'] as Map)['mount'], 'face');
  });

  test('face gear: slots 14-17 move to 6-9, the back is empty, anchors by hand', () {
    final pack = packCreatorSprites([baked()]);
    final g = (_json(pack)['gears'] as Map)['acc_mustache'] as Map;
    final pal = g['palette'] as List;
    expect(pal, hasLength(22));
    for (var i = 0; i < 4; i++) {
      expect(pal[6 + i], packAbgr(14 + i, 0, 255 - 14 - i, 255));
    }
    final dirs = g['directions'] as Map;
    final front = _cell(pack, dirs['front']);
    expect(front.contains(14), isFalse);
    expect(front.contains(6), isTrue);
    expect(front.contains(7), isTrue); // the 15 pixel moved to 7
    expect(_cell(pack, dirs['back']).toSet(), {0});

    // Mustache: 1.5 radii wide, 0.5 down, 0.8 to the side. Front box 20 x 10 at
    // (10, 30): R = 20 / 1.5 = 13.33; centre (19.5, 34.5).
    // Right and left boxes 8 x 8 at (20, 30): centre (23.5, 33.5).
    expect(dirs['front']['headRadiusPx'], 13.33);
    expect(dirs['front']['headX'], 19.5);
    expect(dirs['front']['headY'], 27.83); // 34.5 - 0.5 * 13.333
    expect(dirs['right']['headX'], 12.83); // 23.5 - 0.8 * 13.333
    expect(dirs['right']['headY'], 26.83); // 33.5 - 6.667
    expect(dirs['left']['headX'], 34.17); // 23.5 + 10.667
    expect(dirs['back']['headX'], 19.5); // the front box stands in
    expect(dirs['back']['headY'], 27.83);

    // Beard: 1.9 radii wide, 0.5 down, 0.2 to the side: R = 20 / 1.9 = 10.526.
    final b =
        ((_json(pack)['gears'] as Map)['acc_beard_short'] as Map)['directions']
            as Map;
    expect(b['front']['headRadiusPx'], 10.53);
    expect(b['front']['headY'], 29.24); // 34.5 - 5.263
    expect(b['right']['headX'], 21.39); // 23.5 - 0.2 * 10.526
    expect(b['left']['headX'], 25.61);
  });

  test('rows come from the asset\'s own directions list', () {
    final normal = packCreatorSprites([baked()]);
    final shuffled = packCreatorSprites([
      baked(order: ['back', 'right', 'front', 'left']),
    ]);
    // The same pictures in another row order: the same bundle, byte for byte.
    expect(shuffled.manifestJson, normal.manifestJson);
    expect(shuffled.bin, normal.bin);
    // The face gear is covered too (mustache and beard are in the catalog).
    expect(creatorGearIds, containsAll(['acc_mustache', 'acc_beard_short']));
  });

  test('a body, a hair and a gear each need all four directions', () {
    for (final id in ['body_child', 'hair_bob', 'acc_cap', 'acc_mustache']) {
      final dir = baked(dropDirection: {id: 'back'});
      expect(
        () => packCreatorSprites([dir]),
        throwsA(
          isA<CreatorPackError>().having(
            (e) => e.message,
            'message',
            allOf(contains(id), contains('no direction back')),
          ),
        ),
        reason: id,
      );
    }
  });

  test('an asset baked at another cell size is an error that names it', () {
    for (final id in ['body_child', 'hair_bob', 'acc_cap']) {
      final dir = baked(
        cellSize: {
          id: [96, 64],
        },
      );
      expect(
        () => packCreatorSprites([dir]),
        throwsA(
          isA<CreatorPackError>().having(
            (e) => e.message,
            'message',
            allOf(contains(id), contains('96x64'), contains('48x64')),
          ),
        ),
        reason: id,
      );
    }
  });

  const catalog = {...creatorBodyIds, ...creatorHairIds, ...creatorGearIds};
  for (final angled in [false, true]) {
    final size = angled ? (width: 120, height: 160) : (width: 96, height: 128);
    test('packs ${size.width}x${size.height} creator cells', () {
      final directions = angled ? _angledDirs : _dirs;
      final exclude = catalog.difference({
        'body_child',
        'hair_ponytail',
        'acc_mustache',
        'acc_tote_bag',
      });
      final source = baked(
        angled: angled,
        size: size,
        skip: exclude,
        order: directions.reversed.toList(),
      );
      final file = File('${source.path}/manifest.json');
      final manifest =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final poses = manifest['assets']['body_child']['poses'] as Map;
      final anchors = poses['walk']['anchors'][directions.last][1] as Map;
      anchors['head'] = {'x': 75.25, 'y': 56.5};
      anchors['handRight'] = {'x': 80.25, 'y': 103.5};
      file.writeAsStringSync(jsonEncode(manifest));

      final pack = packCreatorSprites(
        [source],
        exclude: exclude,
        angled: angled,
      );
      final packed = _json(pack);
      expect(packed['cellWidth'], size.width);
      expect(packed['cellHeight'], size.height);
      expect(packed['directions'], directions);
      expect(packed['cameraPitchDegrees'], angled ? 30 : isNull);

      final body = packed['bodies']['body_child']['poses']['walk'] as Map;
      final cell = body[directions.last][1] as Map<String, dynamic>;
      expect(_cell(pack, cell).toSet(), {5 + 4 * (directions.length - 1)});
      expect(cell['headX'], 75.25);
      expect(cell['headY'], 56.5);
      expect(cell['handX'], 80.25);
      expect(cell['handY'], 103.5);

      final hair = packed['hairs']['hair_ponytail']['directions'] as Map;
      expect(_cell(pack, hair['front']['back']).toSet(), {0});
      expect(_cell(pack, hair['front']['front']).toSet(), {6});
      final face = packed['gears']['acc_mustache']['directions'] as Map;
      final facePixels = _cell(pack, face['front']);
      expect(facePixels.toSet(), {0, 6, 7});
      expect(facePixels[(size.height - 34) * size.width + size.width - 38], 7);
      expect(face['front']['headX'], 19.5 + size.width - 48);
      expect(face['front']['headY'], closeTo(27.83 + size.height - 64, 0.001));
      expect(_cell(pack, face['back']).toSet(), {0});
      final tote =
          packed['gears']['acc_tote_bag']['directions']['front'] as Map;
      expect(tote['headX'], 17.0);
      expect(tote['headY'], 20 + 2 * size.height / 64);
      expect(tote['headRadiusPx'], closeTo(19.24 * size.height / 64, 0.001));
    });
  }

  test('only included winning entries determine the shared cell size', () {
    final exclude = catalog.difference({'hair_bob', 'acc_cap'});
    final first = baked(
      size: (width: 96, height: 128),
      skip: exclude.difference({'body_child'}),
      cellSize: {
        'body_child': [0, 64],
        'hair_bob': [48, 64],
      },
    );
    final later = baked(
      size: (width: 96, height: 128),
      skip: catalog.difference({'hair_bob'}),
    );
    expect(
      _json(packCreatorSprites([first, later], exclude: exclude))['cellWidth'],
      96,
    );
    expect(
      () => packCreatorSprites([later, first], exclude: exclude),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('acc_cap'),
            contains('hair_bob'),
            contains('48x64'),
            contains('96x128'),
          ),
        ),
      ),
    );
    expect(
      () => packCreatorSprites([
        first,
        later,
      ], exclude: exclude.difference({'body_child'})),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(contains('body_child'), contains('positive integer')),
        ),
      ),
    );
    final empty = packCreatorSprites([first], exclude: catalog);
    expect(empty.cellSize, _legacySize);
    expect(empty.bin, isEmpty);
  });

  test('a sheet too small for a cell it needs is an error that names it', () {
    // Gear with two rows: the back and left cells are missing.
    var dir = baked(shortRows: {'acc_backpack': 2});
    expect(
      () => packCreatorSprites([dir]),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(contains('acc_backpack'), contains('too small')),
        ),
      ),
    );
    // A hair with two rows, and a body with three columns (walk needs four).
    dir = baked(shortRows: {'hair_bob': 2});
    expect(
      () => packCreatorSprites([dir]),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(contains('hair_bob'), contains('too small')),
        ),
      ),
    );
    dir = baked(shortCols: {'body_child': 3});
    expect(
      () => packCreatorSprites([dir]),
      throwsA(
        isA<CreatorPackError>().having(
          (e) => e.message,
          'message',
          allOf(contains('body_child'), contains('too small')),
        ),
      ),
    );
  });

  test('the output is deterministic', () {
    final dir = baked();
    final a = packCreatorSprites([dir]);
    final b = packCreatorSprites([dir]);
    expect(a.manifestJson, b.manifestJson);
    expect(a.bin, b.bin);
    expect(a.manifestJson.endsWith('\n'), isFalse);
  });

  group('angled pack', () {
    test('packs canonical rows and frames with anchors from each asset', () {
      final source = baked(
        angled: true,
        order: _angledDirs.reversed.toList(),
        assetOrders: {
          'hair_bob': [..._angledDirs.skip(3), ..._angledDirs.take(3)],
          'acc_cap': [..._angledDirs.skip(5), ..._angledDirs.take(5)],
        },
      );
      final pack = packCreatorSprites([source], angled: true);
      final m = _json(pack);
      expect(m['directions'], _angledDirs);
      expect(m['cameraPitchDegrees'], 30);
      final poses = m['bodies']['body_child']['poses'] as Map;
      final hair = m['hairs']['hair_bob']['directions'] as Map;
      final gear = m['gears']['acc_cap']['directions'] as Map;
      expect(hair.keys, _angledDirs);
      expect(gear.keys, _angledDirs);
      for (final (p, pose) in ['idle', 'walk'].indexed) {
        final byDirection = poses[pose] as Map;
        expect(byDirection.keys, ['fps', ..._angledDirs]);
        expect(byDirection['fps'], p == 0 ? 4 : 10);
        for (final (r, d) in _angledDirs.indexed) {
          final frames = byDirection[d] as List;
          expect(frames, hasLength(2));
          for (final (f, frame) in frames.indexed) {
            expect(_cell(pack, frame).toSet(), {2 + 4 * r + 2 * p + f});
            expect(frame['headX'], 24.5 + r / 2);
            expect(frame['headY'], 14.25);
            expect(frame['headRadiusPx'], 9.5);
            expect(frame['handX'], 30 + r / 2 + f);
            expect(frame['handY'], 40 + f / 2);
          }
        }
      }
      for (final (r, d) in _angledDirs.indexed) {
        expect(_cell(pack, hair[d]['back']).toSet(), {2 + r});
        expect(_cell(pack, hair[d]['front']).toSet(), {6 + r});
        expect(hair[d]['headX'], 24 + r / 2);
        expect(_cell(pack, gear[d])[5 * 48 + 5], 2 + r);
        expect(gear[d]['headX'], 24 + r / 2);
      }

      final repeat = packCreatorSprites([source], angled: true);
      final canonical = packCreatorSprites([baked(angled: true)], angled: true);
      for (final other in [repeat, canonical]) {
        expect(pack.manifestJson, other.manifestJson);
        expect(pack.bin, other.bin);
      }
    });

    test('face gear follows each cell with projected diagonal offsets', () {
      final pack = packCreatorSprites([baked(angled: true)], angled: true);
      final gears = _json(pack)['gears'];
      const expected = {
        'acc_mustache': [
          (19.5, 27.83),
          (15.96, 27.83),
          (12.83, 26.83),
          (14.96, 27.83),
          (19.5, 27.83),
          (28.04, 24.83),
          (34.17, 26.83),
          (25.04, 26.83),
        ],
        'acc_beard_short': [
          (19.5, 29.24),
          (22.01, 29.24),
          (21.39, 28.24),
          (21.01, 29.24),
          (19.5, 29.24),
          (21.99, 26.24),
          (25.61, 28.24),
          (18.99, 28.24),
        ],
      };
      for (final id in expected.keys) {
        final g = gears[id] as Map;
        expect(g['mount'], 'face');
        expect(g['palette'][6], packAbgr(14, 0, 241, 255));
        final dirs = g['directions'] as Map;
        expect(dirs.keys, _angledDirs);
        for (final (r, d) in _angledDirs.indexed) {
          final a = dirs[d] as Map<String, dynamic>;
          expect((a['headX'], a['headY']), expected[id]![r], reason: '$id $d');
          expect(a['headRadiusPx'], id == 'acc_mustache' ? 13.33 : 10.53);
          expect(_cell(pack, a).toSet(), d == 'back' ? {0} : {0, 6, 7});
        }
      }
    });

    test('ponytail keeps both layers and eases in the correction', () {
      final pack = packCreatorSprites([baked(angled: true)], angled: true);
      final dirs = _json(pack)['hairs']['hair_ponytail']['directions'] as Map;
      for (final (r, d) in _angledDirs.indexed) {
        final a = dirs[d];
        final (radius, y) = switch (d) {
          'front' => (4.75, 30.5),
          'front_right' || 'front_left' => (5.14, 30.89),
          _ => (5.59, 31.34),
        };
        expect(a['headRadiusPx'], radius, reason: d);
        expect(a['headY'], y, reason: d);
        expect(a['headX'], 24 + r / 2, reason: d);
        expect(_cell(pack, a['front']).toSet(), {6 + r}, reason: d);
        expect(_cell(pack, a['back']).toSet(), {d == 'front' ? 0 : 2 + r});
      }
    });

    test('every included asset needs all eight rows', () {
      for (final id in [
        'body_child',
        'hair_ponytail',
        'acc_cap',
        'acc_beard_short',
      ]) {
        final dir = baked(angled: true, dropDirection: {id: 'front_left'});
        expect(
          () => packCreatorSprites([dir], angled: true),
          throwsA(
            isA<CreatorPackError>().having(
              (e) => e.message,
              'message',
              allOf(contains(id), contains('no direction front_left')),
            ),
          ),
        );
      }
      final dir = baked(angled: true, shortRows: {'hair_ponytail': 7});
      expect(
        () => packCreatorSprites([dir], angled: true),
        throwsA(
          isA<CreatorPackError>().having(
            (e) => e.message,
            'message',
            allOf(contains('hair_ponytail'), contains('too small')),
          ),
        ),
      );
    });

    test('validates pitch after overrides and exclusions', () {
      for (final pitch in [null, 25]) {
        final dir = baked(angled: true, assetPitches: {'acc_cap': pitch});
        expect(
          () => packCreatorSprites([dir], angled: true),
          throwsA(
            isA<CreatorPackError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('acc_cap'),
                contains('cameraPitchDegrees ${pitch ?? 'missing'}'),
              ),
            ),
          ),
        );
        final excluded = packCreatorSprites(
          [dir],
          angled: true,
          exclude: {'acc_cap'},
        );
        expect(_json(excluded)['gears'], isNot(contains('acc_cap')));
        final override = baked(angled: true, suffix: '_rigged');
        final overridden = packCreatorSprites([dir, override], angled: true);
        expect(_json(overridden)['gears'], contains('acc_cap'));
      }
    });
  });

  group('every id in content/town/*/npcs.json is in the catalog', () {
    test('bodies, hairs and gear, except the animal', () {
      final catalog = {...creatorBodyIds, ...creatorHairIds, ...creatorGearIds};
      final used = <String>{};
      for (final lang in const ['es', 'fr', 'ar']) {
        final file = File('../content/town/$lang/npcs.json');
        final json = jsonDecode(file.readAsStringSync()) as Map;
        for (final n in json['npcs'] as List) {
          final a = (n as Map)['appearance'] as Map;
          if (a['bodyId'] == 'ani_coqui' && a['hairId'] == 'none') continue;
          used
            ..add(a['bodyId'] as String)
            ..add(a['hairId'] as String)
            ..addAll(((a['gearIds'] as List?) ?? const []).cast<String>());
        }
      }
      expect(used, isNotEmpty);
      expect(used.difference(catalog), isEmpty);
    });
  });

  group('command line', () {
    test('writes angled files alongside the default bundle', () {
      final flat = baked();
      final angled = baked(angled: true);
      final out = Directory.systemTemp.createTempSync('creator_out_');
      temps.add(out);
      int run(List<String> args) {
        final err = StringBuffer();
        final code = runPackTownCreatorSprites(
          [...args, '--output', out.path],
          out: StringBuffer(),
          err: err,
        );
        expect(err.toString(), isEmpty);
        return code;
      }

      expect(run(['--input', flat.path]), 0);
      List<String> names() =>
          out.listSync().map((f) => f.uri.pathSegments.last).toList();
      expect(
        names(),
        unorderedEquals(['creator_manifest.json', 'creator_sprites.bin']),
      );
      final manifest = File('${out.path}/creator_manifest.json');
      final sprites = File('${out.path}/creator_sprites.bin');
      final flatJson = manifest.readAsStringSync();
      final flatBin = sprites.readAsBytesSync();
      expect(jsonDecode(flatJson), isNot(contains('cameraPitchDegrees')));
      expect(run(['--angled', '--input', angled.path]), 0);
      expect(
        names(),
        unorderedEquals([
          'creator_manifest.json',
          'creator_sprites.bin',
          'creator_angled_manifest.json',
          'creator_angled_sprites.bin',
        ]),
      );
      expect(manifest.readAsStringSync(), flatJson);
      expect(sprites.readAsBytesSync(), flatBin);
      final angledPack = packCreatorSprites([angled], angled: true);
      expect(
        File('${out.path}/creator_angled_manifest.json').readAsStringSync(),
        angledPack.manifestJson,
      );
      expect(
        File('${out.path}/creator_angled_sprites.bin').readAsBytesSync(),
        angledPack.bin,
      );
    });

    test('help describes --angled and a level bake fails cleanly', () {
      final help = StringBuffer();
      final err = StringBuffer();
      expect(runPackTownCreatorSprites(['--help'], out: help, err: err), 0);
      expect(help.toString(), contains('--angled'));
      expect(err.toString(), isEmpty);

      final flat = baked();
      final out = Directory.systemTemp.createTempSync('creator_out_');
      temps.add(out);
      expect(
        runPackTownCreatorSprites(
          ['--angled', '--input', flat.path, '--output', out.path],
          out: StringBuffer(),
          err: err,
        ),
        1,
      );
      expect(err.toString(), startsWith('Error: body_child'));
      expect(err.toString(), contains('Bake with --angled-characters'));
      expect(out.listSync(), isEmpty);
    });

    test('writes both files, and refuses an output inside a package', () {
      final dir = baked();
      final out = Directory.systemTemp.createTempSync('creator_out_');
      temps.add(out);
      final o = StringBuffer(), e = StringBuffer();
      expect(
        runPackTownCreatorSprites(
          ['--input', dir.path, '--output', '${out.path}/x'],
          out: o,
          err: e,
        ),
        0,
        reason: '$e',
      );
      expect(File('${out.path}/x/creator_manifest.json').existsSync(), isTrue);
      expect(File('${out.path}/x/creator_sprites.bin').existsSync(), isTrue);

      File('${out.path}/pubspec.yaml').writeAsStringSync('name: p\n');
      expect(
        outputInsidePackage(Directory('${out.path}/deeper/still')),
        isTrue,
      );
      final e2 = StringBuffer();
      expect(
        runPackTownCreatorSprites(
          ['--input', dir.path, '--output', '${out.path}/deeper'],
          out: StringBuffer(),
          err: e2,
        ),
        1,
      );
      expect(e2.toString(), contains('inside a package'));
      expect(Directory('${out.path}/deeper').existsSync(), isFalse);
    });

    test('usage errors exit 2; a missing asset exits 1', () {
      for (final args in [
        <String>[],
        ['--input', 'a'],
        ['--output', 'b'],
        ['--bogus'],
        ['--input'],
      ]) {
        expect(
          runPackTownCreatorSprites(
            args,
            out: StringBuffer(),
            err: StringBuffer(),
          ),
          2,
          reason: '$args',
        );
      }
      final dir = baked(skip: {'acc_cap'});
      final e = StringBuffer();
      expect(
        runPackTownCreatorSprites(
          [
            '--input',
            dir.path,
            '--output',
            '${Directory.systemTemp.path}/creator_never_written',
          ],
          out: StringBuffer(),
          err: e,
        ),
        1,
      );
      expect(e.toString(), contains('acc_cap'));
    });
  });
}
