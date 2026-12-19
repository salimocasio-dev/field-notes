import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownActionEvent,
  type TownActionRequest,
  type TownActionSupport,
  type TownPack,
  type TownPoint,
  type TownRoomLayout,
  type TownStageActorView,
  type TownStageAssetResolver,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageSnapshot,
  type TownStageSafeInsets,
  type TownStageTarget,
  type TownStageViewport,
} from '@coqui/contracts';
import {
  ARRIVED_DISTANCE,
  getTownScene,
  layoutFloorDistance,
  layoutHeadingToward,
  layoutOnWalkFloor,
  resolveTargetApproach,
  type TownSceneDescriptor,
} from '@coqui/town-stage';
import { CourseText, NocheIcon, typeClass, useReducedMotion } from '@coqui/ui';
import { useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState, type Ref } from 'react';
import { boundPropAtPoint } from './bound-prop-tap.ts';
import { guideActorNpcId, windowTapTarget } from './family-house-targets.ts';
import { HandClosingWait, type HeldIntent } from './hand-closing-wait.ts';
import { stageKeepsGlassInHand } from './house-actions.ts';
import { resolveItemLabel, resolveRoomLabel } from './labels.ts';
import { PLAYER_ACTOR_ID } from './stage-snapshot.ts';
import { usePageVisible } from './use-page-visible.ts';
import { useTownStageSession, type TownStageSessionHandle } from './use-town-stage-session.ts';
import { TOWN_WORDING } from './wording.ts';

export interface StageFallbackTarget {
  readonly target: TownStageTarget;
  readonly label: string;
}

export interface StageViewHandle {
  send(command: TownStageCommand): boolean;
  actionSupport(): TownActionSupport | null;
  /**
   * `inHandFromStart`: the action has a thing in the learner's hand from its first frame, and the
   * stage takes it back out if the action is cut short (the empty glass shown back in the hand).
   * What the learner asks for waits until such an action is over (see `HandClosingWait`).
   */
  startAction(request: TownActionRequest, inHandFromStart?: boolean): boolean;
  releaseAction(actionId: string): boolean;
  cancelAction(actionId: string): boolean;
  cancelAllActions(): void;
  walkToDoorway(doorwayId: string): void;
  resetPlayerPosition(): void;
  /**
   * The learner asked for something else outside the stage (a row in the list of what is in the
   * room): whatever a walk still on its way was going to do is dropped.
   */
  dropPendingTap(): void;
  /**
   * The learner chose a person or thing from the list of what is in the room. It does exactly what
   * a tap on it in the scene does: the player walks over, turns to it, and only then does the tap
   * act. So handing something over from the list looks and counts the same as doing it in the
   * scene. With no stage to walk on, the tap acts at once.
   */
  tapTarget(target: TownStageTarget): void;
  /** The learner is on their way somewhere: a walk the stage was asked for has not ended yet. */
  isPlayerWalking(): boolean;
}

/**
 * What the room is told about the stage's hands and what it has drawn.
 *
 * - `emptied`: nobody on the stage holds anything any more. A stage was just made (`sceneId` is the
 *   scene it has drawn), the one there got its drawing surface back, or it gave up and the room is
 *   shown as a list (`sceneId` null: what is drawn did not change). `canHold` says whether what is
 *   there now can put a thing in a hand at all (a stage that plays actions), and `carriesGlass`
 *   whether it then keeps the porch's empty glass there by itself (`stageKeepsGlassInHand`).
 * - `drawn`: the stage finished drawing another scene (the learner went to another room).
 */
export type StageHandsChange =
  | {
      readonly kind: 'emptied';
      readonly canHold: boolean;
      readonly carriesGlass: boolean;
      readonly sceneId: string | null;
    }
  | { readonly kind: 'drawn'; readonly sceneId: string };

/** What the room is told of hands that were just emptied on the stage that is up. */
function emptiedHands(
  support: TownActionSupport | null,
  sceneId: string | null,
): StageHandsChange {
  return {
    kind: 'emptied',
    canHold: support !== null,
    carriesGlass: stageKeepsGlassInHand(support),
    sceneId,
  };
}

export interface StageViewProps {
  readonly snapshot: TownStageSnapshot;
  readonly pack: TownPack;
  readonly roomLayout: TownRoomLayout | undefined;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly stageHandleRef?: Ref<StageViewHandle>;
  readonly onTargetTap: (target: TownStageTarget) => void;
  readonly onDoorwayArrive: (doorwayId: string) => void;
  readonly onActionEvent?: ((event: TownActionEvent) => void) | undefined;
  readonly onStageHands?: ((change: StageHandsChange) => void) | undefined;
  /** A walk of the learner's is over: they got there, or the stage called it off. */
  readonly onPlayerWalkEnd?: (() => void) | undefined;
  readonly transientItemIds?: ReadonlySet<string> | undefined;
}

