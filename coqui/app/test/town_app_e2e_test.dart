import 'dart:convert';
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/home_chips.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

class _DelayedKeyValueStore implements KeyValueStore {
  final Map<String, String> values = {};
  final List<String> writtenPayloads = [];
  int _writeCount = 0;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async {
    final index = ++_writeCount;
    // Earlier writes take longer to prove _writeQueue serializes writes in
    // dispatch order rather than letting faster later/earlier writes race.
    final delayMs = index == 1 ? 30 : 1;
    await Future<void>.delayed(Duration(milliseconds: delayMs));
    values[key] = value;
    writtenPayloads.add(value);
  }
}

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

  test('town_runtime helpers normalize pack codes, validate space names, and gate unrecorded clips', () {
    expect(tryNormalizeTownPackCode(null), isNull);
    expect(tryNormalizeTownPackCode(''), isNull);
    expect(tryNormalizeTownPackCode('   '), isNull);
    expect(tryNormalizeTownPackCode('it'), isNull);
    expect(tryNormalizeTownPackCode('pt'), isNull);
    expect(tryNormalizeTownPackCode('es'), 'es');
    expect(tryNormalizeTownPackCode('es-PR'), 'es');
    expect(tryNormalizeTownPackCode('fr'), 'fr');
    expect(tryNormalizeTownPackCode('fr-FR'), 'fr');
    expect(tryNormalizeTownPackCode('FR-fr'), 'fr');
    expect(tryNormalizeTownPackCode('ar'), 'ar');
    expect(tryNormalizeTownPackCode('ar-XA'), 'ar');

    expect(normalizeTownPackCode('es'), 'es');
    expect(normalizeTownPackCode('es-PR'), 'es');
    expect(normalizeTownPackCode('fr'), 'fr');
    expect(normalizeTownPackCode('fr-FR'), 'fr');
    expect(normalizeTownPackCode('ar'), 'ar');
    expect(normalizeTownPackCode('ar-XA'), 'ar');
    expect(normalizeTownPackCode('it'), 'es');
    expect(normalizeTownPackCode('pt'), 'es');
    expect(normalizeTownPackCode(''), 'es');
    expect(normalizeTownPackCode(null), 'es');

    final validSpaceRe = RegExp(r'^[A-Za-z0-9_-]+$');
    expect(townPackStorageSpace('es'), 'town_es');
    expect(townPackStorageSpace('fr'), 'town_fr');
    expect(townPackStorageSpace('ar'), 'town_ar');
    for (final code in const ['es', 'fr', 'ar']) {
      expect(validSpaceRe.hasMatch(townPackStorageSpace(code)), isTrue);
    }

    final spaces = Spaces();
    expect(() => spaces.storage.space('town.es'), throwsArgumentError);
    expect(
      spaces.storage.space(townPackStorageSpace('es')).read('missing'),
      isNull,
    );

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
  });

  test('AppTownEngine.resolveHomeBuildingId handles A1 family_house, A2 move-out, and fallbacks', () {
    TownPack makePack(List<TownBuilding> buildings) => LoadedTownPack(
      packCode: 'es',
      inheritanceChain: const ['es'],
      language: Language.spanish,
      layout: TownLayout(buildings: buildings),
      items: const {},
      rooms: const {},
      npcs: const {},
      dialogueRules: const [],
      countWords: const {},
      digitWords: const {},
      signs: const {},
      audioManifest: const {},
    );

    TownSave makeSave({Map<String, Object?> worldFlags = const {}}) => TownSave(
      townDay: 1,
      timeBlock: TownTimeBlock.morning,
      currentBuildingId: 'family_house',
      currentRoomId: 'home_room',
      money: 20,
      slumpLevel: 0,
      appearance: CharacterAppearance(
        bodyId: 'kid_default',
        skinToneId: 'tone_1',
        hairId: 'hair_1',
        hairColorId: 'black',
        accentColorId: 'blue',
      ),
      worldFlags: worldFlags,
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '2026-11-19',
    );

    final esLikePack = makePack([
      TownBuilding(
        id: 'home',
        nodeId: 'n_home',
        lockedUntilLevel: CefrLevel.a2,
        entryRoomId: 'home_room',
      ),
      TownBuilding(
        id: 'family_house',
        nodeId: 'n_family',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'family_room',
      ),
    ]);
    final frLikePack = makePack([
      TownBuilding(
        id: 'home',
        nodeId: 'n_home',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'home_room',
      ),
      TownBuilding(
        id: 'corner_shop',
        nodeId: 'n_shop',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'shop_room',
      ),
    ]);
    final customOnlyPack = makePack([
      TownBuilding(
        id: 'plaza_kiosk',
        nodeId: 'n_kiosk',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'kiosk_room',
      ),
    ]);

    final clock = FakeClock(seedNow);
    final a1Stores = ProgressStores(FakeKeyValueStore(), clock);
    final a1Progress = a1Stores.forLanguage(Language.spanish);
    expect(
      AppTownEngine.resolveHomeBuildingId(esLikePack, a1Progress, null),
      'family_house',
    );
    expect(
      AppTownEngine.resolveHomeBuildingId(
        esLikePack,
        a1Progress,
        makeSave(worldFlags: const {'movedOut': true}),
      ),
      'home',
    );
    expect(
      AppTownEngine.resolveHomeBuildingId(
        esLikePack,
        a1Progress,
        makeSave(worldFlags: const {'lifeStage': 'a2_adult'}),
      ),
      'home',
    );
    expect(
      AppTownEngine.resolveHomeBuildingId(frLikePack, a1Progress, null),
      'home',
    );
    expect(
      AppTownEngine.resolveHomeBuildingId(customOnlyPack, a1Progress, null),
      'plaza_kiosk',
    );

    a1Progress.markA1Done();
    expect(
      AppTownEngine.resolveHomeBuildingId(esLikePack, a1Progress, null),
      'home',
    );
  });

  test('AppTownEngine serializes saves across rapid commands and preserves state on reload', () async {
    final pack = await TownPackLoader(
      (path) async => File('$repoRoot/content/town/$path').readAsStringSync(),
    ).load('es');
    final clock = FakeClock(seedNow);
    final stores = ProgressStores(FakeKeyValueStore(), clock);
    final progress = stores.forLanguage(Language.spanish);
    final store = _DelayedKeyValueStore();

    final appearance = CharacterAppearance(
      bodyId: 'kid_default',
      skinToneId: 'tone_2',
      hairId: 'hair_1',
      hairColorId: 'black',
      accentColorId: 'coral',
    );
    final initialSave = TownSave(
      townDay: 1,
      timeBlock: TownTimeBlock.morning,
      currentBuildingId: 'family_house',
      currentRoomId: 'family_living',
      money: 20,
      slumpLevel: 0,
      appearance: appearance,
      worldFlags: const {
        'characterCreated': true,
        'lifeStage': 'a1_kid',
        'movedOut': false,
      },
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '2026-11-19',
    );
    await store.write('town_save', jsonEncode(initialSave.toJson()));
    store.writtenPayloads.clear();

    for (final item in pack.items.values) {
      if (item.level == CefrLevel.a1 &&
          const {
            'a1_1',
            'a1_2',
            'a1_3',
            'a1_4',
            'a1_5',
          }.any((stage) => item.tags.contains('stage:$stage'))) {
        progress.markMet(item.progressKey);
      }
    }

    final engine = AppTownEngine(
      pack: pack,
      progress: progress,
      clock: clock,
      rng: Mulberry32(1),
      townStore: store,
    );
    engine.dispatch(const TravelTo('grocery_store'));
    engine.dispatch(const TravelTo('family_house'));
    engine.dispatch(const SleepAtHome());
    await engine.dispose();

    // Three rapid commands must persist strictly in order without clobbering.
    expect(store.writtenPayloads, hasLength(3));
    final finalWritten = TownSave.fromJson(
      jsonDecode(store.writtenPayloads.last) as Map<String, dynamic>,
    );
    expect(finalWritten.townDay, 2);

    final reloaded = AppTownEngine(
      pack: pack,
      progress: progress,
      clock: clock,
      rng: Mulberry32(2),
      townStore: store,
    );
    expect(reloaded.state.townDay, 2);
    expect(reloaded.state.currentBuildingId, 'family_house');
    final reloadedSave = reloaded.exportSave();
    expect(reloadedSave.appearance, appearance);
    expect(reloadedSave.worldFlags['characterCreated'], isTrue);
    expect(reloadedSave.worldFlags['lifeStage'], 'a1_kid');
    await reloaded.dispose();
  });
  const creatorScreenKey = ValueKey<String>('town_character_creator_screen');
  const creatorConfirmKey = ValueKey<String>('town_character_creator_confirm');
  const homeEntryScreenKey = ValueKey<String>('town_home_entry_screen');
  const mamaNpcKey = ValueKey<String>('town_npc_mama');
  const quietToggleKey = ValueKey<String>('town_room_quiet_toggle');
  const quietBubblesKey = ValueKey<String>('town_room_quiet_bubbles');
  const roomMapButtonKey = ValueKey<String>('town_room_map_button');
  const sleepButtonKey = ValueKey<String>('town_room_sleep_button');
  const growUpSendOffKey = ValueKey<String>('town_grow_up_send_off');
  const growUpContinueKey = ValueKey<String>('town_grow_up_continue');

  const townMapScreenKey = ValueKey<String>('town_map_screen');
  const clothingShopLockKey = ValueKey<String>('town_map_lock_clothing_shop');
  const clothingShopCardKey = ValueKey<String>(
    'town_map_building_clothing_shop',
  );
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
    final raw = app.spaces.kv.read(
      'coqui.${townPackStorageSpace(packCode)}.town_save',
    );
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

  /// Ends the day at home: the room's moon button while the room shows one,
  /// else the same command the bed sends (`SleepAtHome`), as a clean Town HUD has no moon.
  Future<void> sleepAtHome(TestApp app) async {
    final moon = find.byKey(sleepButtonKey);
    if (moon.evaluate().isNotEmpty) {
      await tapVisible(app, moon);
    } else {
      activeServices(app.tester).townEngine!.dispatch(const SleepAtHome());
    }
    await app.advance(1000);
    await app.settle(rounds: 5);
  }

  /// The first start's welcome, over the Town: finished with "I'm new".
  Future<void> finishWelcome(TestApp app) async {
    await app.settle(rounds: 5);
    expect(
      find.byKey(const ValueKey('welcome-step-0')),
      findsOneWidget,
      reason: 'a first start shows the welcome over the Town',
    );
    await app.finishWelcomeIfShown();
  }

  Future<void> openTown(
    TestApp app, {
    String? location,
    Size size = const Size(412, 915),
  }) async {
    await app.open(parts: false, location: location, size: size);
    await app.until(
      () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
      what: 'TownHostScreen ready',
    );
    await finishWelcome(app);
  }

  String sharedLanguage(TestApp app) =>
      (jsonDecode(app.sharedStored!) as Map<String, dynamic>)['idioma']
          as String;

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
      // the creator fills home: no bar, the chips stay
      expect(find.byType(NocheTabBar), findsNothing);
      expect(app.townOnboarding, isTrue);
      expect(find.byKey(HomeChipKeys.language), findsOneWidget);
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
      if (app.townInRoom) {
        expect(find.byType(NocheTabBar), findsNothing);
        expect(find.byKey(HomeChipKeys.language), findsNothing);
      }

      expect(find.byKey(mamaNpcKey), findsOneWidget);
      final beforePokeWords = Map<String, dynamic>.from(
        activeServices(tester).progress.raw['palabras'] as Map? ?? const {},
      );

      // Tap Mamá -> PalabrasStore is not changed by the tap.
      await tapVisible(app, find.byKey(mamaNpcKey));
      final afterPokeWords = Map<String, dynamic>.from(
        activeServices(tester).progress.raw['palabras'] as Map? ?? const {},
      );
      expect(afterPokeWords, equals(beforePokeWords));

      // Quiet mode at A1 never shows Quiet-mode reply bubbles, whether or not
      // the room still offers its idle toggle.
      final quietToggle = find.byKey(quietToggleKey);
      if (quietToggle.evaluate().isNotEmpty) {
        await tapVisible(app, quietToggle);
      }
      expect(find.byKey(quietBubblesKey), findsNothing);

      // Open unified Town Map: A2 clothing_shop is locked.
      await tapVisible(app, find.byKey(roomMapButtonKey));
      await app.until(
        () => find.byKey(townMapScreenKey).evaluate().isNotEmpty,
        what: 'TownMapScreen open',
      );
      expect(find.byType(NocheTabBar), findsOneWidget);
      expect(find.byKey(HomeChipKeys.language), findsOneWidget);
      // A locked place's lock tag: older maps show it at rest; the room-names
      // redesign hides it at rest and shows it for NocheMotion.lockHold after
      // a tap on the place. Either way the tap never leaves the map.
      if (find.byKey(clothingShopLockKey).evaluate().isEmpty) {
        await tapVisible(app, find.byKey(clothingShopCardKey));
        expect(
          find.byKey(clothingShopLockKey),
          findsOneWidget,
          reason: 'tapping a locked place shows its lock tag',
        );
        expect(find.byKey(townMapScreenKey), findsOneWidget);
        // wait out the lock hold so no timer is left pending
        await app.advance(NocheMotion.lockHold.inMilliseconds + 100);
        expect(find.byKey(townMapScreenKey), findsOneWidget);
      } else {
        expect(find.byKey(clothingShopLockKey), findsOneWidget);
      }

      // Mark A1-1..A1-5 core items met in real PalabrasStore.
      final services = activeServices(tester);
      final pack = services.townPack!;
      final progress = services.progress;
      const unlockStages = {'a1_1', 'a1_2', 'a1_3', 'a1_4', 'a1_5'};
      for (final item in pack.items.values) {
        if (item.level == CefrLevel.a1 &&
            unlockStages.contains(stageTagOf(item))) {
          progress.markMet(item.progressKey);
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

      // Sleep at family_house advances townDay 1 -> 2 in coqui.town_es.town_save.
      expect(services.townEngine!.state.townDay, 1);
      await sleepAtHome(app);
      expect(services.townEngine!.state.townDay, 2);
      expect(readTownSave(app, 'es').townDay, 2);

      // Every A1 core word met is not enough to grow up.
      final a1Core = [
        for (final item in pack.items.values)
          if (item.level == CefrLevel.a1 && item.isCore) item,
      ];
      for (final item in a1Core) {
        progress.markMet(item.progressKey);
      }
      await app.settle(rounds: 5);
      expect(find.byKey(growUpSendOffKey), findsNothing);

      // A1 done -> Send-Off -> Adult Creator -> Confirm -> Adult at home.
      progress.markA1Done();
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
      await sleepAtHome(app);
      expect(adultServices.townEngine!.state.townDay, 3);
      expect(readTownSave(app, 'es').townDay, 3);
      expect(app.fetched, isEmpty);
    },
  );

  testWidgets(
    'the languages sheet switches es -> fr -> ar -> es with isolated per-pack saves and RTL room direction',
    (tester) async {
      final app = TestApp(tester);
      await openTown(app);

      // Finish Spanish character creator first so coqui.town_es.town_save exists.
      await tapVisible(app, find.byKey(creatorConfirmKey));
      await app.until(
        () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
        what: 'Spanish room',
      );
      final esSaveBefore = readTownSave(app, 'es');
      expect(esSaveBefore.townDay, 1);

      // Switch to French (FR).
      await app.leaveTownRoom();
      await app.chooseLanguage('fr');
      await app.until(
        () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
        what: 'French Character Creator',
      );
      expect(activePackCode(tester), 'fr');
      expect(app.clips!.unlocked, isTrue);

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
      await sleepAtHome(app);

      expect(readTownSave(app, 'fr').townDay, 2);
      expect(readTownSave(app, 'es').townDay, 1);

      // Switch to Arabic (AR) and verify RTL room + LTR outer tab bar.
      await app.leaveTownRoom();
      await app.chooseLanguage('ar');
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

      final arServices = activeServices(tester);
      expect(arServices.townPack!.language.direction, LanguageDirection.rtl);
      // the room's own writing goes right to left: read the rendered Text
      // widgets, not a TownSignOverlay field, so this holds whichever
      // direction input feature_town passes to the overlay.
      // Each Text's effective direction: its own, else the Directionality it
      // sits in (NocheTag-based plates set direction that way).
      final room = find.byKey(homeEntryScreenKey);
      final roomDirections = find
          .descendant(of: room, matching: find.byType(Text))
          .evaluate()
          .map(
            (element) =>
                (element.widget as Text).textDirection ??
                Directionality.of(element),
          )
          .toList();
      expect(
        roomDirections.where((d) => d == TextDirection.rtl),
        isNotEmpty,
        reason: 'the Arabic room draws right-to-left writing',
      );
      expect(
        roomDirections.where((d) => d == TextDirection.ltr),
        isEmpty,
        reason: 'no room writing is forced left-to-right',
      );
      await travelToBuilding(app, cornerShopCardKey);
      expect(
        activeServices(tester).townEngine!.state.currentBuildingId,
        'corner_shop',
      );
      // the shop's sign overlay writes right to left
      final shopSigns = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(TownSignOverlay),
              matching: find.byType(Text),
            ),
          )
          .where((t) => t.textDirection != null)
          .toList();
      expect(shopSigns, isNotEmpty, reason: 'the corner shop shows a sign');
      for (final t in shopSigns) {
        expect(t.textDirection, TextDirection.rtl, reason: 'sign "${t.data}"');
      }
      await travelToBuilding(app, homeCardKey);
      await sleepAtHome(app);
      expect(readTownSave(app, 'ar').townDay, 2);

      // Switch back to Spanish (ES): skips Character Creator, restores saved ES room.
      // The bar is read first, on the Arabic Town Map: a room may hide it.
      await app.leaveTownRoom();
      final barDir = Directionality.of(
        tester.element(find.byType(NocheTabBar)),
      );
      expect(barDir, TextDirection.ltr);
      await app.chooseLanguage('es');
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
    await app.open(parts: false);
    await app.until(
      () => find.byKey(LoadFailed.screenKey).evaluate().isNotEmpty,
      what: 'LoadFailed on offline /town',
    );
    expect(find.byKey(LoadFailed.retryKey), findsOneWidget);
    // the welcome is over everything, a failed Town too
    await finishWelcome(app);

    app.offline = false;
    await app.tap(find.byKey(LoadFailed.retryKey));
    await app.until(
      () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
      what: 'TownHostScreen after retry',
    );
    expect(find.byKey(LoadFailed.screenKey), findsNothing);
    expect(find.byKey(const ValueKey('welcome-step-0')), findsNothing);
    expect(find.byKey(creatorScreenKey), findsOneWidget);
  });

  testWidgets(
    'deep-link /town?pack=fr starts on French pack, a part opens, and 320px width has zero overflow',
    (tester) async {
      final app = TestApp(tester);
      await openTown(
        app,
        location: '/town?pack=fr',
        size: const Size(320, 640),
      );

      expect(activePackCode(tester), 'fr');
      expect(sharedLanguage(app), 'fr');
      expect(find.byKey(creatorScreenKey), findsOneWidget);
      expect(app.fetched, isEmpty);
      expect(tester.takeException(), isNull);

      await app.openTab('library');
      await app.until(
        () => app.tabBarShown && findShellTab('library').evaluate().isNotEmpty,
        what: 'Biblioteca after tapping its bar item',
      );
      expect(app.selectedTab, 'library');
      expect(app.services.course.language.code, 'fr');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the language chosen in the Town is stores.currentLanguageCode, kept across reloads, with no other record',
    (tester) async {
      final seededStorage = <String, String>{
        PalabrasStore.sharedStorageKey: jsonEncode({'idioma': 'it'}),
      };
      final app = TestApp(tester);
      await app.open(parts: false, initialStorage: seededStorage);
      await app.until(
        () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
        what: 'TownHostScreen ready with a language that has no pack',
      );
      await finishWelcome(app);

      // no pack for it: the Spanish Town, and nothing written
      expect(activePackCode(tester), 'es');
      expect(activeServices(tester).progressStores?.currentLanguageCode, 'it');

      await app.chooseLanguage('fr');
      await app.until(
        () =>
            find.byKey(creatorScreenKey).evaluate().isNotEmpty &&
            activePackCode(tester) == 'fr',
        what: 'French Town ready',
      );
      expect(activeServices(tester).progressStores?.currentLanguageCode, 'fr');
      expect(sharedLanguage(app), 'fr');
      expect(app.spaces.kv.read('coqui.town.active_pack'), isNull);

      final persisted = Map<String, String>.from(app.spaces.kv.values);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // Reload /town -> the same language, from the one record of it.
      final reloaded = TestApp(tester);
      await reloaded.open(parts: false, initialStorage: persisted);
      await reloaded.until(
        () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
        what: 'Reloaded TownHostScreen ready',
      );
      expect(activePackCode(tester), 'fr');
      expect(activeServices(tester).progressStores?.currentLanguageCode, 'fr');
      expect(find.byKey(const ValueKey('welcome-step-0')), findsNothing);
    },
  );

  testWidgets('Town boots cleanly even when platform.call throws', (
    tester,
  ) async {
    final app = TestApp(tester)
      ..callFactory = (_) =>
          Future.error(StateError('CallSession unavailable'));
    await openTown(app);

    expect(activePackCode(tester), 'es');
    expect(find.byKey(creatorScreenKey), findsOneWidget);
    expect(activeServices(tester).call.available, isFalse);
    expect(tester.takeException(), isNull);
  });
}
