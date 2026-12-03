import 'dart:convert';
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

Future<void> _loadNocheFonts() async {
  final dir = '$repoRoot/coqui/packages/core/coqui_ui';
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

void main() {
  setUpAll(_loadNocheFonts);

  test(
    'town_runtime helpers normalize pack codes and gate unrecorded clips',
    () {
      expect(tryNormalizeTownPackCode(null), isNull);
      expect(tryNormalizeTownPackCode('   '), isNull);
      expect(tryNormalizeTownPackCode('de'), isNull);
      expect(tryNormalizeTownPackCode('es-PR'), 'es');
      expect(tryNormalizeTownPackCode('FR-fr'), 'fr');
      expect(tryNormalizeTownPackCode('ar-XA'), 'ar');
      expect(normalizeTownPackCode('unknown'), 'es');

      final pack = LoadedTownPack(
        packCode: 'es',
        inheritanceChain: const ['es'],
        language: Language.spanish,
        layout: TownLayout(),
        items: const {},
        rooms: const {},
        npcs: const {},
        dialogueRules: const [],
        countWords: const {},
        digitWords: const {},
        signs: const {},
        audioManifest: {
          'unrecorded': TownAudioEntry(
            clipId: 'unrecorded',
            path: 'audio/es-PR/unrecorded.mp3',
            speakerId: 'mama',
            text: 'Hola',
          ),
          'recorded': TownAudioEntry(
            clipId: 'recorded',
            path: 'audio/es-PR/recorded.mp3',
            speakerId: 'mama',
            text: 'Buenos días',
            metadata: const {'recorded': true},
          ),
        },
      );
      final lookup = townClipLookup(pack);
      expect(lookup('missing'), isNull);
      expect(lookup('unrecorded'), isNull);
      final clip = lookup('recorded');
      expect(clip, isNotNull);
      expect(clip!.url, 'audio/es-PR/recorded.mp3');
      expect(clip.who, 'mama');
      expect(clip.text, 'Buenos días');
    },
  );
  const creatorScreenKey = ValueKey<String>('town_character_creator_screen');
  const creatorConfirmKey = ValueKey<String>('town_character_creator_confirm');
  const homeEntryScreenKey = ValueKey<String>('town_home_entry_screen');
  const mamaNpcKey = ValueKey<String>('town_npc_mama');
  const warmBannerKey = ValueKey<String>('town_companion_warm_banner');
  const quietToggleKey = ValueKey<String>('town_room_quiet_toggle');
  const quietBubblesKey = ValueKey<String>('town_room_quiet_bubbles');
  const roomMapButtonKey = ValueKey<String>('town_room_map_button');
  const sleepButtonKey = ValueKey<String>('town_room_sleep_button');
  const a1GrowUpButtonKey = ValueKey<String>('town_a1_grow_up_button');
  const growUpSendOffKey = ValueKey<String>('town_grow_up_send_off');
  const growUpContinueKey = ValueKey<String>('town_grow_up_continue');

  const townMapScreenKey = ValueKey<String>('town_map_screen');
  const clothingShopLockKey = ValueKey<String>('town_map_lock_clothing_shop');
  const groceryStoreCardKey = ValueKey<String>(
    'town_map_building_grocery_store',
  );
  const townSquareCardKey = ValueKey<String>('town_map_building_town_square');
  const familyHouseCardKey = ValueKey<String>('town_map_building_family_house');
  const cornerShopCardKey = ValueKey<String>('town_map_building_corner_shop');
  const homeCardKey = ValueKey<String>('town_map_building_home');

  Services activeServices(WidgetTester tester) {
    final el = tester.element(find.byKey(TownHostKeys.screen));
    final services = TownHostScreen.debugServicesOf(el);
    expect(services, isNotNull);
    return services!;
  }

  String activePackCode(WidgetTester tester) =>
      (activeServices(tester).townPack! as LoadedTownPack).packCode;

  TownSave readTownSave(TestApp app, String packCode) {
    final raw = app.spaces.kv.read('coqui.town.$packCode.town_save');
    expect(raw, isNotNull, reason: 'Expected saved town_save for $packCode');
    return TownSave.fromJson(jsonDecode(raw!) as Map<String, dynamic>);
  }

  Future<void> tapVisible(TestApp app, Finder finder) async {
    expect(finder, findsOneWidget);
    await app.tester.ensureVisible(finder);
    await app.tester.pump();
    await app.tap(finder);
    await app.settle(rounds: 5);
  }

  Future<void> openTown(
    TestApp app, {
    String? location,
    Size size = const Size(412, 915),
  }) async {
    await app.open(legacyShell: false, location: location, size: size);
    await app.until(
      () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
      what: 'TownHostScreen ready',
    );
  }

  Future<void> travelToBuilding(TestApp app, Key cardKey) async {
    await tapVisible(app, find.byKey(roomMapButtonKey));
    await app.until(
      () => find.byKey(townMapScreenKey).evaluate().isNotEmpty,
      what: 'TownMapScreen',
    );
    await tapVisible(app, find.byKey(cardKey));
    await app.advance(800);
    await app.until(
      () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
      what: 'TownRoomScreen after travel',
    );
    await app.settle(rounds: 5);
  }

  String? stageTagOf(TownItem item) {
    final sorted = item.tags.toList()..sort();
    for (final tag in sorted) {
      if (tag.startsWith('stage:')) {
        return tag.substring('stage:'.length);
      }
    }
    return null;
  }

  testWidgets(
    'A1-first launch lands on /town with zero historia fetches, supports Kid+Mamá, Town Map travel, Sleep, and Grow-Up hook',
    (tester) async {
      final app = TestApp(tester);
      await openTown(app);

      expect(app.fetched, isEmpty);
      expect(app.townFetched, contains('es/manifest.json'));
      expect(find.byKey(TownHostKeys.switcherBar), findsOneWidget);
      expect(find.byKey(creatorScreenKey), findsOneWidget);

      final initialServices = activeServices(tester);
      expect(activePackCode(tester), 'es');
      expect(initialServices.townEngine?.state.learnerLevel, CefrLevel.a1);
      expect(
        initialServices.townEngine?.state.currentBuildingId,
        'family_house',
      );

      // Confirm Kid Character Creator -> enters family_house with Mamá.
      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'A1 home entry room',
      );

      expect(find.byKey(mamaNpcKey), findsOneWidget);
      final beforePokeWords = Map<String, dynamic>.from(
        activeServices(tester).progress.raw['palabras'] as Map? ?? const {},
      );

      // Tap Mamá -> warm poke banner without mutating PalabrasStore.
      await tapVisible(app, find.byKey(mamaNpcKey));
      expect(find.byKey(warmBannerKey), findsOneWidget);
      final afterPokeWords = Map<String, dynamic>.from(
        activeServices(tester).progress.raw['palabras'] as Map? ?? const {},
      );
      expect(afterPokeWords, equals(beforePokeWords));

      // Quiet mode at A1 never shows Quiet-mode reply bubbles.
      await tapVisible(app, find.byKey(quietToggleKey));
      expect(find.byKey(quietBubblesKey), findsNothing);

      // Open unified Town Map: A2 clothing_shop is locked.
      await tapVisible(app, find.byKey(roomMapButtonKey));
      await app.until(
        () => find.byKey(townMapScreenKey).evaluate().isNotEmpty,
        what: 'TownMapScreen open',
      );
      expect(find.byKey(clothingShopLockKey), findsOneWidget);

      // Mark A1-1..A1-5 core items met in real PalabrasStore.
      final services = activeServices(tester);
      final pack = services.townPack!;
      final progress = services.progress;
      const unlockStages = {'a1_1', 'a1_2', 'a1_3', 'a1_4', 'a1_5'};
      for (final item in pack.items.values) {
        if (item.level == CefrLevel.a1 &&
            unlockStages.contains(stageTagOf(item))) {
          progress.markMet(item.id);
        }
      }
      await app.settle(rounds: 5);

      // Travel: El colmado -> La plaza -> family_house.
      await tapVisible(app, find.byKey(groceryStoreCardKey));
      await app.advance(800);
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'colmado_interior room',
      );
      expect(services.townEngine!.state.currentBuildingId, 'grocery_store');
      expect(services.townEngine!.state.currentRoomId, 'colmado_interior');

      await travelToBuilding(app, townSquareCardKey);
      expect(services.townEngine!.state.currentBuildingId, 'town_square');
      expect(services.townEngine!.state.currentRoomId, 'plaza_square');

      await travelToBuilding(app, familyHouseCardKey);
      expect(services.townEngine!.state.currentBuildingId, 'family_house');

      // Sleep at family_house advances townDay 1 -> 2 in coqui.town.es.town_save.
      expect(services.townEngine!.state.townDay, 1);
      await tapVisible(app, find.byKey(sleepButtonKey));
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(services.townEngine!.state.townDay, 2);
      expect(readTownSave(app, 'es').townDay, 2);

      // Mark >= 80% A1 core items met -> Grow-Up button appears.
      final a1Core = [
        for (final item in pack.items.values)
          if (item.level == CefrLevel.a1 && item.isCore) item,
      ];
      for (final item in a1Core) {
        progress.markMet(item.id);
      }
      await app.settle(rounds: 5);
      expect(find.byKey(a1GrowUpButtonKey), findsOneWidget);

      // Tap Grow-Up -> Send-Off -> Adult Creator -> Confirm -> Adult at home.
      await tapVisible(app, find.byKey(a1GrowUpButtonKey));
      await app.until(
        () => find.byKey(growUpSendOffKey).evaluate().isNotEmpty,
        what: 'Grow-Up Send-Off',
      );
      await tapVisible(app, find.byKey(growUpContinueKey));
      await app.until(
        () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
        what: 'Adult Character Creator',
      );
      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'Adult home room',
      );
      await app.settle(rounds: 5);

      final adultServices = activeServices(tester);
      expect(adultServices.townEngine!.state.currentBuildingId, 'home');
      final adultSave = readTownSave(app, 'es');
      expect(adultSave.worldFlags['lifeStage'], 'a2_adult');
      expect(adultSave.worldFlags['movedOut'], isTrue);
      expect(adultSave.currentBuildingId, 'home');

      // Sleep at adult 'home' advances townDay 2 -> 3 cleanly.
      await tapVisible(app, find.byKey(sleepButtonKey));
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(adultServices.townEngine!.state.townDay, 3);
      expect(readTownSave(app, 'es').townDay, 3);
      expect(app.fetched, isEmpty);
    },
  );

  testWidgets(
    'pack switcher switches es -> fr -> ar -> es with isolated per-pack saves and RTL room direction',
    (tester) async {
      final app = TestApp(tester);
      await openTown(app);

      // Finish Spanish character creator first so coqui.town.es.town_save exists.
      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'Spanish room',
      );
      final esSaveBefore = readTownSave(app, 'es');
      expect(esSaveBefore.townDay, 1);

      // Switch to French (FR).
      await tapVisible(app, find.byKey(TownHostKeys.packButton('fr')));
      await app.until(
        () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
        what: 'French Character Creator',
      );
      expect(activePackCode(tester), 'fr');

      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'French home room',
      );
      await travelToBuilding(app, cornerShopCardKey);
      expect(
        activeServices(tester).townEngine!.state.currentBuildingId,
        'corner_shop',
      );
      await travelToBuilding(app, homeCardKey);
      await tapVisible(app, find.byKey(sleepButtonKey));
      await app.advance(1000);
      await app.settle(rounds: 5);

      expect(readTownSave(app, 'fr').townDay, 2);
      expect(readTownSave(app, 'es').townDay, 1);

      // Switch to Arabic (AR) and verify RTL room + LTR outer switcher bar.
      await tapVisible(app, find.byKey(TownHostKeys.packButton('ar')));
      await app.until(
        () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
        what: 'Arabic Character Creator',
      );
      expect(activePackCode(tester), 'ar');

      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'Arabic home room',
      );

      final switcherDir = Directionality.of(
        tester.element(find.byKey(TownHostKeys.switcherBar)),
      );
      expect(switcherDir, TextDirection.ltr);
      final arServices = activeServices(tester);
      expect(arServices.townPack!.language.direction, LanguageDirection.rtl);
      final rtlTexts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(homeEntryScreenKey),
              matching: find.byType(Text),
            ),
          )
          .where((t) => t.textDirection == TextDirection.rtl);
      expect(rtlTexts, isNotEmpty);

      await travelToBuilding(app, cornerShopCardKey);
      expect(
        activeServices(tester).townEngine!.state.currentBuildingId,
        'corner_shop',
      );
      await travelToBuilding(app, homeCardKey);
      await tapVisible(app, find.byKey(sleepButtonKey));
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(readTownSave(app, 'ar').townDay, 2);

      // Switch back to Spanish (ES): skips Character Creator, restores saved ES room.
      await tapVisible(app, find.byKey(TownHostKeys.packButton('es')));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'Restored Spanish room',
      );
      expect(find.byKey(creatorScreenKey), findsNothing);
      expect(activePackCode(tester), 'es');
      expect(activeServices(tester).townEngine!.state.townDay, 1);
      expect(app.fetched, isEmpty);
    },
  );

  testWidgets('offline load failure and retry on /town recover cleanly', (
    tester,
  ) async {
    final app = TestApp(tester)..offline = true;
    await app.open(legacyShell: false);
    await app.until(
      () => find.byKey(LoadFailed.screenKey).evaluate().isNotEmpty,
      what: 'LoadFailed on offline /town',
    );
    expect(find.byKey(LoadFailed.retryKey), findsOneWidget);

    app.offline = false;
    await app.tap(find.byKey(LoadFailed.retryKey));
    await app.until(
      () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
      what: 'TownHostScreen after retry',
    );
    expect(find.byKey(LoadFailed.screenKey), findsNothing);
    expect(find.byKey(creatorScreenKey), findsOneWidget);
  });

  testWidgets(
    'deep-link /town?pack=fr starts on French pack, Classic button opens /tab/map, and 320px width has zero overflow',
    (tester) async {
      final app = TestApp(tester);
      await openTown(
        app,
        location: '/town?pack=fr',
        size: const Size(320, 640),
      );

      expect(activePackCode(tester), 'fr');
      expect(find.byKey(creatorScreenKey), findsOneWidget);
      expect(app.fetched, isEmpty);
      expect(tester.takeException(), isNull);

      await tapVisible(app, find.byKey(TownHostKeys.legacyButton));
      await app.until(
        () => app.tabBarShown && findShellTab('map').evaluate().isNotEmpty,
        what: 'Legacy map shell after tapping Classic',
      );
      expect(app.selectedTab, 'map');
      expect(app.fetched, isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
