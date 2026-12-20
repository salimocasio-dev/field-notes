import {
  createTownActionLedger,
  TOWN_ACTION_CONTRACT_VERSION,
  TOWN_ACTION_DEGRADATIONS,
  townActionRejection,
  type TownActionActorRef,
  type TownActionContact,
  type TownActionDegradation,
  type TownActionEvent,
  type TownActionInterruptReason,
  type TownActionLedger,
  type TownActionOutcome,
  type TownActionRejectReason,
  type TownActionRequest,
  type TownStageSnapshot,
  validateTownActionRequest,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GlbAssetLoader } from './glb-loader.ts';
import { AVATAR_RADIUS, type RoomNavController } from './nav-locomotion.ts';
import { DisposableRegistry } from './materials.ts';
import { attachHandProp, clearHandProp, resetCharacterToIdle, poseCarriedVessel } from './rigging.ts';
import type { BuiltPropEntry, BuiltScene } from './room-builder.ts';
import { buildProceduralPropVisual } from './sculpts.ts';
import { isAmbientKind } from './town-ambient-verb-poses.ts';
import type { ActorState } from './stage-helpers.ts';
import {
  type DynamicItemEntry,
  isRefillableProp,
  isPorchVessel,
  inWindowAlcove,
  resolveDynamicDimensions,
  resolveStagePropEntry,
  syncPropHitTargets,
} from './stage-items.ts';
import {
  bindActionClipToRig,
  type BoundActionClip,
  HOUSE_ACTION_SPECS,
  type HouseActionKind,
  resolveActionCandidateAssetIds,
  resolveHouseActionKind,
  selectAuthoredActionClip,
  TOWN_STAGE_ACTION_SUPPORT,
} from './town-action-catalog.ts';
import {
  type ActorDimensions,
  applyActionPoseFrame,
  applyIdleSeatedPose,
  clampValue,
  type LegBones,
  measureRigDimensions,
  recordLegRestQuats,
  resolveActionTargetInfo,
  resolveAnimalEntry,
  type ResolvedTargetInfo,
  resolveLegBones,
  type SeatedPostureState,
} from './town-action-poses.ts';
import {
  getUserData,
  isMesh,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
  type StageVec3,
  type ThreeTownStageFactoryConfig,
} from './types.ts';

export interface TownActionRunnerContext {
  getSnapshot(): TownStageSnapshot;
  getDescriptor(): StageSceneDescriptor | null;
  getBuiltScene(): BuiltScene | null;
  getNavController(): RoomNavController | null;
  getActors(): Map<string, ActorState>;
  getDynamicItems(): Map<string, DynamicItemEntry>;
  getGlbLoader(): GlbAssetLoader;
  getConfig(): ThreeTownStageFactoryConfig;
  isReducedMotion(): boolean;
  isDisposed(): boolean;
  cancelActorWalk(actorId: string): void;
  syncItems(): void;
  renderNow(): void;
  scheduleLoopIfNeeded(): void;
}

interface HeldPropRecord {
  readonly propId: string;
  owner: TownActionActorRef;
  readonly grabbedByActionId: string;
  handedOff: boolean;
  readonly sourceKind: 'dynamic' | 'built' | 'none';
  readonly originalPos: StageVec3;
  readonly refillable: boolean;
  readonly resolvedTargetId: string | null;
  visualRegistry: DisposableRegistry | null;
}

interface ActiveActionRecord {
  readonly request: TownActionRequest;
  readonly kind: HouseActionKind;
  readonly durationSec: number;
  readonly contactBeatsSec: readonly number[];
  readonly boundClip: BoundActionClip | null;
  readonly mixerAction: THREE.AnimationAction | null;
  readonly usedPropIds: ReadonlySet<string>;
  readonly gearRegistry: DisposableRegistry;
  readonly attachedGearNodes: THREE.Object3D[];
  readonly startActorPos: StageVec3;
  readonly startActorYaw: number;
  readonly targetInfo: ResolvedTargetInfo;
  readonly actorDims: ActorDimensions;
  readonly partnerDims: ActorDimensions | null;
  readonly legBones: LegBones;
  status: 'running' | 'holding';
  elapsedSec: number;
  nextContactIndex: number;
  pendingRelease: boolean;
}

export interface ActionStateSnapshotForTest {
  readonly actionId: string;
  readonly kind: HouseActionKind;
  readonly status: 'running' | 'holding';
  readonly elapsedSec: number;
  readonly durationSec: number;
  readonly firedCount: number;
  readonly totalContacts: number;
  readonly usedClip: boolean;
  readonly pendingRelease: boolean;
}

function sameActorRef(a: TownActionActorRef | null, b: TownActionActorRef | null): boolean {
  if (!a || !b) return a === b;
  return a.kind === b.kind && a.id === b.id;
}

function collectParticipants(request: TownActionRequest): TownActionActorRef[] {
  return request.partner ? [request.actor, request.partner] : [request.actor];
}

function sharesParticipant(a: TownActionRequest, b: TownActionRequest): boolean {
  const pa = collectParticipants(a);
  const pb = collectParticipants(b);
  return pa.some((x) => pb.some((y) => sameActorRef(x, y)));
}

function collectRequiredPropIds(request: TownActionRequest): Set<string> {
  const ids = new Set<string>();
  if (request.vessel) ids.add(request.vessel.id);
  for (const contact of request.contacts) {
    if (contact.prop) ids.add(contact.prop.id);
  }
  return ids;
}

function isItemGoneOrHidden(
  itemsById: ReadonlyMap<string, TownStageSnapshot['items'][number]>,
  id: string,
): boolean {
  const item = itemsById.get(id);
  return item === undefined || item.state === 'hidden';
}

export class TownActionRunner {
  private readonly ctx: TownActionRunnerContext;
  private readonly ledger: TownActionLedger = createTownActionLedger();
  private readonly listeners = new Set<(event: TownActionEvent) => void>();
  private readonly activeActions = new Map<string, ActiveActionRecord>();
  private readonly seatedActors = new Map<string, SeatedPostureState>();
  private readonly heldProps = new Map<string, HeldPropRecord>();
  private readonly extraRestQuats = new WeakMap<THREE.Bone, THREE.Quaternion>();

  constructor(ctx: TownActionRunnerContext) {
    this.ctx = ctx;
  }

