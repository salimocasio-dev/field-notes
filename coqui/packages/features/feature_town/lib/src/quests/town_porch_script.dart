import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';

/// Declarative sandbox script and canonical IDs for Room 1 (`family_house_front`,
/// the front porch).
abstract final class TownPorchScript {
  static const String roomId = 'family_house_front';
  static const String companionMamaId = 'mama';
  static const String guestAbuelaId = 'abuela';
  static const String sideTableSurfaceId = 'porch_side_table';

  static const String waterBottleId = 'porch_water_bottle';
  static const String waterGlassId = 'porch_water_glass';
  static const String mamaJuiceId = 'porch_mama_juice';

  static const String doorFixtureId = 'porch_door';
  static const String shuttersFixtureId = 'porch_shutters';
  static const String kidChairFixtureId = 'porch_chair_kid';
  static const String mamaChairFixtureId = 'porch_chair_mama';

  static const String plantWindowBoxId = 'plant_window_box';
  static const String plantBigPlanterId = 'plant_big_planter';
  static const String plantSmallPot1Id = 'plant_small_pot_1';
  static const String plantSmallPot2Id = 'plant_small_pot_2';

  static const List<String> plantIds = <String>[
    plantWindowBoxId,
    plantBigPlanterId,
    plantSmallPot1Id,
    plantSmallPot2Id,
  ];

  static const String questCallAbuelaId = 'call_abuela';
  static const String questEveryoneThirstyId = 'everyone_thirsty';
  static const String questThirstyPlantsId = 'thirsty_plants';
  static const String questMamaJuicePrankId = 'mama_juice_prank';
  static const String questShutterPrankId = 'shutter_prank';
  static const String questEnterHouseId = 'enter_house';

  static const String livingDoorwayId = 'door_to_living';
  static const String cosmeticJuiceMoustache = 'juice_moustache';

  static const String windowChatBusySpotId = 'window_chat';
  static const String mamaWindowChatSpotId = 'mama_window_chat_spot';
  static const String mamaRailSpotId = 'mama_rail_spot';
  static const String mamaFlowersSpotId = 'mama_flowers_spot';
  static const String chairMamaSpotId = 'chair_mama_spot';
  static const String chairKidSpotId = 'chair_kid_spot';
  static const String abuelaSpotId = 'guest_abuela_spot';
  static const String abuelaDoorSpotId = 'abuela_door_spot';

  /// Returns the Room 1 Porch play script ONLY when [roomId] is
  /// `'family_house_front'`, [isA1KidMode] is true, and [pack] declares the
  /// Porch quest signs (keeping `fr`, `ar`, and Rooms 2-6 untouched).
  static TownRoomPlayScript? roomPlayScriptFor(
    String roomId,
    TownPack pack, {
    required bool isA1KidMode,
  }) {
    if (roomId != TownPorchScript.roomId || !isA1KidMode) return null;
    if (!pack.signs.containsKey('quest_fh_front_call_abuela')) return null;
    return buildPorchPlayScript();
  }

