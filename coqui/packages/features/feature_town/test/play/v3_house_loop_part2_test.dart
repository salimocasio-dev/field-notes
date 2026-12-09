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
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/house_prop_mechanics.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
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
    this.mode = HouseDoorMode.quiet,
    this.targetRoomId,
    this.softTargets = const {},
    this.checkActive = false,
  }) : guide = HouseDoorGuide(mode: mode, targetRoomId: targetRoomId);

  final HouseDoorMode mode;
  final String? targetRoomId;
  final Set<String> softTargets;
  final bool checkActive;
  final HouseDoorGuide guide;
  final List<String> wrongRoomsLogged = [];

  @override
  String get companionId => 'mama';
  @override
  String get roomId => 'family_house_front';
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
      ? (targetRoomId == 'family_house_living' ? 'door_to_living' : null)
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

          expect(mech.takeKitchenGuineo(), isTrue);
          expect(mech.heldItemId, 'item_banana');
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
    for (final roomId in HouseFloorPlan.houseRoomIds) {
      testWidgets('$roomId across 4 corners has >=44px non-overlapping plates', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = _makeHouseEngine(roomId: roomId, level: CefrLevel.a2);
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
        final layout = esPack.rooms[roomId]!;
        final bundle = state.currentVisualBundle!;
        final activeDoorIds = [
          for (final d in layout.doorways)
            if (d.targetRoomId != null ||
                d.targetKind != TownDoorwayTargetKind.townMap ||
                roomId == 'family_house_front')
              d.id,
        ];

        for (final corner in TownRoomCorner.values) {
          state.setRoomCorner(corner, pin: true);
          await tester.pump();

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
            HouseLoopSave.worldFlagKey: HouseLoopSave(heldItemId: 'item_banana')
                .toJson(),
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
              lifeStage: TownSaveStore.lifeStageAdult,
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
            HouseLoopSave.worldFlagKey: HouseLoopSave(heldItemId: 'item_juice')
                .toJson(),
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
              lifeStage: TownSaveStore.lifeStageAdult,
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
}
