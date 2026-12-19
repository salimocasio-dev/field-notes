import {
  slotForStep,
  supportsHouseTurns,
  type TownPack,
  type TownPoint,
  type TownSave,
} from '@coqui/contracts';
import {
  FAMILY_HOUSE_GRAPH,
  FAMILY_HOUSE_ROOMS,
  type FamilyHouseInput,
  type FamilyHouseStep,
  type FamilyHouseView,
} from '@coqui/world';
import { getTownScene, worldPointToLayout, type ScenePropPlacement } from '@coqui/town-scenes';
import {
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  type FamilyHouseRoomTarget,
} from './porch-bindings.ts';

export {
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  type FamilyHouseRoomTarget,
} from './porch-bindings.ts';

const FAMILY_HOUSE_FLAG = 'quest.family_house';

/** Bound targets of a room (only the front porch has any). */
export function familyHouseBindingTargets(roomId: string | null): readonly FamilyHouseRoomTarget[] {
  return roomId === FAMILY_HOUSE_ROOMS.front ? FAMILY_HOUSE_FRONT_PORCH_BINDINGS : [];
}

export interface FamilyHouseDoorHop {
  readonly doorId: string;
  readonly nextRoomId: string;
}

/**
 * Computes the shortest sequence of Family House doorway hops from `fromRoomId` to `toRoomId`.
 * Returns an empty list if already in the target room or unreachable inside `family_house`.
 */
export function shortestFamilyHouseDoorPath(
  pack: TownPack,
  fromRoomId: string,
  toRoomId: string,
): readonly FamilyHouseDoorHop[] {
  if (fromRoomId === toRoomId) return [];
  const visited = new Set<string>([fromRoomId]);
  const queue: { readonly roomId: string; readonly path: readonly FamilyHouseDoorHop[] }[] = [
    { roomId: fromRoomId, path: [] },
  ];
  for (const node of queue) {
    const doorways = pack.rooms[node.roomId]?.doorways ?? [];
    for (const door of doorways) {
      if (door.targetKind !== 'room' || door.targetRoomId === null) continue;
      if (pack.rooms[door.targetRoomId]?.buildingId !== 'family_house') continue;
      if (visited.has(door.targetRoomId)) continue;
      const nextPath: readonly FamilyHouseDoorHop[] = [
        ...node.path,
        { doorId: door.id, nextRoomId: door.targetRoomId },
      ];
      if (door.targetRoomId === toRoomId) return nextPath;
      visited.add(door.targetRoomId);
      queue.push({ roomId: door.targetRoomId, path: nextPath });
    }
  }
  return [];
}

/**
 * For an engine that plays the house itself (it keeps its own doors shut): the Family House rooms
 * the learner can walk to right now, the one they are in among them. There the story opens one
 * way only: toward the room the step is set in. In that room no other room is open (a door the
 * step asks for there is knocked on, opened or closed, not walked through). `doorTargetId` is the
 * door the story accepts now (the one that glows). Every other room answers a pick with "opens
 * later". The unified house the Town feature plays has no closed rooms: this is not asked there.
 */
export function familyHouseOpenRoomIds(
  pack: TownPack,
  currentRoomId: string,
  stepRoomId: string,
  doorTargetId: string | null,
): ReadonlySet<string> {
  const open = new Set<string>([currentRoomId]);
  if (currentRoomId === stepRoomId || doorTargetId === null) return open;
  const door = pack.rooms[currentRoomId]?.doorways.find((d) => d.id === doorTargetId);
  if (door === undefined || door.targetKind !== 'room' || door.targetRoomId === null) return open;
  // Every room from the open door on to the step's room can be picked: a pick walks the doors in
  // turn.
  open.add(door.targetRoomId);
  for (const hop of shortestFamilyHouseDoorPath(pack, door.targetRoomId, stepRoomId)) {
    open.add(hop.nextRoomId);
  }
  return open;
}

export interface ScriptedFamilyHouseNpc {
  readonly npcId: string;
  readonly spotKey: string;
}

interface PorchStand {
  readonly x: number;
  readonly z: number;
  /**
   * Where the learner stands to talk to the person here or hand them something. Without it the
   * learner stops a step short of the person, on the side they come from.
   */
  readonly from?: { readonly x: number; readonly z: number };
}

