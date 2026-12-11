import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/house_prop_mechanics.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../repo_root.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

FakeTownPack _loadEsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
    'sign_town_map': 'El pueblo',
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final r in rawRules)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ],
    signs: signs,
  );
}

FakeTownEngine _makeHouseEngine({
  required String roomId,
  CefrLevel level = CefrLevel.a2,
  TownTimeBlock block = TownTimeBlock.morning,
  Map<NeedArea, NeedSeverity> needs = const {},
}) {
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: block,
      townDay: 1,
      learnerLevel: level,
      money: 20,
      areaNeeds: needs,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {'family_house', 'colmado', 'plaza'},
    ),
    onDispatch: (cmd, eng) {
      if (cmd case TravelTo(:final buildingId, :final roomId)) {
        final nextRoom = roomId ?? eng.state.currentRoomId ?? '';
        eng.emitSnapshot(
          copyTownSnapshot(
            eng.state,
            currentBuildingId: buildingId,
            currentRoomId: nextRoom,
          ),
        );
        return TownTravelledEvent(
          fromBuildingId: eng.state.currentBuildingId,
          toBuildingId: buildingId,
          roomId: nextRoom,
        );
      }
      if (cmd case TapObject(:final touchAreaId, :final itemId)) {
        return TownObjectReactedEvent(touchAreaId: touchAreaId, itemId: itemId);
      }
      return const TownNoOpEvent();
    },
  );
}

int _pixelDiff(Uint32List a, Uint32List b) {
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) diff++;
  }
  return diff;
}

Rect _picRectToScreen(
  TownPicRect r,
  Offset stageTopLeft,
  Size stageSize,
  List<int> cam,
) {
  final scaleX = stageSize.width / cam[2];
  final scaleY = stageSize.height / cam[3];
  return Rect.fromLTWH(
    stageTopLeft.dx + (r.x - cam[0]) * scaleX,
    stageTopLeft.dy + (r.y - cam[1]) * scaleY,
    r.w * scaleX,
    r.h * scaleY,
  );
}

Future<void> _pumpTicks(
  WidgetTester tester, {
  int maxTicks = 120,
  bool Function()? stopWhen,
}) async {
  for (var i = 0; i < maxTicks; i++) {
    if (stopWhen != null && stopWhen()) return;
    await tester.pump(const Duration(milliseconds: 75));
  }
}

final class _DoorModeProbeScript extends RoomScript {
  _DoorModeProbeScript({
    this.probeRoomId = 'family_house_front',
    this.mode = HouseDoorMode.quiet,
    this.targetRoomId,
    this.softTargets = const {},
    this.checkActive = false,
  }) : guide = HouseDoorGuide(mode: mode, targetRoomId: targetRoomId);

  final String probeRoomId;
  final HouseDoorMode mode;
  final String? targetRoomId;
  final Set<String> softTargets;
  final bool checkActive;
  final HouseDoorGuide guide;
  final List<String> wrongRoomsLogged = [];

  @override
  String get companionId => 'mama';
  @override
  String get roomId => probeRoomId;
  @override
  HouseDoorMode get doorMode => guide.mode;
  @override
  String? get expectedTargetRoomId => guide.targetRoomId;
  @override
  Set<String> get softOutlineTargetIds => softTargets;
  @override
  bool get isCheckStepActive => checkActive;
  @override
  String? get guidedDoorwayId => guide.mode == HouseDoorMode.guided
      ? switch (targetRoomId) {
          'family_house_living' => 'door_to_living',
          'family_house_bedroom' => 'door_to_bedroom',
          'family_house_kitchen' => 'door_to_kitchen',
          'family_house_patio' => 'door_to_patio',
          'family_house_bathroom' => 'door_to_bathroom',
          'family_house_front' => 'door_to_front',
          _ => null,
        }
      : null;
  @override
  Map<String, NpcStageView> get npcs => const {};
  @override
  List<QuestCard> get quests => const [];
  @override
  HeldItemView? get heldItem => null;
  @override
  Set<String> get playerCosmetics => const {};
  @override
  Set<String> get hiddenDoorwayIds => const {};
  @override
  String? get highlightTargetId => null;
  @override
  String? get playerSeatId => null;
  @override
  Map<String, String> get propStates => const {};
  @override
  Map<String, RoomTarget> get targets => const {};

  @override
  void onEnter(RoomCtx c) {}
  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;
  @override
  bool onTapProp(RoomCtx c, String propId) => false;
  @override
  bool onTapChair(RoomCtx c, String chairId) => false;
  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;
  @override
  bool onTapSelf(RoomCtx c) => false;
  @override
  bool onDrinkHeld(RoomCtx c) => false;
  @override
  bool onPutDownHeld(RoomCtx c) => false;
  @override
  void onIdle(RoomCtx c) {}
  @override
  void restore(Map<String, Object?> data) {}
  @override
  Map<String, Object?> save() => const {};

  @override
  void onWrongRoomEntered(RoomCtx c, String enteredRoomId) {
    wrongRoomsLogged.add(enteredRoomId);
    guide.onRoomEntered(roomId, enteredRoomId);
  }
}

