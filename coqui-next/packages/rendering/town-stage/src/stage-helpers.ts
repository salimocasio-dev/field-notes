import {
  type SpatialRoom,
  type TownPoint,
  type TownStageAnimation,
  type TownStageQuality,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
  townStagePixelRatio,
  validateTownStageSnapshot,
} from '@coqui/contracts';
import type { NavMesh, NodeRef } from 'navcat';
import * as THREE from 'three';
import type { GuideBeacon, TapPulseRing } from './beacon.ts';
import { prepareMeshForBvh } from './bvh-raycast.ts';
import { shortestAngleDiff, type TownCameraController } from './camera.ts';
import {
  FAMILY_HOUSE_CAST,
  resolveCharacterBodyModelId,
  resolveCharacterHairModelId,
} from './character-models.ts';
import { PORCH_CLEARANCE } from './family-house/front.ts';
import { FRONT_WINDOW_X, resolveFamilyHouseLighting, resolveFamilyHouseRoomKey } from './family-house/index.ts';
import type { GlbAssetLoader } from './glb-loader.ts';
import {
  createBackdropTexture,
  DisposableRegistry,
  releaseObjectTreeGpuResources,
} from './materials.ts';
import {
  NAV_POINT_TOLERANCE,
  type NavWaypoint,
  RoomNavController,
  type StageNavPortal,
} from './nav-locomotion.ts';
import { resolveAtmosphereLighting, resolveHairColor } from './palette.ts';
import { auditRoomLayout, AVATAR_RADIUS } from './pathfinding.ts';
import { layoutPointToWorld, layoutPointToWorldUnclamped } from './raycast.ts';
import {
  buildFallbackCharacter,
  buildRiggedCharacter,
  resetCharacterToIdle,
  type RiggedCharacter,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from './rigging.ts';
import type { BuiltScene } from './room-builder.ts';
import {
  type FloorPartitionedSpatialIndex,
  resolveFloorIndex,
  type StageSpatialTriggerEvent,
} from './spatial-index.ts';
import {
  createStageBudgetStats,
  type DynamicItemEntry,
  inWindowAlcove,
  projectStageTarget,
  reconcileDoorwaysState,
  reconcileItemsState,
  resolveStagePropEntry,
  syncFamilyHouseAutoShutters,
  syncStageFadeVisuals,
} from './stage-items.ts';
export {
  createStageBudgetStats,
  type DynamicItemEntry,
  projectStageTarget,
  reconcileDoorwaysState,
  reconcileItemsState,
  syncFamilyHouseAutoShutters,
  syncStageFadeVisuals,
};
import {
  type CharacterPoseDiagnostics,
  getUserData,
  HITBOX_LAYER,
  isMesh,
  MOBILE_STAGE_LIMITS,
  type StageLayoutAuditResult,
  type StageRigDiagnostics,
  type StageSceneDescriptor,
  type StageVec3,
  type ThreeTownStageFactoryConfig,
  type ThreeTownStageRendererAdapter,
} from './types.ts';

export function requestNextAnimationFrame(callback: FrameRequestCallback): number | null {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return null;
  }
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    return null;
  }
  return requestAnimationFrame(callback);
}

export function isSystemReducedMotion(): boolean {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return false;
  }
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

export function validatedSnapshot(snapshot: TownStageSnapshot): TownStageSnapshot {
  const problems = validateTownStageSnapshot(snapshot);
  if (problems.length > 0) {
    throw new Error(`Invalid TownStage snapshot: ${problems.join(', ')}`);
  }
  return snapshot;
}

export function cancelActorWalkById(
  actors: ReadonlyMap<string, ActorState>,
  actorId: string,
  onReject: (requestId: string, reason: 'unreachable') => void,
): void {
  const actor = actors.get(actorId);
  if (!actor) return;
  const reqId = cancelActorWalk(actor);
  if (reqId !== null) {
    onReject(reqId, 'unreachable');
  }
}

export function createDefaultWebgl2Renderer(
  canvas: HTMLCanvasElement,
  options: { readonly antialias: boolean; readonly powerPreference: WebGLPowerPreference },
): ThreeTownStageRendererAdapter | null {
  let gl2: WebGL2RenderingContext | null = null;
  try {
    const raw = canvas.getContext('webgl2', {
      antialias: options.antialias,
      powerPreference: options.powerPreference,
      alpha: false,
    });
    if (raw && 'createShader' in raw) {
      gl2 = raw;
    }
  } catch {
    gl2 = null;
  }
  if (!gl2) {
    return null;
  }

  try {
    return new THREE.WebGLRenderer({
      canvas,
      context: gl2,
      antialias: options.antialias,
      powerPreference: options.powerPreference,
    });
  } catch {
    return null;
  }
}

export class AdaptiveDprController {
  private budgetDpr: number;
  private activeDpr: number;
  private readonly samples: number[] = [];

  constructor(viewport: TownStageViewport, quality: TownStageQuality) {
    this.budgetDpr = townStagePixelRatio(viewport, quality);
    this.activeDpr = this.budgetDpr;
  }

  get currentPixelRatio(): number {
    return this.activeDpr;
  }

  updateBudget(viewport: TownStageViewport, quality: TownStageQuality): number {
    this.budgetDpr = townStagePixelRatio(viewport, quality);
    this.activeDpr = Math.min(this.activeDpr, this.budgetDpr);
    if (this.samples.length === 0) {
      this.activeDpr = this.budgetDpr;
    }
    return this.activeDpr;
  }

  recordFrameDuration(durationMs: number): boolean {
    if (!Number.isFinite(durationMs) || durationMs <= 0) return false;
    this.samples.push(durationMs);
    if (this.samples.length > 48) {
      this.samples.shift();
    }

    const floorDpr = Math.max(1, Math.min(this.budgetDpr, MOBILE_STAGE_LIMITS.adaptiveFloorPixelRatio));
    if (this.samples.length >= 16 && this.activeDpr > floorDpr) {
      const recent16 = this.samples.slice(-16);
      const avg16 = recent16.reduce((a, b) => a + b, 0) / recent16.length;
      if (avg16 > 24) {
        this.activeDpr = floorDpr;
        return true;
      }
    }

    if (this.samples.length >= 48 && this.activeDpr < this.budgetDpr) {
      const avg48 = this.samples.reduce((a, b) => a + b, 0) / this.samples.length;
      if (avg48 < 15) {
        this.activeDpr = this.budgetDpr;
        return true;
      }
    }

    return false;
  }
}

export interface ActorState {
  readonly id: string;
  readonly kind: 'player' | 'npc';
  rig: RiggedCharacter;
  hitProxy: THREE.Mesh;
  registry: DisposableRegistry;
  rigSignature: string;
  position: StageVec3;
  yaw: number;
  targetYaw: number | null;
  poseKind: TownStageAnimation;
  snapshotPosition?: StageVec3;
  snappedWalkRequest?: TownPoint;
  windowRevealed?: boolean;
  waveUntil?: number;
  snapshotYaw?: number;
  snapshotPoseKind?: TownStageAnimation;
  walkQueue: StageVec3[];
  navWaypoints: NavWaypoint[];
  navNodeRef: NodeRef | null;
  navOffMeshCrossing: { readonly doorId: string | null } | null;
  activeWalkRequestId: string | null;
  footstepTimer: number;
  readonly phaseOffset: number;
}

