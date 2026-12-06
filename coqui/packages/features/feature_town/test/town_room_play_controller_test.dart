import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

FakeTownPack _makeQuestTestPack() {
  final rules = <TownDialogueRule>[
    TownDialogueRule(
      id: 'rule_pickup_bottle',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'pickup_bottle',
        'speaker': 'mama',
        'provesWords': ['agua'],
      },
      template: 'Tienes la botella.',
      clipId: 'clip_pickup_bottle',
    ),
    TownDialogueRule(
      id: 'rule_verb_take',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'verb_take',
        'speaker': 'mama',
      },
      template: 'Lo tienes en la mano.',
      clipId: 'clip_verb_take',
    ),
    TownDialogueRule(
      id: 'rule_verb_fixture',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'verb_fixture',
        'speaker': 'mama',
      },
      template: 'Bien hecho.',
      clipId: 'clip_verb_fixture',
    ),
    TownDialogueRule(
      id: 'rule_abuela_refill',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'abuela_refill',
        'speaker': 'abuela',
      },
      template: 'Aquí tienes más agua.',
      clipId: 'clip_abuela_refill',
    ),
    TownDialogueRule(
      id: 'rule_abuela_refuse_water',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'abuela_refuse_water',
        'speaker': 'abuela',
      },
      template: 'No, quiero leche.',
      clipId: 'clip_abuela_refuse_water',
    ),
    TownDialogueRule(
      id: 'rule_abuela_thanks_milk',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'abuela_thanks_milk',
        'speaker': 'abuela',
      },
      template: 'Gracias por la leche.',
      clipId: 'clip_abuela_thanks_milk',
    ),
    TownDialogueRule(
      id: 'rule_mama_thanks_flower',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_thanks_flower',
        'speaker': 'mama',
      },
      template: 'Qué flor bonita.',
      clipId: 'clip_mama_thanks_flower',
    ),
    TownDialogueRule(
      id: 'rule_mama_catch_cookie',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_catch_cookie',
        'speaker': 'mama',
      },
      template: 'Todavía no, cariño.',
      clipId: 'clip_mama_catch_cookie',
    ),
    TownDialogueRule(
      id: 'rule_mama_discover_cookie',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_discover_cookie',
        'speaker': 'mama',
      },
      template: 'Ajá, te comiste la galleta.',
      clipId: 'clip_mama_discover_cookie',
    ),
    TownDialogueRule(
      id: 'rule_mama_catch_shutters',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_catch_shutters',
        'speaker': 'mama',
      },
      template: 'Cierra eso.',
      clipId: 'clip_mama_catch_shutters',
    ),
    TownDialogueRule(
      id: 'rule_mama_giveup_shutters',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_giveup_shutters',
        'speaker': 'mama',
      },
      template: 'Está bien, travieso.',
      clipId: 'clip_mama_giveup_shutters',
    ),
    TownDialogueRule(
      id: 'rule_quest_plant_done',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'quest_plant_done',
        'speaker': 'mama',
      },
      template: 'La planta está feliz.',
      clipId: 'clip_quest_plant_done',
    ),
    TownDialogueRule(
      id: 'rule_quest_milk_done',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'quest_milk_done',
        'speaker': 'mama',
      },
      template: 'Abuela está contenta.',
      clipId: 'clip_quest_milk_done',
    ),
    TownDialogueRule(
      id: 'rule_hint_bottle',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'hint_bottle',
        'speaker': 'mama',
      },
      template: 'Busca la botella.',
      clipId: 'clip_hint_bottle',
    ),
    TownDialogueRule(
      id: 'rule_hint_plant',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'hint_plant',
        'speaker': 'mama',
      },
      template: 'Riega la planta.',
      clipId: 'clip_hint_plant',
    ),
    TownDialogueRule(
      id: 'rule_help_step_in',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'help_step_in',
        'speaker': 'mama',
      },
      template: 'Mira, te ayudo.',
      clipId: 'clip_help_step_in',
    ),
    TownDialogueRule(
      id: 'rule_prank_laugh',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'prank_laugh',
        'speaker': 'mama',
      },
      template: 'Jaja, qué idea.',
      clipId: 'clip_prank_laugh',
    ),
    TownDialogueRule(
      id: 'rule_bottle_splash',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'bottle_splash',
        'speaker': 'mama',
      },
      template: '¡Splash! Usa un vaso.',
      clipId: 'clip_bottle_splash',
    ),
    TownDialogueRule(
      id: 'rule_mama_busy_stove',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'mama_busy_stove',
        'speaker': 'mama',
      },
      template: 'Voy a cocinar un momento.',
      clipId: 'clip_mama_busy_stove',
    ),
    TownDialogueRule(
      id: 'rule_door_blocked',
      criteria: const {
        'event': 'quest',
        'room': 'test_kitchen',
        'beat': 'door_blocked',
        'speaker': 'mama',
      },
      template: 'Primero termina aquí.',
      clipId: 'clip_door_blocked',
    ),
  ];

  return FakeTownPack(
    dialogueRules: rules,
    signs: const {
      'quest_water_plant': 'Riega la planta.',
      'quest_serve_milk': 'Dale leche a Abuela.',
      'quest_moustache': 'Bebe leche.',
      'quest_cookie_prank': 'Toma la galleta.',
    },
  );
}

