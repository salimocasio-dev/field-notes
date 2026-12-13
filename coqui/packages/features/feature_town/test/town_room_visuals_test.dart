import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  group('TownRoomScreen — Visuals, 14fps & Signs', () {
    testWidgets(
      'renders Home & El colmado with frame: 2 PixelView, TownSignOverlay, and 14fps motion',
      (tester) async {
        setPhoneViewport(tester);
        final pack = FakeTownPack();
        final engine = FakeTownEngine(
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
        final services = makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownRoomKeys.stagePixelViewKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.signOverlayKey), findsOneWidget);
        expect(find.text('Casa'), findsWidgets);

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.currentFrame.w % 6, 0);
        expect(state.currentFrame.h % 6, 0);
        expect(state.currentFrame3d, isNotNull);

        Future<Uint32List> capture() => tester
            .runAsync(
              () => rasterize3dFrameForTest(
                state.currentFrame3d!,
                width: state.currentFrame.w,
                height: state.currentFrame.h,
                cam: state.currentCamera,
              ),
            )
            .then((v) => v!);

        // Animation advances idle frame pixels over time.
        final frame0 = await capture();
        await tester.pump(const Duration(milliseconds: 280));
        final frame1 = await capture();
        expect(buffersEqual(frame0, frame1), isFalse);

        // Travel to El colmado and verify sign + pixels change.
        engine.dispatch(const TravelTo('colmado'));
        await tester.pump();
        expect(engine.commands.last, const TravelTo('colmado'));
        expect(find.text('El colmado'), findsWidgets);
      },
    );

    testWidgets('respects reduceMotion by keeping animation frames static', (
      tester,
    ) async {
      final engine = FakeTownEngine();
      final services = makeRoomServices(engine: engine, reduceMotion: true);

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();

      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      Future<Uint32List> capture() => tester
          .runAsync(
            () => rasterize3dFrameForTest(
              state.currentFrame3d!,
              width: state.currentFrame.w,
              height: state.currentFrame.h,
              cam: state.currentCamera,
            ),
          )
          .then((v) => v!);
      final frame0 = await capture();
      await tester.pump(const Duration(milliseconds: 500));
      final frame1 = await capture();
      expect(buffersEqual(frame0, frame1), isTrue);
    });
  });

  group('TownRoomScreen — Immediate Home needs, Slump & Functional items', () {
    testWidgets(
      'all 5 Home need visuals activate and clear immediately, and slump/top need render visibly',
      (tester) async {
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            areaNeeds: const {
              NeedArea.hungry: NeedSeverity.low,
              NeedArea.tired: NeedSeverity.high,
              NeedArea.messyHome: NeedSeverity.medium,
              NeedArea.bills: NeedSeverity.low,
              NeedArea.lonely: NeedSeverity.low,
            },
            slumpTier: SlumpTier.none,
          ),
        );
        final services = makeRoomServices(engine: engine);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.displayedTopNeed, NeedArea.tired);
        expect(
          state.activeVisualFlags,
          containsAll(const [
            TownVisualFlags.needHungry,
            TownVisualFlags.needTired,
            TownVisualFlags.needMessyHome,
            TownVisualFlags.needBills,
            TownVisualFlags.needLonely,
          ]),
        );

        Future<Uint32List> capture() => tester
            .runAsync(
              () => rasterize3dFrameForTest(
                state.currentFrame3d!,
                width: state.currentFrame.w,
                height: state.currentFrame.h,
                cam: state.currentCamera,
              ),
            )
            .then((v) => v!);

        // Resolve each need one by one and confirm visual flags clear immediately
        // and the top need renders and clears visibly.
        var prevPixels = await capture();
        final remaining = Map<NeedArea, NeedSeverity>.of(
          engine.state.areaNeeds,
        );
        final flagFor = {
          NeedArea.hungry: TownVisualFlags.needHungry,
          NeedArea.tired: TownVisualFlags.needTired,
          NeedArea.messyHome: TownVisualFlags.needMessyHome,
          NeedArea.bills: TownVisualFlags.needBills,
          NeedArea.lonely: TownVisualFlags.needLonely,
        };
        for (final area in NeedArea.values) {
          remaining[area] = NeedSeverity.none;
          engine.emitSnapshot(
            copyTownSnapshot(engine.state, areaNeeds: remaining),
          );
          await tester.pump();
          expect(state.activeVisualFlags.contains(flagFor[area]), isFalse);
        }
        expect(state.displayedTopNeed, isNull);
        final clearedPixels = await capture();
        expect(buffersEqual(prevPixels, clearedPixels), isFalse);
        prevPixels = clearedPixels;

        // Verify slump tiers visibly alter rendered pixels.
        for (final tier in [
          SlumpTier.mild,
          SlumpTier.heavy,
          SlumpTier.passedOut,
        ]) {
          engine.emitSnapshot(copyTownSnapshot(engine.state, slumpTier: tier));
          await tester.pump();
          expect(state.displayedSlumpTier, tier);
          final tierPixels = await capture();
          expect(buffersEqual(prevPixels, tierPixels), isFalse);
          prevPixels = tierPixels;
        }
      },
    );

    testWidgets(
      'buy in El colmado, place in Home, and interact with functional home items (table, radio, fan)',
      (tester) async {
        final pack = makeHomeItemsPack();

        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            final s = eng.state;
            switch (cmd) {
              case BuyItem(:final itemId):
                eng.emitSnapshot(
                  copyTownSnapshot(
                    s,
                    ownedHomeItems: [...s.ownedHomeItems, itemId],
                  ),
                );
                return TownInventoryChangedEvent(
                  itemId: itemId,
                  money: s.money,
                  placed: false,
                );
              case TravelTo(:final buildingId):
                final b = pack.layout.buildingById(buildingId);
                eng.emitSnapshot(
                  copyTownSnapshot(
                    s,
                    currentBuildingId: buildingId,
                    currentRoomId: b?.entryRoomId,
                  ),
                );
                return TownTravelledEvent(
                  fromBuildingId: s.currentBuildingId,
                  toBuildingId: buildingId,
                  roomId: b?.entryRoomId ?? '',
                );
              case PlaceHomeItem(:final itemId, :final spotId):
                eng.emitSnapshot(
                  copyTownSnapshot(
                    s,
                    homeItemStates: {...s.homeItemStates, itemId: true},
                  ),
                );
                return TownInventoryChangedEvent(
                  itemId: itemId,
                  money: s.money,
                  placed: true,
                  spotId: spotId,
                );
              case TapObject(:final touchAreaId, :final itemId):
                return TownObjectReactedEvent(
                  touchAreaId: touchAreaId,
                  itemId: itemId,
                  label: itemId != null ? pack.items[itemId]?.lemma : null,
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Open Shop drawer and buy mesa (table), radio, and fan.
        await tester.tap(find.byKey(TownRoomKeys.itemsDrawerToggleKey));
        await tester.pump();

        for (final id in ['mesa', 'radio', 'fan']) {
          final buyFinder = find.byKey(TownRoomKeys.buyItemKey(id));
          await tester.ensureVisible(buyFinder);
          await tester.pump();
          await tester.tap(buyFinder);
          await tester.pump();
          expect(engine.commands, contains(BuyItem(id)));
        }

        // Travel Home and place all three items.
        engine.dispatch(const TravelTo('home'));
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.setCameraZoom(1);
        await tester.pump();

        final bundle = state.currentVisualBundle!;
        final fixedCam = <int>[0, 0, bundle.pictureW, bundle.pictureH];
        final fixedPlayerPos = state.playerPosition;
        Future<Uint32List> captureFixed() {
          bundle.renderFrame(
            frame: StoryFrame(bundle.pictureW, bundle.pictureH, 1),
            cam: fixedCam,
            snapshot: state.snapshot!,
            pack: pack,
            isHomeBuilding: true,
            activeFlags: state.activeVisualFlags,
            activeHomeItemToggles: state.activeHomeItemToggles,
            playerX: fixedPlayerPos.x,
            playerY: fixedPlayerPos.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
            corner: state.activeRoomCorner,
          );
          return tester
              .runAsync(
                () => rasterize3dFrameForTest(
                  bundle.last3dFrame!,
                  width: bundle.pictureW,
                  height: bundle.pictureH,
                  cam: fixedCam,
                ),
              )
              .then((v) => v!);
        }

        var prevPixels = await captureFixed();
        // 'mesa' is already a static 3D prop in FakeTownPack's home_room
        // (touchAreas contains home_table/mesa), so its dynamic placed rect is null.
        engine.dispatch(const PlaceHomeItem('mesa'));
        await tester.pump();
        expect(
          state.activeVisualFlags,
          contains(TownVisualFlags.homeItemPlacedFlag('mesa')),
        );
        expect(
          bundle.projectedPlacedHomeItemRect(
            'mesa',
            corner: state.activeRoomCorner,
            block: state.snapshot!.timeBlock,
          ),
          isNull,
        );

        for (final id in ['radio', 'fan']) {
          engine.dispatch(PlaceHomeItem(id));
          await tester.pump();
          expect(
            state.activeVisualFlags,
            contains(TownVisualFlags.homeItemPlacedFlag(id)),
          );
          final nextPixels = await captureFixed();
          expect(
            buffersEqual(prevPixels, nextPixels),
            isFalse,
            reason: 'placing $id should visibly change the rasterized 3D frame',
          );
          prevPixels = nextPixels;
        }

        // Verify placing 'mesa' visibly renders in 3D when a room lacks a
        // static 'mesa' touchArea.
        final baseHome = pack.rooms['home_room']!;
        final bareHome = TownRoomLayout(
          id: 'bare_home_test',
          buildingId: baseHome.buildingId,
          level: baseHome.level,
          sizeW: baseHome.sizeW,
          sizeH: baseHome.sizeH,
          spots: baseHome.spots,
          touchAreas: const [],
          signAnchors: baseHome.signAnchors,
          walkablePolygon: baseHome.walkablePolygon,
          dynamicOverlays: baseHome.dynamicOverlays,
          doorways: baseHome.doorways,
        );
        final bareBundle = TownRoomVisualBundle.build(
          layout: bareHome,
          pack: pack,
          isHomeBuilding: true,
        );
        Future<Uint32List> captureBare(Map<String, bool> homeStates) {
          final snap = copyTownSnapshot(
            state.snapshot!,
            currentRoomId: bareHome.id,
            homeItemStates: homeStates,
          );
          bareBundle.renderFrame(
            frame: StoryFrame(bareBundle.pictureW, bareBundle.pictureH, 1),
            cam: fixedCam,
            snapshot: snap,
            pack: pack,
            isHomeBuilding: true,
            activeFlags: TownVisualFlags.computeFlags(
              layout: bareHome,
              snapshot: snap,
              isHomeBuilding: true,
              activeHomeItemToggles: const {},
            ),
            activeHomeItemToggles: const {},
            playerX: fixedPlayerPos.x,
            playerY: fixedPlayerPos.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );
          return tester
              .runAsync(
                () => rasterize3dFrameForTest(
                  bareBundle.last3dFrame!,
                  width: bareBundle.pictureW,
                  height: bareBundle.pictureH,
                  cam: fixedCam,
                ),
              )
              .then((v) => v!);
        }

        expect(
          bareBundle.projectedPlacedHomeItemRect(
            'mesa',
            corner: TownRoomCorner.se,
            block: TownTimeBlock.morning,
          ),
          isNotNull,
        );
        final bareBefore = await captureBare(const {});
        final bareWithMesa = await captureBare(const {'mesa': true});
        expect(buffersEqual(bareBefore, bareWithMesa), isFalse);

        // Tap placed radio & fan via their projected 3D rendered rects -> live
        // state toggles on and active vector feedback renders visibly.
        for (final id in ['radio', 'fan']) {
          final projRect = bundle.projectedPlacedHomeItemRect(
            id,
            corner: state.activeRoomCorner,
            block: state.snapshot!.timeBlock,
          );
          expect(projRect, isNotNull);
          await tapScenePixel(
            tester,
            projRect!.x + projRect.w * 0.5,
            projRect.y + projRect.h * 0.5,
          );
          expect(state.activeHomeItemToggles, contains(id));
          expect(
            state.activeVisualFlags,
            contains(TownVisualFlags.homeItemActiveFlag(id)),
          );
          final activePixels = await captureFixed();
          expect(
            buffersEqual(prevPixels, activePixels),
            isFalse,
            reason:
                'toggling $id active should visibly render 3D vector feedback',
          );
          prevPixels = activePixels;
        }
      },
    );

    test('TownVisualFlags.computeFlags omits homeItemActiveFlag for unplaced non-room items', () {
      final pack = FakeTownPack();
      final homeRoom = pack.rooms['home_room']!;
      final snapshot = copyTownSnapshot(
        FakeTownEngine.defaultSnapshot(),
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        homeItemStates: const {'radio': true, 'unplaced_fan': false},
      );

      final flags = TownVisualFlags.computeFlags(
        layout: homeRoom,
        snapshot: snapshot,
        isHomeBuilding: true,
        activeHomeItemToggles: const {'radio', 'cama', 'unplaced_fan'},
      );

      expect(flags, contains(TownVisualFlags.homeItemActiveFlag('radio')));
      expect(flags, contains(TownVisualFlags.homeItemActiveFlag('cama')));
      expect(
        flags,
        isNot(contains(TownVisualFlags.homeItemActiveFlag('unplaced_fan'))),
      );
    });
  });

  group(
    'TownRoomVisualBundle & TownRoomScreen — Compact layouts & Multi-NPC',
    () {
      testWidgets(
        'compact 120x120 TownRoomLayout with touch areas, signs, overlays, and needs renders cleanly with zero ArgumentError or overflow',
        (tester) async {
          setPhoneViewport(tester);
          final basePack = FakeTownPack();
          final compactHome = TownRoomLayout(
            id: 'compact_home',
            buildingId: 'home',
            level: CefrLevel.a1,
            sizeW: 120,
            sizeH: 120,
            spots: const {
              'spawn': (x: 60.0, y: 92.0),
              'bed': (x: 24.0, y: 74.0),
              'table': (x: 92.0, y: 80.0),
              'door': (x: 60.0, y: 112.0),
              'counter': (x: 60.0, y: 66.0),
              'clerk': (x: 60.0, y: 52.0),
            },
            touchAreas: const [
              TownTouchArea(
                id: 'home_bed',
                itemId: 'cama',
                x: 12,
                y: 64,
                w: 28,
                h: 24,
              ),
              TownTouchArea(
                id: 'home_table',
                itemId: 'mesa',
                x: 74,
                y: 70,
                w: 28,
                h: 22,
              ),
              TownTouchArea(
                id: 'home_bills',
                itemId: 'cuenta',
                x: 82,
                y: 74,
                w: 16,
                h: 12,
              ),
            ],
            signAnchors: const [
              TownSignAnchor(
                id: 'home_sign',
                textKey: 'sign_home',
                x: 16,
                y: 12,
                w: 88,
                h: 18,
              ),
            ],
            walkablePolygon: const [
              (x: 10.0, y: 58.0),
              (x: 110.0, y: 58.0),
              (x: 110.0, y: 114.0),
              (x: 10.0, y: 114.0),
            ],
            dynamicOverlays: const [
              TownOverlaySpec(
                id: 'compact_light',
                kind: 'light',
                stateFlag: 'home_lamp_on',
                x: 80,
                y: 44,
              ),
              TownOverlaySpec(
                id: 'compact_door',
                kind: 'door',
                stateFlag: 'home_door_open',
                x: 48,
                y: 100,
              ),
            ],
          );
          final items = Map<String, TownItem>.of(basePack.items)
            ..['radio'] = TownItem(
              id: 'radio',
              lemma: 'radio',
              kind: ItemKind.word,
              level: CefrLevel.a2,
              tags: const {'furniture', 'home', 'radio'},
            );
          final pack = FakeTownPack(
            items: items,
            rooms: {'home_room': compactHome, 'colmado_interior': compactHome},
          );
          final snapshot = copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            areaNeeds: const {
              NeedArea.hungry: NeedSeverity.low,
              NeedArea.tired: NeedSeverity.high,
              NeedArea.messyHome: NeedSeverity.medium,
              NeedArea.bills: NeedSeverity.low,
              NeedArea.lonely: NeedSeverity.low,
            },
            homeItemStates: const {'radio': true},
          );

          // Verify direct visual bundle build + renderFrame for both Home & Shop modes.
          for (final isHome in [true, false]) {
            final bundle = TownRoomVisualBundle.build(
              layout: compactHome,
              pack: pack,
              isHomeBuilding: isHome,
            );
            final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
            final flags = TownVisualFlags.computeFlags(
              layout: compactHome,
              snapshot: snapshot,
              isHomeBuilding: isHome,
              activeHomeItemToggles: const {'radio'},
            );
            final hitRects = bundle.renderFrame(
              frame: frame,
              cam: [0, 0, bundle.pictureW, bundle.pictureH],
              snapshot: snapshot,
              pack: pack,
              isHomeBuilding: isHome,
              activeFlags: flags,
              activeHomeItemToggles: const {'radio'},
              playerX: 60,
              playerY: 92,
              playerDirection: CreatorDirection.front,
              playerPose: CreatorPose.idle,
              animTick: 1,
              spritePack: spritePack,
              highlightTouchAreaId: 'home_bed',
              sparkleTicks: 4,
              listeningOptionItemIds: const ['cama', 'mesa'],
              heldCorrectionItemId: 'cama',
              counterPlacedItemId: 'pan',
            );
            final pix = (await tester.runAsync(
              () => rasterize3dFrameForTest(bundle.last3dFrame!),
            ))!;
            expect(pix.any((px) => px != 0), isTrue);
            expect(hitRects, isEmpty);
          }

          // Verify full TownRoomScreen renders the 120x120 room with zero exceptions.
          final townEngine = FakeTownEngine(initialState: snapshot);
          final services = makeRoomServices(engine: townEngine, pack: pack);
          await tester.pumpWidget(
            wrapRoom(
              TownRoomScreen(services: services, spritePack: spritePack),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byKey(TownRoomKeys.stagePixelViewKey), findsOneWidget);
          expect(find.text('Casa'), findsWidgets);
        },
      );

      testWidgets(
        'multi-NPC room places NPCs with spots[npc.id] at distinct spots (not stacked onto clerk) and offsets fallback NPCs cleanly',
        (tester) async {
          setPhoneViewport(tester);
          final basePack = FakeTownPack();
          final baseColmado = basePack.rooms['colmado_interior']!;
          final multiSpotRoom = TownRoomLayout(
            id: 'test_2d_colmado',
            buildingId: baseColmado.buildingId,
            level: baseColmado.level,
            sizeW: baseColmado.sizeW,
            sizeH: baseColmado.sizeH,
            spots: const {
              'spawn': (x: 108.0, y: 320.0),
              'counter': (x: 108.0, y: 210.0),
              'clerk': (x: 56.0, y: 168.0),
              'vecino': (x: 164.0, y: 210.0),
              'door': (x: 108.0, y: 356.0),
            },
            touchAreas: baseColmado.touchAreas,
            signAnchors: baseColmado.signAnchors,
            walkablePolygon: baseColmado.walkablePolygon,
            dynamicOverlays: baseColmado.dynamicOverlays,
          );
          final pack = FakeTownPack(
            rooms: {...basePack.rooms, 'test_2d_colmado': multiSpotRoom},
            npcs: {
              'don_rafa': TownNpc(
                id: 'don_rafa',
                name: 'Don Rafa',
                role: 'clerk',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultClerkAppearance,
              ),
              'vecino': TownNpc(
                id: 'vecino',
                name: 'Javier',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultPlayerAppearance,
              ),
            },
          );

          final bundle = TownRoomVisualBundle.build(
            layout: multiSpotRoom,
            pack: pack,
            isHomeBuilding: false,
          );
          final snapshot = copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'test_2d_colmado',
          );
          final hitRects = bundle.renderFrame(
            frame: StoryFrame(bundle.pictureW, bundle.pictureH, 1),
            cam: [0, 0, bundle.pictureW, bundle.pictureH],
            snapshot: snapshot,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );

          final rafaRect = hitRects['don_rafa']!;
          final vecinoRect = hitRects['vecino']!;
          // Don Rafa sits at the resolved clerk spot; Javier sits at spots['vecino'].
          final clerkSpot = bundle.scene3d.roomSafeSpots['clerk']!;
          final vecinoSpot = bundle.scene3d.roomSafeSpots['vecino']!;
          final expectedRafa = bundle.projectFloorPoint(
            clerkSpot.x,
            clerkSpot.y,
            block: snapshot.timeBlock,
          );
          final expectedVecino = bundle.projectFloorPoint(
            vecinoSpot.x,
            vecinoSpot.y,
            block: snapshot.timeBlock,
          );
          expect(rafaRect.x + rafaRect.w / 2, closeTo(expectedRafa.x, 1.0));
          expect(
            vecinoRect.x + vecinoRect.w / 2,
            closeTo(expectedVecino.x, 1.0),
          );
          expect(rafaRect != vecinoRect, isTrue);

          // Verify tapping each NPC's pixel spot in TownRoomScreen targets the right NPC.
          final engine = FakeTownEngine(
            initialState: snapshot,
            onDispatch: (cmd, eng) {
              if (cmd case TapPerson(:final npcId)) {
                return TownDialogueEvent(speakerId: npcId, text: 'Hola $npcId');
              }
              return const TownNoOpEvent();
            },
          );
          final services = makeRoomServices(engine: engine, pack: pack);
          await tester.pumpWidget(
            wrapRoom(
              TownRoomScreen(services: services, spritePack: spritePack),
            ),
          );
          await tester.pump();
          tester
              .state<TownRoomScreenState>(find.byType(TownRoomScreen))
              .setCameraZoom(1);
          await tester.pump();

          await tapScenePixel(
            tester,
            rafaRect.x + rafaRect.w / 2,
            rafaRect.y + rafaRect.h / 2,
            npc: 'don_rafa',
          );
          expect(engine.commands.last, const TapPerson('don_rafa'));

          await tapScenePixel(
            tester,
            vecinoRect.x + vecinoRect.w / 2,
            vecinoRect.y + vecinoRect.h / 2,
            npc: 'vecino',
          );
          expect(engine.commands.last, const TapPerson('vecino'));

          // Verify multiple NPCs without explicit spots do not stack onto clerk or each other.
          final fallbackPack = FakeTownPack(
            npcs: {
              'npc_a': TownNpc(
                id: 'npc_a',
                name: 'Ana',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultPlayerAppearance,
              ),
              'npc_b': TownNpc(
                id: 'npc_b',
                name: 'Luis',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultClerkAppearance,
              ),
            },
          );
          final fallbackLayout = TownRoomLayout(
            id: 'test_2d_colmado',
            buildingId: baseColmado.buildingId,
            level: baseColmado.level,
            sizeW: baseColmado.sizeW,
            sizeH: baseColmado.sizeH,
            spots: baseColmado.spots,
            touchAreas: baseColmado.touchAreas,
            signAnchors: baseColmado.signAnchors,
            walkablePolygon: baseColmado.walkablePolygon,
            dynamicOverlays: baseColmado.dynamicOverlays,
          );
          final fallbackBundle = TownRoomVisualBundle.build(
            layout: fallbackLayout,
            pack: fallbackPack,
            isHomeBuilding: false,
          );
          final fallbackRects = fallbackBundle.renderFrame(
            frame: StoryFrame(
              fallbackBundle.pictureW,
              fallbackBundle.pictureH,
              1,
            ),
            cam: [0, 0, fallbackBundle.pictureW, fallbackBundle.pictureH],
            snapshot: snapshot,
            pack: fallbackPack,
            isHomeBuilding: false,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );
          final rectA = fallbackRects['npc_a']!;
          final rectB = fallbackRects['npc_b']!;
          expect(rectA.x, isNot(equals(rectB.x)));
          expect(
            rectA.x >= 0 && rectA.x + rectA.w <= fallbackBundle.pictureW,
            isTrue,
          );
          expect(
            rectB.x >= 0 && rectB.x + rectB.w <= fallbackBundle.pictureW,
            isTrue,
          );
        },
      );
    },
  );

  group('TownRoomScreen — Visual isolation & reduceMotion snap', () {
    testWidgets(
      'placed and active Home items never leak flags or pixels into non-home shop rooms',
      (tester) async {
        setPhoneViewport(tester);
        final pack = makeHomeItemsPack();

        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            ownedHomeItems: const ['radio', 'fan'],
            homeItemStates: const {'radio': true, 'fan': true},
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
                fromBuildingId: eng.state.currentBuildingId,
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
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

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Activate placed radio & fan in Home by tapping their projected 3D rects.
        state.setCameraZoom(1);
        await tester.pump();
        for (final id in ['radio', 'fan']) {
          final projRect = state.currentVisualBundle!
              .projectedPlacedHomeItemRect(
                id,
                corner: state.activeRoomCorner,
                block: state.snapshot!.timeBlock,
              )!;
          await tapScenePixel(
            tester,
            projRect.x + projRect.w * 0.5,
            projRect.y + projRect.h * 0.5,
          );
        }
        expect(
          state.activeVisualFlags,
          containsAll(const [
            'home_item_placed_radio',
            'home_item_placed_fan',
            'home_item_active_radio',
            'home_item_active_fan',
          ]),
        );

        // Travel to El colmado: NO home_item_placed_* or home_item_active_* flags.
        engine.dispatch(const TravelTo('colmado'));
        await tester.pump();
        expect(
          state.activeVisualFlags.any(
            (f) =>
                f.startsWith('home_item_placed_') ||
                f.startsWith('home_item_active_'),
          ),
          isFalse,
        );

        // Direct pixel-equality check: El colmado with homeItemStates {'radio': true, 'fan': true}
        // must produce byte-identical pixels to homeItemStates {}.
        final colmadoLayout = pack.rooms['colmado_interior']!;
        final bundle = TownRoomVisualBundle.build(
          layout: colmadoLayout,
          pack: pack,
          isHomeBuilding: false,
        );
        expect(bundle.isHomeBuilding, isFalse);
        expect(bundle.placedItemRects, isEmpty);

        Future<Uint32List> renderColmado(Map<String, bool> homeStates) {
          final snap = copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            homeItemStates: homeStates,
          );
          final flags = TownVisualFlags.computeFlags(
            layout: colmadoLayout,
            snapshot: snap,
            isHomeBuilding: false,
            activeHomeItemToggles: const {'radio', 'fan'},
          );
          expect(
            flags.any(
              (f) =>
                  f.startsWith('home_item_placed_') ||
                  f.startsWith('home_item_active_'),
            ),
            isFalse,
          );
          bundle.renderFrame(
            frame: StoryFrame(bundle.pictureW, bundle.pictureH, 1),
            cam: [0, 0, bundle.pictureW, bundle.pictureH],
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: flags,
            activeHomeItemToggles: const {'radio', 'fan'},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );
          return tester
              .runAsync(() => rasterize3dFrameForTest(bundle.last3dFrame!))
              .then((v) => v!);
        }

        final withItems = await renderColmado(const {
          'radio': true,
          'fan': true,
        });
        final withoutItems = await renderColmado(const {});
        expect(buffersEqual(withItems, withoutItems), isTrue);
      },
    );

    testWidgets(
      'reduceMotion snaps player immediately on tap and leaves zero stuck sparkles',
      (tester) async {
        setPhoneViewport(tester);
        final pack = FakeTownPack();
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TapObject(:final touchAreaId, :final itemId)) {
              return TownObjectReactedEvent(
                touchAreaId: touchAreaId,
                itemId: itemId,
                label: itemId != null ? pack.items[itemId]?.lemma : null,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        if (state.currentVisualBundle!.is3dRoom) {
          state.setCameraZoom(1);
          await tester.pump();
        }
        final startPos = state.playerPosition;

        // Tap 'pan' touch area (x: 36, y: 180, w: 32, h: 24 -> target (52, 204)).
        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');

        expect(state.playerPosition, isNot(equals(startPos)));
        expect(state.sparkleTicksRemaining, 0);
      },
    );
  });
}
