import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/src/platform.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/wording.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

class _ToggleKeyValueStore implements KeyValueStore {
  _ToggleKeyValueStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;
  bool dropWrites = false;
  bool throwOnWrite = false;
  Completer<void>? writeGate;
  int writeCalls = 0;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async {
    writeCalls++;
    final gate = writeGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (throwOnWrite) {
      throw StateError('simulated storage write failure');
    }
    if (dropWrites) {
      return;
    }
    values[key] = value;
  }
}

class _ToggleSpaceWrapper implements KeyValueStore {
  _ToggleSpaceWrapper(this._inner, {required this.shouldDrop});

  final KeyValueStore _inner;
  final bool Function() shouldDrop;

  @override
  String? read(String key) => _inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    if (shouldDrop()) return;
    await _inner.write(key, value);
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

TownSave _makeCreatedSave({
  String buildingId = 'family_house',
  String? roomId,
  Map<String, Object?> extraWorldFlags = const {},
}) => TownSave(
  townDay: 1,
  timeBlock: TownTimeBlock.morning,
  currentBuildingId: buildingId,
  currentRoomId:
      roomId ??
      (buildingId == 'family_house' ? 'family_living' : 'grocery_aisles'),
  money: 20,
  slumpLevel: 0,
  appearance: CharacterAppearance(
    bodyId: 'kid_default',
    skinToneId: 'tone_2',
    hairId: 'hair_1',
    hairColorId: 'black',
    accentColorId: 'coral',
  ),
  worldFlags: {
    'characterCreated': true,
    'lifeStage': 'a1_kid',
    'movedOut': false,
    ...extraWorldFlags,
  },
  normalDailyNeedTarget: 3,
  lastRealDayUtc: '2026-11-19',
);

Map<String, String> _welcomeDoneStorage({String? townSave}) => {
  PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': 'es'}),
  PalabrasStore.storageKeyFor('es'): jsonEncode({
    'palabras': <String, Object?>{},
    'dias': <String, Object?>{},
    'cuentos': <String, Object?>{},
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
    'minutos': 0,
    'v': 1,
  }),
  'coqui.${townPackStorageSpace('es')}.town_save': ?townSave,
};

void main() {
  setUpAll(_loadNocheFonts);

  late LoadedTownPack esPack;

  setUpAll(() async {
    esPack = await TownPackLoader(
      (path) async => File('$repoRoot/content/town/$path').readAsStringSync(),
    ).load('es');
  });

  AppTownEngine makeEngine(_ToggleKeyValueStore store) {
    final clock = FakeClock(seedNow);
    final progress = ProgressStores(
      FakeKeyValueStore(),
      clock,
    ).forLanguage(Language.spanish);
    for (final item in esPack.items.values) {
      if (item.level == CefrLevel.a1) {
        progress.markMet(item.progressKey);
      }
    }
    return AppTownEngine(
      pack: esPack,
      progress: progress,
      clock: clock,
      rng: Mulberry32(1),
      townStore: store,
    );
  }

  group('AppTownEngine save resilience', () {
    test('healthy save persists town_save, keeps saveFailed false, and writes no unreadable backup', () async {
      final store = _ToggleKeyValueStore({
        AppTownEngine.saveKey: jsonEncode(_makeCreatedSave().toJson()),
      });
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      expect(engine.saveFailed.value, isFalse);
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      expect(store.read(AppTownEngine.unreadableSaveKey), isNull);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentBuildingId, 'grocery_store');
    });

    test('silent drop writes set saveFailed true, keep retrying, and clear when writes stick again', () async {
      final initialRaw = jsonEncode(_makeCreatedSave().toJson());
      final store = _ToggleKeyValueStore({AppTownEngine.saveKey: initialRaw});
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      final transitions = <bool>[];
      engine.saveFailed.addListener(() {
        transitions.add(engine.saveFailed.value);
      });

      store.dropWrites = true;
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isTrue);
      expect(transitions, [true]);
      expect(store.read(AppTownEngine.saveKey), initialRaw);
      expect(engine.state.currentBuildingId, 'grocery_store');

      engine.dispatch(const TravelTo('family_house'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isTrue);
      expect(transitions, [true]);
      expect(store.read(AppTownEngine.saveKey), initialRaw);

      store.dropWrites = false;
      engine.dispatch(const SleepAtHome());
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      expect(transitions, [true, false]);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.townDay, 2);
      expect(persisted.currentBuildingId, 'family_house');
    });

    test('throwing writes set saveFailed true without uncaught error and clear on next good write', () async {
      final store = _ToggleKeyValueStore({
        AppTownEngine.saveKey: jsonEncode(_makeCreatedSave().toJson()),
      });
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      store.throwOnWrite = true;
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isTrue);

      store.throwOnWrite = false;
      engine.dispatch(const TravelTo('family_house'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentBuildingId, 'family_house');
    });

    test('broken town_save is backed up untouched to town_save_unreadable before new saves are written', () async {
      const brokenRaw = '  {not valid json  ';
      final store = _ToggleKeyValueStore({AppTownEngine.saveKey: brokenRaw});
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      await engine.flushWrites();
      expect(store.read(AppTownEngine.unreadableSaveKey), brokenRaw);

      await engine.writeExternalSave(jsonEncode(_makeCreatedSave().toJson()));
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(store.read(AppTownEngine.unreadableSaveKey), brokenRaw);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentBuildingId, 'grocery_store');
      expect(persisted.worldFlags['characterCreated'], isTrue);
    });

