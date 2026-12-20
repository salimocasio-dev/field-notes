/**
 * The TownStage contract: the renderer-agnostic seam between the Town's logic and
 * whatever draws it. No DOM and no renderer types appear here.
 *
 * - The stage renders state and reports taps.
 * - It never renders words, bubbles or any text: the HUD does, so translation
 *   protection and word-tap meanings stay in the DOM.
 * - It never grades and never writes progress.
 * - Every command gets exactly one `completed` or `rejected` event with its
 *   `requestId`.
 * - After `dispose()` every command is rejected with `disposed`.
 *
 * @module
 */
import type { CharacterAppearance } from './town/entities';
import type { TownPoint, TownTimeBlock } from './town/enums';

/** The version of this contract carried by every snapshot. */
export const TOWN_STAGE_CONTRACT_VERSION = 1 as const;

/** Something on the stage that can be tapped, faced, focused or pulsed. */
export type TownStageTarget =
  | { readonly kind: 'actor'; readonly id: string }
  | { readonly kind: 'item'; readonly id: string }
  | { readonly kind: 'doorway'; readonly id: string }
  | { readonly kind: 'point'; readonly point: TownPoint };

/** The animations every actor supports. */
export const TOWN_STAGE_ANIMATIONS = ['idle', 'walk', 'talk', 'wave'] as const;
/** One of `TOWN_STAGE_ANIMATIONS`. */
export type TownStageAnimation = (typeof TOWN_STAGE_ANIMATIONS)[number];

/** Moods an actor can show through body language (walk pace, idle sway); never text. */
export const TOWN_STAGE_ACTOR_MOODS = ['calm', 'cheerful', 'busy', 'tired', 'worried'] as const;
/** One of `TOWN_STAGE_ACTOR_MOODS`. */
export type TownStageActorMood = (typeof TOWN_STAGE_ACTOR_MOODS)[number];

/** How a `turnTo` turns. */
export const TOWN_STAGE_TURN_STYLES = ['immediate', 'reactive'] as const;
/** One of `TOWN_STAGE_TURN_STYLES`. */
export type TownStageTurnStyle = (typeof TOWN_STAGE_TURN_STYLES)[number];

/** The persistent look of one authored prop (a lamp `on`, a radio `playing`, a plant `watered`). */
export interface TownStagePropStateView {
  /** The authored prop id in this room; unique among the snapshot's prop states; never empty. */
  readonly id: string;
  /**
   * A lowerCamelCase state name (/^[a-z][A-Za-z0-9]*$/). A stage draws a state it does not
   * know as the prop's default look.
   */
  readonly state: string;
}

const PROP_STATE_NAME = /^[a-z][A-Za-z0-9]*$/;

/** True when `value` is a lowerCamelCase prop state name: /^[a-z][A-Za-z0-9]*$/, at most 32 chars. */
export function isTownPropStateName(value: unknown): value is string {
  return typeof value === 'string' && value.length <= 32 && PROP_STATE_NAME.test(value);
}

/** How one actor should look now. */
export interface TownStageActorView {
  /** Unique among the snapshot's actors. */
  readonly id: string;
  /** At most one actor is the player. */
  readonly kind: 'player' | 'npc';
  /** Where the actor stands on the room floor. */
  readonly position: TownPoint;
  /** Radians, counter-clockwise from +x on the room floor plane. */
  readonly heading: number;
  /** The animation playing now. */
  readonly animation: TownStageAnimation;
  /**
   * The actor's look. Required for the player. Optional for npcs: the stage uses it
   * when the scene has no authored anchor for that npc; null means the scene's authored
   * anchor or the fallback figure.
   */
  readonly appearance: CharacterAppearance | null;
  /**
   * A stand spot the stage publishes for this room. When set, the stage places the
   * actor there by symbol and `position` is only the fallback; never empty.
   */
  readonly spotId?: string;
  /**
   * An authored anchor the stage publishes (an npc's scene figure, for example). When
   * set, the stage places and draws the actor from it; never empty.
   */
  readonly anchorId?: string;
  /** The actor's mood, shown through body language only; absent means `calm`. */
  readonly mood?: TownStageActorMood;
  /** Where the head looks; absent means straight ahead. */
  readonly lookTarget?: TownStageTarget;
}

