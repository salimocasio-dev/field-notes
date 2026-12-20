import type { TownStagePropStateView } from '@coqui/contracts';
import { nocheColors } from '@coqui/ui';
import * as THREE from 'three';
import { DisposableRegistry } from './materials.ts';
import { blendToken } from './palette.ts';
import type { BuiltPropEntry, BuiltScene } from './room-builder.ts';
import { getUserData, isMesh, type StageSceneDescriptor } from './types.ts';

/**
 * Persistent prop looks (Living Town): a lamp that is `on` glows, a radio that is `playing` lets
 * little notes drift up, a plant that is `watered` looks fresher. A look is a cheap overlay on the
 * built prop: cloned materials (the shared preset materials are never touched; the originals go
 * back when the state leaves) and at most one extra draw call per prop. An unknown id or state
 * draws the prop's default look. Nothing here moves under reduced motion.
 */

type LookKind = 'lamp' | 'radio' | 'plant';

/** The state each look kind answers to. */
const LOOK_STATE: Readonly<Record<LookKind, string>> = { lamp: 'on', radio: 'playing', plant: 'watered' };

const NOTE_COUNT = 3;
const NOTE_RISE = 0.45;
const NOTE_RATE = 0.35;
const GLOW_RADIUS = 0.6;
/** Emissive strength of the green lift on a watered plant. */
const PLANT_LIFT = 0.12;

interface LookTarget {
  readonly key: string;
  readonly id: string;
  readonly kind: LookKind;
  readonly prop: BuiltPropEntry | null;
  readonly x: number;
  readonly z: number;
  readonly floorY: number;
  readonly topY: number;
}

interface ActiveLook {
  readonly id: string;
  readonly kind: LookKind;
  readonly signature: string;
  readonly update: (elapsedSec: number, reduced: boolean) => void;
  readonly remove: () => void;
}

/** What the debug view of a room's prop looks reports. */
export interface PropStateDebug {
  /** The ids that currently draw a non-default look, sorted. */
  readonly activeIds: readonly string[];
  /** The look kind by active id. */
  readonly visualKinds: Readonly<Record<string, string>>;
  readonly glowDiscs: number;
  readonly noteMeshes: number;
  /** Extra draw calls the looks add: one per glow disc and one per note mesh. */
  readonly extraDrawCalls: number;
  readonly allocated: { readonly geometries: number; readonly materials: number; readonly instancedMeshes: number };
  /** Allocated resources not yet disposed (zero after `dispose`). */
  readonly liveResources: number;
}

function kindOfModel(modelId: string | null): LookKind | null {
  const id = (modelId ?? '').toLowerCase();
  if (id.includes('lamp')) return 'lamp';
  if (id.includes('radio')) return 'radio';
  if (id.includes('plant') || id.includes('planter')) return 'plant';
  return null;
}

const _matrix = new THREE.Matrix4();
const _position = new THREE.Vector3();
const _scale = new THREE.Vector3();
const _quat = new THREE.Quaternion();

/** The persistent prop looks of one built room. */
export class PropStateVisuals {
  private readonly registry = new DisposableRegistry();
  private readonly looks = new Map<string, ActiveLook>();
  private readonly live = new Set<object>();
  private readonly allocated = { geometries: 0, materials: 0, instancedMeshes: 0 };
  private readonly root = new THREE.Group();
  private discGeometry: THREE.CircleGeometry | null = null;
  private discMaterial: THREE.MeshBasicMaterial | null = null;
  private noteGeometry: THREE.PlaneGeometry | null = null;
  private noteMaterial: THREE.MeshBasicMaterial | null = null;
  private glowDiscs = 0;
  private noteMeshes = 0;
  private lastElapsedSec = 0;
  private disposed = false;

  constructor() {
    this.root.name = 'prop_state_visuals';
  }

  /** Makes the looks match `propStates` (absent means all default) on this room. */
  reconcile(
    propStates: readonly TownStagePropStateView[] | undefined,
    builtScene: BuiltScene,
    descriptor: StageSceneDescriptor,
    reducedMotion: boolean,
  ): void {
    if (this.disposed) return;
    if (this.root.parent !== builtScene.group) builtScene.group.add(this.root);
    const wanted = new Map<string, LookTarget>();
    for (const view of propStates ?? []) {
      const target = this.resolve(view.id, builtScene, descriptor);
      if (target !== null && view.state === LOOK_STATE[target.kind]) wanted.set(target.key, target);
    }
    for (const [key, look] of [...this.looks]) {
      const target = wanted.get(key);
      if (target === undefined || `${target.kind}:${target.key}` !== look.signature) {
        look.remove();
        this.looks.delete(key);
      }
    }
    for (const [key, target] of wanted) {
      if (!this.looks.has(key)) this.looks.set(key, this.create(target));
    }
    this.releaseUnusedShared();
    this.update(0, this.lastElapsedSec, reducedMotion);
  }

