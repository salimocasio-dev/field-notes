// Scenario and target tables for the Family House proof. This file is plain data and types, so both
// the Node orchestrator and the browser host can import it. Every id is a real id from
// coqui-next/assets/town-scenes/src/rooms/family-house-*.ts or the Family House step table.
import type { FamilyHouseStep } from '@coqui/world';
import { FRONT, KITCHEN } from './cases.ts';
import type { ExpectedAction } from './proof-outcome.ts';

export const LIVING = 'family_house_living';
export const BEDROOM = 'family_house_bedroom';
export const BATHROOM = 'family_house_bathroom';
export const PATIO = 'family_house_patio';

export const ASSET_MODES = ['procedural', 'starter', 'enhanced'] as const;
export type AssetMode = (typeof ASSET_MODES)[number];
export const PROFILES = ['a', 'b'] as const;
export type ProofProfile = (typeof PROFILES)[number];
export const CAMERAS = ['overview', 'follow'] as const;
export type ProofCamera = (typeof CAMERAS)[number];
export const PROOF_VIEWPORTS = [{ width: 360, height: 800 }, { width: 390, height: 844 }] as const;
/** The page runs at 3x so the renderer's pixel-ratio cap (D8) is observable. */
export const PROOF_DEVICE_SCALE = 3;

/** Story limits (D8). The host asserts these equal the production `MOBILE_STAGE_LIMITS`. */
export const PROOF_BUDGET = Object.freeze({
  maxVisibleTriangles: 50_000, maxDrawCalls: 60, maxTextureEdge: 512, maxConcurrentGlbs: 6, maxPixelRatio: 1.5,
});

/**
 * The modes whose budget numbers fail the run. The procedural pass draws the stage's own fallback
 * art on purpose (it is the explicit fallback test), so its numbers are recorded as findings.
 * The procedural pass is an explicit fallback test, not a shipping path (Opus ruling).
 */
export const BUDGET_GATED_MODES: readonly AssetMode[] = ['starter', 'enhanced'];

export interface RoomCase {
  readonly key: 'front' | 'living' | 'kitchen' | 'bedroom' | 'bathroom' | 'patio';
  readonly room: string;
  /** A real step that belongs to the room, so the production HUD and guide are the real ones. */
  readonly step: FamilyHouseStep;
  /** Extra saved script fields so the room is in the state its step expects. */
  readonly script: Readonly<Record<string, string | boolean | number | null>>;
}

export const ROOM_CASES: readonly RoomCase[] = [
  { key: 'front', room: FRONT, step: 'q1TapDoor', script: { porchDoor: 'closed', porchShutters: 'closed', abuelaAt: 'inside' } },
  { key: 'living', room: LIVING, step: 'q11NeedMessy', script: { porchDoor: 'closed', abuelaAt: 'kitchen' } },
  { key: 'kitchen', room: KITCHEN, step: 'q9CheckAbuela', script: { porchDoor: 'closed', abuelaAt: 'kitchen' } },
  { key: 'bedroom', room: BEDROOM, step: 'q15SleepBed', script: { porchDoor: 'closed' } },
  { key: 'bathroom', room: BATHROOM, step: 'q13WashHands', script: { porchDoor: 'closed' } },
  { key: 'patio', room: PATIO, step: 'q12MeetSofia', script: { porchDoor: 'closed' } },
];

export function roomCase(key: string): RoomCase {
  const found = ROOM_CASES.find((entry) => entry.key === key);
  if (!found) throw new Error(`Unknown proof room ${key}`);
  return found;
}

/** S1: Abuela gives water, the kid drinks it, then declines the juice (front porch, profile a). */
export const WATER_FLOW = {
  start: { room: 'front', step: 'q6NeedThirst', held: null, script: {
    porchDoor: 'closed', porchShutters: 'closed', abuelaAt: 'porch', abuelaHeldItemId: 'item_water',
    porchTableWater: 'hidden', plantBig: 'watered', plantSmall1: 'watered', plantSmall2: 'watered',
  } },
  abuela: { kind: 'actor', id: 'abuela' },
  waterItem: 'item_water',
  waterProps: ['ta_fh_front_water', 'front_water', 'porch_table_water'],
  juiceProps: ['ta_fh_front_juice', 'front_juice', 'porch_table_juice'],
  /** The glass each drink must use, written by hand: the water from Abuela, then the juice (never swapped). */
  waterVessel: 'ta_fh_front_water',
  juiceVessel: 'ta_fh_front_juice',
  steps: ['q6NeedThirst', 'q6AskWater', 'q6DrinkWater', 'q6JuiceOffer', 'q7PickGlass'],
} as const;