/** How one item should look now. */
export interface TownStageItemView {
  /** Unique among the snapshot's items. */
  readonly id: string;
  /** Null is the scene's authored spot. */
  readonly position: TownPoint | null;
  /** `highlighted` is the asked-for thing, which glows. */
  readonly state: 'normal' | 'highlighted' | 'hidden';
  /**
   * A spot the stage publishes for this room. When set, the stage places the item there
   * by symbol and `position` is only the fallback; never empty.
   */
  readonly spotId?: string;
  /** An authored anchor the stage publishes for this item; never empty. */
  readonly anchorId?: string;
}

/** How one doorway should look now. */
export interface TownStageDoorwayView {
  /** Unique among the snapshot's doorways. */
  readonly id: string;
  /** Whether the doorway is drawn open. */
  readonly open: boolean;
  /** Whether the doorway is marked as the place to go. */
  readonly highlighted: boolean;
}

/**
 * How one opening should look now: a door or a shuttered window. Replaces
 * `TownStageDoorwayView` over time; both may be sent while callers move over.
 */
export interface TownStageApertureView {
  /** Unique among the snapshot's apertures; never empty. */
  readonly id: string;
  /** Whether the opening is drawn open. */
  readonly open: boolean;
  /** Whether the opening is shut and cannot be opened now; absent means not locked. */
  readonly locked?: boolean;
  /** Whether the opening is marked as the place to go or the thing to touch. */
  readonly highlighted: boolean;
}

/**
 * Margins of the drawing area, in CSS pixels, that the HUD covers. The camera frames the
 * room inside what is left, so the room is never hidden behind the HUD. Each value is
 * finite and at least 0.
 */
export interface TownStageSafeInsets {
  /** CSS pixels covered at the top. */
  readonly top: number;
  /** CSS pixels covered at the right. */
  readonly right: number;
  /** CSS pixels covered at the bottom. */
  readonly bottom: number;
  /** CSS pixels covered at the left. */
  readonly left: number;
}

/** What the camera does. */
export type TownStageCamera =
  | { readonly mode: 'follow'; readonly actorId: string }
  | { readonly mode: 'focus'; readonly target: TownStageTarget }
  | { readonly mode: 'overview' };

/** The whole state of the stage; `apply` replaces the previous one. */
export interface TownStageSnapshot {
  /** Always `TOWN_STAGE_CONTRACT_VERSION`. */
  readonly version: typeof TOWN_STAGE_CONTRACT_VERSION;
  /** The authored scene to draw; never empty. */
  readonly sceneId: string;
  /** The building the scene is in. */
  readonly buildingId: string;
  /** The room, or null when the scene is not a room. */
  readonly roomId: string | null;
  /** The Town's time of day. */
  readonly timeBlock: TownTimeBlock;
  /** Everyone on stage. */
  readonly actors: readonly TownStageActorView[];
  /** Items whose look or place differs from the scene, or can be targeted. */
  readonly items: readonly TownStageItemView[];
  /** The doorways. */
  readonly doorways: readonly TownStageDoorwayView[];
  /** The openings (doors and shuttered windows); absent means none beyond `doorways`. */
  readonly apertures?: readonly TownStageApertureView[];
  /** What the camera does. */
  readonly camera: TownStageCamera;
  /** Honour the learner's reduced-motion preference. */
  readonly reducedMotion: boolean;
  /** The HUD's covered margins now; absent means the HUD covers nothing. */
  readonly safeInsets?: TownStageSafeInsets;
  /** The persistent look of authored props; absent means every prop shows its default look. */
  readonly propStates?: readonly TownStagePropStateView[];
}

