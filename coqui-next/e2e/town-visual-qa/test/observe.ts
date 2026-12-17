import * as THREE from 'three';
import {
  HITBOX_LAYER, type StageScreenProjection, type ThreeTownStage,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import type { TownSceneDescriptor, Vec3, WorldBox3 } from '@coqui/town-scenes';
import type { TownStageTarget } from '@coqui/contracts';
import { HIT_LIMIT, MUG_TARGET, PLAYER } from './cases.ts';
import { center, key, targetAnchors, type NamedTarget, type NpcMarker } from './fixture.ts';

function toCss(ndc: THREE.Vector3, width: number, height: number) {
  return { x: (ndc.x + 1) * width / 2, y: (1 - ndc.y) * height / 2 };
}

function sameTarget(pick: TownStageTarget | null, wanted: NamedTarget) {
  return pick !== null && pick.kind === wanted.kind && pick.id === wanted.id;
}

function isProxy(object: THREE.Object3D, id: string) {
  const data = object.userData as Record<string, unknown>;
  const target = data['stageTarget'] as Partial<NamedTarget> | undefined;
  return object.layers.isEnabled(HITBOX_LAYER) && data['isHitProxy'] === true && target?.id === id;
}

export interface TargetProbe {
  readonly target: NamedTarget;
  readonly expected: StageScreenProjection;
  readonly proxy: StageScreenProjection | null;
  readonly drift: number | null;
  readonly centerPick: TownStageTarget | null;
  readonly hit: Hit | null;
  readonly occupantHit: Hit | null;
}

interface Hit {
  readonly x: number;
  readonly y: number;
  readonly distance: number;
  readonly anchor: StageScreenProjection;
  readonly source: 'center' | 'face';
}

function facePoints(box: WorldBox3): Vec3[] {
  const points: Vec3[] = [];
  const world = (x: number, y: number, z: number) => ({
    x: box.minX + (box.maxX - box.minX) * x,
    y: box.minY + (box.maxY - box.minY) * y,
    z: box.minZ + (box.maxZ - box.minZ) * z,
  });
  for (const side of [0, 1]) {
    for (const a of [0.08, 0.5, 0.92]) {
      for (const b of [0.08, 0.5, 0.92]) {
        points.push(world(side, a, b), world(a, side, b), world(a, b, side));
      }
    }
  }
  return points;
}

type Pick = (x: number, y: number) => TownStageTarget | null;
function findPick(
  pick: Pick, target: NamedTarget, expected: StageScreenProjection, radius: number,
  source: Hit['source'],
): Hit | null {
  if (!expected.visible) return null;
  const { x, y } = expected;
  const candidates = [];
  for (let dy = -radius; dy <= radius; dy += 1) {
    for (let dx = -radius; dx <= radius; dx += 1) {
      const px = Math.round(x) + dx;
      const py = Math.round(y) + dy;
      const distance = Math.hypot(px - x, py - y);
      if (distance <= HIT_LIMIT && px >= 0 && py >= 0 && px < innerWidth && py < innerHeight) {
        candidates.push({ x: px, y: py, distance, anchor: expected, source });
      }
    }
  }
  return candidates.sort((a, b) => a.distance - b.distance)
    .find((point) => sameTarget(pick(point.x, point.y), target)) ?? null;
}

export class RenderObserver {
  renderer: THREE.WebGLRenderer | null = null;
  camera: THREE.Camera | null = null;
  scene: THREE.Object3D | null = null;
  frames = 0;
  disposed = 0;
  disposedAtFrame: number | null = null;
  cameraOverride: THREE.Camera | null = null;
  beforeFrame: (() => void) | null = null;
  afterFrame: ((renderer: THREE.WebGLRenderer) => void) | null = null;

  readonly createRenderer: ThreeTownStageRendererFactory = (canvas, options) => {
    const renderer = new THREE.WebGLRenderer({ canvas, ...options });
    const render = renderer.render.bind(renderer);
    const dispose = renderer.dispose.bind(renderer);
    renderer.render = (scene, camera) => {
      const drawnCamera = this.cameraOverride ?? camera;
      this.beforeFrame?.();
      render(scene, drawnCamera);
      this.frames += 1;
      this.scene = scene;
      if (this.camera?.type === drawnCamera.type) this.camera.copy(drawnCamera);
      else this.camera = drawnCamera.clone();
      this.afterFrame?.(renderer);
    };
    renderer.dispose = () => {
      this.disposedAtFrame = this.frames;
      dispose();
      this.disposed += 1;
      this.scene = null;
      this.camera = null;
    };
    this.renderer = renderer;
    return renderer;
  };

  private project(world: Vec3, width: number, height: number): StageScreenProjection {
    if (!this.camera) throw new Error('No camera from a completed WebGL render');
    const ndc = new THREE.Vector3(world.x, world.y, world.z).project(this.camera);
    const { x, y } = toCss(ndc, width, height);
    return { x, y, visible: Math.abs(ndc.z) <= 1 && x >= 0 && x < width && y >= 0 && y < height };
  }

  inspect(
    stage: ThreeTownStage, canonical: TownSceneDescriptor, spawn: Vec3,
    absent: ReadonlySet<string>, markers: readonly NpcMarker[],
  ): TargetProbe[] {
    const picked = new Map<string, TownStageTarget | null>();
    const pickPixel: Pick = (x, y) => {
      const id = `${String(x)},${String(y)}`;
      const cached = picked.get(id);
      if (cached !== undefined) return cached;
      const result = stage.pickTargetAtScreenPos(x, y);
      picked.set(id, result);
      return result;
    };
    return targetAnchors(canonical, spawn, absent).map(({ target, box }) => {
      const expected = this.project(center(box), innerWidth, innerHeight);
      const proxy = stage.projectTargetToScreen(target);
      const occupant = target.kind === 'item'
        ? markers.find((marker) => marker.targetId === target.id && !absent.has(marker.occupant))
        : undefined;
      const centerPick = expected.visible ? stage.pickTargetAtScreenPos(expected.x, expected.y) : null;
      let faces: StageScreenProjection[] | undefined;
      const pick = (wanted: NamedTarget) => {
        const direct = findPick(pickPixel, wanted, expected, HIT_LIMIT, 'center');
        if (direct) return direct;
        faces ??= facePoints(box).map((world) => this.project(world, innerWidth, innerHeight));
        for (const radius of [0, HIT_LIMIT]) {
          for (const point of faces) {
            const hit = findPick(pickPixel, wanted, point, radius, 'face');
            if (hit) return hit;
          }
        }
        return null;
      };
      return {
        target, expected, proxy, centerPick,
        drift: proxy ? Math.hypot(proxy.x - expected.x, proxy.y - expected.y) : null,
        hit: occupant ? null : pick(target),
        occupantHit: occupant ? pick({ kind: 'actor', id: occupant.occupant }) : null,
      };
    });
  }

  playerRoot(): THREE.Object3D | null {
    // Identify the public renderer input by its raycast target metadata.
    let root: THREE.Object3D | null = null;
    this.scene?.traverse((object) => {
      if (isProxy(object, PLAYER)) root = object.parent;
    });
    return root;
  }

  playerPosition(): Vec3 | null {
    const position = this.playerRoot()?.getWorldPosition(new THREE.Vector3());
    return position ? { x: position.x, y: position.y, z: position.z } : null;
  }

}

export function shiftMugProxy(observer: RenderObserver) {
  if (!observer.camera || !observer.scene) throw new Error('Cannot plant drift before a WebGL draw');
  const camera = observer.camera;
  const matches: THREE.Object3D[] = [];
  observer.scene.traverse((object) => {
    if (isProxy(object, MUG_TARGET)) matches.push(object);
  });
  const [proxy] = matches;
  if (matches.length !== 1 || !proxy?.parent) throw new Error('Expected one kitchen mug hit proxy');
  const ndc = proxy.getWorldPosition(new THREE.Vector3()).project(camera);
  const before = toCss(ndc, innerWidth, innerHeight);
  ndc.x += 2 * 48 / innerWidth;
  proxy.position.copy(proxy.parent.worldToLocal(ndc.unproject(camera)));
  proxy.updateWorldMatrix(true, false);
  const after = toCss(proxy.getWorldPosition(new THREE.Vector3()).project(camera), innerWidth, innerHeight);
  return { target: key({ kind: 'item', id: MUG_TARGET }), before, after };
}