  subscribeActions(listener: (event: TownActionEvent) => void): () => void {
    const wrapped = (event: TownActionEvent): void => {
      listener(event);
    };
    this.listeners.add(wrapped);
    return () => {
      this.listeners.delete(wrapped);
    };
  }

  private emitRaw(event: TownActionEvent): void {
    for (const listener of [...this.listeners]) {
      listener(event);
    }
  }

  private emitAdmitted(event: TownActionEvent): void {
    const admission = this.ledger.admit(event);
    if (admission.admitted) {
      this.emitRaw(event);
    }
  }

  private rejectWithLedger(request: TownActionRequest, reason: TownActionRejectReason): void {
    const opened = this.ledger.open(request);
    if (opened === 'opened') {
      this.emitAdmitted({ type: 'rejected', actionId: request.actionId, reason });
    } else {
      this.emitRaw({ type: 'rejected', actionId: request.actionId, reason });
    }
  }

  isActorInActiveAction(actorId: string): boolean {
    for (const act of this.activeActions.values()) {
      const a = act.request.actor;
      const p = act.request.partner;
      if ((a.kind === 'actor' && a.id === actorId) || (p?.kind === 'actor' && p.id === actorId)) {
        return true;
      }
    }
    return false;
  }

  isActorControlled(actorId: string): boolean {
    return this.seatedActors.has(actorId) || this.isActorInActiveAction(actorId);
  }

  // Key ownership by the physical placement. A pickup, its host echo and
  // the subsequent bite or hand-off can all use different IDs for one prop.
  private propKey(id: string): string {
    if (this.ctx.getDynamicItems().has(id)) return id;
    return this.resolvePropReferenceVisual(id).builtProp?.spec.id ?? id;
  }

  private requiredPropKeys(request: TownActionRequest): Set<string> {
    return new Set(Array.from(collectRequiredPropIds(request), (id) => this.propKey(id)));
  }

  getHiddenHeldPropIds(): ReadonlySet<string> {
    if (this.heldProps.size === 0) return new Set();
    return new Set(this.heldProps.keys());
  }

  getHeldPropOwner(propId: string): TownActionActorRef | null {
    return this.heldProps.get(this.propKey(propId))?.owner ?? null;
  }

  getActionStateForTest(actionId: string): ActionStateSnapshotForTest | null {
    const act = this.activeActions.get(actionId);
    if (!act) return null;
    return {
      actionId: act.request.actionId,
      kind: act.kind,
      status: act.status,
      elapsedSec: act.elapsedSec,
      durationSec: act.durationSec,
      firedCount: act.nextContactIndex,
      totalContacts: act.request.contacts.length,
      usedClip: act.boundClip !== null,
      pendingRelease: act.pendingRelease,
    };
  }

  private resolvePropReferenceVisual(propId: string): {
    readonly hasSceneVisual: boolean;
    readonly modelId: string | null;
    readonly builtProp: BuiltPropEntry | null;
  } {
    const builtScene = this.ctx.getBuiltScene();
    const descriptor = this.ctx.getDescriptor();
    const dynItem = this.ctx.getDynamicItems().get(propId) ?? null;
    const builtProp =
      builtScene && descriptor
        ? resolveStagePropEntry(builtScene, descriptor, propId, { allowInactiveAlias: true })?.prop ?? null
        : null;
    return {
      hasSceneVisual: dynItem !== null || builtProp !== null,
      modelId: builtProp?.spec.modelId ?? null,
      builtProp,
    };
  }

  private validateStageActorRefs(request: TownActionRequest): TownActionRejectReason | null {
    const builtScene = this.ctx.getBuiltScene();
    if (request.actor.kind === 'animal' && !resolveAnimalEntry(builtScene, request.actor.id)) {
      return 'unknownActor';
    }
    if (request.partner?.kind === 'animal' && !resolveAnimalEntry(builtScene, request.partner.id)) {
      return 'unknownActor';
    }
    return null;
  }

  private validateStageTargetRefs(request: TownActionRequest): TownActionRejectReason | null {
    const builtScene = this.ctx.getBuiltScene();
    const descriptor = this.ctx.getDescriptor();

    if (request.target?.kind === 'animal' && !resolveAnimalEntry(builtScene, request.target.id)) {
      return 'unknownTarget';
    }
    if (request.target?.kind === 'spot') {
      const hasAnchor = Boolean(descriptor?.interactionAnchors?.[request.target.id]);
      const hasSpot = Boolean(descriptor?.spots[request.target.id] ?? descriptor?.smartSpots?.[request.target.id]);
      if (!hasAnchor && !hasSpot) return 'unknownTarget';
    }
    return null;
  }

  private findBusyPropConflict(request: TownActionRequest): boolean {
    const requiredProps = this.requiredPropKeys(request);
    if (requiredProps.size === 0) return false;

    for (const active of this.activeActions.values()) {
      if (sharesParticipant(request, active.request)) continue;
      for (const propId of requiredProps) {
        if (active.usedPropIds.has(propId)) return true;
        const held = this.heldProps.get(propId);
        if (
          held &&
          (sameActorRef(held.owner, active.request.actor) ||
            sameActorRef(held.owner, active.request.partner))
        ) {
          return true;
        }
      }
    }
    return false;
  }