/**
 * Where a person stands on the front porch for a spot key, in scene metres, and where the learner
 * stands to reach them. The pack's flat points for these keys sit in the house wall of the 3D
 * porch, and the scene's own points for the porch ones are the very places the learner walks to
 * (in front of the door, the window, the table). So each is a place of its own beside what the
 * step is about, never on the learner's way.
 *
 * The four porch columns stand at x -3.44, -0.92, 0.92 and 3.44 (z 0.04), between the street
 * camera and the porch. The camera follows the learner from side to side, so what a column covers
 * moves with them. Two things follow. A person must not stand where a column covers them from
 * somewhere the learner can be. And a drink is handed over between two people side by side in ONE
 * bay: with one of them each side of a column, the column is in front of the hands.
 *
 * `abuela_window_a1` is where Abuela (Quest 1, Quest 14) and Papi (Quest 8) come to be greeted:
 * inside the house, in the window alcove, seen through the open shutters. The learner greets them
 * from the porch in front of the window. A tap on someone there lands on the window, which is in
 * front of them, so the room reads a tap on the window as a tap on the person while the step asks
 * for the person and not the window (`windowTapTarget`).
 *
 * `abuela_door_a2` is where Abuela stands once she has come out (Quest 2 to Quest 7): on the
 * porch between the door and the window, in the window's bay, by the railing. She is handed the
 * water and the juice there, and spoken to in Quest 6 and Quest 7, by a learner who stops on her
 * door side, left of the column, so the glass changes hands in the open. Stopping a step short of
 * her on the way from the table, as the learner did before, put the learner behind the left inner
 * column and the glass behind it too. She is far enough from the door that a finger on the door
 * is never a finger on her.
 *
 * The learner is also sent to the window (x -2.11, z -1.12) and to the big plant (x -2.15,
 * z -0.84) while she stands there, and she is 0.6 m clear of both: by the railing is the one
 * part of the bay that is. The learner cannot then stand straight beside her: 0.6 m to her right
 * on her own line is behind the column from the street. So they stop to her right and a step
 * further back, more beside her than behind, clear of the column and with the glass passing in
 * the open. They are more than two bodies' reach apart (0.62 m), which is where a stage that
 * makes room between two people at a hand-over leaves them be: nearer, it would push the learner
 * back, towards the column.
 *
 * Mamá leads, so she is next to what the step is about. Her door place is right of the door and
 * her window place left of it, both in the middle bay, out of the door's swing (x -0.66 to 0.66,
 * z -2.0 to -1.0). Her table place is at the table itself, at the far end of the table's bay,
 * past the places the learner picks the glasses up from: the learner hands her a drink from
 * beside her without a column in front of it. From her old place in the middle bay the glass
 * crossed the right inner column. There is little room at that end: she is 0.6 m past where the
 * learner stands for the far chair (x 2.36), a body's width off the outer column and the edge of
 * the floor, and between the table and the railing. At the table she is in front of the far
 * chair, so at the steps that ask for a chair she is at her door place (`mamaFrontPorchSpot`).
 *
 * `test/porch-staging.test.ts` checks all of this on the real scene and with the real stage
 * camera: each place is on free floor, clear of the columns, the railing and the door's swing and
 * 0.6 m from every place the learner is sent to; nobody is behind a column from wherever the
 * learner stands, on a phone and on a desktop; and at every hand-over the two people and the
 * glass between them are in view.
 */
const FRONT_PORCH_STAND_POINTS: Readonly<Record<string, PorchStand>> = {
  mama_door_m1: { x: 0.48, z: -0.68 },
  mama_window_mw: { x: -0.48, z: -0.68 },
  mama_table_m2: { x: 2.97, z: -0.52, from: { x: 2.31, z: -0.5 } },
  abuela_window_a1: { x: -2.11, z: -2.3, from: { x: -2.11, z: -1.12 } },
  abuela_door_a2: { x: -1.72, z: -0.38, from: { x: -1.22, z: -0.78 } },
};

/** Spot keys with an authored standing place on the front porch. */
export const FRONT_PORCH_STAND_SPOT_KEYS: readonly string[] = Object.keys(FRONT_PORCH_STAND_POINTS);

/**
 * The floor point (layout units) a scripted person stands on for `spotKey`, when the feature
 * stages that spot itself; null means the pack's own point for the key applies.
 */
export function familyHouseStandPoint(roomId: string | null, spotKey: string): TownPoint | null {
  if (roomId !== FAMILY_HOUSE_ROOMS.front) return null;
  const stand = FRONT_PORCH_STAND_POINTS[spotKey];
  const scene = getTownScene(roomId);
  if (stand === undefined || scene === null) return null;
  return worldPointToLayout(scene.floorSpace, stand);
}

/** How near a person is to a staged place to be standing at it, in scene metres. */
const AT_STAND_REACH = 0.05;

function standAt(
  roomId: string | null,
  at: { readonly x: number; readonly z: number },
): readonly [string, PorchStand] | null {
  if (roomId !== FAMILY_HOUSE_ROOMS.front) return null;
  return (
    Object.entries(FRONT_PORCH_STAND_POINTS).find(
      ([, stand]) => Math.hypot(stand.x - at.x, stand.z - at.z) <= AT_STAND_REACH,
    ) ?? null
  );
}

/**
 * Where the learner stands (scene metres) to reach a person who is at `at`, when that is a staged
 * porch place with a place of its own to be reached from; null for anywhere else.
 */
export function familyHouseStandApproach(
  roomId: string | null,
  at: { readonly x: number; readonly z: number },
): { readonly x: number; readonly z: number } | null {
  return standAt(roomId, at)?.[1].from ?? null;
}

/** The spot key of the window alcove: whoever is there is inside the house, behind the window. */
export const FRONT_WINDOW_SPOT_KEY = 'abuela_window_a1';

/** The stage item the porch window is drawn as. */
const FRONT_WINDOW_STAGE_ID = 'ta_fh_front_window';

/** How near the alcove point a person is to be standing in the window, in layout units. */
const IN_WINDOW_REACH = 1;

