import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_baker.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';

import 'repo_root.dart';

/// The real content of one language pack, as a [TownPack] for the room bundles.
final class TownShotContent {
  TownShotContent._(this.pack, this.rooms, this.npcs, this.language);

  final FakeTownPack pack;
  final Map<String, TownRoomLayout> rooms;
  final Map<String, TownNpc> npcs;
  final String language;

  static TownShotContent load([String lang = 'es']) {
    final root = repoRoot();
    final dir = '${root.path}/content/town/$lang';
    Map<String, dynamic> json(String f) =>
        jsonDecode(File('$dir/$f').readAsStringSync()) as Map<String, dynamic>;
    final rooms = <String, TownRoomLayout>{};
    for (final f in Directory('$dir/rooms').listSync()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final r = TownRoomLayout.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
      );
      rooms[r.id] = r;
    }
    final npcs = <String, TownNpc>{
      for (final n in json('npcs.json')['npcs'] as List<dynamic>)
        (n as Map<String, dynamic>)['id'] as String: TownNpc.fromJson(n),
    };
    final items = <String, TownItem>{
      for (final i in json('items.json')['items'] as List<dynamic>)
        (i as Map<String, dynamic>)['id'] as String: TownItem.fromJson(i),
    };
    final layout = TownLayout.fromJson(json('town_layout.json'));
    return TownShotContent._(
      FakeTownPack(layout: layout, items: items, rooms: rooms, npcs: npcs),
      rooms,
      npcs,
      lang,
    );
  }

  /// A pack holding only [who] as the people of the room's building, so a render shows exactly that cast.
  FakeTownPack castPack(
    TownRoomLayout room,
    List<String> who, {
    Map<String, TownNpc> extra = const {},
  }) {
    return FakeTownPack(
      layout: pack.layout,
      items: pack.items,
      rooms: pack.rooms,
      npcs: {
        for (final id in who)
          if (npcs[id] != null)
            id: TownNpc(
              id: id,
              name: npcs[id]!.name,
              role: npcs[id]!.role,
              homeBuildingId: room.buildingId,
              appearance: npcs[id]!.appearance,
            ),
        for (final e in extra.entries)
          e.key: TownNpc(
            id: e.key,
            name: e.value.name,
            role: e.value.role,
            homeBuildingId: room.buildingId,
            appearance: e.value.appearance,
          ),
      },
    );
  }
}

/// A character standing at a foot point of the picture.
final class ShotActor {
  const ShotActor(
    this.id,
    this.appearance,
    this.x,
    this.y, [
    this.direction = CreatorDirection.front,
  ]);

  final String id;
  final CharacterAppearance appearance;
  final double x;
  final double y;
  final CreatorDirection direction;
}

/// The opaque bbox of a composed 48x64 cell, as a cropped [Sprite].
Sprite cropCell(Uint32List cell, int w, int h) {
  var x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if ((cell[y * w + x] >> 24) == 0) continue;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    }
  }
  final cw = x1 - x0 + 1, ch = y1 - y0 + 1;
  final out = Uint32List(cw * ch);
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      out[y * cw + x] = cell[(y0 + y) * w + x0 + x];
    }
  }
  return Sprite(cw, ch, out);
}

/// The picture of a bake with [actors] drawn in, y-sorted with the foreground cut-outs, lit by the block's light.
Uint32List composeShot(
  TownBakedRoom room,
  CreatorSpritePack creators,
  List<ShotActor> actors,
) {
  final out = Uint32List.fromList(room.pix);
  final items = <({double y, void Function() draw})>[];
  for (final a in actors) {
    final cell = CharacterCompositor.compose(
      pack: creators,
      rawAppearance: a.appearance,
      direction: a.direction,
      pose: CreatorPose.idle,
      frameIndex: 0,
    );
    final s = cropCell(cell, creators.cellWidth, creators.cellHeight);
    items.add((
      y: a.y,
      draw: () {
        _shadow(out, room, a.x, a.y);
        _blit(out, s, a.x, a.y, room.light.apply);
      },
    ));
  }
  for (final c in room.cutouts) {
    items.add((
      y: c.baseY,
      draw: () {
        for (var y = 0; y < c.sprite.h; y++) {
          for (var x = 0; x < c.sprite.w; x++) {
            final p = c.sprite.px[y * c.sprite.w + x];
            if ((p >> 24) == 0) continue;
            final ix = c.x + x, iy = c.y + y;
            if (ix < 0 ||
                iy < 0 ||
                ix >= TownRoomKit.W ||
                iy >= TownRoomKit.H) {
              continue;
            }
            out[iy * TownRoomKit.W + ix] = p;
          }
        }
      },
    ));
  }
  items.sort((a, b) => a.y.compareTo(b.y));
  for (final it in items) {
    it.draw();
  }
  return out;
}