  startAction(request: TownActionRequest): void {
    if (this.ctx.isDisposed()) {
      this.emitRaw({ type: 'rejected', actionId: request.actionId, reason: 'disposed' });
      return;
    }
    const version: number = request.version;
    if (version !== TOWN_ACTION_CONTRACT_VERSION) {
      this.emitRaw({ type: 'rejected', actionId: request.actionId, reason: 'unsupportedVersion' });
      return;
    }
    if (validateTownActionRequest(request).length > 0) {
      this.emitRaw({ type: 'rejected', actionId: request.actionId, reason: 'invalidRequest' });
      return;
    }
    if (this.ledger.status(request.actionId) !== 'unknown') {
      this.emitRaw({ type: 'rejected', actionId: request.actionId, reason: 'duplicateAction' });
      return;
    }

    const snapshot = this.ctx.getSnapshot();
    const contractReject = townActionRejection(request, snapshot, TOWN_STAGE_ACTION_SUPPORT);
    if (contractReject !== null && contractReject !== 'unknownTarget') {
      this.rejectWithLedger(request, contractReject);
      return;
    }

    const stageActorReject = this.validateStageActorRefs(request);
    if (stageActorReject !== null) {
      this.rejectWithLedger(request, stageActorReject);
      return;
    }

    if (contractReject === 'unknownTarget') {
      this.rejectWithLedger(request, 'unknownTarget');
      return;
    }

    const stageTargetReject = this.validateStageTargetRefs(request);
    if (stageTargetReject !== null) {
      this.rejectWithLedger(request, stageTargetReject);
      return;
    }

    const kind = resolveHouseActionKind(request.action);
    if (!kind) {
      this.rejectWithLedger(request, 'unsupportedAction');
      return;
    }

    if (this.findBusyPropConflict(request)) {
      this.rejectWithLedger(request, 'propBusy');
      return;
    }

    const opened = this.ledger.open(request);
    if (opened !== 'opened') {
      this.emitRaw({
        type: 'rejected',
        actionId: request.actionId,
        reason: opened === 'duplicate' ? 'duplicateAction' : 'invalidRequest',
      });
      return;
    }

    const preActorState =
      request.actor.kind === 'actor' ? this.ctx.getActors().get(request.actor.id) ?? null : null;
    const preActorPos = preActorState ? { ...preActorState.position } : null;
    const preActorYaw = preActorState ? preActorState.yaw : null;

    for (const active of [...this.activeActions.values()]) {
      if (sharesParticipant(request, active.request)) {
        this.interruptAction(active.request.actionId, 'superseded', this.requiredPropKeys(request));
      }
    }

    if (kind === 'stand' && request.actor.kind === 'actor') {
      this.seatedActors.delete(request.actor.id);
    }

    for (const participant of collectParticipants(request)) {
      if (participant.kind === 'actor') {
        this.ctx.cancelActorWalk(participant.id);
      }
    }

    const actorState =
      request.actor.kind === 'actor' ? this.ctx.getActors().get(request.actor.id) ?? null : null;
    const partnerState =
      request.partner?.kind === 'actor' ? this.ctx.getActors().get(request.partner.id) ?? null : null;

    if (actorState && (kind === 'pickup' || kind === 'handOff')) {
      this.clearPorchContact(actorState, partnerState);
    }
    // Ambient verbs are procedural poses: they never bind an authored clip.
    const { boundClip, clipMissing } = isAmbientKind(kind)
      ? { boundClip: null, clipMissing: false }
      : this.resolveClip(request, actorState);
    const propAssetMissing = this.checkPropAssetsMissing(request);
    const gearRegistry = new DisposableRegistry();
    const attachedGearNodes: THREE.Object3D[] = [];
    const gearAssetMissing = this.resolveAndAttachGear(request, actorState, gearRegistry, attachedGearNodes);
    const reducedMotion = this.ctx.isReducedMotion();

    const degradedSet = new Set<TownActionDegradation>();
    if (reducedMotion) degradedSet.add('reducedMotion');
    if (clipMissing) degradedSet.add('clipMissing');
    if (propAssetMissing) degradedSet.add('propAssetMissing');
    if (gearAssetMissing) degradedSet.add('gearAssetMissing');
    const degraded = TOWN_ACTION_DEGRADATIONS.filter((d) => degradedSet.has(d));

    const settled = reducedMotion || clipMissing;
    const spec = HOUSE_ACTION_SPECS[kind];
    const durationSec = boundClip ? boundClip.durationSec : spec.durationSec;
    const contactBeatsSec = this.computeContactBeats(
      request.contacts.length,
      durationSec,
      boundClip,
      spec.contactFractions,
    );

    const targetInfo = resolveActionTargetInfo({
      request,
      descriptor: this.ctx.getDescriptor(),
      builtScene: this.ctx.getBuiltScene(),
      actors: this.ctx.getActors(),
      dynamicItems: this.ctx.getDynamicItems(),
      actorState,
      partnerState,
    });
    const actorDims = actorState
      ? measureRigDimensions(actorState.rig)
      : { height: 0.6, hipsY: 0.3, shoulderY: 0.45, headY: 0.55, armLength: 0.3, scale: 0.5 };
    const partnerDims = partnerState ? measureRigDimensions(partnerState.rig) : null;
    const legBones = actorState
      ? resolveLegBones(actorState.rig)
      : { leftUpLeg: null, rightUpLeg: null, leftLeg: null, rightLeg: null };
    if (actorState) {
      recordLegRestQuats(actorState.rig, legBones, this.extraRestQuats);
    }

    let mixerAction: THREE.AnimationAction | null = null;
    if (boundClip && actorState?.rig.mixer) {
      if (actorState.rig.idleAction) actorState.rig.idleAction.setEffectiveWeight(0);
      if (actorState.rig.walkAction) actorState.rig.walkAction.setEffectiveWeight(0);
      mixerAction = actorState.rig.mixer.clipAction(boundClip.clip);
      mixerAction.setLoop(THREE.LoopOnce, 1);
      mixerAction.clampWhenFinished = true;
      mixerAction.enabled = true;
      mixerAction.setEffectiveWeight(1);
      mixerAction.time = 0;
      mixerAction.play();
    }

    const usePrePose = kind === 'stand' || kind === 'sit' || kind === 'bedtime';
    const record: ActiveActionRecord = {
      request,
      kind,
      durationSec,
      contactBeatsSec,
      boundClip,
      mixerAction,
      usedPropIds: this.requiredPropKeys(request),
      gearRegistry,
      attachedGearNodes,
      startActorPos:
        usePrePose && preActorPos
          ? preActorPos
          : actorState
            ? { ...actorState.position }
            : { x: 0, y: 0, z: 0 },
      startActorYaw: usePrePose && preActorYaw !== null ? preActorYaw : actorState ? actorState.yaw : 0,
      targetInfo,
      actorDims,
      partnerDims,
      legBones,
      status: 'running',
      elapsedSec: 0,
      nextContactIndex: 0,
      pendingRelease: false,
    };

    this.activeActions.set(request.actionId, record);

    if (request.vessel) {
      this.ensurePropHeldBy(request.vessel.id, request.actor, request.actionId);
    }

    this.emitAdmitted({
      type: 'accepted',
      actionId: request.actionId,
      presentation: settled ? 'settled' : 'animated',
      degraded,
    });

    if (!this.activeActions.has(request.actionId)) return;

    if (settled) {
      this.settleAction(record);
    } else {
      this.poseActiveRecord(record, 0);
      this.ctx.renderNow();
      this.ctx.scheduleLoopIfNeeded();
    }
  }