/**
 * Where the player stands and which way they face, kept outside React state: the stage owns the
 * walk, this ref owns where it ended. Every snapshot sent to the stage carries it, so a HUD or
 * caption re-render in the same room never moves or turns the player. `point` and `heading` are
 * null until the player first moves (the room's spawn and the snapshot's heading apply).
 */
export interface PlayerPlace {
  readonly roomId: string | null;
  readonly point: TownPoint | null;
  readonly heading: number | null;
}

/**
 * A walk the stage was asked for, and what happens when the player gets there. It happens only if
 * the walk is still the learner's latest request (`latestIntentRef`): every later tap, wherever it
 * lands and whether or not it starts a walk of its own, takes that away. The stage may refuse the
 * later walk and let the earlier one finish, so the earlier one is checked when it ends.
 */
type PendingWalk =
  | { readonly kind: 'point'; readonly roomId: string | null; readonly point: TownPoint }
  | {
      readonly kind: 'doorway';
      readonly roomId: string | null;
      readonly point: TownPoint;
      readonly face: TownPoint | null;
      readonly doorwayId: string;
    }
  | {
      readonly kind: 'target';
      readonly roomId: string | null;
      readonly point: TownPoint;
      readonly face: TownPoint;
      readonly target: TownStageTarget;
    };

/** Where a person other than the player last stood, as the stage was told. */
interface NpcPlace {
  readonly roomId: string | null;
  readonly point: TownPoint;
}

/** A person on their way to a new spot. */
interface NpcWalk {
  readonly requestId: string;
  readonly roomId: string | null;
  readonly to: TownPoint;
}

/** Closer than this (layout units), a person has not really moved. */
const NPC_MOVE_EPSILON = 1;

/** How often the asked-for door is pulsed while it waits for the learner, in ms. */
const GUIDE_PULSE_FIRST_MS = 700;
const GUIDE_PULSE_EVERY_MS = 2800;

/** The scene the stage draws for the snapshot's room, as the stage publishes it. */
function roomScene(snapshot: TownStageSnapshot): TownSceneDescriptor | null {
  return snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
}

function samePoint(a: TownPoint, b: TownPoint): boolean {
  return Math.hypot(a.x - b.x, a.y - b.y) <= NPC_MOVE_EPSILON;
}

/**
 * The snapshot the stage is given while people walk to new spots: someone the script moved within
 * the room is kept where they stood, and listed in `moves`, so the stage can walk them over
 * instead of making them jump.
 */
function withNpcPlaces(
  snapshot: TownStageSnapshot,
  places: ReadonlyMap<string, NpcPlace>,
): {
  readonly snapshot: TownStageSnapshot;
  readonly moves: readonly { readonly npcId: string; readonly to: TownPoint; readonly spotId?: string }[];
} {
  const moves: { npcId: string; to: TownPoint; spotId?: string }[] = [];
  if (snapshot.reducedMotion) return { snapshot, moves };
  const scene = roomScene(snapshot);
  // Someone off the floor people walk on (Abuela in the window alcove, inside the house) has no
  // way across it: they are simply there, or gone from there, never walked through the wall.
  const onFloor = (point: TownPoint): boolean => layoutOnWalkFloor(scene, point);
  const actors = snapshot.actors.map((actor) => {
    if (actor.kind !== 'npc') return actor;
    const place = places.get(actor.id);
    if (place === undefined || place.roomId !== snapshot.roomId) return actor;
    if (samePoint(place.point, actor.position)) return actor;
    if (!onFloor(place.point) || !onFloor(actor.position)) return actor;
    // They walk to their new spot by symbol; until then they are where they stood, by point.
    moves.push({ npcId: actor.id, to: actor.position, ...(actor.spotId !== undefined ? { spotId: actor.spotId } : {}) });
    const stillThere: { -readonly [K in keyof TownStageActorView]: TownStageActorView[K] } = {
      ...actor,
      position: place.point,
    };
    delete stillThere.spotId;
    delete stillThere.anchorId;
    return stillThere;
  });
  return moves.length === 0 ? { snapshot, moves } : { snapshot: { ...snapshot, actors }, moves };
}

/** The snapshot with the player where the last walk left them. */
function withPlayerPlace(snapshot: TownStageSnapshot, place: PlayerPlace): TownStageSnapshot {
  if (place.roomId !== snapshot.roomId) return snapshot;
  const { point, heading } = place;
  if (point === null && heading === null) return snapshot;
  return {
    ...snapshot,
    actors: snapshot.actors.map((actor) =>
      actor.id === PLAYER_ACTOR_ID
        ? { ...actor, position: point ?? actor.position, heading: heading ?? actor.heading }
        : actor,
    ),
  };
}