void main() {
  late FakeTownPack esPack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledPack;

  setUpAll(() async {
    esPack = _loadEsPack();
    creators = await CreatorSpritePack.load();
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    world = await TownWorldSpritePack.load();
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledPack = await TownAngledPropPack.load();
  });

  group(
    '1. All 6 family_house rooms on Town3dRoomSpec & V3 prop mechanics',
    () {
      test('all 6 family_house rooms use Town3dSpecRoomScene', () {
        for (final roomId in HouseFloorPlan.houseRoomIds) {
          final scene = createTown3dRoomScene(
            roomId,
            pointPack: pointPack,
            angledPropPack: angledPack,
            layout: esPack.rooms[roomId],
          );
          expect(
            scene,
            isA<Town3dSpecRoomScene>(),
            reason: '$roomId must use Town3dSpecRoomScene',
          );
          final bake = scene!.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
          expect(bake.hitTargets, isNotEmpty, reason: roomId);
          expect(
            scene.roomSafeSpots.containsKey('spawn'),
            isTrue,
            reason: roomId,
          );
        }
      });

      test(
        'living room keeps Papa off east doors & renders empty glass + seats',
        () {
          final livingLayout = esPack.rooms['family_house_living']!;
          final scene =
              createTown3dRoomScene(
                    'family_house_living',
                    pointPack: pointPack,
                    angledPropPack: angledPack,
                    layout: livingLayout,
                  )!
                  as Town3dSpecRoomScene;

          final papaSpot = scene.roomSafeSpots['papa_spot']!;
          final bedroomDoor = livingLayout.doorways.firstWhere(
            (d) => d.id == 'door_to_bedroom',
          );
          final bathroomDoor = livingLayout.doorways.firstWhere(
            (d) => d.id == 'door_to_bathroom',
          );
          expect(
            (papaSpot.x - bedroomDoor.x).abs(),
            greaterThan(36.0),
            reason: 'Papa stands well off the east wall bedroom door',
          );
          expect(
            (papaSpot.x - bathroomDoor.x).abs(),
            greaterThan(36.0),
            reason: 'Papa stands well off the east wall bathroom door',
          );
          expect(scene.roomSafeSpots.containsKey('papa_sofa_spot'), isTrue);
          expect(scene.roomSafeSpots.containsKey('mama_guide_patio'), isTrue);
          expect(scene.roomSafeSpots.containsKey('mama_guide_bedroom'), isTrue);
          expect(scene.seatById('living_sofa_seat'), isNotNull);
          expect(scene.seatById('living_chair_seat'), isNotNull);

          final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
          final e = bake.engine;
          bake.baked.restoreInto(e);
          scene.renderDynamicPreActors(
            e,
            bake,
            const {},
            0,
            propStates: const {'living_empty_glass': 'on_sofa'},
          );
          final sofaPix = Uint32List.fromList(e.pix);

          bake.baked.restoreInto(e);
          scene.renderDynamicPreActors(
            e,
            bake,
            const {},
            0,
            propStates: const {'living_empty_glass': 'on_table'},
          );
          final tablePix = Uint32List.fromList(e.pix);
          expect(_pixelDiff(sofaPix, tablePix), greaterThan(20));
        },
      );

      test(
        'patio balls use two distinct sizes (big > small) & flowers react',
        () {
          final scene =
              createTown3dRoomScene(
                    'family_house_patio',
                    pointPack: pointPack,
                    angledPropPack: angledPack,
                    layout: esPack.rooms['family_house_patio'],
                  )!
                  as Town3dSpecRoomScene;
          final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
          expect(
            bake.hitTargets.where((t) => t.touchAreaId == 'ta_fh_patio_ball'),
            hasLength(1),
          );
          expect(
            bake.hitTargets.where(
              (t) => t.touchAreaId == 'ta_fh_patio_ball_small',
            ),
            hasLength(1),
          );

          final bigRect = bake.touchRects['ta_fh_patio_ball']!;
          final smallRect = bake.touchRects['ta_fh_patio_ball_small']!;
          expect(bigRect.w * bigRect.h, greaterThan(smallRect.w * smallRect.h));

          final e = bake.engine;
          bake.baked.restoreInto(e);
          scene.renderDynamicPreActors(
            e,
            bake,
            const {},
            0,
            propStates: const {'patio_flowers': 'thirsty'},
          );
          final dryPix = Uint32List.fromList(e.pix);

          bake.baked.restoreInto(e);
          scene.renderDynamicPreActors(
            e,
            bake,
            const {},
            0,
            propStates: const {
              'patio_flowers': 'watered',
              'patio_balls_swapped': 'true',
            },
          );
          final wateredPix = Uint32List.fromList(e.pix);
          expect(_pixelDiff(dryPix, wateredPix), greaterThan(20));
        },
      );

      test(
        'bedroom bed lies down, bathroom sink washes, porch V3 props work',
        () {
          final bedScene =
              createTown3dRoomScene(
                    'family_house_bedroom',
                    pointPack: pointPack,
                    angledPropPack: angledPack,
                    layout: esPack.rooms['family_house_bedroom'],
                  )!
                  as Town3dSpecRoomScene;
          final bedSeat = bedScene.seatById('bedroom_bed_seat');
          expect(bedSeat, isNotNull);
          expect(bedSeat!.isLying, isTrue);

          final bathScene =
              createTown3dRoomScene(
                    'family_house_bathroom',
                    pointPack: pointPack,
                    angledPropPack: angledPack,
                    layout: esPack.rooms['family_house_bathroom'],
                  )!
                  as Town3dSpecRoomScene;
          final bathBake = bathScene.bakeFor(
            TownTimeBlock.morning,
            TownRoomCorner.se,
          );
          expect(
            bathBake.hitTargets.any(
              (t) => t.touchAreaId == 'ta_fh_bathroom_sink',
            ),
            isTrue,
          );

          final mech = HousePropMechanics();
          mech.enablePorchV3Drinks();
          expect(mech.propStates['porch_water_bottle'], 'hidden');
          expect(mech.tapPorchDrinkGlass('ta_fh_front_water'), 'item_water');
          expect(mech.deliverGlass(expectedItemId: 'item_juice'), isFalse);
          expect(
            mech.heldItemId,
            isNull,
            reason: 'Wrong glass returns automatically',
          );
          expect(mech.tapPorchDrinkGlass('ta_fh_front_juice'), 'item_juice');
          expect(mech.deliverGlass(expectedItemId: 'item_juice'), isTrue);
          expect(mech.heldItemId, isNull);

          mech.placeQuest14ChairProps();
          expect(mech.tapPorchUmbrella(), isTrue);
          expect(mech.heldItemId, 'item_umbrella');
          expect(mech.tapPorchChairEmptyGlass(), isTrue);
          expect(mech.heldItemId, 'item_drinking_glass');

          mech.tapFixtureDuringCheck('porch_door', resetAfter: Duration.zero);
          expect(mech.propStates['porch_door'], 'closed');

          expect(mech.takeKitchenGuineo(), isFalse);
          expect(mech.heldItemId, 'item_drinking_glass');
          mech.heldItemId = null;

          expect(mech.takeKitchenGuineo(), isTrue);
          expect(mech.heldItemId, 'item_banana');
          expect(mech.pickUpLivingEmptyGlass(), isFalse);
          expect(mech.propStates['living_empty_glass'], isNull);
          expect(mech.eatKitchenGuineo(), isTrue);
          expect(mech.propStates['kitchen_guineo'], 'eaten');
          expect(mech.heldItemId, isNull);

          expect(mech.pickUpLivingEmptyGlass(), isTrue);
          expect(mech.putLivingEmptyGlassOnTable(), isTrue);
          expect(mech.propStates['living_empty_glass'], 'on_table');

          mech.waterPatioFlowers();
          expect(mech.propStates['patio_flowers'], 'watered');
          mech.tapPatioBall('ta_fh_patio_ball_small');
          expect(mech.propStates['patio_ball_small'], 'bouncing');
          mech.swapPatioBalls();
          expect(mech.propStates['patio_balls_swapped'], 'true');
          mech.washHandsAtSink();
          expect(mech.propStates['bathroom_sink'], 'washing');
          mech.lieOnBedroomBed();
          expect(mech.propStates['bedroom_bed'], 'tucked_in');
          mech.dispose();
        },
      );

      test('NpcStageView heldItemId renders visible held item beside NPC', () {
        const mamiIdle = NpcStageView(npcId: 'mama', pose: 'idle');
        const mamiJuice = NpcStageView(
          npcId: 'mama',
          pose: 'pointing',
          pointTargetId: 'door_to_living',
          heldItemId: 'item_juice',
        );
        expect(mamiIdle.heldItemId, isNull);
        expect(mamiJuice.heldItemId, 'item_juice');
      });
    },
  );

  group('2. 390x844 x 6 rooms x 4 corners fixed 44px door plates & keep-clear', () {
    const expectedResidents = <String, Set<String>>{
      'family_house_front': {'mama'},
      'family_house_living': {'mama', 'papa'},
      'family_house_kitchen': {'mama', 'abuela'},
      'family_house_patio': {'mama', 'hermana'},
      'family_house_bathroom': {'mama'},
      'family_house_bedroom': {'mama'},
    };
    for (final roomId in HouseFloorPlan.houseRoomIds) {
      testWidgets('$roomId across 4 corners has >=44px non-overlapping plates', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: roomId == 'family_house_bedroom' ? 15 : 8,
            ).toJson(),
            if (roomId == 'family_house_front')
              'quest.family_house_front': {
                'v': 2,
                'doorUnlocked': true,
                'doorOpen': true,
                'abuelaAt': 'at_window',
                'shuttersOpen': false,
                'done': ['call_abuela', 'everyone_thirsty'],
              },
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(roomId: roomId, level: CefrLevel.a1);
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final layout = esPack.rooms[roomId]!;
        final bundle = state.currentVisualBundle!;
        final hidden =
            state.parts.session.roomHost?.script.hiddenDoorwayIds ??
            const <String>{};
        final activeDoorIds = [
          for (final d in layout.doorways)
            if (!hidden.contains(d.id) &&
                (d.targetRoomId != null ||
                    d.targetKind != TownDoorwayTargetKind.townMap ||
                    roomId == 'family_house_front'))
              d.id,
        ];

        for (final corner in TownRoomCorner.values) {
          state.setRoomCorner(corner, pin: true);
          await tester.pump();

          final expectedNpcs = expectedResidents[roomId]!;
          for (final npcId in expectedNpcs) {
            expect(
              state.npcHitRects.containsKey(npcId),
              isTrue,
              reason: '$roomId $corner missing expected resident $npcId',
            );
          }

          final plateRects = <String, Rect>{};
          for (final doorId in activeDoorIds) {
            final finder = find.byKey(TownRoomKeys.doorwaySignKey(doorId));
            expect(
              finder,
              findsOneWidget,
              reason: '$roomId $corner missing fixed plate $doorId',
            );
            final rect = tester.getRect(finder);
            expect(
              rect.height,
              greaterThanOrEqualTo(44.0 - 0.1),
              reason: '$roomId $corner $doorId height=${rect.height}',
            );
            expect(
              rect.width,
              lessThanOrEqualTo(128.0 + 0.1),
              reason: '$roomId $corner $doorId width=${rect.width}',
            );
            expect(
              find.descendant(of: finder, matching: find.byType(NocheIcon)),
              findsOneWidget,
              reason: '$roomId $corner $doorId must show NocheIcon',
            );
            plateRects[doorId] = rect;
          }

          final doorEntries = plateRects.entries.toList();
          for (var i = 0; i < doorEntries.length; i++) {
            for (var j = i + 1; j < doorEntries.length; j++) {
              expect(
                doorEntries[i].value.overlaps(doorEntries[j].value),
                isFalse,
                reason:
                    '$roomId $corner door plates ${doorEntries[i].key} & ${doorEntries[j].key} overlapped',
              );
            }
          }

          final stageFinder = find.byKey(TownRoomKeys.stagePixelViewKey);
          final stageTopLeft = tester.getTopLeft(stageFinder);
          final stageSize = tester.getSize(stageFinder);
          final cam = state.currentCamera;
          final peopleRects = <String, Rect>{};
          if (state.parts.renderer.playerHitRect case final pr?) {
            peopleRects['player'] = _picRectToScreen(
              pr,
              stageTopLeft,
              stageSize,
              cam,
            );
          }
          expect(
            peopleRects.containsKey('player'),
            isTrue,
            reason: '$roomId $corner missing playerHitRect',
          );
          for (final entry in state.npcHitRects.entries) {
            peopleRects[entry.key] = _picRectToScreen(
              entry.value,
              stageTopLeft,
              stageSize,
              cam,
            );
          }

          for (final plate in plateRects.entries) {
            for (final person in peopleRects.entries) {
              expect(
                plate.value.overlaps(person.value),
                isFalse,
                reason:
                    '$roomId $corner plate ${plate.key} (${plate.value}) overlaps person ${person.key} (${person.value})',
              );
            }
          }
          final ppl = peopleRects.entries.toList();
          for (var i = 0; i < ppl.length; i++) {
            for (var j = i + 1; j < ppl.length; j++) {
              expect(
                ppl[i].value.overlaps(ppl[j].value),
                isFalse,
                reason:
                    '$roomId $corner people ${ppl[i].key} & ${ppl[j].key} overlapped',
              );
            }
          }

          for (final d in layout.doorways) {
            final arrival = bundle.doorwayArrivalSpot(d);
            expect(
              bundle.isInDoorwayTriggerZone(arrival, d),
              isFalse,
              reason: '$roomId arrival for ${d.id} inside trigger zone',
            );
          }
        }
      });
    }
  });

  group('3. Door modes (Quiet / Guided / Unhelped) & house presence', () {
    test('TownA1Layer.npcsForRoom ensures Mami in all 6 rooms & Papi/Sofia/Abuela across all 5 time blocks when houseLoopActive', () {
      for (final block in TownTimeBlock.values) {
        for (final roomId in HouseFloorPlan.houseRoomIds) {
          final npcs = TownA1Layer.npcsForRoom(
            pack: esPack,
            snapshot: TownSnapshot(
              currentBuildingId: 'family_house',
              currentRoomId: roomId,
              timeBlock: block,
              townDay: 1,
              learnerLevel: CefrLevel.a1,
              money: 20,
              appearance: CreatorCatalog.defaultKidAppearance,
            ),
            layout: esPack.rooms[roomId]!,
            isA1KidMode: true,
            houseLoopActive: true,
          );
          final ids = {for (final n in npcs) n.id};
          expect(ids, contains('mama'), reason: '$roomId $block missing mama');
          if (roomId == 'family_house_living') {
            expect(
              ids,
              contains('papa'),
              reason: '$roomId $block missing papa',
            );
          }
          if (roomId == 'family_house_patio') {
            expect(
              ids,
              contains('hermana'),
              reason: '$roomId $block missing hermana (Sofia)',
            );
          }
          if (roomId == 'family_house_kitchen') {
            expect(
              ids,
              contains('abuela'),
              reason: '$roomId $block missing abuela',
            );
          }
        }
      }
    });

    test(
      'HouseDoorGuide handles Quiet, Guided, Unhelped 8s & wrong-room fallback',
      () {
        final living = esPack.rooms['family_house_living']!;
        final guide = HouseDoorGuide();

        guide.startGuided('family_house_bedroom');
        expect(guide.guidedDoorwayIdFor(living), 'door_to_bedroom');
        expect(guide.mamaPose, 'pointing');
        expect(guide.mamaPointTargetId(living), 'door_to_bedroom');
        expect(guide.mamaStandSpotIdFor(living), 'mama_guide_bedroom');

        guide.startUnhelped('family_house_kitchen');
        expect(guide.guidedDoorwayIdFor(living), isNull);
        expect(guide.wasHelped, isFalse);

        expect(
          guide.onRoomEntered('family_house_living', 'family_house_patio'),
          isTrue,
        );
        expect(guide.mode, HouseDoorMode.guided);
        expect(guide.wasHelped, isTrue);

        guide.startUnhelped('family_house_kitchen');
        expect(
          guide.onRoomEntered('family_house_front', 'family_house_living'),
          isFalse,
        );
        expect(guide.mode, HouseDoorMode.unhelped);
        expect(guide.wasHelped, isFalse);

        expect(guide.onNoStepTimeout(), isTrue);
        expect(guide.mode, HouseDoorMode.guided);
        expect(guide.wasHelped, isTrue);
      },
    );

    testWidgets(
      'Quiet opacity scales from 0.78 to 1.0 within 1.5m; Guided plate shows halo',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = _makeHouseEngine(roomId: 'family_house_front');
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageAdult,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        final farSign = tester.widget<TownDoorwaySign>(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_living')),
        );
        expect(farSign.opacity, closeTo(HouseDoorGuide.quietCalmOpacity, 0.05));

        final frontLayout = esPack.rooms['family_house_front']!;
        final door = frontLayout.doorways.firstWhere(
          (d) => d.id == 'door_to_living',
        );
        final threshold = state.currentVisualBundle!.doorwayThresholdPoint(
          door,
        );
        state.update(() {
          state.parts.actors.playerX = threshold.x;
          state.parts.actors.playerY = threshold.y + 8;
          state.render(notifyPaint: true);
        });
        await tester.pump();
        final nearSign = tester.widget<TownDoorwaySign>(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_living')),
        );
        expect(nearSign.opacity, closeTo(1.0, 0.05));

        await tester.pumpWidget(
          wrapRoom(
            TownDoorwaySign(
              doorway: door,
              pack: esPack,
              dir: TextDirection.ltr,
              locale: const Locale('es'),
              isHousePlate: true,
              isGuided: true,
              onTap: () {},
            ),
          ),
        );
        final decorated = tester.widgetList<Container>(find.byType(Container));
        expect(
          decorated.any(
            (c) =>
                c.decoration is BoxDecoration &&
                ((c.decoration as BoxDecoration).border as Border?)
                        ?.top
                        .color ==
                    NocheColors.next &&
                (c.decoration as BoxDecoration).boxShadow?.any(
                      (s) =>
                          s.color == NocheColors.next.withValues(alpha: 0.42),
                    ) ==
                    true,
          ),
          isTrue,
        );
      },
    );
  });

  group('4. One-tap House Floor Plan (390x844)', () {
    testWidgets(
      'room title persists, 1-tap opens 6-tile plan, and walks kitchen -> living -> front',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 8).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_kitchen',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();

        await tester.pump(const Duration(seconds: 4));
        final titleBtn = find.byKey(TownRoomKeys.roomTitlePlateKey);
        expect(titleBtn, findsOneWidget);
        expect(tester.getRect(titleBtn).height, greaterThanOrEqualTo(44.0));

        await tester.tap(titleBtn);
        await tester.pump();
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsOneWidget);

        for (final id in HouseFloorPlan.houseRoomIds) {
          final tileFinder = find.byKey(TownRoomKeys.housePlanTileKey(id));
          expect(tileFinder, findsOneWidget, reason: 'Missing tile $id');
          expect(
            find.descendant(of: tileFinder, matching: find.byType(NocheIcon)),
            findsOneWidget,
          );
          expect(
            find.byKey(TownRoomKeys.housePlanCurrentDotKey(id)),
            id == 'family_house_kitchen' ? findsOneWidget : findsNothing,
          );
        }

        await tester.tap(
          find.byKey(TownRoomKeys.housePlanTileKey('family_house_front')),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsNothing);

        await _pumpTicks(
          tester,
          maxTicks: 240,
          stopWhen: () => engine.state.currentRoomId == 'family_house_front',
        );
        expect(engine.state.currentRoomId, 'family_house_front');
      },
    );
  });

  group('5. Held item crossing & soft destination outline', () {
    testWidgets(
      'guineo in HouseLoopSave persists across kitchen -> living -> front & outlines resolve',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 15,
              heldItemId: 'item_banana',
              heldPropId: 'kitchen_guineo',
              scriptState: const {'step': 'q15Done'},
            ).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_kitchen',
          level: CefrLevel.a2,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);

        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);

        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_front'),
        );
        await tester.pump();
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);

        final immediateScript = _DoorModeProbeScript(
          softTargets: const {'ta_fh_front_water'},
          checkActive: false,
        );
        expect(
          RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
            script: immediateScript,
            heldItemId: 'item_water',
            roomId: 'family_house_front',
            presentNpcIds: const {'mama'},
            checkDelayElapsed: false,
          ),
          contains('ta_fh_front_water'),
        );

        final delayedScript = _DoorModeProbeScript(
          softTargets: const {'ta_fh_front_water'},
          checkActive: true,
        );
        expect(
          RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
            script: delayedScript,
            heldItemId: 'item_water',
            roomId: 'family_house_front',
            presentNpcIds: const {'mama'},
            checkDelayElapsed: false,
          ),
          isEmpty,
        );
        expect(
          RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
            script: delayedScript,
            heldItemId: 'item_water',
            roomId: 'family_house_front',
            presentNpcIds: const {'mama'},
            checkDelayElapsed: true,
          ),
          contains('ta_fh_front_water'),
        );
        final e = PpEngine(w: 32, h: 32, s: 1);
        final beforePix = Uint32List.fromList(e.pix);
        TownRoomFx.softOutline(e, 4, 4, 16, 12);
        expect(_pixelDiff(beforePix, e.pix), greaterThan(20));
        expect(
          HouseDoorIcons.forRoomId('family_house_front'),
          same(HouseDoorIcons.frontGlass),
        );
      },
    );

    testWidgets(
      'drinking carried item_juice in family_house_living (no script) clears HouseLoopSave and removes hand badge',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 8,
              heldItemId: 'item_juice',
              heldPropId: 'porch_mama_juice',
              heldLiquidId: 'juice',
              heldCanDrink: true,
            ).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_living',
          level: CefrLevel.a2,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.parts.session.roomHost, isNull);
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);

        await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsNothing);

        final persisted = TownSaveStore.read(store)!;
        final rawHouse = persisted.worldFlags[HouseLoopSave.worldFlagKey];
        expect(rawHouse, isA<Map>());
        final houseSave = HouseLoopSave.fromJson(
          Map<String, Object?>.from(rawHouse as Map),
        );
        expect(houseSave.heldItemId, isNull);
      },
    );
  });

  group('6. Review fix regressions (liquid, floor plan, seats, props, guide)', () {
    TownSave saveWithFlags(Map<String, Object?> flags) => TownSave(
      townDay: 1,
      timeBlock: TownTimeBlock.morning,
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_living',
      money: 20,
      slumpLevel: 0,
      appearance: CreatorCatalog.defaultKidAppearance,
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '2026-01-01',
      worldFlags: flags,
    );

    test('HouseLoopSave preserves heldPropId, heldLiquidId, heldCanDrink and legacy fallback', () {
      final bottle = HouseLoopSave(questNumber: 3)
        ..setHeld(
          itemId: 'item_water',
          propId: 'porch_water_bottle',
          liquidId: 'water',
          canDrink: false,
        );
      final bottleSave = saveWithFlags({
        HouseLoopSave.worldFlagKey: bottle.toJson(),
      });
      final restoredBottle = RoomHeldItemBridge.heldViewFromSave(
        bottleSave,
        esPack,
      )!;
      expect(restoredBottle.id, 'porch_water_bottle');
      expect(restoredBottle.itemId, 'item_water');
      expect(restoredBottle.liquidId, 'water');
      expect(restoredBottle.canDrink, isFalse);

      final filledGlass = HouseLoopSave(questNumber: 3)
        ..setHeld(
          itemId: 'item_drinking_glass',
          propId: 'porch_water_glass',
          liquidId: 'water',
          canDrink: true,
        );
      final glassSave = saveWithFlags({
        HouseLoopSave.worldFlagKey: filledGlass.toJson(),
      });
      final restoredGlass = RoomHeldItemBridge.heldViewFromSave(
        glassSave,
        esPack,
      )!;
      expect(restoredGlass.id, 'porch_water_glass');
      expect(restoredGlass.itemId, 'item_drinking_glass');
      expect(restoredGlass.liquidId, 'water');
      expect(restoredGlass.canDrink, isTrue);

      final emptyGlass = HouseLoopSave(questNumber: 3)
        ..setHeld(
          itemId: 'item_drinking_glass',
          propId: 'porch_water_glass',
          liquidId: null,
          canDrink: false,
        );
      final emptyGlassSave = saveWithFlags({
        HouseLoopSave.worldFlagKey: emptyGlass.toJson(),
      });
      final restoredEmpty = RoomHeldItemBridge.heldViewFromSave(
        emptyGlassSave,
        esPack,
      )!;
      expect(restoredEmpty.liquidId, isNull);
      expect(restoredEmpty.canDrink, isFalse);

      final legacySave = saveWithFlags({
        HouseLoopSave.worldFlagKey: {'v': 1, 'heldItemId': 'item_water'},
      });
      final restoredLegacy = RoomHeldItemBridge.heldViewFromSave(
        legacySave,
        esPack,
      )!;
      expect(restoredLegacy.canDrink, isTrue);
      expect(restoredLegacy.liquidId, 'water');
    });

    testWidgets(
      'consumed porch water glass in living room stays cleared on returning to porch',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey:
                (HouseLoopSave(
                      questNumber: 15,
                      scriptState: const {'step': 'q15Done'},
                    )..setHeld(
                      itemId: 'item_drinking_glass',
                      propId: PorchRoomScript.waterGlassId,
                      liquidId: 'water',
                      canDrink: true,
                    ))
                    .toJson(),
            'quest.family_house_front': {
              'v': 2,
              'doorUnlocked': true,
              'doorOpen': true,
              'abuelaAt': 'at_window',
              'shuttersOpen': false,
              'glassWater': true,
              'held': PorchRoomScript.waterGlassId,
              'done': ['call_abuela', 'everyone_thirsty'],
            },
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_living',
          level: CefrLevel.a2,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);

        await tester.tap(find.byKey(TownRoomKeys.heldDrinkActionKey));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);

        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_front'),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.parts.session.roomHost?.script.heldItem, isNull);
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
      },
    );

    testWidgets(
      'floor plan disables hidden doorways, blocks opening during listening, and does not re-fire in same room',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 1).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_front',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          state.parts.session.roomHost?.script.hiddenDoorwayIds,
          contains(PorchRoomScript.livingDoorwayId),
        );

        await tester.tap(find.byKey(TownRoomKeys.roomTitlePlateKey));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsOneWidget);

        await tester.tap(
          find.byKey(TownRoomKeys.housePlanTileKey('family_house_living')),
        );
        await tester.pump();
        expect(state.parts.session.plannedRoomQueue, isEmpty);
        expect(engine.state.currentRoomId, 'family_house_front');

        // Repeated syncRoomAndRender in same room does not re-fire queue.
        state.parts.session.plannedRoomQueue = ['family_house_living'];
        state.parts.session.lastPlannedQueueRoomId = 'family_house_front';
        state.parts.visit.syncRoomAndRender(notifyPaint: false);
        expect(state.parts.session.plannedRoomQueue, ['family_house_living']);
        state.parts.session.plannedRoomQueue.clear();

        // Dismiss overlay and yield script before testing free-roam listening
        // prompt blocking opening title plate.
        await tester.tapAt(const Offset(10, 400));
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            learnerLevel: CefrLevel.a2,
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.listening,
              text: '¿Dónde está el sofá?',
              options: const [
                TownPromptOption(id: 'item_sofa', label: 'El sofá'),
              ],
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.roomTitlePlateKey));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsNothing);
      },
    );

    testWidgets(
      'Abuela & Papi sit, bed lies kid down, live HousePropMechanics & 3D-only hit targets work',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 8).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_kitchen',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        final kitchenScene = state.currentVisualBundle!.scene3d!;
        expect(
          Town3dStagePainter.resolveNpcSeat(
            scene3d: kitchenScene,
            npcId: 'abuela',
            isWalking: false,
            npcPos: kitchenScene.roomSafeSpots['abuela'],
          )?.id,
          'kitchen_abuela_seat',
        );

        // Pick up guineo via RoomPropTaps, verify HouseLoopSave + rect3d hidden, then eat via self tap.
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_kitchen_banana',
          itemId: 'item_banana',
        );
        await tester.pump();
        expect(
          state.parts.session.houseProps.propStates['kitchen_guineo'],
          'held',
        );
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);
        final kitchenBake = kitchenScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        expect(
          TownNpcPoses.rect3d(
            kitchenScene,
            kitchenBake,
            'ta_fh_kitchen_banana',
            propStates: state.parts.session.houseProps.propStates,
          ),
          isNull,
        );

        expect(
          state.parts.propTaps.handleSelfTapWithoutScript(
            pack: esPack,
            roomId: 'family_house_kitchen',
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          state.parts.session.houseProps.propStates['kitchen_guineo'],
          'eaten',
        );
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);

        // Living room: Papi seated, empty glass pickup & place on table, kid sits.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        final livingScene = state.currentVisualBundle!.scene3d!;
        expect(
          Town3dStagePainter.resolveNpcSeat(
            scene3d: livingScene,
            npcId: 'papa',
            isWalking: false,
            npcPos: livingScene.roomSafeSpots['papa'],
          )?.id,
          'living_chair_seat',
        );
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_living_empty_glass',
          itemId: 'item_drinking_glass',
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_living_table',
          itemId: 'item_table',
        );
        await tester.pump();
        expect(
          state.parts.session.houseProps.propStates['living_empty_glass'],
          'on_table',
        );
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);

        // Bathroom: sink hit target reachable in all 4 corners + washing renders pre-actor.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_bathroom'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        final bathBundle = state.currentVisualBundle!;
        final bathScene = bathBundle.scene3d!;
        for (final corner in TownRoomCorner.values) {
          final bake = bathScene.bakeFor(TownTimeBlock.morning, corner);
          final sinkRect = bake.touchRects['ta_fh_bathroom_sink']!;
          final hit = bathBundle.hitTest3d(
            sinkRect.x + sinkRect.w * 0.5,
            sinkRect.y + sinkRect.h * 0.5,
            corner: corner,
            block: TownTimeBlock.morning,
          );
          expect(
            hit?.touchAreaId,
            'ta_fh_bathroom_sink',
            reason: 'Bathroom sink should win hitTest in $corner',
          );
        }
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_bathroom_sink',
          itemId: 'item_sink',
        );
        await tester.pump();
        expect(
          state.parts.session.houseProps.propStates['bathroom_sink'],
          'washing',
        );

        // Bedroom: tapping bed lies kid down on bedroom_bed_seat and sets tucked_in.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_bedroom'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        final bedBundle = state.currentVisualBundle!;
        final bedTarget = bedBundle.scene3d!
            .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
            .hitTargets
            .firstWhere((t) => t.touchAreaId == 'ta_fh_bedroom_bed');
        final bedSeat = bedBundle.scene3d!.seatById('bedroom_bed_seat')!;
        expect(
          (bedTarget.standPoint!.x - bedSeat.standPoint.x).abs(),
          lessThanOrEqualTo(4.0),
        );
        expect(
          (bedTarget.standPoint!.y - bedSeat.standPoint.y).abs(),
          lessThanOrEqualTo(4.0),
        );
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_bedroom_bed',
          itemId: 'item_bed',
        );
        await tester.pump();
        expect(state.parts.session.activePlayerSeatId, 'bedroom_bed_seat');
        expect(
          state.parts.session.houseProps.propStates['bedroom_bed'],
          'tucked_in',
        );
        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: bedBundle.scene3d!,
            playerPose: CreatorPose.idle,
            explicitSeatId: state.parts.session.activePlayerSeatId,
          )?.id,
          'bedroom_bed_seat',
        );

        // Patio: bounce balls & water flowers with carried item_water.
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey:
                (HouseLoopSave(questNumber: 8)..setHeld(
                      itemId: 'item_water',
                      propId: 'porch_water_glass',
                      liquidId: 'water',
                      canDrink: true,
                    ))
                    .toJson(),
          },
          clock: FakeClock(),
        );
        state.parts.visit.refreshCachedSave();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_patio'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_patio_ball',
          itemId: 'item_ball',
        );
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_patio_flower',
          itemId: 'item_flower',
        );
        await tester.pump();
        expect(
          state.parts.session.houseProps.propStates['patio_ball_big'],
          'bouncing',
        );
        expect(
          state.parts.session.houseProps.propStates['patio_flowers'],
          'watered',
        );
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);

        // 3D-only V3 hit targets synthesize TownTouchArea cleanly.
        final bathBakeSe = bathScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final sinkTarget = bathBakeSe.hitTargets.firstWhere(
          (t) => t.touchAreaId == 'ta_fh_bathroom_sink',
        );
        final synthetic = RoomTapRouter.touchAreaForHit(bathBundle, sinkTarget);
        expect(synthetic?.id, 'ta_fh_bathroom_sink');
        expect(synthetic?.itemId, 'item_sink');
      },
    );

    testWidgets(
      'tapFixtureDuringCheck restores BOTH closed->open->closed and open->closed->open',
      (tester) async {
        final mech = HousePropMechanics(
          initialPropStates: const {
            'porch_door': 'closed',
            'porch_shutters': 'open',
          },
        );
        var resets = 0;
        mech.tapFixtureDuringCheck('porch_door', onReset: () => resets++);
        expect(mech.propStates['porch_door'], 'open');
        await tester.pump(const Duration(milliseconds: 560));
        expect(mech.propStates['porch_door'], 'closed');
        expect(resets, 1);

        mech.tapFixtureDuringCheck('porch_shutters', onReset: () => resets++);
        expect(mech.propStates['porch_shutters'], 'closed');
        await tester.pump(const Duration(milliseconds: 560));
        expect(mech.propStates['porch_shutters'], 'open');
        expect(resets, 2);
        mech.dispose();
      },
    );

    test('RoomScript.isCheckStepActive defaults to checkTimeout != null and HouseDoorGuide stand spot helper resolves frame side', () {
      expect(
        _CheckTimeoutProbeScript(timeout: const Duration(seconds: 5))
            .isCheckStepActive,
        isTrue,
      );
      expect(_CheckTimeoutProbeScript().isCheckStepActive, isFalse);
      expect(
        HouseDoorGuide.mamaStandSpotIdForDoorway(
          roomId: 'family_house_living',
          doorwayId: 'door_to_bedroom',
        ),
        'mama_guide_bedroom',
      );
      expect(
        HouseDoorGuide.mamaStandSpotIdForDoorway(
          roomId: 'family_house_front',
          doorwayId: 'door_to_living',
        ),
        'mama_door_spot',
      );
      expect(TownNpcPose.pointing.name, 'pointing');
    });

    testWidgets(
      'RoomVisitSync only fires wrongRoomEntered on off-path hops & HouseDoorGuide places/points Mami',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 8).toJson(),
          },
          clock: FakeClock(),
        );
        final engine = _makeHouseEngine(
          roomId: 'family_house_living',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;

        // 1. Guided mode places Mamá at frame side away from Papi and points.
        final guidedProbe = _DoorModeProbeScript(
          probeRoomId: 'family_house_living',
          mode: HouseDoorMode.guided,
          targetRoomId: 'family_house_bedroom',
        );
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          guidedProbe,
          esPack,
        );
        state.parts.bridge.syncCompanionToRoomPlay(bundle, snap: true);
        final guideSpot = bundle.scene3d!.roomSafeSpots['mama_guide_bedroom']!;
        expect(state.parts.npc.position?.x, closeTo(guideSpot.x, 1.0));
        expect(state.parts.npc.position?.y, closeTo(guideSpot.y, 1.0));
        expect(state.parts.companion.pose, TownNpcPose.pointing);

        // 2. Unhelped mode does NOT fire wrongRoomEntered on a correct hop.
        final unhelpedProbe = _DoorModeProbeScript(
          probeRoomId: 'family_house_living',
          mode: HouseDoorMode.unhelped,
          targetRoomId: 'family_house_kitchen',
        );
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          unhelpedProbe,
          esPack,
        );
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_kitchen'),
        );
        await tester.pump();
        await tester.pump();
        expect(unhelpedProbe.wrongRoomsLogged, isEmpty);

        // 3. Unhelped mode DOES fire wrongRoomEntered on an off-path hop.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        await tester.pump();
        final offPathProbe = _DoorModeProbeScript(
          probeRoomId: 'family_house_living',
          mode: HouseDoorMode.unhelped,
          targetRoomId: 'family_house_kitchen',
        );
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          offPathProbe,
          esPack,
        );
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_patio'),
        );
        await tester.pump();
        await tester.pump();
        expect(offPathProbe.wrongRoomsLogged, ['family_house_patio']);
        expect(offPathProbe.doorMode, HouseDoorMode.guided);
      },
    );

    testWidgets(
      'tapping sofa with reduceMotion: false walks normally mid-walk and only seats on arrival',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 8).toJson(),
          },
          clock: FakeClock(),
        );
        final engine = _makeHouseEngine(
          roomId: 'family_house_living',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: false,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        final bundle = state.currentVisualBundle!;
        final scene = bundle.scene3d!;
        final sofaTarget = scene
            .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
            .hitTargets
            .firstWhere((t) => t.touchAreaId == 'ta_fh_living_sofa');
        final sofaArea = RoomTapRouter.touchAreaForHit(bundle, sofaTarget)!;

        state.parts.actors.dispatch(
          RoomTapProp(sofaArea, standPoint: sofaTarget.standPoint),
          bundle,
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(state.parts.actors.playerPose, CreatorPose.walk);
        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: scene,
            playerPose: state.parts.actors.playerPose,
            explicitSeatId: state.parts.session.activePlayerSeatId,
            playerPos: state.parts.actors.playerPos,
          ),
          isNull,
        );

        for (var i = 0; i < 60 && state.parts.actors.walkTarget != null; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(state.parts.actors.walkTarget, isNull);
        expect(state.parts.actors.playerPose, CreatorPose.idle);
        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: scene,
            playerPose: state.parts.actors.playerPose,
            explicitSeatId: state.parts.session.activePlayerSeatId,
            playerPos: state.parts.actors.playerPos,
          )?.id,
          'living_sofa_seat',
        );
      },
    );

    testWidgets(
      'tapping Papá-occupied living chair refuses seating kid on top of Papá',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(questNumber: 8).toJson(),
          },
          clock: FakeClock(),
        );
        final engine = _makeHouseEngine(
          roomId: 'family_house_living',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final scene = bundle.scene3d!;
        final chairTarget = scene
            .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
            .hitTargets
            .firstWhere((t) => t.touchAreaId == 'ta_fh_living_chair');
        final chairArea = RoomTapRouter.touchAreaForHit(bundle, chairTarget)!;

        state.parts.actors.dispatch(
          RoomTapProp(chairArea, standPoint: chairTarget.standPoint),
          bundle,
        );
        await tester.pump();

        expect(
          state.parts.session.activePlayerSeatId,
          isNot('living_chair_seat'),
        );
        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: scene,
            playerPose: state.parts.actors.playerPose,
            explicitSeatId: state.parts.session.activePlayerSeatId,
            playerPos: state.parts.actors.playerPos,
          ),
          isNull,
        );
        final papaRect = state.npcHitRects['papa'];
        final playerRect = state.parts.renderer.playerHitRect;
        expect(papaRect, isNotNull);
        expect(playerRect, isNotNull);
        // Kid stands in front of the chair rather than sitting inside Papá's seat.
        final chairSeatWorld = scene.seatById('living_chair_seat')!;
        final papaFloor = scene.roomFloorSpace.toLayout(
          chairSeatWorld.wx,
          chairSeatWorld.wy,
        );
        final distSq =
            (state.parts.actors.playerX - papaFloor.x) *
                (state.parts.actors.playerX - papaFloor.x) +
            (state.parts.actors.playerY - papaFloor.y) *
                (state.parts.actors.playerY - papaFloor.y);
        expect(distSq, greaterThan(100.0));
      },
    );

    test('HousePropMechanics guards heldItemId overwrite, rejects filled glass on living table, and puts guineo back on kitchen table', () {
      final mech = HousePropMechanics();

      // Holding water glass blocks picking up guineo or living empty glass.
      mech.tapPorchDrinkGlass('ta_fh_front_water');
      expect(mech.heldItemId, 'item_water');
      expect(mech.takeKitchenGuineo(), isFalse);
      expect(mech.propStates['kitchen_guineo'], isNull);
      expect(mech.pickUpLivingEmptyGlass(), isFalse);
      expect(mech.propStates['living_empty_glass'], isNull);
      expect(mech.heldItemId, 'item_water');

      // Filled glass with item_drinking_glass + liquidId != null is NOT discarded on living table.
      expect(
        mech.applyInsideRoomTap(
          'ta_fh_living_table',
          currentHeldItemId: 'item_drinking_glass',
          currentHeldPropId: 'porch_water_glass',
          heldLiquidId: 'water',
        ),
        isNull,
      );
      expect(mech.propStates['living_empty_glass'], isNull);
      expect(
        HouseFloorPlanGraph.validDropTargets(
          heldItemId: 'item_drinking_glass',
          roomId: 'family_house_living',
          heldLiquidId: 'water',
        ),
        isEmpty,
      );
      expect(
        HouseFloorPlanGraph.validDropTargets(
          heldItemId: 'item_drinking_glass',
          roomId: 'family_house_living',
        ),
        const {'ta_fh_living_table'},
      );

      // Kitchen guineo can be picked up and placed back on ta_fh_kitchen_table.
      mech.heldItemId = null;
      final picked = mech.applyInsideRoomTap('ta_fh_kitchen_banana');
      expect(picked?.heldItemId, 'item_banana');
      expect(mech.propStates['kitchen_guineo'], 'held');
      final putBack = mech.applyInsideRoomTap(
        'ta_fh_kitchen_table',
        currentHeldItemId: 'item_banana',
        currentHeldPropId: 'kitchen_guineo',
      );
      expect(putBack?.persistHeld, isTrue);
      expect(putBack?.heldItemId, isNull);
      expect(mech.propStates['kitchen_guineo'], 'on_table');
      expect(mech.heldItemId, isNull);

      // Porch does not outline NPCs for item_banana.
      expect(
        HouseFloorPlanGraph.validDropTargets(
          heldItemId: 'item_banana',
          roomId: 'family_house_front',
          presentNpcIds: const {'mama', 'abuela'},
        ),
        isEmpty,
      );
      mech.dispose();
    });

    testWidgets(
      'HousePropMechanics auto-settles bathroom_sink and patio_ball_* to idle and cancels timers on dispose',
      (tester) async {
        final mech = HousePropMechanics();
        var settledCount = 0;

        mech.washHandsAtSink(onSettled: () => settledCount++);
        expect(mech.propStates['bathroom_sink'], 'washing');
        await tester.pump(const Duration(milliseconds: 1210));
        expect(mech.propStates['bathroom_sink'], 'idle');
        expect(settledCount, 1);

        mech.tapPatioBall('ta_fh_patio_ball', onSettled: () => settledCount++);
        expect(mech.propStates['patio_ball_big'], 'bouncing');
        await tester.pump(const Duration(milliseconds: 1210));
        expect(mech.propStates['patio_ball_big'], 'idle');
        expect(settledCount, 2);

        // Dispose cancels pending settle timers before they fire.
        mech.washHandsAtSink(onSettled: () => settledCount++);
        mech.dispose();
        await tester.pump(const Duration(milliseconds: 1500));
        expect(settledCount, 2);
      },
    );

    testWidgets(
      'RoomRenderStateCache skips drop-target outlines for external save item in scripted room & giving banana to Papá clears held item',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 8,
              heldItemId: 'item_water',
              heldPropId: 'porch_water_glass',
              heldLiquidId: 'water',
              heldCanDrink: true,
            ).toJson(),
          },
          clock: FakeClock(),
        );
        final engine = _makeHouseEngine(
          roomId: 'family_house_front',
          level: CefrLevel.a1,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                townStore: store,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Scripted room with script.heldItem == null skips external drop-target
        // outlines and suppresses stale HouseLoopSave held badges while active.
        final scriptWithNoHeld = _CheckTimeoutProbeScript();
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          scriptWithNoHeld,
          esPack,
        );
        final cache = RoomRenderStateCache();
        final resolved = cache.resolve(
          session: state.parts.session,
          layout: state.currentVisualBundle!.layout,
          snapshot: engine.state,
          pack: esPack,
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
          worldFlags: state.parts.session.cachedSave!.worldFlags,
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
        expect(resolved.softOutlineTargetIds, isEmpty);

        // Stale living_empty_glass in HouseLoopSave is also suppressed while
        // scriptWithNoHeld is active (no RoomHandBadge, no porch_side_table outline).
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 8,
              heldItemId: 'item_drinking_glass',
              heldPropId: 'living_empty_glass',
            ).toJson(),
          },
          clock: FakeClock(),
        );
        state.parts.visit.refreshCachedSave();
        state.parts.host.update(() {});
        await tester.pump();
        final glassResolved = cache.resolve(
          session: state.parts.session,
          layout: state.currentVisualBundle!.layout,
          snapshot: engine.state,
          pack: esPack,
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
          worldFlags: state.parts.session.cachedSave!.worldFlags,
        );
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
        expect(
          glassResolved.softOutlineTargetIds,
          isNot(contains('porch_side_table')),
        );
        expect(glassResolved.softOutlineTargetIds, isEmpty);
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;

        // Giving carried item_banana to Papá in unscripted living room clears held item.
        await TownSaveStore.persistWorldFlags(
          store: store,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 15,
              heldItemId: 'item_banana',
              heldPropId: 'kitchen_guineo',
              scriptState: const {'step': 'q15Done'},
            ).toJson(),
          },
          clock: FakeClock(),
        );
        state.parts.visit.refreshCachedSave();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        await tester.pump();
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = null;
        state.parts.host.update(() {});
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);

        state.parts.stageTaps.dispatchTapNpc('papa', canSetState: true);
        await tester.pump();
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsNothing);
        expect(
          state.parts.session.houseProps.propStates['kitchen_guineo'],
          'given',
        );
      },
    );
  });
}