  private clearPorchContact(actor: ActorState, partner: ActorState | null): void {
    const scene = this.ctx.getBuiltScene();
    const nav = this.ctx.getNavController();
    if (!scene?.setShuttersOpen || !nav) return;
    const mover = partner?.kind === 'player' ? partner : actor;
    if (this.seatedActors.has(mover.id) || (mover.kind === 'npc' && inWindowAlcove(scene, mover.position))) return;
    const start = nav.findNearestWalkable(mover.position, 0.45)?.position;
    if (!start) return;
    const others = [...this.ctx.getActors().values()].filter((other) => other !== mover);
    const gap = 2 * AVATAR_RADIUS + 0.1;
    const clear = (point: StageVec3) => others.every(({ position }) =>
      Math.hypot(position.x - point.x, position.z - point.z) >= gap);
    let next = start;
    if (!clear(start)) {
      // Prefer the smallest local step with a clear path. Never push the
      // recipient through a railing or snap the giver across a column.
      search: for (const distance of [0.16, 0.32, 0.48, 0.64]) {
        for (let i = 0; i < 16; i++) {
          const yaw = mover.yaw + Math.PI + i * Math.PI / 8;
          const point = { x: start.x + distance * Math.sin(yaw), y: start.y, z: start.z + distance * Math.cos(yaw) };
          if (clear(point) && nav.hasClearSurfaceLine(start, point)) {
            next = point;
            break search;
          }
        }
      }
    }
    if (Math.hypot(next.x - mover.position.x, next.z - mover.position.z) < 0.001) return;
    mover.position = { ...next, y: scene.getFloorY(next.x, next.z) };
    mover.rig.root.position.copy(mover.position);
  }

  private resolveClip(
    request: TownActionRequest,
    actorState: ActorState | null,
  ): { readonly boundClip: BoundActionClip | null; readonly clipMissing: boolean } {
    const config = this.ctx.getConfig();
    const glbLoader = this.ctx.getGlbLoader();
    const roomId = request.roomId;
    const sceneId = this.ctx.getSnapshot().sceneId;
    const rigRoot = actorState?.rig.root ?? null;
    const requireAuthored = config.requireAuthoredActionClips === true;

    let clipMissing = false;
    let candidateClip: THREE.AnimationClip | null = null;
    let explicitBeats: readonly number[] | undefined;

    const resolved = config.actionClipResolver?.(request.action, request.actor.id, { roomId, sceneId });
    if (resolved === 'missing') return { boundClip: null, clipMissing: true };
    if (resolved === null && requireAuthored) return { boundClip: null, clipMissing: true };
    if (resolved && typeof resolved === 'object') {
      if ('clip' in resolved) {
        candidateClip = resolved.clip;
        explicitBeats = resolved.contactBeatsSec;
      } else {
        candidateClip = resolved;
      }
    }

    const configuredAssetId = config.actionAssetIds?.[request.action];
    if (!candidateClip && configuredAssetId !== undefined) {
      const gltf = glbLoader.get(configuredAssetId);
      if (!gltf) {
        clipMissing = true;
      } else {
        candidateClip = selectAuthoredActionClip(request.action, gltf.animations) ?? gltf.animations[0] ?? null;
        if (!candidateClip) clipMissing = true;
      }
    }

    if (!candidateClip && !clipMissing && actorState && actorState.rig.sourceClips.length > 0) {
      candidateClip = selectAuthoredActionClip(request.action, actorState.rig.sourceClips);
    }

    if (!candidateClip && !clipMissing) {
      for (const assetId of resolveActionCandidateAssetIds(request.action)) {
        const gltf = glbLoader.get(assetId);
        if (!gltf) continue;
        candidateClip = selectAuthoredActionClip(request.action, gltf.animations) ?? gltf.animations[0] ?? null;
        if (candidateClip) break;
      }
    }

    if (candidateClip && rigRoot) {
      const bound = bindActionClipToRig(candidateClip, rigRoot);
      if (bound) {
        const beats =
          explicitBeats && explicitBeats.length > 0
            ? explicitBeats.map((b) => clampValue(b, 0, bound.durationSec)).sort((a, b) => a - b)
            : bound.contactBeatsSec;
        return { boundClip: { ...bound, contactBeatsSec: beats }, clipMissing };
      }
    }

    if (requireAuthored) clipMissing = true;
    return { boundClip: null, clipMissing };
  }

  private checkPropAssetsMissing(request: TownActionRequest): boolean {
    const glbLoader = this.ctx.getGlbLoader();
    const refs = [request.vessel, ...request.contacts.map((c) => c.prop)];
    for (const ref of refs) {
      if (!ref) continue;
      const info = this.resolvePropReferenceVisual(ref.id);
      if (info.modelId !== null) {
        if (glbLoader.hasFailed(info.modelId) || !glbLoader.get(info.modelId)) return true;
      } else if (!info.hasSceneVisual && !glbLoader.get(ref.id)) {
        return true;
      }
    }
    return false;
  }

  private resolveAndAttachGear(
    request: TownActionRequest,
    actorState: ActorState | null,
    gearRegistry: DisposableRegistry,
    attachedGearNodes: THREE.Object3D[],
  ): boolean {
    const glbLoader = this.ctx.getGlbLoader();
    let missing = false;
    for (const gearRef of request.gear) {
      const gltf = glbLoader.get(gearRef.id);
      if (!gltf) {
        missing = true;
        continue;
      }
      if (!actorState) continue;
      const clone = gltf.scene.clone(true);
      clone.name = `action_gear_${gearRef.id}`;
      clone.traverse((obj) => {
        getUserData(obj)['hitDisabled'] = true;
        if (isMesh(obj)) {
          obj.castShadow = false;
          obj.receiveShadow = false;
        }
      });
      gearRegistry.trackObjectTree(clone);
      const parent = actorState.rig.spineBone ?? actorState.rig.root;
      parent.add(clone);
      attachedGearNodes.push(clone);
    }
    return missing;
  }

  private computeContactBeats(
    contactCount: number,
    durationSec: number,
    boundClip: BoundActionClip | null,
    defaultFractions: readonly number[],
  ): readonly number[] {
    const beats: number[] = [];
    for (let i = 0; i < contactCount; i += 1) {
      if (boundClip && i < boundClip.contactBeatsSec.length) {
        beats.push(clampValue(boundClip.contactBeatsSec[i] ?? durationSec, 0, durationSec));
      } else if (!boundClip && i < defaultFractions.length) {
        beats.push(clampValue((defaultFractions[i] ?? 1) * durationSec, 0, durationSec));
      } else {
        beats.push(durationSec);
      }
    }
    return beats;
  }

