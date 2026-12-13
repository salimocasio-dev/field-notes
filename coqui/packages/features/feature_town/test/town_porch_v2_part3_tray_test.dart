import 'dart:io';

import 'package:feature_town/src/town_point_pack.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack pack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    pack = loadPorchEsPack();
  });

  Future<TownRoomScreenState> pumpRoom(WidgetTester tester) async {
    const size = Size(420, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          key: UniqueKey(),
          services: makeRoomServices(
            engine: FakeTownEngine(initialState: porchSnapshot()),
            pack: pack,
            reduceMotion: true,
          ),
          spritePack: creators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: () {},
          idleNudgeDelay: const Duration(hours: 1),
        ),
        surfaceSize: size,
      ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    return state;
  }

  Future<void> tearDown(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  Finder tray() => find.byType(TownSurfaceTray);
  Finder tile(String id) => find.byKey(TownSurfaceTray.tileKey(id));

  Future<void> tapBottle(WidgetTester tester) =>
      tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
  Future<void> tapGlass(WidgetTester tester) =>
      tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
  Future<void> tapTable(WidgetTester tester) =>
      tapScenePixel(tester, 0, 0, area: PorchRoomScript.sideTableSurfaceId);

  String? heldId(TownRoomScreenState s) => s.roomHost!.heldId;

  testWidgets('a tap on a thing on the table opens the tray with its tiles', (
    tester,
  ) async {
    final state = await pumpRoom(tester);
    expect(tray(), findsNothing);
    await tapBottle(tester);
    expect(tray(), findsOneWidget);
    // Nothing was picked up yet: the tap only opened the tray.
    expect(heldId(state), isNull);
    expect(tile(PorchRoomScript.waterBottleId), findsOneWidget);
    expect(tile(PorchRoomScript.waterGlassId), findsOneWidget);
    expect(tile(PorchRoomScript.mamaJuiceId), findsOneWidget);
    // The bottle shows how many pours it has left.
    expect(
      find.descendant(
        of: tile(PorchRoomScript.waterBottleId),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    // Hands empty: no slot to put anything down in.
    expect(find.byKey(TownSurfaceTray.putDownKey), findsNothing);
    await tearDown(tester);
  });

  testWidgets('the table opens it too; a tap outside closes it, untouched', (
    tester,
  ) async {
    final state = await pumpRoom(tester);
    await tapTable(tester);
    expect(tray(), findsOneWidget);
    await tester.tapAt(const Offset(6, 450));
    await tester.pump();
    expect(tray(), findsNothing);
    expect(heldId(state), isNull);
    await tearDown(tester);
  });

  testWidgets('Esc closes the tray', (tester) async {
    await pumpRoom(tester);
    await tapBottle(tester);
    expect(tray(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tray(), findsNothing);
    await tearDown(tester);
  });

  testWidgets('pick up, pour with the glass lit, put down, each closing it', (
    tester,
  ) async {
    final state = await pumpRoom(tester);
    final host = state.roomHost!;

    // Hands empty: the bottle's tile picks it up.
    await tapBottle(tester);
    await tester.tap(tile(PorchRoomScript.waterBottleId));
    await tester.pump();
    expect(tray(), findsNothing);
    expect(heldId(state), PorchRoomScript.waterBottleId);

    // Holding the bottle: the empty glass is lit, and the slot is there.
    await tapGlass(tester);
    expect(tray(), findsOneWidget);
    final tiles = state.parts.tray.tiles(
      pack: pack,
      bundle: state.currentVisualBundle!,
    )!;
    expect(
      {for (final t in tiles) t.id: t.highlighted},
      {PorchRoomScript.waterGlassId: true, PorchRoomScript.mamaJuiceId: false},
    );
    expect(tile(PorchRoomScript.waterBottleId), findsNothing);
    expect(find.byKey(TownSurfaceTray.putDownKey), findsOneWidget);

    // Pour.
    await tester.tap(tile(PorchRoomScript.waterGlassId));
    await tester.pump();
    expect(tray(), findsNothing);
    expect(host.script.propStates[PorchRoomScript.waterGlassId], 'water');
    expect(heldId(state), PorchRoomScript.waterBottleId);

    // Put the bottle down in the slot.
    await tapTable(tester);
    expect(tray(), findsOneWidget);
    await tester.tap(find.byKey(TownSurfaceTray.putDownKey));
    await tester.pump();
    expect(tray(), findsNothing);
    expect(heldId(state), isNull);
    expect(host.script.propStates[PorchRoomScript.waterBottleId], 'pours:2');
    await tearDown(tester);
  });

  testWidgets('hands empty: the next step on the tray is lit', (tester) async {
    final state = await pumpRoom(tester);
    // The first hint is the door, which is not on the tray: nothing is lit.
    await tapBottle(tester);
    final none = state.parts.tray.tiles(
      pack: pack,
      bundle: state.currentVisualBundle!,
    )!;
    expect(none.where((t) => t.highlighted), isEmpty);
    await tester.tapAt(const Offset(6, 450));
    await tester.pump();

    // Once Abuela is out, the water bottle is what Mamá points at.
    state.roomHost!
      ..tapProp(PorchRoomScript.shuttersFixtureId)
      ..tapDoor(PorchRoomScript.livingDoorwayId);
    await tester.pump();
    await tapBottle(tester);
    final lit = state.parts.tray.tiles(
      pack: pack,
      bundle: state.currentVisualBundle!,
    )!;
    expect(
      [
        for (final t in lit)
          if (t.highlighted) t.id,
      ],
      [PorchRoomScript.waterBottleId],
    );
    await tearDown(tester);
  });

  testWidgets('a tap on something that is not on a surface acts at once', (
    tester,
  ) async {
    await pumpRoom(tester);
    await tapShutterFlank(tester);
    expect(tray(), findsNothing);
    await tearDown(tester);
  });

  testWidgets('Esc closes the word bubble, then the tray, then the drawer', (
    tester,
  ) async {
    final state = await pumpRoom(tester);
    await tapBottle(tester);
    expect(tray(), findsOneWidget);
    state.parts.wordMeaning.toggleSelectedWordMeaning(
      'puerta - door',
      selection: RoomWordSelection(
        word: 'puerta',
        meaning: 'door',
        index: 0,
        anchor: const Rect.fromLTWH(100, 700, 60, 44),
      ),
    );
    state.parts.session.itemsDrawerOpen = true;
    state.parts.host.update(() {});
    await tester.pump();
    final bubble = find.byKey(TownWordMeaningBubble.bubbleKey);
    expect(bubble, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(bubble, findsNothing);
    expect(tray(), findsOneWidget);
    expect(state.parts.session.itemsDrawerOpen, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tray(), findsNothing);
    expect(state.parts.session.itemsDrawerOpen, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(state.parts.session.itemsDrawerOpen, isFalse);
    await tearDown(tester);
  });
}
