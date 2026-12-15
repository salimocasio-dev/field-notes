import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

FakeTownPack _loadFullEsPack({Map<String, String> extraSigns = const {}}) {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
    ...extraSigns,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      if (!const {'house_v3', 'house_v4'}.contains(
        ((r as Map<String, dynamic>)['criteria']
            as Map<String, dynamic>?)?['quest'],
      ))
        TownDialogueRule.fromJson(r),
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

FakeTownEngine _travelEngine({
  required String roomId,
  String buildingId = 'family_house',
  CefrLevel level = CefrLevel.a1,
}) {
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: buildingId,
      currentRoomId: roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: level,
      money: 20,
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

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
}

Widget _phoneHarness({required Widget screen}) => MaterialApp(
  home: MediaQuery(
    data: const MediaQueryData(size: Size(390, 844)),
    child: Scaffold(body: screen),
  ),
);

Future<void> _pumpWalkingTicks(
  WidgetTester tester, {
  int maxTicks = 120,
  bool Function()? stopWhen,
}) async {
  for (var i = 0; i < maxTicks; i++) {
    await tester.pump(const Duration(milliseconds: 75));
    if (stopWhen != null && stopWhen()) break;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late FakeTownPack esPack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    esPack = _loadFullEsPack();
  });

  group('1. Per-room reachability across all ES rooms', () {
    test('spawn, all prop standSpots, and all doorway thresholds/arrivals are walkable and reachable', () {
      expect(esPack.rooms, isNotEmpty);
      for (final room in esPack.rooms.values) {
        final isHome = TownRoomVisualCache.isHomeBuildingFor(
          esPack,
          room.buildingId,
        );
        for (final worldSprites in <TownWorldSpritePack?>[world, null]) {
          if (worldSprites == null && !room.id.startsWith('family_house_')) {
            continue;
          }
          final bundle = TownRoomVisualBundle.build(
            layout: room,
            pack: esPack,
            isHomeBuilding: isHome,
            worldSprites: worldSprites,
          );
          final rt = bundle.runtime;
          final rawSpawn = bundle.layout.spots['spawn'];
          expect(
            rawSpawn,
            isNotNull,
            reason: '${room.id} must define a spawn spot',
          );
          expect(
            rt.isWalkable(rawSpawn!.x, rawSpawn.y),
            isTrue,
            reason:
                '${room.id} (world=${worldSprites != null}) spawn $rawSpawn is blocked',
          );

          void expectReachable(TownPoint target, String what) {
            expect(
              rt.isWalkable(target.x, target.y),
              isTrue,
              reason: '${room.id} $what target $target is not walkable',
            );
            final path = rt.findPath(rawSpawn, target);
            expect(path, isNotEmpty, reason: '${room.id} $what path is empty');
            expect(
              (path.last.x - target.x).abs(),
              lessThan(1e-2),
              reason:
                  '${room.id} $what did not reach $target (got ${path.last})',
            );
            expect(
              (path.last.y - target.y).abs(),
              lessThan(1e-2),
              reason:
                  '${room.id} $what did not reach $target (got ${path.last})',
            );
            for (var i = 0; i + 1 < path.length; i++) {
              expect(
                rt.isSegmentWalkable(path[i], path[i + 1]),
                isTrue,
                reason:
                    '${room.id} $what segment ${path[i]} -> ${path[i + 1]} not walkable',
              );
            }
          }

          for (final ta in bundle.layout.touchAreas) {
            if (TownA1Teacher.touchAreaOverlapsDoorway(ta, bundle.layout)) {
              continue;
            }
            final spot = bundle.standSpotForTouchArea(ta, from: rawSpawn);
            expectReachable(spot, 'touchArea ${ta.id} (${ta.itemId})');
          }

          for (final d in bundle.layout.doorways) {
            final threshold = bundle.doorwayThresholdPoint(d);
            final arrival = bundle.doorwayArrivalSpot(d);
            expectReachable(threshold, 'doorway threshold ${d.id}');
            expectReachable(arrival, 'doorway arrival ${d.id}');
          }
        }
      }
    });
  });

  group('2. Solid furniture routing & stand spots', () {
    test('runtime routes around bed, cabinets, counters, and tables without overlapping footprints', () {
      for (final roomId in const [
        'family_house_bedroom',
        'family_house_living',
        'family_house_kitchen',
        'family_house_bathroom',
      ]) {
        final room = esPack.rooms[roomId]!;
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: esPack,
          isHomeBuilding: true,
          worldSprites: world,
        );
        final rt = bundle.runtime;
        expect(
          rt.obstacles,
          isNotEmpty,
          reason: '$roomId must expose solid shell/furniture obstacles',
        );

        // Every touch area standSpot must be outside every obstacle footprint.
        for (final ta in bundle.layout.touchAreas) {
          final spot = bundle.standSpotForTouchArea(
            ta,
            from: bundle.layout.spots['spawn'],
          );
          expect(
            rt.isWalkable(spot.x, spot.y),
            isTrue,
            reason: '$roomId standSpot for ${ta.id} must be walkable',
          );
        }

        // Walk across the room past central obstacles via moveTowards.
        var pos = bundle.layout.spots['spawn']!;
        final goal = bundle.doorwayThresholdPoint(bundle.layout.doorways.first);
        for (var step = 0; step < 120; step++) {
          pos = rt.moveTowards(pos, goal, 4.5);
          expect(
            rt.isWalkable(pos.x, pos.y),
            isTrue,
            reason: '$roomId step $step ($pos) entered an obstacle',
          );
          final dx = pos.x - goal.x;
          final dy = pos.y - goal.y;
          if (dx * dx + dy * dy <= 4.0) break;
        }
      }
    });

    testWidgets(
      'tapping a solid bed or furniture prop walks to free standSpot and Mamá stays clear of footprints',
      (tester) async {
        _setPhoneViewport(tester);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = _travelEngine(roomId: 'family_house_bedroom');

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final bedArea = bundle.layout.touchAreas.firstWhere(
          (ta) => ta.itemId == 'item_bed',
        );

        await tapScenePixel(tester, 0, 0, area: bedArea.id);
        await tester.pump();

        await _pumpWalkingTicks(tester);
        expect(
          bundle.runtime.isWalkable(
            state.playerPosition.x,
            state.playerPosition.y,
          ),
          isTrue,
        );
        if (state.companionPosition != null) {
          expect(
            bundle.runtime.isWalkable(
              state.companionPosition!.x,
              state.companionPosition!.y,
            ),
            isTrue,
          );
        }
      },
    );
  });

  group(
    '3 & 4. Tap-to-walk doors, walk-into doors, and bounce-back protection',
    () {
      testWidgets(
        'Day-1 front door first tap names la puerta without transitioning; second tap walks then enters',
        (tester) async {
          _setPhoneViewport(tester);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final progress = FakeProgressStore();
          final clips = FakeClipPlayer();
          final engine = _travelEngine(roomId: 'family_house_front');

          await tester.pumpWidget(
            _phoneHarness(
              screen: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: esPack,
                  clips: clips,
                  progress: progress,
                  reduceMotion: false,
                ),
                spritePack: creators,
                worldSprites: world,
                lifeStage: TownSaveStore.lifeStageKid,
              ),
            ),
          );
          await tester.pump();

          final state = tester.state<TownRoomScreenState>(
            find.byType(TownRoomScreen),
          );
          state.setCameraZoom(1, pin: true);
          await tester.pump();
          final door = state.currentVisualBundle!.layout.doorways.firstWhere(
            (d) => d.id == 'door_to_living',
          );
          final doorRect = state.currentVisualBundle!.doorwayRect(door);

          // First tap on locked front door stays in family_house_front until call_abuela unlocks it.
          await tapScenePixel(
            tester,
            doorRect.x + doorRect.w / 2,
            doorRect.y + doorRect.h / 2,
          );
          await tester.pump();
          expect(state.roomHost?.livingDoorOpen, isFalse);
          expect(engine.state.currentRoomId, 'family_house_front');

          await _pumpWalkingTicks(tester);
          expect(engine.state.currentRoomId, 'family_house_front');

          // Completing call_abuela + everyone_thirsty unlocks door_to_living.
          playPorchThroughThirst(state.roomHost!);
          await tester.pump();
          expect(state.roomHost!.livingDoorOpen, isTrue);

          // Walk back onto the porch, then tap the unlocked door: sets pendingDoorway and walks before entering.
          final porchPic = state.currentVisualBundle!.projectFloorPoint(
            108,
            300,
            corner: state.activeRoomCorner,
          );
          await tapScenePixel(tester, porchPic.x, porchPic.y);
          await tester.pump();
          await _pumpWalkingTicks(tester, maxTicks: 40);
          expect(engine.state.currentRoomId, 'family_house_front');

          await tapScenePixel(
            tester,
            doorRect.x + doorRect.w / 2,
            doorRect.y + doorRect.h / 2,
          );
          await tester.pump();
          // A script doorway is walked to first; the script decides on arrival.
          expect(state.pendingDoorway, isNull);
          expect(state.isWalking, isTrue);
          expect(
            engine.state.currentRoomId,
            'family_house_front',
            reason:
                'Should walk to doorway rather than teleporting immediately',
          );

          await _pumpWalkingTicks(
            tester,
            stopWhen: () => engine.state.currentRoomId == 'family_house_living',
          );
          expect(engine.state.currentRoomId, 'family_house_living');
        },
      );

      testWidgets(
        'walking into an unlocked door transitions, disarms return door on arrival, and re-arms after walking away',
        (tester) async {
          _setPhoneViewport(tester);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final progress = FakeProgressStore();
          final clips = FakeClipPlayer();
          final engine = _travelEngine(
            roomId: 'family_house_living',
            level: CefrLevel.a2,
          );

          await tester.pumpWidget(
            _phoneHarness(
              screen: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: esPack,
                  clips: clips,
                  progress: progress,
                  reduceMotion: false,
                ),
                spritePack: creators,
                worldSprites: world,
                lifeStage: TownSaveStore.lifeStageAdult,
              ),
            ),
          );
          await tester.pump();

          final state = tester.state<TownRoomScreenState>(
            find.byType(TownRoomScreen),
          );
          final livingBundle = state.currentVisualBundle!;
          final kitchenDoor = livingBundle.layout.doorways.firstWhere(
            (d) => d.id == 'door_to_kitchen',
          );
          final kitchenThreshold = livingBundle.doorwayThresholdPoint(
            kitchenDoor,
          );

          // Tap floor at the kitchen doorway threshold (NOT the doorway rect) to walk into it.
          state.setCameraZoom(1, pin: true);
          await tester.pump();
          final kitchenThresholdPic = livingBundle.projectFloorPoint(
            kitchenThreshold.x,
            kitchenThreshold.y,
            corner: state.activeRoomCorner,
          );
          await tapScenePixel(
            tester,
            kitchenThresholdPic.x,
            kitchenThresholdPic.y,
          );
          await tester.pump();

          await _pumpWalkingTicks(
            tester,
            stopWhen: () =>
                engine.state.currentRoomId == 'family_house_kitchen',
          );
          expect(engine.state.currentRoomId, 'family_house_kitchen');
          expect(state.disarmedDoorwayIds, contains('door_to_living'));

          // Pumping idle ticks near arrival must NOT bounce back to family_house_living.
          await _pumpWalkingTicks(tester, maxTicks: 15);
          expect(engine.state.currentRoomId, 'family_house_kitchen');

          // Walk away into the middle of the kitchen -> re-arms door_to_living.
          final kitchenBundle = state.currentVisualBundle!;
          // A doorway pill rests on the kid's head, so the floor point to walk
          // to is one that no pill covers.
          final stageBox = tester.getRect(
            find.byKey(TownRoomKeys.stageViewKey),
          );
          final signRects = [
            for (final d in kitchenBundle.layout.doorways)
              if (find
                  .byKey(TownRoomKeys.doorwaySignKey(d.id))
                  .evaluate()
                  .isNotEmpty)
                tester.getRect(find.byKey(TownRoomKeys.doorwaySignKey(d.id))),
          ];
          var midPic = kitchenBundle.projectFloorPoint(
            68,
            320,
            corner: state.activeRoomCorner,
          );
          for (final spot in const [
            (68.0, 320.0),
            (60.0, 300.0),
            (90.0, 300.0),
          ]) {
            midPic = kitchenBundle.projectFloorPoint(
              spot.$1,
              spot.$2,
              corner: state.activeRoomCorner,
            );
            final cam = state.currentCamera;
            final at =
                stageBox.topLeft +
                Offset(
                  (midPic.x - cam[0]) * stageBox.width / cam[2],
                  (midPic.y - cam[1]) * stageBox.height / cam[3],
                );
            if (!signRects.any((r) => r.contains(at))) break;
          }
          await tapScenePixel(tester, midPic.x, midPic.y);
          await tester.pump();
          await _pumpWalkingTicks(tester, maxTicks: 40);
          expect(state.disarmedDoorwayIds, isNot(contains('door_to_living')));
          expect(engine.state.currentRoomId, 'family_house_kitchen');

          // Walk back into door_to_living -> transitions back to family_house_living.
          final returnDoor = kitchenBundle.layout.doorways.firstWhere(
            (d) => d.id == 'door_to_living',
          );
          final returnThreshold = kitchenBundle.doorwayThresholdPoint(
            returnDoor,
          );
          final returnPic = kitchenBundle.projectFloorPoint(
            returnThreshold.x,
            returnThreshold.y,
            corner: state.activeRoomCorner,
          );
          await tapScenePixel(tester, returnPic.x, returnPic.y);
          await tester.pump();

          await _pumpWalkingTicks(
            tester,
            stopWhen: () => engine.state.currentRoomId == 'family_house_living',
          );
          expect(engine.state.currentRoomId, 'family_house_living');
        },
      );
    },
  );

  group('5. Matching return arrival spots', () {
    testWidgets(
      'returning from living, kitchen, patio, and bedroom lands at the matching doorway arrival spot',
      (tester) async {
        _setPhoneViewport(tester);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = _travelEngine(
          roomId: 'family_house_front',
          level: CefrLevel.a2,
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageAdult,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        void expectAtArrival(String doorwayId) {
          final bundle = state.currentVisualBundle!;
          final door = bundle.layout.doorways.firstWhere(
            (d) => d.id == doorwayId,
          );
          final expected = bundle.doorwayArrivalSpot(door);
          expect(
            (state.playerPosition.x - expected.x).abs(),
            lessThan(1.0),
            reason: 'x mismatch for arrival at $doorwayId',
          );
          expect(
            (state.playerPosition.y - expected.y).abs(),
            lessThan(1.0),
            reason: 'y mismatch for arrival at $doorwayId',
          );
          expect(state.disarmedDoorwayIds, contains(doorwayId));
        }

        // front -> living lands inside door_to_front
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        expectAtArrival('door_to_front');

        // living -> front lands inside door_to_living (NOT street spawn y=332)
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_front'),
        );
        await tester.pump();
        expectAtArrival('door_to_living');
        expect(state.playerPosition.y, lessThan(260));

        // front -> living -> kitchen -> living lands inside door_to_kitchen
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_kitchen'),
        );
        await tester.pump();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        expectAtArrival('door_to_kitchen');

        // living -> patio -> living lands inside door_to_patio
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_patio'),
        );
        await tester.pump();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        expectAtArrival('door_to_patio');

        // living -> bedroom -> living lands inside door_to_bedroom
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_bedroom'),
        );
        await tester.pump();
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        expectAtArrival('door_to_bedroom');
      },
    );
  });

  group('6. Front gate -> Town map', () {
    testWidgets(
      'exit_to_town_map clears spawn/porch, porch tap stays inside, and gate/sign/HUD opens map',
      (tester) async {
        _setPhoneViewport(tester);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var mapOpened = 0;
        final engine = _travelEngine(roomId: 'family_house_front');

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () => mapOpened++,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final exitDoor = bundle.layout.doorways.firstWhere(
          (d) => d.id == 'exit_to_town_map',
        );
        final exitRect = bundle.doorwayRect(exitDoor);
        expect(exitRect.y, greaterThanOrEqualTo(350));
        expect(
          bundle.isInDoorwayTriggerZone(
            bundle.layout.spots['spawn']!,
            exitDoor,
          ),
          isFalse,
        );

        // Tapping porch floor does not open map.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final porchPic1 = bundle.projectFloorPoint(
          108,
          300,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, porchPic1.x, porchPic1.y);
        await tester.pump();
        await _pumpWalkingTicks(tester, maxTicks: 30);
        expect(mapOpened, 0);

        // While the first quest is open the porch has no El pueblo pill.
        expect(
          find.byKey(TownRoomKeys.doorwaySignKey('exit_to_town_map')),
          findsNothing,
        );

        // Walking down to the gate opens Town map.
        final exitThreshold = bundle.doorwayThresholdPoint(exitDoor);
        final exitPic = bundle.projectFloorPoint(
          exitThreshold.x,
          exitThreshold.y,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, exitPic.x, exitPic.y);
        await tester.pump();
        await _pumpWalkingTicks(tester, stopWhen: () => mapOpened > 0);
        expect(mapOpened, 1);

        // Walking back onto porch re-arms exit_to_town_map, then walking down opens it again.
        final porchPic2 = bundle.projectFloorPoint(
          108,
          280,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, porchPic2.x, porchPic2.y);
        await tester.pump();
        await _pumpWalkingTicks(tester, maxTicks: 40);
        expect(state.disarmedDoorwayIds, isNot(contains('exit_to_town_map')));

        await tapScenePixel(tester, exitPic.x, exitPic.y);
        await tester.pump();
        await _pumpWalkingTicks(tester, stopWhen: () => mapOpened > 1);
        expect(mapOpened, 2);

        // Top-left Map HUD button also opens Town map immediately.
        await tester.tap(find.byKey(TownRoomKeys.mapButtonKey));
        await tester.pump();
        expect(mapOpened, 3);
      },
    );
  });

  group('7. Visual door signs', () {
    testWidgets(
      'family_house_living and family_house_front render clear non-overlapping door signs and tap walks then enters',
      (tester) async {
        _setPhoneViewport(tester);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final customPack = _loadFullEsPack(
          extraSigns: const {'sign_town_map': 'El pueblo'},
        );
        final engine = _travelEngine(
          roomId: 'family_house_front',
          level: CefrLevel.a2,
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: customPack,
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageAdult,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_living')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomKeys.doorwaySignKey('exit_to_town_map')),
          findsOneWidget,
        );
        // At rest, doorway NocheTags show bare icon discs without open names;
        // semantics still carry the resolved doorway label.
        expect(find.text('La sala'), findsNothing);
        expect(find.text('El pueblo'), findsNothing);
        expect(
          tester
              .widget<NocheTag>(
                find.descendant(
                  of: find.byKey(TownRoomKeys.doorwaySignKey('door_to_living')),
                  matching: find.byType(NocheTag),
                ),
              )
              .semanticLabel,
          contains('La sala'),
        );
        expect(
          tester
              .widget<NocheTag>(
                find.descendant(
                  of: find.byKey(
                    TownRoomKeys.doorwaySignKey('exit_to_town_map'),
                  ),
                  matching: find.byType(NocheTag),
                ),
              )
              .semanticLabel,
          contains('El pueblo'),
        );

        // Verify fallback when sign_town_map is absent.
        final packWithoutTownMapSign = FakeTownPack(
          language: esPack.language,
          layout: esPack.layout,
          items: esPack.items,
          rooms: esPack.rooms,
          npcs: esPack.npcs,
          dialogueRules: esPack.dialogueRules,
          countWords: esPack.countWords,
          digitWords: esPack.digitWords,
          signs: Map<String, String>.of(esPack.signs)..remove('sign_town_map'),
        );
        expect(
          packWithoutTownMapSign.signs.containsKey('sign_town_map'),
          isFalse,
        );
        final exitToTownMap = packWithoutTownMapSign
            .rooms['family_house_front']!
            .doorways
            .firstWhere((d) => d.id == 'exit_to_town_map');
        expect(
          TownDoorwaySign.resolveLabel(exitToTownMap, customPack),
          'El pueblo',
        );
        expect(
          TownDoorwaySign.resolveLabel(exitToTownMap, packWithoutTownMapSign),
          'Mapa',
        );

        // Travel to family_house_living and verify all 5 doorway signs + non-overlap.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();

        const expectedLabels = <String, String>{
          'door_to_kitchen': 'La cocina',
          'door_to_patio': 'El patio',
          'door_to_bedroom': 'El cuarto',
          'door_to_bathroom': 'El baño',
          'door_to_front': 'El frente',
        };
        for (final entry in expectedLabels.entries) {
          final signFinder = find.byKey(TownRoomKeys.doorwaySignKey(entry.key));
          expect(signFinder, findsOneWidget);
          expect(
            tester
                .widget<NocheTag>(
                  find.descendant(
                    of: signFinder,
                    matching: find.byType(NocheTag),
                  ),
                )
                .semanticLabel,
            contains(entry.value),
          );
          expect(find.text(entry.value), findsNothing);
        }

        final bedroomRect = tester.getRect(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_bedroom')),
        );
        final bathroomRect = tester.getRect(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_bathroom')),
        );
        expect(bedroomRect.overlaps(bathroomRect), isFalse);

        // Tapping a door sign walks to the door and enters.
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        await tester.tap(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_kitchen')),
        );
        await tester.pump();
        expect(state.pendingDoorway?.id, 'door_to_kitchen');
        expect(engine.state.currentRoomId, 'family_house_living');

        await _pumpWalkingTicks(
          tester,
          stopWhen: () => engine.state.currentRoomId == 'family_house_kitchen',
        );
        expect(engine.state.currentRoomId, 'family_house_kitchen');
      },
    );
  });

  group('8. Targeted floor chevron arrow', () {
    test('living room pulses floor chevron ONLY on guidedDoorwayId and draws zero chevrons when unguided', () async {
      final room = esPack.rooms['family_house_living']!;
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: esPack,
        isHomeBuilding: true,
        worldSprites: world,
        initialBlock: TownTimeBlock.morning,
      );
      expect(room.doorways.length, 5);
      final w = bundle.pictureW;
      final h = bundle.pictureH;

      Future<Uint32List> render(int tick, String? guidedDoorwayId) {
        bundle.renderFrame(
          frame: StoryFrame(w, h, 1),
          cam: [0, 0, w, h],
          snapshot: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: esPack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: 108,
          playerY: 320,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: tick,
          animTimeSeconds: tick / 14.0,
          spritePack: creators,
          guidedDoorwayId: guidedDoorwayId,
        );
        return rasterize3dFrameForTest(bundle.last3dFrame!);
      }

      int movedNear(Uint32List a, Uint32List b, double cx, double cy) {
        var n = 0;
        for (var y = (cy - 18).round(); y <= (cy + 18).round(); y++) {
          for (var x = (cx - 18).round(); x <= (cx + 18).round(); x++) {
            if (x < 0 || y < 0 || x >= w || y >= h) {
              continue;
            }
            if (a[y * w + x] != b[y * w + x]) n++;
          }
        }
        return n;
      }

      final g0 = await render(0, 'door_to_kitchen');
      final g2 = await render(2, 'door_to_kitchen');
      final u0 = await render(0, null);
      final u2 = await render(2, null);

      for (final d in room.doorways) {
        final tp = bundle.doorwayThresholdPoint(d);
        final c = bundle.projectFloorPoint(tp.x, tp.y);
        if (d.id == 'door_to_kitchen') {
          expect(
            movedNear(g0, g2, c.x, c.y),
            greaterThan(0),
            reason: 'Guided doorway chevron must pulse',
          );
          expect(
            movedNear(g0, u0, c.x, c.y),
            greaterThan(0),
            reason:
                'Guided doorway must draw chevron while unguided draws none',
          );
        } else {
          expect(
            movedNear(g0, g2, c.x, c.y),
            0,
            reason: 'Unguided doorway ${d.id} must not pulse',
          );
        }
        expect(
          movedNear(u0, u2, c.x, c.y),
          0,
          reason: 'When guidedDoorwayId is null no doorway chevron pulses',
        );
      }
    });
  });
}