  private freeVesselHand(owner: TownActionActorRef, incoming: string): void {
    for (const [id, record] of this.heldProps) {
      if (id !== incoming && isPorchVessel(id) && sameActorRef(record.owner, owner)) this.releasePropToWorld(id);
    }
  }

  private ensurePropHeldBy(propId: string, owner: TownActionActorRef, actionId: string): void {
    const key = this.propKey(propId);
    if (isPorchVessel(key)) this.freeVesselHand(owner, key);
    const existing = this.heldProps.get(key);
    if (existing && sameActorRef(existing.owner, owner)) return;
    if (existing) {
      this.detachVisualFromOwner(existing.owner, existing);
      this.heldProps.delete(key);
    }

    const builtScene = this.ctx.getBuiltScene();
    const descriptor = this.ctx.getDescriptor();
    const dyn = this.ctx.getDynamicItems().get(propId) ?? null;
    const resolved =
      builtScene && descriptor
        ? resolveStagePropEntry(builtScene, descriptor, propId, { allowInactiveAlias: true })
        : null;

    let sourceKind: 'dynamic' | 'built' | 'none' = 'none';
    let originalPos: StageVec3 = { x: 0, y: 0, z: 0 };
    let resolvedTargetId: string | null = null;

    if (dyn) {
      sourceKind = 'dynamic';
      originalPos = { ...dyn.position };
      dyn.group.visible = false;
      getUserData(dyn.hitProxy)['hitDisabled'] = true;
    } else if (resolved) {
      sourceKind = 'built';
      const prop = resolved.prop;
      resolvedTargetId = prop.resolvedTargetId;
      originalPos = { x: prop.group.position.x, y: prop.group.position.y, z: prop.group.position.z };
      prop.group.visible = false;
      syncPropHitTargets(prop, propId, true);
    }

    const record: HeldPropRecord = {
      propId,
      owner,
      grabbedByActionId: actionId,
      handedOff: false,
      sourceKind,
      originalPos,
      refillable: isRefillableProp(key),
      resolvedTargetId,
      visualRegistry: null,
    };
    this.heldProps.set(key, record);
    this.attachVisualToOwner(owner, record, resolved?.prop ?? null);
    if (record.refillable || isPorchVessel(key)) this.ctx.syncItems();
  }

  private attachVisualToOwner(
    owner: TownActionActorRef,
    record: HeldPropRecord,
    builtProp: BuiltPropEntry | null,
  ): void {
    if (owner.kind !== 'actor') return;
    const actor = this.ctx.getActors().get(owner.id);
    if (!actor) return;

    clearHandProp(actor.rig);
    record.visualRegistry?.disposeAll();
    record.visualRegistry = null;

    const dims = measureRigDimensions(actor.rig);
    const targetMaxDim = builtProp && isPorchVessel(builtProp.spec.id)
      ? builtProp.spec.bounds3d.maxY - builtProp.spec.bounds3d.minY
      : 0.22 * clampValue(dims.height / 1.25, 0.82, 1.25);
    const modelId = builtProp?.spec.modelId ?? null;
    const gltf = modelId ? this.ctx.getGlbLoader().get(modelId) : this.ctx.getGlbLoader().get(record.propId);

    if (gltf) {
      attachHandProp(actor.rig, gltf, targetMaxDim);
      return;
    }
    if (record.sourceKind === 'none') return;

    const reg = new DisposableRegistry();
    record.visualRegistry = reg;
    const [w, h, d] = resolveDynamicDimensions(record.propId);
    const spec: StageScenePropPlacement = builtProp?.spec ?? {
      id: record.propId,
      touchAreaId: record.propId,
      itemId: record.propId,
      modelId: null,
      displayKind: 'custom_sculpt',
      position: { x: 0, y: 0, z: 0 },
      rotationY: 0,
      bounds3d: { minX: -w * 0.5, minY: 0, minZ: -d * 0.5, maxX: w * 0.5, maxY: h, maxZ: d * 0.5 },
      hitBox: { minX: -w * 0.5, minY: 0, minZ: -d * 0.5, maxX: w * 0.5, maxY: h, maxZ: d * 0.5 },
      walkTo: null,
      faceTarget: { x: 0, y: h * 0.5, z: 0 },
      interactive: false,
    };
    const visual = buildProceduralPropVisual(
      spec,
      false,
      reg,
      this.ctx.getConfig().palette,
      this.ctx.getDescriptor()?.shell,
    );
    visual.traverse((child) => {
      getUserData(child)['hitDisabled'] = true;
      if (isMesh(child)) {
        child.castShadow = false;
        child.receiveShadow = false;
      }
    });

    const box = new THREE.Box3().setFromObject(visual);
    const size = new THREE.Vector3();
    const center = new THREE.Vector3();
    box.getSize(size);
    box.getCenter(center);
    const maxDim = Math.max(size.x, size.y, size.z, 0.001);
    const scale = targetMaxDim / maxDim;

    const holder = new THREE.Group();
    holder.name = 'held_prop_wrapper';
    getUserData(holder)['hitDisabled'] = true;
    visual.scale.setScalar(scale);
    visual.position.set(-center.x * scale, -center.y * scale + 0.02, -center.z * scale + 0.04);
    holder.add(visual);
    actor.rig.handSocket.add(holder);
    actor.rig.heldPropGroup = holder;
  }

  syncCarriedVessels(): void {
    for (const [id, record] of this.heldProps) {
      if (!isPorchVessel(id) || record.owner.kind !== 'actor') continue;
      const actor = this.ctx.getActors().get(record.owner.id);
      if (!actor) continue;
      // Asset loading or a wardrobe change can replace the entire rig.
      if (!actor.rig.heldPropGroup) {
        this.attachVisualToOwner(record.owner, record, this.ctx.getBuiltScene()?.propsById.get(id) ?? null);
      }
      poseCarriedVessel(actor.rig, !this.isActorInActiveAction(actor.id));
    }
  }

  private detachVisualFromOwner(owner: TownActionActorRef, record: HeldPropRecord): void {
    if (owner.kind === 'actor') {
      const actor = this.ctx.getActors().get(owner.id);
      if (actor) clearHandProp(actor.rig);
    }
    record.visualRegistry?.disposeAll();
    record.visualRegistry = null;
  }