function cancelActorWalk(actor: ActorState): string | null {
  const reqId = actor.activeWalkRequestId;
  delete actor.snappedWalkRequest;
  actor.activeWalkRequestId = null;
  actor.walkQueue = [];
  actor.navWaypoints = [];
  actor.navNodeRef = null;
  actor.navOffMeshCrossing = null;
  return reqId;
}

export function headingToWorldYaw(heading: number): number {
  return Math.PI * 0.5 + heading;
}

interface ResolvedActorModelSpec {
  readonly bodyModelId: string | null;
  readonly hairModelId: string | null;
  readonly hairColorId: string | null;
}

function resolveActorModelSpec(
  view: TownStageSnapshot['actors'][number],
  descriptor: StageSceneDescriptor,
): ResolvedActorModelSpec {
  if (view.id === 'coqui_mascota' || view.appearance?.bodyId === 'ani_coqui') {
    return { bodyModelId: 'ani_coqui', hairModelId: null, hairColorId: null };
  }
  if (view.kind === 'player' && view.appearance) {
    return {
      bodyModelId: resolveCharacterBodyModelId(view.appearance.bodyId),
      hairModelId: resolveCharacterHairModelId(view.appearance.hairId),
      hairColorId: view.appearance.hairColorId,
    };
  }
  if (view.kind === 'npc') {
    const anchor = descriptor.npcs.find((n) => n.npcId === view.id || n.id === view.id);
    if (anchor) {
      return {
        bodyModelId: resolveCharacterBodyModelId(anchor.bodyModelId),
        hairModelId: resolveCharacterHairModelId(anchor.hairModelId),
        hairColorId: anchor.hairTokenId,
      };
    }
  }
  if (view.appearance) {
    return {
      bodyModelId: resolveCharacterBodyModelId(view.appearance.bodyId),
      hairModelId: resolveCharacterHairModelId(view.appearance.hairId),
      hairColorId: view.appearance.hairColorId,
    };
  }
  if (view.kind === 'npc' && resolveFamilyHouseRoomKey(descriptor.id)) {
    const visitor = FAMILY_HOUSE_CAST[view.id];
    if (visitor) return visitor;
  }
  return { bodyModelId: null, hairModelId: null, hairColorId: null };
}

function buildActorVisual(
  view: TownStageSnapshot['actors'][number],
  modelSpec: ResolvedActorModelSpec,
  bodyGltf: ReturnType<GlbAssetLoader['get']>,
  hairGltf: ReturnType<GlbAssetLoader['get']>,
  reg: DisposableRegistry,
  shadowsEnabled = false,
): { readonly rig: RiggedCharacter; readonly hitProxy: THREE.Mesh } {
  const frog = modelSpec.bodyModelId === 'ani_coqui';
  const visitor = view.kind === 'npc' && (view.id === 'spouse_f' || view.id === 'spouse_m');
  const rig = bodyGltf || frog || visitor
    ? buildRiggedCharacter(
        bodyGltf,
        hairGltf,
        modelSpec.hairModelId ?? 'hair_short_messy',
        modelSpec.hairColorId ? resolveHairColor(modelSpec.hairColorId) : null,
        reg,
        shadowsEnabled,
        view.appearance,
        modelSpec.bodyModelId,
      )
    : buildFallbackCharacter(view.appearance, reg, shadowsEnabled);

  const isPlayer = view.kind === 'player';
  let proxyW = 0.56;
  let proxyH = 1.56;
  let proxyD = 0.56;
  if (frog) {
    proxyW = 0.46;
    proxyH = 0.34;
    proxyD = 0.64;
  } else if (isPlayer) {
    rig.root.updateMatrixWorld(true);
    const bodyBox = new THREE.Box3();
    const meshBox = new THREE.Box3();
    rig.root.traverse((obj) => {
      if (!isMesh(obj) || !obj.visible) return;
      const objUd = getUserData(obj);
      if (objUd['hitDisabled'] === true || objUd['isHitProxy'] === true) return;
      meshBox.setFromObject(obj);
      if (!meshBox.isEmpty()) bodyBox.union(meshBox);
    });
    const size = new THREE.Vector3(0.36, 1.25, 0.32);
    if (!bodyBox.isEmpty()) bodyBox.getSize(size);
    proxyW = Math.min(0.42, Math.max(0.34, size.x));
    proxyH = Math.min(1.48, Math.max(1.05, size.y));
    proxyD = Math.min(0.38, Math.max(0.30, size.z));
  }

  const hitGeo = reg.trackGeometry(new THREE.BoxGeometry(proxyW, proxyH, proxyD));
  const hitMat = reg.trackMaterial(
    new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false }),
  );
  const hitProxy = new THREE.Mesh(hitGeo, hitMat);
  hitProxy.position.set(0, proxyH * 0.5, 0);
  hitProxy.visible = true;
  hitProxy.layers.set(HITBOX_LAYER);
  prepareMeshForBvh(hitProxy, { registry: reg });
  const ud = getUserData(hitProxy);
  ud['stageTarget'] = { kind: 'actor', id: view.id };
  ud['hitPriority'] = isPlayer ? 3 : 4;
  ud['isPlayerActor'] = isPlayer;
  ud['isHitProxy'] = true;
  rig.root.add(hitProxy);
  return { rig, hitProxy };
}