/**
 * The two ways the water reaches the kid, written by hand and shared by S1 and S6: today the learner's pick-up of a restored
 * drink (no contacts: packages/features/town/src/use-house-action-controller.ts:279-291 -> house-actions.ts:409-428, contacts: [] at :426),
 * or Abuela's hand-over to the kid. Exactly one of them is requested.
 */
export const WATER_TRANSFERS: readonly ExpectedAction[] = [
  { action: 'pickUp', actor: 'player', mode: 'oneShot', contacts: [] },
  { action: 'handOff', actor: 'abuela', partner: 'player', mode: 'oneShot', contacts: ['transfer'] },
];

/** S2: the living room's cat. Phases are the animal controller's own clip names. */
export const CAT_FLOW = {
  room: 'living',
  expectedOrder: ['idle', 'stand_up', 'walk', 'stand', 'sit_down', 'idle'],
  /** Virtual seconds before the cycle is declared missing; the authored idle hold is 1.4-3 s. */
  maxSeconds: 90,
} as const;

/** The six rooms' expected 3D models come from the profile; these animals are checked by name. */
export const ANIMAL_MODELS = { ani_cat: 'house_cat', ani_dog: 'house_dog', ani_coqui: 'house_coqui' } as const;

export interface ProofUrlParams {
  readonly room: string;
  readonly profile: ProofProfile;
  readonly assets: AssetMode;
  readonly camera: ProofCamera;
  /** `pin` keeps the caption still for static checks; `live` lets idle timeouts run for flows. */
  readonly idle?: 'pin' | 'live';
  readonly step?: string;
  readonly held?: string;
  readonly script?: Readonly<Record<string, string | boolean | number | null>>;
  /** Keep the engine's save in localStorage so a reload is a restart (S4). */
  readonly persist?: boolean;
  /** The held item can be drunk (the restored save says so, as the engine's own drink step does). */
  readonly drinkable?: boolean;
  /** A diagnostic control, never a shipping path: `rebase-hips` lowers a kid clip whose hips run above the kid's rest hips to the rest height; `prefix` re-adds the cast prefix to joint names (the wrong naming; no track should bind). */
  readonly motionControl?: 'rebase-hips' | 'prefix';
}

export function proofUrl(base: string, params: ProofUrlParams): string {
  const link = new URL(`${base}/proof.html`);
  link.searchParams.set('room', params.room);
  link.searchParams.set('profile', params.profile);
  link.searchParams.set('assets', params.assets);
  link.searchParams.set('camera', params.camera);
  if (params.idle) link.searchParams.set('idle', params.idle);
  if (params.step) link.searchParams.set('step', params.step);
  if (params.held) link.searchParams.set('held', params.held);
  if (params.script) link.searchParams.set('script', JSON.stringify(params.script));
  if (params.persist) link.searchParams.set('persist', '1');
  if (params.drinkable) link.searchParams.set('drinkable', '1');
  if (params.motionControl) link.searchParams.set('motionControl', params.motionControl);
  return link.href;
}

/** A target of the tap checks (S5/D7), by its real id in the room's scene. */
export interface TapTarget {
  readonly kind: 'item' | 'doorway' | 'actor';
  readonly id: string;
  /** Targets (`kind:id`) whose pick counts as this target; a portrait's parent is the person, so the item or the actor answers. */
  readonly accept?: readonly string[];
}

/** One saved state of one room and the targets tapped in it. */
export interface TapSet {
  readonly id: string;
  readonly room: RoomCase['key'];
  readonly step: FamilyHouseStep;
  readonly held?: string;
  readonly script: Readonly<Record<string, string | boolean | number | null>>;
  /** True when the kid is carrying the glass (S5 "glass held"); false is the room as it is entered. */
  readonly glass: boolean;
  readonly targets: readonly TapTarget[];
}