final class _CheckTimeoutProbeScript extends RoomScript {
  _CheckTimeoutProbeScript({this.timeout});

  final Duration? timeout;

  @override
  Duration? get checkTimeout => timeout;
  @override
  String get companionId => 'mama';
  @override
  String get roomId => 'family_house_front';
  @override
  Map<String, NpcStageView> get npcs => const {};
  @override
  List<QuestCard> get quests => const [];
  @override
  HeldItemView? get heldItem => null;
  @override
  Set<String> get playerCosmetics => const {};
  @override
  Set<String> get hiddenDoorwayIds => const {};
  @override
  String? get highlightTargetId => null;
  @override
  String? get playerSeatId => null;
  @override
  Map<String, String> get propStates => const {};
  @override
  Map<String, RoomTarget> get targets => const {};
  @override
  void onEnter(RoomCtx c) {}
  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;
  @override
  bool onTapProp(RoomCtx c, String propId) => false;
  @override
  bool onTapChair(RoomCtx c, String chairId) => false;
  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;
  @override
  bool onTapSelf(RoomCtx c) => false;
  @override
  bool onDrinkHeld(RoomCtx c) => false;
  @override
  bool onPutDownHeld(RoomCtx c) => false;
  @override
  void onIdle(RoomCtx c) {}
  @override
  void restore(Map<String, Object?> data) {}
  @override
  Map<String, Object?> save() => const {};
}
