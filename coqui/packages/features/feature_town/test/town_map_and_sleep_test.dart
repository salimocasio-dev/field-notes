import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

FakeTownPack _makeCoherentTownPack({
  Language? language,
  bool familyFirst = false,
  Map<String, String>? signsOverride,
}) {
  final base = FakeTownPack();
  final layout = TownLayout(
    nodes: const [
      TownNode(id: 'node_home', x: 60, y: 240),
      TownNode(id: 'node_bus_stop', x: 160, y: 240),
      TownNode(id: 'node_grocery_store', x: 260, y: 240),
      TownNode(id: 'node_town_square', x: 260, y: 140),
      TownNode(id: 'node_diner', x: 360, y: 240),
      TownNode(id: 'node_bank', x: 260, y: 40),
      TownNode(id: 'node_workplace', x: 360, y: 40),
      TownNode(id: 'node_family_house', x: 60, y: 140),
    ],
    streets: [
      TownStreet(
        id: 'street_res_west',
        fromNodeId: 'node_home',
        toNodeId: 'node_bus_stop',
        waypoints: const [(x: 110.0, y: 240.0)],
      ),
      TownStreet(
        id: 'street_market_main',
        fromNodeId: 'node_bus_stop',
        toNodeId: 'node_grocery_store',
        waypoints: const [(x: 210.0, y: 240.0)],
      ),
      TownStreet(
        id: 'street_plaza_walk',
        fromNodeId: 'node_grocery_store',
        toNodeId: 'node_town_square',
        waypoints: const [(x: 260.0, y: 190.0)],
      ),
      TownStreet(
        id: 'street_market_east',
        fromNodeId: 'node_grocery_store',
        toNodeId: 'node_diner',
        waypoints: const [(x: 310.0, y: 240.0)],
      ),
      TownStreet(
        id: 'street_civic_north',
        fromNodeId: 'node_town_square',
        toNodeId: 'node_bank',
        waypoints: const [(x: 260.0, y: 90.0)],
      ),
      TownStreet(
        id: 'street_office_ave',
        fromNodeId: 'node_bank',
        toNodeId: 'node_workplace',
        waypoints: const [(x: 310.0, y: 40.0)],
      ),
      TownStreet(
        id: 'street_home_north',
        fromNodeId: 'node_home',
        toNodeId: 'node_family_house',
        waypoints: const [(x: 60.0, y: 190.0)],
      ),
    ],
    buildings: [
      if (familyFirst)
        TownBuilding(
          id: 'family_house',
          nodeId: 'node_family_house',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'home_room',
          primaryArea: NeedArea.tired,
        ),
      TownBuilding(
        id: 'home',
        nodeId: 'node_home',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'home_room',
        primaryArea: NeedArea.tired,
      ),
      TownBuilding(
        id: 'grocery_store',
        nodeId: 'node_grocery_store',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.hungry,
      ),
      TownBuilding(
        id: 'town_square',
        nodeId: 'node_town_square',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'plaza_square',
        primaryArea: NeedArea.lonely,
      ),
      TownBuilding(
        id: 'diner',
        nodeId: 'node_diner',
        lockedUntilLevel: CefrLevel.a2,
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.hungry,
      ),
      TownBuilding(
        id: 'bank',
        nodeId: 'node_bank',
        lockedUntilLevel: CefrLevel.a2,
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.bills,
      ),
      TownBuilding(
        id: 'workplace',
        nodeId: 'node_workplace',
        lockedUntilLevel: CefrLevel.b1,
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.bills,
      ),
      if (!familyFirst)
        TownBuilding(
          id: 'family_house',
          nodeId: 'node_family_house',
          lockedUntilLevel: CefrLevel.b2,
          entryRoomId: 'home_room',
          primaryArea: NeedArea.lonely,
        ),
    ],
  );

  final rooms = Map<String, TownRoomLayout>.of(base.rooms);
  rooms['plaza_square'] = TownRoomLayout(
    id: 'plaza_square',
    buildingId: 'town_square',
    level: CefrLevel.a1,
    sizeW: 216,
    sizeH: 384,
    spots: const {
      'spawn': (x: 108.0, y: 328.0),
      'bench': (x: 54.0, y: 228.0),
      'cart': (x: 164.0, y: 216.0),
      'abuelo': (x: 46.0, y: 216.0),
      'fountain': (x: 108.0, y: 176.0),
    },
    touchAreas: const [
      TownTouchArea(
        id: 'ta_plaza_bench',
        itemId: 'item_park_bench',
        x: 24,
        y: 210,
        w: 56,
        h: 30,
      ),
      TownTouchArea(
        id: 'ta_plaza_tree',
        itemId: 'item_tree',
        x: 14,
        y: 106,
        w: 42,
        h: 58,
      ),
      TownTouchArea(
        id: 'ta_plaza_guitar',
        itemId: 'item_guitar',
        x: 66,
        y: 244,
        w: 24,
        h: 32,
      ),
    ],
    signAnchors: const [
      TownSignAnchor(
        id: 'sa_plaza_main',
        textKey: 'sign_plaza',
        x: 64,
        y: 24,
        w: 88,
        h: 22,
      ),
    ],
    walkablePolygon: const [
      (x: 20.0, y: 194.0),
      (x: 196.0, y: 194.0),
      (x: 196.0, y: 362.0),
      (x: 20.0, y: 362.0),
    ],
    dynamicOverlays: const [
      TownOverlaySpec(
        id: 'ov_plaza_umbrella',
        kind: 'umbrella',
        stateFlag: 'plaza_cart_open',
        x: 150,
        y: 176,
      ),
      TownOverlaySpec(
        id: 'ov_plaza_lamps',
        kind: 'light',
        stateFlag: 'plaza_evening_lights',
        x: 96,
        y: 116,
      ),
    ],
  );

  final items = Map<String, TownItem>.of(base.items)
    ..['item_park_bench'] = TownItem(
      id: 'item_park_bench',
      lemma: 'banco',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'bench', 'plaza'},
    )
    ..['item_tree'] = TownItem(
      id: 'item_tree',
      lemma: 'árbol',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'tree', 'plaza'},
    )
    ..['item_guitar'] = TownItem(
      id: 'item_guitar',
      lemma: 'guitarra',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'guitar', 'plaza'},
    );

  final npcs = Map<String, TownNpc>.of(base.npcs)
    ..['abuelo'] = TownNpc(
      id: 'abuelo',
      name: 'Don Héctor',
      role: 'grandfather',
      level: CefrLevel.a1,
      homeBuildingId: 'town_square',
      appearance: FakeTownPack.defaultClerkAppearance,
    );

  final signs = Map<String, String>.of(base.signs)
    ..['sign_home'] = 'Casa'
    ..['sign_grocery_store'] = 'El colmado'
    ..['sign_plaza'] = 'La plaza'
    ..['sign_diner'] = 'La fonda'
    ..['sign_bank'] = 'Banco'
    ..['sign_workplace'] = 'Oficina'
    ..['sign_family_house'] = 'Casa de la Familia'
    ..addAll(signsOverride ?? const {});

  return FakeTownPack(
    language: language,
    layout: layout,
    items: items,
    rooms: rooms,
    npcs: npcs,
    signs: signs,
  );
}