  /** Disposes the shared disc and note resources once no look uses them. */
  private releaseUnusedShared(): void {
    if (this.glowDiscs === 0 && this.discGeometry !== null) {
      this.discGeometry.dispose();
      this.discMaterial?.dispose();
      this.discGeometry = null;
      this.discMaterial = null;
    }
    if (this.noteMeshes === 0 && this.noteGeometry !== null) {
      this.noteGeometry.dispose();
      this.noteMaterial?.dispose();
      this.noteGeometry = null;
      this.noteMaterial = null;
    }
  }

  /** Per frame: lets the radio notes drift (or sit still under reduced motion). */
  update(_simDt: number, elapsedSec: number, reducedMotion: boolean): void {
    if (this.disposed) return;
    this.lastElapsedSec = elapsedSec;
    for (const look of this.looks.values()) look.update(elapsedSec, reducedMotion);
  }

  /** Removes every look, restores the original materials and disposes everything allocated. */
  dispose(): void {
    if (this.disposed) return;
    for (const look of this.looks.values()) look.remove();
    this.looks.clear();
    this.root.removeFromParent();
    this.registry.disposeAll();
    this.disposed = true;
  }

  debugState(): PropStateDebug {
    const ids = [...this.looks.values()].map((look) => look.id).sort();
    const visualKinds: Record<string, string> = {};
    for (const look of this.looks.values()) visualKinds[look.id] = look.kind;
    return {
      activeIds: ids,
      visualKinds,
      glowDiscs: this.glowDiscs,
      noteMeshes: this.noteMeshes,
      extraDrawCalls: this.glowDiscs + this.noteMeshes,
      allocated: { ...this.allocated },
      liveResources: this.live.size,
    };
  }

  private resolve(id: string, builtScene: BuiltScene, descriptor: StageSceneDescriptor): LookTarget | null {
    const prop = builtScene.propsById.get(id) ?? this.aliasProp(id, builtScene, descriptor);
    if (prop !== undefined) {
      const kind = kindOfModel(prop.spec.modelId);
      if (kind === null) return null;
      const { position, bounds3d } = prop.spec;
      return {
        key: `prop:${prop.spec.id}`, id, kind, prop, x: position.x, z: position.z,
        floorY: prop.floorY, topY: bounds3d.maxY,
      };
    }
    const overlay = descriptor.dynamicOverlays.find((entry) => entry.id === id);
    if (overlay === undefined || overlay.kind !== 'light') return null;
    const floorY = builtScene.getFloorY(overlay.position.x, overlay.position.z);
    return {
      key: `overlay:${overlay.id}`, id, kind: 'lamp', prop: null,
      x: overlay.position.x, z: overlay.position.z, floorY, topY: floorY + 1.4,
    };
  }

  private aliasProp(id: string, builtScene: BuiltScene, descriptor: StageSceneDescriptor): BuiltPropEntry | undefined {
    const linked = descriptor.interactionAnchors?.[id]?.linkedPlacementId;
    return linked === null || linked === undefined ? undefined : builtScene.propsById.get(linked);
  }

  private track<T extends THREE.BufferGeometry | THREE.Material | THREE.InstancedMesh>(
    resource: T,
    kind: 'geometries' | 'materials' | 'instancedMeshes',
  ): T {
    this.allocated[kind] += 1;
    this.live.add(resource);
    (resource as THREE.EventDispatcher<{ dispose: object }>).addEventListener('dispose', () => {
      this.live.delete(resource);
    });
    return resource;
  }

  private create(target: LookTarget): ActiveLook {
    const signature = `${target.kind}:${target.key}`;
    const base = { id: target.id, kind: target.kind, signature };
    if (target.kind === 'radio') return { ...base, ...this.createRadio(target) };
    const restore = target.prop === null ? null : this.swapMaterials(target.prop, target.kind);
    const disc = target.kind === 'lamp' ? this.addGlowDisc(target) : null;
    return {
      ...base,
      update: () => undefined,
      remove: () => {
        restore?.();
        if (disc !== null) {
          disc.removeFromParent();
          this.glowDiscs -= 1;
        }
      },
    };
  }