const PORCH = { porchDoor: 'closed', porchShutters: 'closed', abuelaAt: 'porch', plantBig: 'watered', plantSmall1: 'watered', plantSmall2: 'watered' } as const;
// The front door is the room's `door_to_living` doorway; its touch area is `ta_fh_front_door`.
const FRONT_TARGETS: readonly TapTarget[] = [{ kind: 'doorway', id: 'door_to_living' }, { kind: 'actor', id: 'abuela' }];
const kept = (key: RoomCase['key']) => ({ step: roomCase(key).step, script: roomCase(key).script });

/**
 * Which rooms and targets S5 taps. Living-room portraits: the mother's and the father's (the plan
 * names two portrait areas without naming them; these are the first two on the wall).
 */
export const TAP_SETS: readonly TapSet[] = [
  { id: 'front-entry', room: 'front', step: 'q6NeedThirst', glass: false, targets: FRONT_TARGETS,
    script: { ...PORCH, abuelaHeldItemId: 'item_water', porchTableWater: 'hidden' } },
  { id: 'front-glass', room: 'front', step: 'q7PutGlass', held: 'item_drinking_glass', glass: true, targets: FRONT_TARGETS,
    script: { ...PORCH, porchChairEmptyGlass: 'held' } },
  { id: 'living', room: 'living', ...kept('living'), glass: false, targets: [
    { kind: 'doorway', id: 'door_to_front' }, { kind: 'doorway', id: 'door_to_kitchen' }, { kind: 'doorway', id: 'door_to_bedroom' },
    { kind: 'doorway', id: 'door_to_bathroom' }, { kind: 'doorway', id: 'door_to_patio' },
    { kind: 'item', id: 'ta_fh_living_phone' }, { kind: 'item', id: 'ta_fh_living_paper' },
    { kind: 'item', id: 'living_portrait_mom', accept: ['item:ta_fh_living_mom', 'actor:mama'] },
    { kind: 'item', id: 'living_portrait_dad', accept: ['item:ta_fh_living_dad', 'actor:papa'] },
  ] },
  { id: 'kitchen', room: 'kitchen', ...kept('kitchen'), glass: false, targets: [
    { kind: 'item', id: 'ta_fh_kitchen_salt' }, { kind: 'item', id: 'ta_fh_kitchen_apple' }, { kind: 'item', id: 'ta_fh_kitchen_orange' },
    { kind: 'doorway', id: 'door_to_living' },
  ] },
  { id: 'bathroom', room: 'bathroom', ...kept('bathroom'), glass: false, targets: [
    { kind: 'item', id: 'bathroom_sink' }, { kind: 'doorway', id: 'door_to_living' },
  ] },
  { id: 'patio', room: 'patio', ...kept('patio'), glass: false, targets: [
    { kind: 'item', id: 'patio_ball_small' }, { kind: 'item', id: 'ta_fh_patio_boy' },
  ] },
  { id: 'bedroom', room: 'bedroom', ...kept('bedroom'), glass: false, targets: [{ kind: 'item', id: 'ta_fh_bedroom_lamp' }] },
];

/** S4: the saved state each flow starts from (real step ids; the water is already in hand for the drink). */
export const FLOW_STATES = {
  glass: { room: 'front', step: 'q7PickGlass', script: { ...PORCH, porchChairEmptyGlass: 'on_chair', abuelaHeldItemId: null } },
  drink: { room: 'front', step: 'q6DrinkWater', held: 'item_water',
    script: { ...PORCH, abuelaHeldItemId: null, porchTableWater: 'hidden' } },
  /**
   * Each neighbour of the living room, with the door that leads in. The save's step is a living-room
   * step (`q11NeedMessy`) while the kid stands in the neighbour, so the neighbour's door to the living
   * room is the story's own guided door and the tap walks through it.
   */
  neighbours: [
    { from: 'front', step: 'q11NeedMessy', script: { porchDoor: 'open', porchShutters: 'closed', abuelaAt: 'kitchen' }, door: 'door_to_living' },
    { from: 'kitchen', step: 'q11NeedMessy', script: { porchDoor: 'closed', abuelaAt: 'kitchen' }, door: 'door_to_living' },
    { from: 'bedroom', step: 'q11NeedMessy', script: { porchDoor: 'closed' }, door: 'door_to_living' },
    { from: 'bathroom', step: 'q11NeedMessy', script: { porchDoor: 'closed' }, door: 'door_to_living' },
    { from: 'patio', step: 'q11NeedMessy', script: { porchDoor: 'closed' }, door: 'door_to_living' },
  ],
} as const;