  /// Builds the full declarative [TownRoomPlayScript] for Room 1 Porch.
  static TownRoomPlayScript buildPorchPlayScript() => TownRoomPlayScript(
    roomId: roomId,
    companionNpcId: companionMamaId,
    guests: const [
      TownRoomGuestSpec(
        npcId: guestAbuelaId,
        initialLocation: 'inside',
        initialVisible: false,
        spotId: abuelaSpotId,
        refillableThingIds: {waterBottleId},
        refillAllowedLocations: {'at_window', 'porch', 'holding_door'},
      ),
    ],
    mamaIdleSpots: const [
      TownMamaIdleSpot(
        id: 'porch_rail',
        spotId: mamaRailSpotId,
        backTurned: true,
        showsMusicNote: true,
      ),
      TownMamaIdleSpot(
        id: 'window_flowers',
        spotId: mamaFlowersSpotId,
        backTurned: true,
        showsMusicNote: true,
      ),
      TownMamaIdleSpot(
        id: windowChatBusySpotId,
        spotId: mamaWindowChatSpotId,
        backTurned: true,
        showsMusicNote: true,
        availableWhen: TownStateCondition.all([
          TownStateCondition.questDone(questEveryoneThirstyId),
          TownStateCondition.fixtureState(shuttersFixtureId, 'open'),
        ]),
        enterLineKey: 'window_chat_mama',
      ),
    ],
    things: const [
      TownRoomThingSpec(
        id: waterBottleId,
        itemId: 'item_water',
        carryable: true,
        initialSurfaceId: sideTableSurfaceId,
        maxPours: 3,
        initialPoursLeft: 3,
        pourLiquidId: 'water',
        drinkable: false,
        firstPickupLineKey: 'pickup_water',
        provesWordIds: ['item_water'],
        persistent: true,
      ),
      TownRoomThingSpec(
        id: waterGlassId,
        itemId: 'item_drinking_glass',
        carryable: true,
        initialSurfaceId: sideTableSurfaceId,
        canReceiveLiquid: true,
        drinkable: true,
        initialLiquidId: null,
        firstPickupLineKey: 'pickup_drinking_glass',
        provesWordIds: ['item_drinking_glass'],
        persistent: true,
      ),
      TownRoomThingSpec(
        id: mamaJuiceId,
        itemId: 'item_juice',
        carryable: true,
        initialSurfaceId: sideTableSurfaceId,
        canReceiveLiquid: true,
        drinkable: true,
        initialLiquidId: 'juice',
        drinkCosmeticByLiquid: {'juice': cosmeticJuiceMoustache},
        ownerNpcId: companionMamaId,
        firstPickupLineKey: 'pickup_juice',
        provesWordIds: ['item_juice'],
        persistent: true,
      ),
    ],
    surfaces: const [
      TownRoomSurfaceSpec(
        id: sideTableSurfaceId,
        itemId: 'item_table',
        capacity: 4,
        allowedThingIds: {waterBottleId, waterGlassId, mamaJuiceId},
      ),
    ],
    fixtures: const [
      TownRoomFixtureSpec(
        id: doorFixtureId,
        itemId: 'item_door',
        kind: TownFixtureKind.door,
        initialState: 'closed',
        toggleStates: ['closed', 'open'],
        initiallyLocked: true,
        lockedUseState: 'knocked',
        persistent: true,
        provesWordIds: ['item_door'],
      ),
      TownRoomFixtureSpec(
        id: shuttersFixtureId,
        itemId: 'item_window',
        kind: TownFixtureKind.shutters,
        initialState: 'closed',
        toggleStates: ['closed', 'open'],
        persistent: true,
        provesWordIds: ['item_window'],
      ),
      TownRoomFixtureSpec(
        id: kidChairFixtureId,
        itemId: 'item_chair',
        kind: TownFixtureKind.chair,
        initialState: 'vacant',
        canSit: true,
        provesWordIds: ['item_chair', 'verb_sit_down'],
      ),
      TownRoomFixtureSpec(
        id: mamaChairFixtureId,
        itemId: 'item_chair',
        kind: TownFixtureKind.chair,
        initialState: 'vacant',
        canSit: true,
        provesWordIds: ['item_chair'],
      ),
      TownRoomFixtureSpec(
        id: plantWindowBoxId,
        itemId: 'item_plant',
        kind: TownFixtureKind.plant,
        initialState: 'drooping',
        acceptsPour: true,
        pouredState: 'blooming',
        acceptedPourLiquids: {'water'},
        persistent: true,
        provesWordIds: ['item_plant', 'adj_small', 'item_window', 'item_water'],
      ),
      TownRoomFixtureSpec(
        id: plantBigPlanterId,
        itemId: 'item_plant',
        kind: TownFixtureKind.plant,
        initialState: 'drooping',
        acceptsPour: true,
        pouredState: 'blooming',
        acceptedPourLiquids: {'water'},
        persistent: true,
        provesWordIds: ['item_plant', 'adj_big', 'item_water'],
      ),
      TownRoomFixtureSpec(
        id: plantSmallPot1Id,
        itemId: 'item_plant',
        kind: TownFixtureKind.plant,
        initialState: 'drooping',
        acceptsPour: true,
        pouredState: 'blooming',
        acceptedPourLiquids: {'water'},
        persistent: true,
        provesWordIds: ['item_plant', 'adj_small', 'item_water'],
      ),
      TownRoomFixtureSpec(
        id: plantSmallPot2Id,
        itemId: 'item_plant',
        kind: TownFixtureKind.plant,
        initialState: 'drooping',
        acceptsPour: true,
        pouredState: 'blooming',
        acceptedPourLiquids: {'water'},
        persistent: true,
        provesWordIds: ['item_plant', 'adj_small', 'item_water'],
      ),
    ],
    giveRules: const [
      TownNpcGiveRule(
        npcId: companionMamaId,
        thingId: mamaJuiceId,
        liquidId: 'juice',
        outcome: TownGiveOutcome.accept,
        when: TownStateCondition.flagNotSet('mama_got_juice'),
        setFlag: 'mama_got_juice',
        placeOnSurfaceId: sideTableSurfaceId,
        lineKey: 'mama_cheers_juice',
        speakerNpcId: companionMamaId,
        provesWordIds: ['phrase_thank_you', 'item_juice'],
      ),
      TownNpcGiveRule(
        npcId: companionMamaId,
        thingId: waterGlassId,
        liquidId: 'water',
        outcome: TownGiveOutcome.refuse,
        when: TownStateCondition.flagNotSet('mama_got_juice'),
        lineKey: 'mama_refuses_water',
        speakerNpcId: companionMamaId,
        provesWordIds: ['adv_no'],
      ),
      TownNpcGiveRule(
        npcId: guestAbuelaId,
        thingId: waterGlassId,
        liquidId: 'water',
        outcome: TownGiveOutcome.accept,
        when: TownStateCondition.all([
          TownStateCondition.guestLocation(guestAbuelaId, 'porch'),
          TownStateCondition.flagNotSet('abuela_got_water'),
        ]),
        setFlag: 'abuela_got_water',
        placeOnSurfaceId: sideTableSurfaceId,
        lineKey: 'abuela_water_cheer',
        speakerNpcId: guestAbuelaId,
        provesWordIds: ['item_water', 'phrase_youre_welcome'],
      ),
      TownNpcGiveRule(
        npcId: guestAbuelaId,
        thingId: waterBottleId,
        requireEmptyBottle: true,
        outcome: TownGiveOutcome.refill,
        when: TownStateCondition.any([
          TownStateCondition.guestLocation(guestAbuelaId, 'at_window'),
          TownStateCondition.guestLocation(guestAbuelaId, 'porch'),
        ]),
        lineKey: 'bottle_refilled',
        speakerNpcId: guestAbuelaId,
        provesWordIds: ['item_water'],
      ),
    ],
    troubleRules: const [
      TownTroubleRule(
        id: 'drink_mama_juice_before_serving',
        verbs: {TownPlayVerb.drink},
        targetId: mamaJuiceId,
        when: TownStateCondition.all([
          TownStateCondition.flagNotSet('mama_got_juice'),
          TownStateCondition.thingLiquid(mamaJuiceId, 'juice'),
        ]),
        caughtWhenWithYou: true,
        caughtWhenBusy: true,
        restoreOnCatch: true,
        catchLineKey: 'mama_catches_alert',
        provesWordIds: ['item_juice'],
      ),
      TownTroubleRule(
        id: 'steal_mama_juice',
        verbs: {TownPlayVerb.take},
        targetId: mamaJuiceId,
        when: TownStateCondition.all([
          TownStateCondition.questDone(questEveryoneThirstyId),
          TownStateCondition.thingLiquid(mamaJuiceId, 'juice'),
        ]),
        caughtWhenWithYou: true,
        caughtWhenBusy: false,
        restoreOnCatch: true,
        catchLineKey: 'mama_catches_alert',
        setFlagOnSuccess: 'stole_mama_juice',
        discoveryWhen: TownStateCondition.all([
          TownStateCondition.cosmeticActive(cosmeticJuiceMoustache),
          TownStateCondition.thingOnSurface(mamaJuiceId, sideTableSurfaceId),
        ]),
        discoveryLineKey: 'mama_spots_moustache',
        discoveryReactionFlag: 'mama_discovered_juice_prank',
        provesWordIds: ['verb_drink_take', 'item_juice'],
      ),
      TownTroubleRule(
        id: 'slam_shutters_on_chat',
        verbs: {TownPlayVerb.useFixture},
        targetId: shuttersFixtureId,
        targetFixtureStateAfter: 'closed',
        when: TownStateCondition.all([
          TownStateCondition.questDone(questEveryoneThirstyId),
          TownStateCondition.mamaMode(
            TownMamaMode.busy,
            busySpotId: windowChatBusySpotId,
          ),
        ]),
        caughtWhenWithYou: true,
        caughtWhenBusy: true,
        maxCatchesBeforeGiveUp: 1,
        restoreOnCatch: true,
        catchLineKey: 'first_slam_mama',
        giveUpLineKey: 'second_slam_mama',
        setFlagOnSuccess: 'shutter_prank_closed_twice',
        provesWordIds: ['verb_close', 'item_window', 'adv_no'],
      ),
    ],
    onFirstEntry: const [
      TownRoomReaction(
        id: 'porch_first_entry',
        eventKind: TownRoomPlayEventKind.roomEntered,
        once: true,
        lineKey: 'enter_porch',
        speakerNpcId: companionMamaId,
      ),
    ],
    quests: [
      TownRoomQuest(
        id: questCallAbuelaId,
        labelKey: 'quest_fh_front_call_abuela',
        iconItemIds: const ['item_door', 'item_window'],
        revealWhen: const TownStateCondition.always(),
        doneWhen: const TownStateCondition.all([
          TownStateCondition.fixtureLocked(doorFixtureId, false),
          TownStateCondition.fixtureState(doorFixtureId, 'open'),
        ]),
        onDoneGuestLocations: const {guestAbuelaId: 'porch'},
        onDoneLineKey: 'water_offer',
        onDoneSpeakerNpcId: guestAbuelaId,
        provesWordIds: const [
          'item_house',
          'adj_big',
          'verb_knock',
          'item_door',
          'item_window',
          'phrase_hello',
          'adv_yes',
          'verb_open',
          'item_grandmother',
          'item_grandparent',
          'phrase_how_are_you',
        ],
        reactions: const [
          TownRoomReaction(
            id: 'porch_knock_locked_door',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: doorFixtureId,
            stateValue: 'knocked',
            setFlags: {'knocked_front_door': true},
            lineKey: 'knock_unheard',
            speakerNpcId: guestAbuelaId,
            provesWordIds: ['verb_knock', 'adv_no'],
          ),
          TownRoomReaction(
            id: 'porch_open_shutters_call_abuela',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: shuttersFixtureId,
            stateValue: 'open',
            when: TownStateCondition.not(
              TownStateCondition.questDone(questCallAbuelaId),
            ),
            once: true,
            setGuestLocations: {guestAbuelaId: 'at_window'},
            unlockFixtureIds: [doorFixtureId],
            lineKey: 'abuela_at_door',
            speakerNpcId: guestAbuelaId,
            provesWordIds: [
              'phrase_hello',
              'adv_yes',
              'verb_open',
              'item_door',
            ],
          ),
        ],
        hintSteps: const [
          TownQuestHintStep(
            until: TownStateCondition.flag('knocked_front_door'),
            targetId: doorFixtureId,
            lineKey: 'enter_porch',
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(shuttersFixtureId, 'open'),
            targetId: shuttersFixtureId,
            lineKey: 'window_hint',
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(doorFixtureId, 'open'),
            targetId: doorFixtureId,
            lineKey: 'abuela_at_door',
          ),
        ],
      ),
      TownRoomQuest(
        id: questEveryoneThirstyId,
        labelKey: 'quest_fh_front_thirsty',
        iconItemIds: const ['item_water', 'item_juice'],
        revealWhen: const TownStateCondition.questDone(questCallAbuelaId),
        doneWhen: const TownStateCondition.all([
          TownStateCondition.flag('kid_drank_water'),
          TownStateCondition.flag('mama_got_juice'),
          TownStateCondition.flag('abuela_got_water'),
          TownStateCondition.flag('kid_sat_porch'),
        ]),
        onDoneGuestLocations: const {guestAbuelaId: 'at_window'},
        onDoneSetFlags: const {'porch_door_open_for_good': true},
        provesWordIds: const [
          'item_water',
          'item_juice',
          'item_drinking_glass',
          'verb_drink_take',
          'verb_want_1sg',
          'phrase_thank_you',
          'phrase_please',
          'phrase_youre_welcome',
          'adv_well',
          'item_chair',
          'verb_sit_down',
          'item_thirst',
          'adv_yes',
          'adv_no',
          'phrase_how_are_you',
        ],
        reactions: const [
          TownRoomReaction(
            id: 'porch_kid_drank_water',
            eventKind: TownRoomPlayEventKind.drankLiquid,
            subjectId: waterGlassId,
            stateValue: 'water',
            once: true,
            setFlags: {'kid_drank_water': true},
            lineKey: 'drink_cheer',
            speakerNpcId: guestAbuelaId,
            provesWordIds: ['verb_drink_take', 'item_thirst', 'adv_no'],
          ),
          TownRoomReaction(
            id: 'porch_mama_got_juice_sit',
            eventKind: TownRoomPlayEventKind.gaveAccepted,
            subjectId: mamaJuiceId,
            targetId: companionMamaId,
            once: true,
            actorNpcId: companionMamaId,
            walkToSpotId: chairMamaSpotId,
            setFixtureStates: {mamaChairFixtureId: 'occupied'},
          ),
          TownRoomReaction(
            id: 'porch_kid_sat_chair',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: kidChairFixtureId,
            stateValue: 'occupied',
            once: true,
            setFlags: {'kid_sat_porch': true},
            lineKey: 'mama_cheers_chair',
            speakerNpcId: companionMamaId,
            provesWordIds: ['adv_yes', 'item_chair', 'verb_sit_down'],
          ),
          TownRoomReaction(
            id: 'porch_everyone_thirsty_close_shutters',
            eventKind: TownRoomPlayEventKind.questCompleted,
            subjectId: questEveryoneThirstyId,
            once: true,
            setFixtureStates: {
              shuttersFixtureId: 'closed',
              doorFixtureId: 'open',
            },
          ),
        ],
        hintSteps: const [
          TownQuestHintStep(
            until: TownStateCondition.any([
              TownStateCondition.flag('kid_drank_water'),
              TownStateCondition.thingLiquid(waterGlassId, 'water'),
            ]),
            targetId: waterBottleId,
            lineKey: 'water_offer',
          ),
          TownQuestHintStep(
            until: TownStateCondition.flag('kid_drank_water'),
            targetId: waterGlassId,
            lineKey: 'water_offer',
          ),
          TownQuestHintStep(
            until: TownStateCondition.flag('mama_got_juice'),
            targetId: mamaJuiceId,
            lineKey: 'mama_asks_juice',
          ),
          TownQuestHintStep(
            until: TownStateCondition.any([
              TownStateCondition.flag('abuela_got_water'),
              TownStateCondition.thingLiquid(waterGlassId, 'water'),
            ]),
            targetId: waterBottleId,
            lineKey: 'water_offer',
          ),
          TownQuestHintStep(
            until: TownStateCondition.flag('abuela_got_water'),
            targetId: guestAbuelaId,
            lineKey: 'water_offer',
          ),
          TownQuestHintStep(
            until: TownStateCondition.flag('kid_sat_porch'),
            targetId: kidChairFixtureId,
            lineKey: 'abuela_invites_sit',
          ),
        ],
      ),
      TownRoomQuest(
        id: questThirstyPlantsId,
        labelKey: 'quest_fh_front_plants',
        iconItemIds: const ['item_water', 'item_plant'],
        revealWhen: const TownStateCondition.questDone(questEveryoneThirstyId),
        doneWhen: const TownStateCondition.all([
          TownStateCondition.fixtureState(plantWindowBoxId, 'blooming'),
          TownStateCondition.fixtureState(plantBigPlanterId, 'blooming'),
          TownStateCondition.fixtureState(plantSmallPot1Id, 'blooming'),
          TownStateCondition.fixtureState(plantSmallPot2Id, 'blooming'),
        ]),
        onDoneLineKey: 'all_plants_watered_mama',
        onDoneSpeakerNpcId: companionMamaId,
        provesWordIds: const [
          'item_plant',
          'adj_big',
          'adj_small',
          'item_water',
          'phrase_thank_you',
          'adv_well',
        ],
        reactions: const [
          TownRoomReaction(
            id: 'porch_water_plant_1',
            eventKind: TownRoomPlayEventKind.pouredOnFixture,
            targetId: plantWindowBoxId,
            stateValue: 'blooming',
            once: true,
            lineKey: 'water_plant_1',
            speakerNpcId: guestAbuelaId,
          ),
          TownRoomReaction(
            id: 'porch_water_plant_2',
            eventKind: TownRoomPlayEventKind.pouredOnFixture,
            targetId: plantBigPlanterId,
            stateValue: 'blooming',
            once: true,
            lineKey: 'water_plant_2',
            speakerNpcId: guestAbuelaId,
          ),
          TownRoomReaction(
            id: 'porch_water_plant_3',
            eventKind: TownRoomPlayEventKind.pouredOnFixture,
            targetId: plantSmallPot1Id,
            stateValue: 'blooming',
            once: true,
            lineKey: 'water_plant_3',
            speakerNpcId: guestAbuelaId,
          ),
          TownRoomReaction(
            id: 'porch_water_plant_4',
            eventKind: TownRoomPlayEventKind.pouredOnFixture,
            targetId: plantSmallPot2Id,
            stateValue: 'blooming',
            once: true,
            lineKey: 'water_plant_4',
            speakerNpcId: guestAbuelaId,
          ),
          TownRoomReaction(
            id: 'porch_pour_dry_refill_offer',
            eventKind: TownRoomPlayEventKind.pourDry,
            lineKey: 'bottle_refill_offer',
            speakerNpcId: guestAbuelaId,
          ),
        ],
        hintSteps: const [
          TownQuestHintStep(
            until: TownStateCondition.any([
              TownStateCondition.thingHeld(waterBottleId),
              TownStateCondition.thingPours(waterBottleId, equals: 0),
            ]),
            targetId: waterBottleId,
            lineKey: 'pickup_water',
          ),
          TownQuestHintStep(
            until: TownStateCondition.any([
              TownStateCondition.thingPours(waterBottleId, atLeast: 1),
              TownStateCondition.fixtureState(shuttersFixtureId, 'open'),
            ]),
            targetId: shuttersFixtureId,
            lineKey: 'window_hint',
          ),
          TownQuestHintStep(
            until: TownStateCondition.thingPours(waterBottleId, atLeast: 1),
            targetId: guestAbuelaId,
            lineKey: 'bottle_refill_offer',
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(
              plantWindowBoxId,
              'blooming',
            ),
            targetId: plantWindowBoxId,
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(
              plantBigPlanterId,
              'blooming',
            ),
            targetId: plantBigPlanterId,
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(
              plantSmallPot1Id,
              'blooming',
            ),
            targetId: plantSmallPot1Id,
          ),
          TownQuestHintStep(
            until: TownStateCondition.fixtureState(
              plantSmallPot2Id,
              'blooming',
            ),
            targetId: plantSmallPot2Id,
          ),
        ],
      ),
      TownRoomQuest(
        id: questMamaJuicePrankId,
        labelKey: 'quest_fh_front_juice_prank',
        iconItemIds: const ['item_juice', 'item_window'],
        isCosy: false,
        isCheeky: true,
        isPrankOnMama: true,
        revealWhen: const TownStateCondition.questDone(questEveryoneThirstyId),
        doneWhen: const TownStateCondition.all([
          TownStateCondition.cosmeticActive(cosmeticJuiceMoustache),
          TownStateCondition.thingOnSurface(mamaJuiceId, sideTableSurfaceId),
          TownStateCondition.flag('mama_discovered_juice_prank'),
        ]),
        provesWordIds: const ['verb_drink_take', 'item_juice', 'item_window'],
        reactions: const [
          TownRoomReaction(
            id: 'porch_open_shutters_mama_window_chat',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: shuttersFixtureId,
            stateValue: 'open',
            when: TownStateCondition.all([
              TownStateCondition.questDone(questEveryoneThirstyId),
              TownStateCondition.mamaMode(TownMamaMode.withYou),
            ]),
            setMamaBusySpotId: windowChatBusySpotId,
          ),
          TownRoomReaction(
            id: 'porch_window_chat_mama_speak',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: shuttersFixtureId,
            stateValue: 'open',
            when: TownStateCondition.all([
              TownStateCondition.questDone(questEveryoneThirstyId),
              TownStateCondition.flagNotSet('shutter_prank_closed_twice'),
            ]),
            once: true,
            lineKey: 'window_chat_mama',
            speakerNpcId: companionMamaId,
          ),
          TownRoomReaction(
            id: 'porch_prank_swap_water_into_juice',
            eventKind: TownRoomPlayEventKind.pouredIntoThing,
            targetId: mamaJuiceId,
            stateValue: 'water',
            when: TownStateCondition.cosmeticActive(cosmeticJuiceMoustache),
            setFlags: {'prank_swapped_water': true},
            returnMamaToWithYou: true,
          ),
          TownRoomReaction(
            id: 'porch_prank_return_juice_glass',
            eventKind: TownRoomPlayEventKind.putThing,
            subjectId: mamaJuiceId,
            targetId: sideTableSurfaceId,
            when: TownStateCondition.cosmeticActive(cosmeticJuiceMoustache),
            returnMamaToWithYou: true,
          ),
          TownRoomReaction(
            id: 'porch_prank_discover_if_already_with_you',
            eventKind: TownRoomPlayEventKind.putThing,
            subjectId: mamaJuiceId,
            targetId: sideTableSurfaceId,
            when: TownStateCondition.all([
              TownStateCondition.cosmeticActive(cosmeticJuiceMoustache),
              TownStateCondition.mamaMode(TownMamaMode.withYou),
              TownStateCondition.flagNotSet('mama_discovered_juice_prank'),
            ]),
            once: true,
            actorNpcId: companionMamaId,
            pose: 'laughing',
            setFlags: {'mama_discovered_juice_prank': true},
            lineKey: 'mama_spots_moustache',
            speakerNpcId: companionMamaId,
          ),
        ],
      ),
      TownRoomQuest(
        id: questShutterPrankId,
        labelKey: 'quest_fh_front_shutter_prank',
        iconItemIds: const ['item_window', 'item_grandmother'],
        isCosy: false,
        isCheeky: true,
        isPrankOnMama: true,
        revealWhen: const TownStateCondition.questDone(questEveryoneThirstyId),
        doneWhen: const TownStateCondition.all([
          TownStateCondition.flag('shutter_prank_closed_twice'),
          TownStateCondition.flag('shutter_prank_reopened'),
        ]),
        provesWordIds: const [
          'verb_close',
          'verb_open',
          'item_window',
          'phrase_goodbye',
          'item_grandmother',
          'adv_no',
        ],
        reactions: const [
          TownRoomReaction(
            id: 'porch_slam_shutters_mama_returns',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: shuttersFixtureId,
            stateValue: 'closed',
            when: TownStateCondition.mamaMode(
              TownMamaMode.busy,
              busySpotId: windowChatBusySpotId,
            ),
            returnMamaToWithYou: true,
          ),
          TownRoomReaction(
            id: 'porch_reopen_shutters_after_slam',
            eventKind: TownRoomPlayEventKind.usedFixture,
            targetId: shuttersFixtureId,
            stateValue: 'open',
            when: TownStateCondition.flag('shutter_prank_closed_twice'),
            once: true,
            setFlags: {'shutter_prank_reopened': true},
            lineKey: 'reopen_abuela',
            speakerNpcId: guestAbuelaId,
          ),
        ],
      ),
      TownRoomQuest(
        id: questEnterHouseId,
        labelKey: 'quest_fh_front_enter',
        iconItemIds: const ['item_door', 'item_house'],
        revealWhen: const TownStateCondition.questDone(questEveryoneThirstyId),
        doneWhen: const TownStateCondition.flag('entered_living_room'),
        provesWordIds: const ['item_house', 'item_door'],
        reactions: const [
          TownRoomReaction(
            id: 'porch_enter_living_room',
            eventKind: TownRoomPlayEventKind.doorwayEntered,
            targetId: livingDoorwayId,
            once: true,
            setFlags: {'entered_living_room': true},
            setGuestLocations: {guestAbuelaId: 'holding_door'},
            lineKey: 'mama_walk_inside',
            speakerNpcId: companionMamaId,
          ),
        ],
        hintSteps: const [
          TownQuestHintStep(
            until: TownStateCondition.flag('entered_living_room'),
            targetId: livingDoorwayId,
            lineKey: 'abuela_invites_inside',
          ),
        ],
      ),
    ],
    gatedDoorwayId: livingDoorwayId,
    gatedDoorwayRequiredQuestIds: const [
      questCallAbuelaId,
      questEveryoneThirstyId,
    ],
    gatedDoorwayBlockedLineKey: 'water_offer',
    gatedDoorFixtureId: doorFixtureId,
    gatedDoorTouchAreaId: 'ta_fh_front_door',
    touchBindings: const {
      'ta_fh_front_water': TownRoomTouchBinding(
        kind: TownRoomTouchKind.thing,
        targetId: waterBottleId,
      ),
      'ta_fh_front_drinking_glass': TownRoomTouchBinding(
        kind: TownRoomTouchKind.thing,
        targetId: waterGlassId,
      ),
      'ta_fh_front_juice': TownRoomTouchBinding(
        kind: TownRoomTouchKind.thing,
        targetId: mamaJuiceId,
      ),
      'ta_fh_front_door': TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: doorFixtureId,
      ),
      'ta_fh_front_window': TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: shuttersFixtureId,
      ),
      'ta_fh_front_chair': TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: kidChairFixtureId,
      ),
      'ta_fh_front_chair_2': TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: mamaChairFixtureId,
        standSpotId: chairMamaSpotId,
      ),
      plantWindowBoxId: TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: plantWindowBoxId,
      ),
      plantBigPlanterId: TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: plantBigPlanterId,
      ),
      plantSmallPot1Id: TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: plantSmallPot1Id,
      ),
      plantSmallPot2Id: TownRoomTouchBinding(
        kind: TownRoomTouchKind.fixture,
        targetId: plantSmallPot2Id,
      ),
      sideTableSurfaceId: TownRoomTouchBinding(
        kind: TownRoomTouchKind.surface,
        targetId: sideTableSurfaceId,
      ),
    },
    prankHintLaughLineKey: 'prank_tap_mama_laugh',
    splashLineKey: 'prank_tap_mama_laugh',
  );
}