void _shadow(Uint32List out, TownBakedRoom room, double cx, double by) {
  for (var iy = (by - 4).floor(); iy <= (by + 4).ceil(); iy++) {
    for (var ix = (cx - 11).floor(); ix <= (cx + 11).ceil(); ix++) {
      if (ix < 0 || iy < 0 || ix >= TownRoomKit.W || iy >= TownRoomKit.H) {
        continue;
      }
      final i = iy * TownRoomKit.W + ix;
      if (room.ground[i] == 0) continue;
      final nx = (ix + .5 - cx - 1.5) / 10.5, ny = (iy + .5 - by) / 3.6;
      if (nx * nx + ny * ny > 1) continue;
      final c = out[i];
      out[i] =
          0xFF000000 |
          ((((c >> 16) & 255) * .66).round() << 16) |
          ((((c >> 8) & 255) * .64).round() << 8) |
          ((c & 255) * .74).round();
    }
  }
}

void _blit(
  Uint32List out,
  Sprite s,
  double cx,
  double by,
  int Function(int) lit,
) {
  final x0 = (cx - s.w / 2).round(), y0 = by.round() - s.h;
  for (var y = 0; y < s.h; y++) {
    for (var x = 0; x < s.w; x++) {
      final p = s.px[y * s.w + x];
      if ((p >> 24) < 200) continue;
      final ix = x0 + x, iy = y0 + y;
      if (ix < 0 || iy < 0 || ix >= TownRoomKit.W || iy >= TownRoomKit.H) {
        continue;
      }
      out[iy * TownRoomKit.W + ix] = lit(p);
    }
  }
}

/// Number of distinct colours in a picture.
int distinctColours(Uint32List px) => px.toSet().length;

/// A PNG file of an `0xAABBGGRR` picture, scaled up by whole [scale] (nearest). RGBA, 8 bit, zlib from dart:io.
Uint8List encodePng(Uint32List px, int w, int h, {int scale = 1}) {
  final ow = w * scale, oh = h * scale;
  final raw = BytesBuilder();
  final row = Uint8List(1 + ow * 4);
  for (var y = 0; y < oh; y++) {
    row[0] = 0;
    for (var x = 0; x < ow; x++) {
      final c = px[(y ~/ scale) * w + x ~/ scale];
      final o = 1 + x * 4;
      row[o] = c & 255;
      row[o + 1] = (c >> 8) & 255;
      row[o + 2] = (c >> 16) & 255;
      row[o + 3] = 255;
    }
    raw.add(row);
  }
  final out = BytesBuilder();
  out.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    out.add(len.buffer.asUint8List());
    final body = [...type.codeUnits, ...data];
    out.add(body);
    final crc = ByteData(4)..setUint32(0, _crc32(body));
    out.add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, ow)
    ..setUint32(4, oh)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', ZLibEncoder().convert(raw.toBytes()));
  chunk('IEND', const []);
  return out.toBytes();
}