  private releasePropToWorld(propId: string, destinationPos?: StageVec3): void {
    const record = this.heldProps.get(propId);
    if (!record) return;
    this.detachVisualFromOwner(record.owner, record);
    this.heldProps.delete(propId);

    const dyn = this.ctx.getDynamicItems().get(propId);
    if (dyn) {
      const pos = destinationPos ?? record.originalPos;
      dyn.position = { ...pos };
      dyn.group.position.set(pos.x, pos.y, pos.z);
      dyn.group.visible = true;
      getUserData(dyn.hitProxy)['hitDisabled'] = false;
      return;
    }

    const builtScene = this.ctx.getBuiltScene();
    const descriptor = this.ctx.getDescriptor();
    if (builtScene && descriptor) {
      const prop = resolveStagePropEntry(builtScene, descriptor, propId, { allowInactiveAlias: true })?.prop;
      if (prop) {
        if (destinationPos) {
          prop.group.position.set(
            destinationPos.x - prop.spec.position.x,
            destinationPos.y - prop.spec.position.y,
            destinationPos.z - prop.spec.position.z,
          );
        } else {
          prop.group.position.set(record.originalPos.x, record.originalPos.y, record.originalPos.z);
        }
        prop.group.visible = true;
        syncPropHitTargets(prop, record.resolvedTargetId ?? propId, false);
      }
    }
  }

  private applyContactEffect(act: ActiveActionRecord, contact: TownActionContact): void {
    const propId = contact.prop ? this.propKey(contact.prop.id) : null;
    if (contact.effect === 'grab' && propId) {
      this.ensurePropHeldBy(propId, act.request.actor, act.request.actionId);
      return;
    }
    if (contact.effect === 'handOff' && propId && act.request.partner) {
      let record = this.heldProps.get(propId);
      if (!record) {
        this.ensurePropHeldBy(propId, act.request.actor, act.request.actionId);
        record = this.heldProps.get(propId);
      }
      if (record) {
        this.detachVisualFromOwner(record.owner, record);
        if (isPorchVessel(propId)) this.freeVesselHand(act.request.partner, propId);
        record.owner = act.request.partner;
        record.handedOff = true;
        const builtScene = this.ctx.getBuiltScene();
        const descriptor = this.ctx.getDescriptor();
        const builtProp =
          builtScene && descriptor
            ? resolveStagePropEntry(builtScene, descriptor, propId, { allowInactiveAlias: true })?.prop ?? null
            : null;
        this.attachVisualToOwner(act.request.partner, record, builtProp);
      }
      return;
    }
    if (contact.effect === 'release' && propId) {
      const table = act.request.target;
      const onBistro = table && (table.kind === 'spot' || table.kind === 'item') &&
        (table.id === 'porch_side_table' || this.propKey(table.id) === 'front_bistro_table');
      // Each vessel has its own place. A generic table center would stack
      // the three drinks, then jump on the next host snapshot.
      const dest = onBistro && isPorchVessel(propId) ? this.ctx.getBuiltScene()?.propsById.get(propId)?.spec.position
        : act.targetInfo.hasSurface ? act.targetInfo.contactPos : undefined;
      this.releasePropToWorld(propId, dest);
    }
  }

  private fireContactAtIndex(act: ActiveActionRecord, index: number): void {
    const contact = act.request.contacts[index];
    if (!contact) return;
    this.applyContactEffect(act, contact);
    this.emitAdmitted({
      type: 'contact',
      actionId: act.request.actionId,
      contactId: contact.id,
      effect: contact.effect,
      prop: contact.prop,
      from: act.request.actor,
      to: contact.effect === 'handOff' ? act.request.partner : null,
    });
  }

  private poseActiveRecord(act: ActiveActionRecord, progress: number): void {
    const actor =
      act.request.actor.kind === 'actor' ? this.ctx.getActors().get(act.request.actor.id) ?? null : null;
    if (!actor) return;
    const partner =
      act.request.partner?.kind === 'actor'
        ? this.ctx.getActors().get(act.request.partner.id) ?? null
        : null;
    const isTransitionPose = act.kind === 'sit' || act.kind === 'bedtime' || act.kind === 'stand';
    const actorSeated = !isTransitionPose
      ? this.seatedActors.get(actor.id) ?? null
      : null;
    const partnerSeated =
      !isTransitionPose && partner ? this.seatedActors.get(partner.id) ?? null : null;

    applyActionPoseFrame(
      {
        kind: act.kind,
        request: act.request,
        actor,
        partner,
        actorSeated,
        partnerSeated,
        startActorPos: act.startActorPos,
        startActorYaw: act.startActorYaw,
        targetInfo: act.targetInfo,
        actorDims: act.actorDims,
        partnerDims: act.partnerDims,
        legBones: act.legBones,
        boundClip: act.boundClip,
        mixerAction: act.mixerAction,
        builtScene: this.ctx.getBuiltScene(),
        extraRestQuats: this.extraRestQuats,
        cycleSec: this.ctx.isReducedMotion() ? 0 : act.elapsedSec,
      },
      progress,
    );

    if ((act.kind === 'sit' || act.kind === 'bedtime') && progress > 0) {
      this.seatedActors.set(actor.id, {
        seatKind: act.kind,
        pivotY: actor.rig.seatPivot?.position.y ?? 0,
        position: { ...actor.position },
        yaw: actor.yaw,
        contactPos: { ...act.targetInfo.contactPos },
        facingPos: { ...act.targetInfo.facingPos },
        actorHeight: act.actorDims.height,
        actorDims: act.actorDims,
        legBones: act.legBones,
      });
    }
  }

  private maintainIdleSeatedActors(): void {
    for (const [actorId, seated] of this.seatedActors) {
      if (this.isActorInActiveAction(actorId)) continue;
      const actor = this.ctx.getActors().get(actorId);
      if (!actor) continue;
      // The reset below zeroes the head look; keep it so a seated actor can still glance around.
      const look = actor.rig.headLookYaw;
      applyIdleSeatedPose(actor, seated, this.extraRestQuats);
      actor.rig.headLookYaw = look;
    }
  }

