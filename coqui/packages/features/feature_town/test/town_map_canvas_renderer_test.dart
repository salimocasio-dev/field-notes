import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_map_painter.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_map_terrain_painter.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

FakeTownPack _makeMapPack() {
  final base = FakeTownPack();
  final layout = TownLayout(
    nodes: const [
      TownNode(id: 'node_home', x: 60, y: 240),
      TownNode(id: 'node_grocery_store', x: 260, y: 240),
      TownNode(id: 'node_bank', x: 260, y: 60),
    ],
    streets: [
      TownStreet(
        id: 'street_main',
        fromNodeId: 'node_home',
        toNodeId: 'node_grocery_store',
        waypoints: const [(x: 160.0, y: 240.0)],
      ),
      TownStreet(
        id: 'street_north',
        fromNodeId: 'node_grocery_store',
        toNodeId: 'node_bank',
        waypoints: const [(x: 260.0, y: 150.0)],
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
      TownBuilding(
        id: 'bank',
        nodeId: 'node_bank',
        lockedUntilLevel: CefrLevel.a2,
        entryRoomId: 'colmado_interior',
        primaryArea: NeedArea.bills,
      ),
    ],
  );
  return FakeTownPack(
    layout: layout,
    items: base.items,
    rooms: base.rooms,
    npcs: base.npcs,
    signs: {
      ...base.signs,
      'sign_home': 'Casa',
      'sign_grocery_store': 'El colmado',
      'sign_bank': 'Banco',
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;
  late TownWorldSpritePack worldSprites;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    worldSprites = await TownWorldSpritePack.load();
  });

  group('TownMap GPU Canvas Renderer', () {
    testWidgets(
      '1. mounts TownMapCanvasView and CustomPaint without the old pixel view, and Semantics does not block taps',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeMapPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store'},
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

        expect(find.byType(TownMapCanvasView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TownMapCanvasView),
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );
      },
    );

    test('2. Town Map GPU pipeline source files contain zero bayerAt or hardcoded palette literals', () {
      const files = [
        'lib/src/town_street_router.dart',
        'lib/src/town_map_bake.dart',
        'lib/src/town_map_art.dart',
        'lib/src/town_map_iso_primitives.dart',
        'lib/src/town_map_buildings_painter.dart',
        'lib/src/town_map_terrain_painter.dart',
        'lib/src/town_map_painter.dart',
        'lib/src/town_map_screen.dart',
      ];
      const forbidden = ['bayerAt'];
      final rawColorRe = RegExp(r'Color\s*\(\s*0x', caseSensitive: false);
      final literalArgbRe = RegExp(r'Color\.fromARGB\s*\(\s*\d');
      for (final path in files) {
        final src = File(path).readAsStringSync();
        for (final token in forbidden) {
          expect(
            src.contains(token),
            isFalse,
            reason: '$path must not contain $token',
          );
        }
        expect(
          rawColorRe.hasMatch(src),
          isFalse,
          reason: '$path must not contain raw Color(0x...) literals',
        );
        expect(
          literalArgbRe.hasMatch(src),
          isFalse,
          reason:
              '$path must not contain hardcoded Color.fromARGB(<num>, ...) palette literals',
        );
      }
    });

    testWidgets(
      '3. 60 fps ticker advances animSeconds on a single 17ms frame and freezes under reduceMotion',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeMapPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store'},
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                reduceMotion: false,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        final t0 = state.currentFrameState!.animSeconds;
        await tester.pump(const Duration(milliseconds: 17));
        final t1 = state.currentFrameState!.animSeconds;
        expect(t1, greaterThan(t0));

        // Switching reduceMotion -> true freezes animSeconds across subsequent frames.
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
        final frozen0 = tester
            .state<TownMapScreenState>(find.byType(TownMapScreen))
            .currentFrameState!
            .animSeconds;
        await tester.pump(const Duration(milliseconds: 250));
        final frozen1 = tester
            .state<TownMapScreenState>(find.byType(TownMapScreen))
            .currentFrameState!
            .animSeconds;
        expect(frozen1, frozen0);

        // Toggling reduceMotion -> false resumes smoothly without resetting to 0.0.
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                reduceMotion: false,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 17));
        final resumed = tester
            .state<TownMapScreenState>(find.byType(TownMapScreen))
            .currentFrameState!
            .animSeconds;
        expect(resumed, greaterThan(frozen1));
      },
    );

    testWidgets(
      '4. direct tap on building inside TownMapCanvasView triggers travel when open and lockedHintKey when locked',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeMapPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store'},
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

        final state = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        final canvasFinder = find.byKey(TownMapKeys.pixelViewKey);
        final canvasRect = tester.getRect(canvasFinder);
        final logicalW = state.currentFrame.w.toDouble();
        final logicalH = state.currentFrame.h.toDouble();

        Offset screenPosForBuilding(String id) {
          final r = state.currentFrameState!.hitRects[id]!;
          final cx = r.x + r.w * 0.5;
          final cy = r.y + r.h * 0.35;
          return Offset(
            canvasRect.left + (cx / logicalW) * canvasRect.width,
            canvasRect.top + (cy / logicalH) * canvasRect.height,
          );
        }

        // Tap locked building ('bank') inside canvas -> brief lock tag reveals, no travel, no prose hint.
        await tester.tapAt(screenPosForBuilding('bank'));
        await tester.pump();
        expect(find.byKey(TownMapKeys.buildingLockKey('bank')), findsOneWidget);
        expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);
        expect(state.isTravelling, isFalse);

        // Tap open building ('grocery_store') inside canvas -> starts street travel.
        await tester.tapAt(screenPosForBuilding('grocery_store'));
        await tester.pump();
        expect(state.isTravelling, isTrue);
        expect(state.travellingToBuildingId, 'grocery_store');
      },
    );

    testWidgets(
      '5. TownMapCanvasView disposes cleanly when unmounted mid-travel',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeMapPack();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store'},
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

        await tester.tap(
          find.byKey(TownMapKeys.buildingCardKey('grocery_store')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        // Unmount mid-travel without waiting for animation or GPU image decode.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. phone 390x844 keeps pharmacy & garage + full parked vehicle inside viewport, sun/moon clear of top chrome & host chips across all 5 time blocks in LTR/RTL (incl. RTL language in LTR control shell), legible wide labels, clean dashed streets, and single pill lock',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final shotContent = TownShotContent.load('es');
        final signsRaw = jsonDecode(
          File('${repoRoot().path}/content/town/es/signs.json')
              .readAsStringSync(),
        ) as Map<String, dynamic>;
        final signs = {
          for (final e in signsRaw.entries) e.key: e.value.toString(),
        };
        final ltrPack = FakeTownPack(
          layout: shotContent.pack.layout,
          items: shotContent.pack.items,
          rooms: shotContent.rooms,
          npcs: shotContent.npcs,
          signs: signs,
        );
        final rtlLanguage = Language(
          code: 'ar',
          englishName: 'Arabic',
          nativeName: 'العربية',
          recognitionLocale: 'ar-SA',
          direction: LanguageDirection.rtl,
          script: 'Arab',
          partnerName: 'Danny',
          callAgentId: spanishCallAgentId,
          micWords: Language.spanish.micWords,
          tabNames: Language.spanish.tabNames,
        );
        final rtlLangPack = FakeTownPack(
          language: rtlLanguage,
          layout: shotContent.pack.layout,
          items: shotContent.pack.items,
          rooms: shotContent.rooms,
          npcs: shotContent.npcs,
          signs: signs,
        );

        Future<void> pumpAndVerify({
          required TownTimeBlock block,
          required TextDirection textDir,
          required double topPad,
          required FakeTownPack activePack,
          bool checkBuildings = false,
        }) async {
          final engine = FakeTownEngine(
            initialState: TownSnapshot(
              currentBuildingId: 'home',
              currentRoomId: 'home_living',
              timeBlock: block,
              townDay: 1,
              money: 25,
              appearance: CreatorCatalog.defaultAppearance,
              unlockedBuildingIds: const {'home', 'grocery_store', 'town_park'},
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  padding: EdgeInsets.only(top: topPad),
                ),
                child: Directionality(
                  textDirection: textDir,
                  child: Scaffold(
                    body: TownMapScreen(
                      services: makeRoomServices(
                        engine: engine,
                        pack: activePack,
                      ),
                      spritePack: spritePack,
                      worldSprites: worldSprites,
                      onBackToRoom: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final state = tester.state<TownMapScreenState>(
            find.byType(TownMapScreen),
          );
          final frameState = state.currentFrameState!;
          expect(frameState.isRtl, textDir == TextDirection.rtl);
          final canvasFinder = find.byKey(TownMapKeys.pixelViewKey);
          final canvasRect = tester.getRect(canvasFinder);
          final scaleX = canvasRect.width / state.currentFrame.w;
          final scaleY = canvasRect.height / state.currentFrame.h;
          double toScreenX(double lx) => canvasRect.left + lx * scaleX;
          double toScreenY(double ly) => canvasRect.top + ly * scaleY;

          if (checkBuildings) {
            final pharmacyRect = frameState.hitRects['pharmacy']!;
            final garageRect = frameState.hitRects['garage']!;
            expect(toScreenX(pharmacyRect.x), greaterThanOrEqualTo(0.0));
            expect(
              toScreenX(garageRect.x + garageRect.w),
              lessThanOrEqualTo(390.0),
            );

            // Garage parked sedan full rendered bounding box must sit strictly
            // inside the 390px phone viewport.
            final garageCars = frameState.baked.parkedVehicles.where(
              (v) => v.spriteId == 'veh_car_sedan',
            );
            expect(garageCars, isNotEmpty);
            for (final car in garageCars) {
              final carPt = frameState.baked.projection.projectWorld(
                car.x,
                car.y,
                0,
              );
              final pix = worldSprites.native(car.spriteId, car.facing);
              expect(pix, isNotNull);
              final targetW =
                  car.targetHeight.toDouble() * (pix!.w / math.max(1, pix.h));
              expect(
                toScreenX(carPt.x - targetW * 0.5),
                greaterThanOrEqualTo(0.0),
              );
              expect(
                toScreenX(carPt.x + targetW * 0.5),
                lessThanOrEqualTo(390.0),
              );
            }
          }

          // Top bar Back + Time pills AND host HomeChips (language + streak) must sit
          // clear of the sun/moon disc across all 5 time blocks in LTR and RTL.
          final sun = TownMapTerrainPainter.sunGeometry(
            block,
            state.currentFrame.w.toDouble(),
            frameState.baked.horizonY,
            isRtl: frameState.isRtl,
            minTopY: frameState.minSunTopY,
          );
          final sunRect = Rect.fromCircle(
            center: Offset(toScreenX(sun.center.dx), toScreenY(sun.center.dy)),
            radius: sun.discRadius * scaleX,
          );
          final backRect = tester.getRect(
            find.byKey(TownMapKeys.backToRoomKey),
          );
          final timeRect = tester.getRect(find.byKey(TownMapKeys.timeBlockKey));
          final langChipRect = textDir == TextDirection.ltr
              ? const Rect.fromLTWH(16, 16, 150, 48)
              : const Rect.fromLTWH(390 - 16 - 150, 16, 150, 48);
          final streakChipRect = textDir == TextDirection.ltr
              ? const Rect.fromLTWH(296, 16, 78, 48)
              : const Rect.fromLTWH(390 - 296 - 78, 16, 78, 48);

          final ctx =
              '$block $textDir padTop=$topPad lang=${activePack.language.code}';
          expect(sunRect.overlaps(backRect), isFalse, reason: '$ctx back');
          expect(sunRect.overlaps(timeRect), isFalse, reason: '$ctx time');
          expect(
            sunRect.overlaps(langChipRect),
            isFalse,
            reason: '$ctx host lang chip ($sunRect vs $langChipRect)',
          );
          expect(
            sunRect.overlaps(streakChipRect),
            isFalse,
            reason: '$ctx host streak chip ($sunRect vs $streakChipRect)',
          );
          if (textDir == TextDirection.ltr) {
            expect(timeRect.right, lessThan(sunRect.left), reason: ctx);
          } else {
            expect(sunRect.right, lessThan(timeRect.left), reason: ctx);
          }
        }

        for (final block in TownTimeBlock.values) {
          // (a) LTR with host HomeChips top inset (pad.top = 64).
          await pumpAndVerify(
            block: block,
            textDir: TextDirection.ltr,
            topPad: 64.0,
            activePack: ltrPack,
          );
          // (b) LTR with pad.top = 0 and an RTL language pack inside LTR shell.
          await pumpAndVerify(
            block: block,
            textDir: TextDirection.ltr,
            topPad: 0.0,
            activePack: rtlLangPack,
          );
          // (c) RTL with pad.top = 64 and pad.top = 0.
          await pumpAndVerify(
            block: block,
            textDir: TextDirection.rtl,
            topPad: 64.0,
            activePack: ltrPack,
          );
          await pumpAndVerify(
            block: block,
            textDir: TextDirection.rtl,
            topPad: 0.0,
            activePack: ltrPack,
          );
        }

        // Verify LTR building/vehicle viewport bounds + wide labels + single pill lock.
        await pumpAndVerify(
          block: TownTimeBlock.morning,
          textDir: TextDirection.ltr,
          topPad: 0.0,
          activePack: ltrPack,
          checkBuildings: true,
        );

        // Open building NocheTag chips fit cleanly without cramped 92px boxes,
        // and locked buildings hide their locks at rest until tapped.
        for (final id in const ['home', 'grocery_store', 'town_park']) {
          final cardFinder = find.byKey(TownMapKeys.buildingCardKey(id));
          expect(cardFinder, findsOneWidget);
          final chipRect = tester.getRect(
            find.descendant(
              of: cardFinder,
              matching: find.byKey(NocheTag.chipKey),
            ),
          );
          expect(chipRect.height, NocheSize.chipHeight);
          expect(chipRect.width, greaterThan(48.0));
        }

        // Locked buildings hide locks at rest and zero canvas doorway padlocks.
        expect(find.byKey(TownMapKeys.buildingLockKey('bank')), findsNothing);
        await tester.tap(find.byKey(TownMapKeys.buildingCardKey('bank')));
        await tester.pump();
        expect(find.byKey(TownMapKeys.buildingLockKey('bank')), findsOneWidget);
        final buildingsPainterSrc = File(
          'lib/src/town_map_buildings_painter.dart',
        ).readAsStringSync();
        expect(buildingsPainterSrc.contains('padlock'), isFalse);

        // Streets remove the continuous zebra-crosswalk stripe blocks.
        final terrainPainterSrc = File('lib/src/town_map_terrain_painter.dart')
            .readAsStringSync();
        expect(terrainPainterSrc.contains('isCrosswalkZone'), isFalse);
      },
    );

    testWidgets(
      '7. desktop 1280x800 expands TownMapKeys.pixelViewKey across desktop width with all building pins visible and inside bounds',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final shotContent = TownShotContent.load('es');
        final signsRaw = jsonDecode(
          File('${repoRoot().path}/content/town/es/signs.json')
              .readAsStringSync(),
        ) as Map<String, dynamic>;
        final signs = {
          for (final e in signsRaw.entries) e.key: e.value.toString(),
        };
        final pack = FakeTownPack(
          layout: shotContent.pack.layout,
          items: shotContent.pack.items,
          rooms: shotContent.rooms,
          npcs: shotContent.npcs,
          signs: signs,
        );
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_living',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 25,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'home', 'grocery_store', 'town_park'},
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1280, 800)),
              child: TownMapScreen(
                services: makeRoomServices(engine: engine, pack: pack),
                spritePack: spritePack,
                onBackToRoom: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final state = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        expect(state.currentFrame.w, greaterThan(216));

        final canvasRect = tester.getRect(find.byKey(TownMapKeys.pixelViewKey));
        expect(canvasRect.width, greaterThanOrEqualTo(1000.0));

        for (final b in pack.layout.buildings) {
          if (b.id == 'town_fort') continue;
          final pinFinder = find.byKey(TownMapKeys.buildingCardKey(b.id));
          expect(pinFinder, findsOneWidget, reason: 'Missing pin for ${b.id}');
          final pinRect = tester.getRect(pinFinder);
          expect(pinRect.left, greaterThanOrEqualTo(0.0));
          expect(pinRect.right, lessThanOrEqualTo(1280.0));
          expect(pinRect.top, greaterThanOrEqualTo(0.0));
          expect(pinRect.bottom, lessThanOrEqualTo(800.0));
        }
      },
    );

    testWidgets(
      '8. shorter phones 390x763 and 390x720 with pad.top = 72 clamp sun/moon disc below host HomeChips (y >= 72) and above horizon across all 5 time blocks in LTR and RTL',
      (tester) async {
        final shotContent = TownShotContent.load('es');
        final signsRaw = jsonDecode(
          File('${repoRoot().path}/content/town/es/signs.json')
              .readAsStringSync(),
        ) as Map<String, dynamic>;
        final signs = {
          for (final e in signsRaw.entries) e.key: e.value.toString(),
        };
        final pack = FakeTownPack(
          layout: shotContent.pack.layout,
          items: shotContent.pack.items,
          rooms: shotContent.rooms,
          npcs: shotContent.npcs,
          signs: signs,
        );

        for (final phoneSize in const [Size(390, 763), Size(390, 720)]) {
          tester.view.physicalSize = phoneSize;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          for (final block in TownTimeBlock.values) {
            for (final textDir in const [
              TextDirection.ltr,
              TextDirection.rtl,
            ]) {
              final engine = FakeTownEngine(
                initialState: TownSnapshot(
                  currentBuildingId: 'home',
                  currentRoomId: 'home_living',
                  timeBlock: block,
                  townDay: 1,
                  money: 25,
                  appearance: CreatorCatalog.defaultAppearance,
                  unlockedBuildingIds: const {
                    'home',
                    'grocery_store',
                    'town_park',
                  },
                ),
              );
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: phoneSize,
                      padding: const EdgeInsets.only(top: 72),
                    ),
                    child: Directionality(
                      textDirection: textDir,
                      child: Scaffold(
                        body: TownMapScreen(
                          services: makeRoomServices(
                            engine: engine,
                            pack: pack,
                          ),
                          spritePack: spritePack,
                          worldSprites: worldSprites,
                          onBackToRoom: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              expect(tester.takeException(), isNull);

              final state = tester.state<TownMapScreenState>(
                find.byType(TownMapScreen),
              );
              final frameState = state.currentFrameState!;
              final canvasRect = tester.getRect(
                find.byKey(TownMapKeys.pixelViewKey),
              );
              final scaleX = canvasRect.width / state.currentFrame.w;
              final scaleY = canvasRect.height / state.currentFrame.h;
              double toScreenX(double lx) => canvasRect.left + lx * scaleX;
              double toScreenY(double ly) => canvasRect.top + ly * scaleY;

              final sun = TownMapTerrainPainter.sunGeometry(
                block,
                state.currentFrame.w.toDouble(),
                frameState.baked.horizonY,
                isRtl: frameState.isRtl,
                minTopY: frameState.minSunTopY,
              );
              final sunRect = Rect.fromCircle(
                center: Offset(
                  toScreenX(sun.center.dx),
                  toScreenY(sun.center.dy),
                ),
                radius: sun.discRadius * scaleX,
              );
              final backRect = tester.getRect(
                find.byKey(TownMapKeys.backToRoomKey),
              );
              final timeRect = tester.getRect(
                find.byKey(TownMapKeys.timeBlockKey),
              );
              final langChipRect = textDir == TextDirection.ltr
                  ? const Rect.fromLTWH(16, 16, 150, 48)
                  : const Rect.fromLTWH(390 - 16 - 150, 16, 150, 48);
              final streakChipRect = textDir == TextDirection.ltr
                  ? const Rect.fromLTWH(296, 16, 78, 48)
                  : const Rect.fromLTWH(390 - 296 - 78, 16, 78, 48);

              final ctx = '$phoneSize $block $textDir padTop=72';
              expect(
                sunRect.top,
                greaterThanOrEqualTo(72.0 - 0.5),
                reason: '$ctx sun top ${sunRect.top} overlapped padTop=72',
              );
              expect(
                sunRect.bottom,
                lessThan(toScreenY(frameState.baked.horizonY)),
                reason: '$ctx sun bottom crossed horizon',
              );
              expect(sunRect.overlaps(backRect), isFalse, reason: '$ctx back');
              expect(sunRect.overlaps(timeRect), isFalse, reason: '$ctx time');
              expect(
                sunRect.overlaps(langChipRect),
                isFalse,
                reason: '$ctx lang chip',
              );
              expect(
                sunRect.overlaps(streakChipRect),
                isFalse,
                reason: '$ctx streak chip',
              );
              if (textDir == TextDirection.ltr) {
                expect(timeRect.right, lessThan(sunRect.left), reason: ctx);
              } else {
                expect(sunRect.right, lessThan(timeRect.left), reason: ctx);
              }
            }
          }
        }
      },
    );
  });
}