/**
 * What a tap at the porch window means while someone stands in it. The window and the person in
 * the alcove are drawn in the same place, so the stage answers a finger there with either one:
 * the person where their body is, the window around them. The step says which is meant. While it
 * asks for the person (the guide is over them) and not the window, a tap on the window is a tap
 * on the person. While it asks for the window and not the person, a tap on the person is a tap on
 * the window. Null leaves the tap as the stage gave it.
 */
export function windowTapTarget(
  snapshot: {
    readonly roomId: string | null;
    readonly actors: readonly { readonly id: string; readonly kind: string; readonly position: TownPoint }[];
    readonly items: readonly { readonly id: string; readonly state: string }[];
  },
  target: { readonly kind: string; readonly id?: string },
): { readonly kind: 'actor'; readonly id: string } | { readonly kind: 'item'; readonly id: string } | null {
  if (snapshot.roomId !== FAMILY_HOUSE_ROOMS.front) return null;
  const alcove = familyHouseStandPoint(snapshot.roomId, FRONT_WINDOW_SPOT_KEY);
  if (alcove === null) return null;
  const inWindow = snapshot.actors.filter(
    (actor) =>
      actor.kind === 'npc' &&
      Math.hypot(actor.position.x - alcove.x, actor.position.y - alcove.y) <= IN_WINDOW_REACH,
  );
  const windowAsked = snapshot.items.some(
    (item) => item.id === FRONT_WINDOW_STAGE_ID && item.state === 'highlighted',
  );
  const asked = inWindow.find((actor) =>
    snapshot.items.some(
      (item) => item.state === 'highlighted' && guideActorNpcId(item.id) === actor.id,
    ),
  );
  if (target.kind === 'item' && target.id === FRONT_WINDOW_STAGE_ID) {
    return !windowAsked && asked !== undefined ? { kind: 'actor', id: asked.id } : null;
  }
  if (target.kind === 'actor' && inWindow.some((actor) => actor.id === target.id)) {
    return windowAsked && asked === undefined ? { kind: 'item', id: FRONT_WINDOW_STAGE_ID } : null;
  }
  return null;
}

const MAMA_PORCH_DOOR_STEPS: ReadonlySet<FamilyHouseStep> = new Set<FamilyHouseStep>([
  'q1TapDoor',
  'q2OpenDoor',
  'q2CloseDoor',
  'q7CloseWindowFinal',
  'q8TapHouse',
  'q8CheckPuerta',
  'q8GreetPapi',
  'q8OpenDoorPapi',
  'q14CheckCasa',
  'q14CheckCierra',
  'q15CheckAbre',
]);

const MAMA_PORCH_WINDOW_STEPS: ReadonlySet<FamilyHouseStep> = new Set<FamilyHouseStep>([
  'q1TapWindow',
  'q1MeetAbuela',
  'q1TapWindowAgain',
  'q2HowAreYou',
  'q7CheckVentana',
  'q7CloseWindow',
  'q7OpenWindow',
  'q14HelloAbuela',
]);

/** Steps that ask for a porch chair: from her table place Mamá is in front of the far one. */
const MAMA_PORCH_CHAIR_STEPS: ReadonlySet<FamilyHouseStep> = new Set<FamilyHouseStep>([
  'q14NeedTired',
  'q14CheckSilla',
]);

/**
 * Where Mamá stands on the front porch for a step: she leads, so she is next to what the step is
 * about. The greeting is at the foot of the steps; door and window steps by the door and the
 * window; serving, watering and resting steps by the table. At a step that asks for a chair she
 * is by the door, so both chairs can be tapped. When the step is in another room she waits by the
 * door, the way in.
 */
export function mamaFrontPorchSpot(step: FamilyHouseStep): string {
  if (step === 'q0SayMami') return 'mama_spot';
  if (FAMILY_HOUSE_GRAPH[step].room !== FAMILY_HOUSE_ROOMS.front) return 'mama_door_m1';
  if (MAMA_PORCH_DOOR_STEPS.has(step) || MAMA_PORCH_CHAIR_STEPS.has(step)) return 'mama_door_m1';
  if (MAMA_PORCH_WINDOW_STEPS.has(step)) return 'mama_window_mw';
  return 'mama_table_m2';
}

