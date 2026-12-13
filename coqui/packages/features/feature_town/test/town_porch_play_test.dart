import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

String get _porchProofOutDir {
  final override = Platform.environment['COQUI_PORCH_PROOF_DIR']?.trim();
  if (override != null && override.isNotEmpty) return override;
  return 'build/porch_proof';
}

Future<void> _loadNocheFonts() async {
  final dir = '${repoRoot().path}/coqui/packages/core/coqui_ui';
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in const ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(File('$dir/$path').readAsBytesSync()),
          ),
        );
      }
      await loader.load();
    }
  }
}

void _setProofPhoneView(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double pixelRatio = 2.0,
}) {
  tester.view.physicalSize = Size(
    size.width * pixelRatio,
    size.height * pixelRatio,
  );
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _porchPhoneHarness({
  required GlobalKey boundaryKey,
  required TownRoomScreen screen,
  Size size = const Size(390, 844),
}) => RepaintBoundary(
  key: boundaryKey,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: coquiTheme(),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsetsDirectional.only(
          top: 64,
          bottom: 96,
        ).resolve(TextDirection.ltr),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(backgroundColor: NocheColors.ground, body: screen),
      ),
    ),
  ),
);

Future<void> _exportProofIfEnabled(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  if (Platform.environment['COQUI_EXPORT_PORCH_PROOF'] != '1') return;
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  });
  expect(bytes, isNotNull);
  expect(bytes!.sublist(0, 4), [137, 80, 78, 71]);
  Directory(_porchProofOutDir).createSync(recursive: true);
  File('$_porchProofOutDir/$filename').writeAsBytesSync(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack esPack;

  setUpAll(() async {
    await _loadNocheFonts();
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
    esPack = loadPorchEsPack();
  });

  group('Room 1 Porch Play (#1021)', () {
    testWidgets(
      'accent-aware lookup, quest_lookup filtering, arrival state & door lock',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final lookup = TownWordLookup.forPack(esPack);

        // "Tómate" resolves to verb_drink_take, while "tomate" resolves to item_tomato.
        expect(lookup.lookup('Tómate')?.id, 'verb_drink_take');
        expect(lookup.lookup('tomate')?.id, 'item_tomato');
        expect(lookup.lookup('¡Hola,')?.id, 'phrase_hello');
        expect(lookup.lookup('Abuela!')?.id, 'item_grandmother');
        expect(lookup.lookup('agua.')?.id, 'item_water');
        expect(lookup.lookup('¿Dónde está?')?.id, 'phrase_where_is');
        expect(lookup.lookup('Mamá.')?.id, 'item_mom');

        // quest_lookup items are excluded from askable prop pickers.
        final frontLayout = esPack.rooms['family_house_front']!;
        final askableIds = TownA1Teacher.askableRoomProps(
          pack: esPack,
          layout: frontLayout,
        ).map((e) => e.id).toSet();
        expect(askableIds, isNot(contains('item_grandmother')));
        expect(askableIds, isNot(contains('item_thirst')));

        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: boundaryKey,
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost;
        expect(host, isNotNull);

        // Old grandparent portrait console removed; zero quest_* world signs rendered.
        expect(
          state.currentVisualBundle!.layout.touchAreas.any(
            (t) => t.id == 'ta_fh_front_grandparent',
          ),
          isFalse,
        );
        expect(find.textContaining('quest_'), findsNothing);

        // Initial Porch fixture & drink state.
        final props = host!.script.propStates;
        expect(props[PorchRoomScript.shuttersFixtureId], 'closed');
        for (final pId in PorchRoomScript.plantIds) {
          expect(props[pId], 'drooping');
        }
        expect(props[PorchRoomScript.waterBottleId], 'pours:3');
        expect(props[PorchRoomScript.waterGlassId], 'empty');
        expect(props[PorchRoomScript.mamaJuiceId], 'juice');
        expect(host.livingDoorOpen, isFalse);

        // Locked front door stays in family_house_front and plays knock_unheard.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final door = state.currentVisualBundle!.layout.doorways.firstWhere(
          (d) => d.id == PorchRoomScript.livingDoorwayId,
        );
        final doorRect = state.currentVisualBundle!.doorwayRect(door);
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();
        expect(engine.state.currentRoomId, 'family_house_front');
        expect(host.script.save()['knocked'], isTrue);

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '01_arrival_closed_shutters.png',
        );
      },
    );

    testWidgets(
      'Quest 1 & Quest 2: shutters open -> Abuela window + QuestSheet + drinks served',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(initialState: porchSnapshot());

        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: boundaryKey,
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Tap window -> opens shutters and Abuela appears at window.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        expect(
          host.script.propStates[PorchRoomScript.shuttersFixtureId],
          'open',
        );
        expect(
          host.script.npcs[PorchRoomScript.guestAbuelaId]?.location,
          'at_window',
        );

        // Open TownQuestSheet from the goal ring while Abuela is in the window.
        await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
        await tester.pumpAndSettle();
        expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '02_abuela_window_and_quest_sheet.png',
        );

        // Tapping a quest_lookup word ("Abuela") shows English gloss silently without clip playback.
        clips.played.clear();
        final abuelaWordFinder = find.descendant(
          of: find.byKey(TownQuestKeys.questSheetKey),
          matching: find.textContaining('Abuela'),
        );
        if (abuelaWordFinder.evaluate().isNotEmpty) {
          await tester.tap(abuelaWordFinder.first);
          await tester.pump();
          expect(find.byKey(TownQuestKeys.questWordMeaningKey), findsOneWidget);
          expect(clips.played, isEmpty);
        }

        // Close QuestSheet.
        await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
        await tester.pumpAndSettle();
        expect(find.byKey(TownQuestKeys.questSheetKey), findsNothing);

        // Knock / tap front door -> completes call_abuela, brings Abuela to porch, reveals everyone_thirsty.
        final door = state.currentVisualBundle!.layout.doorways.firstWhere(
          (d) => d.id == PorchRoomScript.livingDoorwayId,
        );
        final doorRect = state.currentVisualBundle!.doorwayRect(door);
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();
        expect(host.doneQuestIds, contains(PorchRoomScript.questCallAbuelaId));
        expect(
          host.script.npcs[PorchRoomScript.guestAbuelaId]?.location,
          'porch',
        );
        expect(
          host.shownQuestIds,
          contains(PorchRoomScript.questEveryoneThirstyId),
        );

        // Pour water for kid, verify held-drink pill renders & drink via HUD pill tap.
        await tapSurfaceArea(
          tester,
          'ta_fh_front_water',
          pick: PorchRoomScript.waterBottleId,
        );
        await tester.pump();
        expect(host.heldId, PorchRoomScript.waterBottleId);
        await tapSurfaceArea(
          tester,
          'porch_side_table',
          pick: PorchRoomScript.waterGlassId,
        );
        await tester.pump();
        expect(host.script.propStates[PorchRoomScript.waterGlassId], 'water');
        await tapSurfaceArea(tester, 'porch_side_table', putDown: true);
        await tester.pump();
        await tapSurfaceArea(
          tester,
          'porch_side_table',
          pick: PorchRoomScript.waterGlassId,
        );
        await tester.pump();
        expect(host.heldId, PorchRoomScript.waterGlassId);
        // A glass in hand brings the Tomar pill beside the hand badge.
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);
        expect(state.roomHost!.script.heldItem?.canDrink, isTrue);
        await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
        await tester.pump();
        expect(host.script.save()['kidDrank'], isTrue);
        await tapSurfaceArea(tester, 'porch_side_table', putDown: true);
        await tester.pump();

        // Pour water for Abuela and serve to Abuela; give juice to Mamá.
        await tapSurfaceArea(
          tester,
          'ta_fh_front_water',
          pick: PorchRoomScript.waterBottleId,
        );
        await tester.pump();
        await tapSurfaceArea(
          tester,
          'porch_side_table',
          pick: PorchRoomScript.waterGlassId,
        );
        await tester.pump();
        await tapSurfaceArea(tester, 'porch_side_table', putDown: true);
        await tester.pump();
        await tapSurfaceArea(
          tester,
          'porch_side_table',
          pick: PorchRoomScript.waterGlassId,
        );
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('abuela')));
        await tester.pump();
        expect(host.script.save()['abuelaGotWater'], isTrue);

        await tapSurfaceArea(
          tester,
          'ta_fh_front_juice',
          pick: PorchRoomScript.mamaJuiceId,
        );
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        expect(host.script.save()['mamaGotJuice'], isTrue);

        // Sit on bistro chair -> completes everyone_thirsty and unlocks door_to_living.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        await tester.pump();
        expect(host.script.save()['kidSat'], isTrue);
        expect(
          host.doneQuestIds,
          contains(PorchRoomScript.questEveryoneThirstyId),
        );
        expect(host.livingDoorOpen, isTrue);

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '03_all_drinks_served_porch.png',
        );
      },
    );

    testWidgets(
      'Quest 2 guard: drinking Mamá juice before serving is caught and cannot soft-lock',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(initialState: porchSnapshot());

        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: boundaryKey,
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Complete Quest 1 so Quest 2 (everyone_thirsty) is active.
        host
          ..tapProp(PorchRoomScript.shuttersFixtureId)
          ..tapDoor(PorchRoomScript.livingDoorwayId);
        await tester.pump();
        expect(
          host.shownQuestIds,
          contains(PorchRoomScript.questEveryoneThirstyId),
        );

        // 1. Drinking Mamá's juice before serving it is caught: the juice
        // stays full and stays in the hand.
        expect(host.tapProp(PorchRoomScript.mamaJuiceId), isTrue);
        expect(host.drinkHeld(), isFalse);
        expect(host.script.propStates[PorchRoomScript.mamaJuiceId], 'held');
        expect(host.heldId, PorchRoomScript.mamaJuiceId);
        expect(host.script.heldItem?.liquidId, 'juice');
        expect(
          host.script.playerCosmetics,
          isNot(contains(PorchRoomScript.cosmeticJuiceMoustache)),
        );
        expect(
          host.script.npcs[PorchRoomScript.companionMamaId]?.pose,
          'scolding_warm',
        );
        // The lines play one after another through the audio channel, a gap
        // apart, so the last one shows after the gaps.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 600));
        }
        final catchAlert = esPack.dialogueRules.singleWhere(
          (r) =>
              r.criteria['event'] == 'quest' &&
              r.criteria['room'] == 'family_house_front' &&
              r.criteria['beat'] == 'mama_catches_alert',
        );
        expect(state.companionPokeText, catchAlert.template);
        expect(find.byKey(TownRoomKeys.companionWarmBannerKey), findsOneWidget);

        // 2. The screen offers no way to drink it: no drink pill, and a tap
        // on the kid does nothing.
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);
        expect(state.roomHost!.script.heldItem?.canDrink, isFalse);
        expectNoRemovedHud();
        final clearPorch = state.currentVisualBundle!.projectFloorPoint(
          108,
          260,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, clearPorch.x, clearPorch.y);
        await tester.pump();

        final kid3d = state.currentVisualBundle!.projectFloorPoint(
          state.playerPosition.x,
          state.playerPosition.y,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, kid3d.x, kid3d.y - 40);
        await tester.pump();

        expect(host.heldId, PorchRoomScript.mamaJuiceId);
        expect(host.script.heldItem?.liquidId, 'juice');
        expect(
          host.script.playerCosmetics,
          isNot(contains(PorchRoomScript.cosmeticJuiceMoustache)),
        );

        // 3. Serving everyone still completes everyone_thirsty and opens the
        // living room door. Taking the bottle puts the juice down.
        takeFullGlass(host);
        host
          ..drinkHeld()
          ..tapProp(PorchRoomScript.sideTableSurfaceId)
          ..tapProp(PorchRoomScript.mamaJuiceId);
        expect(host.tapNpc(PorchRoomScript.companionMamaId), isTrue);
        expect(host.script.save()['mamaGotJuice'], isTrue);
        takeFullGlass(host);
        host
          ..tapNpc(PorchRoomScript.guestAbuelaId)
          ..tapChair(PorchRoomScript.kidChairFixtureId);
        await tester.pump();

        expect(
          host.doneQuestIds,
          contains(PorchRoomScript.questEveryoneThirstyId),
        );
        expect(host.livingDoorOpen, isTrue);
      },
    );

    testWidgets(
      'Quest 3, Quest 5 & Quest 6: 4 blooming plants, shutter prank + Mamá busy note, and entering house',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());

        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: boundaryKey,
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Advance cleanly to post-Quest 2 state.
        playPorchThroughThirst(host);
        await tester.pump();

        // Open shutters -> Mamá chats at the window (music note active).
        host.tapProp(PorchRoomScript.shuttersFixtureId);
        await tester.pump();
        expect(
          host.script.npcs[PorchRoomScript.companionMamaId]?.showsMusicNote,
          isTrue,
        );

        // Water all 4 drooping plants while Mamá stays busy, refilling the
        // bottle from Abuela when it is empty.
        host.tapProp(PorchRoomScript.waterBottleId);
        for (final pId in PorchRoomScript.plantIds) {
          if (host.script.heldItem?.poursLeft == 0) {
            host.tapNpc(PorchRoomScript.guestAbuelaId);
          }
          host.tapProp(pId);
        }
        host.tapProp(PorchRoomScript.sideTableSurfaceId);
        expect(
          host.doneQuestIds,
          contains(PorchRoomScript.questThirstyPlantsId),
        );
        for (final pId in PorchRoomScript.plantIds) {
          expect(host.script.propStates[pId], 'blooming');
        }
        await tester.pump();

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '04_plants_blooming_mama_busy_note.png',
        );

        // Shutter Prank: slam 1 (caught), slam 2 (Mamá gives up and comes
        // back), reopen -> Quest 5 done.
        host
          ..tapProp(PorchRoomScript.shuttersFixtureId)
          ..tapProp(PorchRoomScript.shuttersFixtureId);
        expect(host.script.save()['slams'], 2);
        host.tapProp(PorchRoomScript.shuttersFixtureId);
        expect(
          host.doneQuestIds,
          contains(PorchRoomScript.questShutterPrankId),
        );
        await tester.pump();

        // Check QuestSheet displays completed checkmarks & strikethroughs cleanly.
        await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            TownQuestKeys.questCheckKey(PorchRoomScript.questThirstyPlantsId),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            TownQuestKeys.questStrikeKey(PorchRoomScript.questShutterPrankId),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
        await tester.pumpAndSettle();
        expect(find.byKey(TownQuestKeys.questSheetKey), findsNothing);
        expect(host.livingDoorOpen, isTrue);

        // Enter unlocked living room -> completes Quest 6 (enter_house).
        await tapScenePixel(
          tester,
          0,
          0,
          area: PorchRoomScript.livingDoorwayId,
        );
        await tester.pump();
        final travelCmds = engine.commands.whereType<TravelTo>().toList();
        expect(travelCmds, isNotEmpty);
        expect(travelCmds.last.roomId, 'family_house_living');
      },
    );

    testWidgets(
      'Quest 4: juice prank moustache, 360px 2-row caption check, & worldFlags persistence',
      (tester) async {
        _setProofPhoneView(tester, size: const Size(360, 844));
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final townStore = FakeKeyValueStore();
        final engine = FakeTownEngine(initialState: porchSnapshot());

        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: boundaryKey,
            size: const Size(360, 844),
            screen: TownRoomScreen(
              key: const ValueKey('porch_prank_first'),
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                townStore: townStore,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost!;

        // Complete Quests 1 & 2, then open shutters so Mamá chats while the
        // kid steals the juice.
        playPorchThroughThirst(host);
        host.tapProp(PorchRoomScript.shuttersFixtureId);

        // Steal Mamá's orange juice, drink via held pill, put glass back -> orange moustache!
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapSurfaceArea(
          tester,
          'ta_fh_front_juice',
          pick: PorchRoomScript.mamaJuiceId,
        );
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);
        expect(state.roomHost!.script.heldItem?.canDrink, isTrue);
        state.parts.bridge.actInRoom((h) => h.drinkHeld(), sparkle: true);
        await tester.pump();
        expect(
          host.script.playerCosmetics,
          contains(PorchRoomScript.cosmeticJuiceMoustache),
        );

        await tapSurfaceArea(tester, 'porch_side_table', putDown: true);
        await tester.pump();
        // Step forward onto open porch tiles so the kid's orange moustache is unobstructed in close-up.
        final clearPorch = state.currentVisualBundle!.projectFloorPoint(
          108,
          260,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, clearPorch.x, clearPorch.y);
        await tester.pump();
        // Mamá is still at the window, so she has not seen it. Two slams
        // bring her back to look.
        expect(
          host.doneQuestIds,
          isNot(contains(PorchRoomScript.questMamaJuicePrankId)),
        );
        await tapShutterFlank(tester);
        await tapShutterFlank(tester);
        // Her second line comes after the audio channel's gap.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        state.setCameraZoom(2, pin: true);
        await tester.pump();
        expect(
          host.doneQuestIds,
          contains(PorchRoomScript.questMamaJuicePrankId),
        );
        // QuestCard no longer auto-marks words on quest completion.
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['item_juice']!,
          ),
          isFalse,
        );
        expect(
          host.script.npcs[PorchRoomScript.companionMamaId]?.pose,
          'laughing',
        );
        expect(find.byKey(TownRoomKeys.companionWarmBannerKey), findsOneWidget);

        // Confirm Mamá's caption at 360px phone width fits cleanly within <= 2 rows.
        final bannerBox = tester.renderObject<RenderBox>(
          find.byKey(TownRoomKeys.companionWarmBannerKey),
        );
        expect(bannerBox.size.height, lessThan(96.0));

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '05_kid_orange_moustache.png',
        );

        // Rebuild screen cleanly from persisted worldFlags -> state survives teardown/recreate.
        await tester.pumpWidget(
          _porchPhoneHarness(
            boundaryKey: GlobalKey(),
            size: const Size(360, 844),
            screen: TownRoomScreen(
              key: const ValueKey('porch_prank_restored'),
              services: makeRoomServices(
                engine: FakeTownEngine(initialState: porchSnapshot()),
                pack: esPack,
                clips: clips,
                progress: progress,
                townStore: townStore,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();
        final restoredState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final restored = restoredState.roomHost!;
        expect(
          restored.script.playerCosmetics,
          contains(PorchRoomScript.cosmeticJuiceMoustache),
        );
        expect(
          restored.doneQuestIds,
          contains(PorchRoomScript.questMamaJuicePrankId),
        );
        expect(restored.livingDoorOpen, isTrue);
      },
    );

    test('juice moustache sits on upper lip and quest prop thumbnails are distinct', () {
      const w = 144;
      const h = 192;
      const headX = 72.0;
      const headY = 48.0;
      const headR = 18.0;
      final px = Uint32List(w * h);
      TownRoomArt.paintJuiceMoustache(
        px,
        w: w,
        h: h,
        headX: headX,
        headY: headY,
        headRadiusPx: headR,
      );
      final eyeBandY = (headY + headR * 0.34).round();
      final lipBandY = (headY + headR * 0.68).round();
      final eyeRowHasJuice = List.generate(
        w,
        (x) => px[eyeBandY * w + x] != 0,
      ).any((v) => v);
      final lipRowHasJuice = List.generate(
        w,
        (x) => px[lipBandY * w + x] != 0,
      ).any((v) => v);
      expect(eyeRowHasJuice, isFalse);
      expect(lipRowHasJuice, isTrue);

      final fallback = TownRoomArt.buildItemIconSprite(
        TownItem(
          id: 'item_unknown_fallback_probe',
          lemma: 'probe',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          area: NeedArea.lonely,
        ),
      );
      const questIds = [
        'item_door',
        'item_window',
        'item_plant',
        'item_house',
        'item_grandmother',
        'item_grandparent',
        'item_juice',
        'item_water',
      ];
      final icons = TownItemIcons(esPack.items, world);
      final signatures = <String>{};
      for (final id in questIds) {
        final item =
            esPack.items[id] ??
            TownItem(
              id: id,
              lemma: id,
              kind: ItemKind.word,
              level: CefrLevel.a1,
              area: NeedArea.lonely,
            );
        final built = TownRoomArt.buildItemIconSprite(item);
        expect(built.w, 18);
        expect(built.h, 18);
        expect(built.px, isNot(equals(fallback.px)));
        if (id != 'item_grandparent') {
          signatures.add(built.px.join(','));
        }
        if (esPack.items.containsKey(id)) {
          final resolved = icons[id]!;
          expect(resolved.w, 18);
          expect(resolved.h, 18);
          expect(resolved.px, isNot(equals(fallback.px)));
        }
      }
      expect(signatures.length, 7);
    });
  });
}
