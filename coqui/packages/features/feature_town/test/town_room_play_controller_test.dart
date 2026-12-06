import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_play_test_fixture.dart';

FakeTownPack _makeQuestTestPack() => makeQuestTestPack();

TownRoomPlayController _makeController({
  FakeProgressStore? progress,
  FakeClock? clock,
  Map<String, Object?>? initialWorldFlags,
  void Function(TownSpokenBeat beat)? onSpeak,
  TownRoomPlayScript? script,
}) => makeQuestController(
  progress: progress,
  clock: clock,
  initialWorldFlags: initialWorldFlags,
  onSpeak: onSpeak,
  script: script,
);

void main() {
  group('TownRoomPlayController', () {
    test('covers take, max-1-in-hand, put, surface limits, and fixtures', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // Non-carryable and hidden items cannot be taken.
      expect(
        ctrl.takeThing('heavy_statue').outcome,
        TownPlayActionOutcome.invalidTarget,
      );
      expect(
        ctrl.takeThing('key_item').outcome,
        TownPlayActionOutcome.unavailable,
      );

      // Take water_bottle: firstPickup + tookThing + firstPickupLineKey.
      final takeBottle = ctrl.takeThing('water_bottle');
      expect(takeBottle.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.heldThingId, 'water_bottle');
      expect(
        takeBottle.events.map((e) => e.kind),
        containsAll([
          TownRoomPlayEventKind.firstPickup,
          TownRoomPlayEventKind.tookThing,
        ]),
      );
      expect(takeBottle.spokenBeats.last.lineKey, 'pickup_bottle');

      // Cannot take a second thing while holding one.
      expect(
        ctrl.takeThing('milk_glass').outcome,
        TownPlayActionOutcome.alreadyHoldingItem,
      );

      // Cannot use a fixture while hands are full.
      expect(ctrl.useFixture('chair').outcome, TownPlayActionOutcome.handsFull);

      // Cannot put water_bottle onto small_tray (disallowed item).
      expect(
        ctrl.putHeldOnSurface('small_tray').outcome,
        TownPlayActionOutcome.invalidTarget,
      );
      expect(
        ctrl.putHeldOnSurface('unknown_surface').outcome,
        TownPlayActionOutcome.invalidTarget,
      );

      // Put water_bottle back on counter.
      expect(
        ctrl.putHeldOnSurface('counter').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.heldThingId, isNull);
      expect(ctrl.snapshot.things['water_bottle']?.surfaceId, 'counter');

      // Fill small_tray (capacity 1) with milk_glass, then fail to add juice_glass.
      expect(
        ctrl.takeThing('milk_glass').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(
        ctrl.putHeldOnSurface('small_tray').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(
        ctrl.takeThing('juice_glass').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(
        ctrl.putHeldOnSurface('small_tray').outcome,
        TownPlayActionOutcome.surfaceFull,
      );
      expect(
        ctrl.putHeldOnSurface('table').outcome,
        TownPlayActionOutcome.succeeded,
      );

      // Empty-handed fixture interactions: locked door knocks, chair sits/stands.
      final doorUse = ctrl.useFixture('front_door');
      expect(doorUse.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.fixtures['front_door']?.state, 'knocked');
      expect(doorUse.spokenBeats.last.lineKey, 'verb_fixture');

      expect(ctrl.useFixture('chair').outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.fixtures['chair']?.state, 'occupied');
      expect(ctrl.useFixture('chair').outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.fixtures['chair']?.state, 'vacant');

      // Unlocking a previously knocked door opens it on the first tap.
      ctrl.takeThing('water_bottle');
      ctrl.pourOntoFixture('plant_pot');
      ctrl.putHeldOnSurface('counter');
      expect(ctrl.snapshot.fixtures['front_door']?.locked, isFalse);
      expect(ctrl.snapshot.fixtures['front_door']?.state, 'knocked');
      expect(
        ctrl.useFixture('front_door').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.fixtures['front_door']?.state, 'open');
    });

    test('3-pour bottle depletion, dry pour, bottle splash, and refill', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      expect(
        ctrl.takeThing('water_bottle').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 3);

      // Drinking a non-drinkable pour bottle splashes playfully without wasting pours.
      final splash = ctrl.drinkHeld();
      expect(splash.outcome, TownPlayActionOutcome.splashed);
      expect(splash.events.last.kind, TownRoomPlayEventKind.bottleSplashed);
      expect(splash.spokenBeats.last.lineKey, 'bottle_splash');
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 3);

      // Pour 1: water plant.
      expect(
        ctrl.pourOntoFixture('plant_pot').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 2);
      expect(ctrl.snapshot.fixtures['plant_pot']?.state, 'blooming');
      // Pouring again on blooming plant returns targetAlreadyFull without wasting a pour.
      expect(
        ctrl.pourOntoFixture('plant_pot').outcome,
        TownPlayActionOutcome.targetAlreadyFull,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 2);

      // Pour 2: fill milk_glass with water.
      expect(
        ctrl.pourOntoThing('milk_glass').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 1);
      expect(ctrl.snapshot.things['milk_glass']?.liquidId, 'water');
      // Already full glass does not waste the 3rd pour.
      expect(
        ctrl.pourOntoThing('milk_glass').outcome,
        TownPlayActionOutcome.targetAlreadyFull,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 1);

      // Pour 3: fill juice_glass with water -> bottle reaches 0.
      expect(
        ctrl.pourOntoThing('juice_glass').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 0);

      // Pour 4: bottle is dry.
      final dry = ctrl.pourOntoThing('milk_glass');
      expect(dry.outcome, TownPlayActionOutcome.bottleEmpty);
      expect(
        dry.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.pourDry),
      );

      // Give empty bottle to Abuela -> refills back to 3 and stays in hand.
      final refill = ctrl.giveHeldToNpc('abuela');
      expect(refill.outcome, TownPlayActionOutcome.refilled);
      expect(ctrl.snapshot.heldThingId, 'water_bottle');
      expect(ctrl.snapshot.things['water_bottle']?.poursLeft, 3);
      expect(refill.spokenBeats.last.lineKey, 'abuela_refill');
    });

    test('wrong-drink refusal keeps item in hand and 2-fail triggers Mama help step-in', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // Fill milk_glass with water, pick it up, and give it to Abuela twice.
      ctrl.takeThing('water_bottle');
      ctrl.pourOntoThing('milk_glass');
      ctrl.putHeldOnSurface('counter');
      ctrl.takeThing('milk_glass');

      // Fail 1: Abuela refuses water; glass stays in hand.
      final fail1 = ctrl.giveHeldToNpc('abuela');
      expect(fail1.outcome, TownPlayActionOutcome.refused);
      expect(ctrl.snapshot.heldThingId, 'milk_glass');
      expect(fail1.spokenBeats.last.lineKey, 'abuela_refuse_water');
      expect(ctrl.snapshot.mama.consecutiveFailedAttempts, 1);
      expect(ctrl.activeHighlightTargetId, isNull);

      // Fail 2: Abuela refuses again -> Mamá steps in with help & one-shot highlight!
      final fail2 = ctrl.giveHeldToNpc('abuela');
      expect(fail2.outcome, TownPlayActionOutcome.refused);
      expect(ctrl.snapshot.heldThingId, 'milk_glass');
      expect(
        fail2.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.mamaSteppedInHelp),
      );
      expect(fail2.spokenBeats.map((b) => b.lineKey), contains('help_step_in'));
      expect(ctrl.activeHighlightTargetId, 'water_bottle');
      expect(ctrl.snapshot.mama.consecutiveFailedAttempts, 0);

      // Next player action clears the one-shot highlight.
      ctrl.putHeldOnSurface('table');
      expect(ctrl.activeHighlightTargetId, isNull);

      // Drink empty glass -> glassEmpty.
      ctrl.takeThing('milk_glass');
      // Empty out the water first by drinking it.
      expect(ctrl.drinkHeld().outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.drinkHeld().outcome, TownPlayActionOutcome.glassEmpty);
    });

    test('Mama With-You vs Busy, one-shot hints, trouble catch/restore/discovery, and plain-sight give-up', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // Cosy quest hint highlights next target and clears on next action.
      final hint = ctrl.tapMama(focusedQuestId: 'q_water_plant');
      expect(hint.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.mama.pose, 'kneeling_point');
      expect(ctrl.activeHighlightTargetId, 'water_bottle');
      expect(hint.spokenBeats.last.lineKey, 'hint_bottle');

      // Prank quest hint laughs with zero highlight.
      final prankHint = ctrl.tapMama(focusedQuestId: 'q_cookie_prank');
      expect(ctrl.snapshot.mama.pose, 'laughing');
      expect(ctrl.activeHighlightTargetId, isNull);
      expect(prankHint.spokenBeats.last.lineKey, 'prank_laugh');

      // Trouble while Mamá is With-You: warm catch & restore with zero penalty.
      final caught = ctrl.takeThing('secret_cookie');
      expect(caught.outcome, TownPlayActionOutcome.caughtByMama);
      expect(ctrl.snapshot.heldThingId, isNull);
      expect(ctrl.snapshot.things['secret_cookie']?.surfaceId, 'counter');
      expect(ctrl.snapshot.mama.pose, 'scolding_warm');
      expect(caught.spokenBeats.last.lineKey, 'mama_catch_cookie');

      // Switch Mamá to Busy at stove (backTurned + music note).
      final busy = ctrl.setMamaBusy('stove');
      expect(busy.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.mama.mode, TownMamaMode.busy);
      expect(ctrl.snapshot.mama.busySpotId, 'stove');
      expect(ctrl.snapshot.mama.backTurned, isTrue);
      expect(ctrl.snapshot.mama.showsMusicNote, isTrue);
      expect(busy.spokenBeats.last.lineKey, 'mama_busy_stove');

      // While Mamá's back is turned, sneaking the cookie succeeds silently!
      final snuck = ctrl.takeThing('secret_cookie');
      expect(snuck.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.heldThingId, 'secret_cookie');
      expect(
        snuck.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.troubleMissed),
      );
      expect(snuck.newlyCompletedQuestIds, ['q_cookie_prank']);
      expect(snuck.spokenBeats, isEmpty);
      ctrl.putHeldOnSurface('table');

      // Return Mamá to With-You -> she discovers the trouble and laughs once!
      final back = ctrl.returnMamaToWithYou();
      expect(ctrl.snapshot.mama.mode, TownMamaMode.withYou);
      expect(ctrl.snapshot.mama.showsMusicNote, isFalse);
      expect(ctrl.snapshot.mama.pose, 'laughing');
      expect(
        back.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.mamaDiscoveredTrouble),
      );
      expect(back.spokenBeats.last.lineKey, 'mama_discover_cookie');

      // In-plain-sight prank (maxCatchesBeforeGiveUp: 1): caught once, gives up on 2nd try.
      final firstShutters = ctrl.useFixture('shutters');
      expect(firstShutters.outcome, TownPlayActionOutcome.caughtByMama);
      expect(ctrl.snapshot.fixtures['shutters']?.state, 'closed');

      final secondShutters = ctrl.useFixture('shutters');
      expect(secondShutters.outcome, TownPlayActionOutcome.gaveUpByMama);
      expect(ctrl.snapshot.fixtures['shutters']?.state, 'open');
      expect(ctrl.snapshot.mama.pose, 'laughing');
      expect(
        secondShutters.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.troubleGiveUp),
      );
      expect(secondShutters.spokenBeats.last.lineKey, 'mama_giveup_shutters');
    });

    test('multi-order quest completion, drink cosmetic, provesWords, and gated doorway', () {
      final progress = FakeProgressStore();
      final ctrl = _makeController(progress: progress);
      ctrl.enterRoom();

      // Doorway is initially blocked.
      final blocked = ctrl.tryEnterDoorway('porch_exit');
      expect(blocked.outcome, TownPlayActionOutcome.doorwayBlocked);
      expect(ctrl.isGatedDoorwayUnlocked, isFalse);
      expect(blocked.spokenBeats.last.lineKey, 'door_blocked');

      // Order 1: Serve milk first, then water plant.
      ctrl.takeThing('milk_jug');
      ctrl.pourOntoThing('milk_glass');
      ctrl.putHeldOnSurface('counter');

      ctrl.takeThing('milk_glass');
      final gaveMilk = ctrl.giveHeldToNpc('abuela');
      expect(gaveMilk.outcome, TownPlayActionOutcome.succeeded);
      expect(gaveMilk.newlyCompletedQuestIds, ['q_serve_milk']);
      expect(gaveMilk.newlyRevealedQuestIds, ['q_moustache']);
      expect(ctrl.snapshot.things['key_item']?.visible, isTrue);
      expect(ctrl.isGatedDoorwayUnlocked, isFalse);

      // Give flower to Mamá places it on table.
      ctrl.takeThing('flower_vase');
      final gaveFlower = ctrl.giveHeldToNpc('mama');
      expect(gaveFlower.outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.things['flower_vase']?.surfaceId, 'table');

      // Drink milk from juice_glass -> wait, milk_glass had cosmetic, let's test milk_glass in second run!
      ctrl.takeThing('water_bottle');
      final watered = ctrl.pourOntoFixture('plant_pot');
      expect(watered.newlyCompletedQuestIds, ['q_water_plant']);
      expect(ctrl.snapshot.fixtures['front_door']?.locked, isFalse);
      expect(ctrl.isGatedDoorwayUnlocked, isTrue);
      expect(
        ctrl.tryEnterDoorway('porch_exit').outcome,
        TownPlayActionOutcome.succeeded,
      );

      // Check provesWords recorded in ProgressStore (from thing, fixture, quest, and dialogue rule).
      final pack = _makeQuestTestPack();
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'botella', pack),
        isTrue,
      );
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'planta', pack),
        isTrue,
      );
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'regar', pack),
        isTrue,
      );
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'agua', pack),
        isTrue,
      );

      // Order 2: Water plant first, drink milk for moustache cosmetic, then serve milk.
      final ctrl2 = _makeController();
      ctrl2.enterRoom();
      ctrl2.takeThing('water_bottle');
      expect(ctrl2.pourOntoFixture('plant_pot').newlyCompletedQuestIds, [
        'q_water_plant',
      ]);
      ctrl2.putHeldOnSurface('counter');

      // Drink milk from milk_glass -> activates milk_moustache cosmetic.
      ctrl2.takeThing('milk_jug');
      ctrl2.pourOntoThing('milk_glass');
      ctrl2.putHeldOnSurface('counter');
      ctrl2.takeThing('milk_glass');
      expect(ctrl2.drinkHeld().outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl2.snapshot.activeCosmetics, contains('milk_moustache'));
      ctrl2.putHeldOnSurface('table');

      // Now refill milk_glass and give to Abuela -> completes q_serve_milk,
      // reveals q_moustache, and immediately auto-completes q_moustache!
      ctrl2.takeThing('milk_jug');
      ctrl2.pourOntoThing('milk_glass');
      ctrl2.putHeldOnSurface('counter');
      ctrl2.takeThing('milk_glass');
      final served = ctrl2.giveHeldToNpc('abuela');
      expect(served.newlyCompletedQuestIds, ['q_serve_milk', 'q_moustache']);
      expect(ctrl2.isGatedDoorwayUnlocked, isTrue);
    });

    test('TownSave.worldFlags round-trip & 60s advanceTime silence', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // Unlock front_door and complete q_water_plant, plus drink milk for cosmetic.
      ctrl.takeThing('water_bottle');
      ctrl.pourOntoFixture('plant_pot');
      ctrl.putHeldOnSurface('counter');
      expect(
        ctrl.useFixture('front_door').outcome,
        TownPlayActionOutcome.succeeded,
      );

      ctrl.takeThing('milk_jug');
      ctrl.pourOntoThing('milk_glass');
      ctrl.putHeldOnSurface('counter');
      ctrl.takeThing('milk_glass');
      ctrl.drinkHeld();
      ctrl.putHeldOnSurface('table');

      ctrl.takeThing('milk_jug');
      ctrl.pourOntoThing('milk_glass');
      ctrl.putHeldOnSurface('counter');
      ctrl.takeThing('milk_glass');
      ctrl.giveHeldToNpc('abuela');

      // Advance 60 simulated seconds: zero new speech, zero highlights, no Mamá mode change.
      final speechCountBefore = ctrl.spokenHistory.length;
      final eventsBefore = ctrl.eventsHistory.length;
      ctrl.advanceTime(60 * 1000);
      expect(ctrl.snapshot.elapsedMs, 60000);
      expect(ctrl.spokenHistory.length, speechCountBefore);
      expect(ctrl.eventsHistory.length, eventsBefore);
      expect(ctrl.activeHighlightTargetId, isNull);
      expect(ctrl.snapshot.mama.mode, TownMamaMode.withYou);

      // Encode inside TownSave.worldFlags and round-trip through JSON.
      final save = TownSave(
        townDay: 1,
        timeBlock: TownTimeBlock.morning,
        currentBuildingId: 'home',
        currentRoomId: 'test_kitchen',
        money: 20,
        slumpLevel: 0,
        appearance: FakeTownPack.defaultPlayerAppearance,
        worldFlags: ctrl.writeIntoWorldFlags(const {'other_flag': 1}),
        normalDailyNeedTarget: 3,
        lastRealDayUtc: '2026-12-06',
      );
      final encoded = jsonEncode(save.toJson());
      final decodedSave = TownSave.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );

      final restored = _makeController(
        initialWorldFlags: decodedSave.worldFlags,
      );
      expect(
        restored.snapshot.doneQuestIds,
        equals(ctrl.snapshot.doneQuestIds),
      );
      expect(restored.snapshot.activeCosmetics, contains('milk_moustache'));
      expect(restored.snapshot.fixtures['front_door']?.locked, isFalse);
      expect(restored.snapshot.fixtures['front_door']?.state, 'open');
      expect(restored.isGatedDoorwayUnlocked, isTrue);
      expect(decodedSave.worldFlags['other_flag'], 1);
    });

    test('copyWith clears nullable fields to null across state models and controller actions', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // pointedTargetId is set on tapMama, then cleared to null on next action.
      ctrl.tapMama(focusedQuestId: 'q_water_plant');
      expect(ctrl.snapshot.mama.pointedTargetId, 'water_bottle');

      // surfaceId becomes null when held.
      ctrl.takeThing('milk_jug');
      expect(ctrl.snapshot.mama.pointedTargetId, isNull);
      expect(ctrl.snapshot.things['milk_jug']?.surfaceId, isNull);

      // Pour milk, put jug down, take glass, drink -> liquidId clears to null.
      ctrl.pourOntoThing('milk_glass');
      expect(ctrl.snapshot.things['milk_glass']?.liquidId, 'milk');
      ctrl.putHeldOnSurface('counter');
      ctrl.takeThing('milk_glass');
      expect(ctrl.drinkHeld().outcome, TownPlayActionOutcome.succeeded);
      expect(ctrl.snapshot.things['milk_glass']?.liquidId, isNull);

      // Direct model copyWith null-clearing checks.
      const thing = TownRoomThingState(
        id: 't',
        itemId: 'i',
        visible: true,
        surfaceId: 'table',
        isHeld: false,
        poursLeft: 1,
        maxPours: 2,
        liquidId: 'water',
      );
      final clearedThing = thing.copyWith(
        surfaceId: null,
        maxPours: null,
        liquidId: null,
      );
      expect(clearedThing.surfaceId, isNull);
      expect(clearedThing.maxPours, isNull);
      expect(clearedThing.liquidId, isNull);

      const guest = TownRoomGuestState(
        npcId: 'abuela',
        location: 'porch',
        visible: true,
        spotId: 'chair',
      );
      expect(guest.copyWith(spotId: null).spotId, isNull);

      const mama = TownMamaState(
        busySpotId: 'stove',
        currentSpotId: 'stove_spot',
        pointedTargetId: 'water_bottle',
      );
      final clearedMama = mama.copyWith(
        busySpotId: null,
        currentSpotId: null,
        pointedTargetId: null,
      );
      expect(clearedMama.busySpotId, isNull);
      expect(clearedMama.currentSpotId, isNull);
      expect(clearedMama.pointedTargetId, isNull);
    });

    test('TownRoomPlaySnapshot is deeply unmodifiable and isolated from later mutations', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      final snapBefore = ctrl.snapshot;
      expect(snapBefore.heldThingId, isNull);
      expect(snapBefore.doneQuestIds, isEmpty);
      expect(snapBefore.things['key_item']?.visible, isFalse);

      // Mutating controller state does not alter snapBefore.
      ctrl.takeThing('milk_jug');
      ctrl.pourOntoThing('milk_glass');
      ctrl.putHeldOnSurface('counter');
      ctrl.takeThing('milk_glass');
      ctrl.giveHeldToNpc('abuela');

      expect(snapBefore.heldThingId, isNull);
      expect(snapBefore.doneQuestIds, isEmpty);
      expect(snapBefore.flags['abuela_got_milk'], isNull);
      expect(snapBefore.things['milk_glass']?.liquidId, isNull);
      expect(snapBefore.things['key_item']?.visible, isFalse);

      // External mutation attempts throw UnsupportedError.
      expect(() => snapBefore.flags['x'] = true, throwsUnsupportedError);
      expect(() => snapBefore.counters['x'] = 1, throwsUnsupportedError);
      expect(() => snapBefore.doneQuestIds.add('x'), throwsUnsupportedError);
      expect(
        () => snapBefore.revealedQuestIds.add('x'),
        throwsUnsupportedError,
      );
      expect(() => snapBefore.activeCosmetics.add('x'), throwsUnsupportedError);
      expect(() => snapBefore.things.clear(), throwsUnsupportedError);
      expect(() => snapBefore.fixtures.clear(), throwsUnsupportedError);
      expect(() => snapBefore.guests.clear(), throwsUnsupportedError);
    });

    test('save/restore preserves non-persistent revealed things, guest locations, and unlocked fixtures without replaying dialogue', () {
      final script = TownRoomPlayScript(
        roomId: 'test_kitchen',
        guests: const [
          TownRoomGuestSpec(
            npcId: 'abuela',
            initialLocation: 'porch',
            initialVisible: true,
            spotId: 'porch_chair',
          ),
        ],
        things: const [
          TownRoomThingSpec(
            id: 'milk_glass',
            itemId: 'item_glass',
            initialSurfaceId: 'table',
          ),
          TownRoomThingSpec(
            id: 'key_item',
            itemId: 'item_key',
            initialSurfaceId: 'table',
            initialVisible: false,
            persistent: false,
          ),
        ],
        fixtures: const [
          TownRoomFixtureSpec(
            id: 'side_gate',
            itemId: 'item_gate',
            initialState: 'closed',
            initiallyLocked: true,
            persistent: false,
          ),
        ],
        surfaces: const [
          TownRoomSurfaceSpec(id: 'table', itemId: 'item_table', capacity: 4),
        ],
        quests: [
          TownRoomQuest(
            id: 'q_move_abuela',
            labelKey: 'quest_serve_milk',
            doneWhen: const TownStateCondition.thingHeld('milk_glass'),
            onDoneLineKey: 'quest_milk_done',
            onDoneSetFlags: const {'abuela_moved': true},
            onDoneGuestLocations: const {'abuela': 'kitchen'},
            onDoneRevealThings: const ['key_item'],
            onDoneUnlockFixtures: const ['side_gate'],
          ),
        ],
      );

      final ctrl = _makeController(script: script);
      ctrl.enterRoom();
      final res = ctrl.takeThing('milk_glass');
      expect(res.newlyCompletedQuestIds, ['q_move_abuela']);
      expect(ctrl.snapshot.things['key_item']?.visible, isTrue);
      expect(ctrl.snapshot.guests['abuela']?.location, 'kitchen');
      expect(ctrl.snapshot.fixtures['side_gate']?.locked, isFalse);

      final save = TownSave(
        townDay: 1,
        timeBlock: TownTimeBlock.morning,
        currentBuildingId: 'home',
        currentRoomId: 'test_kitchen',
        money: 20,
        slumpLevel: 0,
        appearance: FakeTownPack.defaultPlayerAppearance,
        worldFlags: ctrl.writeIntoWorldFlags(const {}),
        normalDailyNeedTarget: 3,
        lastRealDayUtc: '2026-12-06',
      );
      final decoded = TownSave.fromJson(
        jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>,
      );

      final spokenOnRestore = <TownSpokenBeat>[];
      final restored = _makeController(
        script: script,
        initialWorldFlags: decoded.worldFlags,
        onSpeak: spokenOnRestore.add,
      );

      expect(restored.snapshot.things['key_item']?.visible, isTrue);
      expect(restored.snapshot.guests['abuela']?.location, 'kitchen');
      expect(restored.snapshot.guests['abuela']?.visible, isTrue);
      expect(restored.snapshot.fixtures['side_gate']?.locked, isFalse);
      expect(restored.snapshot.flags['abuela_moved'], isTrue);
      expect(restored.spokenHistory, isEmpty);
      expect(spokenOnRestore, isEmpty);

      // Re-entering room does not replay quest completion or onFirstEntry dialogue.
      final reenter = restored.enterRoom();
      expect(reenter.spokenBeats, isEmpty);
      expect(reenter.newlyCompletedQuestIds, isEmpty);
    });

    test('mamaSteppedInHelp reaction dispatches on non-give failed attempts and dry pours', () {
      final script = TownRoomPlayScript(
        roomId: 'test_kitchen',
        things: const [
          TownRoomThingSpec(
            id: 'water_bottle',
            itemId: 'item_water_bottle',
            initialSurfaceId: 'counter',
            maxPours: 1,
            initialPoursLeft: 0,
            pourLiquidId: 'water',
          ),
          TownRoomThingSpec(
            id: 'milk_glass',
            itemId: 'item_glass',
            initialSurfaceId: 'table',
            canReceiveLiquid: true,
          ),
        ],
        surfaces: const [
          TownRoomSurfaceSpec(id: 'counter', itemId: 'item_counter'),
          TownRoomSurfaceSpec(id: 'table', itemId: 'item_table'),
        ],
        reactions: const [
          TownRoomReaction(
            id: 'on_mama_help',
            eventKind: TownRoomPlayEventKind.mamaSteppedInHelp,
            setFlags: {'help_reaction_fired': true},
            lineKey: 'help_step_in',
          ),
        ],
        quests: [
          TownRoomQuest(
            id: 'q_water_plant',
            labelKey: 'quest_water_plant',
            doneWhen: const TownStateCondition.flag('never'),
            hintSteps: const [
              TownQuestHintStep(
                until: TownStateCondition.flag('never'),
                targetId: 'water_bottle',
              ),
            ],
          ),
        ],
      );

      // Case 1: Two takeThing while hands are full -> alreadyHoldingItem x2.
      final ctrl1 = _makeController(script: script);
      ctrl1.enterRoom();
      ctrl1.takeThing('water_bottle');
      expect(
        ctrl1.takeThing('milk_glass').outcome,
        TownPlayActionOutcome.alreadyHoldingItem,
      );
      expect(ctrl1.snapshot.flags['help_reaction_fired'], isNull);

      final fail2 = ctrl1.takeThing('milk_glass');
      expect(fail2.outcome, TownPlayActionOutcome.alreadyHoldingItem);
      expect(
        fail2.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.mamaSteppedInHelp),
      );
      expect(ctrl1.snapshot.flags['help_reaction_fired'], isTrue);
      expect(fail2.spokenBeats.map((b) => b.lineKey), contains('help_step_in'));

      // Case 2: Two dry pours -> pourDry x2.
      final ctrl2 = _makeController(script: script);
      ctrl2.enterRoom();
      ctrl2.takeThing('water_bottle');
      expect(
        ctrl2.pourOntoThing('milk_glass').outcome,
        TownPlayActionOutcome.bottleEmpty,
      );
      expect(ctrl2.snapshot.flags['help_reaction_fired'], isNull);

      final dry2 = ctrl2.pourOntoThing('milk_glass');
      expect(dry2.outcome, TownPlayActionOutcome.bottleEmpty);
      expect(
        dry2.events.map((e) => e.kind),
        contains(TownRoomPlayEventKind.mamaSteppedInHelp),
      );
      expect(ctrl2.snapshot.flags['help_reaction_fired'], isTrue);
      expect(dry2.spokenBeats.map((b) => b.lineKey), contains('help_step_in'));
    });

    test('held persistent item survives TownSave.worldFlags JSON round-trip and legacy null surfaceId falls back to initialSurfaceId', () {
      final ctrl = _makeController();
      ctrl.enterRoom();

      // Make Mamá busy and sneak the persistent secret_cookie into hand.
      expect(
        ctrl.setMamaBusy('stove').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(
        ctrl.takeThing('secret_cookie').outcome,
        TownPlayActionOutcome.succeeded,
      );
      expect(ctrl.snapshot.heldThingId, 'secret_cookie');
      expect(ctrl.snapshot.things['secret_cookie']?.isHeld, isTrue);
      expect(ctrl.snapshot.things['secret_cookie']?.surfaceId, isNull);

      final save = TownSave(
        townDay: 1,
        timeBlock: TownTimeBlock.morning,
        currentBuildingId: 'home',
        currentRoomId: 'test_kitchen',
        money: 20,
        slumpLevel: 0,
        appearance: FakeTownPack.defaultPlayerAppearance,
        worldFlags: ctrl.writeIntoWorldFlags(const {}),
        normalDailyNeedTarget: 3,
        lastRealDayUtc: '2026-12-06',
      );
      final decodedSave = TownSave.fromJson(
        jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>,
      );

      final restored = _makeController(
        initialWorldFlags: decodedSave.worldFlags,
      );
      expect(restored.snapshot.heldThingId, 'secret_cookie');
      expect(restored.snapshot.things['secret_cookie']?.isHeld, isTrue);
      expect(restored.snapshot.things['secret_cookie']?.surfaceId, isNull);

      // Legacy save written while holding an item without heldThingId must not
      // leave the persistent item orphaned (isHeld: false && surfaceId: null).
      final legacyWorldFlags = Map<String, Object?>.from(
        decodedSave.worldFlags,
      );
      final roomKey = TownRoomPlayController.worldFlagKey('test_kitchen');
      final legacyPayload = Map<String, Object?>.from(
        legacyWorldFlags[roomKey]! as Map,
      )..remove('heldThingId');
      legacyWorldFlags[roomKey] = legacyPayload;

      final restoredLegacy = _makeController(
        initialWorldFlags: legacyWorldFlags,
      );
      expect(restoredLegacy.snapshot.heldThingId, isNull);
      expect(restoredLegacy.snapshot.things['secret_cookie']?.isHeld, isFalse);
      expect(
        restoredLegacy.snapshot.things['secret_cookie']?.surfaceId,
        'counter',
      );
    });
  });
}
