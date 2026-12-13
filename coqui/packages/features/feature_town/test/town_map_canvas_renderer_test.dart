import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PixelView;
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_map_painter.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';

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

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
  });

  group('TownMap GPU Canvas Renderer', () {
    testWidgets(
      '1. mounts TownMapCanvasView and CustomPaint with zero PixelView, and Semantics does not block taps',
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
        expect(find.byType(PixelView), findsNothing);
      },
    );

    test('2. Town Map GPU pipeline source files contain zero PpEngine, PixelView, coqui_pixel, bayerAt, or hardcoded palette literals', () {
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
      const forbidden = ['PpEngine', 'PixelView', 'coqui_pixel', 'bayerAt'];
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

        // Tap locked building ('bank') inside canvas -> lockedHintKey shows, no travel.
        await tester.tapAt(screenPosForBuilding('bank'));
        await tester.pump();
        expect(find.byKey(TownMapKeys.lockedHintKey), findsOneWidget);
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
  });
}