/** One action for the stage to carry out; each gets exactly one reply event. */
export type TownStageCommand =
  | {
      readonly type: 'walkTo';
      readonly requestId: string;
      readonly actorId: string;
      /** Where to walk; the fallback when `spotId` is set. */
      readonly to: TownPoint;
      /** A stand spot the stage publishes; when set, the stage walks there by symbol. */
      readonly spotId?: string;
    }
  | {
      readonly type: 'turnTo';
      readonly requestId: string;
      readonly actorId: string;
      readonly target: TownStageTarget;
      /**
       * `reactive` adds a short, deterministic human reaction delay before turning;
       * `immediate` and absent turn without one. Reduced motion always turns without one.
       */
      readonly style?: TownStageTurnStyle;
    }
  | {
      readonly type: 'focusCamera';
      readonly requestId: string;
      readonly target: TownStageTarget;
    }
  | {
      readonly type: 'playAnimation';
      readonly requestId: string;
      readonly actorId: string;
      readonly animation: TownStageAnimation;
    }
  /** Tap feedback: shows what was touched. */
  | { readonly type: 'pulse'; readonly requestId: string; readonly target: TownStageTarget };

/** Why a command was not carried out. */
export const TOWN_STAGE_REJECT_REASONS = [
  'unknownActor',
  'unknownTarget',
  'unreachable',
  'disposed',
] as const;
/** One of `TOWN_STAGE_REJECT_REASONS`. */
export type TownStageRejectReason = (typeof TOWN_STAGE_REJECT_REASONS)[number];

/** Failures the stage itself reports. */
export const TOWN_STAGE_ERROR_CODES = [
  'webglUnavailable',
  'sceneMissing',
  'assetLoadFailed',
] as const;
/** One of `TOWN_STAGE_ERROR_CODES`. */
export type TownStageErrorCode = (typeof TOWN_STAGE_ERROR_CODES)[number];

/** What the stage reports back. */
export type TownStageEvent =
  /** The scene is drawn and can take taps. */
  | { readonly type: 'ready'; readonly sceneId: string }
  /** The learner touched something; `point` is where on the floor. */
  | { readonly type: 'tap'; readonly target: TownStageTarget; readonly point: TownPoint }
  /** The command with this id finished. */
  | { readonly type: 'completed'; readonly requestId: string }
  /** The command with this id was not carried out. */
  | {
      readonly type: 'rejected';
      readonly requestId: string;
      readonly reason: TownStageRejectReason;
    }
  /** The drawing surface was lost. */
  | { readonly type: 'contextLost' }
  /** The drawing surface came back. */
  | { readonly type: 'contextRestored' }
  /** `detail` is for logs, never for the learner. */
  | { readonly type: 'error'; readonly code: TownStageErrorCode; readonly detail: string };

/** The drawing area in CSS pixels and the screen's pixel density. */
export interface TownStageViewport {
  /** CSS pixels. */
  readonly width: number;
  /** CSS pixels. */
  readonly height: number;
  /** The screen's device pixel ratio. */
  readonly devicePixelRatio: number;
  /** The HUD's covered margins; absent means the HUD covers nothing. */
  readonly safeInsets?: TownStageSafeInsets;
}

/** The rendering budget. */
export interface TownStageQuality {
  /** The highest pixel ratio drawn. */
  readonly maxPixelRatio: number;
  /** Whether shadows are drawn. */
  readonly shadows: boolean;
  /** Whether float environment maps are used. */
  readonly floatEnvironmentMaps: boolean;
}

/** The budget for phones. */
export const MOBILE_TOWN_STAGE_QUALITY: TownStageQuality = Object.freeze({
  maxPixelRatio: 1.5,
  shadows: false,
  floatEnvironmentMaps: false,
});

/** Turns an asset id into the address to load it from. */
export type TownStageAssetResolver = (assetId: string) => string;

