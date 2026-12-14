import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

double _overlap(
  ({double x, double y, double w, double h}) a,
  ({double x, double y, double w, double h}) b,
) {
  final w =
      (a.x + a.w < b.x + b.w ? a.x + a.w : b.x + b.w) - (a.x > b.x ? a.x : b.x);
  final h =
      (a.y + a.h < b.y + b.h ? a.y + a.h : b.y + b.h) - (a.y > b.y ? a.y : b.y);
  if (w <= 0 || h <= 0) return 0;
  final small = (a.w * a.h < b.w * b.h) ? a.w * a.h : b.w * b.h;
  return w * h / small;
}

int _lum(Uint32List p, int x0, int x1, int y0, int y1, {int stride = 216}) {
  var s = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final c = p[y * stride + x];
      s += (c & 255) + (c >> 8 & 255) + (c >> 16 & 255);
    }
  }
  return s;
}

/// An asset bundle that reads the package's asset files, or fails.
class _FileBundle extends CachingAssetBundle {
  _FileBundle({this.fail = false});

  final bool fail;

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('no such asset: $key');
    final name = key.split('/').last;
    final bytes = File('assets/$name').readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  test('no Spanish word is decided in code: no room word, no fake-pack word in the package source', () {
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      for (final w in const [
        "'cama'",
        "'cuna'",
        "'mesa'",
        "'silla'",
        'cama|',
        '|cuna',
      ]) {
        expect(text.contains(w), isFalse, reason: '${f.path} has $w');
      }
    }
  });

  group('authored 3D rooms: distinct targets & door alignment', () {
    test('family_house_front resolves ta_fh_front_chair and ta_fh_front_chair_2 to distinct non-overlapping 3D rects', () {
      final room = content.rooms['family_house_front']!;
      final b = TownRoomVisualBundle.build(
        layout: room,
        pack: content.pack,
        isHomeBuilding: true,
        worldSprites: world,
      );
      final bake = b.scene3d.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
      final chair1 = bake.touchRects['ta_fh_front_chair'];
      final chair2 = bake.touchRects['ta_fh_front_chair_2'];
      expect(chair1, isNotNull);
      expect(chair2, isNotNull);
      expect(
        _overlap(
          (x: chair1!.x, y: chair1.y, w: chair1.w, h: chair1.h),
          (x: chair2!.x, y: chair2.y, w: chair2.w, h: chair2.h),
        ),
        0.0,
      );
    });
  });

  test('item icons are made when asked for, and kept for every bundle of the same sprites', () {
    final fresh = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    final room = content.rooms['family_house_living']!;
    final a = TownRoomVisualBundle.build(
      layout: room,
      pack: content.pack,
      isHomeBuilding: true,
      worldSprites: fresh,
    );
    expect(a.itemSprites.madeCount, 0, reason: 'building a room makes no icon');
    expect(content.pack.items.length, greaterThan(500));
    final first = a.itemSprites['item_apple'];
    expect(first, isNotNull);
    expect(a.itemSprites.madeCount, 1);
    final b = TownRoomVisualBundle.build(
      layout: room,
      pack: content.pack,
      isHomeBuilding: true,
      worldSprites: fresh,
    );
    expect(
      b.itemSprites.madeCount,
      1,
      reason: 'the second bundle shares the icons',
    );
    expect(identical(b.itemSprites['item_apple'], first), isTrue);
    expect(a.itemSprites['item_no_such_item'], isNull);
  });

  test('a failed load of the root world sprites is not remembered: the next screen tries again and gets them', () async {
    TownWorldSpritePack.resetCacheForTest();
    final good = _FileBundle();
    final bad = _FileBundle(fail: true);
    Object? err;
    StackTrace? st;
    try {
      await TownWorldSpritePack.loadCachedForTest(bad);
    } on Object catch (e, s) {
      err = e;
      st = s;
    }
    expect(err, isNotNull, reason: 'the first load fails');
    expect(
      st.toString(),
      contains('_FileBundle.load'),
      reason: 'the original stack trace is kept',
    );
    final again = await TownWorldSpritePack.loadCachedForTest(good);
    expect(again.ids.length, 99);
    expect(
      identical(await TownWorldSpritePack.loadCachedForTest(bad), again),
      isTrue,
      reason: 'a good load is kept',
    );
    TownWorldSpritePack.resetCacheForTest();
  });

  test('a character’s shadow darkens the floor round the feet', () async {
    const frame3d = StoryFrame(1260, 1080, 1);
    final withMama = await renderRoomAsync(
      content: content,
      room: content.rooms['colmado_interior']!,
      world: world,
      creators: creators,
      block: TownTimeBlock.midday,
      cast: const ['mama'],
      frame: frame3d,
    );
    final without = await renderRoomAsync(
      content: content,
      room: content.rooms['colmado_interior']!,
      world: world,
      creators: creators,
      block: TownTimeBlock.midday,
      cast: const [],
      reuse: withMama.bundle,
      frame: frame3d,
    );
    final spot = withMama.bundle.layout.spots['mama_spot']!;
    final p = withMama.bundle.projectFloorPoint(
      spot.x,
      spot.y,
      block: TownTimeBlock.midday,
    );
    final x = p.x.round(), y = p.y.round();
    // beside the feet: the 3D floor, in shadow
    final darkWith =
        _lum(withMama.pix, x - 28, x - 16, y - 3, y + 6, stride: 1260) +
        _lum(withMama.pix, x + 16, x + 28, y - 3, y + 6, stride: 1260);
    final darkWithout =
        _lum(without.pix, x - 28, x - 16, y - 3, y + 6, stride: 1260) +
        _lum(without.pix, x + 16, x + 28, y - 3, y + 6, stride: 1260);
    expect(darkWith, lessThan(darkWithout));
  });

  for (final animal in const ['ani_dog', 'ani_cat']) {
    test(
      'an NPC with the $animal body is drawn as the Meshy animal, not as a person',
      () async {
        final npc = TownNpc(
          id: 'pet_x',
          name: 'Pet',
          role: 'pet',
          appearance: CharacterAppearance(
            bodyId: animal,
            skinToneId: 'skin_tan',
            hairId: 'hair_short_messy',
            hairColorId: 'hair_black',
            accentColorId: 'accent_navy',
          ),
        );
        final realHome = content.rooms['home_living']!;
        final room = TownRoomLayout(
          id: 'test_2d_home_living',
          buildingId: realHome.buildingId,
          level: realHome.level,
          sizeW: realHome.sizeW,
          sizeH: realHome.sizeH,
          spots: {...realHome.spots, 'pet_x': (x: 150.0, y: 290.0)},
          touchAreas: realHome.touchAreas,
          signAnchors: realHome.signAnchors,
          walkablePolygon: realHome.walkablePolygon,
          dynamicOverlays: realHome.dynamicOverlays,
        );
        final withPet = await renderRoomAsync(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.midday,
          cast: const [],
          extraNpcs: {'pet_x': npc},
          frame: StoryFrame(1260, 1080, 1),
        );
        final without = await renderRoomAsync(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.midday,
          cast: const [],
          reuse: withPet.bundle,
          frame: StoryFrame(1260, 1080, 1),
        );
        final size = TownPropCatalog.sizeOf(animal);
        final sprite = world.sprite(
          animal,
          height: size.height,
          width: size.width,
        )!;
        var changed = 0;
        for (var i = 0; i < withPet.pix.length; i++) {
          if (withPet.pix[i] != without.pix[i]) {
            changed++;
          }
        }
        expect(changed, greaterThan(100));
        // the animal stands as tall as the catalogue says, not as tall as a person
        expect(sprite.h, lessThan(40));
      },
    );
  }

  testWidgets(
    'the room keeps the player where they were when the world sprites arrive, even with no tick at all',
    (tester) async {
      TownWorldSpritePack.resetCacheForTest();
      final engine = FakeTownEngine();
      final services = makeRoomServices(engine: engine, reduceMotion: true);
      Widget screen(TownWorldSpritePack? w) => wrapRoom(
        TownRoomScreen(
          services: services,
          spritePack: creators,
          worldSprites: w,
        ),
      );
      await tester.pumpWidget(screen(null));
      await tester.pump();
      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      expect(state.currentVisualBundle!.hasWorldSprites, isFalse);
      await tapScenePixel(tester, 150, 300);
      final moved = state.playerPosition;
      final spawn = state.currentVisualBundle!.layout.spots['spawn']!;
      expect(
        (moved.x - spawn.x).abs() + (moved.y - spawn.y).abs(),
        greaterThan(10),
      );
      await tester.pumpWidget(screen(world));
      await tester.pump();
      expect(state.currentVisualBundle!.hasWorldSprites, isTrue);
      expect(state.playerPosition, moved);
      // the picture already shows the player there: the frame was drawn after the position was put back
      final b = state.currentVisualBundle!;
      final cam = state.currentCamera;
      final f3d = state.currentFrame3d!;
      final px = (await tester.runAsync(
        () => rasterize3dFrameForTest(
          f3d,
          width: f3d.cam[2].round(),
          height: f3d.cam[3].round(),
          cam: f3d.cam,
        ),
      ))!;
      b.renderFrame(
        frame: StoryFrame(cam[2], cam[3], 1),
        cam: cam,
        snapshot: engine.state,
        pack: services.townPack!,
        isHomeBuilding: true,
        activeFlags: state.activeVisualFlags,
        activeHomeItemToggles: const {},
        playerX: moved.x,
        playerY: moved.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
      );
      final out = (await tester.runAsync(
        () => rasterize3dFrameForTest(
          b.last3dFrame!,
          width: cam[2],
          height: cam[3],
          cam: cam,
        ),
      ))!;
      var same = 0;
      for (var i = 0; i < px.length && i < out.length; i++) {
        if (px[i] == out[i]) same++;
      }
      expect(same / px.length, greaterThan(.9));
      expect(CreatorCatalog.defaultKidAppearance.bodyId, isNotEmpty);
      expect(TownRoomFx.kidScale, .8);
      expect(pictureW, 240);
    },
  );

  test('smoke: every 3D room builds in all five time blocks', () async {
    for (final id in content.rooms.keys) {
      final lay = content.rooms[id]!;
      for (final block in TownTimeBlock.values) {
        final r = await renderRoomAsync(
          content: content,
          room: lay,
          world: world,
          creators: creators,
          block: block,
          frame: StoryFrame(lay.sizeW, lay.sizeH, 1),
        );
        expect(r.pix.length, lay.sizeW * lay.sizeH, reason: '$id $block');
        expect(r.bundle.is3dRoom, isTrue, reason: '$id $block');
      }
    }
  });
}
