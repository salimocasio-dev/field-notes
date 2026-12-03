import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;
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
    'town_fort',
  };

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
    if (outDir != null) Directory(outDir).createSync(recursive: true);
    if (reviewDir != null) Directory(reviewDir).createSync(recursive: true);
  });

  void verifyHitRects(Map<String, TownPicRect> hitRects, TownLayout layout) {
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
    test('town map ${block.name} renders 15-node layout at 216x384', () {
      TownMapArt.clearCacheForTest();
      final layout = content.pack.layout;
      final engine = PpEngine(w: 216, h: 384, s: 26);
      final display = Uint32List(216 * 384);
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
      final hitRects = TownMapArt.renderTownFrame(
        engine: engine,
        display: display,
        layout: layout,
        snapshot: snap,
        animTick: 0,
        spritePack: creators,
        worldSprites: world,
        pack: content.pack,
      );
      bakeSw.stop();

      expect(distinctColours(display), greaterThan(80));
      verifyHitRects(hitRects, layout);
      expect(TownMapArt.bakeCountForTest, 1);

      final tickSw = Stopwatch()..start();
      TownMapArt.renderTownFrame(
        engine: engine,
        display: display,
        layout: layout,
        snapshot: snap,
        animTick: 2,
        spritePack: creators,
        worldSprites: world,
        pack: content.pack,
      );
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

  test('town map active travel frames render car, bus, and bicycle routes', () {
    final layout = content.pack.layout;
    final engine = PpEngine(w: 216, h: 384, s: 26);

    final carRoute = TownStreetRouter.shortestPath(
      layout,
      'node_home',
      'node_town_square',
      learnerLevel: CefrLevel.a2,
    );
    expect(carRoute.mode, TownTravelMode.drive);
    final carDisplay = Uint32List(216 * 384);
    final carRects = TownMapArt.renderTownFrame(
      engine: engine,
      display: carDisplay,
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
      animTick: 4,
      spritePack: creators,
      worldSprites: world,
      activeRoute: carRoute,
      travelProgress: 0.48,
      pack: content.pack,
      travelVehicleOverride: 'veh_car_sedan',
    );
    expect(distinctColours(carDisplay), greaterThan(80));
    verifyHitRects(carRects, layout);

    final busRoute = TownStreetRouter.shortestPath(
      layout,
      'node_home',
      'node_grocery_store',
      learnerLevel: CefrLevel.a1,
    );
    expect(busRoute.mode, TownTravelMode.drive);
    expect(busRoute.streetIds, contains('street_market_main'));
    final busDisplay = Uint32List(216 * 384);
    final busRects = TownMapArt.renderTownFrame(
      engine: engine,
      display: busDisplay,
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
      animTick: 2,
      spritePack: creators,
      worldSprites: world,
      activeRoute: busRoute,
      travelProgress: 0.62,
      pack: content.pack,
    );
    expect(distinctColours(busDisplay), greaterThan(80));
    verifyHitRects(busRects, layout);

    final bikeRoute = TownStreetRouter.shortestPath(
      layout,
      'node_family_house',
      'node_town_park',
      learnerLevel: CefrLevel.a1,
      gearIds: const ['acc_bike_helmet'],
    );
    expect(bikeRoute.mode, TownTravelMode.ride);
    final bikeDisplay = Uint32List(216 * 384);
    final bikeRects = TownMapArt.renderTownFrame(
      engine: engine,
      display: bikeDisplay,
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
      animTick: 1,
      spritePack: creators,
      worldSprites: world,
      activeRoute: bikeRoute,
      travelProgress: 0.50,
      pack: content.pack,
    );
    expect(distinctColours(bikeDisplay), greaterThan(80));
    verifyHitRects(bikeRects, layout);

    if (reviewDir != null) {
      File('$reviewDir/town_map_travel_car.png')
          .writeAsBytesSync(encodePng(carDisplay, 216, 384, scale: 2));
      File('$reviewDir/town_map_travel_bus.png')
          .writeAsBytesSync(encodePng(busDisplay, 216, 384, scale: 2));
      File('$reviewDir/town_map_travel_bicycle.png')
          .writeAsBytesSync(encodePng(bikeDisplay, 216, 384, scale: 2));
    }
  });
}