const TARGET_TO_FAMILY_HOUSE_PROP: Readonly<Record<string, string>> = {
  ta_fh_front_window: 'porch_shutters',
  front_window: 'porch_shutters',
  item_window: 'porch_shutters',
  ta_fh_front_water: 'porch_table_water',
  front_water: 'porch_table_water',
  ta_fh_front_juice: 'porch_table_juice',
  front_juice: 'porch_table_juice',
  ta_fh_front_drinking_glass: 'porch_chair_empty_glass',
  front_drinking_glass: 'porch_chair_empty_glass',
  porch_chair_empty_glass: 'porch_chair_empty_glass',
  ta_fh_front_chair: 'porch_chair_kid',
  front_chair_1: 'porch_chair_kid',
  porch_chair_kid: 'porch_chair_kid',
  ta_fh_front_chair_2: 'porch_chair_mama',
  front_chair_2: 'porch_chair_mama',
  porch_chair_mama: 'porch_chair_mama',
  ta_fh_living_table: 'living_table',
  living_coffee_table_prop: 'living_table',
  ta_fh_living_chair: 'living_chair',
  living_chair_prop: 'living_chair',
  ta_fh_living_sofa: 'living_sofa',
  living_sofa_prop: 'living_sofa',
  living_empty_glass: 'living_empty_glass',
  ta_fh_kitchen_banana: 'kitchen_guineo',
  kitchen_banana: 'kitchen_guineo',
  ta_fh_patio_flower: 'patio_flowers',
  patio_flower_prop: 'patio_flowers',
  ta_fh_patio_ball: 'patio_ball_big',
  patio_ball_big: 'patio_ball_big',
  patio_ball_small: 'patio_ball_small',
  ta_fh_bathroom_soap: 'bathroom_sink',
  ta_fh_bathroom_shower: 'bathroom_sink',
  bath_vanity_cabinet: 'bathroom_sink',
  bath_vanity_sink: 'bathroom_sink',
  ta_fh_bedroom_bed: 'bedroom_bed',
  bedroom_bed_prop: 'bedroom_bed',
};

/** What the house calls the empty glass once the learner has picked it up. */
export const EMPTY_GLASS_HELD_PROP_ID = 'item_drinking_glass';

/**
 * Where the porch's empty glass is drawn: on the chair it was left on, or on the table. The story
 * writes `held` when the reply to the pick-up has been said, which can be before the hand is on
 * the glass, and writes `on_table` only when the reply to the put-down has been said. So while the
 * learner still holds it, `held` is still the chair (the glass does not jump to the table for the
 * hand to reach), and once they have put it down `held` is already the table (it does not jump
 * back to the chair).
 */
export function porchEmptyGlassAnchorId(
  script: Readonly<Record<string, unknown>>,
  heldPropId: string | null = null,
): 'porch_chair_empty_glass_on_chair' | 'porch_chair_empty_glass' {
  const at = script['porchChairEmptyGlass'];
  return at === 'on_chair' || (at === 'held' && heldPropId === EMPTY_GLASS_HELD_PROP_ID)
    ? 'porch_chair_empty_glass_on_chair'
    : 'porch_chair_empty_glass';
}