export function reconcileActorsState(
  scene: THREE.Scene,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  actors: Map<string, ActorState>,
  glbLoader: GlbAssetLoader,
  elapsedSec: number,
  reducedMotion: boolean,
  onRejectWalk: (requestId: string, reason: 'unreachable') => void,
  spatialIndex?: FloorPartitionedSpatialIndex,
  shadowsEnabled = false,
  isActionControlled?: (actorId: string) => boolean,
  reentryNav: RoomNavController | null = null,
): { readonly missingAssetIds: readonly string[] } {
  const keepIds = new Set(snapshot.actors.map((a) => a.id));
  const missingAssets = new Set<string>();

  for (const [id, actor] of actors) {
    if (!keepIds.has(id)) {
      const reqId = cancelActorWalk(actor);
      if (reqId !== null) {
        onRejectWalk(reqId, 'unreachable');
      }
      if (actor.kind === 'npc') {
        spatialIndex?.removeNpc(id);
      }
      scene.remove(actor.rig.root);
      actor.registry.disposeAll();
      actors.delete(id);
    }
  }

  for (let idx = 0; idx < snapshot.actors.length; idx += 1) {
    const view = snapshot.actors[idx];
    if (!view) continue;
    const raw = layoutPointToWorldUnclamped(descriptor.floorSpace, view.position);
    // The host still sends the former greeting spot for these two visitors.
    // Match that exact spot only, never the adjacent doorstep or a passer-by.
    const greeting = (view.id === 'abuela' || view.id === 'papa') && Math.hypot(raw.x + 1.5, raw.z + 1) < 0.001;
    const alcove = view.kind === 'npc' && builtScene.setShuttersOpen && (inWindowAlcove(raw) || greeting);
    const worldXZ = layoutPointToWorld(descriptor.floorSpace, view.position);
    const worldPos = alcove ? { x: FRONT_WINDOW_X, y: 0.16, z: -2.3 }
      : { ...worldXZ, y: builtScene.getFloorY(worldXZ.x, worldXZ.z) };
    const yaw = alcove ? 0 : headingToWorldYaw(view.heading);

    const modelSpec = resolveActorModelSpec(view, descriptor);
    const bodyGltf = modelSpec.bodyModelId ? glbLoader.get(modelSpec.bodyModelId) : null;
    const hairGltf = modelSpec.hairModelId ? glbLoader.get(modelSpec.hairModelId) : null;
    if (modelSpec.bodyModelId && !bodyGltf && !glbLoader.hasFailed(modelSpec.bodyModelId)) {
      missingAssets.add(modelSpec.bodyModelId);
    }
    if (modelSpec.hairModelId && !hairGltf && !glbLoader.hasFailed(modelSpec.hairModelId)) {
      missingAssets.add(modelSpec.hairModelId);
    }

    const hairColorKey = modelSpec.hairColorId ?? 'default';
    const wardrobe = view.appearance;
    const look = wardrobe ? [wardrobe.primaryColorId, wardrobe.accentColorId,
      wardrobe.skinToneId, wardrobe.gearIds.join(',')].join(':') : '';
    const nextSignature = bodyGltf
      ? `glb:${modelSpec.bodyModelId ?? ''}:${hairGltf ? (modelSpec.hairModelId ?? '') : 'nohair'}:${hairColorKey}:${look}`
      : `fallback:${
          view.appearance
            ? `${view.appearance.sex}:${view.appearance.bodyId}:${view.appearance.hairId}:${view.appearance.hairColorId}:${look}`
            : `${modelSpec.bodyModelId ?? 'npc'}:${modelSpec.hairModelId ?? 'none'}:${hairColorKey}`
        }`;

    let actor = actors.get(view.id);
    const controlled = isActionControlled?.(view.id) === true;
    if (!actor) {
      const reg = new DisposableRegistry();
      const { rig, hitProxy } = buildActorVisual(
        view,
        modelSpec,
        bodyGltf,
        hairGltf,
        reg,
        shadowsEnabled,
      );

      rig.root.position.set(worldPos.x, worldPos.y, worldPos.z);
      rig.root.rotation.y = yaw;
      scene.add(rig.root);

      actor = {
        id: view.id,
        kind: view.kind,
        rig,
        hitProxy,
        registry: reg,
        rigSignature: nextSignature,
        position: worldPos,
        yaw,
        targetYaw: null,
        poseKind: view.animation,
        snapshotPosition: worldPos,
        snapshotYaw: yaw,
        snapshotPoseKind: view.animation,
        walkQueue: [],
        navWaypoints: [],
        navNodeRef: null,
        navOffMeshCrossing: null,
        activeWalkRequestId: null,
        footstepTimer: 0,
        phaseOffset: idx * 0.75,
      };
      actors.set(view.id, actor);
    } else {
      // An alcove placement supersedes an unfinished porch walk.
      if (alcove && actor.activeWalkRequestId !== null) {
        const request = cancelActorWalk(actor);
        if (request !== null) onRejectWalk(request, 'unreachable');
      }
      if (!controlled && actor.activeWalkRequestId === null) {
        const prev = actor.snapshotPosition;
        // A visibility resume also reactivates the room. A repeated tap can
        // still be off-mesh after the first echo has consumed the request.
        const restore = reentryNav && actor.kind === 'player'
          ? reentryNav.snapWalkGoal(worldPos, descriptor.walkBounds) : worldPos;
        const reset = reentryNav && restore &&
          Math.hypot(restore.x - actor.position.x, restore.z - actor.position.z) > 0.01;
        if (alcove || reset || !prev || Math.hypot(worldPos.x - prev.x, worldPos.z - prev.z) > 0.01) {
          // After completion the host echoes the requested tap. Keep the
          // reached navmesh position when that tap was off the walkable floor.
          const request = actor.snappedWalkRequest;
          if (restore && (request?.x !== view.position.x || request.y !== view.position.y)) {
            actor.position = alcove ? worldPos : { ...restore, y: builtScene.getFloorY(restore.x, restore.z) };
          }
          delete actor.snappedWalkRequest;
          actor.navNodeRef = null;
          actor.navOffMeshCrossing = null;
        }
        const prevYaw = actor.snapshotYaw;
        if (alcove || reset || prevYaw === undefined || Math.abs(shortestAngleDiff(prevYaw, yaw)) > 0.01) {
          actor.yaw = yaw;
        }
      }
      // A walk defers host changes until the next idle apply. Actions
      // restore their standing pose directly from the latest snapshot.
      if (actor.activeWalkRequestId === null || controlled) {
        actor.snapshotPosition = worldPos;
        actor.snapshotYaw = yaw;
      }
      actor.snapshotPoseKind = view.animation;
      if (actor.rigSignature !== nextSignature) {
        scene.remove(actor.rig.root);
        actor.registry.disposeAll();
        const nextReg = new DisposableRegistry();
        const { rig: nextRig, hitProxy: nextHitProxy } = buildActorVisual(
          view,
          modelSpec,
          bodyGltf,
          hairGltf,
          nextReg,
          shadowsEnabled,
        );
        actor.rig = nextRig;
        actor.hitProxy = nextHitProxy;
        actor.registry = nextReg;
        actor.rigSignature = nextSignature;
        scene.add(nextRig.root);
      }
      if (!controlled) {
        actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
        actor.rig.root.rotation.y = actor.yaw;
        actor.poseKind = view.animation;
      }
    }

    if (!controlled) {
      updateCharacterAnimation(
        actor.rig,
        0.016,
        elapsedSec,
        actor.activeWalkRequestId ? 'walk' : actor.poseKind,
        actor.phaseOffset,
        reducedMotion,
      );
    }
  }

  return { missingAssetIds: Array.from(missingAssets) };
}

