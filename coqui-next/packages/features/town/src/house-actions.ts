import {
  TOWN_ACTION_CONTRACT_VERSION,
  validateTownActionRequest,
  type TownActionActorRef,
  type TownActionContact,
  type TownActionMode,
  type TownActionPropRef,
  type TownActionRequest,
  type TownActionTarget,
} from '@coqui/contracts';
import type { FamilyHouseInput, FamilyHouseStep } from '@coqui/world';

export const FAMILY_HOUSE_ACTION_NAMES = [
  'pickUp',
  'place',
  'handOff',
  'drink',
  'eat',
  'water',
  'playBall',
  'sit',
  'washHands',
  'bedtime',
] as const;

export type FamilyHouseActionName = (typeof FAMILY_HOUSE_ACTION_NAMES)[number];

export const FAMILY_HOUSE_MAPPED_ACTION_STEPS: readonly FamilyHouseStep[] = [
  'q3PickWater1',
  'q3GiveAbuela1',
  'q3PickWater2',
  'q3GiveAbuela2',
  'q4PickJuice',
  'q4GiveAbuela',
  'q4PickJuiceMama',
  'q4GiveMamaJuice',
  'q4PickWaterMama',
  'q4GiveMamaWater',
  'q5PickWater1',
  'q5WaterBig',
  'q5PickWater2',
  'q5WaterSmall',
  'q6DrinkWater',
  'q6JuiceOffer',
  'q6DrinkJuice',
  'q7PickGlass',
  'q7PutGlass',
  'q9TakeGuineo',
  'q9EatGuineo',
  'q9AnotherGuineo',
  'q9EatSecondGuineo',
  'q10PickGuineo',
  'q10GivePapaGuineo',
  'q10GoFrontJuice',
  'q10GivePapaJuice',
  'q11NeedMessy',
  'q11SitKidChair',
  'q11MamaChair',
  'q11KidSofa',
  'q12GoFrontWater',
  'q12WaterFlowers',
  'q12Ball1',
  'q12Ball2',
  'q12Ball3',
  'q13WashHands',
  'q13TakeEat',
  'q14NeedTired',
  'q14NeedThirstJuice',
  'q14CheckVaso',
  'q14CheckToma',
  'q15CheckSeSienta',
  'q15NeedMessySelf',
  'q15SleepBed',
] as const;

export type HouseActionInput = FamilyHouseInput | { readonly kind: 'sleep' };

export interface HouseActionStateView {
  readonly step: FamilyHouseStep;
  readonly phase: string;
  readonly roomId: string | null;
  readonly heldItemId: string | null;
  readonly heldPropId: string | null;
  readonly script: Readonly<Record<string, unknown>>;
}

export interface HouseActionTransitionContext {
  readonly before: HouseActionStateView;
  readonly after: HouseActionStateView;
  readonly input: HouseActionInput;
  readonly availableActorIds: ReadonlySet<string>;
  readonly availableItemIds: ReadonlySet<string>;
}

export interface HouseActionDirective {
  readonly request: TownActionRequest;
  readonly gateFollowUp: boolean;
  readonly sustainedKey: string | null;
  readonly requiredItemIds: readonly string[];
  readonly transientItemIds: readonly string[];
}

export interface HouseActionPlan {
  readonly releaseSustainedKeys: readonly string[];
  readonly start: readonly HouseActionDirective[];
}

const EMPTY_PLAN: HouseActionPlan = { releaseSustainedKeys: [], start: [] };

/**
 * The key of the action that keeps a thing in the learner's hand, on a stage that does not keep it
 * there by itself. Every stage keeps a full glass in the hand; the empty glass only a stage that
 * carries the porch's glasses (`stageKeepsGlassInHand`). On any other the empty glass is in the
 * hand only while an action holds it, so its pick-up does not end by itself: it holds, glass in
 * hand, until the learner moves or puts it down.
 */
export const PLAYER_HAND_HOLD_KEY = 'playerHand';

/**
 * Whether the stage keeps the porch's empty glass in the learner's hand by itself once a hand has
 * closed on it: while they stand, while they walk, until it is put down. The stage that does is
 * the one that plays a put-down by its own name (`place`): it took on both with its handling of
 * the porch's glasses, and what a stage can play is all it says of itself. On such a stage the
 * pick-up ends cleanly after the grab and the glass stays in the hand. A hold kept up by an action
 * is the wrong tool there: a walk cuts the action short, and the glass with it.
 */
