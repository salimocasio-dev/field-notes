import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_point_pack.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart' show TownPicRect;
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

const _porchId = 'family_house_front';

class _LanguageSelection extends Fake implements ProgressStoreCollection {
  @override
  String currentLanguageCode = 'es';
}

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

  /// A room screen on its own, with the pieces a test reads.
  Future<TownRoomScreenState> pumpRoom(
    WidgetTester tester, {
    Size size = const Size(420, 900),
    String roomId = _porchId,
    TownPack? overridePack,
    FakeClipPlayer? clips,
    void Function()? onOpenMap,
    bool reduceMotion = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          key: UniqueKey(),
          services: makeRoomServices(
            engine: FakeTownEngine(initialState: porchSnapshot(roomId: roomId)),
            pack: overridePack ?? pack,
            clips: clips,
            reduceMotion: reduceMotion,
          ),
          spritePack: creators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: onOpenMap ?? () {},
        ),
        surfaceSize: size,
      ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    await _settleLines(tester);
    return state;
  }

  Future<void> tearDown(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  TownGoalRingButton ring(WidgetTester tester) =>
      tester.widget<TownGoalRingButton>(find.byKey(TownRoomKeys.goalRingKey));

  group('the room tells the shell when it is a room', () {
    Future<(TownEntryScreen, List<bool>)> pumpEntry(
      WidgetTester tester, {
      FakeKeyValueStore? townStore,
      FakeProgressStore? progress,
      ProgressStoreCollection? progressStores,
      TownSnapshot? initialState,
    }) async {
      setPhoneViewport(tester);
      final store = townStore ?? FakeKeyValueStore();
      final reports = <bool>[];
      final engine = FakeTownEngine(
        initialState: initialState ?? porchSnapshot(),
      );
      addTearDown(engine.dispose);
      final services = makeRoomServices(
        engine: engine,
        pack: pack,
        townStore: store,
        progress: progress,
        progressStores: progressStores,
        reduceMotion: true,
        onTownRoomModeChanged: reports.add,
      );
      if (townStore == null) {
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: _porchId,
        );
      }
      final entry = TownEntryScreen(
        services: services,
        spritePack: creators,
        worldSprites: world,
      );
      await tester.pumpWidget(wrapRoom(entry));
      await tester.pump();
      return (entry, reports);
    }

    testWidgets('reloading Town restores the map until returning to the room', (
      tester,
    ) async {
      final store = FakeKeyValueStore();
      final (_, firstReports) = await pumpEntry(tester, townStore: store);
      await tapWidget(
        tester,
        find.byKey(CharacterCreatorScreen.confirmButtonKey),
      );
      expect(find.byType(TownRoomScreen), findsOneWidget);
      await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
      expect(find.byType(TownMapScreen), findsOneWidget);
      expect(firstReports, [true, false]);
      await tearDown(tester);

      // Start the fresh engine elsewhere so only the save can supply the porch.
      final (entry, mapReports) = await pumpEntry(
        tester,
        townStore: store,
        initialState: FakeTownEngine.defaultSnapshot(),
      );
      expect(mapReports, isNot(contains(true)));
      expect(find.byType(TownMapScreen), findsOneWidget);
      await tapWidget(tester, find.byKey(TownMapKeys.backToRoomKey));
      expect(find.byType(TownRoomScreen), findsOneWidget);
      final room = entry.services.townEngine!.state;
      expect(room.currentBuildingId, 'family_house');
      expect(room.currentRoomId, _porchId);
      expect(mapReports, [true]);
      await tearDown(tester);

      final (_, roomReports) = await pumpEntry(tester, townStore: store);
      expect(find.byType(TownRoomScreen), findsOneWidget);
      expect(roomReports, [true]);
      await tearDown(tester);
    });

    testWidgets('creator and grow-up take priority over a remembered map', (
      tester,
    ) async {
      final store = FakeKeyValueStore();
      await TownSaveStore.persistMapOpen(store, true);
      await pumpEntry(tester, townStore: store);
      expect(find.byType(CharacterCreatorScreen), findsOneWidget);
      await tapWidget(
        tester,
        find.byKey(CharacterCreatorScreen.confirmButtonKey),
      );
      expect(TownSaveStore.isMapOpen(store), isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(TownSaveStore.isMapOpen(store), isTrue);
      await tearDown(tester);

      await pumpEntry(
        tester,
        townStore: store,
        progress: FakeProgressStore()..markA1Done(),
      );
      expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
      await tapWidget(tester, find.byKey(TownEntryScreen.growUpBackKey));
      expect(find.byType(TownRoomScreen), findsOneWidget);
      expect(TownSaveStore.isMapOpen(store), isFalse);
      await tearDown(tester);
    });

    testWidgets('a pack switch leaves its map and sends no stale room report', (
      tester,
    ) async {
      final selection = _LanguageSelection();
      final store = FakeKeyValueStore();
      await pumpEntry(tester, townStore: store, progressStores: selection);
      await tapWidget(
        tester,
        find.byKey(CharacterCreatorScreen.confirmButtonKey),
      );
      await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
      expect(TownSaveStore.isMapOpen(store), isTrue);
      selection.currentLanguageCode = 'fr';
      await tearDown(tester);
      expect(TownSaveStore.isMapOpen(store), isFalse);

      selection.currentLanguageCode = 'es';
      final (_, reports) = await pumpEntry(
        tester,
        townStore: store,
        progressStores: selection,
      );
      expect(reports, [true]);
      selection.currentLanguageCode = 'fr';
      await tearDown(tester);
      expect(reports, [true], reason: 'the host already reset the old room');
    });

    testWidgets('true in a room, false at the map, true back, no repeats', (
      tester,
    ) async {
      final (_, reports) = await pumpEntry(tester);
      expect(find.byType(TownRoomScreen), findsOneWidget);
      expect(reports, [true]);

      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(reports, [true], reason: 'a rebuild reports nothing');

      await tester.tap(find.byKey(TownRoomKeys.mapButtonKey));
      await tester.pump();
      await tester.pump();
      expect(find.byType(TownMapScreen), findsOneWidget);
      expect(reports, [true, false]);
      // No back handler of the Town's own on the map.
      expect(
        tester
            .widgetList<PopScope>(find.byType(PopScope))
            .where((p) => !p.canPop),
        isEmpty,
      );
      await tearDown(tester);
    });

    testWidgets('leaving the screen from a room reports false once', (
      tester,
    ) async {
      final (_, reports) = await pumpEntry(tester);
      expect(reports, [true]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(reports, [true, false]);
    });

    testWidgets('the phone back in a room opens the map', (tester) async {
      final (_, reports) = await pumpEntry(tester);
      expect(
        find.byWidgetPredicate((w) => w is PopScope && !w.canPop),
        findsOneWidget,
      );
      final handled = await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
      expect(handled, isTrue);
      expect(find.byType(TownMapScreen), findsOneWidget);
      expect(find.byType(TownRoomScreen), findsNothing);
      expect(reports, [true, false]);
      await tearDown(tester);
    });
  });

  group('the porch at rest', () {
    testWidgets('only the map button and the goal ring are on the HUD', (
      tester,
    ) async {
      await pumpRoom(tester);
      expect(find.byKey(TownRoomKeys.mapButtonKey), findsOneWidget);
      expect(find.byKey(TownRoomKeys.goalRingKey), findsOneWidget);
      expectNoRemovedHud();
      expect(
        find.byType(TownRoomRoundButton),
        findsNWidgets(2),
      ); // map + caption replay
      expect(find.byType(TownGoalRingButton), findsOneWidget);
      expect(find.byType(TownNeedBadge), findsNothing);
      expect(find.byKey(TownRoomKeys.itemsDrawerToggleKey), findsNothing);
      expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);
      expect(find.text('Quests'), findsNothing);
      // One row of 48 px hit areas.
      expect(tester.getSize(find.byKey(TownRoomKeys.mapButtonKey)).height, 48);
      await tearDown(tester);
    });

    testWidgets('the goal ring counts the steps and flashes at a quest', (
      tester,
    ) async {
      final state = await pumpRoom(tester, reduceMotion: false);
      final script = state.roomHost!.script;
      final first = script.quests.first;
      expect(ring(tester).completedSteps, 0);
      expect(ring(tester).totalSteps, first.stepsTotal);
      expect(ring(tester).completed, isFalse);

      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.shuttersFixtureId),
        sparkle: true,
      );
      await tester.pump();
      expect(ring(tester).completedSteps, greaterThan(0));
      expect(ring(tester).completedSteps, lessThan(ring(tester).totalSteps));
      expect(ring(tester).completed, isFalse);

      state.parts.bridge.actInRoom(
        (h) => h.tapDoor(PorchRoomScript.livingDoorwayId),
        sparkle: true,
      );
      await tester.pump();
      // The finished quest is shown full and green for a moment.
      expect(ring(tester).completed, isTrue);
      expect(ring(tester).completedSteps, ring(tester).totalSteps);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(TownGoalRingButton.haloKey), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(ring(tester).completed, isFalse);
      // The ring now shows the next quest.
      expect(ring(tester).completedSteps, 0);
      expectNoRemovedHud();
      await tearDown(tester);
    });

    testWidgets(
      'the ring skips a finished quest, and hides when none is open',
      (tester) async {
        final state = await pumpRoom(tester);
        final host = state.roomHost!;
        playPorchThroughThirst(host);
        state.parts.bridge.actInRoom((h) => false);
        await tester.pump();
        final shown = RoomGoalRing.primaryOf(host.script.quests, pack);
        expect(shown, isNotNull);
        expect(shown!.isDone, isFalse);
        expect(shown.id, isNot(PorchRoomScript.questEveryoneThirstyId));

        final allDone = [
          for (final q in host.script.quests)
            QuestCard(
              id: q.id,
              labelKey: q.labelKey,
              isDone: true,
              stepsDone: q.stepsTotal,
              stepsTotal: q.stepsTotal,
            ),
        ];
        expect(RoomGoalRing.primaryOf(allDone, pack), isNull);
        expect(
          RoomGoalRing.button(
            card: null,
            justDone: null,
            pack: pack,
            icons: null,
            onPressed: () {},
          ),
          isNull,
        );
        await tearDown(tester);
      },
    );

    testWidgets('El pueblo waits for the first quest', (tester) async {
      final state = await pumpRoom(tester);
      final sign = find.byKey(TownRoomKeys.doorwaySignKey('exit_to_town_map'));
      expect(sign, findsNothing);
      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.shuttersFixtureId),
      );
      state.parts.bridge.actInRoom(
        (h) => h.tapDoor(PorchRoomScript.livingDoorwayId),
      );
      await tester.pump();
      expect(state.roomHost!.script.quests.first.isDone, isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(sign, findsOneWidget);
      await tearDown(tester);
    });
  });

  group('doorway pills stay off the people', () {
    /// The stage's picture rect to a screen rect.
    Rect screenOf(WidgetTester tester, TownRoomScreenState s, TownPicRect r) {
      final cam = s.currentCamera;
      final box = tester.getRect(find.byKey(TownRoomKeys.stagePixelViewKey));
      return Rect.fromLTWH(
        box.left + (r.x - cam[0]) * box.width / cam[2],
        box.top + (r.y - cam[1]) * box.height / cam[3],
        r.w * box.width / cam[2],
        r.h * box.height / cam[3],
      );
    }

    void expectClear(WidgetTester tester, TownRoomScreenState s) {
      final people = [
        ...s.npcHitRects.values,
        ?s.parts.renderer.playerHitRect,
      ].map((r) => screenOf(tester, s, r)).toList();
      expect(people, isNotEmpty);
      final doorways = s.currentVisualBundle!.layout.doorways;
      var seen = 0;
      for (final d in doorways) {
        final sign = find.byKey(TownRoomKeys.doorwaySignKey(d.id));
        if (sign.evaluate().isEmpty) continue;
        seen++;
        final pill = tester.getRect(
          find.descendant(of: sign, matching: find.byType(DecoratedBox)).first,
        );
        for (final person in people) {
          expect(
            pill.overlaps(person),
            isFalse,
            reason: '${d.id} pill $pill covers $person',
          );
        }
      }
      expect(seen, greaterThan(0));
    }

    testWidgets('in the porch after the first quest', (tester) async {
      final state = await pumpRoom(tester);
      state.parts.bridge.actInRoom(
        (h) => h.tapProp(PorchRoomScript.shuttersFixtureId),
      );
      state.parts.bridge.actInRoom(
        (h) => h.tapDoor(PorchRoomScript.livingDoorwayId),
      );
      await tester.pump(const Duration(seconds: 4));
      expectClear(tester, state);
      await tearDown(tester);
    });

    testWidgets('in a kitchen with two people', (tester) async {
      final content = TownShotContent.load('es');
      final kitchen = content.rooms['family_house_kitchen']!;
      final cast = content.castPack(kitchen, const ['abuela', 'mama']);
      final state = await pumpRoom(
        tester,
        roomId: 'family_house_kitchen',
        overridePack: cast,
      );
      await tester.pump();
      expectClear(tester, state);
      await tearDown(tester);
    });
  });

  group('the quest sheet', () {
    testWidgets('has no title, and a picture tap makes Mamá point', (
      tester,
    ) async {
      final state = await pumpRoom(tester);
      final script = state.roomHost!.script;
      await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);
      expect(find.text('Quests'), findsNothing);
      expect(find.byKey(TownQuestKeys.questCloseButtonKey), findsOneWidget);

      final first = script.quests.first;
      final door = find.byKey(
        TownQuestKeys.questPictureKey(first.id, 'item_door'),
      );
      final window = find.byKey(
        TownQuestKeys.questPictureKey(first.id, 'item_window'),
      );
      expect(door, findsOneWidget);
      expect(tester.getSize(door).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(door).height, greaterThanOrEqualTo(48));

      await tester.tap(window);
      await tester.pumpAndSettle();
      expect(find.byKey(TownQuestKeys.questSheetKey), findsNothing);
      expect(script.highlightTargetId, PorchRoomScript.shuttersFixtureId);
      expect(
        script.npcs[PorchRoomScript.companionMamaId]!.spotId,
        PorchRoomScript.mamaWindowChatSpotId,
      );

      await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
      await tester.pumpAndSettle();
      await tester.tap(door);
      await tester.pumpAndSettle();
      expect(script.highlightTargetId, PorchRoomScript.livingDoorwayId);
      expect(
        script.npcs[PorchRoomScript.companionMamaId]!.spotId,
        PorchRoomScript.mamaDoorSpotId,
      );
      await tearDown(tester);
    });
  });

  group('on a wide screen', () {
    testWidgets('the HUD keeps to a 720 px column', (tester) async {
      await pumpRoom(tester, size: const Size(1200, 800));
      final map = tester.getRect(find.byKey(TownRoomKeys.mapButtonKey));
      final goal = tester.getRect(find.byKey(TownRoomKeys.goalRingKey));
      expect(map.left, closeTo((1200 - 720) / 2, 0.5));
      expect(goal.right, closeTo((1200 + 720) / 2, 0.5));
      await tearDown(tester);
    });

    testWidgets('a phone keeps the HUD at 12 px from the edges', (
      tester,
    ) async {
      await pumpRoom(tester);
      expect(tester.getRect(find.byKey(TownRoomKeys.mapButtonKey)).left, 12);
      expect(
        tester.getRect(find.byKey(TownRoomKeys.goalRingKey)).right,
        420 - 12,
      );
      await tearDown(tester);
    });
  });

  group('keys', () {
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    testWidgets('M opens the map; Esc with nothing open does nothing', (
      tester,
    ) async {
      var opened = 0;
      final state = await pumpRoom(tester, onOpenMap: () => opened++);
      final before = state.roomHost!.script.save();
      await press(tester, LogicalKeyboardKey.escape);
      expect(opened, 0);
      expect(state.roomHost!.script.save(), before);
      expect(tester.takeException(), isNull);
      await press(tester, LogicalKeyboardKey.keyM);
      expect(opened, 1);
      await tearDown(tester);
    });

    testWidgets('R says the last line again', (tester) async {
      final clips = FakeClipPlayer();
      final state = await pumpRoom(tester, clips: clips);
      expect(state.parts.session.lastSpokenClipId, isNotNull);
      clips.played.clear();
      await press(tester, LogicalKeyboardKey.keyR);
      await _settleLines(tester);
      expect(clips.played, isNotEmpty);
      await tearDown(tester);
    });

    testWidgets('Q and E turn the corner only where the room can turn', (
      tester,
    ) async {
      final porch = await pumpRoom(tester);
      expect(porch.currentVisualBundle!.supportsCornerTurn, isFalse);
      final corner = porch.activeRoomCorner;
      await press(tester, LogicalKeyboardKey.keyQ);
      await press(tester, LogicalKeyboardKey.keyE);
      expect(porch.activeRoomCorner, corner);
      await tearDown(tester);

      final content = TownShotContent.load('es');
      final kitchen = content.rooms['family_house_kitchen']!;
      final cast = content.castPack(kitchen, const ['abuela', 'mama']);
      final room = await pumpRoom(
        tester,
        roomId: 'family_house_kitchen',
        overridePack: cast,
      );
      expect(room.currentVisualBundle!.supportsCornerTurn, isTrue);
      final start = room.activeRoomCorner;
      await press(tester, LogicalKeyboardKey.keyE);
      expect(room.activeRoomCorner, start.rotated(1));
      await press(tester, LogicalKeyboardKey.keyQ);
      expect(room.activeRoomCorner, start);
      await tearDown(tester);
    });
  });
}

Future<void> _settleLines(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 600));
  }
}