export function measureStageRigDiagnostics(
  sceneId: string,
  actors: ReadonlyMap<string, ActorState>,
): StageRigDiagnostics {
  const headPos = new THREE.Vector3();
  const handPos = new THREE.Vector3();
  const socketPos = new THREE.Vector3();
  const leftFootPos = new THREE.Vector3();
  const rightFootPos = new THREE.Vector3();
  const localLeftFoot = new THREE.Vector3();
  const localRightFoot = new THREE.Vector3();
  const hipsPos = new THREE.Vector3();
  const round3 = (v: number): number => Math.round(v * 1000) / 1000;

  const measure = (actor: ActorState): CharacterPoseDiagnostics => {
    const { rig } = actor;
    rig.root.updateMatrixWorld(true);
    if (rig.headBone) {
      rig.headBone.getWorldPosition(headPos);
    } else {
      rig.root.getWorldPosition(headPos);
    }
    if (rig.rightHandBone) {
      rig.rightHandBone.getWorldPosition(handPos);
    } else {
      rig.handSocket.getWorldPosition(handPos);
    }
    rig.handSocket.getWorldPosition(socketPos);
    if (rig.leftFootBone) {
      rig.leftFootBone.getWorldPosition(leftFootPos);
    } else {
      rig.root.getWorldPosition(leftFootPos);
    }
    if (rig.rightFootBone) {
      rig.rightFootBone.getWorldPosition(rightFootPos);
    } else {
      rig.root.getWorldPosition(rightFootPos);
    }

    localLeftFoot.copy(leftFootPos);
    localRightFoot.copy(rightFootPos);
    rig.root.worldToLocal(localLeftFoot);
    rig.root.worldToLocal(localRightFoot);

    if (rig.hipsBone) {
      rig.hipsBone.getWorldPosition(hipsPos);
    } else {
      rig.root.getWorldPosition(hipsPos);
    }

    return {
      id: actor.id,
      headY: round3(headPos.y),
      handY: round3(handPos.y),
      handSocketY: round3(socketPos.y),
      handToHeadDy: round3(handPos.y - headPos.y),
      handToHeadDist: round3(handPos.distanceTo(headPos)),
      hasHeldProp: rig.heldPropGroup !== null,
      leftFootY: round3(leftFootPos.y),
      rightFootY: round3(rightFootPos.y),
      footDeltaY: round3(Math.abs(leftFootPos.y - rightFootPos.y)),
      footDeltaZ: round3(Math.abs(localLeftFoot.z - localRightFoot.z)),
      hipsY: round3(hipsPos.y),
      shoulderY: round3(hipsPos.y + 0.35),
      animState: actor.activeWalkRequestId ? 'walk' : actor.poseKind,
    };
  };

  const all = Array.from(actors.values());
  const player = all.find((a) => a.kind === 'player') ?? null;
  const npcs = all.filter((a) => a.kind === 'npc');
  return {
    sceneId,
    player: player ? measure(player) : null,
    npcs: npcs.map(measure),
  };
}

export function collectSceneAssetIds(
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  actionAssetIds?: Readonly<Record<string, string>>,
): string[] {
  const ids = new Set<string>();
  for (const prop of descriptor.props) {
    if (prop.modelId) ids.add(prop.modelId);
  }
  for (const npc of descriptor.npcs) {
    const bodyId = resolveCharacterBodyModelId(npc.bodyModelId);
    const hairId = resolveCharacterHairModelId(npc.hairModelId);
    if (bodyId) ids.add(bodyId);
    if (bodyId !== 'ani_coqui' && hairId) ids.add(hairId);
  }
  for (const actor of snapshot.actors) {
    const spec = resolveActorModelSpec(actor, descriptor);
    if (spec.bodyModelId) ids.add(spec.bodyModelId);
    if (spec.hairModelId) ids.add(spec.hairModelId);
  }
  if (actionAssetIds) {
    for (const assetId of Object.values(actionAssetIds)) {
      const trimmed = assetId.trim();
      if (trimmed.length > 0) ids.add(trimmed);
    }
  }
  return Array.from(ids);
}

export function settleActiveWalksState(
  actors: ReadonlyMap<string, ActorState>,
  builtScene: BuiltScene | null,
): { readonly completedIds: readonly string[]; readonly playerGoalPos: StageVec3 | null } {
  const completedIds: string[] = [];
  let playerGoalPos: StageVec3 | null = null;

  for (const actor of actors.values()) {
    if (actor.activeWalkRequestId === null) continue;
    const reqId = actor.activeWalkRequestId;
    const last = actor.walkQueue[actor.walkQueue.length - 1];
    if (last && builtScene) {
      const dx = last.x - actor.position.x;
      const dz = last.z - actor.position.z;
      if (Math.hypot(dx, dz) > 0.02) {
        actor.yaw = Math.atan2(dx, dz);
      }
      actor.position = {
        x: last.x,
        y: builtScene.getFloorY(last.x, last.z),
        z: last.z,
      };
    }
    actor.walkQueue = [];
    actor.navWaypoints = [];
    actor.navNodeRef = null;
    actor.navOffMeshCrossing = null;
    actor.activeWalkRequestId = null;
    actor.poseKind = 'idle';
    resetCharacterToIdle(actor.rig);
    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    actor.rig.root.rotation.y = actor.yaw;
    completedIds.push(reqId);
    if (actor.kind === 'player') {
      playerGoalPos = actor.position;
    }
  }

  return { completedIds, playerGoalPos };
}

export function resolveStageTargetWorldPos(
  target: TownStageTarget,
  descriptor: StageSceneDescriptor | null,
  builtScene: BuiltScene | null,
  actors: ReadonlyMap<string, ActorState>,
  dynamicItems: ReadonlyMap<string, DynamicItemEntry>,
): StageVec3 | null {
  if (!descriptor || !builtScene) return null;
  if (target.kind === 'point') {
    if (!Number.isFinite(target.point.x) || !Number.isFinite(target.point.y)) return null;
    const xz = layoutPointToWorld(descriptor.floorSpace, target.point, 0);
    return { x: xz.x, y: builtScene.getFloorY(xz.x, xz.z), z: xz.z };
  }
  if (target.kind === 'actor') {
    const actor = actors.get(target.id);
    return actor ? { ...actor.position } : null;
  }
  if (target.kind === 'doorway') {
    const dw = builtScene.doorwaysById.get(target.id);
    return dw ? { ...dw.spec.position } : null;
  }
  const dyn = dynamicItems.get(target.id);
  if (dyn) {
    return { ...dyn.position };
  }
  const prop = resolveStagePropEntry(builtScene, descriptor, target.id)?.prop;
  if (prop) {
    const animalOffset = prop.animal?.getLocalOffset() ?? { x: 0, y: 0, z: 0 };
    return {
      x: prop.spec.faceTarget.x + prop.group.position.x + animalOffset.x,
      y: prop.spec.faceTarget.y + prop.group.position.y + animalOffset.y,
      z: prop.spec.faceTarget.z + prop.group.position.z + animalOffset.z,
    };
  }
  return null;
}