    test('earlier town_save_unreadable copy is never replaced when a second broken save is seen', () async {
      const firstBroken = '  {first broken save  ';
      const secondBroken = '  {second broken save  ';
      final store = _ToggleKeyValueStore({AppTownEngine.saveKey: firstBroken});
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      await engine.flushWrites();
      expect(store.read(AppTownEngine.unreadableSaveKey), firstBroken);

      store.values[AppTownEngine.saveKey] = secondBroken;
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(store.read(AppTownEngine.unreadableSaveKey), firstBroken);
    });

    test(
      'empty or missing town_save does not populate town_save_unreadable',
      () async {
        final missingStore = _ToggleKeyValueStore();
        final missingEngine = makeEngine(missingStore);
        await missingEngine.flushWrites();
        expect(missingStore.read(AppTownEngine.unreadableSaveKey), isNull);
        await missingEngine.writeExternalSave(
          jsonEncode(_makeCreatedSave().toJson()),
        );
        await missingEngine.flushWrites();
        expect(missingStore.read(AppTownEngine.unreadableSaveKey), isNull);
        await missingEngine.dispose();

        final emptyStore = _ToggleKeyValueStore({AppTownEngine.saveKey: ''});
        final emptyEngine = makeEngine(emptyStore);
        await emptyEngine.flushWrites();
        expect(emptyStore.read(AppTownEngine.unreadableSaveKey), isNull);
        await emptyEngine.writeExternalSave(
          jsonEncode(_makeCreatedSave().toJson()),
        );
        await emptyEngine.flushWrites();
        expect(emptyStore.read(AppTownEngine.unreadableSaveKey), isNull);
        await emptyEngine.dispose();
      },
    );

