import {
  townStagePixelRatio,
  type TownStageAnimation,
  type TownStageSnapshot,
  type TownStageQuality,
  type TownStageViewport,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GlbAssetLoader } from './glb-loader.ts';
import { DisposableRegistry } from './materials.ts';
import { layoutPointToWorld } from './raycast.ts';
import {
  buildFallbackCharacter,
  buildRiggedCharacter,
  type RiggedCharacter,
  updateCharacterAnimation,
} from './rigging.ts';
import type { BuiltScene } from './room-builder.ts';
import {
  type CharacterPoseDiagnostics,
  getUserData,
  MOBILE_STAGE_LIMITS,
  type StageRigDiagnostics,
  type StageSceneDescriptor,
  type StageVec3,
} from './types.ts';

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
  readonly rig: RiggedCharacter;
  readonly hitProxy: THREE.Mesh;
  readonly registry: DisposableRegistry;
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

export function reconcileActorsState(
  scene: THREE.Scene,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  actors: Map<string, ActorState>,
  glbLoader: GlbAssetLoader,
  elapsedSec: number,
  reducedMotion: boolean,
): void {
  const keepIds = new Set(snapshot.actors.map((a) => a.id));

  for (const [id, actor] of actors) {
    if (!keepIds.has(id)) {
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

    let actor = actors.get(view.id);
    if (!actor) {
      const reg = new DisposableRegistry();
      const bodyGltf = view.appearance ? glbLoader.get(view.appearance.bodyId) : null;
      const hairGltf = view.appearance ? glbLoader.get(view.appearance.hairId) : null;
      const rig = bodyGltf
        ? buildRiggedCharacter(
            bodyGltf,
            hairGltf,
            view.appearance?.hairId ?? 'hair_short_messy',
            null,
            reg,
          )
        : buildFallbackCharacter(view.appearance, reg);

      const hitGeo = reg.trackGeometry(new THREE.BoxGeometry(0.62, 1.56, 0.62));
      const hitMat = reg.trackMaterial(
        new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, depthWrite: false }),
      );
      const hitProxy = new THREE.Mesh(hitGeo, hitMat);
      hitProxy.position.set(0, 0.78, 0);
      hitProxy.visible = false;
      const ud = getUserData(hitProxy);
      ud['stageTarget'] = { kind: 'actor', id: view.id };
      ud['hitPriority'] = 4;
      ud['isHitProxy'] = true;
      rig.root.add(hitProxy);

      rig.root.position.set(worldPos.x, worldPos.y, worldPos.z);
      rig.root.rotation.y = yaw;
      scene.add(rig.root);

      actor = {
        id: view.id,
        kind: view.kind,
        rig,
        hitProxy,
        registry: reg,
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
        actor.rig.root.position.set(worldPos.x, worldPos.y, worldPos.z);
        actor.rig.root.rotation.y = yaw;
      }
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
}

export function reconcileItemsState(
  scene: THREE.Scene,
  builtScene: BuiltScene,
  descriptor: StageSceneDescriptor,
  snapshot: TownStageSnapshot,
  dynamicItems: Map<string, DynamicItemEntry>,
): { readonly guidedPos: StageVec3 | null; readonly guidedFloorY: number } {
  const seenDynamic = new Set<string>();
  let guidedPos: StageVec3 | null = null;
  let guidedFloorY = 0.03;

  for (const itemView of snapshot.items) {
    const prop = builtScene.propsById.get(itemView.id);
    if (prop) {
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

      if (itemView.state === 'highlighted' && !isHidden) {
        guidedPos = {
          x: prop.beaconPos.x + prop.group.position.x,
          y: prop.beaconPos.y + prop.group.position.y,
          z: prop.beaconPos.z + prop.group.position.z,
        };
        guidedFloorY = prop.floorY + 0.03;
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
      hitProxy.visible = false;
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
  for (const dwView of snapshot.doorways) {
    const built = builtScene.doorwaysById.get(dwView.id);
    if (!built) continue;
    built.open = dwView.open;
    built.highlighted = dwView.highlighted;
    built.panelPivot.rotation.y = dwView.open ? -Math.PI * 0.42 : 0;
    if (built.highlightMaterial) {
      built.highlightMaterial.emissiveIntensity = dwView.highlighted ? 0.45 : 0;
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