export function stageKeepsGlassInHand(
  support: { readonly actions: readonly string[] } | null,
): boolean {
  return support !== null && support.actions.includes('place');
}

/** What the planner needs to know of the stage the actions are for. */
export interface HouseActionStage {
  /** See `stageKeepsGlassInHand`. */
  readonly keepsGlassInHand: boolean;
}

const A_STAGE_THAT_HOLDS_BY_ACTION: HouseActionStage = { keepsGlassInHand: false };
const PLAYER_ACTOR: TownActionActorRef = { kind: 'actor', id: 'player' };
const WATER_IDS = ['ta_fh_front_water', 'front_water', 'porch_table_water'] as const;
const JUICE_IDS = ['ta_fh_front_juice', 'front_juice', 'porch_table_juice'] as const;
const BANANA_IDS = ['ta_fh_kitchen_banana', 'kitchen_banana', 'kitchen_guineo'] as const;
const PORCH_GLASS_IDS = [
  'ta_fh_front_drinking_glass',
  'front_drinking_glass',
  'porch_chair_empty_glass',
] as const;
const PORCH_TABLE_IDS = ['ta_fh_front_table', 'front_bistro_table', 'porch_side_table'] as const;
const LIVING_TABLE_IDS = ['ta_fh_living_table', 'living_coffee_table_prop', 'living_table'] as const;

function actorRef(id: string): TownActionActorRef {
  return { kind: 'actor', id };
}

function itemRef(id: string): TownActionPropRef {
  return { kind: 'item', id };
}

function pickItemId(
  available: ReadonlySet<string>,
  candidates: readonly string[],
  fallback: string,
): string {
  return candidates.find((id) => available.has(id)) ?? fallback;
}

function hasRelevantFieldChange(
  before: Readonly<Record<string, unknown>>,
  after: Readonly<Record<string, unknown>>,
): boolean {
  const keys = [
    'plantSmall1',
    'plantSmall2',
    'livingEmptyGlass',
    'kitchenGuineo',
    'porchChairEmptyGlass',
    'bedroomBed',
    'playerSeatId',
    'mamaSeatId',
    'papaLivingSeatId',
  ];
  return keys.some((key) => before[key] !== after[key]);
}

function isIgnoredInput(input: HouseActionInput): boolean {
  return (
    input.kind === 'played' ||
    input.kind === 'timeout' ||
    input.kind === 'speechUnavailable' ||
    input.kind === 'door'
  );
}

interface BuildDirectiveOptions {
  readonly action: FamilyHouseActionName;
  readonly mode: TownActionMode;
  readonly roomId: string;
  readonly actor: TownActionActorRef;
  readonly target: TownActionTarget | null;
  readonly vessel: TownActionPropRef | null;
  readonly partner?: TownActionActorRef | null;
  readonly contacts: readonly TownActionContact[];
  readonly gateFollowUp?: boolean;
  readonly sustainedKey?: string | null;
  readonly requiredItemIds?: readonly string[];
}

