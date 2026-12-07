import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';

FakeTownPack makeQuestTestPack() {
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
      template: 'Todavía no.',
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

TownRoomPlayScript makeQuestScript() => TownRoomPlayScript(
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

TownRoomPlayController makeQuestController({
  FakeProgressStore? progress,
  FakeClock? clock,
  Map<String, Object?>? initialWorldFlags,
  void Function(TownSpokenBeat beat)? onSpeak,
  TownRoomPlayScript? script,
  bool deferSpeechWordMarks = false,
}) {
  final pack = makeQuestTestPack();
  final deck = TownA1LineDeck(rng: FakeRng(42));
  return TownRoomPlayController(
    script: script ?? makeQuestScript(),
    pack: pack,
    lineDeck: deck,
    progress: progress,
    clock: clock ?? FakeClock(),
    initialWorldFlags: initialWorldFlags,
    onSpeak: onSpeak,
    deferSpeechWordMarks: deferSpeechWordMarks,
  );
}