export function resolveStageCameraInputs(
  snapshot: TownStageSnapshot,
  descriptor: StageSceneDescriptor | null,
  builtScene: BuiltScene | null,
  actors: ReadonlyMap<string, ActorState>,
  dynamicItems: ReadonlyMap<string, DynamicItemEntry>,
  cameraModeOverride: 'follow' | 'focus' | 'overview' | null,
  focusTargetOverride: TownStageTarget | null,
): {
  readonly mode: 'follow' | 'focus' | 'overview';
  readonly playerPos: StageVec3;
  readonly focusTargetPos: StageVec3 | null;
} {
  const player =
    Array.from(actors.values()).find((a) => a.kind === 'player') ??
    Array.from(actors.values())[0];
  const playerPos = player ? player.position : { x: 0, y: 0, z: 0 };

  if (cameraModeOverride === 'focus' && focusTargetOverride) {
    return {
      mode: 'focus',
      playerPos,
      focusTargetPos: resolveStageTargetWorldPos(
        focusTargetOverride,
        descriptor,
        builtScene,
        actors,
        dynamicItems,
      ),
    };
  }

  const cam = snapshot.camera;
  if (cam.mode === 'overview') {
    return { mode: 'overview', playerPos, focusTargetPos: null };
  }
  if (cam.mode === 'focus') {
    return {
      mode: 'focus',
      playerPos,
      focusTargetPos: resolveStageTargetWorldPos(
        cam.target,
        descriptor,
        builtScene,
        actors,
        dynamicItems,
      ),
    };
  }
  const followActor = actors.get(cam.actorId);
  return {
    mode: 'follow',
    playerPos: followActor ? followActor.position : playerPos,
    focusTargetPos: null,
  };
}

export function updateBuiltAnimals(
  builtScene: BuiltScene | null,
  simDt: number,
  reducedMotion: boolean,
): void {
  if (!builtScene) return;
  for (const animal of builtScene.animals) {
    animal.update(simDt, reducedMotion);
  }
}

export function resetBuiltAnimalsToRest(builtScene: BuiltScene | null): void {
  if (!builtScene) return;
  for (const animal of builtScene.animals) {
    animal.resetToRest();
  }
}

export function disposeBuiltAnimals(builtScene: BuiltScene | null): void {
  if (!builtScene) return;
  for (const animal of builtScene.animals) {
    animal.dispose();
  }
}

function collectSceneNavPortals(
  descriptor: StageSceneDescriptor,
  configNavPortals?: readonly StageNavPortal[],
): readonly StageNavPortal[] {
  const portals: StageNavPortal[] = [];
  const seenDoorIds = new Set<string>();
  const addPortal = (portal: StageNavPortal): void => {
    if (seenDoorIds.has(portal.doorId)) return;
    seenDoorIds.add(portal.doorId);
    portals.push(portal);
  };

  for (const portal of configNavPortals ?? []) {
    addPortal(portal);
  }
  for (const portal of descriptor.navPortals ?? []) {
    addPortal(portal);
  }
  for (const dw of descriptor.doorways) {
    if (Math.hypot(dw.arrival.x - dw.walkTo.x, dw.arrival.z - dw.walkTo.z) <= 0.05) {
      continue;
    }
    addPortal({
      doorId: dw.id,
      fromRoomId: descriptor.id,
      toRoomId: dw.targetRoomId ?? descriptor.id,
      start: dw.walkTo,
      end: dw.arrival,
      traversal: dw.traversal ?? 'bidirectional',
      ...(dw.locked !== undefined ? { locked: dw.locked } : {}),
    });
  }
  return portals;
}

export async function resolveStageAsyncNavAndSpatial(params: {
  readonly sceneId: string;
  readonly navMeshResolver: ThreeTownStageFactoryConfig['navMeshResolver'];
  readonly spatialRoomResolver: ThreeTownStageFactoryConfig['spatialRoomResolver'];
  readonly isStale: () => boolean;
  readonly onAssetError: (detail: string) => void;
}): Promise<{
  readonly stale: boolean;
  readonly navMesh: NavMesh | string | null;
  readonly spatialRoom: SpatialRoom | null;
}> {
  const { sceneId, navMeshResolver, spatialRoomResolver, isStale, onAssetError } = params;
  let navMesh: NavMesh | string | null = null;
  if (navMeshResolver) {
    try {
      navMesh = await navMeshResolver(sceneId);
    } catch (error: unknown) {
      if (isStale()) return { stale: true, navMesh: null, spatialRoom: null };
      const message = error instanceof Error ? error.message : String(error);
      onAssetError(`Failed to resolve navMesh for "${sceneId}": ${message}`);
      navMesh = null;
    }
    if (isStale()) return { stale: true, navMesh: null, spatialRoom: null };
  }

  let spatialRoom: SpatialRoom | null = null;
  if (spatialRoomResolver) {
    try {
      spatialRoom = await spatialRoomResolver(sceneId);
    } catch (error: unknown) {
      if (isStale()) return { stale: true, navMesh: null, spatialRoom: null };
      const message = error instanceof Error ? error.message : String(error);
      onAssetError(`Failed to resolve spatialRoom for "${sceneId}": ${message}`);
      spatialRoom = null;
    }
    if (isStale()) return { stale: true, navMesh: null, spatialRoom: null };
  }

  return { stale: false, navMesh, spatialRoom };
}

export function configureStageNavAndSpatialIndex(
  descriptor: StageSceneDescriptor,
  resolvedNavMesh: NavMesh | string | null | undefined,
  resolvedSpatialRoom: SpatialRoom | null | undefined,
  lockedDoorIds: Set<string>,
  spatialIndex: FloorPartitionedSpatialIndex,
  configNavPortals?: readonly StageNavPortal[],
  onAssetError?: (detail: string) => void,
): RoomNavController {
  const portals = collectSceneNavPortals(descriptor, configNavPortals);
  for (const dw of descriptor.doorways) {
    if (dw.locked) {
      lockedDoorIds.add(dw.id);
    }
  }
  for (const portal of portals) {
    if (portal.locked) {
      lockedDoorIds.add(portal.doorId);
    }
  }

  // The published front mesh predates the moving leaves and column plinths.
  const porch = resolveFamilyHouseRoomKey(descriptor.id) === 'front';
  const baked = porch ? null : resolvedNavMesh ?? descriptor.navMesh;
  let navController: RoomNavController;
  if (baked) {
    try {
      navController = RoomNavController.fromBakedNavMesh(baked, portals, lockedDoorIds);
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      onAssetError?.(`Failed to parse baked navMesh for "${descriptor.id}": ${message}`);
      navController = RoomNavController.fromDescriptor(
        descriptor.walkBounds,
        descriptor.obstacles,
        portals,
        lockedDoorIds,
      );
    }
  } else {
    navController = RoomNavController.fromDescriptor(
      descriptor.walkBounds,
      porch ? [...descriptor.obstacles, ...PORCH_CLEARANCE] : descriptor.obstacles,
      portals,
      lockedDoorIds,
    );
  }

  spatialIndex.clear();
  const floorOpt =
    descriptor.floorIndex !== undefined ? { floor: descriptor.floorIndex } : {};
  const spatialRoom = resolvedSpatialRoom ?? descriptor.spatialRoom;
  if (spatialRoom) {
    try {
      spatialIndex.populateFromSpatialRoom(spatialRoom, {
        ...floorOpt,
        lockedDoorIds,
      });
      if (descriptor.cameraZones && descriptor.cameraZones.length > 0) {
        spatialIndex.populateFromDescriptor(
          { ...descriptor, doorways: [], npcs: [] },
          { ...floorOpt, lockedDoorIds },
        );
      }
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      onAssetError?.(`Failed to populate spatialRoom for "${descriptor.id}": ${message}`);
      spatialIndex.clear();
      spatialIndex.populateFromDescriptor(descriptor, {
        ...floorOpt,
        lockedDoorIds,
      });
    }
  } else {
    spatialIndex.populateFromDescriptor(descriptor, {
      ...floorOpt,
      lockedDoorIds,
    });
  }

  return navController;
}

