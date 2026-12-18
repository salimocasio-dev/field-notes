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
 * The Family House rooms the learner can walk to right now, the one they are in among them. While
 * a quest is on, the story opens one way only: toward the room the step is set in. In that room no
 * other room is open (a door the step asks for there is knocked on, opened or closed, not walked
 * through). `doorTargetId` is the door the story accepts now (the one that glows). Every other
 * room answers a pick with "opens later".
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

/**
 * Where a person stands on the front porch for a spot key, in scene metres. The pack's flat points
 * for these keys sit in the house wall of the 3D porch, and the scene's own points for them are
 * the very places the learner walks to (in front of the door, the window, the table). So each is
 * a place of its own beside what the step is about, never on the learner's way.
 * `test/town-movement.test.tsx` checks each one is on the walkable floor and clear of every place
 * the learner is sent to.
 *
 * `abuela_window_a1` is where Abuela (Quest 1) and Papi (Quest 8) come to be greeted. The pack and
 * the scene both put it behind the shutters, where a tap on the person lands on the window instead
 * and the greeting can never be given. It is on the porch beside the window, on the door side, and
 * Mamá's window place is past the column in the middle bay, so the person, Mamá and the window
 * never cover one another on a phone. It is a step out from the wall: right against it (z -1.22)
 * one shoulder was behind the left inner column on a desktop when the learner stood at the right
 * end of the porch. `test/porch-greeting-picks.test.tsx` taps all three through the real stage
 * picker.
 *
 * `abuela_door_a2` is where Abuela stands once she has come out (Quest 2 to Quest 7): she is handed
 * the water and the juice there, and tapped again in Quest 6. Right beside the door frame she stood
 * behind the left porch column and against the door's own hit box, so a finger on her missed or
 * opened the door. She stands a step out and to the side instead: in front of the wall between the
 * door and the window, clear of the column, the door and the place the learner knocks from.
 * `test/porch-abuela-door-picks.test.tsx` taps her and the door through the real stage picker on a
 * phone and on a desktop.
 *
 * Mamá's three places are all in the middle bay of the porch, between the two inner columns (the
 * four columns stand at x -3.44, -0.92, 0.92 and 3.44, z 0.04). The camera looks from the street
 * and follows the learner from side to side, so a place further back or nearer a column than these
 * is drawn behind a column from somewhere the learner can stand: at x 0.8 and 0.85 she was inside
 * the right column in almost every picture, and at x -0.8 inside the left one. Her door place is
 * right of the door, her window place left of it (the side the window is on), and her table place
 * at the front of the bay on the table's side. The table's own bay has no free floor: every spot
 * there is a chair, the table, or within a step of where the learner stands to reach them.
 * `test/blind-playtest-r2-fixes.test.tsx` looks at every place here from the real stage camera, on
 * a phone and on a desktop, with the learner in each place the quests send them.
 */
const FRONT_PORCH_STAND_POINTS: Readonly<Record<string, { readonly x: number; readonly z: number }>> = {
  mama_door_m1: { x: 0.4, z: -0.62 },
  mama_window_mw: { x: -0.4, z: -0.62 },
  mama_table_m2: { x: 0.48, z: -0.4 },
  abuela_window_a1: { x: -1.5, z: -1 },
  abuela_door_a2: { x: -1.45, z: -0.95 },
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

/**
 * Where Mamá stands on the front porch for a step: she leads, so she is next to what the step is
 * about. The greeting is at the foot of the steps; door and window steps by the door and the
 * window; serving, watering and resting steps by the table. When the step is in another room she
 * waits by the door, the way in.
 */
export function mamaFrontPorchSpot(step: FamilyHouseStep): string {
  if (step === 'q0SayMami') return 'mama_spot';
  if (FAMILY_HOUSE_GRAPH[step].room !== FAMILY_HOUSE_ROOMS.front) return 'mama_door_m1';
  if (MAMA_PORCH_DOOR_STEPS.has(step)) return 'mama_door_m1';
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

export function porchEmptyGlassAnchorId(
  script: Readonly<Record<string, unknown>>,
): 'porch_chair_empty_glass_on_chair' | 'porch_chair_empty_glass' {
  return script['porchChairEmptyGlass'] === 'on_chair'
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
 * What the learner holds, by the id the house gives the held thing, and the porch table prop it
 * was picked up from. The house calls a held drink `porch_water_glass_full` or
 * `porch_juice_glass_full`; the glass on the table is another id (`porch_table_water`, drawn as
 * `ta_fh_front_water`).
 */
const HELD_PROP_SOURCE_PROP: Readonly<Record<string, string>> = {
  porch_water_glass_full: 'porch_table_water',
  porch_juice_glass_full: 'porch_table_juice',
};

/**
 * The stage ids of the glass on the table that a held drink was picked up from. Empty for nothing
 * held and for anything that is not a drink from the porch table. This glass is the one thing the
 * stage can put in the learner's hand, so it may only leave the table once it is in the hand.
 */
export function familyHouseHeldSourceStageIds(
  roomId: string | null,
  heldPropId: string | null | undefined,
): ReadonlySet<string> {
  const ids = new Set<string>();
  if (heldPropId == null || heldPropId === '') return ids;
  const sourceProp = HELD_PROP_SOURCE_PROP[heldPropId];
  if (sourceProp !== undefined) {
    for (const stageId of familyHouseStageIdsForProp(roomId, sourceProp)) ids.add(stageId);
  }
  return ids;
}

/**
 * The stage ids to hide while the learner holds something: the held id itself, and every stage id
 * of the thing it was picked up from, so the glass in the hand is not also still on the table.
 * Holding the water hides the water on the table and never the juice, and the other way round.
 */
export function familyHouseHeldHiddenStageIds(
  roomId: string | null,
  heldPropId: string | null | undefined,
): ReadonlySet<string> {
  const ids = new Set<string>();
  if (heldPropId == null || heldPropId === '') return ids;
  ids.add(heldPropId);
  for (const stageId of familyHouseHeldSourceStageIds(roomId, heldPropId)) ids.add(stageId);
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

  if (roomId === FAMILY_HOUSE_ROOMS.front) {
    npcs.push({ npcId: 'mama', spotKey: mamaFrontPorchSpot(step) });
    const abuelaAt = script['abuelaAt'];
    if (abuelaAt === 'at_window') {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela_window_a1' });
    } else if (abuelaAt === 'porch') {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela_door_a2' });
    } else if (stepMentionsNpc(step, 'abuela')) {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela_window_a1' });
    }
    if (script['papaAt'] === 'at_window' || stepMentionsNpc(step, 'papa')) {
      npcs.push({ npcId: 'papa', spotKey: 'abuela_window_a1' });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.living) {
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
    if (
      script['papaAt'] === 'inside' ||
      script['papaLivingSeatId'] != null ||
      stepMentionsNpc(step, 'papa')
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
      stepMentionsNpc(step, 'abuela')
    ) {
      npcs.push({ npcId: 'abuela', spotKey: 'abuela' });
    }
    return npcs;
  }

  if (roomId === FAMILY_HOUSE_ROOMS.patio) {
    npcs.push({ npcId: 'mama', spotKey: 'mama_spot' });
    if (step.startsWith('q12') || stepMentionsNpc(step, 'hermana')) {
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