  private restoreActorStandingPose(actorId: string, explicitFloorPos: StageVec3 | null = null): void {
    if (this.isActorControlled(actorId)) return;
    const actor = this.ctx.getActors().get(actorId);
    if (!actor) return;
    const builtScene = this.ctx.getBuiltScene();
    const targetPos = explicitFloorPos ?? actor.snapshotPosition ?? actor.position;
    const floorY = explicitFloorPos && builtScene ? builtScene.getFloorY(targetPos.x, targetPos.z) : targetPos.y;
    actor.position = { x: targetPos.x, y: floorY, z: targetPos.z };
    actor.yaw = actor.snapshotYaw ?? actor.yaw;
    actor.poseKind = actor.snapshotPoseKind ?? 'idle';
    actor.rig.root.rotation.order = 'XYZ';
    actor.rig.root.rotation.set(0, actor.yaw, 0);
    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    if (actor.rig.fallbackLimbs) {
      actor.rig.fallbackLimbs.torso.rotation.set(0, 0, 0);
    }
    resetCharacterToIdle(actor.rig);
  }

  private settleAction(act: ActiveActionRecord): void {
    while (act.nextContactIndex < act.request.contacts.length) {
      const idx = act.nextContactIndex;
      act.nextContactIndex += 1;
      this.fireContactAtIndex(act, idx);
      if (!this.activeActions.has(act.request.actionId)) return;
    }
    this.poseActiveRecord(act, 1);

    if (act.request.mode === 'oneShot') {
      this.finishAction(act, 'finished', null);
    } else {
      act.status = 'holding';
      this.emitAdmitted({ type: 'holding', actionId: act.request.actionId });
      if (act.pendingRelease && this.activeActions.has(act.request.actionId)) {
        this.finishAction(act, 'finished', null);
      } else {
        this.ctx.renderNow();
      }
    }
  }

  private cleanupActionVisuals(
    act: ActiveActionRecord,
    restoreActorPose: boolean,
  ): void {
    if (act.mixerAction) {
      act.mixerAction.stop();
      const actor =
        act.request.actor.kind === 'actor'
          ? this.ctx.getActors().get(act.request.actor.id)
          : undefined;
      if (actor?.rig.mixer && act.boundClip) {
        actor.rig.mixer.uncacheAction(act.boundClip.clip);
        actor.rig.mixer.uncacheClip(act.boundClip.clip);
      }
    }

    for (const node of act.attachedGearNodes) {
      node.parent?.remove(node);
    }
    act.gearRegistry.disposeAll();

    if (restoreActorPose) {
      for (const participant of collectParticipants(act.request)) {
        if (participant.kind !== 'actor') continue;
        const actor = this.ctx.getActors().get(participant.id);
        const porchContact = (act.kind === 'pickup' || act.kind === 'handOff') &&
          this.ctx.getBuiltScene()?.setShuttersOpen && actor?.kind === 'player' && !this.seatedActors.has(actor.id);
        const explicitFloorPos = act.kind === 'stand' ? act.targetInfo.approachPos : porchContact ? actor.position : null;
        this.restoreActorStandingPose(participant.id, explicitFloorPos);
      }
    }
  }

  private finishAction(
    act: ActiveActionRecord,
    outcome: TownActionOutcome,
    reason: TownActionInterruptReason | null,
    preservePropIds?: ReadonlySet<string>,
  ): void {
    if (!this.activeActions.delete(act.request.actionId)) return;
    if (
      (act.kind === 'sit' || act.kind === 'bedtime') &&
      act.request.actor.kind === 'actor' &&
      reason !== 'superseded'
    ) {
      this.seatedActors.delete(act.request.actor.id);
    }
    this.cleanupActionVisuals(act, outcome !== 'disposed');
    const partner = act.request.partner;
    const toPlayer = partner?.kind === 'actor' && this.ctx.getActors().get(partner.id)?.kind === 'player';
    const refill = act.kind === 'water' || act.kind === 'drink' || act.kind === 'eatGuineo' ||
      (act.kind === 'handOff' && !toPlayer);
    let refreshItems = false;
    for (const propId of act.usedPropIds) {
      const rec = this.heldProps.get(propId);
      if (!rec || preservePropIds?.has(propId)) continue;
      if (outcome === 'finished') {
        if (!rec.refillable || !refill) continue;
      } else if (rec.refillable) {
        // An interrupted action can inherit a consumable from an earlier pickup.
        // Keep it in hand while the host still hides the table copy.
        if (this.ctx.getSnapshot().items.some((item) => this.propKey(item.id) === propId && item.state === 'hidden')) continue;
      } else if (rec.grabbedByActionId !== act.request.actionId || rec.handedOff) {
        continue;
      }
      this.releasePropToWorld(propId);
      refreshItems ||= rec.refillable || isPorchVessel(propId);
    }
    if (refreshItems && reason !== 'sceneChanged' && reason !== 'contextLost') this.ctx.syncItems();
    if (outcome !== 'disposed') {
      this.maintainIdleSeatedActors();
    }
    this.emitAdmitted({
      type: 'ended',
      actionId: act.request.actionId,
      outcome,
      reason,
    });
    if (outcome !== 'disposed') {
      this.ctx.renderNow();
    }
  }

  private interruptAction(
    actionId: string,
    reason: TownActionInterruptReason,
    preservePropIds?: ReadonlySet<string>,
  ): void {
    const act = this.activeActions.get(actionId);
    if (!act) return;
    this.finishAction(act, 'interrupted', reason, preservePropIds);
  }

  releaseAction(actionId: string): void {
    if (this.ctx.isDisposed()) return;
    const act = this.activeActions.get(actionId);
    if (!act || act.request.mode === 'oneShot') return;
    if (act.status === 'holding') {
      this.finishAction(act, 'finished', null);
      return;
    }
    act.pendingRelease = true;
  }

  cancelAction(actionId: string): void {
    if (this.ctx.isDisposed()) return;
    const act = this.activeActions.get(actionId);
    if (!act) return;
    this.finishAction(act, 'cancelled', null);
  }