/** What a stage is created with. */
export interface TownStageOptions {
  /** The first state to draw. */
  readonly initial: TownStageSnapshot;
  /** The drawing area. */
  readonly viewport: TownStageViewport;
  /** The rendering budget. */
  readonly quality: TownStageQuality;
  /** Where assets are loaded from. */
  readonly assets: TownStageAssetResolver;
}

/** A live stage. */
export interface TownStage {
  /** Replaces the drawn state. */
  apply(snapshot: TownStageSnapshot): void;
  /** Starts a command; exactly one `completed` or `rejected` event follows. */
  send(command: TownStageCommand): void;
  /** Listens for events; returns the function that stops listening. */
  subscribe(listener: (event: TownStageEvent) => void): () => void;
  /** Follows a change of size or pixel density. */
  resize(viewport: TownStageViewport): void;
  /** Pauses drawing while inactive. */
  setActive(active: boolean): void;
  /** Frees everything; later commands are rejected with `disposed`. */
  dispose(): void;
}

/** Creates stages on a mount point whose type the renderer chooses. */
export interface TownStageFactory<TMount> {
  /** Creates a stage on `mount`. */
  create(mount: TMount, options: TownStageOptions): Promise<TownStage>;
}

/**
 * The pixel ratio to draw at: the screen's, within 1 and the budget. A screen ratio or a
 * budget (`maxPixelRatio`) that is not a finite number above 0 counts as 1, so the result
 * is always finite and in [1, max(1, budget)].
 */
export function townStagePixelRatio(
  viewport: TownStageViewport,
  quality: TownStageQuality,
): number {
  const ratio = viewport.devicePixelRatio;
  if (!Number.isFinite(ratio) || ratio <= 0) return 1;
  const max = quality.maxPixelRatio;
  const budget = Number.isFinite(max) && max > 0 ? max : 1;
  return Math.min(Math.max(ratio, 1), Math.max(1, budget));
}

function finitePoint(point: TownPoint): boolean {
  return Number.isFinite(point.x) && Number.isFinite(point.y);
}

const SAFE_INSET_SIDES = ['top', 'right', 'bottom', 'left'] as const;

/**
 * Every problem with a set of safe insets; empty when each side is a finite number of at
 * least 0.
 */
export function validateTownStageSafeInsets(insets: TownStageSafeInsets): readonly string[] {
  const problems: string[] = [];
  for (const side of SAFE_INSET_SIDES) {
    const value = insets[side];
    if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
      problems.push(`safeInsets ${side} is not a finite number of at least 0`);
    }
  }
  return problems;
}

function symbol(
  what: string,
  field: 'spotId' | 'anchorId',
  value: string | undefined,
  problems: string[],
): void {
  if (value !== undefined && (typeof value !== 'string' || value === '')) {
    problems.push(`${what} has an empty ${field}`);
  }
}

function uniqueIds(
  what: string,
  views: readonly { readonly id: string }[],
  problems: string[],
): ReadonlySet<string> {
  const ids = new Set<string>();
  for (const { id } of views) {
    if (ids.has(id)) problems.push(`duplicate ${what} id "${id}"`);
    ids.add(id);
  }
  return ids;
}

/**
 * Every problem that makes a snapshot undrawable; empty when it is valid. The problems:
 *
 * - an unsupported version;
 * - an empty `sceneId`;
 * - two actors, two items or two doorways with one id;
 * - more than one player actor;
 * - a player actor without an appearance;
 * - an actor position or heading, or an item position, that is not finite;
 * - a camera that follows a missing actor, or focuses a missing actor, item or doorway
 *   or a point that is not finite;
 * - an actor or item whose `spotId` or `anchorId` is given but empty;
 * - an aperture with an empty id, or two apertures with one id;
 * - `safeInsets` with a side that is not a finite number of at least 0;
 * - an actor `mood` that is not one of `TOWN_STAGE_ACTOR_MOODS`;
 * - an actor `lookTarget` that is a point that is not finite, an actor, item or doorway
 *   that is missing, or the actor itself;
 * - `propStates` with two entries of one id, an empty id, or a state that is not a
 *   lowerCamelCase name.
 */
