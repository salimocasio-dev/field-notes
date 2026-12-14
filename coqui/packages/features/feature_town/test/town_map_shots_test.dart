import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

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

FakeTownPack _loadSignedEsPack(TownShotContent content) {
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
  };
  return FakeTownPack(
    language: Language.spanish,
    layout: content.pack.layout,
    items: content.pack.items,
    rooms: content.pack.rooms,
    npcs: content.npcs,
    signs: signs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;
  late FakeTownPack signedEsPack;
  final outDir = Platform.environment['TOWN_SHOTS_DIR'];
  final reviewDir = Platform.environment['TOWN_REVIEW_DIR'];

  const a1OpenBuildings = {
    'home',
    'grocery_store',
    'town_square',
    'diner',
    'bus_stop',
    'family_house',
    'town_park',
    'town_beach',
  };

  setUpAll(() async {
    await _loadNocheFonts();
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
    signedEsPack = _loadSignedEsPack(content);
    if (outDir != null) Directory(outDir).createSync(recursive: true);
    if (reviewDir != null) Directory(reviewDir).createSync(recursive: true);
  });

  void verifyHitRects(Map<String, TownPicRect> hitRects, TownLayout layout) {
    expect(hitRects, isNot(contains('town_fort')));
    layout = TownStreetRouter.mapLayout(layout);
    expect(hitRects.length, layout.buildings.length);
    for (final b in layout.buildings) {
      final r = hitRects[b.id];
      expect(r, isNotNull, reason: 'Missing hitRect for ${b.id}');
      expect(
        r!.x.isFinite && r.y.isFinite && r.w.isFinite && r.h.isFinite,
        isTrue,
      );
      expect(r.x, greaterThanOrEqualTo(0.0));
      expect(r.y, greaterThanOrEqualTo(0.0));
      expect(r.x + r.w, lessThanOrEqualTo(216.0));
      expect(r.y + r.h, lessThanOrEqualTo(384.0));
      expect(r.w, greaterThan(0.0));
      expect(r.h, greaterThan(0.0));
    }
  }

  for (final block in TownTimeBlock.values) {
    test('town map ${block.name} renders 14-node layout at 216x384', () async {
      TownMapArt.clearCacheForTest();
      final layout = content.pack.layout;
      final snap = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_living',
        timeBlock: block,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultKidAppearance,
        unlockedBuildingIds: a1OpenBuildings,
        buildingNeeds: block == TownTimeBlock.morning
            ? const {
                'grocery_store': {NeedArea.hungry},
                'home': {NeedArea.bills},
                'town_square': {NeedArea.lonely},
              }
            : const {},
      );

      final bakeSw = Stopwatch()..start();
      final frame0 = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: layout,
        snapshot: snap,
        animSeconds: 0.0,
        spritePack: creators,
        worldSprites: world,
        pack: content.pack,
      );
      final display = await TownMapArt.rasterizeFrameForTest(frame0);
      bakeSw.stop();

      expect(distinctColours(display), greaterThan(80));
      verifyHitRects(frame0.hitRects, layout);
      expect(TownMapArt.bakeCountForTest, 1);

      final tickSw = Stopwatch()..start();
      final frame1 = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: layout,
        snapshot: snap,
        animSeconds: 0.14,
        spritePack: creators,
        worldSprites: world,
        pack: content.pack,
      );
      await TownMapArt.rasterizeFrameForTest(frame1);
      tickSw.stop();
      expect(TownMapArt.bakeCountForTest, 1);
      expect(tickSw.elapsedMilliseconds, lessThan(200));

      // ignore: avoid_print
      print(
        'town_map_${block.name}: bake+tick0=${bakeSw.elapsedMilliseconds}ms, cachedTick=${tickSw.elapsedMilliseconds}ms, ${distinctColours(display)} colours',
      );

      if (outDir != null) {
        File('$outDir/town_map_${block.name}.png')
            .writeAsBytesSync(encodePng(display, 216, 384));
      }
      if (reviewDir != null &&
          (block == TownTimeBlock.morning ||
              block == TownTimeBlock.evening ||
              block == TownTimeBlock.night)) {
        File('$reviewDir/town_map_${block.name}.png')
            .writeAsBytesSync(encodePng(display, 216, 384, scale: 2));
      }
    });
  }

  test(
    'town map active travel frames render car, bus, and bicycle routes',
    () async {
      final layout = content.pack.layout;

      final carRoute = TownStreetRouter.shortestPath(
        layout,
        'node_home',
        'node_town_square',
        learnerLevel: CefrLevel.a2,
      );
      expect(carRoute.mode, TownTravelMode.drive);
      final carFrame = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: layout,
        snapshot: TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'home_living',
          timeBlock: TownTimeBlock.afternoon,
          townDay: 1,
          learnerLevel: CefrLevel.a2,
          money: 30,
          appearance: CreatorCatalog.defaultAppearance,
          unlockedBuildingIds: a1OpenBuildings,
        ),
        animSeconds: 0.28,
        spritePack: creators,
        worldSprites: world,
        activeRoute: carRoute,
        travelProgress: 0.48,
        pack: content.pack,
        travelVehicleOverride: 'veh_car_sedan',
      );
      final carDisplay = await TownMapArt.rasterizeFrameForTest(carFrame);
      expect(distinctColours(carDisplay), greaterThan(80));
      verifyHitRects(carFrame.hitRects, layout);

      final busRoute = TownStreetRouter.shortestPath(
        layout,
        'node_home',
        'node_grocery_store',
        learnerLevel: CefrLevel.a1,
      );
      expect(busRoute.mode, TownTravelMode.drive);
      expect(busRoute.streetIds, contains('street_market_main'));
      final busFrame = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: layout,
        snapshot: TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'home_living',
          timeBlock: TownTimeBlock.midday,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 20,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: a1OpenBuildings,
        ),
        animSeconds: 0.14,
        spritePack: creators,
        worldSprites: world,
        activeRoute: busRoute,
        travelProgress: 0.62,
        pack: content.pack,
      );
      final busDisplay = await TownMapArt.rasterizeFrameForTest(busFrame);
      expect(distinctColours(busDisplay), greaterThan(80));
      verifyHitRects(busFrame.hitRects, layout);

      final bikeRoute = TownStreetRouter.shortestPath(
        layout,
        'node_family_house',
        'node_town_park',
        learnerLevel: CefrLevel.a1,
        gearIds: const ['acc_bike_helmet'],
      );
      expect(bikeRoute.mode, TownTravelMode.ride);
      final bikeFrame = TownMapArt.prepareFrame(
        width: 216,
        height: 384,
        layout: layout,
        snapshot: TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 20,
          appearance: CreatorCatalog.defaultKidAppearance.copyWith(
            gearIds: const ['acc_bike_helmet'],
          ),
          unlockedBuildingIds: a1OpenBuildings,
        ),
        animSeconds: 0.07,
        spritePack: creators,
        worldSprites: world,
        activeRoute: bikeRoute,
        travelProgress: 0.50,
        pack: content.pack,
      );
      final bikeDisplay = await TownMapArt.rasterizeFrameForTest(bikeFrame);
      expect(distinctColours(bikeDisplay), greaterThan(80));
      verifyHitRects(bikeFrame.hitRects, layout);

      if (reviewDir != null) {
        File('$reviewDir/town_map_travel_car.png')
            .writeAsBytesSync(encodePng(carDisplay, 216, 384, scale: 2));
        File('$reviewDir/town_map_travel_bus.png')
            .writeAsBytesSync(encodePng(busDisplay, 216, 384, scale: 2));
        File('$reviewDir/town_map_travel_bicycle.png')
            .writeAsBytesSync(encodePng(bikeDisplay, 216, 384, scale: 2));
      }
    },
  );

  group('Real 390x844 phone-width TownMapScreen screenshots', () {
    Future<void> capturePhoneMapShot(
      WidgetTester tester, {
      required String filename,
      required TownTimeBlock block,
      bool triggerTravel = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final boundaryKey = UniqueKey();
      final engine = FakeTownEngine(
        initialState: TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          timeBlock: block,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 25,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: a1OpenBuildings,
          buildingNeeds: block == TownTimeBlock.morning
              ? const {
                  'grocery_store': {NeedArea.hungry},
                  'town_square': {NeedArea.lonely},
                }
              : const {},
        ),
        onDispatch: (_, _) => const TownNoOpEvent(),
      );

      final progress = FakeProgressStore();
      for (final stage in TownA1Layer.extractStages(signedEsPack)) {
        for (final item in stage.items) {
          TownA1Layer.recordItemMetInProgress(progress, item);
        }
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                backgroundColor: NocheColors.ground,
                body: TownMapScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: signedEsPack,
                    progress: progress,
                    reduceMotion: !triggerTravel,
                  ),
                  spritePack: creators,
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

      Future<void> drainPixelDecode() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
      }

      if (triggerTravel) {
        await drainPixelDecode();
        await tester.tap(
          find.byKey(TownMapKeys.buildingCardKey('grocery_store')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(TownMapKeys.travelBannerKey), findsOneWidget);
      }

      await drainPixelDecode();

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
      expect(bytes!.length, greaterThan(1000));
      expect(bytes.sublist(0, 4), [137, 80, 78, 71]);

      if (reviewDir != null && reviewDir.isNotEmpty) {
        File('$reviewDir/$filename').writeAsBytesSync(bytes);
      }
    }

    testWidgets('renders phone_town_map_morning.png', (tester) async {
      await capturePhoneMapShot(
        tester,
        filename: 'phone_town_map_morning.png',
        block: TownTimeBlock.morning,
      );
    });

    testWidgets('renders phone_town_map_night.png', (tester) async {
      await capturePhoneMapShot(
        tester,
        filename: 'phone_town_map_night.png',
        block: TownTimeBlock.night,
      );
    });

    testWidgets('renders phone_town_map_travel.png', (tester) async {
      await capturePhoneMapShot(
        tester,
        filename: 'phone_town_map_travel.png',
        block: TownTimeBlock.afternoon,
        triggerTravel: true,
      );
    });
  });
}