TownRoomPlayScript _makeQuestScript() => TownRoomPlayScript(
  roomId: 'test_kitchen',
  guests: const [
    TownRoomGuestSpec(
      npcId: 'abuela',
      initialLocation: 'porch',
      initialVisible: true,
      spotId: 'porch_chair',
      refillableThingIds: {'water_bottle'},
      refillAllowedLocations: {'porch'},
    ),
  ],
  mamaIdleSpots: const [
    TownMamaIdleSpot(
      id: 'stove',
      spotId: 'stove_spot',
      backTurned: true,
      showsMusicNote: true,
      enterLineKey: 'mama_busy_stove',
    ),
    TownMamaIdleSpot(
      id: 'window',
      spotId: 'window_spot',
      backTurned: false,
      showsMusicNote: false,
    ),
  ],
  things: const [
    TownRoomThingSpec(
      id: 'water_bottle',
      itemId: 'item_water_bottle',
      initialSurfaceId: 'counter',
      maxPours: 3,
      pourLiquidId: 'water',
      firstPickupLineKey: 'pickup_bottle',
      provesWordIds: ['botella'],
    ),
    TownRoomThingSpec(
      id: 'milk_glass',
      itemId: 'item_glass',
      initialSurfaceId: 'table',
      canReceiveLiquid: true,
      drinkable: true,
      drinkCosmeticByLiquid: {'milk': 'milk_moustache'},
      provesWordIds: ['vaso'],
    ),
    TownRoomThingSpec(
      id: 'milk_jug',
      itemId: 'item_milk',
      initialSurfaceId: 'counter',
      maxPours: 2,
      pourLiquidId: 'milk',
    ),
    TownRoomThingSpec(
      id: 'juice_glass',
      itemId: 'item_juice_glass',
      initialSurfaceId: 'table',
      canReceiveLiquid: true,
      drinkable: true,
    ),
    TownRoomThingSpec(
      id: 'flower_vase',
      itemId: 'item_flower',
      initialSurfaceId: 'table',
    ),
    TownRoomThingSpec(
      id: 'secret_cookie',
      itemId: 'item_cookie',
      initialSurfaceId: 'counter',
      persistent: true,
    ),
    TownRoomThingSpec(
      id: 'key_item',
      itemId: 'item_key',
      initialSurfaceId: 'table',
      initialVisible: false,
    ),
    TownRoomThingSpec(
      id: 'heavy_statue',
      itemId: 'item_statue',
      carryable: false,
      initialSurfaceId: 'counter',
    ),
  ],
  fixtures: const [
    TownRoomFixtureSpec(
      id: 'plant_pot',
      itemId: 'item_plant',
      kind: TownFixtureKind.plant,
      initialState: 'drooping',
      acceptsPour: true,
      pouredState: 'blooming',
      acceptedPourLiquids: {'water'},
      provesWordIds: ['planta'],
    ),
    TownRoomFixtureSpec(
      id: 'front_door',
      itemId: 'item_door',
      kind: TownFixtureKind.door,
      initialState: 'closed',
      toggleStates: ['closed', 'open'],
      initiallyLocked: true,
      lockedUseState: 'knocked',
      persistent: true,
      provesWordIds: ['puerta'],
    ),
    TownRoomFixtureSpec(
      id: 'shutters',
      itemId: 'item_shutters',
      kind: TownFixtureKind.shutters,
      initialState: 'closed',
      toggleStates: ['closed', 'open'],
    ),
    TownRoomFixtureSpec(
      id: 'chair',
      itemId: 'item_chair',
      kind: TownFixtureKind.chair,
      initialState: 'vacant',
      canSit: true,
    ),
  ],
  surfaces: const [
    TownRoomSurfaceSpec(id: 'counter', itemId: 'item_counter', capacity: 4),
    TownRoomSurfaceSpec(id: 'table', itemId: 'item_table', capacity: 4),
    TownRoomSurfaceSpec(
      id: 'small_tray',
      itemId: 'item_tray',
      capacity: 1,
      allowedThingIds: {'milk_glass', 'juice_glass'},
    ),
  ],
  giveRules: const [
    TownNpcGiveRule(
      npcId: 'abuela',
      thingId: 'water_bottle',
      requireEmptyBottle: true,
      outcome: TownGiveOutcome.refill,
      lineKey: 'abuela_refill',
    ),
    TownNpcGiveRule(
      npcId: 'abuela',
      thingId: 'milk_glass',
      liquidId: 'water',
      outcome: TownGiveOutcome.refuse,
      lineKey: 'abuela_refuse_water',
    ),
    TownNpcGiveRule(
      npcId: 'abuela',
      thingId: 'milk_glass',
      liquidId: 'milk',
      outcome: TownGiveOutcome.accept,
      setFlag: 'abuela_got_milk',
      consumeThing: true,
      lineKey: 'abuela_thanks_milk',
    ),
    TownNpcGiveRule(
      npcId: 'mama',
      thingId: 'flower_vase',
      outcome: TownGiveOutcome.accept,
      placeOnSurfaceId: 'table',
      setFlag: 'mama_got_flower',
      lineKey: 'mama_thanks_flower',
    ),
  ],
  troubleRules: const [
    TownTroubleRule(
      id: 'sneak_cookie',
      verbs: {TownPlayVerb.take},
      targetId: 'secret_cookie',
      caughtWhenWithYou: true,
      caughtWhenBusy: false,
      restoreOnCatch: true,
      catchLineKey: 'mama_catch_cookie',
      setFlagOnSuccess: 'took_cookie',
      discoveryWhen: TownStateCondition.flag('took_cookie'),
      discoveryLineKey: 'mama_discover_cookie',
      discoveryReactionFlag: 'discovered_cookie',
      provesWordIds: ['galleta'],
    ),
    TownTroubleRule(
      id: 'peek_shutters',
      verbs: {TownPlayVerb.useFixture},
      targetId: 'shutters',
      targetFixtureStateAfter: 'open',
      caughtWhenWithYou: true,
      caughtWhenBusy: true,
      maxCatchesBeforeGiveUp: 1,
      restoreOnCatch: true,
      catchLineKey: 'mama_catch_shutters',
      giveUpLineKey: 'mama_giveup_shutters',
      setFlagOnSuccess: 'shutters_prank_done',
    ),
  ],
  quests: [
    TownRoomQuest(
      id: 'q_water_plant',
      labelKey: 'quest_water_plant',
      iconItemIds: const ['water_bottle', 'plant_pot', 'extra_ignored'],
      doneWhen: const TownStateCondition.fixtureState('plant_pot', 'blooming'),
      hintSteps: const [
        TownQuestHintStep(
          until: TownStateCondition.thingHeld('water_bottle'),
          targetId: 'water_bottle',
          lineKey: 'hint_bottle',
        ),
        TownQuestHintStep(
          until: TownStateCondition.fixtureState('plant_pot', 'blooming'),
          targetId: 'plant_pot',
          lineKey: 'hint_plant',
        ),
      ],
      provesWordIds: const ['regar'],
      onDoneLineKey: 'quest_plant_done',
      onDoneUnlockFixtures: const ['front_door'],
    ),
    TownRoomQuest(
      id: 'q_serve_milk',
      labelKey: 'quest_serve_milk',
      iconItemIds: const ['milk_glass'],
      doneWhen: const TownStateCondition.flag('abuela_got_milk'),
      onDoneLineKey: 'quest_milk_done',
      onDoneRevealThings: const ['key_item'],
    ),
    TownRoomQuest(
      id: 'q_moustache',
      labelKey: 'quest_moustache',
      iconItemIds: const ['milk_glass'],
      revealWhen: const TownStateCondition.questDone('q_serve_milk'),
      doneWhen: const TownStateCondition.cosmeticActive('milk_moustache'),
    ),
    TownRoomQuest(
      id: 'q_cookie_prank',
      labelKey: 'quest_cookie_prank',
      isCosy: false,
      isCheeky: true,
      isPrankOnMama: true,
      doneWhen: const TownStateCondition.flag('took_cookie'),
    ),
  ],
  gatedDoorwayId: 'porch_exit',
  gatedDoorwayRequiredQuestIds: const ['q_water_plant', 'q_serve_milk'],
  gatedDoorwayBlockedLineKey: 'door_blocked',
  verbLineKeys: const {
    TownPlayVerb.take: 'verb_take',
    TownPlayVerb.useFixture: 'verb_fixture',
  },
  helpStepInLineKey: 'help_step_in',
  prankHintLaughLineKey: 'prank_laugh',
  splashLineKey: 'bottle_splash',
);

TownRoomPlayController _makeController({
  FakeProgressStore? progress,
  FakeClock? clock,
  Map<String, Object?>? initialWorldFlags,
  void Function(TownSpokenBeat beat)? onSpeak,
}) {
  final pack = _makeQuestTestPack();
  final deck = TownA1LineDeck(rng: FakeRng(42));
  return TownRoomPlayController(
    script: _makeQuestScript(),
    pack: pack,
    lineDeck: deck,
    progress: progress,
    clock: clock ?? FakeClock(),
    initialWorldFlags: initialWorldFlags,
    onSpeak: onSpeak,
  );
}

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
  });
}
