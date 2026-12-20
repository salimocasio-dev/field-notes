import type {
  TownStageActorMood,
  TownStageActorView,
  TownStageCommand,
  TownStageEvent,
  TownStageTarget,
} from '@coqui/contracts';
import { shortestAngleDiff } from './camera.ts';
import type { ActorState } from './stage-helpers.ts';
import type { StageVec3 } from './types.ts';

/**
 * Living Town kinetics (LT06): small, deterministic human reactions of an actor to its world.
 * A reactive turn and a changed gaze both wait a short reaction delay that is a pure function of
 * ids (never `Math.random()` or the wall clock). Mood and role set the walk pace and idle sway.
 */

const FNV_OFFSET = 2166136261;
const FNV_PRIME = 16777619;

/** 32-bit FNV-1a of `text` (over its UTF-16 code units; ids are ASCII). */
export function fnv1a32(text: string): number {
  let hash = FNV_OFFSET;
  for (let i = 0; i < text.length; i += 1) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, FNV_PRIME);
  }
  return hash >>> 0;
}

/** The reaction delay of `actorId` to `key`, in seconds: always in [0.20, 0.45). */
export function reactionDelaySec(actorId: string, key: string): number {
  return 0.2 + 0.25 * (fnv1a32(`${actorId}|${key}`) / 4294967296);
}

/** The pace the walk clips and footsteps are authored for, in metres per second. */
export const FULL_WALK_SPEED = 2.65;
export const MIN_WALK_SPEED = 1.75;

export type ActorRole = 'player' | 'elder' | 'npc';

const ROLE_BASE_SPEED: Readonly<Record<ActorRole, number>> = { player: 2.65, npc: 2.4, elder: 2.0 };
const MOOD_SPEED_FACTOR: Readonly<Record<TownStageActorMood, number>> = {
  calm: 1.0,
  cheerful: 1.08,
  busy: 1.12,
  tired: 0.85,
  worried: 1.04,
};
const MOOD_SWAY_WEIGHT: Readonly<Record<TownStageActorMood, number>> = {
  calm: 1.0,
  cheerful: 1.15,
  busy: 0.8,
  tired: 1.25,
  worried: 0.7,
};

/** `player` for the player, `elder` for an npc whose id contains `abuel`, else `npc`. */
export function actorRole(actor: { readonly id: string; readonly kind: 'player' | 'npc' }): ActorRole {
  if (actor.kind === 'player') return 'player';
  return actor.id.includes('abuel') ? 'elder' : 'npc';
}

/** Walk speed in m/s for a role and mood (absent mood is calm), clamped to [1.75, 2.65]. */
export function resolveWalkSpeed(role: ActorRole, mood: TownStageActorMood | undefined): number {
  const raw = ROLE_BASE_SPEED[role] * MOOD_SPEED_FACTOR[mood ?? 'calm'];
  return Math.max(MIN_WALK_SPEED, Math.min(FULL_WALK_SPEED, raw));
}

/** Seconds between footsteps at `walkSpeed` (0.34 s at the full pace). */
export function footstepIntervalSec(walkSpeed: number): number {
  return (0.34 * FULL_WALK_SPEED) / walkSpeed;
}

/** What the actor's kinetic state starts as, for a new actor. */
export function newKineticState(
  view: Pick<TownStageActorView, 'id' | 'kind' | 'mood' | 'lookTarget'>,
): Pick<
  ActorState,
  'lookTarget' | 'pendingTurn' | 'gazeKey' | 'gazeSource' | 'pendingGaze' | 'walkSpeed' | 'mood' | 'walkGoal' | 'replanPending'
> {
  return {
    lookTarget: view.lookTarget ?? null,
    pendingTurn: null,
    walkGoal: null,
    replanPending: false,
    gazeKey: '',
    gazeSource: null,
    pendingGaze: null,
    walkSpeed: resolveWalkSpeed(actorRole(view), view.mood),
    mood: view.mood ?? 'calm',
  };
}

