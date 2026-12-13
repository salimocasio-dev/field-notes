import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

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
              level: npcs[id]!.level,
              minLifeStage: npcs[id]!.minLifeStage,
              spriteId: npcs[id]!.spriteId,
              tags: npcs[id]!.tags,
              homeBuildingId: room.buildingId,
              appearance: npcs[id]!.appearance,
            ),
        for (final e in extra.entries)
          e.key: TownNpc(
            id: e.key,
            name: e.value.name,
            role: e.value.role,
            level: e.value.level,
            minLifeStage: e.value.minLifeStage,
            spriteId: e.value.spriteId,
            tags: e.value.tags,
            homeBuildingId: room.buildingId,
            appearance: e.value.appearance,
          ),
      },
    );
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
  required TownWorldSpritePack? world,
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
  List<String> listening = const [],
  StoryFrame? frame,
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
  final f = frame ?? StoryFrame(room.sizeW, room.sizeH, 1);
  final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
  final display = Uint32List(f.w * f.h);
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
  final px = playerAt?.x ?? spawn.x;
  final py = playerAt?.y ?? spawn.y;
  final cam = bundle.cameraAt(px, py, zoom: 1, frame: f);
  bundle.renderFrame(
    engine: engine,
    display: display,
    frame: f,
    cam: cam,
    snapshot: snap,
    pack: pack,
    isHomeBuilding: isHome,
    activeFlags: flags,
    activeHomeItemToggles: const {},
    playerX: px,
    playerY: py,
    playerDirection: CreatorDirection.front,
    playerPose: CreatorPose.idle,
    animTick: tick,
    spritePack: withCreators ? creators : null,
    counterPlacedItemId: counterPlacedItemId,
    heldCorrectionItemId: heldCorrectionItemId,
    listeningOptionItemIds: listening,
  );
  return (pix: display, bundle: bundle);
}

/// Async version of [renderRoom] that rasterizes GPU Canvas frames for 3D rooms.
Future<RenderedRoom> renderRoomAsync({
  required TownShotContent content,
  required TownRoomLayout room,
  required TownWorldSpritePack? world,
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
  List<String> listening = const [],
  StoryFrame? frame,
}) async {
  final r = renderRoom(
    content: content,
    room: room,
    world: world,
    creators: creators,
    block: block,
    cast: cast,
    tick: tick,
    extraFlags: extraFlags,
    reuse: reuse,
    appearance: appearance,
    needs: needs,
    extraNpcs: extraNpcs,
    counterPlacedItemId: counterPlacedItemId,
    heldCorrectionItemId: heldCorrectionItemId,
    playerAt: playerAt,
    withCreators: withCreators,
    listening: listening,
    frame: frame,
  );
  if (r.bundle.is3dRoom && r.bundle.last3dFrame != null) {
    final f = frame ?? StoryFrame(room.sizeW, room.sizeH, 1);
    final pix = await rasterize3dFrameForTest(
      r.bundle.last3dFrame!,
      width: f.w,
      height: f.h,
      cam: r.bundle.last3dFrame!.cam,
    );
    return (pix: pix, bundle: r.bundle);
  }
  return r;
}
