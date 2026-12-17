import {
  townStagePixelRatio,
  type TownStageAnimation,
  type TownStageQuality,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GlbAssetLoader } from './glb-loader.ts';
import { DisposableRegistry } from './materials.ts';
import { resolveHairColor } from './palette.ts';
import { layoutPointToWorld } from './raycast.ts';
import {
  buildFallbackCharacter,
  buildRiggedCharacter,
  resetCharacterToIdle,
  type RiggedCharacter,
  updateCharacterAnimation,
} from './rigging.ts';
import type { BuiltScene } from './room-builder.ts';
import {
  type CharacterPoseDiagnostics,
  getUserData,
  HITBOX_LAYER,
  MOBILE_STAGE_LIMITS,
  type StageRigDiagnostics,
  type StageSceneDescriptor,
  type StageVec3,
  type ThreeTownStageRendererAdapter,
} from './types.ts';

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
  walkQueue: StageVec3[];
  activeWalkRequestId: string | null;
  footstepTimer: number;
  readonly phaseOffset: number;
}

export interface DynamicItemEntry {
  readonly id: string;
  readonly group: THREE.Group;
  readonly hitProxy: THREE.Mesh;
  readonly registry: DisposableRegistry;
  position: StageVec3;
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
  if (view.kind === 'player' && view.appearance) {
    return {
      bodyModelId: view.appearance.bodyId,
      hairModelId: view.appearance.hairId,
      hairColorId: view.appearance.hairColorId,
    };
  }
  if (view.kind === 'npc') {
    const anchor = descriptor.npcs.find((n) => n.npcId === view.id || n.id === view.id);
    if (anchor) {
      return {
        bodyModelId: anchor.bodyModelId,
        hairModelId: anchor.hairModelId,
        hairColorId: anchor.hairTokenId,
      };
    }
  }
  if (view.appearance) {
    return {
      bodyModelId: view.appearance.bodyId,
      hairModelId: view.appearance.hairId,
      hairColorId: view.appearance.hairColorId,
    };
  }
  return { bodyModelId: null, hairModelId: null, hairColorId: null };
}

function buildActorVisual(
  view: TownStageSnapshot['actors'][number],
  modelSpec: ResolvedActorModelSpec,
  bodyGltf: ReturnType<GlbAssetLoader['get']>,
  hairGltf: ReturnType<GlbAssetLoader['get']>,
  reg: DisposableRegistry,
): { readonly rig: RiggedCharacter; readonly hitProxy: THREE.Mesh } {
  const rig = bodyGltf
    ? buildRiggedCharacter(
        bodyGltf,
        hairGltf,
        modelSpec.hairModelId ?? 'hair_short_messy',
        modelSpec.hairColorId ? resolveHairColor(modelSpec.hairColorId) : null,
        reg,
      )
    : buildFallbackCharacter(view.appearance, reg);

  const hitGeo = reg.trackGeometry(new THREE.BoxGeometry(0.62, 1.56, 0.62));
  const hitMat = reg.trackMaterial(
    new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false }),
  );
  const hitProxy = new THREE.Mesh(hitGeo, hitMat);
  hitProxy.position.set(0, 0.78, 0);
  hitProxy.visible = true;
  hitProxy.layers.set(HITBOX_LAYER);
  const ud = getUserData(hitProxy);
  ud['stageTarget'] = { kind: 'actor', id: view.id };
  ud['hitPriority'] = 4;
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
): { readonly missingAssetIds: readonly string[] } {
  const keepIds = new Set(snapshot.actors.map((a) => a.id));
  const missingAssets = new Set<string>();

  for (const [id, actor] of actors) {
    if (!keepIds.has(id)) {
      if (actor.activeWalkRequestId !== null) {
        const reqId = actor.activeWalkRequestId;
        actor.activeWalkRequestId = null;
        actor.walkQueue = [];
        onRejectWalk(reqId, 'unreachable');
      }
      scene.remove(actor.rig.root);
      actor.registry.disposeAll();
      actors.delete(id);
    }
  }

  for (let idx = 0; idx < snapshot.actors.length; idx += 1) {
    const view = snapshot.actors[idx];
    if (!view) continue;
    const worldXZ = layoutPointToWorld(descriptor.floorSpace, view.position, 0);
    const worldPos: StageVec3 = {
      x: worldXZ.x,
      y: builtScene.getFloorY(worldXZ.x, worldXZ.z),
      z: worldXZ.z,
    };
    const yaw = headingToWorldYaw(view.heading);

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
    const nextSignature = bodyGltf
      ? `glb:${modelSpec.bodyModelId ?? ''}:${hairGltf ? (modelSpec.hairModelId ?? '') : 'nohair'}:${hairColorKey}`
      : `fallback:${
          view.appearance
            ? `${view.appearance.sex}:${view.appearance.bodyId}:${view.appearance.skinToneId}:${view.appearance.hairId}:${view.appearance.hairColorId}:${view.appearance.primaryColorId}:${view.appearance.accentColorId}`
            : `${modelSpec.bodyModelId ?? 'npc'}:${modelSpec.hairModelId ?? 'none'}:${hairColorKey}`
        }`;

    let actor = actors.get(view.id);
    if (!actor) {
      const reg = new DisposableRegistry();
      const { rig, hitProxy } = buildActorVisual(view, modelSpec, bodyGltf, hairGltf, reg);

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
        walkQueue: [],
        activeWalkRequestId: null,
        footstepTimer: 0,
        phaseOffset: idx * 0.75,
      };
      actors.set(view.id, actor);
    } else {
      if (actor.activeWalkRequestId === null) {
        actor.position = worldPos;
        actor.yaw = yaw;
      }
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
        );
        actor.rig = nextRig;
        actor.hitProxy = nextHitProxy;
        actor.registry = nextReg;
        actor.rigSignature = nextSignature;
        scene.add(nextRig.root);
      }
      actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
      actor.rig.root.rotation.y = actor.yaw;
      actor.poseKind = view.animation;
    }

    updateCharacterAnimation(
      actor.rig,
      0.016,
      elapsedSec,
      actor.activeWalkRequestId ? 'walk' : actor.poseKind,
      actor.phaseOffset,
      reducedMotion,
    );
  }

  return { missingAssetIds: Array.from(missingAssets) };
}

