import 'dart:convert';

import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_migration.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_replay_persistence.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../town_shots_support.dart';

void main() {
  test(
    'all 91 V3 step names migrate to valid V4.1 steps and coherent baselines',
    () {
      expect(FamilyHouseMigration.v3StepMap.length, 91);

      final preQ13EatTargets = {
        FamilyHouseStep.q13GoBath,
        FamilyHouseStep.q13WashHands,
        FamilyHouseStep.q13NeedHungry,
      };

      for (final entry in FamilyHouseMigration.v3StepMap.entries) {
        final migrated = FamilyHouseState()
          ..restoreFrom({'step': entry.key, 'quest': entry.value.questNumber});

        expect(migrated.scriptVersion, FamilyHouseState.currentScriptVersion);
        expect(migrated.step, entry.value, reason: 'V3 ${entry.key}');
        expect(
          migrated.quest,
          entry.value.questNumber,
          reason: 'V3 ${entry.key}',
        );
        expect(
          migrated.heldItemId,
          isNull,
          reason: 'V3 ${entry.key} clears held',
        );

        if (preQ13EatTargets.contains(entry.value)) {
          expect(migrated.kitchenGuineo, 'offered', reason: entry.key);
          expect(migrated.guineoBunch, 1, reason: entry.key);
          expect(migrated.abuelaHeldItemId, 'item_banana', reason: entry.key);
        } else if (entry.value == FamilyHouseStep.q13TakeEat ||
            entry.value.questNumber >= 14) {
          expect(migrated.kitchenGuineo, 'eaten', reason: entry.key);
          expect(migrated.guineoBunch, 0, reason: entry.key);
          expect(migrated.abuelaHeldItemId, isNull, reason: entry.key);
        }

        if (entry.value == FamilyHouseStep.q15Done) {
          expect(migrated.firstHouseVisitDone, isTrue, reason: entry.key);
          expect(migrated.bedroomBed, 'made', reason: entry.key);
        }

        // JSON round trip after migration produces identical V4.1 state.
        final jsonText = jsonEncode(migrated.toJson());
        final reloaded = FamilyHouseState()
          ..restoreFrom(jsonDecode(jsonText) as Map<String, Object?>);
        expect(reloaded.toJson(), migrated.toJson());
      }
    },
  );

  test('ordinary V4.1 reload preserves heldItemId and Q13.4 held recovery resets to Abuela', () {
    // 1) Q03.2 water held survives V4.1 reload.
    final q03 = FamilyHouseState()
      ..step = FamilyHouseStep.q3GiveAbuela1
      ..quest = 3
      ..porchTableWater = 'hidden';
    q03.setHeld(itemId: 'item_water', propId: 'item_water', liquidId: 'water');
    final q03Reloaded = FamilyHouseState()
      ..restoreFrom(
        jsonDecode(jsonEncode(q03.toJson())) as Map<String, Object?>,
      );
    expect(q03Reloaded.heldItemId, 'item_water');
    expect(q03Reloaded.heldLiquidId, 'water');
    expect(q03Reloaded.porchTableWater, 'hidden');

    // 2) Q06.3 drink water held survives V4.1 reload.
    final q06 = FamilyHouseState()
      ..step = FamilyHouseStep.q6DrinkWater
      ..quest = 6
      ..porchTableWater = 'hidden';
    q06.setHeld(
      itemId: 'item_water',
      propId: 'item_water',
      liquidId: 'water',
      canDrink: true,
    );
    final q06Reloaded = FamilyHouseState()
      ..restoreFrom(
        jsonDecode(jsonEncode(q06.toJson())) as Map<String, Object?>,
      );
    expect(q06Reloaded.heldItemId, 'item_water');
    expect(q06Reloaded.heldCanDrink, isTrue);

    // 3) Q09.5 guineo held survives V4.1 reload.
    final q09 = FamilyHouseState()
      ..step = FamilyHouseStep.q9EatGuineo
      ..quest = 9
      ..kitchenGuineo = 'held'
      ..guineoBunch = 3;
    q09.setHeld(itemId: 'item_banana', propId: 'item_banana', canDrink: true);
    final q09Reloaded = FamilyHouseState()
      ..restoreFrom(
        jsonDecode(jsonEncode(q09.toJson())) as Map<String, Object?>,
      );
    expect(q09Reloaded.heldItemId, 'item_banana');
    expect(q09Reloaded.kitchenGuineo, 'held');
    expect(q09Reloaded.guineoBunch, 3);

    // 4) Interrupted Q13.4 handoff recovery (`q13TakeEat` + `held`) loads into Abuela's hand.
    final q13Interrupted = FamilyHouseState()
      ..step = FamilyHouseStep.q13TakeEat
      ..quest = 13
      ..kitchenGuineo = 'held'
      ..guineoBunch = 0;
    q13Interrupted.setHeld(
      itemId: 'item_banana',
      propId: 'item_banana',
      canDrink: true,
    );
    final q13Recovered = FamilyHouseState()
      ..restoreFrom(
        jsonDecode(jsonEncode(q13Interrupted.toJson())) as Map<String, Object?>,
      );
    expect(q13Recovered.kitchenGuineo, 'offered');
    expect(q13Recovered.heldItemId, isNull);
    expect(q13Recovered.abuelaHeldItemId, 'item_banana');
    expect(q13Recovered.guineoBunch, 0);
  });

  test('fromExternalSave applies external quest numbers 0..16 cleanly', () {
    for (var q = 0; q <= 16; q++) {
      final ext = FamilyHouseState()
        ..restoreFrom({'fromExternalSave': true, 'quest': q});
      expect(ext.scriptVersion, FamilyHouseState.currentScriptVersion);
      if (q >= 16) {
        expect(ext.step, FamilyHouseStep.q15Done);
        expect(ext.quest, 15);
        expect(ext.firstHouseVisitDone, isTrue);
        expect(ext.bedroomBed, 'made');
      } else {
        expect(ext.quest, q);
      }
    }
  });

  test('V3 migration sets pendingMigrationRoomId and redirects cold start from living room', () {
    final pack = TownShotContent.load('es').pack;
    final migrated = FamilyHouseState()
      ..restoreFrom({'step': 'q3_abuela_wait', 'quest': 3});
    expect(migrated.pendingMigrationRoomId, FamilyHouseBeats.frontRoomId);

    final save = HouseLoopSave(scriptState: migrated.toJson());
    expect(
      RoomReplayPersistence.pendingReplayRedirectRoomId({
        HouseLoopSave.worldFlagKey: save.toJson(),
      }, currentRoomId: FamilyHouseBeats.livingRoomId),
      FamilyHouseBeats.frontRoomId,
    );

    final livingScript = FamilyHouseScript(
      roomId: FamilyHouseBeats.livingRoomId,
      pack: pack,
    )..restore(migrated.toJson());
    String? enteredDoor;
    RoomScriptHost(
      script: livingScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(1)),
      worldFlags: const {},
      progress: FakeProgressStore(),
      clock: FakeClock(),
      townDayOf: () => 1,
      onEnterDoor: (d) => enteredDoor = d,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(enteredDoor, 'door_to_front');

    final frontScript = FamilyHouseScript(
      roomId: FamilyHouseBeats.frontRoomId,
      pack: pack,
    )..restore(livingScript.save());
    RoomScriptHost(
      script: frontScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(1)),
      worldFlags: const {},
      progress: FakeProgressStore(),
      clock: FakeClock(),
      townDayOf: () => 1,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(frontScript.debugState.pendingMigrationRoomId, isNull);
  });
}
