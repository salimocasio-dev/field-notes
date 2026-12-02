import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FakeTownPack', () {
    test('defaults to coherent 2-room Home + El colmado Spanish fixture', () {
      final pack = FakeTownPack();
      expect(pack, isA<TownPack>());
      expect(pack.language, Language.spanish);

      expect(pack.layout.nodes.map((n) => n.id), ['node_home', 'node_colmado']);
      expect(pack.layout.streets.map((s) => s.id), ['street_principal']);
      expect(pack.layout.buildings.map((b) => b.id), ['home', 'colmado']);
      expect(pack.layout.buildingById('home')!.entryRoomId, 'home_room');
      expect(
        pack.layout.buildingById('colmado')!.entryRoomId,
        'colmado_interior',
      );

      expect(pack.rooms.keys, ['home_room', 'colmado_interior']);
      expect(pack.items.keys, [
        'pan',
        'agua',
        'pollo',
        'bollo',
        'cafe',
        'sopa',
        'cama',
        'mesa',
        'lampara',
        'cuenta',
      ]);
      expect(pack.items, hasLength(10));

      for (final room in pack.rooms.values) {
        expect(room.sizeW, 216);
        expect(room.sizeH, 384);
        expect(room.level, CefrLevel.a1);
        for (final area in room.touchAreas) {
          expect(area.itemId, isNotNull);
          expect(pack.items.containsKey(area.itemId), isTrue);
        }
        for (final sign in room.signAnchors) {
          expect(pack.signs.containsKey(sign.textKey), isTrue);
        }
      }

      expect(pack.npcs.keys, ['don_rafa']);
      final rafa = pack.npcs['don_rafa']!;
      expect(rafa.name, 'Don Rafa');
      expect(rafa.homeBuildingId, 'colmado');
      expect(rafa.appearance, FakeTownPack.defaultClerkAppearance);

      expect(pack.dialogueRules, hasLength(3));
      final dueSlotRules = pack.dialogueRules
          .where((r) => r.dueWordSlot != null)
          .toList();
      expect(dueSlotRules, hasLength(1));
      expect(dueSlotRules.single.dueWordSlot, 'item');

      expect(pack.countWords.keys, [1, 2, 3, 4, 5]);
      expect(pack.countWords[1], {'m': 'un', 'f': 'una', 'default': 'uno'});
      expect(pack.digitWords, {
        '1': 'uno',
        '2': 'dos',
        '3': 'tres',
        '4': 'cuatro',
        '5': 'cinco',
      });
      expect(pack.signs, {'sign_home': 'Casa', 'sign_colmado': 'El colmado'});
    });

    test('freezes all exposed collections', () {
      final pack = FakeTownPack();
      expect(
        () => pack.items['extra'] = pack.items['pan']!,
        throwsUnsupportedError,
      );
      expect(
        () => pack.rooms['extra'] = pack.rooms['home_room']!,
        throwsUnsupportedError,
      );
      expect(
        () => pack.npcs['extra'] = pack.npcs['don_rafa']!,
        throwsUnsupportedError,
      );
      expect(
        () => pack.dialogueRules.add(pack.dialogueRules.first),
        throwsUnsupportedError,
      );
      expect(
        () => pack.countWords[6] = const {'default': 'seis'},
        throwsUnsupportedError,
      );
      expect(
        () => pack.countWords[1]!['default'] = 'changed',
        throwsUnsupportedError,
      );
      expect(() => pack.digitWords['6'] = 'seis', throwsUnsupportedError);
      expect(() => pack.signs['other'] = 'Other', throwsUnsupportedError);
    });

    test('supports custom constructor overrides', () {
      final customItem = TownItem(
        id: 'jugo',
        lemma: 'jugo',
        kind: ItemKind.word,
        level: CefrLevel.a1,
      );
      final pack = FakeTownPack(
        items: {'jugo': customItem},
        npcs: const {},
        dialogueRules: const [],
        countWords: {
          1: {'default': 'one'},
        },
        digitWords: {'1': 'one'},
        signs: {'sign_custom': 'Custom'},
      );
      expect(pack.items, {'jugo': customItem});
      expect(pack.npcs, isEmpty);
      expect(pack.dialogueRules, isEmpty);
      expect(pack.countWords[1], {'default': 'one'});
      expect(() => pack.countWords[1]!['x'] = 'y', throwsUnsupportedError);
      expect(pack.digitWords, {'1': 'one'});
      expect(pack.signs, {'sign_custom': 'Custom'});
      expect(pack.rooms, hasLength(2));
    });
  });

  group('FakeTownEngine', () {
    test('provides default initial state and conforms to TownEngine', () {
      final engine = FakeTownEngine();
      addTearDown(engine.dispose);

      expect(engine, isA<TownEngine>());
      expect(engine.state.currentBuildingId, 'home');
      expect(engine.state.currentRoomId, 'home_room');
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(engine.state.townDay, 1);
      expect(engine.state.money, 20);
      expect(engine.state.appearance, FakeTownPack.defaultPlayerAppearance);
      expect(engine.state.unlockedBuildingIds, {'home', 'colmado'});
      expect(engine.commands, isEmpty);
      expect(engine.loadedSaves, isEmpty);
      expect(engine.exportCount, 0);
    });

    test('records commands, advances scripted snapshots/events, and notifies multiple listeners', () async {
      final s1 = TownSnapshot(
        currentBuildingId: 'colmado',
        currentRoomId: 'colmado_interior',
        timeBlock: TownTimeBlock.midday,
        townDay: 1,
        money: 20,
        appearance: FakeTownPack.defaultPlayerAppearance,
      );
      final s2 = TownSnapshot(
        currentBuildingId: 'colmado',
        currentRoomId: 'colmado_interior',
        timeBlock: TownTimeBlock.afternoon,
        townDay: 1,
        money: 15,
        appearance: FakeTownPack.defaultPlayerAppearance,
      );
      final s3 = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        timeBlock: TownTimeBlock.evening,
        townDay: 1,
        money: 15,
        appearance: FakeTownPack.defaultPlayerAppearance,
      );

      final engine = FakeTownEngine(
        scriptedSnapshots: [s1],
        scriptedEvents: const [
          TownTravelledEvent(
            fromBuildingId: 'home',
            toBuildingId: 'colmado',
            roomId: 'colmado_interior',
            routeStreetIds: ['street_principal'],
          ),
        ],
      );
      addTearDown(engine.dispose);

      final seenA = <TownSnapshot>[];
      final seenB = <TownSnapshot>[];
      final subA = engine.changes.listen(seenA.add);
      final subB = engine.changes.listen(seenB.add);
      addTearDown(() async {
        await subA.cancel();
        await subB.cancel();
      });

      engine.enqueueSnapshot(s2);
      engine.enqueueSnapshots([s3]);
      engine.enqueueEvent(
        const TownInventoryChangedEvent(
          itemId: 'pan',
          money: 15,
          placed: false,
        ),
      );
      engine.enqueueEvents(const [TownNoOpEvent(reason: 'queued')]);

      const c1 = TravelTo('colmado', roomId: 'colmado_interior');
      const c2 = BuyItem('pan');
      const c3 = TravelTo('home');
      const c4 = RepeatPrompt();

      expect(
        engine.dispatch(c1),
        const TownTravelledEvent(
          fromBuildingId: 'home',
          toBuildingId: 'colmado',
          roomId: 'colmado_interior',
          routeStreetIds: ['street_principal'],
        ),
      );
      expect(engine.state, s1);

      expect(
        engine.dispatch(c2),
        const TownInventoryChangedEvent(
          itemId: 'pan',
          money: 15,
          placed: false,
        ),
      );
      expect(engine.state, s2);

      expect(engine.dispatch(c3), const TownNoOpEvent(reason: 'queued'));
      expect(engine.state, s3);

      expect(engine.dispatch(c4), const TownNoOpEvent(reason: 'fake'));
      expect(engine.commands, [c1, c2, c3, c4]);

      await Future<void>.delayed(Duration.zero);
      expect(seenA, [s1, s2, s3]);
      expect(seenB, [s1, s2, s3]);
    });

    test('supports onDispatch hook and direct emitSnapshot', () async {
      final seen = <TownSnapshot>[];
      final engine = FakeTownEngine(
        onDispatch: (cmd, eng) {
          if (cmd is TapPerson) {
            return TownDialogueEvent(
              speakerId: cmd.npcId,
              text: '¡Buenos días!',
            );
          }
          return const TownNoOpEvent(reason: 'hook');
        },
      );
      addTearDown(engine.dispose);
      final sub = engine.changes.listen(seen.add);
      addTearDown(sub.cancel);

      expect(
        engine.dispatch(const TapPerson('don_rafa')),
        const TownDialogueEvent(speakerId: 'don_rafa', text: '¡Buenos días!'),
      );
      expect(
        engine.dispatch(const WalkAway()),
        const TownNoOpEvent(reason: 'hook'),
      );

      final direct = TownSnapshot(
        currentBuildingId: 'colmado',
        currentRoomId: 'colmado_interior',
        timeBlock: TownTimeBlock.night,
        townDay: 2,
        money: 50,
        appearance: FakeTownPack.defaultClerkAppearance,
      );
      engine.emitSnapshot(direct);
      expect(engine.state, direct);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [direct]);
    });

    test(
      'supports initialSave, loadSave, exportSave round-trip, and safe dispose',
      () async {
        final seeded = TownSave(
          townDay: 4,
          timeBlock: TownTimeBlock.afternoon,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
          money: 35,
          slumpLevel: 2,
          ownedHomeItems: const ['mesa'],
          activePlans: const [
            TownPlan(
              id: 'plan_1',
              wordId: 'pan',
              buildingId: 'colmado',
              townDay: 4,
              timeBlock: TownTimeBlock.evening,
            ),
          ],
          appearance: FakeTownPack.defaultClerkAppearance,
          dialogueCooldowns: const {'colmado_greet': 2},
          worldFlags: const {'colmado_open': true},
          normalDailyNeedTarget: 4,
          lastRealDayUtc: '2026-11-20',
        );

        final engine = FakeTownEngine(initialSave: seeded);
        expect(engine.state.townDay, 4);
        expect(engine.state.timeBlock, TownTimeBlock.afternoon);
        expect(engine.state.currentBuildingId, 'colmado');
        expect(engine.state.currentRoomId, 'colmado_interior');
        expect(engine.state.money, 35);
        expect(engine.state.slumpTier, SlumpTier.heavy);
        expect(engine.state.ownedHomeItems, ['mesa']);
        expect(engine.state.activePlans, seeded.activePlans);
        expect(engine.state.appearance, FakeTownPack.defaultClerkAppearance);
        expect(engine.exportSave(), seeded);
        expect(engine.exportCount, 1);

        final updatedSave = TownSave(
          townDay: 5,
          timeBlock: TownTimeBlock.night,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 12,
          slumpLevel: 5,
          ownedHomeItems: const ['mesa', 'lampara'],
          activePlans: const [],
          appearance: FakeTownPack.defaultPlayerAppearance,
          dialogueCooldowns: const {'colmado_ask_item': 1},
          worldFlags: const {'home_lamp_on': true},
          normalDailyNeedTarget: 5,
          lastRealDayUtc: '2026-11-21',
        );

        final emitted = <TownSnapshot>[];
        final sub = engine.changes.listen(emitted.add);
        addTearDown(sub.cancel);

        engine.loadSave(updatedSave);
        expect(engine.loadedSaves, [updatedSave]);
        expect(engine.state.slumpTier, SlumpTier.passedOut);
        expect(engine.state.unlockedBuildingIds, {'home', 'colmado'});
        expect(engine.exportSave(), updatedSave);
        expect(engine.exportCount, 2);

        // When slumpTier changes independently of the last loaded slumpLevel,
        // exportSave recomputes slumpLevel from the current SlumpTier.
        engine.emitSnapshot(
          TownSnapshot(
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 6,
            slumpTier: SlumpTier.mild,
            money: 12,
            appearance: FakeTownPack.defaultPlayerAppearance,
          ),
        );
        expect(engine.exportSave().slumpLevel, 1);
        expect(engine.exportCount, 3);

        await Future<void>.delayed(Duration.zero);
        expect(emitted, hasLength(2));

        engine.dispose();
        engine.dispose();
        engine.emitSnapshot(FakeTownEngine.defaultSnapshot());
      },
    );
  });

  group('FakeTownStorage', () {
    test(
      'returns null when empty, persists round-trip, and tracks calls',
      () async {
        final store = FakeKeyValueStore();
        final storage = FakeTownStorage(store: store);

        expect(storage.key, FakeTownStorage.defaultKey);
        expect(storage.rawJson, isNull);
        expect(storage.load(), isNull);
        expect(storage.loads, 1);

        final save = TownSave(
          townDay: 3,
          timeBlock: TownTimeBlock.evening,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 42,
          slumpLevel: 1,
          ownedHomeItems: const ['cama'],
          activePlans: const [
            TownPlan(
              id: 'p1',
              wordId: 'agua',
              buildingId: 'colmado',
              townDay: 4,
              timeBlock: TownTimeBlock.morning,
            ),
          ],
          appearance: FakeTownPack.defaultPlayerAppearance,
          dialogueCooldowns: const {'colmado_greet': 1},
          worldFlags: const {'home_lamp_on': false},
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-11-19',
        );

        await storage.save(save);
        expect(storage.saved, [save]);
        expect(storage.rawJson, isNotNull);
        expect(store.read(FakeTownStorage.defaultKey), storage.rawJson);

        final loaded = storage.load();
        expect(loaded, save);
        expect(storage.loads, 2);

        await storage.clear();
        expect(storage.clears, 1);
        expect(storage.rawJson, isNull);
        expect(storage.load(), isNull);
        expect(storage.loads, 3);
      },
    );

    test('supports initialSave seeding and custom key', () {
      final initial = TownSave(
        townDay: 2,
        timeBlock: TownTimeBlock.midday,
        currentBuildingId: 'colmado',
        money: 10,
        slumpLevel: 0,
        appearance: FakeTownPack.defaultPlayerAppearance,
        normalDailyNeedTarget: 3,
        lastRealDayUtc: '2026-11-19',
      );

      final storage = FakeTownStorage(key: 'custom_town', initialSave: initial);
      expect(storage.key, 'custom_town');
      expect(storage.rawJson, isNotNull);
      expect(storage.load(), initial);
      expect(storage.loads, 1);
      expect(storage.saved, isEmpty);
    });
  });
}