/** The scene prop a bound target sits on, or undefined when the room scene lacks it. */
export function bindingAnchorProp(
  roomId: string | null,
  binding: FamilyHouseRoomTarget,
): ScenePropPlacement | undefined {
  if (roomId === null || binding.sceneAnchorPropId === undefined) return undefined;
  return getTownScene(roomId)?.props.find((prop) => prop.id === binding.sceneAnchorPropId);
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function readHouseScriptState(
  worldFlags: Readonly<Record<string, unknown>>,
): Readonly<Record<string, unknown>> {
  const raw = worldFlags[FAMILY_HOUSE_FLAG];
  if (!isRecord(raw)) return {};
  return isRecord(raw['scriptState']) ? raw['scriptState'] : {};
}

/**
 * The stage ids that stand for one canonical house prop in a room: the scene touch-area ids and
 * prop ids that map to it, the bound anchor prop (by id and `touchAreaId`), and the prop id itself
 * (scripted props use their own id). Pure: callers intersect it with the ids the snapshot holds.
 */
export function familyHouseStageIdsForProp(
  roomId: string | null,
  propId: string,
): readonly string[] {
  const ids = new Set<string>([propId]);
  for (const [stageId, mapped] of Object.entries(TARGET_TO_FAMILY_HOUSE_PROP)) {
    if (mapped === propId) ids.add(stageId);
  }
  for (const binding of familyHouseBindingTargets(roomId)) {
    if (binding.id !== propId || binding.sceneAnchorPropId === undefined) continue;
    ids.add(binding.sceneAnchorPropId);
    const anchor = bindingAnchorProp(roomId, binding);
    if (anchor?.touchAreaId != null) ids.add(anchor.touchAreaId);
  }
  return [...ids];
}

/**
 * What the learner holds, by the id the house gives the held thing, and the porch prop it was
 * picked up from. The house calls a held drink `porch_water_glass_full` or
 * `porch_juice_glass_full`; the glass on the table is another id (`porch_table_water`, drawn as
 * `ta_fh_front_water`). The empty glass of Quest 7 is `item_drinking_glass` in the hand and
 * `porch_chair_empty_glass` (drawn as `ta_fh_front_drinking_glass`) on the porch.
 */
const HELD_PROP_SOURCE_PROP: Readonly<Record<string, string>> = {
  porch_water_glass_full: 'porch_table_water',
  porch_juice_glass_full: 'porch_table_juice',
};

/** Where an empty glass the learner holds was picked up: the porch's, or the living room's. */
export type EmptyGlassSource = 'porch' | 'living';

/**
 * Which empty glass the learner holds, from the saved house state. The house has two and calls
 * both `item_drinking_glass` in the hand: Abuela's on the porch (Quest 7) and Papi's in the living
 * room (Quest 11). With the whole house open, Papi's can be carried out to the porch, where
 * Abuela's still stands on the table. So which one is held is read from the save, never from the
 * room the learner is in: the story writes `held` for the glass that was picked up
 * (`porchChairEmptyGlass` or `livingEmptyGlass`) in the same step that gives it. A save that says
 * nothing of the porch's glass (an older one) has that one held, unless Papi's is.
 */
export function heldEmptyGlassSource(script: Readonly<Record<string, unknown>>): EmptyGlassSource {
  if (script['livingEmptyGlass'] === 'held') return 'living';
  const porchGlass = script['porchChairEmptyGlass'];
  return porchGlass === 'held' || typeof porchGlass !== 'string' ? 'porch' : 'living';
}

/** The porch prop a held thing was picked up from, in this room; undefined when it has none here. */
function heldSourceProp(
  roomId: string | null,
  heldPropId: string,
  emptyGlassFrom: EmptyGlassSource,
): string | undefined {
  if (heldPropId === EMPTY_GLASS_HELD_PROP_ID) {
    // Papi's glass from the living room (Quest 11) is not the porch's, wherever it is carried.
    return roomId === FAMILY_HOUSE_ROOMS.front && emptyGlassFrom === 'porch'
      ? 'porch_chair_empty_glass'
      : undefined;
  }
  return HELD_PROP_SOURCE_PROP[heldPropId];
}

/**
 * How the stage has a held thing in the learner's hand once an action has put it there.
 *
 * - `kept`: it stays, between actions and while they walk, whatever becomes of the action that put
 *   it there. Every stage does this for a full glass from the porch table.
 * - `keptOnceOver`: it stays once that action has run to its end. Cut short before then, the stage
 *   puts the thing back where it was. This is the empty glass on a stage that carries the porch's
 *   glasses (`stageCarriesGlass`, see `stageKeepsGlassInHand`).
 * - `held`: it is there only while an action holds it, and is put down the moment that action is
 *   over. This is the empty glass on any other stage, and anything else.
 */
export type HandKeeping = 'kept' | 'keptOnceOver' | 'held';

/** How the stage has this held thing in the hand (see `HandKeeping`). */
export function familyHouseHeldKeeping(
  heldPropId: string | null | undefined,
  stageCarriesGlass = false,
): HandKeeping {
  if (heldPropId == null) return 'held';
  if (heldPropId === EMPTY_GLASS_HELD_PROP_ID) return stageCarriesGlass ? 'keptOnceOver' : 'held';
  return HELD_PROP_SOURCE_PROP[heldPropId] !== undefined ? 'kept' : 'held';
}

/**
 * Whether the stage keeps this held thing in the learner's hand by itself, between actions and
 * while they walk: anything it does not have there only while an action holds it.
 */
export function familyHouseHeldStaysInHand(
  heldPropId: string | null | undefined,
  stageCarriesGlass = false,
): boolean {
  return familyHouseHeldKeeping(heldPropId, stageCarriesGlass) !== 'held';
}

/**
 * The stage ids of the thing on the porch that what is held was picked up from: the glass on the
 * table for a held drink, the empty glass for the empty glass. Empty for nothing held and for
 * anything else. This is what the stage can put in the learner's hand, so it may only leave its
 * place once it is in the hand. `emptyGlassFrom` says which of the house's two empty glasses is
 * the one held (`heldEmptyGlassSource`); it matters for nothing else.
 */
export function familyHouseHeldSourceStageIds(
  roomId: string | null,
  heldPropId: string | null | undefined,
  emptyGlassFrom: EmptyGlassSource,
): ReadonlySet<string> {
  const ids = new Set<string>();
  if (heldPropId == null || heldPropId === '') return ids;
  const sourceProp = heldSourceProp(roomId, heldPropId, emptyGlassFrom);
  if (sourceProp !== undefined) {
    for (const stageId of familyHouseStageIdsForProp(roomId, sourceProp)) ids.add(stageId);
    // The scene's chair glass carries the held id as its own item id: hiding "what is held" hides
    // the glass on the chair too. So that id is the chair glass's as much as the others are, and
    // stays drawn with them until a hand has closed on the glass.
    if (heldPropId === EMPTY_GLASS_HELD_PROP_ID) ids.add(heldPropId);
  }
  return ids;
}

/**
 * The stage ids to hide while the learner holds something: the held id itself, and every stage id
 * of the thing it was picked up from, so the glass in the hand is not also still on the table.
 * Holding the water hides the water on the table and never the juice, and the other way round.
 *
 * On the porch the empty glass's held id is also the item id of the porch's own glass, so hiding
 * "what is held" hides that glass. While the glass held is Papi's from the living room, nothing on
 * the porch stands for it: nothing is hidden there, and the porch's glass stays where it is.
 */
export function familyHouseHeldHiddenStageIds(
  roomId: string | null,
  heldPropId: string | null | undefined,
  emptyGlassFrom: EmptyGlassSource,
): ReadonlySet<string> {
  const ids = new Set<string>();
  if (heldPropId == null || heldPropId === '') return ids;
  const namesAnotherGlassHere =
    heldPropId === EMPTY_GLASS_HELD_PROP_ID &&
    roomId === FAMILY_HOUSE_ROOMS.front &&
    emptyGlassFrom !== 'porch';
  if (!namesAnotherGlassHere) ids.add(heldPropId);
  for (const stageId of familyHouseHeldSourceStageIds(roomId, heldPropId, emptyGlassFrom)) {
    ids.add(stageId);
  }
  return ids;
}

type HouseEdge = (typeof FAMILY_HOUSE_GRAPH)[FamilyHouseStep]['edges'][number];

/** An edge that changes something when taken: a bare hint beat ("not the house, the door") does not. */
function edgeMakesProgress(edge: HouseEdge): boolean {
  return (
    edge.next !== undefined ||
    edge.phase !== undefined ||
    edge.held !== undefined ||
    edge.met !== undefined ||
    edge.set !== undefined ||
    edge.need !== undefined ||
    edge.check !== undefined
  );
}

/**
 * The stage ids that must glow at a Family House step. The stage draws ONE guide beacon, at the
 * last highlighted item, so glow is only ever put on a prop that is a CORRECT input right now:
 * the prop targets of the step's edges that the reducer would accept in this exact state. The
 * gates mirror `allowedEdge` in `@coqui/world`: the player is in the step's room, the phase equals
 * the edge's `from` (default `task`), `requireHeld` is unset or equals the held item, `draws`
 * contains the saved `q12Draw`, and every `when` field equals the saved script field. Wrong
 * (distractor) props never glow. A door that is the right input glows through
 * `familyHouseHighlightDoorIds`, and a person who is the right input through
 * `familyHouseHighlightNpcIds`. `fields` is the saved script state (the engine persists all house
 * fields).
 */
export function familyHouseHighlightStageIds(
  roomId: string | null,
  step: FamilyHouseStep,
  phase: string,
  heldItemId: string | null,
  fields: Readonly<Record<string, unknown>>,
): ReadonlySet<string> {
  const ids = new Set<string>();
  const propIds = new Set<string>();
  for (const edge of correctEdgesNow(roomId, step, phase, heldItemId, fields)) {
    if (edge.on.kind !== 'prop') continue;
    for (const id of edge.on.ids) propIds.add(id);
  }
  for (const propId of propIds) {
    for (const stageId of familyHouseStageIdsForProp(roomId, propId)) ids.add(stageId);
  }
  return ids;
}

/**
 * The doorways that must glow at a Family House step because the door itself is the correct
 * input right now ("knock on the door", "open the door", "close the door"), under the same gates
 * as `familyHouseHighlightStageIds`. The door that leads toward another room's step is marked
 * separately (the view's `doorTarget`).
 */
export function familyHouseHighlightDoorIds(
  roomId: string | null,
  step: FamilyHouseStep,
  phase: string,
  heldItemId: string | null,
  fields: Readonly<Record<string, unknown>>,
): ReadonlySet<string> {
  const ids = new Set<string>();
  for (const edge of correctEdgesNow(roomId, step, phase, heldItemId, fields)) {
    if (edge.on.kind !== 'door') continue;
    for (const id of edge.on.ids) ids.add(id);
  }
  return ids;
}

/** What a guide item for a person is called on the stage: `guide:actor:<npcId>`. */
export const GUIDE_ACTOR_ITEM_PREFIX = 'guide:actor:';

/** The stage item that puts the guide over a person. It is never a thing of the room. */
export function guideActorItemId(npcId: string): string {
  return `${GUIDE_ACTOR_ITEM_PREFIX}${npcId}`;
}

/** The person a guide item stands for, or null when the id is an ordinary stage item. */
export function guideActorNpcId(stageItemId: string): string | null {
  if (!stageItemId.startsWith(GUIDE_ACTOR_ITEM_PREFIX)) return null;
  const npcId = stageItemId.slice(GUIDE_ACTOR_ITEM_PREFIX.length);
  return npcId === '' ? null : npcId;
}

/**
 * The people who must be marked at a Family House step because tapping the PERSON is the correct
 * input right now ("say hello to Mamá", "give Abuela the water", "say goodbye"), under the same
 * gates as `familyHouseHighlightStageIds`: the step's room, the phase, what is held, the draw and
 * the saved script fields. Without it nothing on screen says who to tap, and the learner is left
 * to guess. A person only ever named by a hint (`wrong`) is not marked.
 */
export function familyHouseHighlightNpcIds(
  roomId: string | null,
  step: FamilyHouseStep,
  phase: string,
  heldItemId: string | null,
  fields: Readonly<Record<string, unknown>>,
): ReadonlySet<string> {
  const ids = new Set<string>();
  for (const edge of correctEdgesNow(roomId, step, phase, heldItemId, fields)) {
    if (edge.on.kind !== 'npc') continue;
    for (const id of edge.on.ids) ids.add(id);
  }
  return ids;
}

/** The step's edges the reducer would accept in this exact state and that change something. */
function correctEdgesNow(
  roomId: string | null,
  step: FamilyHouseStep,
  phase: string,
  heldItemId: string | null,
  fields: Readonly<Record<string, unknown>>,
): readonly HouseEdge[] {
  const node = FAMILY_HOUSE_GRAPH[step];
  if (roomId !== node.room) return [];
  return node.edges.filter((edge) => {
    if (!edgeMakesProgress(edge)) return false;
    if (phase !== (edge.from ?? 'task')) return false;
    if (edge.requireHeld !== undefined && edge.requireHeld !== heldItemId) return false;
    if (edge.draws !== undefined && !edge.draws.some((draw) => draw === fields['q12Draw'])) {
      return false;
    }
    return Object.entries(edge.when ?? {}).every(([key, value]) => fields[key] === value);
  });
}

/**
 * Maps a rendered scene `touchAreaId`, `prop.id`, or `itemId` to the canonical `FamilyHouseInput`
 * expected by `FAMILY_HOUSE_GRAPH`.
 */
export function resolveFamilyHouseTargetInput(
  roomId: string | null,
  targetId: string,
  itemId?: string | null,
): FamilyHouseInput {
  if (
    roomId === FAMILY_HOUSE_ROOMS.front &&
    (targetId === 'ta_fh_front_door' || targetId === 'door_to_living' || itemId === 'item_door')
  ) {
    return { kind: 'door', id: 'door_to_living' };
  }
  for (const binding of familyHouseBindingTargets(roomId)) {
    const anchor = bindingAnchorProp(roomId, binding);
    if (
      targetId === binding.sceneAnchorPropId ||
      (anchor?.touchAreaId != null && targetId === anchor.touchAreaId)
    ) {
      return { kind: 'prop', id: binding.id };
    }
  }
  if (targetId === 'patio_ball_prop') {
    return { kind: 'prop', id: 'patio_ball_big' };
  }
  const mappedById = TARGET_TO_FAMILY_HOUSE_PROP[targetId];
  if (mappedById !== undefined) {
    return { kind: 'prop', id: mappedById };
  }
  if (itemId != null) {
    const mappedByItem = TARGET_TO_FAMILY_HOUSE_PROP[itemId];
    if (mappedByItem !== undefined) {
      return { kind: 'prop', id: mappedByItem };
    }
  }
  return { kind: 'prop', id: targetId };
}

/**
 * Exposes scripted Family House props that do not have a dedicated touchArea in the base room JSON
 * so 3D stage snapshots, accessible room target lists, and fatal-error fallbacks can all tap them.
 */
export function extraFamilyHouseRoomTargets(
  roomId: string | null,
  familyHouse: FamilyHouseView | null,
  worldFlags: Readonly<Record<string, unknown>>,
): readonly FamilyHouseRoomTarget[] {
  if (familyHouse === null || roomId === null) return [];
  const script = readHouseScriptState(worldFlags);
  switch (roomId) {
    case FAMILY_HOUSE_ROOMS.front: {
      const targets: FamilyHouseRoomTarget[] = [...FAMILY_HOUSE_FRONT_PORCH_BINDINGS];
      if (
        script['porchUmbrella'] === 'on_chair' ||
        (familyHouse.step === 'q14CheckVaso' && script['porchUmbrella'] === undefined)
      ) {
        targets.push({
          id: 'porch_umbrella',
          itemId: null,
          interactionAnchorId: 'porch_umbrella',
        });
      }
      return targets;
    }
    case FAMILY_HOUSE_ROOMS.living:
      if (
        script['livingEmptyGlass'] === 'on_sofa' ||
        (familyHouse.step === 'q11NeedMessy' &&
          script['livingEmptyGlass'] === undefined &&
          familyHouse.heldItemId !== 'item_drinking_glass')
      ) {
        return [
          {
            id: 'living_empty_glass',
            itemId: 'item_drinking_glass',
            interactionAnchorId: 'living_empty_glass',
          },
        ];
      }
      return [];
    case FAMILY_HOUSE_ROOMS.patio:
      return [
        {
          id: 'patio_ball_small',
          itemId: 'adj_small',
          interactionAnchorId: 'patio_ball_small',
        },
      ];
    case FAMILY_HOUSE_ROOMS.bathroom:
      return [
        {
          id: 'bathroom_sink',
          itemId: 'item_soap',
          interactionAnchorId: 'bathroom_sink',
          spotKey: 'sink',
        },
      ];
    default:
      return [];
  }
}

function stepMentionsNpc(step: FamilyHouseStep, npcId: string): boolean {
  const spec = FAMILY_HOUSE_GRAPH[step];
  const inEdges = spec.edges.some(
    (edge) => edge.on.kind === 'npc' && edge.on.ids.includes(npcId),
  );
  if (inEdges) return true;
  return (
    spec.wrong?.some((entry) => entry.on.kind === 'npc' && entry.on.ids.includes(npcId)) === true
  );
}

/**
 * Computes scripted Family House NPC placements from `quest.family_house.scriptState` and the
 * active quest step so story cast members (e.g. Abuela at the window on Day 1, Papi, Sofía) are
 * present and actionable in both the 3D stage and accessible room HUD.
 */
export function scriptedFamilyHouseNpcs(
  roomId: string | null,
  familyHouse: FamilyHouseView | null,
  worldFlags: Readonly<Record<string, unknown>>,
): readonly ScriptedFamilyHouseNpc[] {
  if (familyHouse === null || roomId === null) return [];
  const script = readHouseScriptState(worldFlags);
  const npcs: ScriptedFamilyHouseNpc[] = [];
  const step = familyHouse.step;

  // A step asks for someone in this room only when it is set in this room: with the whole house
  // open, the learner can be on the porch while the step (and the person) is in the kitchen.
  const stepAsksHereFor = (npcId: string): boolean =>
    FAMILY_HOUSE_GRAPH[step].room === roomId && stepMentionsNpc(step, npcId);

  if (roomId === FAMILY_HOUSE_ROOMS.front) {
    npcs.push({ npcId: 'mama', spotKey: mamaFrontPorchSpot(step) });
    // Abuela is on the porch only once she has come out, and at the window only when the story
    // has brought her to it. Before the window is first opened and after it is closed on her she
    // is inside, out of sight: nobody stands on the porch in her place. A save that does not say
    // where she is (an older one) still shows her, at the window, at a step that asks for her.
    const abuelaAt = script['abuelaAt'];
    if (abuelaAt === 'at_window') {
      npcs.push({ npcId: 'abuela', spotKey: FRONT_WINDOW_SPOT_KEY });
    } else if (abuelaAt === 'porch') {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela_door_a2' });
    } else if (typeof abuelaAt !== 'string' && stepAsksHereFor('abuela')) {
      npcs.push({ npcId: 'abuela', spotKey: FRONT_WINDOW_SPOT_KEY });
    }
    const papaAt = script['papaAt'];
    if (papaAt === 'at_window' || (typeof papaAt !== 'string' && stepAsksHereFor('papa'))) {
      npcs.push({ npcId: 'papa', spotKey: FRONT_WINDOW_SPOT_KEY });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.living) {
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
    if (
      script['papaAt'] === 'inside' ||
      script['papaLivingSeatId'] != null ||
      stepAsksHereFor('papa')
    ) {
      npcs.push({ npcId: 'papa', spotKey: 'papa' });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.kitchen) {
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
    if (
      script['abuelaAt'] === 'kitchen' ||
      script['abuelaKitchenSeated'] === true ||
      step.startsWith('q9') ||
      step.startsWith('q13') ||
      stepAsksHereFor('abuela')
    ) {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela' });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.patio) {
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
    if (step.startsWith('q12') || stepAsksHereFor('hermana')) {
      npcs.push({ npcId: 'hermana', spotKey: 'hermana' });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.bathroom || roomId === FAMILY_HOUSE_ROOMS.bedroom) {
    // Mamá leads Quest 13 and Quest 15 (wash hands, bedtime), so she must be on stage to speak.
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
  }

  return npcs;
}

/**
 * Whether the porch window's shutters are open. They are closed until the story opens them and
 * closed again when it shuts them (`porchShutters`), so Abuela is inside and out of sight until
 * the window is opened on her. They are also open whenever someone stands in the window (a save
 * that puts a person there without saying the window is open must not hide them behind it). Null
 * when there is no house story on this porch: the stage then works its shutters by itself.
 */
export function porchShuttersOpen(
  roomId: string | null,
  familyHouse: FamilyHouseView | null,
  worldFlags: Readonly<Record<string, unknown>>,
): boolean | null {
  if (roomId !== FAMILY_HOUSE_ROOMS.front || familyHouse === null) return null;
  if (readHouseScriptState(worldFlags)['porchShutters'] === 'open') return true;
  return scriptedFamilyHouseNpcs(roomId, familyHouse, worldFlags).some(
    ({ spotKey }) => spotKey === FRONT_WINDOW_SPOT_KEY,
  );
}

/**
 * Determines whether a handled Family House speech turn actually accepted the learner's answer
 * versus recording a miss, redirect, or assisted close-out (including second-miss assisted plain
 * turns on later steps beyond `q0SayMami`).
 */
export function wasFamilyHouseSpeechAccepted(
  pack: TownPack,
  beforeStep: FamilyHouseStep,
  beforeSave: TownSave,
  afterSave: TownSave,
): boolean {
  const before = readHouseScriptState(beforeSave.worldFlags);
  const after = readHouseScriptState(afterSave.worldFlags);
  const beforeMisses = typeof before['turnMissCount'] === 'number' ? before['turnMissCount'] : 0;
  const afterMisses = typeof after['turnMissCount'] === 'number' ? after['turnMissCount'] : 0;
  const beforeRedirect = before['turnRedirectUsed'] === true;
  const afterRedirect = after['turnRedirectUsed'] === true;
  const beforeClosed = before['houseSpeechClosed'] === true;
  const afterClosed = after['houseSpeechClosed'] === true;
  const afterBeats = Array.isArray(after['headlessBeats']) ? after['headlessBeats'] : [];
  const firstBeat = typeof afterBeats[0] === 'string' ? afterBeats[0] : null;
  const slot =
    supportsHouseTurns(pack) && pack.houseTurns !== null
      ? slotForStep(pack.houseTurns, beforeStep)
      : null;
  const assistedModelBeat = slot?.modelLineKeys['plain'] ?? null;
  const isMissOrAssist =
    afterMisses > beforeMisses ||
    (afterRedirect && !beforeRedirect) ||
    (afterClosed && !beforeClosed) ||
    after['headlessPhase'] === 'turn' ||
    firstBeat === 'q00_1_h1' ||
    firstBeat === 'q00_1_h2' ||
    firstBeat === 'q00_runtime_ahora_tu' ||
    (assistedModelBeat !== null && firstBeat === assistedModelBeat);
  return !isMissOrAssist;
}