/** Refreshes mood, pace, sway and gaze target from the latest snapshot view (every `apply`). */
export function refreshActorKinetics(
  actor: ActorState,
  view: Pick<TownStageActorView, 'mood' | 'lookTarget'>,
): void {
  const mood = view.mood ?? 'calm';
  actor.mood = mood;
  actor.walkSpeed = resolveWalkSpeed(actorRole(actor), mood);
  actor.lookTarget = view.lookTarget ?? null;
  actor.rig.idleSwayWeight = MOOD_SWAY_WEIGHT[mood];
  actor.rig.walkRate = actor.walkSpeed / FULL_WALK_SPEED;
  if (actor.rig.walkAction) actor.rig.walkAction.timeScale = actor.rig.walkRate;
}

/** Where an actor looks: a stage target, a fixed point, another actor, or the player. */
export type GazeSource =
  | { readonly kind: 'target'; readonly target: TownStageTarget }
  | { readonly kind: 'point'; readonly x: number; readonly y: number; readonly z: number }
  | { readonly kind: 'actor'; readonly id: string }
  | { readonly kind: 'player' };

interface GazeChoice {
  readonly key: string;
  readonly source: GazeSource;
}

export interface PendingTurn {
  readonly requestId: string;
  readonly startAtSec: number;
  readonly yaw: number;
}

export interface PendingGaze extends GazeChoice {
  readonly atSec: number;
}

interface PulseRecord {
  readonly x: number;
  readonly z: number;
  readonly atSec: number;
  readonly counter: number;
  readonly choice: GazeChoice;
}

type TurnCommand = Extract<TownStageCommand, { readonly type: 'turnTo' }>;

export interface ActorKineticsContext {
  readonly actors: ReadonlyMap<string, ActorState>;
  emit(event: TownStageEvent): void;
  resolveTarget(target: TownStageTarget): StageVec3 | null;
  isReducedMotion(): boolean;
  elapsedSec(): number;
  /** True while the action runner owns the actor's body (an action runs or it sits). */
  isActionControlled(actorId: string): boolean;
  renderNow(): void;
}

const PULSE_ATTRACT_SEC = 2.5;
const PULSE_ATTRACT_RADIUS = 3.8;
const SPEAKER_RADIUS = 4.5;
const TURN_RATE = 12;
const TURN_DONE_RAD = 0.01;
const PLAYER_CHOICE: GazeChoice = { key: 'player', source: { kind: 'player' } };
const _gaze: { x: number; y: number; z: number } = { x: 0, y: 0, z: 0 };

function targetKey(target: TownStageTarget): string {
  return target.kind === 'point'
    ? `look:point:${String(target.point.x)},${String(target.point.y)}`
    : `look:${target.kind}:${target.id}`;
}

/** Reactive turns and head gaze of one stage's actors. */
export class ActorKinetics {
  private readonly ctx: ActorKineticsContext;
  private pulse: PulseRecord | null = null;
  private pulseCounter = 0;
  private deferred: TownStageEvent[] = [];
  private readonly lookChoices = new WeakMap<TownStageTarget, GazeChoice>();
  private readonly speakerChoices = new Map<string, GazeChoice>();

  constructor(ctx: ActorKineticsContext) {
    this.ctx = ctx;
  }

  /** Carries out a `turnTo`; exactly one reply, now or when the reactive turn finishes. */
  turnTo(command: TurnCommand): void {
    const { requestId, actorId, target } = command;
    const actor = this.ctx.actors.get(actorId);
    if (!actor) {
      this.ctx.emit({ type: 'rejected', requestId, reason: 'unknownActor' });
      return;
    }
    // All state changes come first; replies go out last, so a subscriber that sends a command
    // from a reply callback finds the stage already holding this command's state.
    const replies: TownStageEvent[] = [];
    this.takePending(actor, replies);
    const targetPos = this.ctx.resolveTarget(target);
    if (!targetPos) {
      replies.push({ type: 'rejected', requestId, reason: 'unknownTarget' });
      this.flush(replies);
      return;
    }
    const dx = targetPos.x - actor.position.x;
    const dz = targetPos.z - actor.position.z;
    const turns = Math.hypot(dx, dz) > 0.02;
    const yaw = Math.atan2(dx, dz);
    const reactive =
      command.style === 'reactive' &&
      turns &&
      !this.ctx.isReducedMotion() &&
      actor.activeWalkRequestId === null &&
      !this.ctx.isActionControlled(actor.id);
    if (reactive) {
      const startAtSec = this.ctx.elapsedSec() + reactionDelaySec(actor.id, requestId);
      actor.pendingTurn = { requestId, startAtSec, yaw };
      this.flush(replies);
      return;
    }
    if (turns) {
      actor.yaw = yaw;
      actor.targetYaw = null;
      actor.rig.root.rotation.y = yaw;
    }
    this.ctx.renderNow();
    replies.push({ type: 'completed', requestId });
    this.flush(replies);
  }

