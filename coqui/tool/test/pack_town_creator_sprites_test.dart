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

Map<String, Object?> _anchors(
  double x,
  double y,
  double r, [
  int frames = 1,
  bool hands = false,
  Map<String, int>? bbox,
]) => {
  for (final d in _dirs)
    d: [
      for (var f = 0; f < frames; f++)
        {
          'head': {'x': x, 'y': y},
          'headRadiusPx': r,
          // A body's right hand moves with the frame: (30 + f, 40 + f / 2).
          if (hands) 'handRight': {'x': 30.0 + f, 'y': 40.0 + f / 2},
          if (bbox != null) 'bbox2d': bbox,
        },
    ],
};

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
  void Function(Uint8List px, int width)? paint,
}) {
  final w = cols * 48;
  final px = Uint8List(w * rows * 64);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      for (var y = 0; y < 64; y++) {
        px.fillRange(
          (r * 64 + y) * w + c * 48,
          (r * 64 + y) * w + c * 48 + 48,
          fill(c, r),
        );
      }
    }
  }
  paint?.call(px, w);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(
    encodeIndexedPng(w, rows * 64, px, [
      for (var i = 0; i < 32; i++) rgba(i, 0, 255 - i, i == 0 ? 0 : 255),
    ]),
  );
}

/// Index 14..17 pixels in a box of a face-gear row (front/back, right/left).
void _faceBox(Uint8List px, int w, int row, int x0, int y0, int bw, int bh) {
  for (var y = y0; y < y0 + bh; y++) {
    for (var x = x0; x < x0 + bw; x++) {
      px[(row * 64 + y) * w + x] = 14;
    }
  }
  px[(row * 64 + y0) * w + x0] = 15; // a second accent slot
}

/// Writes a baked folder with the whole catalog. [suffix] is added to ids.
/// [order] is the order of the rows of every sheet (and of the `directions`
/// list); the picture of each direction is the same whatever the order.
/// [cellSize] bakes an asset at another size, [dropDirection] takes a direction
/// out of an asset's `directions`, [shortRows] gives a sheet fewer rows and
/// [shortCols] a body sheet fewer columns.
Directory _baked({
  String suffix = '',
  int base = 2,
  Set<String> skip = const {},
  int tallIndex = 0,
  List<String> order = _dirs,
  Map<String, List<int>> cellSize = const {},
  Map<String, String> dropDirection = const {},
  Map<String, int> shortRows = const {},
  Map<String, int> shortCols = const {},
}) {
  final dir = Directory.systemTemp.createTempSync('creator_baked_');
  final assets = <String, Object?>{};
  int canon(String d) => _dirs.indexOf(d); // the direction's own number
  void add(String id, Map<String, Object?> entry) {
    if (skip.contains(id)) return;
    final size = cellSize[id] ?? const [48, 64];
    assets['$id$suffix'] = {
      'cellWidth': size[0],
      'cellHeight': size[1],
      'directions': [
        for (final d in order)
          if (dropDirection[id] != d) d,
      ],
      ...entry,
    };
  }

  for (final id in creatorBodyIds) {
    _sheet(
      File('${dir.path}/sprites/$id$suffix.png'),
      shortCols[id] ?? 4,
      shortRows[id] ?? 4,
      (c, r) => base + c + 4 * canon(order[r]),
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
          'anchors': _anchors(24.5, 14.25, 9.5, 2, true),
        },
        'walk': {
          'fps': 10,
          'frameCount': 2,
          'startColumn': 2,
          'anchors': _anchors(24.5, 14.25, 9.5, 2, true),
        },
      },
    });
  }
  for (final id in creatorHairIds) {
    final rows = shortRows[id] ?? 4;
    _sheet(
      File('${dir.path}/sprites/${id}_back.png'),
      1,
      rows,
      (c, r) => 2 + canon(order[r]),
    );
    _sheet(
      File('${dir.path}/sprites/${id}_front.png'),
      1,
      rows,
      (c, r) => 6 + canon(order[r]),
    );
    add(id, {
      'hairBackSheet': 'sprites/${id}_back.png',
      'hairFrontSheet': 'sprites/${id}_front.png',
      'poses': {
        'default': {'anchors': _anchors(24.0, 30.5, 4.75)},
      },
    });
  }
  for (final id in creatorGearIds) {
    _sheet(
      File('${dir.path}/sprites/$id$suffix.png'),
      1,
      shortRows[id] ?? 4,
      (c, r) => 0,
      paint: (px, w) {
        final rows = px.length ~/ (w * 64);
        for (var r = 0; r < rows; r++) {
          final d = order[r];
          if (faceGear.containsKey(id)) {
            if (d == 'front' || d == 'back') {
              _faceBox(px, w, r, 10, 30, 20, 10); // 20 x 10 (back is blanked)
            } else {
              _faceBox(px, w, r, 20, 30, 8, 8); // right, left: 8 x 8
            }
          } else {
            px[(r * 64 + 5) * w + 5] = 2 + canon(d);
          }
        }
      },
    );
    add(id, {
      'sheet': 'sprites/$id$suffix.png',
      'poses': {
        'default': {
          'anchors': _anchors(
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

List<int> _cell(CreatorPack pack, Map<String, dynamic> c) =>
    decodeIndexedRle(pack.bin, c['offset'] as int, c['length'] as int, 48 * 64);

Map<String, dynamic> _json(CreatorPack p) =>
    jsonDecode(p.manifestJson) as Map<String, dynamic>;

void main() {
  final temps = <Directory>[];
  Directory baked({
    String suffix = '',
    int base = 2,
    Set<String> skip = const {},
    int tallIndex = 0,
    List<String> order = _dirs,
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
      order: order,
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
      expect(tote['headY'], 22);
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