/** Records that the player now stands at `point`, facing `face` (or the way they walked). */
function arriveAt(
  placeRef: React.RefObject<PlayerPlace>,
  snapshot: TownStageSnapshot,
  point: TownPoint,
  face: TownPoint | null,
): void {
  const scene = roomScene(snapshot);
  const previous = placeRef.current.roomId === snapshot.roomId ? placeRef.current : null;
  let heading = previous?.heading ?? null;
  if (face !== null) {
    heading = layoutHeadingToward(scene, point, face) ?? heading;
  } else {
    const from =
      previous?.point ??
      snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID)?.position ??
      null;
    if (from !== null) heading = layoutHeadingToward(scene, from, point) ?? heading;
  }
  placeRef.current = { roomId: snapshot.roomId, point, heading };
}

/** What a tap needs to reach the stage and the screen. */
interface TapContext {
  readonly snapshot: TownStageSnapshot;
  readonly playerAtRef: React.RefObject<PlayerPlace>;
  readonly walksRef: React.RefObject<Map<string, PendingWalk>>;
  readonly send: (command: TownStageCommand) => boolean;
  readonly onTargetTap: (target: TownStageTarget) => void;
}

/**
 * The guide over a person is a stage item (`guide:actor:<npcId>`). A tap that lands on it is a tap
 * on that person.
 */
function resolveGuideTap(target: TownStageTarget): TownStageTarget {
  if (target.kind !== 'item') return target;
  const npcId = guideActorNpcId(target.id);
  return npcId === null ? target : { kind: 'actor', id: npcId };
}

/**
 * What a tap in the scene is a tap on: the person under a guide, and, at the porch window with
 * someone standing in it, whichever of the person and the window the step asks for (they are
 * drawn in the same place, see `windowTapTarget`).
 */
function resolveSceneTap(snapshot: TownStageSnapshot, target: TownStageTarget): TownStageTarget {
  const tapped = resolveGuideTap(target);
  return windowTapTarget(snapshot, tapped) ?? tapped;
}

/** Tap feedback and the turn toward what was tapped, then the tap itself. */
function interactWith(ctx: TapContext, requestId: string, target: TownStageTarget): void {
  if (target.kind !== 'point') {
    ctx.send({
      type: 'turnTo',
      requestId: `${requestId}-turn`,
      actorId: PLAYER_ACTOR_ID,
      target,
    });
  }
  ctx.send({ type: 'pulse', requestId: `${requestId}-pulse`, target });
  ctx.onTargetTap(target);
}

/**
 * Walks the player to the person or thing first; the tap acts once they are there. When the scene
 * knows no way to it, or the stage will not walk, the tap acts from where they stand.
 */
function approachThenInteract(ctx: TapContext, requestId: string, target: TownStageTarget): void {
  const { snapshot, playerAtRef, walksRef } = ctx;
  const scene = roomScene(snapshot);
  const place = playerAtRef.current.roomId === snapshot.roomId ? playerAtRef.current : null;
  const approach = resolveTargetApproach(scene, snapshot, target, place?.point ?? null);
  if (scene === null || approach === null) {
    interactWith(ctx, requestId, target);
    return;
  }
  const playerPoint =
    place?.point ??
    snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID)?.position ??
    null;
  if (
    playerPoint !== null &&
    layoutFloorDistance(scene, playerPoint, approach.point) <= ARRIVED_DISTANCE
  ) {
    arriveAt(playerAtRef, snapshot, playerPoint, approach.face);
    interactWith(ctx, requestId, target);
    return;
  }
  // The stage may answer inside `send`, so the walk is recorded first.
  walksRef.current.set(requestId, {
    kind: 'target',
    roomId: snapshot.roomId,
    point: approach.point,
    face: approach.face,
    target,
  });
  const sent = ctx.send({
    type: 'walkTo',
    requestId,
    actorId: PLAYER_ACTOR_ID,
    to: approach.point,
    ...(approach.spotId !== undefined ? { spotId: approach.spotId } : {}),
  });
  if (!sent && walksRef.current.delete(requestId)) {
    interactWith(ctx, requestId, target);
  }
}

/** The HUD along the top of the room: the room's name, the goal ring, the quest row. */
const TOP_HUD = '.town-hud-top';
/** The HUD along the bottom: the caption dock (line, mic, choices) and a tip over it. */
const BOTTOM_HUD = '.town-dock, .town-tip-banner';
/**
 * A bottom HUD narrower than this share of the stage (the desktop corner column) leaves the
 * middle of the picture clear, so the stage need not frame the room above it.
 */
const WIDE_HUD_SHARE = 0.6;

/**
 * How much of the stage the room's HUD covers, measured on the screen as laid out: the top HUD
 * down to its lower edge, the bottom HUD up to its upper edge, and at least the band the app's tab
 * bar floats over. The stage frames the room inside what is left (`safeInsets`), and still draws
 * edge to edge under the HUD. Undefined while nothing is laid out (a test DOM, say).
 */