export function reconcileItemsState(
  scene: THREE.Scene,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  dynamicItems: Map<string, DynamicItemEntry>,
): { readonly guidedPos: StageVec3 | null; readonly guidedFloorY: number } {
  const seenDynamic = new Set<string>();
  const seenProps = new Set<BuiltScene['props'][number]>();
  let guidedPos: StageVec3 | null = null;
  let guidedFloorY = 0.03;

  for (const itemView of snapshot.items) {
    const prop = builtScene.propsById.get(itemView.id);
    if (prop) {
      seenProps.add(prop);
      getUserData(prop.hitProxy)['stageTarget'] = { kind: 'item', id: itemView.id };
      prop.resolvedTargetId = itemView.id;

      const isHidden = itemView.state === 'hidden';
      prop.group.visible = !isHidden;
      getUserData(prop.hitProxy)['hitDisabled'] = isHidden || !prop.spec.interactive;

      if (itemView.position !== null) {
        const worldXZ = layoutPointToWorld(descriptor.floorSpace, itemView.position, 0);
        const dy = builtScene.getFloorY(worldXZ.x, worldXZ.z) - prop.floorY;
        prop.group.position.set(
          worldXZ.x - prop.spec.position.x,
          dy,
          worldXZ.z - prop.spec.position.z,
        );
      } else {
        prop.group.position.set(0, 0, 0);
      }
      prop.animal?.syncBaseOrigin();

      if (itemView.state === 'highlighted' && !isHidden) {
        const animalOffset = prop.animal?.getLocalOffset() ?? { x: 0, y: 0, z: 0 };
        guidedPos = {
          x: prop.beaconPos.x + prop.group.position.x + animalOffset.x,
          y: prop.beaconPos.y + prop.group.position.y + animalOffset.y,
          z: prop.beaconPos.z + prop.group.position.z + animalOffset.z,
        };
        guidedFloorY = (prop.animal?.getCurrentFloorY() ?? prop.floorY) + 0.03;
      }
      continue;
    }

    if (itemView.position === null) continue;
    seenDynamic.add(itemView.id);
    const worldXZ = layoutPointToWorld(descriptor.floorSpace, itemView.position, 0);
    const floorY = builtScene.getFloorY(worldXZ.x, worldXZ.z);
    const worldPos: StageVec3 = { x: worldXZ.x, y: floorY, z: worldXZ.z };

    let dyn = dynamicItems.get(itemView.id);
    if (!dyn) {
      const reg = new DisposableRegistry();
      const group = new THREE.Group();
      const box = new THREE.Mesh(
        reg.trackGeometry(new THREE.BoxGeometry(0.45, 0.45, 0.45)),
        reg.trackMaterial(new THREE.MeshStandardMaterial({ roughness: 0.7 })),
      );
      box.position.set(0, 0.225, 0);
      getUserData(box)['hitDisabled'] = true;
      group.add(box);

      const hitProxy = new THREE.Mesh(
        reg.trackGeometry(new THREE.BoxGeometry(0.55, 0.6, 0.55)),
        reg.trackMaterial(
          new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false }),
        ),
      );
      hitProxy.position.set(0, 0.3, 0);
      hitProxy.visible = true;
      hitProxy.layers.set(HITBOX_LAYER);
      getUserData(hitProxy)['stageTarget'] = { kind: 'item', id: itemView.id };
      getUserData(hitProxy)['hitPriority'] = 3;
      getUserData(hitProxy)['isHitProxy'] = true;
      group.add(hitProxy);

      scene.add(group);
      dyn = { id: itemView.id, group, hitProxy, registry: reg, position: worldPos };
      dynamicItems.set(itemView.id, dyn);
    }

    dyn.position = worldPos;
    dyn.group.position.set(worldPos.x, worldPos.y, worldPos.z);
    const isHidden = itemView.state === 'hidden';
    dyn.group.visible = !isHidden;
    getUserData(dyn.hitProxy)['hitDisabled'] = isHidden;

    if (itemView.state === 'highlighted' && !isHidden) {
      guidedPos = { x: worldPos.x, y: worldPos.y + 0.85, z: worldPos.z };
      guidedFloorY = floorY + 0.03;
    }
  }

  for (const prop of builtScene.props) {
    if (!seenProps.has(prop)) {
      const defaultId = prop.spec.itemId ?? prop.spec.touchAreaId ?? prop.spec.id;
      prop.group.visible = true;
      prop.group.position.set(0, 0, 0);
      prop.animal?.syncBaseOrigin();
      prop.resolvedTargetId = defaultId;
      getUserData(prop.hitProxy)['stageTarget'] = { kind: 'item', id: defaultId };
      getUserData(prop.hitProxy)['hitDisabled'] = !prop.spec.interactive;
    }
  }

  for (const [id, dyn] of dynamicItems) {
    if (!seenDynamic.has(id)) {
      scene.remove(dyn.group);
      dyn.registry.disposeAll();
      dynamicItems.delete(id);
    }
  }

  return { guidedPos, guidedFloorY };
}