function createPlanBuilder(
  context: HouseActionTransitionContext,
  roomId: string,
  nextActionId: (action: FamilyHouseActionName, step: FamilyHouseStep) => string,
) {
  const releaseSustainedKeys: string[] = [];
  const start: HouseActionDirective[] = [];

  const push = (opts: BuildDirectiveOptions): void => {
    if (opts.actor.kind === 'actor' && !context.availableActorIds.has(opts.actor.id)) return;
    if (
      opts.partner != null &&
      opts.partner.kind === 'actor' &&
      !context.availableActorIds.has(opts.partner.id)
    ) {
      return;
    }
    const request: TownActionRequest = {
      version: TOWN_ACTION_CONTRACT_VERSION,
      actionId: nextActionId(opts.action, context.before.step),
      action: opts.action,
      mode: opts.mode,
      roomId,
      actor: opts.actor,
      target: opts.target,
      vessel: opts.vessel,
      gear: [],
      partner: opts.partner ?? null,
      contacts: opts.contacts,
    };
    if (validateTownActionRequest(request).length > 0) return;

    const required = new Set<string>(opts.requiredItemIds ?? []);
    if (request.target?.kind === 'item') required.add(request.target.id);
    if (request.vessel !== null) required.add(request.vessel.id);
    for (const contact of request.contacts) {
      if (contact.prop !== null) required.add(contact.prop.id);
    }
    const requiredItemIds = [...required];
    const transientItemIds = requiredItemIds.filter((id) => !context.availableItemIds.has(id));
    start.push({
      request,
      gateFollowUp: opts.gateFollowUp ?? false,
      sustainedKey: opts.sustainedKey ?? null,
      requiredItemIds,
      transientItemIds,
    });
  };

  /** `hold`: the stage will not keep this thing in the hand by itself, so the pick-up holds it. */
  const pushPickUp = (itemId: string, hold = false): void => {
    const prop = itemRef(itemId);
    push({
      action: 'pickUp',
      mode: hold ? 'sustained' : 'oneShot',
      roomId,
      actor: PLAYER_ACTOR,
      target: prop,
      vessel: null,
      contacts: [{ id: 'grab', effect: 'grab', prop }],
      sustainedKey: hold ? PLAYER_HAND_HOLD_KEY : null,
    });
  };

  const pushHandOff = (giverId: string, receiverId: string, vesselId: string): void => {
    const prop = itemRef(vesselId);
    push({
      action: 'handOff',
      mode: 'oneShot',
      roomId,
      actor: actorRef(giverId),
      partner: actorRef(receiverId),
      target: actorRef(receiverId),
      vessel: prop,
      contacts: [{ id: 'transfer', effect: 'handOff', prop }],
    });
  };

  const pushConsume = (
    action: 'drink' | 'eat',
    contactId: string,
    vesselId: string,
    gateFollowUp = false,
  ): void => {
    const prop = itemRef(vesselId);
    push({
      action,
      mode: 'oneShot',
      roomId,
      actor: PLAYER_ACTOR,
      target: null,
      vessel: prop,
      contacts: [{ id: contactId, effect: 'touch', prop }],
      gateFollowUp,
    });
  };

  const pushWater = (vesselId: string, plantId: string): void => {
    push({
      action: 'water',
      mode: 'oneShot',
      roomId,
      actor: PLAYER_ACTOR,
      target: itemRef(plantId),
      vessel: itemRef(vesselId),
      contacts: [{ id: 'pour', effect: 'touch', prop: itemRef(plantId) }],
    });
  };

  const pushPlace = (vesselId: string, surfaceId: string): void => {
    const vessel = itemRef(vesselId);
    push({
      action: 'place',
      mode: 'oneShot',
      roomId,
      actor: PLAYER_ACTOR,
      target: itemRef(surfaceId),
      vessel,
      contacts: [{ id: 'setDown', effect: 'release', prop: vessel }],
    });
  };

  const pushSit = (actorId: string, spotId: string, sustainedKey: string): void => {
    push({
      action: 'sit',
      mode: 'sustained',
      roomId,
      actor: actorRef(actorId),
      target: { kind: 'spot', id: spotId },
      vessel: null,
      contacts: [{ id: 'seat', effect: 'touch', prop: null }],
      sustainedKey,
    });
  };

  const build = (): HouseActionPlan => ({ releaseSustainedKeys, start });

  return {
    release: (...keys: string[]) => {
      releaseSustainedKeys.push(...keys);
    },
    push,
    pushPickUp,
    pushHandOff,
    pushConsume,
    pushWater,
    pushPlace,
    pushSit,
    build,
  };
}

/**
 * The request as the stage is asked for it. The house plans a put-down as `place`, and a stage
 * that plays `place` is asked for exactly that. A stage that has no action of that name (its one
 * reach is the pick-up) would turn it down, and the thing would jump from the hand to the table
 * with nothing played. For such a stage the put-down is the reach it does know, with the thing let
 * go of at its contact: the hand goes out to the table and sets the thing down there. The action
 * keeps its id, so what the stage says of it is still about this put-down.
 */
export function houseActionForStage(
  request: TownActionRequest,
  support: { readonly actions: readonly string[] },
): TownActionRequest {
  if (request.action !== 'place' || support.actions.includes('place')) return request;
  return support.actions.includes('pickUp') ? { ...request, action: 'pickUp' } : request;
}

/**
 * The things an action puts in the learner's hand at one of its contacts: what the learner grabs,
 * and what someone hands to them. Until that contact the thing is where it was; an action cut short
 * before it never moved it.
 */