function measureSafeInsets(mount: HTMLElement): TownStageSafeInsets | undefined {
  const screen = mount.closest('.town-room-screen');
  const box = mount.getBoundingClientRect();
  if (screen === null || box.width <= 0 || box.height <= 0) return undefined;
  let top = 0;
  let bottom = 0;
  for (const element of screen.querySelectorAll(TOP_HUD)) {
    const rect = element.getBoundingClientRect();
    if (rect.height > 0) top = Math.max(top, rect.bottom - box.top);
  }
  for (const element of screen.querySelectorAll(BOTTOM_HUD)) {
    const rect = element.getBoundingClientRect();
    if (rect.height > 0 && rect.width >= box.width * WIDE_HUD_SHARE) {
      bottom = Math.max(bottom, box.bottom - rect.top);
    }
  }
  const tabBar = Number.parseFloat(getComputedStyle(screen).getPropertyValue('--noche-size-above-tab-bar'));
  if (Number.isFinite(tabBar)) bottom = Math.max(bottom, tabBar);
  const px = (value: number): number => Math.max(0, Math.round(Math.min(value, box.height)));
  return { top: px(top), right: 0, bottom: px(bottom), left: 0 };
}

function sameViewport(a: TownStageViewport | null, b: TownStageViewport): boolean {
  const x = a?.safeInsets;
  const y = b.safeInsets;
  return (
    a !== null &&
    a.width === b.width &&
    a.height === b.height &&
    a.devicePixelRatio === b.devicePixelRatio &&
    (x === y ||
      (x !== undefined && y !== undefined && x.top === y.top && x.bottom === y.bottom &&
        x.left === y.left && x.right === y.right))
  );
}

function useContainerViewport(mount: HTMLElement | null): TownStageViewport | null {
  const [viewport, setViewport] = useState<TownStageViewport | null>(null);
  useEffect(() => {
    if (mount === null) return undefined;
    const read = () => {
      const { clientWidth, clientHeight } = mount;
      const width = clientWidth > 0 ? clientWidth : 360;
      const height = clientHeight > 0 ? clientHeight : 480;
      const safeInsets = measureSafeInsets(mount);
      const next: TownStageViewport = {
        width,
        height,
        devicePixelRatio: typeof window === 'undefined' ? 1 : window.devicePixelRatio || 1,
        ...(safeInsets !== undefined ? { safeInsets } : {}),
      };
      setViewport((current) => (sameViewport(current, next) ? current : next));
    };
    read();
    // The HUD grows and shrinks (a line, the mic, a tip) without the stage changing size.
    const observer = typeof ResizeObserver === 'function' ? new ResizeObserver(read) : null;
    observer?.observe(mount);
    const screen = mount.closest('.town-room-screen');
    const watchHud = () => {
      for (const element of screen?.querySelectorAll(`${TOP_HUD}, ${BOTTOM_HUD}`) ?? []) {
        observer?.observe(element);
      }
    };
    watchHud();
    const hudChanges =
      screen !== null && typeof MutationObserver === 'function'
        ? new MutationObserver(() => {
            watchHud();
            read();
          })
        : null;
    if (screen !== null) hudChanges?.observe(screen, { childList: true });
    window.addEventListener('resize', read);
    return () => {
      observer?.disconnect();
      hudChanges?.disconnect();
      window.removeEventListener('resize', read);
    };
  }, [mount]);
  return viewport;
}

interface MountedStageProps {
  readonly mount: HTMLElement;
  readonly viewport: TownStageViewport;
  readonly snapshot: TownStageSnapshot;
  readonly assets: TownStageAssetResolver;
  readonly active: boolean;
  readonly playerAtRef: React.RefObject<PlayerPlace>;
  readonly onTargetTap: (target: TownStageTarget) => void;
  readonly onDoorwayArrive: (doorwayId: string) => void;
  readonly onActionEvent?: ((event: TownActionEvent) => void) | undefined;
  readonly onStageHands?: ((change: StageHandsChange) => void) | undefined;
  readonly onPlayerWalkEnd?: (() => void) | undefined;
  readonly onContextLostChange: (lost: boolean) => void;
  readonly onFatalError: () => void;
  readonly handleOutRef: React.RefObject<TownStageSessionHandle | null>;
  readonly walksRef: React.RefObject<Map<string, PendingWalk>>;
  readonly latestIntentRef: React.RefObject<string | null>;
  readonly commandSeqRef: React.RefObject<number>;
  /** What the learner asks for waits here while their hand closes on a thing. */
  readonly handWait: HandClosingWait;
  /** Carries out a row of the list or a door that waited, as the screen is now. */
  readonly carryOutListIntent: (intent: Exclude<HeldIntent, { kind: 'tap' }>) => void;
}