List<int>? _crcTable;
int _crc32(List<int> bytes) {
  final t = _crcTable ??= [
    for (var n = 0; n < 256; n++)
      () {
        var c = n;
        for (var k = 0; k < 8; k++) {
          c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
        }
        return c;
      }(),
  ];
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = t[(c ^ b) & 255] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// The kid player, at the layout's spawn point.
CharacterAppearance get kidAppearance => CreatorCatalog.defaultKidAppearance;

/// The casts of doc 34 part B, by room and time block.
List<String> castFor(String roomId, TownTimeBlock b) => switch (roomId) {
  'family_house_front' =>
    b == TownTimeBlock.morning ? const ['mama'] : const [],
  'family_house_living' =>
    b == TownTimeBlock.evening || b == TownTimeBlock.night
        ? const ['papa', 'mama']
        : const ['mama'],
  'family_house_kitchen' => const ['abuela', 'mama'],
  'family_house_patio' => const ['hermana', 'coqui_mascota'],
  'home_doorstep' =>
    b == TownTimeBlock.evening ? const ['vecina'] : const ['duena'],
  'colmado_interior' => const ['colmado_clerk', 'mama'],
  'plaza_square' =>
    b == TownTimeBlock.night
        ? const ['police_civic']
        : const ['abuelo', 'vendor_plaza'],
  _ => const [],
};

const authoredRooms = [
  'family_house_front',
  'family_house_living',
  'family_house_kitchen',
  'family_house_bedroom',
  'family_house_bathroom',
  'family_house_patio',
  'home_living',
  'home_kitchen',
  'home_doorstep',
  'colmado_interior',
  'plaza_square',
];

/// A frame of a room and the bundle that drew it.
typedef RenderedRoom = ({Uint32List pix, TownRoomVisualBundle bundle});

/// One frame of [room] through the real renderFrame.
RenderedRoom renderRoom({
  required TownShotContent content,
  required TownRoomLayout room,
  required TownWorldSpritePack world,
  required CreatorSpritePack creators,
  required TownTimeBlock block,
  List<String>? cast,
  int tick = 0,
  Set<String> extraFlags = const {},
  TownRoomVisualBundle? reuse,
  CharacterAppearance? appearance,
  Map<NeedArea, NeedSeverity> needs = const {},
  Map<String, TownNpc> extraNpcs = const {},
  String? counterPlacedItemId,
  String? heldCorrectionItemId,
  ({double x, double y})? playerAt,
  bool withCreators = true,
}) {
  final pack = content.castPack(
    room,
    cast ?? castFor(room.id, block),
    extra: extraNpcs,
  );
  final isHome = room.buildingId == 'family_house' || room.buildingId == 'home';
  final bundle =
      reuse ??
      TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: isHome,
        worldSprites: world,
        initialBlock: block,
      );
  final snap = TownSnapshot(
    currentBuildingId: room.buildingId,
    currentRoomId: room.id,
    timeBlock: block,
    townDay: 1,
    money: 25,
    appearance: appearance ?? CreatorCatalog.defaultKidAppearance,
    areaNeeds: needs,
    unlockedBuildingIds: const {
      'home',
      'grocery_store',
      'town_square',
      'family_house',
    },
  );
  final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
  final display = Uint32List(room.sizeW * room.sizeH);
  final spawn = bundle.layout.spots['spawn']!;
  final flags = {
    ...TownVisualFlags.computeFlags(
      layout: bundle.layout,
      snapshot: snap,
      isHomeBuilding: isHome,
      activeHomeItemToggles: const {},
    ),
    ...extraFlags,
  };
  bundle.renderFrame(
    engine: engine,
    display: display,
    frame: StoryFrame(room.sizeW, room.sizeH, 1),
    cam: [0, 0, room.sizeW, room.sizeH],
    snapshot: snap,
    pack: pack,
    isHomeBuilding: isHome,
    activeFlags: flags,
    activeHomeItemToggles: const {},
    playerX: playerAt?.x ?? spawn.x,
    playerY: playerAt?.y ?? spawn.y,
    playerDirection: CreatorDirection.front,
    playerPose: CreatorPose.idle,
    animTick: tick,
    spritePack: withCreators ? creators : null,
    counterPlacedItemId: counterPlacedItemId,
    heldCorrectionItemId: heldCorrectionItemId,
  );
  return (pix: display, bundle: bundle);
}