FakeKeyValueStore _seededSaveStore({
  String currentBuildingId = 'home',
  String currentRoomId = 'home_room',
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  int townDay = 1,
  List<TownPlan> activePlans = const [],
}) {
  final store = FakeKeyValueStore();
  final save = TownSave(
    townDay: townDay,
    timeBlock: timeBlock,
    currentBuildingId: currentBuildingId,
    currentRoomId: currentRoomId,
    money: 25,
    slumpLevel: 0,
    activePlans: activePlans,
    appearance: CreatorCatalog.defaultAppearance,
    worldFlags: const {TownSaveStore.characterCreatedFlag: true},
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-12-02',
  );
  store.write(TownSaveStore.saveKey, jsonEncode(save.toJson()));
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  group('TownStreetRouter & TownLayoutProjection', () {
    test(
      'selects deterministic shortest route and drive/ride/walk modes cleanly',
      () {
        final pack = _makeCoherentTownPack();
        final driveRoute = TownStreetRouter.shortestPath(
          pack.layout,
          'node_home',
          'node_town_square',
        );
        expect(driveRoute.streetIds, [
          'street_res_west',
          'street_market_main',
          'street_plaza_walk',
        ]);
        expect(driveRoute.mode, TownTravelMode.drive);
        expect(driveRoute.totalLength, greaterThan(120));
        expect(driveRoute.sampleAt(0.0), const (x: 60.0, y: 240.0));
        expect(driveRoute.sampleAt(1.0), const (x: 260.0, y: 140.0));
        expect(driveRoute.directionAt(0.1), CreatorDirection.right);
        expect(driveRoute.directionAt(0.95), CreatorDirection.back);

        // Single short street (<120) defaults to walk, or ride with bike gear.
        final shortLayout = TownLayout(
          nodes: const [
            TownNode(id: 'a', x: 0, y: 0),
            TownNode(id: 'b', x: 60, y: 0),
          ],
          streets: [TownStreet(id: 's1', fromNodeId: 'a', toNodeId: 'b')],
          buildings: const [],
        );
        final walkRoute = TownStreetRouter.shortestPath(shortLayout, 'a', 'b');
        expect(walkRoute.mode, TownTravelMode.walk);
        final rideRoute = TownStreetRouter.shortestPath(
          shortLayout,
          'a',
          'b',
          gearIds: const ['acc_bike_helmet'],
        );
        expect(rideRoute.mode, TownTravelMode.ride);

        // Same-node and disconnected fallback never throw.
        final sameRoute = TownStreetRouter.shortestPath(
          pack.layout,
          'node_home',
          'node_home',
        );
        expect(sameRoute.totalLength, 0.0);
        expect(sameRoute.waypoints.length, 1);

        // Degenerate 1D horizontal layout (FakeTownPack) projects without NaN.
        final fake = FakeTownPack();
        final proj = TownLayoutProjection.fromLayout(
          fake.layout,
          canvasW: 216,
          canvasH: 288,
        );
        final rect = proj.buildingRect(
          fake.layout.buildings.first,
          fake.layout,
        );
        expect(rect.x.isFinite && rect.y.isFinite, isTrue);
        expect(rect.x, greaterThanOrEqualTo(4.0));
      },
    );
  });

  group('TownMapScreen — Layout, Needs, Travel & Pre-baking', () {
    testWidgets(
      '1. renders open and locked buildings on one coherent street layout; tapping locked building does not travel',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
        );
        final services = makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          wrapRoom(TownMapScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);
        expect(find.byKey(TownMapKeys.pixelViewKey), findsOneWidget);

        for (final b in pack.layout.buildings) {
          expect(find.byKey(TownMapKeys.buildingCardKey(b.id)), findsOneWidget);
        }
        for (final lockedId in ['diner', 'bank', 'workplace', 'family_house']) {
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsOneWidget,
          );
        }

        // Tapping a locked building shows calm hint and never dispatches TravelTo.
        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('bank')),
        );
        expect(find.byKey(TownMapKeys.lockedHintKey), findsOneWidget);
        expect(find.text(TownWording.buildingLockedHint), findsOneWidget);
        expect(engine.commands.whereType<TravelTo>(), isEmpty);

        final mapState = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        expect(mapState.isTravelling, isFalse);

        // Also test A1-first pack starting at family_house.
        final familyPack = _makeCoherentTownPack(familyFirst: true);
        final familyEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {
              'family_house',
              'grocery_store',
              'town_square',
            },
          ),
        );
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: familyEngine,
                pack: familyPack,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(TownMapKeys.buildingLockKey('family_house')),
          findsNothing,
        );
        expect(
          find.byKey(TownMapKeys.buildingLockKey('diner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. shows live wordless need cues on open buildings only, zero digits/overdue counts, and respects reduceMotion',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
            areaNeeds: const {
              NeedArea.bills: NeedSeverity.medium,
              NeedArea.hungry: NeedSeverity.high,
              NeedArea.lonely: NeedSeverity.low,
            },
            buildingNeeds: const {
              'home': {NeedArea.bills},
              'grocery_store': {NeedArea.hungry},
              'town_square': {NeedArea.lonely},
              'bank': {NeedArea.bills},
            },
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(engine: engine, pack: pack),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownMapKeys.needBadgeKey('home')), findsOneWidget);
        expect(
          find.byKey(TownMapKeys.needBadgeKey('grocery_store')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownMapKeys.needBadgeKey('town_square')),
          findsOneWidget,
        );
        // Locked building never gets a need badge.
        expect(find.byKey(TownMapKeys.needBadgeKey('bank')), findsNothing);

        // Strictly zero numeric overdue counts / digits anywhere on TownMapScreen.
        final textWidgets = tester.widgetList<Text>(
          find.descendant(
            of: find.byType(TownMapScreen),
            matching: find.byType(Text),
          ),
        );
        for (final t in textWidgets) {
          expect(
            RegExp(r'\d').hasMatch(t.data ?? ''),
            isFalse,
            reason: 'Unexpected digit in TownMapScreen Text: "${t.data}"',
          );
        }

        // Live 60fps animations mutate rendered frame across ticks.
        final state = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        final frame0 = (await tester.runAsync(
          () => TownMapArt.rasterizeFrameForTest(state.currentFrameState!),
        ))!;
        await tester.pump(const Duration(milliseconds: 280));
        final frame1 = (await tester.runAsync(
          () => TownMapArt.rasterizeFrameForTest(state.currentFrameState!),
        ))!;
        expect(buffersEqual(frame0, frame1), isFalse);

        // reduceMotion keeps rendered frame static across ticks.
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        final staticState = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        final static0 = (await tester.runAsync(
          () =>
              TownMapArt.rasterizeFrameForTest(staticState.currentFrameState!),
        ))!;
        await tester.pump(const Duration(milliseconds: 420));
        final static1 = (await tester.runAsync(
          () =>
              TownMapArt.rasterizeFrameForTest(staticState.currentFrameState!),
        ))!;
        expect(buffersEqual(static0, static1), isTrue);
      },
    );

    testWidgets(
      '3. street/drive travel pre-bakes target room BEFORE first interior tick and reuses cache on entry',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        final cache = TownRoomVisualCache();
        final store = _seededSaveStore();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId)) {
              final b = pack.layout.buildingById(buildingId);
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: b?.entryRoomId,
                  clearPrompt: true,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: 'home',
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownEntryScreen(
              services: services,
              spritePack: spritePack,
              roomCache: cache,
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomKeys.mapButtonKey), findsOneWidget);
        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);

        final mapState = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        expect(
          cache.hasBaked('town_square', 'plaza_square', pack: pack),
          isFalse,
        );

        // Select La plaza to initiate drive travel.
        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('town_square')),
        );
        expect(mapState.isTravelling, isTrue);
        expect(mapState.travellingToBuildingId, 'town_square');
        expect(TownSaveStore.isMapOpen(store), isTrue);
        expect(mapState.activeRoute?.mode, TownTravelMode.drive);
        expect(find.byKey(TownMapKeys.travelBannerKey), findsOneWidget);

        // Target room is ALREADY pre-baked during travel before arrival!
        expect(mapState.targetRoomPrebaked, isTrue);
        expect(
          cache.hasBaked('town_square', 'plaza_square', pack: pack),
          isTrue,
        );
        final buildCountDuringTravel = cache.buildCount;

        // Capture immutable mid-travel frame states before arrival.
        final midFrameState0 = mapState.currentFrameState!;
        await tester.pump(const Duration(milliseconds: 220));
        final midFrameState1 = mapState.currentFrameState!;

        // Complete travel animation -> enters La plaza with zero re-bake.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(engine.commands, contains(const TravelTo('town_square')));
        expect(find.byType(TownRoomScreen), findsOneWidget);
        expect(TownSaveStore.isMapOpen(store), isFalse);
        expect(find.text('La plaza'), findsWidgets);
        expect(cache.buildCount, buildCountDuringTravel);
        expect(cache.cacheHitCount, greaterThanOrEqualTo(1));

        // Verify mid-travel frames mutated pixels along the street route.
        final midFrame0 = (await tester.runAsync(
          () => TownMapArt.rasterizeFrameForTest(midFrameState0),
        ))!;
        final midFrame1 = (await tester.runAsync(
          () => TownMapArt.rasterizeFrameForTest(midFrameState1),
        ))!;
        expect(buffersEqual(midFrame0, midFrame1), isFalse);

        // Plaza ticks forward cleanly (GPU 3D Canvas or 2D).
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        Future<Uint32List> capture() => tester
            .runAsync(() async {
              return roomState.currentFrame3d != null
                  ? await rasterize3dFrameForTest(
                      roomState.currentFrame3d!,
                      width: roomState.currentFrame.w,
                      height: roomState.currentFrame.h,
                      cam: roomState.currentCamera,
                    )
                  : Uint32List.fromList(roomState.currentPixels);
            })
            .then((v) => v!);
        final plazaFrame0 = await capture();
        await tester.pump(const Duration(milliseconds: 280));
        final plazaFrame1 = await capture();
        expect(buffersEqual(plazaFrame0, plazaFrame1), isFalse);
      },
    );
  });

  group('TownMapScreen & TownRoomScreen — Time Blocks & Sleep Cycle', () {
    testWidgets(
      '4. all 5 time blocks shift map and room pixel buffers, and bed tap or Sleep button advances day to morning',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();

        // Check all 5 time blocks produce pairwise distinct TownMapArt buffers.
        final mapBuffers = <TownTimeBlock, Uint32List>{};
        for (final block in TownTimeBlock.values) {
          final frameState = TownMapArt.prepareFrame(
            width: 216,
            height: 288,
            layout: pack.layout,
            snapshot: TownSnapshot(
              currentBuildingId: 'home',
              currentRoomId: 'home_room',
              timeBlock: block,
              townDay: 1,
              money: 25,
              appearance: CreatorCatalog.defaultAppearance,
              unlockedBuildingIds: const {
                'home',
                'grocery_store',
                'town_square',
              },
            ),
            animSeconds: 0.0,
            spritePack: spritePack,
          );
          mapBuffers[block] = (await tester.runAsync(
            () => TownMapArt.rasterizeFrameForTest(frameState),
          ))!;
        }
        final blocks = TownTimeBlock.values;
        for (var i = 0; i < blocks.length; i++) {
          for (var j = i + 1; j < blocks.length; j++) {
            expect(
              buffersEqual(mapBuffers[blocks[i]]!, mapBuffers[blocks[j]]!),
              isFalse,
              reason:
                  'Map buffers for ${blocks[i].name} and ${blocks[j].name} should differ',
            );
          }
        }

        // Check all 5 time blocks shift Home and Plaza room buffers too.
        final cache = TownRoomVisualCache();
        for (final target in const [
          (buildingId: 'home', roomId: 'home_room', isHome: true),
          (buildingId: 'town_square', roomId: 'plaza_square', isHome: false),
        ]) {
          final layout = pack.rooms[target.roomId]!;
          final bundle = cache.getOrBuild(
            layout: layout,
            pack: pack,
            isHomeBuilding: target.isHome,
          );
          final roomBuffers = <TownTimeBlock, Uint32List>{};
          for (final block in blocks) {
            final snap = TownSnapshot(
              currentBuildingId: target.buildingId,
              currentRoomId: target.roomId,
              timeBlock: block,
              townDay: 1,
              money: 25,
              appearance: CreatorCatalog.defaultAppearance,
              unlockedBuildingIds: const {
                'home',
                'grocery_store',
                'town_square',
              },
            );
            final w = bundle.pictureW;
            final h = bundle.pictureH;
            final pp = PpEngine(
              w: w,
              h: h,
              s: bundle.scene3d?.scale ?? 26,
              originX: bundle.scene3d?.originX ?? 0,
              originY: bundle.scene3d?.originY ?? 0,
            );
            final display = Uint32List(w * h);
            final frame = StoryFrame(w, h, 1);
            final flags = TownVisualFlags.computeFlags(
              layout: layout,
              snapshot: snap,
              isHomeBuilding: target.isHome,
              activeHomeItemToggles: const {},
            );
            bundle.renderFrame(
              engine: pp,
              display: display,
              frame: frame,
              cam: [0, 0, w, h],
              snapshot: snap,
              pack: pack,
              isHomeBuilding: target.isHome,
              activeFlags: flags,
              activeHomeItemToggles: const {},
              playerX: 108,
              playerY: 260,
              playerDirection: CreatorDirection.front,
              playerPose: CreatorPose.idle,
              animTick: 0,
              spritePack: spritePack,
            );
            roomBuffers[block] = bundle.is3dRoom
                ? (await tester.runAsync(
                    () => rasterize3dFrameForTest(bundle.last3dFrame!),
                  ))!
                : display;
          }
          for (var i = 0; i < blocks.length; i++) {
            for (var j = i + 1; j < blocks.length; j++) {
              expect(
                buffersEqual(roomBuffers[blocks[i]]!, roomBuffers[blocks[j]]!),
                isFalse,
                reason:
                    '${target.roomId} buffers for ${blocks[i].name} and ${blocks[j].name} should differ',
              );
            }
          }
        }

        // Bed tap at Home during night dispatches SleepAtHome, advances day,
        // resets to morning, shows calm sleep transition, and settles cleanly.
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.night,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd is SleepAtHome) {
              final next = TownSnapshot(
                currentBuildingId: 'home',
                currentRoomId: 'home_room',
                timeBlock: TownTimeBlock.morning,
                townDay: eng.state.townDay + 1,
                money: eng.state.money,
                appearance: eng.state.appearance,
                unlockedBuildingIds: eng.state.unlockedBuildingIds,
              );
              eng.emitSnapshot(next);
              return TownDayAdvancedEvent(
                townDay: next.townDay,
                timeBlock: TownTimeBlock.morning,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final nightPixels = roomState.currentFrame3d != null
            ? (await tester.runAsync(
                () => rasterize3dFrameForTest(
                  roomState.currentFrame3d!,
                  width: roomState.currentFrame.w,
                  height: roomState.currentFrame.h,
                  cam: roomState.currentCamera,
                ),
              ))!
            : Uint32List.fromList(roomState.currentPixels);

        // Bed touchArea is (x: 24, y: 190, w: 56, h: 48) -> center (52, 214).
        // When not tired, first tap names the bed without sleeping.
        await tapScenePixel(tester, 52, 214, area: 'home_bed');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(
          engine.commands,
          contains(const TapObject('home_bed', itemId: 'cama')),
        );
        expect(engine.state.townDay, 1);

        // Second tap on the same bed dispatches SleepAtHome.
        await tapScenePixel(tester, 52, 214, area: 'home_bed');

        expect(engine.commands, contains(const SleepAtHome()));
        expect(engine.state.townDay, 2);
        expect(engine.state.timeBlock, TownTimeBlock.morning);
        expect(roomState.isSleepTransitionActive, isTrue);
        expect(find.byKey(TownRoomKeys.sleepTransitionKey), findsOneWidget);
        expect(find.text(TownWording.dayLabel(2)), findsOneWidget);
        expect(find.text(TownWording.sleepingMessage), findsOneWidget);
        final morningPixels = roomState.currentFrame3d != null
            ? (await tester.runAsync(
                () => rasterize3dFrameForTest(
                  roomState.currentFrame3d!,
                  width: roomState.currentFrame.w,
                  height: roomState.currentFrame.h,
                  cam: roomState.currentCamera,
                ),
              ))!
            : roomState.currentPixels;
        expect(buffersEqual(nightPixels, morningPixels), isFalse);

        // Transition completes cleanly.
        await tester.pump(TownMotion.sleepTransition);
        await tester.pump();
        expect(roomState.isSleepTransitionActive, isFalse);
        expect(find.byKey(TownRoomKeys.sleepTransitionKey), findsNothing);
        expect(find.byKey(TownRoomKeys.sleepButtonKey), findsNothing);
      },
    );
  });

  group('Plans in Action — Scheduled Visit Arrival', () {
    testWidgets(
      '5. travelling to scheduled building resolves plan on real clock and triggers neighbour encounter, while unscheduled travel does not',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        final clips = FakeClipPlayer();
        const duePlan = TownPlan(
          id: 'plan_plaza_1',
          wordId: 'item_guitar',
          buildingId: 'town_square',
          townDay: 1,
          timeBlock: TownTimeBlock.afternoon,
        );
        final store = _seededSaveStore(
          timeBlock: TownTimeBlock.afternoon,
          activePlans: const [duePlan],
        );
        var gradedOnRealClock = false;

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.afternoon,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
            activePlans: const [duePlan],
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId)) {
              final b = pack.layout.buildingById(buildingId);
              final matched = eng.state.activePlans
                  .where(
                    (p) =>
                        p.buildingId == buildingId &&
                        p.townDay == eng.state.townDay &&
                        p.timeBlock == eng.state.timeBlock,
                  )
                  .toList();
              final remaining = eng.state.activePlans
                  .where((p) => !matched.contains(p))
                  .toList();
              eng.emitSnapshot(
                TownSnapshot(
                  currentBuildingId: buildingId,
                  currentRoomId: b?.entryRoomId,
                  timeBlock: eng.state.timeBlock,
                  townDay: eng.state.townDay,
                  money: eng.state.money,
                  appearance: eng.state.appearance,
                  unlockedBuildingIds: eng.state.unlockedBuildingIds,
                  activePlans: remaining,
                ),
              );
              if (matched.isNotEmpty) {
                gradedOnRealClock = true;
                return TownPlanResolvedEvent(
                  plan: matched.first,
                  remembered: true,
                  gradedOnRealClock: true,
                );
              }
              return TownTravelledEvent(
                fromBuildingId: 'home',
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
              );
            }
            if (cmd case TapPerson(:final npcId)) {
              return TownDialogueEvent(
                speakerId: npcId,
                text: '¡Qué bueno verte a tiempo!',
                clipId: 'clip_plan_greet',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          clips: clips,
          townStore: store,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Open TownMapScreen and confirm clock indicator appears on La plaza.
        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        expect(
          find.byKey(TownMapKeys.planIndicatorKey('town_square')),
          findsOneWidget,
        );

        // Travel to La plaza via TownMapScreen.
        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('town_square')),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();

        expect(gradedOnRealClock, isTrue);
        expect(engine.state.activePlans, isEmpty);
        expect(engine.commands, contains(const TapPerson('abuelo')));
        expect(find.byKey(TownRoomKeys.planEncounterBannerKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        for (final word in const ['¡Qué', 'bueno', 'verte', 'a', 'tiempo!']) {
          expect(find.text(word), findsOneWidget);
        }
        expect(clips.played, contains('clip_plan_greet'));

        // Travel to grocery_store via TownMapScreen (no due plan) does NOT auto-trigger TapPerson.
        final tapCountBefore = engine.commands.whereType<TapPerson>().length;
        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('grocery_store')),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();
        expect(engine.commands.whereType<TapPerson>().length, tapCountBefore);
      },
    );
  });

  group('TownMapScreen — Multi-language, RTL & Short Landscape', () {
    testWidgets(
      '6. renders cleanly in French (LTR), Arabic (RTL), and short landscape 844x360',
      (tester) async {
        // French LTR.
        setPhoneViewport(tester);
        final frenchLanguage = Language(
          code: 'fr',
          englishName: 'French',
          nativeName: 'Français',
          recognitionLocale: 'fr-FR',
          direction: LanguageDirection.ltr,
          script: 'Latn',
          partnerName: 'Camille',
          callAgentId: 'agent_fr',
          micWords: const {
            'ready': 'Parler',
            'listening': 'Écoute',
            'thinking': 'Un instant',
            'theySpeak': 'Écoute',
            'right': 'Bien',
            'notYet': 'Réessaie',
          },
          tabNames: const {
            'library': 'Biblio',
            'words': 'Mots',
            'map': 'Carte',
            'speak': 'Parler',
            'me': 'Moi',
          },
        );
        final frPack = _makeCoherentTownPack(
          language: frenchLanguage,
          signsOverride: const {
            'sign_home': 'Maison',
            'sign_grocery_store': 'Épicerie',
            'sign_plaza': 'La place',
          },
        );
        final frEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
        );
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(engine: frEngine, pack: frPack),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Maison'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Arabic RTL.
        final arabicLanguage = Language(
          code: 'ar',
          englishName: 'Arabic',
          nativeName: 'العربية',
          recognitionLocale: 'ar-EG',
          direction: LanguageDirection.rtl,
          script: 'Arab',
          partnerName: 'Nadia',
          callAgentId: 'agent_ar',
          micWords: const {
            'ready': 'تحدث',
            'listening': 'استمع',
            'thinking': 'لحظة',
            'theySpeak': 'يستمع',
            'right': 'صحيح',
            'notYet': 'حاول',
          },
          tabNames: const {
            'library': 'مكتبة',
            'words': 'كلمات',
            'map': 'خريطة',
            'speak': 'تحدث',
            'me': 'أنا',
          },
        );
        final arPack = _makeCoherentTownPack(
          language: arabicLanguage,
          signsOverride: const {
            'sign_home': 'البيت',
            'sign_grocery_store': 'الدكان',
            'sign_plaza': 'الساحة',
          },
        );
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(engine: frEngine, pack: arPack),
              spritePack: spritePack,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pump();
        expect(find.text('البيت'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Short landscape 844x360.
        tester.view.physicalSize = const Size(844, 360);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(engine: frEngine, pack: frPack),
              spritePack: spritePack,
              onBackToRoom: () {},
            ),
            surfaceSize: const Size(844, 360),
          ),
        );
        await tester.pump();
        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Review Regression Tests — Sky Mask, Travel Guard & Arrival Room', () {
    test('7. the plaza sky is baked per time block: five blocks give five different skies', () async {
      final base = _makeCoherentTownPack();
      final basePlaza = base.rooms['plaza_square']!;
      final plazaWithSkyProps = TownRoomLayout(
        id: basePlaza.id,
        buildingId: basePlaza.buildingId,
        level: basePlaza.level,
        sizeW: basePlaza.sizeW,
        sizeH: basePlaza.sizeH,
        spots: basePlaza.spots,
        touchAreas: [
          ...basePlaza.touchAreas,
          const TownTouchArea(
            id: 'ta_plaza_cloud',
            itemId: 'item_cloud',
            x: 132,
            y: 64,
            w: 54,
            h: 26,
          ),
          const TownTouchArea(
            id: 'ta_plaza_wind',
            itemId: 'item_wind',
            x: 30,
            y: 72,
            w: 44,
            h: 24,
          ),
        ],
        signAnchors: basePlaza.signAnchors,
        walkablePolygon: basePlaza.walkablePolygon,
        dynamicOverlays: basePlaza.dynamicOverlays,
      );
      final items = Map<String, TownItem>.of(base.items)
        ..['item_cloud'] = TownItem(
          id: 'item_cloud',
          lemma: 'nube',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          tags: const {'plaza'},
        )
        ..['item_wind'] = TownItem(
          id: 'item_wind',
          lemma: 'viento',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          tags: const {'plaza'},
        );
      final pack = FakeTownPack(
        layout: base.layout,
        items: items,
        rooms: {...base.rooms, 'plaza_square': plazaWithSkyProps},
        npcs: base.npcs,
        signs: base.signs,
      );

      final bundle = TownRoomVisualBundle.build(
        layout: plazaWithSkyProps,
        pack: pack,
        isHomeBuilding: false,
      );
      // Exposed sky renders distinctly across all 5 time blocks, while the
      // baked cloud center retains distinct prop contrast against nearby sky.
      final exposedSkyByBlock = <TownTimeBlock, int>{};
      for (final block in TownTimeBlock.values) {
        final snap = TownSnapshot(
          currentBuildingId: 'town_square',
          currentRoomId: 'plaza_square',
          timeBlock: block,
          townDay: 1,
          money: 25,
          appearance: CreatorCatalog.defaultAppearance,
          unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
        );
        final w = bundle.pictureW;
        final h = bundle.pictureH;
        final flags = TownVisualFlags.computeFlags(
          layout: plazaWithSkyProps,
          snapshot: snap,
          isHomeBuilding: false,
          activeHomeItemToggles: const {},
        );
        bundle.renderFrame(
          frame: StoryFrame(w, h, 1),
          cam: [0, 0, w, h],
          snapshot: snap,
          pack: pack,
          isHomeBuilding: false,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: 108,
          playerY: 260,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: spritePack,
        );
        final display = await rasterize3dFrameForTest(bundle.last3dFrame!);
        final sampleRect = bundle.projectedRectForItemOrTouchArea(
          'ta_plaza_cloud',
          block: block,
        )!;
        final sx = (sampleRect.x + sampleRect.w * 0.5).round().clamp(0, w - 1);
        final sy = (sampleRect.y + sampleRect.h * 0.5).round().clamp(0, h - 1);
        exposedSkyByBlock[block] = display[sy * w + sx];
      }
      expect(exposedSkyByBlock.values.toSet().length, 5);
    });

    testWidgets(
      '8. rejected TravelTo (TownNoOpEvent) and unlocked building without room stay on map with travelUnavailableHint',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        var travelCallbackCount = 0;

        // Case A: engine rejects TravelTo with TownNoOpEvent(reason: 'unknown_room').
        final rejectingEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd is TravelTo) {
              return const TownNoOpEvent(reason: 'unknown_room');
            }
            return const TownNoOpEvent();
          },
        );
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(engine: rejectingEngine, pack: pack),
              spritePack: spritePack,
              onTravelCompleted: (_, _) => travelCallbackCount++,
            ),
          ),
        );
        await tester.pump();

        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('town_square')),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();

        expect(travelCallbackCount, 0);
        expect(rejectingEngine.state.currentBuildingId, 'home');
        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);
        expect(find.byKey(TownMapKeys.lockedHintKey), findsOneWidget);
        expect(find.text(TownWording.travelUnavailableHint), findsOneWidget);

        // Case B: unlocked building with no room in pack.rooms does not animate.
        final layoutWithMissingRoom = TownLayout(
          nodes: pack.layout.nodes,
          streets: pack.layout.streets,
          buildings: [
            for (final b in pack.layout.buildings)
              if (b.id == 'diner')
                TownBuilding(
                  id: 'diner',
                  nodeId: b.nodeId,
                  lockedUntilLevel: CefrLevel.a1,
                  entryRoomId: 'missing_diner_room',
                  primaryArea: NeedArea.hungry,
                )
              else
                b,
          ],
        );
        final missingRoomPack = FakeTownPack(
          layout: layoutWithMissingRoom,
          items: pack.items,
          rooms: pack.rooms,
          npcs: pack.npcs,
          signs: pack.signs,
        );
        final missingRoomEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'diner'},
          ),
        );
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: missingRoomEngine,
                pack: missingRoomPack,
              ),
              spritePack: spritePack,
              onTravelCompleted: (_, _) => travelCallbackCount++,
            ),
          ),
        );
        await tester.pump();

        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('diner')),
        );
        final mapState = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        expect(mapState.isTravelling, isFalse);
        expect(missingRoomEngine.commands.whereType<TravelTo>(), isEmpty);
        expect(travelCallbackCount, 0);
        expect(find.byKey(TownMapKeys.lockedHintKey), findsOneWidget);
        expect(find.text(TownWording.travelUnavailableHint), findsOneWidget);
      },
    );

    testWidgets(
      '9. travelling from Home to La plaza renders TownRoomScreen for town_square / plaza_square with La plaza sign',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeCoherentTownPack();
        final store = _seededSaveStore();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId)) {
              final b = pack.layout.buildingById(buildingId);
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: b?.entryRoomId,
                  clearPrompt: true,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: 'home',
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byType(TownRoomScreen), findsOneWidget);
        expect(find.text('Casa'), findsWidgets);

        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        await tapWidget(
          tester,
          find.byKey(TownMapKeys.buildingCardKey('town_square')),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();

        expect(engine.state.currentBuildingId, 'town_square');
        expect(engine.state.currentRoomId, 'plaza_square');
        expect(find.byType(TownRoomScreen), findsOneWidget);
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.currentVisualBundle?.layout.id, 'plaza_square');
        expect(roomState.currentVisualBundle?.isHomeBuilding, isFalse);
        expect(find.text('La plaza'), findsWidgets);
      },
    );
  });

  group('TownMapArt — Meshy Sprites, Vehicles, BakedSet Cache & Source Guard', () {
    test('10. Meshy ext_* sprites and prop_padlock render visibly vs 3D fallback', () async {
      TownWorldSpritePack.resetCacheForTest();
      final world = await TownWorldSpritePack.load();
      TownMapArt.clearCacheForTest();

      final base = _makeCoherentTownPack();
      // Extend layout with park, bus_stop, clothing_shop so all archetypes & parked vehicles appear.
      final richLayout = TownLayout(
        nodes: [
          ...base.layout.nodes,
          const TownNode(id: 'node_town_park', x: 160, y: 140),
          const TownNode(id: 'node_clothing_shop', x: 360, y: 140),
        ],
        streets: [
          ...base.layout.streets,
          TownStreet(
            id: 'street_family_park',
            fromNodeId: 'node_family_house',
            toNodeId: 'node_town_park',
            waypoints: const [(x: 110.0, y: 140.0)],
          ),
          TownStreet(
            id: 'street_park_plaza',
            fromNodeId: 'node_town_park',
            toNodeId: 'node_town_square',
            waypoints: const [(x: 210.0, y: 140.0)],
          ),
          TownStreet(
            id: 'street_shop_row',
            fromNodeId: 'node_town_square',
            toNodeId: 'node_clothing_shop',
            waypoints: const [(x: 310.0, y: 140.0)],
          ),
        ],
        buildings: [
          ...base.layout.buildings,
          TownBuilding(
            id: 'town_park',
            nodeId: 'node_town_park',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'plaza_square',
            primaryArea: NeedArea.lonely,
          ),
          TownBuilding(
            id: 'bus_stop',
            nodeId: 'node_bus_stop',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'plaza_square',
            primaryArea: NeedArea.bills,
          ),
          TownBuilding(
            id: 'clothing_shop',
            nodeId: 'node_clothing_shop',
            lockedUntilLevel: CefrLevel.a2,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.messyHome,
          ),
        ],
      );
      final snap = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {
          'home',
          'grocery_store',
          'town_square',
          'town_park',
          'bus_stop',
        },
      );

      final worldFrame = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: richLayout,
        snapshot: snap,
        animSeconds: 0.0,
        spritePack: spritePack,
        worldSprites: world,
        pack: base,
      );
      final worldRects = worldFrame.hitRects;
      final worldPix = await TownMapArt.rasterizeFrameForTest(worldFrame);
      expect(worldRects.length, richLayout.buildings.length);

      // Verify fallback renders distinctly when worldSprites is explicitly null
      // and root cache is cleared.
      TownWorldSpritePack.resetCacheForTest();
      final fallbackFrame = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: richLayout,
        snapshot: snap,
        animSeconds: 0.0,
        spritePack: spritePack,
        worldSprites: null,
        pack: base,
      );
      final fallbackPix = await TownMapArt.rasterizeFrameForTest(fallbackFrame);
      expect(buffersEqual(worldPix, fallbackPix), isFalse);

      // Re-prime root cache for other tests.
      await TownWorldSpritePack.load();

      // Verify padlock sprite colors are present over locked building doorway (diner/bank/clothing_shop).
      final lockRect = worldRects['bank']!;
      final lockColors = <int>{};
      final x0 = lockRect.x.round().clamp(0, 215);
      final y0 = lockRect.y.round().clamp(0, 383);
      final x1 = (lockRect.x + lockRect.w).round().clamp(0, 216);
      final y1 = (lockRect.y + lockRect.h).round().clamp(0, 384);
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          lockColors.add(worldPix[y * 216 + x]);
        }
      }
      expect(lockColors.length, greaterThan(10));
    });

    test('11. Meshy veh_* sprites render across all 4 cardinal directions plus parked vehicles', () async {
      final world = await TownWorldSpritePack.load();
      TownMapArt.clearCacheForTest();

      // Build a 4-way intersection layout to exercise left, right, front, back travel.
      final crossLayout = TownLayout(
        nodes: const [
          TownNode(id: 'node_center', x: 150, y: 150),
          TownNode(id: 'node_left', x: 50, y: 150),
          TownNode(id: 'node_right', x: 250, y: 150),
          TownNode(id: 'node_up', x: 150, y: 50),
          TownNode(id: 'node_down', x: 150, y: 250),
        ],
        streets: [
          TownStreet(
            id: 's_l',
            fromNodeId: 'node_center',
            toNodeId: 'node_left',
          ),
          TownStreet(
            id: 's_r',
            fromNodeId: 'node_center',
            toNodeId: 'node_right',
          ),
          TownStreet(id: 's_u', fromNodeId: 'node_center', toNodeId: 'node_up'),
          TownStreet(
            id: 's_d',
            fromNodeId: 'node_center',
            toNodeId: 'node_down',
          ),
        ],
        buildings: [
          TownBuilding(
            id: 'home',
            nodeId: 'node_center',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'home_room',
            primaryArea: NeedArea.tired,
          ),
          TownBuilding(
            id: 'grocery_store',
            nodeId: 'node_left',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.hungry,
          ),
          TownBuilding(
            id: 'town_square',
            nodeId: 'node_right',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'plaza_square',
            primaryArea: NeedArea.lonely,
          ),
          TownBuilding(
            id: 'clothing_shop',
            nodeId: 'node_up',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.messyHome,
          ),
          TownBuilding(
            id: 'diner',
            nodeId: 'node_down',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.hungry,
          ),
        ],
      );

      final snap = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {
          'home',
          'grocery_store',
          'town_square',
          'clothing_shop',
          'diner',
        },
      );

      final idlePix = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: crossLayout,
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: world,
        ),
      );

      final dirBuffers = <String, Uint32List>{};
      for (final vehicle in [
        'veh_car_sedan',
        'veh_bus',
        'veh_bicycle',
        'veh_moto_red',
      ]) {
        for (final target in const [
          (node: 'node_left', dir: CreatorDirection.left),
          (node: 'node_right', dir: CreatorDirection.right),
          (node: 'node_down', dir: CreatorDirection.front),
          (node: 'node_up', dir: CreatorDirection.back),
        ]) {
          final route = TownStreetRouter.shortestPath(
            crossLayout,
            'node_center',
            target.node,
          );
          expect(route.directionAt(0.5), target.dir);
          final pix = await TownMapArt.rasterizeFrameForTest(
            TownMapArt.prepareFrame(
              width: 216,
              height: 384,
              layout: crossLayout,
              snapshot: snap,
              animSeconds: 0.0,
              spritePack: spritePack,
              worldSprites: world,
              activeRoute: route,
              travelProgress: 0.5,
              travelVehicleOverride: vehicle,
            ),
          );
          expect(
            buffersEqual(idlePix, pix),
            isFalse,
            reason: '$vehicle moving ${target.dir.name} should mutate frame',
          );
          dirBuffers['$vehicle:${target.dir.name}'] = pix;
        }
      }

      // Left vs Right vs Front vs Back renders distinct frames for veh_car_sedan.
      expect(
        buffersEqual(
          dirBuffers['veh_car_sedan:left']!,
          dirBuffers['veh_car_sedan:right']!,
        ),
        isFalse,
      );
      expect(
        buffersEqual(
          dirBuffers['veh_car_sedan:front']!,
          dirBuffers['veh_car_sedan:back']!,
        ),
        isFalse,
      );
    });

    test('12. BakedSet LRU cache reuses static bake across ticks and re-bakes on timeBlock change', () async {
      final world = await TownWorldSpritePack.load();
      TownMapArt.clearCacheForTest();
      expect(TownMapArt.bakeCountForTest, 0);

      final pack = _makeCoherentTownPack();

      TownSnapshot makeSnap(TownTimeBlock block) => TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: block,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {'home', 'grocery_store', 'town_square'},
      );

      for (var tick = 0; tick < 6; tick++) {
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: pack.layout,
          snapshot: makeSnap(TownTimeBlock.morning),
          animSeconds: tick / 60.0,
          spritePack: spritePack,
          worldSprites: world,
          pack: pack,
        );
      }
      expect(TownMapArt.bakeCountForTest, 1);

      // Switching timeBlock triggers one new bake, then ticks reuse it.
      TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: pack.layout,
        snapshot: makeSnap(TownTimeBlock.evening),
        animSeconds: 0.0,
        spritePack: spritePack,
        worldSprites: world,
        pack: pack,
      );
      expect(TownMapArt.bakeCountForTest, 2);

      TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: pack.layout,
        snapshot: makeSnap(TownTimeBlock.evening),
        animSeconds: 0.05,
        spritePack: spritePack,
        worldSprites: world,
        pack: pack,
      );
      expect(TownMapArt.bakeCountForTest, 2);

      // Switching back to morning hits the LRU cache without re-baking.
      TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: pack.layout,
        snapshot: makeSnap(TownTimeBlock.morning),
        animSeconds: 0.07,
        spritePack: spritePack,
        worldSprites: world,
        pack: pack,
      );
      expect(TownMapArt.bakeCountForTest, 2);
    });

    test('13. town_map_art.dart contains zero fillRect helpers or calls', () {
      final src = File('lib/src/town_map_art.dart').readAsStringSync();
      expect(src.contains('fillRect'), isFalse);
    });

    test('14. changing street waypoint coordinates invalidates bake cache and updates pixels', () async {
      final world = await TownWorldSpritePack.load();
      TownMapArt.clearCacheForTest();

      TownLayout makeBentLayout(double midY) => TownLayout(
        nodes: const [
          TownNode(id: 'node_home', x: 60, y: 140),
          TownNode(id: 'node_grocery_store', x: 260, y: 140),
        ],
        streets: [
          TownStreet(
            id: 'street_main',
            fromNodeId: 'node_home',
            toNodeId: 'node_grocery_store',
            waypoints: [(x: 160.0, y: midY)],
          ),
        ],
        buildings: [
          TownBuilding(
            id: 'home',
            nodeId: 'node_home',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'home_room',
            primaryArea: NeedArea.tired,
          ),
          TownBuilding(
            id: 'grocery_store',
            nodeId: 'node_grocery_store',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.hungry,
          ),
        ],
      );

      final snap = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {'home', 'grocery_store'},
      );

      final pixA = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: makeBentLayout(140.0),
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: world,
        ),
      );
      expect(TownMapArt.bakeCountForTest, 1);

      // Same node count and waypoint count (1), different waypoint y-coordinate.
      final pixB = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: makeBentLayout(240.0),
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: world,
        ),
      );
      expect(TownMapArt.bakeCountForTest, 2);
      expect(buffersEqual(pixA, pixB), isFalse);
    });

    test('15. TownTravelMode.drive with worldSprites == null uses 3D vehicle fallback distinct from walk', () async {
      TownWorldSpritePack.resetCacheForTest();
      TownMapArt.clearCacheForTest();

      final layout = TownLayout(
        nodes: const [
          TownNode(id: 'node_a', x: 60, y: 160),
          TownNode(id: 'node_b', x: 160, y: 160),
          TownNode(id: 'node_c', x: 260, y: 160),
        ],
        streets: [
          TownStreet(id: 's1', fromNodeId: 'node_a', toNodeId: 'node_b'),
          TownStreet(id: 's2', fromNodeId: 'node_b', toNodeId: 'node_c'),
        ],
        buildings: [
          TownBuilding(
            id: 'home',
            nodeId: 'node_a',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'home_room',
            primaryArea: NeedArea.tired,
          ),
          TownBuilding(
            id: 'grocery_store',
            nodeId: 'node_c',
            lockedUntilLevel: CefrLevel.a1,
            entryRoomId: 'colmado_interior',
            primaryArea: NeedArea.hungry,
          ),
        ],
      );
      final snap = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {'home', 'grocery_store'},
      );
      final baseRoute = TownStreetRouter.shortestPath(
        layout,
        'node_a',
        'node_c',
      );
      expect(baseRoute.mode, TownTravelMode.drive);
      final walkRoute = TownRoutePath(
        streetIds: baseRoute.streetIds,
        nodeIds: baseRoute.nodeIds,
        waypoints: baseRoute.waypoints,
        totalLength: baseRoute.totalLength,
        mode: TownTravelMode.walk,
      );

      final drivePix = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: layout,
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: null,
          activeRoute: baseRoute,
          travelProgress: 0.5,
        ),
      );

      final walkPix = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: layout,
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: null,
          activeRoute: walkRoute,
          travelProgress: 0.5,
        ),
      );

      expect(buffersEqual(drivePix, walkPix), isFalse);

      // Re-prime root cache for any subsequent tests.
      await TownWorldSpritePack.load();
    });
  });

  group('3D Isometric Bake, Full-Bleed Chrome, and textScaler=2.0 Overflow Guards', () {
    Future<void> loadNocheFontsForTest() async {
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

    FakeTownPack loadRealPack(String langCode, Language language) {
      final content = TownShotContent.load(langCode);
      final dir = '${repoRoot().path}/content/town/$langCode';
      final signsFile = File('$dir/signs.json');
      final signs = <String, String>{};
      if (signsFile.existsSync()) {
        final raw =
            jsonDecode(signsFile.readAsStringSync()) as Map<String, dynamic>;
        for (final e in raw.entries) {
          if (e.value is String) {
            signs[e.key] = e.value as String;
          }
        }
      }
      return FakeTownPack(
        language: language,
        layout: content.pack.layout,
        items: content.pack.items,
        rooms: content.pack.rooms,
        npcs: content.npcs,
        signs: signs,
      );
    }

    final Language frenchTestLanguage = Language(
      code: 'fr',
      englishName: 'French',
      nativeName: 'Français',
      recognitionLocale: 'fr-FR',
      direction: LanguageDirection.ltr,
      script: 'Latn',
      partnerName: 'Camille',
      callAgentId: 'agent_french_test',
      micWords: Language.spanish.micWords,
      tabNames: Language.spanish.tabNames,
    );

    test(
      'No fort route or straight-line fallback, beach to shop stays connected',
      () {
        final layout = loadRealPack('es', Language.spanish).layout;
        final route = TownStreetRouter.shortestPath(
          layout,
          'node_town_beach',
          'node_clothing_shop',
        );
        expect(route.streetIds, isNotEmpty);
        expect(route.nodeIds, isNot(contains('node_town_fort')));
        final retired = TownStreetRouter.shortestPath(
          layout,
          'node_town_beach',
          'node_town_fort',
        );
        expect(retired.streetIds, isEmpty);
        expect(retired.waypoints, isEmpty);
      },
    );

    test('16. 14-building / 17-street es 3D bake + fr/ar 1D fallback layouts project cleanly', () async {
      TownWorldSpritePack.resetCacheForTest();
      TownMapArt.clearCacheForTest();

      final esPack = loadRealPack('es', Language.spanish);
      final world = await TownWorldSpritePack.load();
      final spritePack = await CreatorSpritePack.load();

      final layout = TownStreetRouter.mapLayout(esPack.layout);
      expect(layout.nodes, hasLength(14));
      expect(layout.streets, hasLength(17));
      expect(layout.buildings, hasLength(14));
      expect(layout.nodeById('node_town_fort'), isNull);
      expect(layout.buildingById('town_fort'), isNull);
      expect(
        layout.streets.map((s) => s.id),
        isNot(contains('street_coastal_fort')),
      );
      expect(
        layout.streets.map((s) => s.id),
        isNot(contains('street_fort_shop_link')),
      );

      final proj = TownLayoutProjection.fromLayout(
        esPack.layout,
        canvasW: 216,
        canvasH: 384,
      );
      for (final node in layout.nodes) {
        final c = proj.layoutToCanvas((x: node.x, y: node.y));
        expect(c.x.isFinite, isTrue);
        expect(c.y.isFinite, isTrue);
        expect(c.x, inInclusiveRange(0.0, 216.0));
        expect(c.y, inInclusiveRange(0.0, 384.0));
      }

      final openIds = <String>{
        'home',
        'town_square',
        'town_beach',
        'town_fort',
      };
      final blockPix = <TownTimeBlock, Uint32List>{};

      for (final block in TownTimeBlock.values) {
        final baked = TownMapBake.bake(
          layout: esPack.layout,
          projection: proj,
          block: block,
          openBuildingIds: openIds,
          pack: esPack,
        );
        expect(baked.hasOcean, isTrue);
        expect(baked.hitRects, isNot(contains('town_fort')));
        expect(baked.fountainTops, isNotEmpty);
        expect(baked.lamps, isNotEmpty);
        expect(baked.hitRects.length, 14);
        for (final entry in baked.hitRects.entries) {
          final r = entry.value;
          expect(r.x, greaterThanOrEqualTo(0), reason: '${entry.key} x');
          expect(r.y, greaterThanOrEqualTo(0), reason: '${entry.key} y');
          expect(
            r.x + r.w,
            lessThanOrEqualTo(216),
            reason: '${entry.key} right',
          );
          expect(
            r.y + r.h,
            lessThanOrEqualTo(384),
            reason: '${entry.key} bottom',
          );
          expect(r.w, greaterThanOrEqualTo(26), reason: '${entry.key} w');
          expect(r.h, greaterThanOrEqualTo(26), reason: '${entry.key} h');
        }

        final snap = TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'family_house_front',
          timeBlock: block,
          townDay: 1,
          money: 25,
          appearance: CreatorCatalog.defaultAppearance,
          unlockedBuildingIds: openIds,
        );
        blockPix[block] = await TownMapArt.rasterizeFrameForTest(
          TownMapArt.prepareFrame(
            width: 216,
            height: 384,
            layout: esPack.layout,
            snapshot: snap,
            animSeconds: 0.0,
            spritePack: spritePack,
            worldSprites: world,
          ),
        );
      }

      // All 5 times of day produce distinct atmospheric renders.
      final blocks = TownTimeBlock.values;
      for (var i = 0; i < blocks.length; i++) {
        for (var j = i + 1; j < blocks.length; j++) {
          expect(
            buffersEqual(blockPix[blocks[i]]!, blockPix[blocks[j]]!),
            isFalse,
            reason: '${blocks[i]} vs ${blocks[j]}',
          );
        }
      }

      // FR and AR 2-node 1D horizontal fallback layouts project cleanly.
      for (final pair in [
        ('fr', frenchTestLanguage),
        ('ar', arabicTestLanguage),
      ]) {
        final p = loadRealPack(pair.$1, pair.$2);
        expect(p.layout.nodes.length, 2);
        final fProj = TownLayoutProjection.fromLayout(
          p.layout,
          canvasW: 216,
          canvasH: 384,
        );
        for (final node in p.layout.nodes) {
          final c = fProj.layoutToCanvas((x: node.x, y: node.y));
          expect(c.x.isFinite, isTrue);
          expect(c.y.isFinite, isTrue);
        }
        final baked = TownMapBake.bake(
          layout: p.layout,
          projection: fProj,
          block: TownTimeBlock.morning,
          openBuildingIds: {for (final b in p.layout.buildings) b.id},
          pack: p,
        );
        expect(baked.hitRects.length, p.layout.buildings.length);
        final rects = baked.hitRects.values.toList();
        for (var i = 0; i < rects.length; i++) {
          expect(rects[i].w, greaterThanOrEqualTo(26));
          expect(rects[i].h, greaterThanOrEqualTo(26));
          for (var j = i + 1; j < rects.length; j++) {
            final overlapX =
                rects[i].x < rects[j].x + rects[j].w &&
                rects[i].x + rects[i].w > rects[j].x;
            final overlapY =
                rects[i].y < rects[j].y + rects[j].h &&
                rects[i].y + rects[i].h > rects[j].y;
            expect(
              overlapX && overlapY,
              isFalse,
              reason: '${pair.$1} hitRects $i and $j overlapped',
            );
          }
        }
      }
    });

    testWidgets(
      '17. TownRoomScreen and TownMapScreen render full-bleed edge-to-edge while HUD controls stay inside MediaQuery.padding',
      (tester) async {
        final loaded = await tester.runAsync(() async {
          TownWorldSpritePack.resetCacheForTest();
          TownMapArt.clearCacheForTest();
          final esPack = loadRealPack('es', Language.spanish);
          final world = await TownWorldSpritePack.load();
          final spritePack = await CreatorSpritePack.load();
          return (esPack, world, spritePack);
        });
        final esPack = loaded!.$1;
        final world = loaded.$2;
        final spritePack = loaded.$3;

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const pad = EdgeInsets.only(top: 64, bottom: 96);
        final progress = FakeProgressStore();
        final openIds = <String>{
          'family_house',
          'home',
          'town_square',
          'town_beach',
          'town_fort',
        };
        final frontRoom = esPack.rooms['family_house_front']!;
        final dueItem = frontRoom.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((item) => item.area != null);
        final dueItemId = dueItem.id;
        final dueArea = dueItem.area!;
        final snap = TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          areaNeeds: {dueArea: NeedSeverity.high},
          money: 25,
          appearance: CreatorCatalog.defaultAppearance,
          unlockedBuildingIds: openIds,
          activePlans: [
            TownPlan(
              id: 'plan_square',
              wordId: dueItemId,
              buildingId: 'town_square',
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
            ),
          ],
        );
        final engine = FakeTownEngine(initialState: snap);
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          progress: progress,
        );
        final now = services.clock.nowMs();
        progress.put(
          WordRecord(
            w: dueItemId,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), padding: pad),
              child: Scaffold(
                body: TownRoomScreen(
                  services: services,
                  spritePack: spritePack,
                  worldSprites: world,
                  onOpenMap: () {},
                  initialArrivalPlan: TownPlan(
                    id: 'plan_home',
                    wordId: dueItemId,
                    buildingId: 'family_house',
                    townDay: 1,
                    timeBlock: TownTimeBlock.morning,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final screenRect = tester.getRect(find.byType(TownRoomScreen));
        expect(screenRect.left, lessThanOrEqualTo(0.0));
        expect(screenRect.top, lessThanOrEqualTo(0.0));
        expect(screenRect.right, greaterThanOrEqualTo(390.0));
        expect(screenRect.bottom, greaterThanOrEqualTo(844.0));

        final roomStageRect = tester.getRect(
          find.byKey(TownRoomKeys.stagePixelViewKey),
        );
        expect(roomStageRect.left, lessThanOrEqualTo(0.0));
        expect(roomStageRect.right, greaterThanOrEqualTo(390.0));
        expect(roomStageRect.height, greaterThanOrEqualTo(844.0 * 0.60));
        expect(roomStageRect.height, lessThanOrEqualTo(844.0 * 0.68));

        final visibleKeys = [
          TownRoomKeys.mapButtonKey,
          TownRoomKeys.goalRingKey,
          TownRoomKeys.planEncounterBannerKey,
        ];
        final rects = <Key, Rect>{};
        for (final key in visibleKeys) {
          final finder = find.byKey(key);
          expect(finder, findsOneWidget, reason: '$key should be visible');
          final r = tester.getRect(finder);
          expect(r.top, greaterThanOrEqualTo(64.0), reason: '$key top');
          expect(
            r.bottom,
            lessThanOrEqualTo(844.0 - 96.0),
            reason: '$key bottom',
          );
          expect(r.left, greaterThanOrEqualTo(0.0), reason: '$key left');
          expect(r.right, lessThanOrEqualTo(390.0), reason: '$key right');
          rects[key] = r;
        }
        for (var i = 0; i < visibleKeys.length; i++) {
          for (var j = i + 1; j < visibleKeys.length; j++) {
            expect(
              rects[visibleKeys[i]]!.overlaps(rects[visibleKeys[j]]!),
              isFalse,
              reason: '${visibleKeys[i]} should not overlap ${visibleKeys[j]}',
            );
          }
        }
        // The porch is scripted: its top end is the goal ring, not need badges.
        expect(find.byKey(TownRoomKeys.needBadgeKey(dueArea)), findsNothing);
        for (final absentKey in const [
          TownRoomKeys.quietToggleKey,
          TownRoomKeys.a1DueReviewButtonKey,
          TownRoomKeys.timeBlockIndicatorKey,
          TownRoomKeys.sleepButtonKey,
          TownRoomKeys.returnDoorwayButtonKey,
          TownRoomKeys.repeatButtonKey,
        ]) {
          expect(
            find.byKey(absentKey),
            findsNothing,
            reason: '$absentKey should be absent',
          );
        }

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), padding: pad),
              child: Scaffold(
                body: TownMapScreen(
                  services: services,
                  spritePack: spritePack,
                  worldSprites: world,
                  onBackToRoom: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final visibleBuildings = TownStreetRouter.mapLayout(esPack.layout)
            .buildings;
        expect(
          find.byKey(TownMapKeys.buildingCardKey('town_fort')),
          findsNothing,
        );
        if (esPack.signs['sign_town_fort'] case final sign?) {
          expect(find.text(sign.split(' — ').first), findsNothing);
        }
        final mapStageRect = tester.getRect(
          find.byKey(TownMapKeys.pixelViewKey),
        );
        expect(mapStageRect.left, lessThanOrEqualTo(0.0));
        expect(mapStageRect.top, lessThanOrEqualTo(0.0));
        expect(mapStageRect.right, greaterThanOrEqualTo(390.0));
        expect(mapStageRect.bottom, greaterThanOrEqualTo(844.0));

        for (final key in [
          TownMapKeys.backToRoomKey,
          TownMapKeys.timeBlockKey,
          for (final b in visibleBuildings) TownMapKeys.buildingCardKey(b.id),
        ]) {
          final finder = find.byKey(key);
          expect(finder, findsOneWidget, reason: '$key should be visible');
          final r = tester.getRect(finder);
          expect(r.top, greaterThanOrEqualTo(64.0), reason: '$key top');
          expect(
            r.bottom,
            lessThanOrEqualTo(844.0 - 96.0),
            reason: '$key bottom',
          );
          expect(r.left, greaterThanOrEqualTo(0.0), reason: '$key left');
          expect(r.right, lessThanOrEqualTo(390.0), reason: '$key right');
        }
        for (final b in visibleBuildings) {
          final pinSize = tester.getSize(
            find.byKey(TownMapKeys.buildingCardKey(b.id)),
          );
          expect(
            pinSize.width,
            greaterThanOrEqualTo(NocheSize.touch),
            reason: '${b.id} touch width',
          );
          expect(
            pinSize.height,
            greaterThanOrEqualTo(NocheSize.touch),
            reason: '${b.id} touch height',
          );
        }
      },
    );

    testWidgets(
      '18. Zero RenderFlex overflow at textScaler = 2.0 across es, fr, ar at 320px and 412px widths',
      (tester) async {
        final loaded = await tester.runAsync(() async {
          TownWorldSpritePack.resetCacheForTest();
          TownMapArt.clearCacheForTest();
          await loadNocheFontsForTest();
          final world = await TownWorldSpritePack.load();
          final spritePack = await CreatorSpritePack.load();
          return (world, spritePack);
        });
        final world = loaded!.$1;
        final spritePack = loaded.$2;

        final specs = <(String, Language, TextDirection, Locale)>[
          ('es', Language.spanish, TextDirection.ltr, const Locale('es')),
          ('fr', frenchTestLanguage, TextDirection.ltr, const Locale('fr')),
          ('ar', arabicTestLanguage, TextDirection.rtl, const Locale('ar')),
        ];

        final overflowErrors = <String>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          final msg = details.exceptionAsString();
          if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
            overflowErrors.add(msg);
          } else {
            prevOnError?.call(details);
          }
        };

        try {
          for (final spec in specs) {
            final pack = loadRealPack(spec.$1, spec.$2);
            final homeRoomId = pack.rooms.keys.first;
            final firstBuildingId = pack.layout.buildings.first.id;
            final allIds = {for (final b in pack.layout.buildings) b.id};
            final itemIds = pack.items.keys.take(2).toList();
            final ownedItem = itemIds.isNotEmpty ? itemIds.first : 'bed';

            for (final width in const [320.0, 412.0]) {
              tester.view.physicalSize = Size(width, 844);
              tester.view.devicePixelRatio = 1.0;

              final progress = FakeProgressStore();
              final now = DateTime.now().millisecondsSinceEpoch;
              if (itemIds.isNotEmpty) {
                progress.put(
                  WordRecord(
                    w: itemIds.first,
                    primera: now - 100000,
                    ear: SkillRecord(etapa: 1, due: now - 1000),
                  ),
                );
              }

              final snap = TownSnapshot(
                currentBuildingId: firstBuildingId,
                currentRoomId: homeRoomId,
                timeBlock: TownTimeBlock.morning,
                townDay: 1,
                learnerLevel: CefrLevel.a1,
                money: 40,
                appearance: CreatorCatalog.defaultAppearance,
                unlockedBuildingIds: allIds,
                ownedHomeItems: [ownedItem],
              );
              final engine = FakeTownEngine(initialState: snap);
              final services = makeRoomServices(
                engine: engine,
                pack: pack,
                progress: progress,
              );

              final media = MediaQueryData(
                size: Size(width, 844),
                padding: const EdgeInsets.only(top: 64, bottom: 96),
                textScaler: const TextScaler.linear(2.0),
              );

              // A) TownRoomScreen with banners + items drawer open
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: media,
                    child: Directionality(
                      textDirection: spec.$3,
                      child: Scaffold(
                        body: TownRoomScreen(
                          services: services,
                          spritePack: spritePack,
                          worldSprites: world,
                          onOpenMap: () {},
                          onRequestGrowUp: () {},
                          initialArrivalPlan: TownPlan(
                            id: 'plan_${spec.$1}',
                            wordId: ownedItem,
                            buildingId: firstBuildingId,
                            townDay: 1,
                            timeBlock: TownTimeBlock.morning,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              await tester.pump();

              final drawerToggle = find.byKey(
                TownRoomKeys.itemsDrawerToggleKey,
              );
              if (drawerToggle.evaluate().isNotEmpty) {
                await tester.tap(drawerToggle);
                await tester.pump();
              }

              // B) TownSubtitleBar with action pills + listening options + badges
              final promptOptions = [
                for (final id in itemIds)
                  TownPromptOption(
                    id: id,
                    label: pack.items[id]?.lemma ?? id,
                    itemId: id,
                  ),
              ];
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: media,
                    child: Directionality(
                      textDirection: spec.$3,
                      child: Scaffold(
                        body: Align(
                          alignment: AlignmentDirectional.bottomCenter,
                          child: TownSubtitleBar(
                            pack: pack,
                            dir: spec.$3,
                            locale: spec.$4,
                            learnerLevel: CefrLevel.a1,
                            quietMode: false,
                            micState: NocheMicState.ready,
                            previewedQuietOptionId: null,
                            onTapWord: (
                              _, {
                              required fullSubtitle,
                              required wordIndex,
                              required anchor,
                            }) {},
                            onWalkAway: () {},
                            onListeningPick: (_) {},
                            onPreviewQuietOption: (_) {},
                            onConfirmQuietOption: (_) {},
                            showClosetAction: true,
                            speakerName: pack.npcs.values.first.name,
                            prompt: TownActivePrompt(
                              kind: TownPromptKind.listening,
                              speakerId: pack.npcs.keys.first,
                              text: TownWording.a1DueReviewSemantic(),
                              options: promptOptions,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();

              // C) TownRoomItemsDrawer with buy/use/place controls
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: media,
                    child: Directionality(
                      textDirection: spec.$3,
                      child: Scaffold(
                        body: Align(
                          alignment: AlignmentDirectional.bottomCenter,
                          child: TownRoomItemsDrawer(
                            snapshot: snap,
                            pack: pack,
                            isHome: true,
                            dir: spec.$3,
                            locale: spec.$4,
                            activeHomeItemToggles: {ownedItem},
                            onBuyItem: (_) {},
                            onPlaceHomeItem: (_) {},
                            onUseHomeItem: (_) {},
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();

              // D) TownMapScreen with all building pins + locked hint
              final lockedSnap = copyTownSnapshot(
                snap,
                unlockedBuildingIds: {firstBuildingId},
              );
              final lockedEngine = FakeTownEngine(initialState: lockedSnap);
              final mapServices = makeRoomServices(
                engine: lockedEngine,
                pack: pack,
              );
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: media,
                    child: Directionality(
                      textDirection: spec.$3,
                      child: Scaffold(
                        body: TownMapScreen(
                          services: mapServices,
                          spritePack: spritePack,
                          worldSprites: world,
                          onBackToRoom: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              await tester.pump();

              if (pack.layout.buildings.length > 1) {
                final secondId = pack.layout.buildings[1].id;
                final lockedCard = find.byKey(
                  TownMapKeys.buildingCardKey(secondId),
                );
                if (lockedCard.evaluate().isNotEmpty) {
                  await tester.tap(lockedCard);
                  await tester.pump();
                }
              }

              expect(
                tester.takeException(),
                isNull,
                reason: '${spec.$1} width=$width',
              );
            }
          }
        } finally {
          FlutterError.onError = prevOnError;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }

        expect(overflowErrors, isEmpty, reason: overflowErrors.join('\n'));
      },
    );

    test('19. GPU TownMapCanvasPainter renders travel and idle frames with zero stale state bleed', () async {
      TownWorldSpritePack.resetCacheForTest();
      TownMapArt.clearCacheForTest();

      final esPack = loadRealPack('es', Language.spanish);
      final world = await TownWorldSpritePack.load();
      final spritePack = await CreatorSpritePack.load();

      final route = TownStreetRouter.shortestPath(
        esPack.layout,
        'node_family_house',
        'node_grocery_store',
        learnerLevel: CefrLevel.a1,
      );
      expect(route.waypoints.length, greaterThanOrEqualTo(2));

      final snap = TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_front',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 25,
        appearance: CreatorCatalog.defaultAppearance,
        unlockedBuildingIds: const {
          'family_house',
          'town_park',
          'town_square',
          'grocery_store',
        },
      );

      final travelPix = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: esPack.layout,
          snapshot: snap,
          animSeconds: 0.2,
          spritePack: spritePack,
          worldSprites: world,
          activeRoute: route,
          travelProgress: 0.55,
          pack: esPack,
        ),
      );

      final idleAfterTravel = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: esPack.layout,
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: world,
          activeRoute: null,
          pack: esPack,
        ),
      );

      TownMapArt.clearCacheForTest();
      final freshIdle = await TownMapArt.rasterizeFrameForTest(
        TownMapArt.prepareFrame(
          width: 216,
          height: 384,
          layout: esPack.layout,
          snapshot: snap,
          animSeconds: 0.0,
          spritePack: spritePack,
          worldSprites: world,
          activeRoute: null,
          pack: esPack,
        ),
      );

      expect(buffersEqual(travelPix, idleAfterTravel), isFalse);
      expect(buffersEqual(idleAfterTravel, freshIdle), isTrue);
    });

    testWidgets(
      '20. home_living on 320x844 pans to reach edge doorway (kitchen x=9..30) and auto-pans on walk',
      (tester) async {
        final loaded = await tester.runAsync(() async {
          TownWorldSpritePack.resetCacheForTest();
          TownMapArt.clearCacheForTest();
          final esPack = loadRealPack('es', Language.spanish);
          final world = await TownWorldSpritePack.load();
          final spritePack = await CreatorSpritePack.load();
          return (esPack, world, spritePack);
        });
        final esPack = loaded!.$1;
        final world = loaded.$2;
        final spritePack = loaded.$3;

        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final snap = TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'home_living',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 25,
          appearance: CreatorCatalog.defaultAppearance,
          unlockedBuildingIds: const {'family_house', 'home'},
        );
        final engine = FakeTownEngine(initialState: snap);
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: services,
                  spritePack: spritePack,
                  worldSprites: world,
                  onOpenMap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final stageFinder = find.byKey(TownRoomKeys.stagePixelViewKey);
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final kitchenDoor = bundle.layout.doorways.firstWhere(
          (d) => d.id == 'door_to_kitchen',
        );
        final doorRect = bundle.doorwayRect(
          kitchenDoor,
          corner: state.activeRoomCorner,
        );
        final doorCenterX = doorRect.x + doorRect.w * 0.5;
        final doorCenterY = doorRect.y + doorRect.h * 0.5;

        Offset toScreen(double picX, double picY, TownRoomScreenState st) {
          final r = tester.getRect(stageFinder);
          final c = st.currentCamera;
          return Offset(
            r.left + (picX - c[0]) * r.width / c[2],
            r.top + (picY - c[1]) * r.height / c[3],
          );
        }

        // Pan right (+deltaX) to bring left kitchen doorway into the 3D camera.
        await tester.drag(stageFinder, const Offset(300, 0));
        await tester.pump();
        final pannedCam = state.currentCamera;
        expect(
          doorCenterX,
          inInclusiveRange(
            pannedCam[0].toDouble(),
            (pannedCam[0] + pannedCam[2]).toDouble(),
          ),
        );
        final kitchenTap = toScreen(doorCenterX, doorCenterY, state);
        expect(kitchenTap.dx, inInclusiveRange(0.0, 320.0));

        engine.commands.clear();
        await tester.tapAt(kitchenTap);
        await tester.pump();
        expect(
          engine.commands.whereType<TravelTo>().map((c) => c.roomId),
          contains('home_kitchen'),
        );

        // Pan left (-deltaX) toward the right edge, then walk left to auto-pan.
        await tester.drag(stageFinder, const Offset(-280, 0));
        await tester.pump();
        await tester.drag(stageFinder, const Offset(-280, 0));
        await tester.pump();
        final rightCamX = state.currentCamera[0];
        expect(rightCamX, greaterThan(pannedCam[0] + 150));

        final leftWalkPt = bundle.projectFloorPoint(
          35.0,
          266.0,
          corner: state.activeRoomCorner,
        );
        for (var step = 0; step < 3; step++) {
          final curCam = state.currentCamera;
          final targetPicX = leftWalkPt.x.clamp(
            curCam[0] + 30.0,
            curCam[0] + curCam[2] - 30.0,
          );
          await tester.tapAt(toScreen(targetPicX, leftWalkPt.y, state));
          await tester.pump();
        }
        expect(state.currentCamera[0], lessThan(rightCamX));

        // With reduceMotion: false, animated walking pans camera smoothly during _onTick.
        final animEngine = FakeTownEngine(initialState: snap);
        final animServices = makeRoomServices(
          engine: animEngine,
          pack: esPack,
          reduceMotion: false,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: animServices,
                  spritePack: spritePack,
                  worldSprites: world,
                  onOpenMap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final animState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        await tester.drag(stageFinder, const Offset(-250, 0));
        await tester.pump();
        final initialCamX = animState.currentCamera[0];
        final animBundle = animState.currentVisualBundle!;
        final animWalkPt = animBundle.projectFloorPoint(
          35.0,
          266.0,
          corner: animState.activeRoomCorner,
        );
        await tester.tapAt(
          toScreen(
            (animState.currentCamera[0] + 45.0).clamp(0.0, 1260.0),
            animWalkPt.y,
            animState,
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(animState.currentCamera[0], lessThan(initialCamX));

        expect(tester.takeException(), isNull);
      },
    );
  });
}