export function reconcileDoorwaysState(
  builtScene: BuiltScene,
  snapshot: TownStageSnapshot,
): void {
  const seenDoorways = new Set<string>();
  for (const dwView of snapshot.doorways) {
    const built = builtScene.doorwaysById.get(dwView.id);
    if (!built) continue;
    seenDoorways.add(built.spec.id);
    built.open = dwView.open;
    built.highlighted = dwView.highlighted;
    built.panelPivot.rotation.y =
      !built.isLowProfileThreshold && dwView.open ? -Math.PI * 0.42 : 0;
    if (built.highlightMaterial) {
      built.highlightMaterial.emissiveIntensity = dwView.highlighted ? 0.45 : 0;
    }
  }

  for (const built of builtScene.doorways) {
    if (!seenDoorways.has(built.spec.id)) {
      built.open = false;
      built.highlighted = false;
      built.panelPivot.rotation.y = 0;
      if (built.highlightMaterial) {
        built.highlightMaterial.emissiveIntensity = 0;
      }
    }
  }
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
): string[] {
  const ids = new Set<string>();
  for (const prop of descriptor.props) {
    if (prop.modelId) ids.add(prop.modelId);
  }
  for (const npc of descriptor.npcs) {
    ids.add(npc.bodyModelId);
    if (npc.hairModelId) ids.add(npc.hairModelId);
  }
  for (const actor of snapshot.actors) {
    if (actor.appearance) {
      ids.add(actor.appearance.bodyId);
      ids.add(actor.appearance.hairId);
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
  const prop = builtScene.propsById.get(target.id);
  if (prop) {
    const animalOffset = prop.animal?.getLocalOffset() ?? { x: 0, y: 0, z: 0 };
    return {
      x: prop.spec.faceTarget.x + prop.group.position.x + animalOffset.x,
      y: prop.spec.faceTarget.y + prop.group.position.y + animalOffset.y,
      z: prop.spec.faceTarget.z + prop.group.position.z + animalOffset.z,
    };
  }
  const dyn = dynamicItems.get(target.id);
  return dyn ? { ...dyn.position } : null;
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
