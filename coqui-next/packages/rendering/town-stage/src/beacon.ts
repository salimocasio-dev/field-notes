import type { TownStageTarget, TownStageViewport } from '@coqui/contracts';
import * as THREE from 'three';
import { disposeGeometryBoundsTree, prepareMeshForBvh } from './bvh-raycast.ts';
import { resolveBeaconColors } from './palette.ts';
import { canvasPoint, worldPointToLayout } from './raycast.ts';
import type { RiggedCharacter } from './rigging.ts';
import { getUserData, HITBOX_LAYER, type StageFloorSpaceMapping, type StageVec3 } from './types.ts';

/**
 * Glowing golden diamond chevron + pulsing concentric ground halo highlighting
 * the active guided item, actor or doorway, derived strictly from Noche palette tokens.
 */
export class GuideBeacon {
  readonly group = new THREE.Group();
  private readonly diamond: THREE.Mesh;
  private readonly hitProxy: THREE.Mesh;
  private readonly innerHalo: THREE.Mesh;
  private readonly outerHalo: THREE.Mesh;
  private readonly diamondMat: THREE.MeshStandardMaterial;
  private readonly innerHaloMat: THREE.MeshBasicMaterial;
  private readonly outerHaloMat: THREE.MeshBasicMaterial;
  private readonly baseAnchor = new THREE.Vector3();
  private actor: RiggedCharacter | null = null;
  private floorY = 0.03;
  private elapsedSec = 0;
  private target: Exclude<TownStageTarget, { kind: 'point' }> | null = null;
  private pressed = false;

  constructor() {
    this.group.visible = false;
    const visuals = new THREE.Group();
    getUserData(visuals)['hitDisabled'] = true;
    this.group.add(visuals);
    const colors = resolveBeaconColors();

    const diamondGeo = new THREE.OctahedronGeometry(0.17, 0);
    diamondGeo.scale(0.82, 1.32, 0.82);
    this.diamondMat = new THREE.MeshStandardMaterial({
      color: colors.diamond,
      emissive: colors.diamondEmissive,
      emissiveIntensity: 0.9,
      roughness: 0.25,
      metalness: 0.35,
      // Guides are overlays. A roof or the NPC at a window can cover the anchor.
      transparent: true,
      depthTest: false,
      depthWrite: false,
    });
    this.diamond = new THREE.Mesh(diamondGeo, this.diamondMat);
    this.diamond.renderOrder = 10;
    getUserData(this.diamond)['hitDisabled'] = true;
    visuals.add(this.diamond);

    // Keep the visible mesh and rings out of the prop geometry. A dedicated
    // pick layer covers the diamond tips and follows the same bob.
    this.hitProxy = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.5, 0.42), this.diamondMat);
    this.hitProxy.layers.set(HITBOX_LAYER);
    prepareMeshForBvh(this.hitProxy);
    getUserData(this.hitProxy)['isHitProxy'] = true;
    getUserData(this.hitProxy)['isGuide'] = true;
    this.group.add(this.hitProxy);

    const innerGeo = new THREE.RingGeometry(0.28, 0.4, 24);
    innerGeo.rotateX(-Math.PI / 2);
    this.innerHaloMat = new THREE.MeshBasicMaterial({
      color: colors.innerHalo,
      transparent: true,
      opacity: 0.62,
      side: THREE.DoubleSide,
      depthWrite: false,
    });
    this.innerHalo = new THREE.Mesh(innerGeo, this.innerHaloMat);
    getUserData(this.innerHalo)['hitDisabled'] = true;
    visuals.add(this.innerHalo);

    const outerGeo = new THREE.RingGeometry(0.46, 0.56, 24);
    outerGeo.rotateX(-Math.PI / 2);
    this.outerHaloMat = new THREE.MeshBasicMaterial({
      color: colors.outerHalo,
      transparent: true,
      opacity: 0.35,
      side: THREE.DoubleSide,
      depthWrite: false,
    });
    this.outerHalo = new THREE.Mesh(outerGeo, this.outerHaloMat);
    getUserData(this.outerHalo)['hitDisabled'] = true;
    visuals.add(this.outerHalo);
  }

  setTarget(
    pos: StageVec3 | null,
    floorY = 0.03,
    reducedMotion = false,
    target?: Exclude<TownStageTarget, { kind: 'point' }> | string,
    actor: RiggedCharacter | null = null,
  ): void {
    this.actor = actor;
    const data = getUserData(this.hitProxy);
    const active = pos !== null && target !== undefined;
    const next = active ? (typeof target === 'string' ? { kind: 'doorway' as const, id: target } : target) : null;
    if (!next || this.target?.kind !== next.kind || this.target.id !== next.id) this.pressed = false;
    this.target = next;
    data['hitDisabled'] = !active;
    if (active) {
      data['stageTarget'] = next;
    } else {
      delete data['stageTarget'];
    }
    if (!pos) {
      this.group.visible = false;
      return;
    }
    this.baseAnchor.set(pos.x, pos.y, pos.z);
    this.floorY = floorY;
    this.group.visible = true;
    this.update(this.elapsedSec, reducedMotion);
  }

  // A camera can still be settling from an orbit when the next tap
  // starts. Remember only a direct guide hit, never a drag or a stale target.
  press(event: PointerEvent, canvas: HTMLCanvasElement, viewport: TownStageViewport,
    camera: THREE.Camera | null, ray: THREE.Raycaster): void {
    this.pressed = false;
    if (!this.target || !this.group.visible || !camera) return;
    const { x, y } = canvasPoint(event, canvas, viewport);
    ray.layers.set(HITBOX_LAYER);
    ray.setFromCamera(new THREE.Vector2(2 * x / viewport.width - 1, 1 - 2 * y / viewport.height), camera);
    this.pressed = ray.intersectObject(this.hitProxy, false).length > 0;
  }

  release(space: StageFloorSpaceMapping | undefined) {
    if (!this.pressed || !this.target || !space) return null;
    this.pressed = false;
    return { target: this.target, floorPoint: worldPointToLayout(space, this.baseAnchor) };
  }

  update(elapsedSec: number, reducedMotion = false): void {
    this.elapsedSec = elapsedSec;
    if (!this.group.visible) return;
    if (this.actor) {
      const { root, headBone } = this.actor;
      (headBone ?? root).getWorldPosition(this.baseAnchor);
      this.baseAnchor.y += headBone ? 0.85 : 1.85;
      this.floorY = root.position.y + 0.03;
    }
    const bob = reducedMotion ? 0 : Math.sin(elapsedSec * 3.1) * 0.1;
    this.diamond.position.set(this.baseAnchor.x, this.baseAnchor.y + bob, this.baseAnchor.z);
    this.hitProxy.position.copy(this.diamond.position);
    this.hitProxy.updateWorldMatrix(true, false);
    this.diamond.rotation.y = reducedMotion ? 0 : elapsedSec * 1.45;
    if (reducedMotion) {
      this.innerHalo.position.set(this.baseAnchor.x, this.floorY, this.baseAnchor.z);
      this.innerHalo.scale.setScalar(1);
      this.innerHaloMat.opacity = 0.62;
      this.outerHalo.position.set(this.baseAnchor.x, this.floorY + 0.005, this.baseAnchor.z);
      this.outerHalo.scale.setScalar(1);
      this.outerHaloMat.opacity = 0.35;
      return;
    }

    const pulse = (Math.sin(elapsedSec * 2.8) + 1) * 0.5;
    this.innerHalo.position.set(this.baseAnchor.x, this.floorY, this.baseAnchor.z);
    this.innerHalo.scale.setScalar(0.92 + pulse * 0.22);
    this.innerHaloMat.opacity = 0.36 + (1 - pulse) * 0.34;

    this.outerHalo.position.set(this.baseAnchor.x, this.floorY + 0.005, this.baseAnchor.z);
    this.outerHalo.scale.setScalar(0.9 + pulse * 0.36);
    this.outerHaloMat.opacity = 0.14 + (1 - pulse) * 0.28;
  }

  dispose(): void {
    disposeGeometryBoundsTree(this.hitProxy.geometry);
    this.hitProxy.geometry.dispose();
    this.diamond.geometry.dispose();
    this.innerHalo.geometry.dispose();
    this.outerHalo.geometry.dispose();
    this.diamondMat.dispose();
    this.innerHaloMat.dispose();
    this.outerHaloMat.dispose();
  }
}