  /** Snaps a pending turn of `actor` to its final yaw and replies `completed`. */
  settleActor(actor: ActorState): void {
    const replies: TownStageEvent[] = [];
    this.takePending(actor, replies);
    this.flush(replies);
  }

  settleById(actorId: string | undefined): void {
    const actor = actorId === undefined ? undefined : this.ctx.actors.get(actorId);
    if (actor) this.settleActor(actor);
  }

  settleAll(): void {
    const replies: TownStageEvent[] = [];
    for (const actor of this.ctx.actors.values()) this.takePending(actor, replies);
    this.flush(replies);
  }

  /**
   * Before an `apply` reconciles: settle the pending turns of actors that stay, reject the rest.
   * Replies are held until `flushDeferred`.
   * Returns the ids of the actors whose turn was settled (they stay on stage).
   */
  onApply(nextActorIds: ReadonlySet<string>): ReadonlySet<string> {
    const replies: TownStageEvent[] = [];
    const settled = new Set<string>();
    for (const actor of this.ctx.actors.values()) {
      if (actor.pendingTurn === null) continue;
      if (nextActorIds.has(actor.id)) {
        settled.add(actor.id);
        this.takePending(actor, replies);
      } else {
        this.dropPending(actor, 'unknownActor', replies);
      }
    }
    this.deferred.push(...replies);
    return settled;
  }

  /** The actor left the stage (room switch) or the stage is disposed: one `rejected` per pending turn. */
  rejectAll(reason: 'unknownActor' | 'disposed'): void {
    const replies: TownStageEvent[] = [];
    for (const actor of this.ctx.actors.values()) this.dropPending(actor, reason, replies);
    this.deferred.push(...replies);
  }

  /**
   * Sends the replies `onApply` and `rejectAll` held back. The stage calls this once the actor
   * map is reconciled or cleared, so a subscriber that sends a command from such a reply sees
   * the final stage (a removed actor is answered `unknownActor` at once).
   */
  flushDeferred(): void {
    if (this.deferred.length === 0) return;
    const replies = this.deferred;
    this.deferred = [];
    this.flush(replies);
  }

  /** Clears the pending turn, snapping the actor to its final yaw; queues the `completed` reply. */
  private takePending(actor: ActorState, replies: TownStageEvent[]): void {
    const turn = actor.pendingTurn;
    if (turn === null) return;
    actor.pendingTurn = null;
    actor.targetYaw = null;
    actor.yaw = turn.yaw;
    actor.rig.root.rotation.y = turn.yaw;
    replies.push({ type: 'completed', requestId: turn.requestId });
  }

  private dropPending(actor: ActorState, reason: 'unknownActor' | 'disposed', replies: TownStageEvent[]): void {
    const turn = actor.pendingTurn;
    if (turn === null) return;
    actor.pendingTurn = null;
    actor.targetYaw = null;
    replies.push({ type: 'rejected', requestId: turn.requestId, reason });
  }

  private flush(replies: readonly TownStageEvent[]): void {
    for (const reply of replies) this.ctx.emit(reply);
  }

  /** Advances pending reactive turns; call before the actors' transforms are written. */
  step(simDt: number): void {
    const elapsed = this.ctx.elapsedSec();
    const replies: TownStageEvent[] = [];
    for (const actor of this.ctx.actors.values()) {
      const turn = actor.pendingTurn;
      if (turn === null) continue;
      if (actor.activeWalkRequestId !== null || this.ctx.isActionControlled(actor.id)) {
        this.takePending(actor, replies);
        continue;
      }
      if (elapsed < turn.startAtSec) continue;
      actor.targetYaw = turn.yaw;
      actor.yaw += shortestAngleDiff(actor.yaw, turn.yaw) * (1 - Math.exp(-simDt * TURN_RATE));
      if (Math.abs(shortestAngleDiff(actor.yaw, turn.yaw)) < TURN_DONE_RAD) this.takePending(actor, replies);
    }
    this.flush(replies);
  }