  /** Clones the prop's materials with the look applied; the returned function puts the originals back. */
  private swapMaterials(prop: BuiltPropEntry, kind: 'lamp' | 'plant'): () => void {
    const lift = new THREE.Color(nocheColors.right);
    const warm = blendToken(nocheColors.sepiaLit, nocheColors.dayPage, 0.35);
    const clones = new Map<THREE.Material, THREE.Material>();
    const swapped: { readonly mesh: THREE.Mesh; readonly original: THREE.Material | THREE.Material[] }[] = [];
    const cloneOf = (original: THREE.Material): THREE.Material => {
      let clone = clones.get(original);
      if (clone === undefined) {
        clone = this.track(original.clone(), 'materials');
        if (kind === 'lamp' && 'emissive' in clone && clone.emissive instanceof THREE.Color) {
          clone.emissive.copy(warm);
          if ('emissiveIntensity' in clone) clone.emissiveIntensity = 0.3;
        }
        if (kind === 'plant') {
          if ('color' in clone && clone.color instanceof THREE.Color) clone.color.offsetHSL(0, 0.08, 0.03);
          if ('roughness' in clone && typeof clone.roughness === 'number') clone.roughness *= 0.85;
          if ('emissive' in clone && clone.emissive instanceof THREE.Color) {
            clone.emissive.copy(lift);
            if ('emissiveIntensity' in clone) clone.emissiveIntensity = PLANT_LIFT;
          }
        }
        clones.set(original, clone);
      }
      return clone;
    };
    prop.group.traverse((obj) => {
      if (!isMesh(obj) || getUserData(obj)['isHitProxy'] === true) return;
      swapped.push({ mesh: obj, original: obj.material });
      obj.material = Array.isArray(obj.material) ? obj.material.map(cloneOf) : cloneOf(obj.material);
    });
    return () => {
      for (const { mesh, original } of swapped) mesh.material = original;
      for (const clone of clones.values()) clone.dispose();
    };
  }

  private addGlowDisc(target: LookTarget): THREE.Mesh {
    this.discGeometry ??= this.registry.trackGeometry(
      this.track(new THREE.CircleGeometry(GLOW_RADIUS, 32), 'geometries'),
    );
    this.discMaterial ??= this.registry.trackMaterial(
      this.track(
        new THREE.MeshBasicMaterial({
          color: blendToken(nocheColors.sepiaLit, nocheColors.dayPage, 0.35),
          transparent: true,
          opacity: 0.32,
          blending: THREE.AdditiveBlending,
          depthWrite: false,
        }),
        'materials',
      ),
    );
    const disc = new THREE.Mesh(this.discGeometry, this.discMaterial);
    disc.name = `glow_${target.key}`;
    disc.rotation.x = -Math.PI / 2;
    disc.position.set(target.x, target.floorY + 0.02, target.z);
    disc.renderOrder = 2;
    disc.castShadow = false;
    disc.receiveShadow = false;
    getUserData(disc)['hitDisabled'] = true;
    this.root.add(disc);
    this.glowDiscs += 1;
    return disc;
  }

  private createRadio(target: LookTarget): Pick<ActiveLook, 'update' | 'remove'> {
    this.noteGeometry ??= this.registry.trackGeometry(this.track(new THREE.PlaneGeometry(0.08, 0.08), 'geometries'));
    this.noteMaterial ??= this.registry.trackMaterial(
      this.track(
        new THREE.MeshBasicMaterial({
          color: new THREE.Color(nocheColors.listening),
          transparent: true,
          opacity: 0.85,
          side: THREE.DoubleSide,
          depthWrite: false,
        }),
        'materials',
      ),
    );
    const mesh = this.track(new THREE.InstancedMesh(this.noteGeometry, this.noteMaterial, NOTE_COUNT), 'instancedMeshes');
    mesh.name = `notes_${target.key}`;
    mesh.frustumCulled = false;
    mesh.castShadow = false;
    mesh.receiveShadow = false;
    getUserData(mesh)['hitDisabled'] = true;
    this.registry.trackObjectTree(mesh);
    this.root.add(mesh);
    this.noteMeshes += 1;
    let placedStill = false;
    const place = (clock: number, still: boolean): void => {
      for (let i = 0; i < NOTE_COUNT; i += 1) {
        const phase = still ? (i + 0.5) / NOTE_COUNT : (clock * NOTE_RATE + i / NOTE_COUNT) % 1;
        _position.set(
          target.x + Math.sin(phase * Math.PI * 2 + i * 2.1) * 0.07,
          target.topY + 0.1 + phase * NOTE_RISE,
          target.z + 0.04,
        );
        _scale.setScalar(1 - phase * 0.5);
        mesh.setMatrixAt(i, _matrix.compose(_position, _quat.identity(), _scale));
      }
      mesh.instanceMatrix.needsUpdate = true;
    };
    return {
      update: (elapsedSec, reduced) => {
        if (reduced) {
          if (!placedStill) place(0, true);
          placedStill = true;
          return;
        }
        placedStill = false;
        place(elapsedSec, false);
      },
      remove: () => {
        mesh.removeFromParent();
        mesh.dispose();
        this.noteMeshes -= 1;
      },
    };
  }
}