    test('failed writeExternalSave on an empty no-op store marks saveFailed and subsequent dispatch recovers when writes resume', () async {
      final store = _ToggleKeyValueStore()..dropWrites = true;
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      expect(engine.characterCreated, isFalse);

      await engine.writeExternalSave(jsonEncode(_makeCreatedSave().toJson()));
      expect(engine.saveFailed.value, isTrue);
      expect(engine.characterCreated, isTrue);
      expect(store.read(AppTownEngine.saveKey), isNull);

      store.dropWrites = false;
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.worldFlags['characterCreated'], isTrue);
      expect(persisted.currentBuildingId, 'grocery_store');
    });

    test('throwing writeExternalSave rethrows and marks saveFailed until a later write succeeds', () async {
      final store = _ToggleKeyValueStore()..throwOnWrite = true;
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      await expectLater(
        engine.writeExternalSave(jsonEncode(_makeCreatedSave().toJson())),
        throwsStateError,
      );
      expect(engine.saveFailed.value, isTrue);

      store.throwOnWrite = false;
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentBuildingId, 'grocery_store');
    });

    test('async delayed store preserves pending external world flags across synchronous dispatch(TravelTo)', () async {
      final initialSave = _makeCreatedSave(roomId: 'family_house_front');
      final store = _ToggleKeyValueStore({
        AppTownEngine.saveKey: jsonEncode(initialSave.toJson()),
      });
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      final gate = Completer<void>();
      store.writeGate = gate;

      final updatedJson = jsonEncode(
        _makeCreatedSave(
          roomId: 'family_house_front',
          extraWorldFlags: const {'enteredLiving': true},
        ).toJson(),
      );

      unawaited(engine.writeExternalSave(updatedJson));
      engine.dispatch(
        const TravelTo('family_house', roomId: 'family_house_living'),
      );

      gate.complete();
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentRoomId, 'family_house_living');
      expect(persisted.worldFlags['enteredLiving'], isTrue);
    });

    test('async delayed store preserves unreadable backup, external flags, and TravelTo room when town_save was unreadable', () async {
      const brokenRaw = '  {corrupt town save :::  ';
      final gate = Completer<void>();
      final store = _ToggleKeyValueStore({AppTownEngine.saveKey: brokenRaw})
        ..writeGate = gate;
      final engine = makeEngine(store);
      addTearDown(engine.dispose);

      final updatedJson = jsonEncode(
        _makeCreatedSave(
          roomId: 'family_house_front',
          extraWorldFlags: const {'enteredLiving': true},
        ).toJson(),
      );

      unawaited(engine.writeExternalSave(updatedJson));
      engine.dispatch(
        const TravelTo('family_house', roomId: 'family_house_living'),
      );

      gate.complete();
      await engine.flushWrites();

      expect(engine.saveFailed.value, isFalse);
      expect(store.read(AppTownEngine.unreadableSaveKey), brokenRaw);
      final persisted = TownSave.fromJson(
        jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
      );
      expect(persisted.currentRoomId, 'family_house_living');
      expect(persisted.worldFlags['enteredLiving'], isTrue);
    });
  });

  group('TownHostScreen save resilience', () {
    const creatorScreenKey = ValueKey<String>('town_character_creator_screen');
    const creatorConfirmKey = ValueKey<String>(
      'town_character_creator_confirm',
    );
    const homeEntryScreenKey = ValueKey<String>('town_home_entry_screen');
    const roomMapButtonKey = ValueKey<String>('town_room_map_button');
    const townMapScreenKey = ValueKey<String>('town_map_screen');

    testWidgets(
      'drop-writes store shows saveFailedBanner over room and map, then hides it once writes succeed',
      (tester) async {
        final app = TestApp(tester);
        var dropTownWrites = false;
        app.openStorage = () async => AppStorage(
          progress: app.spaces.storage.progress,
          space: (name) {
            final inner = app.spaces.storage.space(name);
            if (name == townPackStorageSpace('es')) {
              return _ToggleSpaceWrapper(
                inner,
                shouldDrop: () => dropTownWrites,
              );
            }
            return inner;
          },
        );

        await app.open(
          parts: false,
          initialStorage: _welcomeDoneStorage(
            townSave: jsonEncode(_makeCreatedSave().toJson()),
          ),
        );
        await app.until(
          () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
          what: 'TownHostScreen ready',
        );
        await app.until(
          () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
          what: 'Town room entry',
        );
        await app.settle(rounds: 5);

        expect(find.byKey(TownHostKeys.saveFailedBanner), findsNothing);
        expect(find.text(townSaveFailedLine), findsNothing);

        final services = TownHostScreen.debugServicesOf(
          tester.element(find.byKey(TownHostKeys.screen)),
        )!;
        final engine = services.townEngine! as AppTownEngine;

        dropTownWrites = true;
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_bedroom'),
        );
        await tester.runAsync(() => engine.flushWrites());
        await app.settle(rounds: 5);

        expect(engine.saveFailed.value, isTrue);
        expect(find.byKey(TownHostKeys.saveFailedBanner), findsOneWidget);
        expect(find.text(townSaveFailedLine), findsOneWidget);

        // Switch to the Town map (inRoom == false) and verify the banner
        // stays visible there too.
        await tester.ensureVisible(find.byKey(roomMapButtonKey));
        await tester.pump();
        await app.tap(find.byKey(roomMapButtonKey));
        await app.until(
          () => find.byKey(townMapScreenKey).evaluate().isNotEmpty,
          what: 'TownMapScreen',
        );
        await tester.runAsync(() => engine.flushWrites());
        await app.settle(rounds: 5);

        expect(find.byKey(TownHostKeys.saveFailedBanner), findsOneWidget);
        expect(find.text(townSaveFailedLine), findsOneWidget);

        dropTownWrites = false;
        engine.dispatch(const SleepAtHome());
        await tester.runAsync(() => engine.flushWrites());
        await app.settle(rounds: 5);

        expect(engine.saveFailed.value, isFalse);
        expect(find.byKey(TownHostKeys.saveFailedBanner), findsNothing);
        expect(find.text(townSaveFailedLine), findsNothing);
      },
    );

    testWidgets(
      'broken town_save is preserved in town_save_unreadable while learner creates character and saves new Town',
      (tester) async {
        const brokenRaw = '  {corrupt town json :::  ';
        final townSpace = townPackStorageSpace('es');
        final saveStorageKey = 'coqui.$townSpace.${AppTownEngine.saveKey}';
        final backupStorageKey =
            'coqui.$townSpace.${AppTownEngine.unreadableSaveKey}';

        final app = TestApp(tester);
        await app.open(
          parts: false,
          initialStorage: _welcomeDoneStorage(townSave: brokenRaw),
        );
        await app.until(
          () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
          what: 'TownHostScreen ready',
        );
        await app.until(
          () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
          what: 'character creator after broken save',
        );

        final services = TownHostScreen.debugServicesOf(
          tester.element(find.byKey(TownHostKeys.screen)),
        )!;
        final engine = services.townEngine! as AppTownEngine;
        await tester.runAsync(() => engine.flushWrites());
        await app.settle(rounds: 5);

        expect(app.spaces.kv.read(backupStorageKey), brokenRaw);

        await tester.ensureVisible(find.byKey(creatorConfirmKey));
        await tester.pump();
        await app.tap(find.byKey(creatorConfirmKey));
        await app.until(
          () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
          what: 'room after character creation',
        );

        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_bedroom'),
        );
        await tester.runAsync(() => engine.flushWrites());
        await app.settle(rounds: 5);

        expect(app.spaces.kv.read(backupStorageKey), brokenRaw);
        final savedRaw = app.spaces.kv.read(saveStorageKey);
        expect(savedRaw, isNotNull);
        final saved = TownSave.fromJson(
          jsonDecode(savedRaw!) as Map<String, dynamic>,
        );
        expect(saved.worldFlags['characterCreated'], isTrue);
        expect(saved.currentBuildingId, 'family_house');
        expect(saved.currentRoomId, 'family_house_bedroom');
      },
    );
  });
}