  step(simDt: number): void {
    if (this.ctx.isDisposed() || (this.activeActions.size === 0 && this.seatedActors.size === 0)) {
      return;
    }

    for (const act of [...this.activeActions.values()]) {
      if (!this.activeActions.has(act.request.actionId)) continue;

      if (act.status === 'holding') {
        // A sustained ambient verb keeps looping while it holds.
        if (isAmbientKind(act.kind)) act.elapsedSec += simDt;
        this.poseActiveRecord(act, 1);
        continue;
      }

      act.elapsedSec += simDt;
      while (act.nextContactIndex < act.request.contacts.length) {
        const beat = act.contactBeatsSec[act.nextContactIndex] ?? act.durationSec;
        if (act.elapsedSec + 1e-6 < beat) break;
        const idx = act.nextContactIndex;
        act.nextContactIndex += 1;
        this.fireContactAtIndex(act, idx);
        if (!this.activeActions.has(act.request.actionId)) break;
      }
      if (!this.activeActions.has(act.request.actionId)) continue;

      const progress = clampValue(act.elapsedSec / Math.max(0.001, act.durationSec), 0, 1);
      this.poseActiveRecord(act, progress);

      if (act.elapsedSec >= act.durationSec) {
        if (act.request.mode === 'oneShot') {
          this.finishAction(act, 'finished', null);
        } else {
          act.status = 'holding';
          this.emitAdmitted({ type: 'holding', actionId: act.request.actionId });
          if (act.pendingRelease && this.activeActions.has(act.request.actionId)) {
            this.finishAction(act, 'finished', null);
          }
        }
      }
    }

    this.maintainIdleSeatedActors();
  }

  onCommandForActor(_commandType: 'walkTo' | 'turnTo' | 'playAnimation', actorId: string): void {
    const wasSeated = this.seatedActors.delete(actorId);
    const ref: TownActionActorRef = { kind: 'actor', id: actorId };
    let interruptedAny = false;
    for (const act of [...this.activeActions.values()]) {
      if (sameActorRef(act.request.actor, ref) || sameActorRef(act.request.partner, ref)) {
        this.interruptAction(act.request.actionId, 'superseded');
        interruptedAny = true;
      }
    }
    if (wasSeated && !interruptedAny) {
      this.restoreActorStandingPose(actorId);
    }
  }

  onSnapshotApplied(prev: TownStageSnapshot, next: TownStageSnapshot): void {
    if (next.sceneId !== prev.sceneId || next.roomId !== prev.roomId) {
      this.seatedActors.clear();
      for (const act of [...this.activeActions.values()]) {
        this.interruptAction(act.request.actionId, 'sceneChanged');
      }
      this.clearAllHeldProps();
      return;
    }

    if (!this.activeActions.size && !this.heldProps.size && !this.seatedActors.size) return;
    const actorIds = new Set(next.actors.map((a) => a.id));
    const itemsById = new Map(next.items.map((i) => [this.propKey(i.id), i]));
    const unavailable = (id: string) => {
      const key = this.propKey(id);
      if (isPorchVessel(key) && itemsById.has(key) && this.heldProps.has(key)) return false;
      return isItemGoneOrHidden(itemsById, key);
    };

    for (const actorId of [...this.seatedActors.keys()]) {
      if (!actorIds.has(actorId)) {
        this.seatedActors.delete(actorId);
      }
    }

    for (const act of [...this.activeActions.values()]) {
      const missingActor = collectParticipants(act.request).some(
        (ref) => ref.kind === 'actor' && !actorIds.has(ref.id),
      );
      if (missingActor) {
        this.interruptAction(act.request.actionId, 'participantRemoved');
        continue;
      }

      const vesselGone = act.request.vessel !== null && unavailable(act.request.vessel.id);
      const targetGone =
        act.request.target?.kind === 'item' && !itemsById.has(this.propKey(act.request.target.id));
      let unfiredPropGone = false;
      for (let i = act.nextContactIndex; i < act.request.contacts.length; i += 1) {
        const prop = act.request.contacts[i]?.prop;
        if (prop && unavailable(prop.id)) {
          unfiredPropGone = true;
          break;
        }
      }

      if (vesselGone || targetGone || unfiredPropGone) {
        this.interruptAction(act.request.actionId, 'participantRemoved');
      }
    }

    for (const [propId, rec] of [...this.heldProps.entries()]) {
      if (isItemGoneOrHidden(itemsById, propId)) {
        // Hidden suppresses the table copy while the player carries a consumable.
        if (isPorchVessel(propId) && itemsById.has(propId) &&
            rec.owner.kind === 'actor' && actorIds.has(rec.owner.id)) continue;
        if (rec.refillable && itemsById.has(propId) && rec.owner.kind === 'actor' &&
            next.actors.some((actor) => actor.id === rec.owner.id && actor.kind === 'player')) continue;
        this.detachVisualFromOwner(rec.owner, rec);
        this.heldProps.delete(propId);
      } else if (isPorchVessel(propId) && rec.owner.kind === 'actor' && actorIds.has(rec.owner.id) &&
          prev.items.some((item) => {
            const current = itemsById.get(propId);
            return current?.id === item.id && item.state === current.state &&
              item.position?.x === current.position?.x && item.position?.y === current.position?.y;
          })) {
        // A movement-only snapshot is not a request to put the vessel back.
        continue;
      } else if (
        (rec.owner.kind === 'actor' && !actorIds.has(rec.owner.id)) ||
        !Array.from(this.activeActions.values()).some((act) => act.usedPropIds.has(propId))
      ) {
        this.releasePropToWorld(propId);
      }
    }
  }

  onReducedMotionEnabled(): void {
    for (const act of [...this.activeActions.values()]) {
      if (act.status === 'running') {
        this.settleAction(act);
      }
    }
    this.maintainIdleSeatedActors();
  }

  onContextLost(): void {
    const seatedIds = [...this.seatedActors.keys()];
    this.seatedActors.clear();
    for (const act of [...this.activeActions.values()]) {
      this.interruptAction(act.request.actionId, 'contextLost');
    }
    for (const actorId of seatedIds) {
      this.restoreActorStandingPose(actorId);
    }
    for (const propId of [...this.heldProps.keys()]) {
      this.releasePropToWorld(propId);
    }
  }

  onDispose(): void {
    this.seatedActors.clear();
    for (const act of [...this.activeActions.values()]) {
      this.cleanupActionVisuals(act, false);
    }
    this.activeActions.clear();
    this.clearAllHeldProps();
    const events = this.ledger.endAll('disposed', null);
    for (const ev of events) {
      this.emitRaw(ev);
    }
  }

  clearAllHeldProps(): void {
    for (const rec of this.heldProps.values()) {
      this.detachVisualFromOwner(rec.owner, rec);
    }
    this.heldProps.clear();
  }
}