export function advanceActorWalkOnNavMesh(
  actor: ActorState,
  navController: RoomNavController | null,
  getFloorY: (x: number, z: number) => number,
  simDt: number,
  onFootstep?: () => void,
): { readonly isWalking: boolean; readonly rejectedWalks: readonly string[] } {
  if (actor.walkQueue.length === 0) {
    return { isWalking: false, rejectedWalks: [] };
  }

  const rejectMidWalk = (): {
    readonly isWalking: false;
    readonly rejectedWalks: readonly string[];
  } => {
    const reqId = cancelActorWalk(actor);
    actor.poseKind = 'idle';
    resetCharacterToIdle(actor.rig);
    return {
      isWalking: false,
      rejectedWalks: reqId !== null ? [reqId] : [],
    };
  };

  const tryAdvanceWaypoint = (poppedWp: NavWaypoint | undefined): boolean => {
    if (poppedWp?.isOffMesh) {
      if (poppedWp.doorId !== null && navController?.isDoorLocked(poppedWp.doorId)) {
        return false;
      }
      actor.navOffMeshCrossing = { doorId: poppedWp.doorId };
      return true;
    }
    actor.navOffMeshCrossing = null;
    return true;
  };

  let rem = Math.min(0.25, simDt);
  let isWalking = false;

  while (rem > 1e-5 && actor.walkQueue.length > 0) {
    const subDt = Math.min(0.05, rem);
    rem -= subDt;
    const nextPt = actor.walkQueue[0];
    if (!nextPt) break;

    const dx = nextPt.x - actor.position.x;
    const dz = nextPt.z - actor.position.z;
    const dist = Math.hypot(dx, dz);
    const stepDist = 2.65 * subDt;
    const reachedTarget = dist <= stepDist + 0.03;

    const desiredPos: StageVec3 = reachedTarget
      ? nextPt
      : {
          x: actor.position.x + (dx / Math.max(1e-6, dist)) * stepDist,
          y: actor.position.y,
          z: actor.position.z + (dz / Math.max(1e-6, dist)) * stepDist,
        };

    if (navController && actor.navOffMeshCrossing === null) {
      const move = navController.moveAlongSurface(actor.navNodeRef, actor.position, desiredPos);
      if (move.success) {
        const movedDist = Math.hypot(
          move.position.x - actor.position.x,
          move.position.z - actor.position.z,
        );
        actor.navNodeRef = move.nodeRef;
        actor.position = {
          x: move.position.x,
          y: getFloorY(move.position.x, move.position.z),
          z: move.position.z,
        };
        const remainingToNext = Math.hypot(nextPt.x - actor.position.x, nextPt.z - actor.position.z);
        if (reachedTarget || remainingToNext <= 0.03) {
          actor.walkQueue.shift();
          const poppedWp = actor.navWaypoints.shift();
          if (!tryAdvanceWaypoint(poppedWp)) {
            return rejectMidWalk();
          }
        } else if (move.clipped && movedDist < 1e-4) {
          actor.walkQueue.shift();
          const poppedWp = actor.navWaypoints.shift();
          if (!tryAdvanceWaypoint(poppedWp)) {
            return rejectMidWalk();
          }
        }
      } else {
        actor.walkQueue.shift();
        const poppedWp = actor.navWaypoints.shift();
        if (!tryAdvanceWaypoint(poppedWp)) {
          return rejectMidWalk();
        }
      }
    } else {
      actor.position = {
        x: desiredPos.x,
        y: getFloorY(desiredPos.x, desiredPos.z),
        z: desiredPos.z,
      };
      if (reachedTarget) {
        actor.walkQueue.shift();
        const poppedWp = actor.navWaypoints.shift();
        if (!tryAdvanceWaypoint(poppedWp)) {
          return rejectMidWalk();
        }
        if (navController && actor.navOffMeshCrossing === null) {
          actor.navNodeRef = navController.findNearestWalkable(actor.position, 0.5)?.nodeRef ?? null;
        }
      }
    }

    if (dist > 1e-4) {
      const desiredYaw = Math.atan2(dx, dz);
      actor.yaw += shortestAngleDiff(actor.yaw, desiredYaw) * Math.min(1, subDt * 14);
    }

    isWalking = true;
    actor.footstepTimer += subDt;
    if (actor.footstepTimer >= 0.34) {
      actor.footstepTimer -= 0.34;
      onFootstep?.();
    }
  }

  return { isWalking, rejectedWalks: [] };
}

export function evaluateStageSpatialTriggers(
  descriptor: StageSceneDescriptor | null,
  actors: ReadonlyMap<string, ActorState>,
  spatialIndex: FloorPartitionedSpatialIndex,
  cameraController: TownCameraController,
  reducedMotion: boolean,
  onSpatialTrigger?: (event: StageSpatialTriggerEvent) => void,
): boolean {
  if (!descriptor) return false;
  const descriptorFloor = descriptor.floorIndex;
  for (const actor of actors.values()) {
    if (actor.kind === 'npc') {
      const floor = descriptorFloor ?? resolveFloorIndex(actor.position.y);
      spatialIndex.updateNpcPosition(actor.id, actor.position, undefined, floor);
    }
  }

  const player = Array.from(actors.values()).find((a) => a.kind === 'player');
  if (!player) return false;
  const playerFloor = descriptorFloor ?? resolveFloorIndex(player.position.y);
  const { active, events } = spatialIndex.evaluateActorTriggers(
    player.id,
    player.position,
    playerFloor,
  );
  for (const event of events) {
    onSpatialTrigger?.(event);
  }

  for (const entry of active) {
    if (entry.kind === 'cameraZone' && entry.cornerHint) {
      if (!cameraController.getState().cornerPinnedByUser) {
        cameraController.setCorner(entry.cornerHint, false, reducedMotion);
      }
      return true;
    }
  }
  return false;
}

export function syncStageLockedDoorIds(
  ids: Iterable<string>,
  lockedDoorIds: Set<string>,
  navController: RoomNavController | null,
  spatialIndex: FloorPartitionedSpatialIndex,
): void {
  lockedDoorIds.clear();
  for (const id of ids) {
    lockedDoorIds.add(id);
  }
  navController?.setLockedDoorIds(lockedDoorIds);
  spatialIndex.setLockedDoorIds(lockedDoorIds);
}

