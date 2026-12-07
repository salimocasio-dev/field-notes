import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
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
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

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

FakeTownPack _loadPorchEsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      TownDialogueRule.fromJson(r as Map<String, dynamic>),
  ];
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: rules,
    signs: signs,
  );
}

TownSnapshot _porchSnapshot({String roomId = 'family_house_front'}) =>
    TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: CefrLevel.a1,
      money: 20,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {
        'family_house',
        'grocery_store',
        'town_square',
      },
    );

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
    esPack = _loadPorchEsPack();
  });

  group('Room 1 Porch Play (#1021)', () {
    testWidgets(
      'accent-aware lookup, quest_lookup filtering, arrival state & door lock',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: _porchSnapshot());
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
        final ctrl = state.roomPlayController;
        expect(ctrl, isNotNull);

        // Old grandparent portrait console removed; zero quest_* world signs rendered.
        expect(
          state.currentVisualBundle!.layout.touchAreas.any(
            (t) => t.id == 'ta_fh_front_grandparent',
          ),
          isFalse,
        );
        expect(find.textContaining('quest_'), findsNothing);

        // Initial Porch fixture & drink state.
        final snap = ctrl!.snapshot;
        expect(
          snap.fixtures[TownPorchScript.shuttersFixtureId]?.state,
          'closed',
        );
        for (final pId in TownPorchScript.plantIds) {
          expect(snap.fixtures[pId]?.state, 'drooping');
        }
        expect(snap.things[TownPorchScript.waterBottleId]?.poursLeft, 3);
        expect(snap.things[TownPorchScript.waterGlassId]?.liquidId, isNull);
        expect(snap.things[TownPorchScript.mamaJuiceId]?.liquidId, 'juice');
        expect(snap.isGatedDoorwayUnlocked, isFalse);

        // Locked front door stays in family_house_front and plays knock_unheard.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final door = state.currentVisualBundle!.layout.doorways.firstWhere(
          (d) => d.id == TownPorchScript.livingDoorwayId,
        );
        final doorRect = state.currentVisualBundle!.doorwayRect(door);
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();
        expect(engine.state.currentRoomId, 'family_house_front');
        expect(ctrl.snapshot.flags['knocked_front_door'], isTrue);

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
        final engine = FakeTownEngine(initialState: _porchSnapshot());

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
        final ctrl = state.roomPlayController!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Tap window -> opens shutters and Abuela appears at window.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        expect(
          ctrl.snapshot.fixtures[TownPorchScript.shuttersFixtureId]?.state,
          'open',
        );
        expect(
          ctrl.snapshot.guests[TownPorchScript.guestAbuelaId]?.location,
          'at_window',
        );

        // Open TownQuestSheet from HUD button while Abuela is in the open window.
        await tester.tap(find.byKey(TownQuestKeys.questButtonKey));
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
          (d) => d.id == TownPorchScript.livingDoorwayId,
        );
        final doorRect = state.currentVisualBundle!.doorwayRect(door);
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();
        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questCallAbuelaId),
        );
        expect(
          ctrl.snapshot.guests[TownPorchScript.guestAbuelaId]?.location,
          'porch',
        );
        expect(
          ctrl.snapshot.revealedQuestIds,
          contains(TownPorchScript.questEveryoneThirstyId),
        );

        // Pour water for kid, verify held-drink pill renders & drink via HUD pill tap.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
        await tester.pump();
        expect(ctrl.snapshot.heldThingId, TownPorchScript.waterBottleId);
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        expect(
          ctrl.snapshot.things[TownPorchScript.waterGlassId]?.liquidId,
          'water',
        );
        await tapScenePixel(tester, 0, 0, area: 'porch_side_table');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        expect(ctrl.snapshot.heldThingId, TownPorchScript.waterGlassId);
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);

        await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
        await tester.pump();
        expect(ctrl.snapshot.flags['kid_drank_water'], isTrue);
        await tapScenePixel(tester, 0, 0, area: 'porch_side_table');
        await tester.pump();

        // Pour water for Abuela and serve to Abuela; give juice to Mamá.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'porch_side_table');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('abuela')));
        await tester.pump();
        expect(ctrl.snapshot.flags['abuela_got_water'], isTrue);

        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_juice');
        await tester.pump();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        expect(ctrl.snapshot.flags['mama_got_juice'], isTrue);

        // Sit on bistro chair -> completes everyone_thirsty and unlocks door_to_living.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        await tester.pump();
        expect(ctrl.snapshot.flags['kid_sat_porch'], isTrue);
        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questEveryoneThirstyId),
        );
        expect(ctrl.snapshot.isGatedDoorwayUnlocked, isTrue);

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
        final engine = FakeTownEngine(initialState: _porchSnapshot());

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
        final ctrl = state.roomPlayController!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Complete Quest 1 so Quest 2 (everyone_thirsty) is active.
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        ctrl.useFixture(TownPorchScript.doorFixtureId);
        await tester.pump();
        expect(
          ctrl.snapshot.revealedQuestIds,
          contains(TownPorchScript.questEveryoneThirstyId),
        );

        // 1. Direct controller call: picking up and drinking Mamá's juice before serving is caught.
        expect(
          ctrl.takeThing(TownPorchScript.mamaJuiceId).outcome,
          TownPlayActionOutcome.succeeded,
        );
        final directDrink = ctrl.drinkHeld();
        expect(directDrink.outcome, TownPlayActionOutcome.caughtByMama);
        expect(directDrink.spokenBeats.last.lineKey, 'mama_catches_alert');
        expect(
          ctrl.snapshot.things[TownPorchScript.mamaJuiceId]?.liquidId,
          'juice',
        );
        expect(ctrl.snapshot.heldThingId, isNull);
        expect(
          ctrl.snapshot.things[TownPorchScript.mamaJuiceId]?.surfaceId,
          TownPorchScript.sideTableSurfaceId,
        );
        expect(
          ctrl.snapshot.activeCosmetics,
          isNot(contains(TownPorchScript.cosmeticJuiceMoustache)),
        );
        expect(ctrl.snapshot.mama.pose, 'scolding_warm');

        // 2. UI tap on kid's own sprite while holding Mamá's juice is also caught with Mamá's warm reaction.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_juice');
        await tester.pump();
        expect(ctrl.snapshot.heldThingId, TownPorchScript.mamaJuiceId);
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);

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

        expect(
          ctrl.snapshot.things[TownPorchScript.mamaJuiceId]?.liquidId,
          'juice',
        );
        expect(ctrl.snapshot.heldThingId, isNull);
        expect(
          ctrl.snapshot.things[TownPorchScript.mamaJuiceId]?.surfaceId,
          TownPorchScript.sideTableSurfaceId,
        );
        expect(
          ctrl.snapshot.activeCosmetics,
          isNot(contains(TownPorchScript.cosmeticJuiceMoustache)),
        );
        expect(ctrl.snapshot.mama.pose, 'scolding_warm');
        // The lines play one after another through the audio channel, a gap
        // apart, so the last one shows after the gaps.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(state.companionPokeText, '¡Oye! Por aquí.');
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );

        // 3. Serving Mamá her juice and completing everyone_thirsty still unlocks door_to_living.
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.drinkHeld();
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.mamaJuiceId);
        expect(
          ctrl.giveHeldToNpc(TownPorchScript.companionMamaId).outcome,
          TownPlayActionOutcome.succeeded,
        );
        expect(ctrl.snapshot.flags['mama_got_juice'], isTrue);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.giveHeldToNpc(TownPorchScript.guestAbuelaId);
        ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        await tester.pump();

        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questEveryoneThirstyId),
        );
        expect(ctrl.snapshot.isGatedDoorwayUnlocked, isTrue);
      },
    );

    testWidgets(
      'Quest 3, Quest 5 & Quest 6: 4 blooming plants, shutter prank + Mamá busy note, and entering house',
      (tester) async {
        _setProofPhoneView(tester);
        final boundaryKey = GlobalKey();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: _porchSnapshot());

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
        final ctrl = state.roomPlayController!;
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Advance cleanly to post-Quest 2 state.
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        ctrl.useFixture(TownPorchScript.doorFixtureId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.drinkHeld();
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.mamaJuiceId);
        ctrl.giveHeldToNpc(TownPorchScript.companionMamaId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.giveHeldToNpc(TownPorchScript.guestAbuelaId);
        ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        await tester.pump();

        // Open shutters -> Mamá goes busy chatting at window (music note indicator active).
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        await tester.pump();
        expect(ctrl.snapshot.mama.mode, TownMamaMode.busy);

        // Water all 4 drooping plants while Mamá stays busy, refilling bottle from Abuela when empty.
        ctrl.takeThing(TownPorchScript.waterBottleId);
        for (final pId in TownPorchScript.plantIds) {
          if (ctrl.snapshot.things[TownPorchScript.waterBottleId]?.poursLeft ==
              0) {
            ctrl.giveHeldToNpc(TownPorchScript.guestAbuelaId);
          }
          ctrl.pourOntoFixture(pId);
        }
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questThirstyPlantsId),
        );
        for (final pId in TownPorchScript.plantIds) {
          expect(ctrl.snapshot.fixtures[pId]?.state, 'blooming');
        }
        await tester.pump();

        await _exportProofIfEnabled(
          tester,
          boundaryKey,
          '04_plants_blooming_mama_busy_note.png',
        );

        // Shutter Prank: slam 1 (caught), slam 2 (Mamá gives up -> returns), reopen -> Quest 5 done.
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        expect(ctrl.snapshot.flags['shutter_prank_closed_twice'], isTrue);
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questShutterPrankId),
        );

        // Check QuestSheet displays completed checkmarks & strikethroughs cleanly.
        await tester.tap(find.byKey(TownQuestKeys.questButtonKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            TownQuestKeys.questCheckKey(TownPorchScript.questThirstyPlantsId),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            TownQuestKeys.questStrikeKey(TownPorchScript.questShutterPrankId),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
        await tester.pumpAndSettle();
        expect(find.byKey(TownQuestKeys.questSheetKey), findsNothing);
        expect(ctrl.snapshot.isGatedDoorwayUnlocked, isTrue);

        // Enter unlocked living room -> completes Quest 6 (enter_house).
        await tapScenePixel(
          tester,
          0,
          0,
          area: TownPorchScript.livingDoorwayId,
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
        final engine = FakeTownEngine(initialState: _porchSnapshot());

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
        final ctrl = state.roomPlayController!;

        // Complete Quests 1 & 2, then open shutters so Mamá chats while kid steals juice.
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        ctrl.useFixture(TownPorchScript.doorFixtureId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.drinkHeld();
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.mamaJuiceId);
        ctrl.giveHeldToNpc(TownPorchScript.companionMamaId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.giveHeldToNpc(TownPorchScript.guestAbuelaId);
        ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);

        // Steal Mamá's orange juice, drink via held pill, put glass back -> orange moustache!
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_juice');
        await tester.pump();
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);
        await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
        await tester.pump();
        expect(
          ctrl.snapshot.activeCosmetics,
          contains(TownPorchScript.cosmeticJuiceMoustache),
        );

        await tapScenePixel(tester, 0, 0, area: 'porch_side_table');
        await tester.pump();
        // Step forward onto open porch tiles so the kid's orange moustache is unobstructed in close-up.
        final clearPorch = state.currentVisualBundle!.projectFloorPoint(
          108,
          260,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, clearPorch.x, clearPorch.y);
        await tester.pump();
        state.setCameraZoom(2, pin: true);
        await tester.pump();
        expect(
          ctrl.snapshot.doneQuestIds,
          contains(TownPorchScript.questMamaJuicePrankId),
        );
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['item_juice']!,
          ),
          isTrue,
        );
        expect(ctrl.snapshot.mama.pose, 'laughing');
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );

        // Confirm Mamá's caption at 360px phone width fits cleanly within <= 2 rows.
        final bannerBox = tester.renderObject<RenderBox>(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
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
                engine: FakeTownEngine(initialState: _porchSnapshot()),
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
        final restored = restoredState.roomPlayController!;
        expect(
          restored.snapshot.activeCosmetics,
          contains(TownPorchScript.cosmeticJuiceMoustache),
        );
        expect(
          restored.snapshot.doneQuestIds,
          contains(TownPorchScript.questMamaJuicePrankId),
        );
        expect(restored.snapshot.isGatedDoorwayUnlocked, isTrue);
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