/**
 * Tap feedback pulse ring triggered by `pulse` stage commands.
 */
export class TapPulseRing {
  readonly mesh: THREE.Mesh;
  private readonly mat: THREE.MeshBasicMaterial;
  private age = 0;
  private readonly duration = 0.55;
  private active = false;
  private reduced = false;

  constructor() {
    const colors = resolveBeaconColors();
    const geo = new THREE.RingGeometry(0.18, 0.28, 24);
    geo.rotateX(-Math.PI / 2);
    this.mat = new THREE.MeshBasicMaterial({
      color: colors.pulseRing,
      transparent: true,
      opacity: 0,
      side: THREE.DoubleSide,
      depthWrite: false,
    });
    this.mesh = new THREE.Mesh(geo, this.mat);
    this.mesh.visible = false;
    getUserData(this.mesh)['hitDisabled'] = true;
  }

  trigger(pos: StageVec3, reducedMotion: boolean): void {
    this.active = true;
    this.age = 0;
    this.reduced = reducedMotion;
    this.mesh.position.set(pos.x, pos.y + 0.03, pos.z);
    this.mesh.scale.setScalar(reducedMotion ? 1.25 : 0.7);
    this.mat.opacity = 0.85;
    this.mesh.visible = true;
  }

  update(dt: number): void {
    if (!this.active) return;
    if (this.reduced) {
      this.age += dt;
      if (this.age >= 0.35) {
        this.active = false;
        this.mesh.visible = false;
      }
      return;
    }
    this.age += dt;
    if (this.age >= this.duration) {
      this.active = false;
      this.mesh.visible = false;
      return;
    }
    const t = this.age / this.duration;
    this.mesh.scale.setScalar(0.7 + t * 1.45);
    this.mat.opacity = Math.max(0, 0.85 * (1 - t));
  }

  get isActive(): boolean {
    return this.active;
  }

  dispose(): void {
    this.mesh.geometry.dispose();
    this.mat.dispose();
  }
}