export function auditStageSceneLayout(descriptor: StageSceneDescriptor): StageLayoutAuditResult {
  const walkTargets: { readonly id: string; readonly walkTo: StageVec3 }[] = [];
  for (const dw of descriptor.doorways) {
    walkTargets.push({ id: dw.id, walkTo: dw.walkTo });
  }
  for (const prop of descriptor.props) {
    if (prop.walkTo) {
      walkTargets.push({ id: prop.id, walkTo: prop.walkTo });
    }
  }
  return auditRoomLayout(
    descriptor.id,
    descriptor.spawn,
    descriptor.walkBounds,
    descriptor.obstacles,
    walkTargets,
  );
}

export function applyStageLighting(
  scene: THREE.Scene,
  descriptor: StageSceneDescriptor,
  timeBlock: TownStageSnapshot['timeBlock'],
  hemiLight: THREE.HemisphereLight | null,
  keyLight: THREE.DirectionalLight | null,
  fillLight: THREE.DirectionalLight | null,
  prevBackdropRegistry: DisposableRegistry | null,
): DisposableRegistry {
  const familyHouseKey = resolveFamilyHouseRoomKey(descriptor.id);
  const fhLighting = familyHouseKey
    ? resolveFamilyHouseLighting(familyHouseKey, timeBlock)
    : null;
  const lighting = fhLighting ?? resolveAtmosphereLighting(descriptor.shell.atmosphere, timeBlock);
  if (hemiLight) {
    hemiLight.color.copy(lighting.hemiSky);
    hemiLight.groundColor.copy(lighting.hemiGround);
    hemiLight.intensity = lighting.hemiIntensity;
  }
  if (keyLight) {
    keyLight.color.copy(lighting.keyColor);
    keyLight.intensity = lighting.keyIntensity;
    keyLight.position.set(lighting.keyPosition.x, lighting.keyPosition.y, lighting.keyPosition.z);
    keyLight.target.position.set(lighting.keyTarget.x, lighting.keyTarget.y, lighting.keyTarget.z);
    keyLight.target.updateMatrixWorld(true);
    if (keyLight.castShadow) {
      const halfExtent = fhLighting?.shadowHalfExtent ?? 8.5;
      keyLight.shadow.camera.left = -halfExtent;
      keyLight.shadow.camera.right = halfExtent;
      keyLight.shadow.camera.top = halfExtent;
      keyLight.shadow.camera.bottom = -halfExtent;
      keyLight.shadow.camera.near = 0.5;
      keyLight.shadow.camera.far = 36;
      keyLight.shadow.bias = -0.0005;
      keyLight.shadow.normalBias = 0.02;
      keyLight.shadow.camera.updateProjectionMatrix();
    }
  }
  if (fillLight) {
    fillLight.color.copy(lighting.fillColor);
    fillLight.intensity = lighting.fillIntensity;
    fillLight.position.set(lighting.fillPosition.x, lighting.fillPosition.y, lighting.fillPosition.z);
  }
  prevBackdropRegistry?.disposeAll();
  const bgReg = new DisposableRegistry();
  const tex = createBackdropTexture(
    lighting.backdropTop,
    lighting.backdropBottom,
    bgReg,
    lighting.isExterior,
  );
  scene.background = tex ?? lighting.backdropTop.clone();
  scene.fog = lighting.isExterior ? new THREE.Fog(lighting.fogColor, 20, 52) : null;
  return bgReg;
}

export function releaseStageLostContextGpuResources(params: {
  readonly scene: THREE.Scene | null;
  readonly backdropRegistry: DisposableRegistry | null;
  readonly roomRegistry: DisposableRegistry | null;
  readonly actors: ReadonlyMap<string, ActorState>;
  readonly dynamicItems: ReadonlyMap<string, DynamicItemEntry>;
  readonly glbLoader: GlbAssetLoader;
}): void {
  const visited = new Set<object>();
  const { scene, backdropRegistry, roomRegistry, actors, dynamicItems, glbLoader } = params;
  if (scene && scene.background instanceof THREE.Texture) {
    visited.add(scene.background);
    scene.background.dispose();
    scene.background = null;
  }
  backdropRegistry?.disposeAll();
  if (
    scene &&
    scene.environment instanceof THREE.Texture &&
    !visited.has(scene.environment)
  ) {
    visited.add(scene.environment);
    scene.environment.dispose();
  }
  if (scene) {
    releaseObjectTreeGpuResources(scene, visited);
  }
  roomRegistry?.releaseGpuResources(visited);
  for (const actor of actors.values()) {
    actor.registry.releaseGpuResources(visited);
  }
  for (const item of dynamicItems.values()) {
    item.registry.releaseGpuResources(visited);
  }
  glbLoader.releaseGpuResources(visited);
}

export function rejectAllActorWalks(
  actors: ReadonlyMap<string, ActorState>,
  reason: 'unreachable' | 'disposed',
  onReject: (requestId: string, reason: 'unreachable' | 'disposed') => void,
): void {
  for (const actor of actors.values()) {
    const id = cancelActorWalk(actor);
    if (id !== null) {
      onReject(id, reason);
    }
  }
}