export function itemsTakenInPlayerHand(request: TownActionRequest): readonly string[] {
  const isPlayer = (ref: TownActionTarget | null): boolean =>
    ref !== null && ref.kind === 'actor' && ref.id === PLAYER_ACTOR.id;
  const ids = new Set<string>();
  for (const contact of request.contacts) {
    if (contact.prop === null) continue;
    if (
      (contact.effect === 'grab' && isPlayer(request.actor)) ||
      (contact.effect === 'handOff' && isPlayer(request.partner))
    ) {
      ids.add(contact.prop.id);
    }
  }
  return [...ids];
}

/**
 * Puts a drink the learner already carries back in their hand on a stage that does not show it
 * there: a new stage (back from the town map, the app opened again), one that got its drawing
 * surface back, or the porch come into again. The stage has no memory of what was in a hand, and
 * the save does. It is not the pick-up over again: the glass is bound to the learner as the
 * action's vessel, so it is in the hand from the first frame, with no reach for the table and no
 * contact to grab at. Nothing in the story is asked or answered by it.
 *
 * `hold` is for a thing the stage does not keep in the hand by itself (the empty glass): the
 * action then does not end by itself, and the thing is in the hand for as long as it lasts.
 */
export function planCarriedDrinkRestore(
  roomId: string,
  tableItemId: string,
  actionId: string,
  hold = false,
): HouseActionDirective | null {
  const request: TownActionRequest = {
    version: TOWN_ACTION_CONTRACT_VERSION,
    actionId,
    action: 'pickUp',
    mode: hold ? 'sustained' : 'oneShot',
    roomId,
    actor: PLAYER_ACTOR,
    target: null,
    vessel: itemRef(tableItemId),
    gear: [],
    partner: null,
    contacts: [],
  };
  if (validateTownActionRequest(request).length > 0) return null;
  return {
    request,
    gateFollowUp: false,
    sustainedKey: hold ? PLAYER_HAND_HOLD_KEY : null,
    requiredItemIds: [tableItemId],
    transientItemIds: [],
  };
}

/**
 * Pure planner translating accepted Family House transitions (post-guard, post-reduce) into
 * contract-valid `TownActionRequest` directives. Returns an empty plan for wrong taps,
 * hint-only beats, replays, choices declined, and non-physical inputs. `stage` says what the stage
 * these are for does by itself; left out, it is one that keeps the empty glass only by an action.
 */
