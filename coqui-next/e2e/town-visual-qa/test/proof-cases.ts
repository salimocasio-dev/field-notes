// Scenario and target tables for the Family House proof. This file is plain data and types, so both
// the Node orchestrator and the browser host can import it. Every id is a real id from
// coqui-next/assets/town-scenes/src/rooms/family-house-*.ts or the Family House step table.
import type { FamilyHouseStep } from '@coqui/world';
import { FRONT, KITCHEN } from './cases.ts';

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
 * OPEN DECISION for the story owner: the procedural rooms measure 64-102 draw calls against 60.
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
  steps: ['q6NeedThirst', 'q6AskWater', 'q6DrinkWater', 'q6JuiceOffer', 'q7PickGlass'],
} as const;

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
  return link.href;
}