export function executeActorWalkCommand(params: {
  readonly requestId: string;
  readonly actor: ActorState;
  readonly to: TownPoint;
  readonly fromFloorTap: boolean;
  readonly descriptor: StageSceneDescriptor;
  readonly builtScene: BuiltScene;
  readonly navController: RoomNavController;
  readonly reducedMotion: boolean;
  readonly onReject: (requestId: string, reason: 'unreachable') => void;
}): { readonly outcome: 'queued' | 'completed_reduced' | 'rejected'; readonly goalWorld?: StageVec3 } {
  const { requestId, actor, to, descriptor, builtScene, navController, reducedMotion, onReject } =
    params;
  const requested = layoutPointToWorldUnclamped(descriptor.floorSpace, to);
  // A floor tap can land inside furniture. Direct commands targeting the
  // interior of a solid prop are still invalid.
  const insideSolid = !params.fromFloorTap && descriptor.obstacles.some(
    (ob) =>
      !ob.surfaceGroup &&
      requested.x > ob.minX + AVATAR_RADIUS &&
      requested.x < ob.maxX - AVATAR_RADIUS &&
      requested.z > ob.minZ + AVATAR_RADIUS &&
      requested.z < ob.maxZ - AVATAR_RADIUS,
  );
  const goalXZ = navController.snapWalkGoal(
    { ...requested, y: builtScene.getFloorY(requested.x, requested.z) },
    descriptor.walkBounds,
  );
  if (!goalXZ || insideSolid || (actor.kind === 'npc' && builtScene.setShuttersOpen && inWindowAlcove(actor.position))) {
    onReject(requestId, 'unreachable');
    return { outcome: 'rejected' };
  }
  const goalWorld: StageVec3 = {
    x: goalXZ.x,
    y: builtScene.getFloorY(goalXZ.x, goalXZ.z),
    z: goalXZ.z,
  };

  let start: StageVec3 = { ...actor.position };
  if (!navController.isPointWalkable(start, NAV_POINT_TOLERANCE)) {
    const nudged = navController.findNearestWalkable(start, 0.35);
    if (!nudged) {
      onReject(requestId, 'unreachable');
      return { outcome: 'rejected' };
    }
    start = {
      x: nudged.position.x,
      y: builtScene.getFloorY(nudged.position.x, nudged.position.z),
      z: nudged.position.z,
    };
  }

  const path = navController.findPath(start, goalWorld);
  if (!path.reachable || path.points.length === 0) {
    onReject(requestId, 'unreachable');
    return { outcome: 'rejected' };
  }

  const prevId = cancelActorWalk(actor);
  if (goalXZ.x !== requested.x || goalXZ.z !== requested.z) {
    actor.snappedWalkRequest = to;
  }
  if (prevId !== null) {
    onReject(prevId, 'unreachable');
  }

  if (reducedMotion) {
    const dx = goalWorld.x - actor.position.x;
    const dz = goalWorld.z - actor.position.z;
    if (Math.hypot(dx, dz) > 0.02) {
      actor.yaw = Math.atan2(dx, dz);
    }
    actor.position = goalWorld;
    actor.navNodeRef = null;
    actor.navWaypoints = [];
    actor.navOffMeshCrossing = null;
    actor.rig.root.position.set(goalWorld.x, goalWorld.y, goalWorld.z);
    actor.rig.root.rotation.y = actor.yaw;
    resetCharacterToIdle(actor.rig);
    return { outcome: 'completed_reduced', goalWorld };
  }

  actor.walkQueue = [...path.points];
  actor.navWaypoints = [...path.waypoints];
  actor.navOffMeshCrossing = null;
  actor.navNodeRef = navController.findNearestWalkable(start, 0.35)?.nodeRef ?? null;
  actor.activeWalkRequestId = requestId;
  actor.footstepTimer = 0.2;
  return { outcome: 'queued', goalWorld };
}

export function clearStageSceneObjects(params: {
  readonly scene: THREE.Scene | null;
  readonly builtScene: BuiltScene | null;
  readonly roomRegistry: DisposableRegistry | null;
  readonly actors: Map<string, ActorState>;
  readonly dynamicItems: Map<string, DynamicItemEntry>;
  readonly spatialIndex: FloorPartitionedSpatialIndex;
  readonly beacon: GuideBeacon | null;
}): void {
  const { scene, builtScene, roomRegistry, actors, dynamicItems, spatialIndex, beacon } = params;
  disposeBuiltAnimals(builtScene);
  if (scene && builtScene) {
    scene.remove(builtScene.group);
  }
  spatialIndex.clear();
  roomRegistry?.disposeAll();
  for (const actor of actors.values()) {
    scene?.remove(actor.rig.root);
    actor.registry.disposeAll();
  }
  actors.clear();
  for (const item of dynamicItems.values()) {
    scene?.remove(item.group);
    item.registry.disposeAll();
  }
  dynamicItems.clear();
  beacon?.setTarget(null);
}

export function stepStageActorsSimulation(params: {
  readonly actors: ReadonlyMap<string, ActorState>;
  readonly builtScene: BuiltScene;
  readonly navController: RoomNavController | null;
  readonly simDt: number;
  readonly elapsedSec: number;
  readonly reduced: boolean;
  readonly onFootstep: () => void;
  readonly isActionControlled?: (actorId: string) => boolean;
}): {
  readonly completedWalks: readonly { readonly actor: ActorState; readonly requestId: string }[];
  readonly rejectedWalks: readonly string[];
} {
  const { actors, builtScene, navController, simDt, elapsedSec, reduced, onFootstep, isActionControlled } = params;
  const completedWalks: { actor: ActorState; requestId: string }[] = [];
  const rejectedWalks: string[] = [];

  for (const actor of actors.values()) {
    if (isActionControlled?.(actor.id)) {
      continue;
    }
    let isWalking = false;
    if (actor.walkQueue.length > 0 && !reduced) {
      const walkStep = advanceActorWalkOnNavMesh(
        actor,
        navController,
        (wx, wz) => builtScene.getFloorY(wx, wz),
        simDt,
        onFootstep,
      );
      isWalking = walkStep.isWalking;
      for (const reqId of walkStep.rejectedWalks) {
        rejectedWalks.push(reqId);
      }
      if (
        walkStep.rejectedWalks.length === 0 &&
        actor.walkQueue.length === 0 &&
        actor.activeWalkRequestId !== null
      ) {
        const reqId = actor.activeWalkRequestId;
        actor.activeWalkRequestId = null;
        isWalking = false;
        completedWalks.push({ actor, requestId: reqId });
      }
    }

    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    actor.rig.root.rotation.y = actor.yaw;

    updateCharacterAnimation(
      actor.rig,
      simDt,
      elapsedSec,
      isWalking ? 'walk' : !reduced && (actor.waveUntil ?? 0) > elapsedSec ? 'wave' : actor.poseKind,
      actor.phaseOffset,
      reduced,
    );
  }

  const cast = Array.from(actors.values());
  const player = cast.find((actor) => actor.kind === 'player');
  const speaker = cast.find((actor) => actor.rig.currentAnimation === 'talk');
  for (const actor of cast) {
    const anim = actor.rig.currentAnimation;
    if ((anim !== 'idle' && anim !== 'talk' && anim !== 'wave') || isActionControlled?.(actor.id)) {
      continue;
    }
    const near =
      speaker &&
      speaker !== actor &&
      Math.hypot(speaker.position.x - actor.position.x, speaker.position.z - actor.position.z) < 4.5;
    const target = near ? speaker : player;
    const pos = target?.position ?? actor.position;
    updateNpcHeadLook(actor.rig, new THREE.Vector3(pos.x, pos.y, pos.z), simDt, reduced);
  }

  return { completedWalks, rejectedWalks };
}

export function disposeStageVisualObjects(params: {
  readonly scene: THREE.Scene | null;
  readonly backdropRegistry: DisposableRegistry | null;
  readonly beacon: GuideBeacon | null;
  readonly pulseRing: TapPulseRing | null;
  readonly renderer: ThreeTownStageRendererAdapter | null;
}): void {
  const { scene, backdropRegistry, beacon, pulseRing, renderer } = params;
  backdropRegistry?.disposeAll();
  if (scene && beacon) {
    scene.remove(beacon.group);
  }
  beacon?.dispose();
  if (scene && pulseRing) {
    scene.remove(pulseRing.mesh);
  }
  pulseRing?.dispose();
  if (scene) {
    scene.fog = null;
    scene.background = null;
  }
  if (renderer) {
    renderer.forceContextLoss?.();
    renderer.dispose();
    renderer.domElement.remove();
  }
}