export function validateTownStageSnapshot(snapshot: TownStageSnapshot): readonly string[] {
  const problems: string[] = [];
  const version: number = snapshot.version;
  if (version !== TOWN_STAGE_CONTRACT_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (snapshot.sceneId === '') problems.push('empty sceneId');
  const actors = uniqueIds('actor', snapshot.actors, problems);
  const items = uniqueIds('item', snapshot.items, problems);
  const doorways = uniqueIds('doorway', snapshot.doorways, problems);
  if (snapshot.actors.filter((actor) => actor.kind === 'player').length > 1) {
    problems.push('more than one player actor');
  }
  for (const actor of snapshot.actors) {
    if (actor.kind === 'player' && actor.appearance === null) {
      problems.push(`player actor "${actor.id}" has no appearance`);
    }
    if (!finitePoint(actor.position)) problems.push(`actor "${actor.id}" position is not finite`);
    if (!Number.isFinite(actor.heading)) {
      problems.push(`actor "${actor.id}" heading is not finite`);
    }
    symbol(`actor "${actor.id}"`, 'spotId', actor.spotId, problems);
    symbol(`actor "${actor.id}"`, 'anchorId', actor.anchorId, problems);
  }
  for (const item of snapshot.items) {
    if (item.position !== null && !finitePoint(item.position)) {
      problems.push(`item "${item.id}" position is not finite`);
    }
    symbol(`item "${item.id}"`, 'spotId', item.spotId, problems);
    symbol(`item "${item.id}"`, 'anchorId', item.anchorId, problems);
  }
  if (snapshot.apertures !== undefined) {
    uniqueIds('aperture', snapshot.apertures, problems);
    if (snapshot.apertures.some((aperture) => aperture.id === '')) {
      problems.push('aperture with an empty id');
    }
  }
  if (snapshot.safeInsets !== undefined) {
    problems.push(...validateTownStageSafeInsets(snapshot.safeInsets));
  }
  for (const actor of snapshot.actors) {
    if (actor.mood !== undefined && !TOWN_STAGE_ACTOR_MOODS.some((mood) => mood === actor.mood)) {
      problems.push(`actor "${actor.id}" has unknown mood "${actor.mood}"`);
    }
    const look = actor.lookTarget;
    if (look === undefined) continue;
    if (look.kind === 'point') {
      if (!finitePoint(look.point)) {
        problems.push(`actor "${actor.id}" looks at a point that is not finite`);
      }
    } else if (!['actor', 'item', 'doorway'].includes(look.kind)) {
      problems.push(`actor "${actor.id}" looks at unknown target kind "${look.kind as string}"`);
    } else if (look.kind === 'actor' && look.id === actor.id) {
      problems.push(`actor "${actor.id}" looks at itself`);
    } else if (!{ actor: actors, item: items, doorway: doorways }[look.kind].has(look.id)) {
      problems.push(`actor "${actor.id}" looks at missing ${look.kind} "${look.id}"`);
    }
  }
  if (snapshot.propStates !== undefined) {
    uniqueIds('prop state', snapshot.propStates, problems);
    for (const prop of snapshot.propStates) {
      if (prop.id === '') problems.push('prop state with an empty id');
      if (!isTownPropStateName(prop.state)) {
        problems.push(`prop state "${prop.id}" has invalid state "${String(prop.state)}"`);
      }
    }
  }
  const { camera } = snapshot;
  if (camera.mode === 'follow' && !actors.has(camera.actorId)) {
    problems.push(`camera follows missing actor "${camera.actorId}"`);
  }
  if (camera.mode === 'focus') {
    const { target } = camera;
    if (target.kind === 'point') {
      if (!finitePoint(target.point)) problems.push('camera focus point is not finite');
    } else {
      const known = { actor: actors, item: items, doorway: doorways }[target.kind];
      if (!known.has(target.id)) {
        problems.push(`camera focuses missing ${target.kind} "${target.id}"`);
      }
    }
  }
  return problems;
}
