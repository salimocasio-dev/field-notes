import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

const String _porchId = PorchRoomScript.porchRoomId;
const String _townMapDoorwayId = 'exit_to_town_map';

/// What the room screen hands the painter as the thought-bubble wants: the
/// same expression `room_frame_renderer.dart` builds `actorWantItemIds` with.
Map<String, String> _wantsPainted(RoomScriptHost host) => {
  for (final npc in host.script.npcs.values)
    if (npc.visible && npc.wants != null) npc.npcId: npc.wants!,
};

/// The actors whose bubble is gold: the same test the stage painter applies.
Set<String> _goldPainted(RoomScriptHost host) {
  final held = host.script.heldItem?.itemId;
  return {
    for (final e in _wantsPainted(host).entries)
      if (e.value == held) e.key,
  };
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

  testWidgets('390x844: the whole porch, tap by tap, on the minimal HUD', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 2.0, 844 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = FakeKeyValueStore();
    final engine = FakeTownEngine(initialState: porchSnapshot());
    final clips = FakeClipPlayer();

    Future<void> pumpScreen(Key key, FakeTownEngine engine) async {
      await tester.pumpWidget(
        wrapRoom(
          TownRoomScreen(
            key: key,
            services: makeRoomServices(
              engine: engine,
              pack: pack,
              clips: clips,
              townStore: store,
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
          surfaceSize: const Size(390, 844),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
    }

    await pumpScreen(const ValueKey('porch_playthrough_first'), engine);
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    final host = state.roomHost!;
    state.setCameraZoom(1, pin: true);
    await tester.pump();

    TownGoalRingButton ring() =>
        tester.widget<TownGoalRingButton>(find.byKey(TownRoomKeys.goalRingKey));

    /// Lets the walk and the audio gaps finish after a tap.
    Future<void> arrive() async {
      for (
        var i = 0;
        i < 80 && (state.isWalking || state.companionTarget != null);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 75));
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
    }

    final both = {
      PorchRoomScript.companionMamaId: 'item_juice',
      PorchRoomScript.guestAbuelaId: 'item_drinking_glass',
    };

    /// After EVERY tap: the glow, the hand, the room, the goal ring, the
    /// thought bubbles, and a HUD of only the map button and the goal ring.
    /// A null [gold] skips the gold check.
    void check(
      String label, {
      required String? glow,
      required String? held,
      required (int, int) steps,
      required bool flash,
      required Map<String, String> wants,
      required Set<String>? gold,
    }) {
      expect(host.script.highlightTargetId, glow, reason: '$label: glow');
      expect(host.heldId, held, reason: '$label: hand');
      expect(engine.state.currentRoomId, _porchId, reason: '$label: room');
      expect(find.byKey(TownRoomKeys.goalRingKey), findsOneWidget);
      expect(
        (ring().completedSteps, ring().totalSteps),
        steps,
        reason: '$label: quest steps',
      );
      expect(ring().completed, flash, reason: '$label: ring flash');
      expect(_wantsPainted(host), wants, reason: '$label: thought bubbles');
      if (gold != null) {
        expect(_goldPainted(host), gold, reason: '$label: gold bubbles');
      }
      // The HUD is the map button and the goal ring, nothing else.
      expect(find.byKey(TownRoomKeys.mapButtonKey), findsOneWidget);
      expectNoRemovedHud();
      expect(find.byType(TownNeedBadge), findsNothing, reason: label);
      expect(
        find.byKey(TownRoomKeys.itemsDrawerToggleKey),
        findsNothing,
        reason: label,
      );
      expect(
        find.byKey(TownRoomKeys.heldDrinkActionKey),
        host.script.heldItem?.canDrink ?? false ? findsOneWidget : findsNothing,
        reason: '$label: Tomar only while the hand holds something drinkable',
      );
      if (!host.doneQuestIds.contains(PorchRoomScript.questCallAbuelaId)) {
        expect(
          find.byKey(TownRoomKeys.doorwaySignKey(_townMapDoorwayId)),
          findsNothing,
          reason: '$label: no El pueblo pill during quest 1',
        );
      }
    }

    Future<void> tapDoor() async {
      final door = state.currentVisualBundle!.layout.doorways.firstWhere(
        (d) => d.id == PorchRoomScript.livingDoorwayId,
      );
      final rect = state.currentVisualBundle!.doorwayRect(door);
      await tapScenePixel(tester, rect.x + rect.w / 2, rect.y + rect.h / 2);
      await arrive();
    }

    Future<void> tapArea(
      String area, {
      String? pick,
      bool putDown = false,
    }) async {
      await tapSurfaceArea(tester, area, pick: pick, putDown: putDown);
      await arrive();
    }

    /// Taps a drawn pixel of the person, as a finger on the figure would.
    Future<void> tapNpc(String id) async {
      final f = state.parts.renderer.npcDrawn[id]!;
      final sprite = f.sprite;
      final left = (f.x + .5).floor() - (sprite.w >> 1);
      final top = (f.y + .5).floor() - sprite.h;
      final y = (sprite.h * 0.4).round();
      var x = sprite.w >> 1;
      for (var dx = 0; dx < sprite.w; dx++) {
        final candidate =
            (sprite.w >> 1) + (dx.isEven ? dx ~/ 2 : -(dx + 1) ~/ 2);
        if (candidate < 0 || candidate >= sprite.w) continue;
        if ((sprite.px[y * sprite.w + candidate] >> 24) != 0) {
          x = candidate;
          break;
        }
      }
      await tapScenePixel(tester, (left + x).toDouble(), (top + y).toDouble());
      await arrive();
    }

    // ---- Opening: door and table in frame, the door glowing, Mamá leading.
    final bundle = state.currentVisualBundle!;
    final cam = state.currentCamera;
    bool inFrame(dynamic r) =>
        r != null &&
        r.x >= cam[0] - 1 &&
        r.y >= cam[1] - 1 &&
        r.x + r.w <= cam[0] + cam[2] + 1 &&
        r.y + r.h <= cam[1] + cam[3] + 1;
    expect(
      inFrame(
        bundle.projectedRectForItemOrTouchArea(
          'ta_fh_front_door',
          corner: state.activeRoomCorner,
        ),
      ),
      isTrue,
      reason: 'the door is in frame',
    );
    expect(
      inFrame(
        bundle.projectedRectForItemOrTouchArea(
          PorchRoomScript.sideTableSurfaceId,
          corner: state.activeRoomCorner,
        ),
      ),
      isTrue,
      reason: 'the table is in frame',
    );
    expect(host.script.npcs[PorchRoomScript.companionMamaId]?.visible, isTrue);
    expect(_wantsPainted(host), isEmpty, reason: 'no thought bubbles yet');
    check(
      'opening',
      glow: 'door_to_living',
      held: null,
      steps: (0, 3),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );

    await tapDoor();
    check(
      'knock',
      glow: 'porch_shutters',
      held: null,
      steps: (1, 3),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
    check(
      'window',
      glow: 'door_to_living',
      held: null,
      steps: (2, 3),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await arrive();
    await tapDoor();
    check(
      'door opens, quest 1 done',
      glow: 'porch_water_bottle',
      held: null,
      steps: (3, 3),
      flash: true,
      wants: both,
      gold: const <String>{},
    );
    await arrive();
    check(
      'settled',
      glow: 'porch_water_bottle',
      held: null,
      steps: (0, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('ta_fh_front_water', pick: PorchRoomScript.waterBottleId);
    check(
      'bottle in hand',
      glow: 'porch_water_glass',
      held: 'porch_water_bottle',
      steps: (0, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', pick: PorchRoomScript.waterGlassId);
    check(
      'poured',
      glow: 'porch_water_glass',
      held: 'porch_water_bottle',
      steps: (0, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', putDown: true);
    check(
      'bottle down',
      glow: 'porch_water_glass',
      held: null,
      steps: (0, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', pick: PorchRoomScript.waterGlassId);
    check(
      'glass in hand',
      glow: 'held_item',
      held: 'porch_water_glass',
      steps: (0, 4),
      flash: false,
      wants: both,
      gold: const <String>{'abuela'},
    );
    await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
    await tester.pump();
    check(
      'drunk',
      glow: 'porch_water_bottle',
      held: 'porch_water_glass',
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: null,
    );
    await arrive();
    await tapArea('porch_side_table', putDown: true);
    check(
      'empty glass down',
      glow: 'porch_water_bottle',
      held: null,
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('ta_fh_front_water', pick: PorchRoomScript.waterBottleId);
    check(
      'bottle again',
      glow: 'porch_water_glass',
      held: 'porch_water_bottle',
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', pick: PorchRoomScript.waterGlassId);
    check(
      'poured again',
      glow: 'porch_water_glass',
      held: 'porch_water_bottle',
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', putDown: true);
    check(
      'bottle down again',
      glow: 'porch_water_glass',
      held: null,
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: const <String>{},
    );
    await tapArea('porch_side_table', pick: PorchRoomScript.waterGlassId);
    check(
      'full glass in hand',
      glow: 'abuela',
      held: 'porch_water_glass',
      steps: (1, 4),
      flash: false,
      wants: both,
      gold: const <String>{'abuela'},
    );
    await tapNpc(PorchRoomScript.guestAbuelaId);
    check(
      'Abuela served',
      glow: 'porch_mama_juice',
      held: null,
      steps: (2, 4),
      flash: false,
      wants: {'mama': 'item_juice'},
      gold: const <String>{},
    );
    await tapArea('ta_fh_front_juice', pick: PorchRoomScript.mamaJuiceId);
    check(
      'juice in hand',
      glow: 'porch_mama_juice',
      held: 'porch_mama_juice',
      steps: (2, 4),
      flash: false,
      wants: {'mama': 'item_juice'},
      gold: const <String>{'mama'},
    );
    await tapNpc(PorchRoomScript.companionMamaId);
    check(
      'Mamá served',
      glow: 'porch_chair_kid',
      held: null,
      steps: (3, 4),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
    check(
      'sat',
      glow: 'porch_water_bottle',
      held: null,
      steps: (4, 4),
      flash: true,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tester.pump(const Duration(seconds: 4));
    await arrive();
    check(
      'sat settled',
      glow: 'porch_water_bottle',
      held: null,
      steps: (0, 4),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );

    // ---- The plants.
    await tapArea('ta_fh_front_water', pick: PorchRoomScript.waterBottleId);
    check(
      'bottle for the plants',
      glow: 'plant_window_box',
      held: 'porch_water_bottle',
      steps: (0, 4),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    const B = PorchRoomScript.waterBottleId;
    const none = <String, String>{};
    // One pour is left in the bottle: the first plant takes it.
    await tapScenePixel(tester, 0, 0, area: PorchRoomScript.plantWindowBoxId);
    check(
      'watered the window box',
      glow: PorchRoomScript.shuttersFixtureId,
      held: B,
      steps: (1, 4),
      flash: false,
      wants: none,
      gold: const <String>{},
    );
    // The bottle is dry, so Mamá points at the window for Abuela's refill.
    expect(host.script.heldItem?.poursLeft, 0);
    await tapShutterFlank(tester);
    check(
      'window open for the refill',
      glow: PorchRoomScript.guestAbuelaId,
      held: B,
      steps: (1, 4),
      flash: false,
      wants: const {PorchRoomScript.guestAbuelaId: 'item_water'},
      gold: const <String>{PorchRoomScript.guestAbuelaId},
    );
    await arrive();
    await tapNpc(PorchRoomScript.guestAbuelaId);
    check(
      'Abuela refills the bottle',
      glow: PorchRoomScript.plantBigPlanterId,
      held: B,
      steps: (1, 4),
      flash: false,
      wants: none,
      gold: const <String>{},
    );
    expect(host.script.heldItem?.poursLeft, 3);
    await tapScenePixel(tester, 0, 0, area: PorchRoomScript.plantBigPlanterId);
    check(
      'watered the big planter',
      glow: PorchRoomScript.plantSmallPot1Id,
      held: B,
      steps: (2, 4),
      flash: false,
      wants: none,
      gold: const <String>{},
    );
    await tapScenePixel(tester, 0, 0, area: PorchRoomScript.plantSmallPot1Id);
    check(
      'watered the first small pot',
      glow: PorchRoomScript.plantSmallPot2Id,
      held: B,
      steps: (3, 4),
      flash: false,
      wants: none,
      gold: const <String>{},
    );
    await tapScenePixel(tester, 0, 0, area: PorchRoomScript.plantSmallPot2Id);
    check(
      'watered the second small pot, quest 3 done',
      glow: PorchRoomScript.livingDoorwayId,
      held: B,
      steps: (4, 4),
      flash: true,
      wants: none,
      gold: const <String>{},
    );
    for (final plant in PorchRoomScript.plantIds) {
      expect(host.script.propStates[plant], 'blooming');
    }
    await tester.pump(const Duration(seconds: 4));
    check(
      'plants settled',
      glow: 'door_to_living',
      held: 'porch_water_bottle',
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapArea('porch_side_table', putDown: true);
    check(
      'bottle down for good',
      glow: 'door_to_living',
      held: null,
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
    check(
      'window 1',
      glow: 'door_to_living',
      held: null,
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await arrive();
    await tapArea('ta_fh_front_juice', pick: PorchRoomScript.mamaJuiceId);
    check(
      'juice stolen',
      glow: 'door_to_living',
      held: 'porch_mama_juice',
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
    await tester.pump();
    check(
      'juice drunk',
      glow: 'door_to_living',
      held: 'porch_mama_juice',
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapArea('porch_side_table', putDown: true);
    check(
      'juice down',
      glow: 'door_to_living',
      held: null,
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapShutterFlank(tester);
    check(
      'slam 1',
      glow: 'door_to_living',
      held: null,
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await arrive();
    await tapShutterFlank(tester);
    check(
      'slam 2',
      glow: 'door_to_living',
      held: null,
      steps: (3, 3),
      flash: true,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await arrive();
    await tapShutterFlank(tester);
    check(
      'reopen',
      glow: 'door_to_living',
      held: null,
      steps: (3, 3),
      flash: true,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await arrive();
    await tester.pump(const Duration(seconds: 4));
    check(
      'pranks settled',
      glow: 'door_to_living',
      held: null,
      steps: (0, 1),
      flash: false,
      wants: const <String, String>{},
      gold: const <String>{},
    );
    await tapDoor();
    check(
      'enter the house',
      glow: null,
      held: null,
      steps: (1, 1),
      flash: true,
      wants: const <String, String>{},
      gold: const <String>{},
    );

    // The engine was asked to walk into the living room, and every quest of
    // the porch is done.
    expect(
      engine.commands.whereType<TravelTo>().last.roomId,
      'family_house_living',
    );
    expect(host.doneQuestIds, {
      PorchRoomScript.questCallAbuelaId,
      PorchRoomScript.questEveryoneThirstyId,
      PorchRoomScript.questThirstyPlantsId,
      PorchRoomScript.questMamaJuicePrankId,
      PorchRoomScript.questShutterPrankId,
      PorchRoomScript.questEnterHouseId,
    });

    // ---- Rebuild from the same storage: the porch comes back as it was.
    // Coming back to the porch after the living room puts Abuela back at the
    // window (`onEnter`); nothing else in the save differs.
    final saved = jsonEncode({...host.script.save(), 'abuelaAt': 'at_window'});
    await pumpScreen(
      const ValueKey('porch_playthrough_restored'),
      FakeTownEngine(initialState: porchSnapshot()),
    );
    final restored = tester
        .state<TownRoomScreenState>(find.byType(TownRoomScreen))
        .roomHost!;
    expect(jsonEncode(restored.script.save()), saved);
    expect(restored.doneQuestIds, host.doneQuestIds);
    expect(restored.heldId, isNull);
    expect(restored.livingDoorOpen, isTrue);
    for (final plant in PorchRoomScript.plantIds) {
      expect(restored.script.propStates[plant], 'blooming');
    }
    expect(
      restored.script.playerCosmetics,
      contains(PorchRoomScript.cosmeticJuiceMoustache),
    );
    expect(_wantsPainted(restored), isEmpty);
    expect(find.byKey(TownRoomKeys.mapButtonKey), findsOneWidget);
    expectNoRemovedHud();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