function MountedStage({
  mount,
  viewport,
  snapshot,
  assets,
  active,
  playerAtRef,
  onTargetTap,
  onDoorwayArrive,
  onActionEvent,
  onStageHands,
  onPlayerWalkEnd,
  onContextLostChange,
  onFatalError,
  handleOutRef,
  walksRef,
  latestIntentRef,
  commandSeqRef,
  handWait,
  carryOutListIntent,
}: MountedStageProps) {
  const reducedMotion = useReducedMotion();

  const npcPlacesRef = useRef(new Map<string, NpcPlace>());
  const npcWalksRef = useRef(new Map<string, NpcWalk>());
  // Ticks when a person's walk ends, so the stage is told where they now stand.
  const [npcSettled, setNpcSettled] = useState(0);

  const staged = useMemo(() => {
    const placed = withPlayerPlace(snapshot, playerAtRef.current);
    const withPlayer = placed === snapshot ? snapshot : { ...placed, reducedMotion };
    return npcSettled < 0
      ? { snapshot: withPlayer, moves: [] }
      : withNpcPlaces(withPlayer, npcPlacesRef.current);
  }, [snapshot, playerAtRef, reducedMotion, npcSettled]);
  const snapshotWithPosition = staged.snapshot;

  const options = useMemo(
    () => ({
      initial: snapshotWithPosition,
      viewport,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets,
    }),
    [snapshotWithPosition, viewport, assets],
  );

  const stage = useTownStageSession({
    mount,
    options,
    active,
    onActionEvent: (event) => {
      onActionEvent?.(event);
      // After the room has heard it: what waited for the hand to close is carried out now.
      handWait.heard(event);
    },
    onAttached: (sceneId) => {
      // Walks asked of a stage that is gone are never answered: nobody is walking on this one.
      walksRef.current.clear();
      handWait.reset();
      onStageHands?.(emptiedHands(stage.actionSupport(), sceneId));
    },
    onEvent: (event: TownStageEvent) => {
      const ctx = tapContext();
      const interact = (requestId: string, target: TownStageTarget): void => {
        interactWith(ctx, requestId, target);
      };

      if (event.type === 'tap') {
        commandSeqRef.current += 1;
        const requestId = `town-${String(commandSeqRef.current)}`;
        // This tap is now what the learner wants. An earlier walk may still end (the stage keeps
        // it going when it refuses a new one), but what it was for no longer happens.
        latestIntentRef.current = requestId;
        const tap = { requestId, target: event.target, point: event.point };
        if (handWait.closing) {
          // Their hand is closing on a thing: a walk or a turn now would take it out again.
          handWait.hold({ kind: 'tap', roomId: snapshot.roomId, ...tap });
          return;
        }
        actOnTap(tap);
        return;
      }

      if (event.type === 'completed' || event.type === 'rejected') {
        for (const [npcId, walk] of npcWalksRef.current) {
          if (walk.requestId !== event.requestId) continue;
          // Arrived, or the stage would not walk them: either way that is where they are now.
          npcWalksRef.current.delete(npcId);
          npcPlacesRef.current.set(npcId, { roomId: walk.roomId, point: walk.to });
          setNpcSettled((tick) => tick + 1);
          return;
        }
        const pending = walksRef.current.get(event.requestId);
        walksRef.current.delete(event.requestId);
        if (pending === undefined) return;
        onPlayerWalkEnd?.();
        // A walk asked for in another room (the room changed under it) no longer means anything.
        if (pending.roomId !== snapshot.roomId) return;
        // Still what the learner last asked for? A later tap of any kind takes that away.
        const current = latestIntentRef.current === event.requestId;
        if (event.type === 'completed') {
          // The player really is there now, whatever was asked for since. They turn to face the
          // door or thing only when it is still what they came for.
          arriveAt(
            playerAtRef,
            snapshot,
            pending.point,
            pending.kind === 'point' || !current ? null : pending.face,
          );
          if (!current) return;
          if (pending.kind === 'doorway') {
            onDoorwayArrive(pending.doorwayId);
          } else if (pending.kind === 'target') {
            interact(event.requestId, pending.target);
          }
          return;
        }
        // Rejected. A doorway never opens without the walk. A person or thing still answers the
        // tap from where the player stands, so an unreachable spot never locks the learner out,
        // unless a later tap replaced this one (the learner changed their mind).
        if (pending.kind === 'target' && current) {
          interact(event.requestId, pending.target);
        }
        return;
      }

      if (event.type === 'contextLost') {
        onContextLostChange(true);
        return;
      }
      if (event.type === 'contextRestored') {
        onContextLostChange(false);
        // The stage put everything it held down when the surface went.
        onStageHands?.(emptiedHands(stage.actionSupport(), null));
        return;
      }
      if (event.type === 'error') {
        if (event.code === 'assetLoadFailed') {
          return;
        }
        onFatalError();
        return;
      }
      // What is left is the stage saying it has drawn a scene.
      onStageHands?.({ kind: 'drawn', sceneId: event.sceneId });
    },
    onError: () => {
      onFatalError();
    },
  });

  const tapContext = (): TapContext => ({
    snapshot,
    playerAtRef,
    walksRef,
    send: (command) => stage.send(command),
    onTargetTap,
  });

  /** What a tap in the scene does: a walk, a door, or a walk to a person or thing and the tap. */
  const actOnTap = (tap: {
    readonly requestId: string;
    readonly target: TownStageTarget;
    readonly point: TownPoint;
  }): void => {
    const { requestId, point } = tap;
    const ctx = tapContext();
    const tapped = resolveSceneTap(snapshot, tap.target);
    if (tapped.kind === 'point') {
      const boundId = boundPropAtPoint(withPlayerPlace(snapshot, playerAtRef.current), point);
      if (boundId !== null) {
        approachThenInteract(ctx, requestId, { kind: 'item', id: boundId });
        return;
      }
      walksRef.current.set(requestId, { kind: 'point', roomId: snapshot.roomId, point });
      stage.send({ type: 'walkTo', requestId, actorId: PLAYER_ACTOR_ID, to: point });
      return;
    }
    if (tapped.kind === 'doorway') {
      const doorwayId = tapped.id;
      const approach = resolveTargetApproach(roomScene(snapshot), snapshot, tapped);
      walksRef.current.set(requestId, {
        kind: 'doorway',
        roomId: snapshot.roomId,
        point: approach?.point ?? point,
        face: approach?.face ?? null,
        doorwayId,
      });
      stage.send({
        type: 'walkTo',
        requestId,
        actorId: PLAYER_ACTOR_ID,
        to: approach?.point ?? point,
      });
      return;
    }
    if (tapped.kind === 'actor' && tapped.id === PLAYER_ACTOR_ID) {
      stage.send({ type: 'pulse', requestId, target: tapped });
      onTargetTap(tapped);
      return;
    }
    approachThenInteract(ctx, requestId, tapped);
  };

  // What waited for the hand to close is carried out as the screen is now: only when it is still
  // the learner's latest request, and they are still in the room it was asked in.
  useLayoutEffect(() => {
    handWait.carryOut = (intent) => {
      if (latestIntentRef.current !== intent.requestId || intent.roomId !== snapshot.roomId) return;
      if (intent.kind === 'tap') actOnTap(intent);
      else carryOutListIntent(intent);
    };
  });
  // The stage is gone (the screen closed, or the room is shown as a list): nothing waits for it.
  useEffect(
    () => () => {
      handWait.reset();
      handWait.carryOut = null;
    },
    [handWait],
  );

  // After the stage has the snapshot: remember where everyone stands, and walk the people the
  // script moved. A walk the stage will not do ends as a plain move on the next snapshot.
  useEffect(() => {
    const places = npcPlacesRef.current;
    const walks = npcWalksRef.current;
    const present = new Set<string>();
    const moving = new Set(staged.moves.map((move) => move.npcId));
    for (const actor of snapshot.actors) {
      if (actor.kind !== 'npc') continue;
      present.add(actor.id);
      if (!moving.has(actor.id)) {
        places.set(actor.id, { roomId: snapshot.roomId, point: actor.position });
      }
    }
    for (const npcId of [...places.keys()]) {
      if (!present.has(npcId)) {
        places.delete(npcId);
        walks.delete(npcId);
      }
    }
    for (const move of staged.moves) {
      const walking = walks.get(move.npcId);
      if (walking?.roomId === snapshot.roomId && samePoint(walking.to, move.to)) continue;
      commandSeqRef.current += 1;
      const requestId = `town-npc-${String(commandSeqRef.current)}`;
      walks.set(move.npcId, { requestId, roomId: snapshot.roomId, to: move.to });
      const sent = stage.send({
        type: 'walkTo',
        requestId,
        actorId: move.npcId,
        to: move.to,
        ...(move.spotId !== undefined ? { spotId: move.spotId } : {}),
      });
      if (!sent && walks.get(move.npcId)?.requestId === requestId) {
        walks.delete(move.npcId);
        places.set(move.npcId, { roomId: snapshot.roomId, point: move.to });
      }
    }
  }, [commandSeqRef, snapshot, stage, staged]);

  // The asked-for door has no light of its own in every room, so it is pulsed (the same ring a
  // tap draws) now and then until the learner goes to it.
  const askedDoorId = snapshot.doorways.find((doorway) => doorway.highlighted)?.id ?? null;
  useEffect(() => {
    if (askedDoorId === null || !active) return undefined;
    let count = 0;
    const pulse = (): void => {
      count += 1;
      stage.send({
        type: 'pulse',
        requestId: `town-guide-${askedDoorId}-${String(count)}`,
        target: { kind: 'doorway', id: askedDoorId },
      });
    };
    const first = setTimeout(pulse, GUIDE_PULSE_FIRST_MS);
    const every = setInterval(pulse, GUIDE_PULSE_EVERY_MS);
    return () => {
      clearTimeout(first);
      clearInterval(every);
    };
  }, [active, askedDoorId, stage]);

  useLayoutEffect(() => {
    handleOutRef.current = stage;
    return () => {
      if (handleOutRef.current === stage) {
        handleOutRef.current = null;
      }
    };
  }, [handleOutRef, stage]);

  return null;
}