export function planFamilyHouseActions(
  context: HouseActionTransitionContext,
  nextActionId: (action: FamilyHouseActionName, step: FamilyHouseStep) => string,
  stage: HouseActionStage = A_STAGE_THAT_HOLDS_BY_ACTION,
): HouseActionPlan {
  const { before, after, input, availableActorIds, availableItemIds } = context;
  if (isIgnoredInput(input)) return EMPTY_PLAN;

  const progressed =
    before.step !== after.step ||
    before.phase !== after.phase ||
    before.heldItemId !== after.heldItemId ||
    hasRelevantFieldChange(before.script, after.script);
  if (!progressed) return EMPTY_PLAN;

  const roomId = after.roomId ?? before.roomId;
  if (roomId === null || roomId === '') return EMPTY_PLAN;

  const builder = createPlanBuilder(context, roomId, nextActionId);
  const waterId = (fallback = 'ta_fh_front_water'): string =>
    pickItemId(availableItemIds, WATER_IDS, fallback);
  const juiceId = (fallback = 'ta_fh_front_juice'): string =>
    pickItemId(availableItemIds, JUICE_IDS, fallback);
  const bananaId = (fallback = 'ta_fh_kitchen_banana'): string =>
    pickItemId(availableItemIds, BANANA_IDS, fallback);
  const porchGlassId = (fallback = 'ta_fh_front_drinking_glass'): string =>
    pickItemId(availableItemIds, PORCH_GLASS_IDS, fallback);

  switch (before.step) {
    case 'q3PickWater1':
    case 'q3PickWater2':
    case 'q4PickWaterMama':
    case 'q5PickWater1':
    case 'q5PickWater2':
    case 'q12GoFrontWater':
      if (after.heldItemId === 'item_water') builder.pushPickUp(waterId());
      return builder.build();

    case 'q4PickJuice':
    case 'q4PickJuiceMama':
    case 'q10GoFrontJuice':
      if (after.heldItemId === 'item_juice') builder.pushPickUp(juiceId());
      return builder.build();

    case 'q7PickGlass':
      // A stage that carries the glass keeps it in the hand once grabbed, through any walk: the
      // pick-up ends there. On any other the glass is in the hand only while an action holds it,
      // so this one does.
      if (after.heldItemId === 'item_drinking_glass') {
        builder.pushPickUp(porchGlassId(), !stage.keepsGlassInHand);
      }
      return builder.build();

    case 'q9TakeGuineo':
    case 'q10PickGuineo':
      if (after.heldItemId === 'item_banana') builder.pushPickUp(bananaId());
      return builder.build();

    case 'q3GiveAbuela1':
    case 'q3GiveAbuela2':
      if (before.heldItemId === 'item_water' && after.heldItemId === null) {
        builder.pushHandOff('player', 'abuela', waterId(before.heldPropId ?? 'porch_water_glass_full'));
      }
      return builder.build();

    case 'q4GiveAbuela':
      if (before.heldItemId === 'item_juice' && after.heldItemId === null) {
        builder.pushHandOff('player', 'abuela', juiceId(before.heldPropId ?? 'porch_juice_glass_full'));
      }
      return builder.build();

    case 'q4GiveMamaJuice':
      if (before.heldItemId === 'item_juice' && after.heldItemId === null) {
        builder.pushHandOff('player', 'mama', juiceId(before.heldPropId ?? 'porch_juice_glass_full'));
      }
      return builder.build();

    case 'q4GiveMamaWater':
      if (before.heldItemId === 'item_water' && after.heldItemId === null) {
        builder.pushHandOff('player', 'mama', waterId(before.heldPropId ?? 'porch_water_glass_full'));
      }
      return builder.build();

    case 'q6DrinkWater':
      if (
        input.kind === 'useHeld' &&
        before.heldItemId === 'item_water' &&
        after.step === 'q6JuiceOffer' &&
        after.heldItemId === null
      ) {
        builder.pushConsume(
          'drink',
          'sip',
          waterId(before.heldPropId ?? 'porch_water_glass_full'),
          true,
        );
      }
      return builder.build();

    case 'q6JuiceOffer':
      if (
        after.step === 'q6DrinkJuice' &&
        after.heldItemId === 'item_juice' &&
        (input.kind === 'speech' ||
          (input.kind === 'choice' && input.option === 'yes') ||
          (input.kind === 'npc' && input.id === 'abuela'))
      ) {
        builder.pushHandOff('abuela', 'player', juiceId('porch_juice_glass_full'));
      }
      return builder.build();

    case 'q6DrinkJuice':
      if (
        input.kind === 'useHeld' &&
        before.heldItemId === 'item_juice' &&
        after.heldItemId === null
      ) {
        builder.pushConsume('drink', 'sip', juiceId(before.heldPropId ?? 'porch_juice_glass_full'));
      }
      return builder.build();

    case 'q14NeedThirstJuice':
      if (after.step === 'q14CheckSilla') {
        builder.pushConsume('drink', 'sip', juiceId('porch_juice_glass_full'));
      }
      return builder.build();

    case 'q14CheckToma':
      if (
        input.kind === 'useHeld' &&
        before.heldItemId === 'item_water' &&
        after.step === 'q14AbuelaRests' &&
        after.heldItemId === null
      ) {
        builder.pushConsume(
          'drink',
          'sip',
          waterId(before.heldPropId ?? 'porch_water_glass_full'),
        );
      }
      return builder.build();

    case 'q5WaterBig':
      if (before.heldItemId === 'item_water' && after.heldItemId === null) {
        const plantId = pickItemId(
          availableItemIds,
          ['ta_fh_front_plant_big', 'decor_porch_plant', 'plant_big_planter'],
          'decor_porch_plant',
        );
        builder.pushWater(waterId(before.heldPropId ?? 'porch_water_glass_full'), plantId);
      }
      return builder.build();

    case 'q5WaterSmall':
      if (before.heldItemId === 'item_water' && after.heldItemId === null) {
        const tappedPot2 = input.kind === 'prop' && input.id === 'plant_small_pot_2';
        const pot2Watered =
          after.script['plantSmall2'] === 'watered' && before.script['plantSmall2'] !== 'watered';
        const plantId =
          tappedPot2 || pot2Watered
            ? pickItemId(
                availableItemIds,
                ['ta_fh_front_plant_small_2', 'decor_street_planter_r', 'plant_small_pot_2'],
                'decor_street_planter_r',
              )
            : pickItemId(
                availableItemIds,
                ['ta_fh_front_plant_small_1', 'decor_street_planter_l', 'plant_small_pot_1'],
                'decor_street_planter_l',
              );
        builder.pushWater(waterId(before.heldPropId ?? 'porch_water_glass_full'), plantId);
      }
      return builder.build();

    case 'q12WaterFlowers':
      if (before.heldItemId === 'item_water' && after.heldItemId === null) {
        const flowerId = pickItemId(
          availableItemIds,
          ['ta_fh_patio_flower', 'patio_flower_prop', 'patio_flowers'],
          'ta_fh_patio_flower',
        );
        builder.pushWater(before.heldPropId ?? 'porch_water_glass_full', flowerId);
      }
      return builder.build();

    case 'q7PutGlass':
      if (before.heldItemId === 'item_drinking_glass' && after.heldItemId === null) {
        const tableId = pickItemId(availableItemIds, PORCH_TABLE_IDS, 'ta_fh_front_table');
        // A hand that holds the glass by an action lets go of its hold: the put-down takes it
        // over. (A stage that carries the glass has no such hold, and nothing is let go of.)
        builder.release(PLAYER_HAND_HOLD_KEY);
        builder.pushPlace(porchGlassId(before.heldPropId ?? 'item_drinking_glass'), tableId);
      }
      return builder.build();

    case 'q9EatGuineo':
    case 'q9EatSecondGuineo':
      if (
        input.kind === 'useHeld' &&
        before.heldItemId === 'item_banana' &&
        after.heldItemId === null
      ) {
        builder.pushConsume('eat', 'bite', bananaId(before.heldPropId ?? 'item_banana'));
      }
      return builder.build();

    case 'q9AnotherGuineo':
      if (
        after.step === 'q9EatSecondGuineo' &&
        after.heldItemId === 'item_banana' &&
        (input.kind === 'speech' ||
          (input.kind === 'choice' && input.option === 'yes') ||
          input.kind === 'prop' ||
          input.kind === 'npc')
      ) {
        builder.pushHandOff('abuela', 'player', bananaId('item_banana'));
      }
      return builder.build();

    case 'q10GivePapaGuineo':
      if (
        input.kind === 'npc' &&
        input.id === 'papa' &&
        before.heldItemId === 'item_banana' &&
        after.heldItemId === null &&
        after.script['kitchenGuineo'] === 'given'
      ) {
        builder.pushHandOff('player', 'papa', before.heldPropId ?? 'item_banana');
      }
      return builder.build();

    case 'q10GivePapaJuice':
      if (
        input.kind === 'npc' &&
        input.id === 'papa' &&
        before.heldItemId === 'item_juice' &&
        after.heldItemId === null
      ) {
        builder.pushHandOff('player', 'papa', before.heldPropId ?? 'porch_juice_glass_full');
      }
      return builder.build();

    case 'q11NeedMessy': {
      const livingGlassId = 'living_empty_glass';
      if (
        before.heldItemId === null &&
        after.heldItemId === 'item_drinking_glass' &&
        after.script['livingEmptyGlass'] === 'held'
      ) {
        builder.pushPickUp(livingGlassId);
      } else if (
        before.heldItemId === 'item_drinking_glass' &&
        after.heldItemId === null &&
        after.script['livingEmptyGlass'] === 'on_table'
      ) {
        const tableId = pickItemId(availableItemIds, LIVING_TABLE_IDS, 'ta_fh_living_table');
        builder.pushPlace(livingGlassId, tableId);
      }
      return builder.build();
    }

    case 'q11SitKidChair':
      if (after.step === 'q11MamaChair') {
        builder.pushSit('player', 'living_chair_seat', 'player');
      }
      return builder.build();

    case 'q11MamaChair':
      if (after.step === 'q11KidSofa') {
        builder.release('player');
        builder.pushSit('mama', 'living_chair_seat', 'mama');
      }
      return builder.build();

    case 'q11KidSofa':
      if (after.step === 'q12GoFrontWater') {
        builder.release('player');
        builder.pushSit('player', 'living_sofa', 'player');
        if (availableActorIds.has('papa')) {
          builder.pushSit('papa', 'living_papa_sofa_seat', 'papa');
        }
      }
      return builder.build();

    case 'q12Ball1':
    case 'q12Ball2':
    case 'q12Ball3':
      if (before.step !== after.step && input.kind === 'prop') {
        const ballId =
          input.id === 'patio_ball_small'
            ? pickItemId(availableItemIds, ['patio_ball_small'], 'patio_ball_small')
            : pickItemId(
                availableItemIds,
                ['ta_fh_patio_ball', 'patio_ball_big', 'patio_ball_prop'],
                'ta_fh_patio_ball',
              );
        builder.push({
          action: 'playBall',
          mode: 'oneShot',
          roomId,
          actor: PLAYER_ACTOR,
          target: itemRef(ballId),
          vessel: null,
          contacts: [{ id: 'kick', effect: 'touch', prop: itemRef(ballId) }],
        });
      }
      return builder.build();

    case 'q13WashHands':
    case 'q15NeedMessySelf':
      if (before.step !== after.step) {
        builder.push({
          action: 'washHands',
          mode: 'oneShot',
          roomId,
          actor: PLAYER_ACTOR,
          target: { kind: 'spot', id: 'bathroom_sink' },
          vessel: null,
          contacts: [{ id: 'wash', effect: 'touch', prop: null }],
        });
      }
      return builder.build();

    case 'q13TakeEat':
      if (
        before.heldItemId === null &&
        after.heldItemId === 'item_banana' &&
        after.script['kitchenGuineo'] === 'held'
      ) {
        if (input.kind === 'npc' && availableActorIds.has('abuela')) {
          builder.pushHandOff('abuela', 'player', bananaId('item_banana'));
        } else {
          builder.pushPickUp(bananaId('item_banana'));
        }
      } else if (
        input.kind === 'useHeld' &&
        before.heldItemId === 'item_banana' &&
        after.heldItemId === null &&
        after.script['kitchenGuineo'] === 'eaten'
      ) {
        builder.pushConsume('eat', 'bite', bananaId(before.heldPropId ?? 'item_banana'));
      }
      return builder.build();

    case 'q14NeedTired':
      if (after.step === 'q14CheckCasa' && input.kind === 'prop') {
        const spotId =
          input.id === 'porch_chair_mama' || input.id === 'porch_chair_2'
            ? 'porch_chair_mama'
            : 'porch_chair_kid';
        builder.pushSit('player', spotId, 'player');
      }
      return builder.build();

    case 'q14CheckVaso':
      if (
        input.kind === 'prop' &&
        before.phase === 'task' &&
        after.phase === 'resolve' &&
        after.script['porchChairEmptyGlass'] === 'on_table'
      ) {
        const glassId = porchGlassId('ta_fh_front_drinking_glass');
        const glassProp = itemRef(glassId);
        builder.push({
          action: 'place',
          mode: 'oneShot',
          roomId,
          actor: PLAYER_ACTOR,
          target: { kind: 'spot', id: 'porch_side_table' },
          vessel: null,
          contacts: [
            { id: 'grab', effect: 'grab', prop: glassProp },
            { id: 'release', effect: 'release', prop: glassProp },
          ],
          requiredItemIds: [glassId],
        });
        if (availableActorIds.has('mama')) {
          builder.pushSit('mama', 'porch_chair_mama', 'mama');
        }
      }
      return builder.build();

    case 'q15CheckSeSienta':
      if (after.step === 'q15NeedMessySelf' && input.kind === 'prop') {
        const spotId = input.id === 'living_sofa' ? 'living_sofa' : 'living_chair_seat';
        builder.pushSit('player', spotId, 'player');
      }
      return builder.build();

    case 'q15SleepBed':
      if (
        input.kind === 'prop' &&
        before.phase !== 'sleep' &&
        after.phase === 'sleep' &&
        after.script['bedroomBed'] === 'tucked_in'
      ) {
        builder.push({
          action: 'bedtime',
          mode: 'sustained',
          roomId,
          actor: PLAYER_ACTOR,
          target: { kind: 'spot', id: 'bedroom_bed' },
          vessel: null,
          contacts: [{ id: 'tuckIn', effect: 'touch', prop: null }],
          sustainedKey: 'player',
        });
      } else if (input.kind === 'sleep' && after.step === 'q15Done') {
        builder.release('player', 'mama', 'papa');
      }
      return builder.build();

    default:
      return EMPTY_PLAN;
  }
}