  /** Remembers a tap pulse: nearby people glance at it for a moment. */
  recordPulse(position: StageVec3): void {
    this.pulseCounter += 1;
    const key = `pulse:${String(this.pulseCounter)}`;
    this.pulse = {
      x: position.x,
      z: position.z,
      atSec: this.ctx.elapsedSec(),
      counter: this.pulseCounter,
      choice: { key, source: { kind: 'point', x: position.x, y: position.y, z: position.z } },
    };
  }

  /** The gaze that applies to `actor` now, in order: its look target, a recent nearby pulse, then today's rule. */
  private choose(actor: ActorState, speaker: ActorState | null): GazeChoice {
    const look = actor.lookTarget;
    if (look !== null) {
      let choice = this.lookChoices.get(look);
      if (choice === undefined) {
        choice = { key: targetKey(look), source: { kind: 'target', target: look } };
        this.lookChoices.set(look, choice);
      }
      return choice;
    }
    const pulse = this.pulse;
    if (
      pulse !== null &&
      this.ctx.elapsedSec() - pulse.atSec <= PULSE_ATTRACT_SEC &&
      Math.hypot(pulse.x - actor.position.x, pulse.z - actor.position.z) <= PULSE_ATTRACT_RADIUS
    ) {
      return pulse.choice;
    }
    if (
      speaker !== null &&
      speaker !== actor &&
      Math.hypot(speaker.position.x - actor.position.x, speaker.position.z - actor.position.z) < SPEAKER_RADIUS
    ) {
      let choice = this.speakerChoices.get(speaker.id);
      if (choice === undefined) {
        choice = { key: `speaker:${speaker.id}`, source: { kind: 'actor', id: speaker.id } };
        this.speakerChoices.set(speaker.id, choice);
      }
      return choice;
    }
    return PLAYER_CHOICE;
  }

  private position(source: GazeSource, player: ActorState | null): StageVec3 | null {
    switch (source.kind) {
      case 'target':
        return this.ctx.resolveTarget(source.target);
      case 'point':
        return source;
      case 'actor':
        return this.ctx.actors.get(source.id)?.position ?? null;
      case 'player':
        return player?.position ?? null;
    }
  }

  /**
   * The world point `actor` looks at this frame. A changed gaze is adopted after the actor's
   * reaction delay (at once under reduced motion, for a new actor, or from no gaze at all); a
   * walking actor looks straight ahead. The returned object is reused: copy it before the next call.
   */
  gazePointFor(actor: ActorState, speaker: ActorState | null, player: ActorState | null): StageVec3 {
    _gaze.x = actor.position.x;
    _gaze.y = actor.position.y;
    _gaze.z = actor.position.z;
    if (actor.rig.currentAnimation === 'walk') return _gaze;

    const wanted = this.choose(actor, speaker);
    const elapsed = this.ctx.elapsedSec();
    if (wanted.key === actor.gazeKey) {
      actor.pendingGaze = null;
    } else if (this.ctx.isReducedMotion() || actor.gazeKey === '') {
      actor.gazeKey = wanted.key;
      actor.gazeSource = wanted.source;
      actor.pendingGaze = null;
    } else {
      let pending = actor.pendingGaze;
      if (pending === null || pending.key !== wanted.key) {
        pending = { key: wanted.key, source: wanted.source, atSec: elapsed + reactionDelaySec(actor.id, wanted.key) };
        actor.pendingGaze = pending;
      }
      if (elapsed >= pending.atSec) {
        actor.gazeKey = pending.key;
        actor.gazeSource = pending.source;
        actor.pendingGaze = null;
      }
    }

    const at = actor.gazeSource === null ? null : this.position(actor.gazeSource, player);
    if (at !== null) {
      _gaze.x = at.x;
      _gaze.y = at.y;
      _gaze.z = at.z;
    }
    return _gaze;
  }
}