export function StageView({
  snapshot,
  pack,
  roomLayout,
  assets,
  active,
  stageHandleRef,
  onTargetTap,
  onDoorwayArrive,
  onActionEvent,
  onStageHands,
  onPlayerWalkEnd,
  transientItemIds,
}: StageViewProps) {
  const [mount, setMount] = useState<HTMLElement | null>(null);
  const [contextLost, setContextLost] = useState(false);
  const [fatalError, setFatalError] = useState(false);
  const viewport = useContainerViewport(mount);
  const pageVisible = usePageVisible();
  const running = active && pageVisible;

  const playerAtRef = useRef<PlayerPlace>({
    roomId: snapshot.roomId,
    point: null,
    heading: null,
  });
  if (playerAtRef.current.roomId !== snapshot.roomId) {
    playerAtRef.current = { roomId: snapshot.roomId, point: null, heading: null };
  }

  const stageHandle = useRef<TownStageSessionHandle | null>(null);
  const walksRef = useRef(new Map<string, PendingWalk>());
  const latestIntentRef = useRef<string | null>(null);
  const commandSeqRef = useRef(0);
  const [handWait] = useState(() => new HandClosingWait());

  const handle = useMemo(
    (): StageViewHandle => ({
      send(command: TownStageCommand): boolean {
        return stageHandle.current?.send(command) ?? false;
      },
      actionSupport(): TownActionSupport | null {
        return stageHandle.current?.actionSupport() ?? null;
      },
      startAction(request: TownActionRequest, inHandFromStart = false): boolean {
        const session = stageHandle.current;
        if (session === null) return false;
        // The stage may say all there is to say of the action before it returns.
        handWait.asked(request, inHandFromStart);
        const started = session.startAction(request);
        if (!started) handWait.notAsked(request.actionId);
        return started;
      },
      releaseAction(actionId: string): boolean {
        return stageHandle.current?.releaseAction(actionId) ?? false;
      },
      cancelAction(actionId: string): boolean {
        return stageHandle.current?.cancelAction(actionId) ?? false;
      },
      cancelAllActions(): void {
        stageHandle.current?.cancelAllActions();
      },
      walkToDoorway(doorwayId: string): void {
        // A door picked from a list replaces a tap still on its way, even when no walk follows.
        latestIntentRef.current = null;
        if (fatalError || stageHandle.current === null) {
          onDoorwayArrive(doorwayId);
          return;
        }
        const approach = resolveTargetApproach(roomScene(snapshot), snapshot, {
          kind: 'doorway',
          id: doorwayId,
        });
        if (approach === null) {
          onDoorwayArrive(doorwayId);
          return;
        }
        commandSeqRef.current += 1;
        const requestId = `town-door-${String(commandSeqRef.current)}`;
        if (handWait.closing) {
          latestIntentRef.current = requestId;
          handWait.hold({ kind: 'door', requestId, roomId: snapshot.roomId, doorwayId });
          return;
        }
        const to = approach.point;
        walksRef.current.set(requestId, {
          kind: 'doorway',
          roomId: snapshot.roomId,
          point: to,
          face: approach.face,
          doorwayId,
        });
        latestIntentRef.current = requestId;
        const sent = stageHandle.current.send({
          type: 'walkTo',
          requestId,
          actorId: PLAYER_ACTOR_ID,
          to,
        });
        if (!sent) {
          walksRef.current.delete(requestId);
          onDoorwayArrive(doorwayId);
        }
      },
      resetPlayerPosition(): void {
        playerAtRef.current = { roomId: snapshot.roomId, point: null, heading: null };
      },
      dropPendingTap(): void {
        latestIntentRef.current = null;
      },
      tapTarget(target: TownStageTarget): void {
        // A row picked from the list replaces a tap still on its way.
        latestIntentRef.current = null;
        const session = stageHandle.current;
        if (fatalError || session === null || target.kind === 'point' || target.kind === 'doorway') {
          onTargetTap(target);
          return;
        }
        commandSeqRef.current += 1;
        const requestId = `town-list-${String(commandSeqRef.current)}`;
        latestIntentRef.current = requestId;
        if (handWait.closing) {
          handWait.hold({ kind: 'row', requestId, roomId: snapshot.roomId, target });
          return;
        }
        approachThenInteract(
          {
            snapshot,
            playerAtRef,
            walksRef,
            send: (command) => session.send(command),
            onTargetTap,
          },
          requestId,
          target,
        );
      },
      isPlayerWalking(): boolean {
        return walksRef.current.size > 0;
      },
    }),
    [fatalError, handWait, onDoorwayArrive, onTargetTap, snapshot],
  );
  useImperativeHandle(stageHandleRef, () => handle, [handle]);

  const course = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const roomName = resolveRoomLabel(pack, snapshot.roomId, snapshot.buildingId);

  return (
    <div
      className="town-stage-shell"
      aria-label={TOWN_WORDING.roomSceneSemantic(roomName)}
    >
      <div
        ref={setMount}
        className="town-stage-canvas"
        data-testid="town-stage-mount"
      />
      {!fatalError && mount !== null && viewport !== null ? (
        <MountedStage
          mount={mount}
          viewport={viewport}
          snapshot={snapshot}
          assets={assets}
          active={running}
          playerAtRef={playerAtRef}
          onTargetTap={onTargetTap}
          onDoorwayArrive={onDoorwayArrive}
          onActionEvent={onActionEvent}
          onStageHands={onStageHands}
          onPlayerWalkEnd={onPlayerWalkEnd}
          onContextLostChange={setContextLost}
          onFatalError={() => {
            setFatalError(true);
            onStageHands?.(emptiedHands(null, null));
          }}
          handleOutRef={stageHandle}
          walksRef={walksRef}
          latestIntentRef={latestIntentRef}
          commandSeqRef={commandSeqRef}
          handWait={handWait}
          carryOutListIntent={(intent) => {
            if (intent.kind === 'door') handle.walkToDoorway(intent.doorwayId);
            else handle.tapTarget(intent.target);
          }}
        />
      ) : null}

      {contextLost && !fatalError ? (
        <div className="town-stage-status" role="status">
          <span className={typeClass('bodySmall')}>{TOWN_WORDING.stageRecovering}</span>
        </div>
      ) : null}

      {fatalError ? (
        <div className="town-stage-fallback" data-testid="town-stage-fallback">
          <p className={`${typeClass('bodyLarge')} town-stage-fallback__notice`} role="status">
            {TOWN_WORDING.stageUnavailableFallback}
          </p>
          <CourseText course={course} type="cardTitle" as="h2" className="town-stage-fallback__title">
            {roomName}
          </CourseText>
          <div className="town-stage-fallback__actions">
            {snapshot.actors
              .filter((actor) => actor.kind === 'npc')
              .map((npcActor) => {
                const npcName = pack.npcs[npcActor.id]?.name ?? npcActor.id;
                return (
                  <button
                    key={npcActor.id}
                    type="button"
                    className="noche-pressable town-fallback-button"
                    onClick={() => {
                      onTargetTap({ kind: 'actor', id: npcActor.id });
                    }}
                  >
                    <NocheIcon icon="me" size={18} />
                    <CourseText course={course} type="button">
                      {npcName}
                    </CourseText>
                  </button>
                );
              })}

            {(roomLayout?.touchAreas ?? []).map((area) => {
              const label =
                area.itemId !== null
                  ? resolveItemLabel(pack, area.itemId)
                  : TOWN_WORDING.itemFallbackLabel(area.id);
              return (
                <button
                  key={area.id}
                  type="button"
                  className="noche-pressable town-fallback-button"
                  aria-label={TOWN_WORDING.tapObjectSemantic(label)}
                  onClick={() => {
                    onTargetTap({ kind: 'item', id: area.id });
                  }}
                >
                  <CourseText course={course} type="button">
                    {label}
                  </CourseText>
                </button>
              );
            })}

            {snapshot.items
              .filter(
                (item) =>
                  item.state !== 'hidden' &&
                  // The guide over a person is not a thing of the room: the person has a button.
                  guideActorNpcId(item.id) === null &&
                  transientItemIds?.has(item.id) !== true &&
                  !(roomLayout?.touchAreas ?? []).some((area) => area.id === item.id),
              )
              .map((item) => {
                const label = TOWN_WORDING.itemFallbackLabel(item.id);
                return (
                  <button
                    key={item.id}
                    type="button"
                    className="noche-pressable town-fallback-button"
                    aria-label={TOWN_WORDING.tapObjectSemantic(label)}
                    onClick={() => {
                      onTargetTap({ kind: 'item', id: item.id });
                    }}
                  >
                    <CourseText course={course} type="button">
                      {label}
                    </CourseText>
                  </button>
                );
              })}

            {(roomLayout?.doorways ?? []).map((door) => {
              const destLabel =
                door.targetKind === 'townMap'
                  ? TOWN_WORDING.townMapButton
                  : resolveRoomLabel(pack, door.targetRoomId, snapshot.buildingId);
              return (
                <button
                  key={door.id}
                  type="button"
                  className="noche-pressable town-fallback-button town-fallback-button--door"
                  onClick={() => {
                    onDoorwayArrive(door.id);
                  }}
                >
                  <NocheIcon icon="map" size={18} />
                  <span className={typeClass('button')}>
                    {TOWN_WORDING.returnDoorwaySemantic(destLabel)}
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      ) : null}
    </div>
  );
}
