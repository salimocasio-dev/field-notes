import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { shortestAngleDiff } from './camera.ts';
import { AVATAR_RADIUS, hasClearLineOfSight, pointBlocked } from './pathfinding.ts';
import {
  isSkinnedMesh,
  type StageSceneDescriptor,
  type StageSceneObstacle,
  type StageScenePropPlacement,
  type StageVec3,
} from './types.ts';

export type AnimalKind = 'cat' | 'dog' | 'coqui';

export interface AnimalPlayOptions {
  readonly once?: boolean;
  readonly fade?: number;
  readonly then?: string | null;
}

export interface AnimalUpdateResult {
  readonly rootDeltaLocalX: number;
  readonly rootDeltaLocalZ: number;
}

export interface AnimalPlayback {
  readonly scene: THREE.Object3D;
  readonly mixer: THREE.AnimationMixer;
  readonly currentClipName: string;
  readonly action: THREE.AnimationAction | null;
  readonly queuedDestination: string | undefined;
  readonly clipNames: readonly string[];
  hasClip(name: string): boolean;
  getClipDuration(name: string): number;
  getRootMotionSpeed(name: string): number | null;
  isRootMotionClip(name: string): boolean;
  play(name: string, options?: AnimalPlayOptions): THREE.AnimationAction;
  moveTo(name: string): THREE.AnimationAction;
  update(seconds: number): AnimalUpdateResult;
  resetToRest(): void;
  dispose(): void;
}

export interface AnimalPropStateSnapshot {
  readonly id: string;
  readonly kind: AnimalKind;
  readonly phase: string;
  readonly clipName: string;
  readonly queuedDestination: string | undefined;
  readonly canTravel: boolean;
  readonly supportAnchored: boolean;
  readonly worldPosition: StageVec3;
  readonly yaw: number;
  readonly localOffset: StageVec3;
}

export interface AnimalPropController {
  readonly id: string;
  readonly kind: AnimalKind;
  readonly playback: AnimalPlayback;
  readonly supportAnchored: boolean;
  readonly canTravel: boolean;
  readonly patrolWaypoint: { readonly x: number; readonly z: number } | null;
  update(simDt: number, reducedMotion: boolean): void;
  resetToRest(): void;
  syncBaseOrigin(): void;
  getLocalOffset(): StageVec3;
  getWorldPosition(): StageVec3;
  getCurrentFloorY(): number;
  getStateSnapshot(): AnimalPropStateSnapshot;
  dispose(): void;
}

interface RootMotionMeta {
  readonly bone: THREE.Object3D;
  readonly restX: number;
  readonly restZ: number;
  readonly netXZ: number;
  readonly speedUnitsPerSec: number;
}

const ANIMAL_MODEL_KINDS: Readonly<Record<string, AnimalKind>> = {
  ani_cat: 'cat',
  ani_dog: 'dog',
  ani_coqui: 'coqui',
};

const TRAVEL_CLIPS = new Set(['flight', 'walk_forward', 'trot_forward']);
const TRANSITION_CLIPS = new Set([
  'takeoff',
  'land',
  'stand_up',
  'sit_down',
  'flight',
  'walk_forward',
  'trot_forward',
]);
const POSTURE_CHANGE_CLIPS = new Set(['stand_up', 'sit_down']);
const STANDING_CLIPS = new Set(['stand', 'walk', 'trot', 'walk_forward', 'trot_forward']);
const ROOT_BONE_NAMES = new Set(['root', 'Root', 'Hips', 'Pelvis', 'hips', 'pelvis']);

const DEFAULT_WALK_SPEED_UNITS_PER_SEC: Readonly<Record<AnimalKind, number>> = {
  cat: 0.47,
  dog: 0.27838,
  coqui: 0,
};

const DEFAULT_TROT_SPEED_UNITS_PER_SEC: Readonly<Record<AnimalKind, number>> = {
  cat: 0.8,
  dog: 0.62647,
  coqui: 0,
};

const MAX_PATROL_RADIUS_METERS = 0.72;
const PROBE_DISTANCES_METERS = [0.58, 0.44, 0.32] as const;
const PROBE_ANGLE_OFFSETS = [
  0,
  Math.PI * 0.25,
  -Math.PI * 0.25,
  Math.PI * 0.5,
  -Math.PI * 0.5,
  Math.PI * 0.75,
  -Math.PI * 0.75,
  Math.PI,
] as const;
const WAYPOINT_ARRIVAL_EPSILON = 0.035;

export function resolveAnimalKind(modelId: string | null | undefined): AnimalKind | null {
  if (!modelId) return null;
  return ANIMAL_MODEL_KINDS[modelId] ?? null;
}

export function hasSkinnedMesh(root: THREE.Object3D): boolean {
  let found = false;
  root.traverse((obj) => {
    if (!found && isSkinnedMesh(obj)) {
      found = true;
    }
  });
  return found;
}

export function isAnimatedAnimalGltf(modelId: string | null | undefined, gltf: GLTF | null): boolean {
  if (!gltf || resolveAnimalKind(modelId) === null) return false;
  return gltf.animations.length > 0 && hasSkinnedMesh(gltf.scene);
}

function isTravelClip(name: string): boolean {
  return TRAVEL_CLIPS.has(name);
}

function isTransitionClip(name: string): boolean {
  return TRANSITION_CLIPS.has(name);
}

function isPostureChangeClip(name: string): boolean {
  return POSTURE_CHANGE_CLIPS.has(name);
}

function isStandingClip(name: string): boolean {
  return STANDING_CLIPS.has(name);
}

function detectRootMotionMeta(
  clip: THREE.AnimationClip,
  rootObject: THREE.Object3D,
): RootMotionMeta | null {
  for (const track of clip.tracks) {
    if (!track.name.endsWith('.position')) continue;
    const nodePath = track.name.slice(0, track.name.length - '.position'.length);
    const slashIdx = nodePath.lastIndexOf('/');
    const shortName = slashIdx >= 0 ? nodePath.slice(slashIdx + 1) : nodePath;
    if (!ROOT_BONE_NAMES.has(shortName)) continue;

    const vals = track.values;
    if (vals.length < 6) continue;
    const x0 = vals[0] ?? 0;
    const z0 = vals[2] ?? 0;
    const xN = vals[vals.length - 3] ?? x0;
    const zN = vals[vals.length - 1] ?? z0;
    const netXZ = Math.hypot(xN - x0, zN - z0);
    if (netXZ <= 0.1) continue;

    const bone = rootObject.getObjectByName(shortName) ?? rootObject.getObjectByName(nodePath) ?? null;
    if (!bone) continue;
    return {
      bone,
      restX: bone.position.x,
      restZ: bone.position.z,
      netXZ,
      speedUnitsPerSec: clip.duration > 0 ? netXZ / clip.duration : 0,
    };
  }
  return null;
}

/**
 * Creates an independent AnimationMixer-backed playback controller on a cloned animal scene.
 * Mirrors the character-workshop animal playback state machine while extracting horizontal
 * root-motion deltas without mutating shared GLTF clips or scenes.
 */
export function createAnimalPlayback(
  clonedScene: THREE.Object3D,
  animations: readonly THREE.AnimationClip[],
  initial = 'idle',
): AnimalPlayback {
  const mixer = new THREE.AnimationMixer(clonedScene);
  const clips = new Map<string, THREE.AnimationClip>();
  const rootMotionByClip = new Map<string, RootMotionMeta>();

  for (const clip of animations) {
    if (!clips.has(clip.name)) {
      clips.set(clip.name, clip);
      const meta = detectRootMotionMeta(clip, clonedScene);
      if (meta) {
        rootMotionByClip.set(clip.name, meta);
      }
    }
  }

  let current: THREE.AnimationAction | null = null;
  let follow: string | null = null;
  let destination: string | undefined;
  let pendingFinished = false;
  const fading = new Map<THREE.AnimationAction, number>();
  let prevRootLocalXZ = { x: 0, z: 0 };
  let prevActionTime = 0;

  const pinAllRootMotionBonesToRest = (): void => {
    for (const meta of rootMotionByClip.values()) {
      meta.bone.position.x = meta.restX;
      meta.bone.position.z = meta.restZ;
    }
  };

  const resetRootTrackerForClip = (name: string): void => {
    const meta = rootMotionByClip.get(name);
    prevRootLocalXZ = meta ? { x: meta.restX, z: meta.restZ } : { x: 0, z: 0 };
    prevActionTime = 0;
  };

  const defaultFollowFor = (name: string): string | null => {
    if (isTravelClip(name)) return null;
    if (name === 'takeoff') return 'fly';
    if (name === 'stand_up') return 'stand';
    return 'idle';
  };

  const play = (name: string, options: AnimalPlayOptions = {}): THREE.AnimationAction => {
    const clip = clips.get(name);
    if (!clip) {
      throw new Error(`Missing animal clip ${name}`);
    }
    const once = options.once ?? isTransitionClip(name);
    const fade = options.fade ?? 0.14;
    const then = options.then !== undefined ? options.then : defaultFollowFor(name);

    destination = undefined;
    follow = then;
    pendingFinished = false;

    const next = mixer.clipAction(clip);
    fading.delete(next);
    if (current && current !== next) {
      if (fade > 0) {
        current.fadeOut(fade);
        fading.set(current, mixer.time + fade);
      } else {
        current.stop();
      }
    }
    if (fade <= 0) {
      for (const action of fading.keys()) {
        action.stop();
      }
      fading.clear();
    }

    current = next.reset().setEffectiveWeight(1).setEffectiveTimeScale(1);
    current.clampWhenFinished = once;
    current.setLoop(once ? THREE.LoopOnce : THREE.LoopRepeat, once ? 1 : Infinity);
    if (fading.size > 0 && fade > 0) {
      current.fadeIn(fade);
    }
    resetRootTrackerForClip(name);
    current.play();
    mixer.update(0);
    pinAllRootMotionBonesToRest();
    clonedScene.updateMatrixWorld(true);
    return current;
  };

  const moveTo = (name: string): THREE.AnimationAction => {
    if (!clips.has(name)) {
      throw new Error(`Missing animal clip ${name}`);
    }
    if (!clips.has('stand_up') || isPostureChangeClip(name) || name === 'sit_stand') {
      return play(name);
    }
    let from = current ? current.getClip().name : 'idle';
    if (from === 'sit_stand' && current) {
      const idleClip = clips.get('idle');
      const sitStandDur = current.getClip().duration;
      if (idleClip && sitStandDur > 0) {
        let time = (current.time + idleClip.duration - 0.9) % sitStandDur;
        for (const part of ['idle', 'stand_up', 'stand', 'sit_down'] as const) {
          const partClip = clips.get(part);
          if (!partClip) continue;
          if (time < partClip.duration) {
            const action = play(part, { fade: 0 });
            action.time = time;
            mixer.update(0);
            pinAllRootMotionBonesToRest();
            from = part;
            break;
          }
          time -= partClip.duration;
        }
      }
    }

    if (isPostureChangeClip(from) && current && !current.paused) {
      destination = name;
      return current;
    }

    const upright = isPostureChangeClip(from) ? from === 'stand_up' : isStandingClip(from);
    if (upright !== isStandingClip(name)) {
      const bridgeName = upright ? 'sit_down' : 'stand_up';
      const bridge = clips.has(bridgeName) ? play(bridgeName, { fade: 0.18 }) : play(name, { fade: 0.16 });
      if (clips.has(bridgeName)) {
        destination = name;
      }
      return bridge;
    }

    return from === name && current && !current.paused ? current : play(name, { fade: 0.16 });
  };

  const onFinished = (event: { readonly action: THREE.AnimationAction }): void => {
    if (event.action === current) {
      pendingFinished = true;
    }
  };
  mixer.addEventListener('finished', onFinished);

  const update = (seconds: number): AnimalUpdateResult => {
    const dt = Number.isFinite(seconds) && seconds > 0 ? seconds : 0;
    const activeNameBefore = current ? current.getClip().name : '';
    const activeMetaBefore = rootMotionByClip.get(activeNameBefore) ?? null;
    const activeActionBefore = current;
    const wasPausedBefore = activeActionBefore ? activeActionBefore.paused : false;

    mixer.update(dt);

    let rootDeltaLocalX = 0;
    let rootDeltaLocalZ = 0;
    if (activeMetaBefore && activeActionBefore && !wasPausedBefore && dt > 0) {
      const rawX = activeMetaBefore.bone.position.x;
      const rawZ = activeMetaBefore.bone.position.z;
      if (activeActionBefore.time < prevActionTime) {
        rootDeltaLocalX = rawX - activeMetaBefore.restX;
        rootDeltaLocalZ = rawZ - activeMetaBefore.restZ;
      } else {
        rootDeltaLocalX = rawX - prevRootLocalXZ.x;
        rootDeltaLocalZ = rawZ - prevRootLocalXZ.z;
      }
      prevRootLocalXZ = { x: rawX, z: rawZ };
      prevActionTime = activeActionBefore.time;
    }

    pinAllRootMotionBonesToRest();

    for (const [oldAction, until] of fading) {
      if (mixer.time >= until) {
        oldAction.stop();
        fading.delete(oldAction);
      }
    }

    if (pendingFinished) {
      pendingFinished = false;
      if (destination !== undefined) {
        const target = destination;
        destination = undefined;
        const upright = current ? current.getClip().name === 'stand_up' : false;
        if (upright !== isStandingClip(target)) {
          const bridgeName = upright ? 'sit_down' : 'stand_up';
          if (clips.has(bridgeName)) {
            play(bridgeName, { fade: 0 });
            destination = target;
          } else {
            play(target, { fade: target === 'idle' || target === 'stand' ? 0 : 0.16 });
          }
        } else {
          play(target, { fade: target === 'idle' || target === 'stand' ? 0 : 0.16 });
        }
      } else if (follow && clips.has(follow)) {
        play(follow, { fade: 0 });
      }
    }

    clonedScene.updateMatrixWorld(true);
    return { rootDeltaLocalX, rootDeltaLocalZ };
  };

  const firstClipName = clips.has(initial) ? initial : (animations[0]?.name ?? initial);
  if (clips.has(firstClipName)) {
    play(firstClipName, { fade: 0 });
    update(0);
  }

  return {
    scene: clonedScene,
    mixer,
    get currentClipName(): string {
      return current ? current.getClip().name : firstClipName;
    },
    get action(): THREE.AnimationAction | null {
      return current;
    },
    get queuedDestination(): string | undefined {
      return destination;
    },
    clipNames: Array.from(clips.keys()),
    hasClip: (name: string) => clips.has(name),
    getClipDuration: (name: string) => clips.get(name)?.duration ?? 0,
    getRootMotionSpeed: (name: string) => rootMotionByClip.get(name)?.speedUnitsPerSec ?? null,
    isRootMotionClip: (name: string) => rootMotionByClip.has(name),
    play,
    moveTo,
    update,
    resetToRest: (): void => {
      if (clips.has(firstClipName)) {
        play(firstClipName, { fade: 0 });
        update(0);
      }
    },
    dispose: (): void => {
      mixer.removeEventListener('finished', onFinished);
      mixer.stopAllAction();
      mixer.uncacheRoot(clonedScene);
      fading.clear();
      clonedScene.removeFromParent();
    },
  };
}

function obstacleContainsPoint(
  ob: StageSceneObstacle,
  x: number,
  z: number,
  tolerance = 0.08,
): boolean {
  return (
    x >= ob.minX - tolerance &&
    x <= ob.maxX + tolerance &&
    z >= ob.minZ - tolerance &&
    z <= ob.maxZ + tolerance
  );
}

function buildAnimalObstacles(
  spec: StageScenePropPlacement,
  descriptor: StageSceneDescriptor,
): readonly StageSceneObstacle[] {
  const obstacles: StageSceneObstacle[] = [];
  for (const ob of descriptor.obstacles) {
    if (ob.surfaceGroup) continue;
    if (obstacleContainsPoint(ob, spec.position.x, spec.position.z, 0.08)) continue;
    obstacles.push(ob);
  }
  for (const dw of descriptor.doorways) {
    obstacles.push({
      id: `doorway_${dw.id}`,
      minX: dw.hitBox.minX,
      maxX: dw.hitBox.maxX,
      minZ: dw.hitBox.minZ,
      maxZ: dw.hitBox.maxZ,
    });
  }
  for (const npc of descriptor.npcs) {
    obstacles.push({
      id: `npc_${npc.id}`,
      minX: npc.position.x - 0.3,
      maxX: npc.position.x + 0.3,
      minZ: npc.position.z - 0.3,
      maxZ: npc.position.z + 0.3,
    });
  }
  for (const other of descriptor.props) {
    if (other.id === spec.id || other.surfaceGroup) continue;
    if (other.bounds3d.minY >= 0.6) continue;
    const spanX = other.bounds3d.maxX - other.bounds3d.minX;
    const spanZ = other.bounds3d.maxZ - other.bounds3d.minZ;
    if (spanX > 2.5 && spanZ > 2.5) continue;
    obstacles.push({
      id: `prop_${other.id}`,
      minX: other.bounds3d.minX,
      maxX: other.bounds3d.maxX,
      minZ: other.bounds3d.minZ,
      maxZ: other.bounds3d.maxZ,
    });
  }
  return obstacles;
}

function hasContinuousFloor(
  ax: number,
  az: number,
  bx: number,
  bz: number,
  originFloorY: number,
  getFloorY: (x: number, z: number) => number,
): boolean {
  let prevY = getFloorY(ax, az);
  const steps = 6;
  for (let i = 1; i <= steps; i += 1) {
    const t = i / steps;
    const sx = ax + (bx - ax) * t;
    const sz = az + (bz - az) * t;
    const sy = getFloorY(sx, sz);
    if (Math.abs(sy - prevY) > 0.08 || Math.abs(sy - originFloorY) > 0.22) {
      return false;
    }
    prevY = sy;
  }
  return true;
}

function measureWalkSpeedUnitsPerSec(kind: AnimalKind, playback: AnimalPlayback): number {
  if (kind === 'cat') {
    const fwdSpeed = playback.getRootMotionSpeed('walk_forward');
    if (fwdSpeed !== null && fwdSpeed > 0.05) {
      return fwdSpeed;
    }
  }
  return DEFAULT_WALK_SPEED_UNITS_PER_SEC[kind];
}

function measureTrotSpeedUnitsPerSec(kind: AnimalKind, playback: AnimalPlayback): number {
  if (kind === 'cat') {
    const fwdSpeed = playback.getRootMotionSpeed('trot_forward');
    if (fwdSpeed !== null && fwdSpeed > 0.05) {
      return fwdSpeed;
    }
  }
  return DEFAULT_TROT_SPEED_UNITS_PER_SEC[kind];
}

type CatPhase =
  | 'seated_idle'
  | 'walk_out'
  | 'stand_waypoint'
  | 'walk_back'
  | 'stand_origin'
  | 'sit_to_idle'
  | 'standing_pause'
  | 'seated_gesture';

type DogPhase = 'idle' | 'wag_start' | 'walk_out' | 'sniff_waypoint' | 'walk_back' | 'wag_end' | 'sniff_spot';

type CoquiPhase = 'idle' | 'call' | 'idle_mid' | 'hop' | 'listen';

export interface AnimalPropControllerConfig {
  readonly spec: StageScenePropPlacement;
  readonly kind: AnimalKind;
  readonly clonedScene: THREE.Object3D;
  readonly visualGroup: THREE.Group;
  readonly propGroup: THREE.Group;
  readonly hitProxy: THREE.Mesh;
  readonly scale: number;
  readonly animations: readonly THREE.AnimationClip[];
  readonly descriptor: StageSceneDescriptor;
  readonly getFloorY: (x: number, z: number) => number;
  readonly instanceIndex: number;
}

/**
 * Drives one animated animal placement on stage using stage simulation time (simDt),
 * bounded navigation checks, floor-elevation tracking, and independent skeleton/mixer state.
 */
export function createAnimalPropController(config: AnimalPropControllerConfig): AnimalPropController {
  const {
    spec,
    kind,
    clonedScene,
    visualGroup,
    propGroup,
    hitProxy,
    scale,
    animations,
    descriptor,
    getFloorY,
    instanceIndex,
  } = config;

  const playback = createAnimalPlayback(clonedScene, animations, 'idle');
  const authoredPos = spec.position;
  const authoredBaseY = spec.bounds3d.minY;
  const authoredFloorY = getFloorY(authoredPos.x, authoredPos.z);
  const baseOffsetY = authoredBaseY - authoredFloorY;
  const authoredYaw = spec.rotationY;
  const hitProxyBasePos = hitProxy.position.clone();

  const supportAnchored = spec.surfaceGroup !== undefined || kind === 'coqui';
  const animalRadius = Math.max(
    AVATAR_RADIUS * 0.85,
    Math.min(
      0.34,
      Math.max(spec.bounds3d.maxX - spec.bounds3d.minX, spec.bounds3d.maxZ - spec.bounds3d.minZ) *
        0.48,
    ),
  );
  const obstacles = buildAnimalObstacles(spec, descriptor);
  const walkSpeedWorld = measureWalkSpeedUnitsPerSec(kind, playback) * scale;
  const trotSpeedWorld = measureTrotSpeedUnitsPerSec(kind, playback) * scale;

  let localOffsetX = 0;
  let localOffsetZ = 0;
  let currentYaw = authoredYaw;
  let disposed = false;

  const getBaseWorldXZ = (): { readonly x: number; readonly z: number } => ({
    x: authoredPos.x + propGroup.position.x,
    z: authoredPos.z + propGroup.position.z,
  });

  const isWorldPointSafe = (wx: number, wz: number): boolean => {
    const base = getBaseWorldXZ();
    if (Math.hypot(wx - base.x, wz - base.z) > MAX_PATROL_RADIUS_METERS + 0.02) {
      return false;
    }
    if (pointBlocked(wx, wz, descriptor.walkBounds, obstacles, animalRadius)) {
      return false;
    }
    const baseFloorY = getFloorY(base.x, base.z);
    const ptFloorY = getFloorY(wx, wz);
    return Math.abs(ptFloorY - baseFloorY) <= 0.22;
  };

  const findPatrolWaypoint = (): { readonly x: number; readonly z: number } | null => {
    if (supportAnchored || (!playback.hasClip('walk') && !playback.hasClip('walk_forward'))) {
      return null;
    }
    const base = getBaseWorldXZ();
    if (pointBlocked(base.x, base.z, descriptor.walkBounds, obstacles, animalRadius)) {
      return null;
    }
    const baseFloorY = getFloorY(base.x, base.z);
    for (const dist of PROBE_DISTANCES_METERS) {
      for (const offsetAngle of PROBE_ANGLE_OFFSETS) {
        const angle = authoredYaw + offsetAngle;
        const wx = base.x + Math.sin(angle) * dist;
        const wz = base.z + Math.cos(angle) * dist;
        if (!isWorldPointSafe(wx, wz)) continue;
        if (!hasClearLineOfSight(base, { x: wx, z: wz }, descriptor.walkBounds, obstacles, animalRadius)) {
          continue;
        }
        if (!hasContinuousFloor(base.x, base.z, wx, wz, baseFloorY, getFloorY)) {
          continue;
        }
        return { x: wx - base.x, z: wz - base.z };
      }
    }
    return null;
  };

  let patrolWaypoint = findPatrolWaypoint();
  let canTravel = patrolWaypoint !== null;

  const applyTransformToScene = (): void => {
    const base = getBaseWorldXZ();
    const wx = base.x + localOffsetX;
    const wz = base.z + localOffsetZ;
    const floorY = getFloorY(wx, wz);
    const targetVisualY = floorY + baseOffsetY - propGroup.position.y;
    visualGroup.position.set(authoredPos.x + localOffsetX, targetVisualY, authoredPos.z + localOffsetZ);
    visualGroup.rotation.y = currentYaw;
    const dy = targetVisualY - authoredBaseY;
    hitProxy.position.set(
      hitProxyBasePos.x + localOffsetX,
      hitProxyBasePos.y + dy,
      hitProxyBasePos.z + localOffsetZ,
    );
  };

  const staggerSec = (instanceIndex % 4) * 0.55;
  let phaseTimer = 0;
  let cycleCount = 0;
  let catPhase: CatPhase = 'seated_idle';
  let dogPhase: DogPhase = 'idle';
  let coquiPhase: CoquiPhase = 'idle';
  let wasReducedMotion = false;

  const currentPhaseLabel = (): string => {
    if (kind === 'cat') return catPhase;
    if (kind === 'dog') return dogPhase;
    return coquiPhase;
  };

  const resetStateToRest = (): void => {
    localOffsetX = 0;
    localOffsetZ = 0;
    currentYaw = authoredYaw;
    phaseTimer = 0;
    cycleCount = 0;
    catPhase = 'seated_idle';
    dogPhase = 'idle';
    coquiPhase = 'idle';
    playback.resetToRest();
    applyTransformToScene();
  };

  const advanceAlongTarget = (
    targetLocalX: number,
    targetLocalZ: number,
    simDt: number,
    rootDeltaLocalX: number,
    rootDeltaLocalZ: number,
  ): { readonly arrived: boolean; readonly blocked: boolean } => {
    const dx = targetLocalX - localOffsetX;
    const dz = targetLocalZ - localOffsetZ;
    const dist = Math.hypot(dx, dz);
    if (dist <= WAYPOINT_ARRIVAL_EPSILON) {
      localOffsetX = targetLocalX;
      localOffsetZ = targetLocalZ;
      return { arrived: true, blocked: false };
    }

    const desiredYaw = Math.atan2(dx, dz);
    currentYaw += shortestAngleDiff(currentYaw, desiredYaw) * Math.min(1, simDt * 8);

    const activeName = playback.currentClipName;
    let stepWorldX = 0;
    let stepWorldZ = 0;

    if (playback.isRootMotionClip(activeName)) {
      const sinY = Math.sin(currentYaw);
      const cosY = Math.cos(currentYaw);
      stepWorldX = (rootDeltaLocalX * cosY + rootDeltaLocalZ * sinY) * scale;
      stepWorldZ = (-rootDeltaLocalX * sinY + rootDeltaLocalZ * cosY) * scale;
    } else if (activeName === 'walk' || activeName === 'trot') {
      const speed = activeName === 'trot' ? trotSpeedWorld : walkSpeedWorld;
      const stepDist = Math.min(dist, speed * simDt);
      stepWorldX = (dx / dist) * stepDist;
      stepWorldZ = (dz / dist) * stepDist;
    }

    if (Math.hypot(stepWorldX, stepWorldZ) <= 1e-6) {
      return { arrived: false, blocked: false };
    }

    const base = getBaseWorldXZ();
    const nextLocalX = localOffsetX + stepWorldX;
    const nextLocalZ = localOffsetZ + stepWorldZ;
    const nextWorldX = base.x + nextLocalX;
    const nextWorldZ = base.z + nextLocalZ;
    const curWorldX = base.x + localOffsetX;
    const curWorldZ = base.z + localOffsetZ;

    if (
      !isWorldPointSafe(nextWorldX, nextWorldZ) ||
      !hasClearLineOfSight(
        { x: curWorldX, z: curWorldZ },
        { x: nextWorldX, z: nextWorldZ },
        descriptor.walkBounds,
        obstacles,
        animalRadius,
      )
    ) {
      return { arrived: false, blocked: true };
    }

    localOffsetX = nextLocalX;
    localOffsetZ = nextLocalZ;
    const remaining = Math.hypot(targetLocalX - localOffsetX, targetLocalZ - localOffsetZ);
    return { arrived: remaining <= WAYPOINT_ARRIVAL_EPSILON, blocked: false };
  };

  const catWalkClip = playback.hasClip('walk')
    ? 'walk'
    : playback.hasClip('walk_forward')
      ? 'walk_forward'
      : null;

  const stepCat = (simDt: number, rootDeltaLocalX: number, rootDeltaLocalZ: number): void => {
    const idleHold = cycleCount === 0 ? 1.4 + staggerSec : 2.0 + staggerSec;
    if (catPhase === 'seated_idle') {
      if (phaseTimer < idleHold) return;
      phaseTimer = 0;
      if (canTravel && patrolWaypoint && catWalkClip) {
        catPhase = 'walk_out';
        playback.moveTo(catWalkClip);
      } else if (playback.hasClip('stand') && playback.hasClip('stand_up') && playback.hasClip('sit_down')) {
        catPhase = 'standing_pause';
        playback.moveTo('stand');
      } else if (playback.hasClip('meow')) {
        catPhase = 'seated_gesture';
        playback.moveTo('meow');
      }
      return;
    }

    if (catPhase === 'walk_out') {
      const clipName = playback.currentClipName;
      if (clipName !== 'walk' && clipName !== 'trot' && clipName !== 'walk_forward' && clipName !== 'trot_forward') {
        return;
      }
      if (!patrolWaypoint) {
        catPhase = 'stand_origin';
        phaseTimer = 0;
        if (playback.hasClip('stand')) playback.moveTo('stand');
        return;
      }
      const res = advanceAlongTarget(
        patrolWaypoint.x,
        patrolWaypoint.z,
        simDt,
        rootDeltaLocalX,
        rootDeltaLocalZ,
      );
      const rootClipDone =
        playback.isRootMotionClip(clipName) &&
        playback.action !== null &&
        playback.action.time >= playback.getClipDuration(clipName) - 1e-4;
      if (res.arrived || res.blocked || rootClipDone) {
        catPhase = 'stand_waypoint';
        phaseTimer = 0;
        if (playback.hasClip('stand')) {
          playback.moveTo('stand');
        } else {
          playback.moveTo('idle');
        }
      }
      return;
    }

    if (catPhase === 'stand_waypoint') {
      if (phaseTimer < 1.1) return;
      phaseTimer = 0;
      if (catWalkClip) {
        catPhase = 'walk_back';
        playback.moveTo(catWalkClip);
      } else {
        catPhase = 'sit_to_idle';
        playback.moveTo('idle');
      }
      return;
    }

    if (catPhase === 'walk_back') {
      const clipName = playback.currentClipName;
      if (clipName !== 'walk' && clipName !== 'trot' && clipName !== 'walk_forward' && clipName !== 'trot_forward') {
        return;
      }
      const res = advanceAlongTarget(0, 0, simDt, rootDeltaLocalX, rootDeltaLocalZ);
      const rootClipDone =
        playback.isRootMotionClip(clipName) &&
        playback.action !== null &&
        playback.action.time >= playback.getClipDuration(clipName) - 1e-4;
      if (res.arrived || res.blocked || rootClipDone) {
        catPhase = 'stand_origin';
        phaseTimer = 0;
        if (playback.hasClip('stand')) {
          playback.moveTo('stand');
        } else {
          catPhase = 'sit_to_idle';
          playback.moveTo('idle');
        }
      }
      return;
    }

    if (catPhase === 'stand_origin') {
      currentYaw += shortestAngleDiff(currentYaw, authoredYaw) * Math.min(1, simDt * 8);
      if (phaseTimer < 0.8) return;
      phaseTimer = 0;
      catPhase = 'sit_to_idle';
      playback.moveTo('idle');
      return;
    }

    if (catPhase === 'standing_pause') {
      if (playback.currentClipName !== 'stand') return;
      if (phaseTimer < 1.6) return;
      phaseTimer = 0;
      catPhase = 'sit_to_idle';
      playback.moveTo('idle');
      return;
    }

    if (catPhase === 'sit_to_idle') {
      currentYaw += shortestAngleDiff(currentYaw, authoredYaw) * Math.min(1, simDt * 8);
      if (playback.currentClipName !== 'idle') return;
      currentYaw = authoredYaw;
      phaseTimer = 0;
      cycleCount += 1;
      const gestureClip = cycleCount % 2 === 1 ? 'tail_flick' : 'meow';
      if (playback.hasClip(gestureClip)) {
        catPhase = 'seated_gesture';
        playback.moveTo(gestureClip);
      } else {
        catPhase = 'seated_idle';
      }
      return;
    }

    // catPhase === 'seated_gesture'
    if (phaseTimer < 2.2) return;
    phaseTimer = 0;
    catPhase = 'seated_idle';
    playback.moveTo('idle');
  };

  const stepDog = (simDt: number, rootDeltaLocalX: number, rootDeltaLocalZ: number): void => {
    const idleHold = cycleCount === 0 ? 1.0 + staggerSec : 1.5 + staggerSec;
    if (dogPhase === 'idle') {
      if (phaseTimer < idleHold) return;
      phaseTimer = 0;
      if (playback.hasClip('wag')) {
        dogPhase = 'wag_start';
        playback.moveTo('wag');
      } else if (canTravel && patrolWaypoint && playback.hasClip('walk')) {
        dogPhase = 'walk_out';
        playback.moveTo('walk');
      } else if (playback.hasClip('sniff')) {
        dogPhase = 'sniff_spot';
        playback.moveTo('sniff');
      }
      return;
    }

    if (dogPhase === 'wag_start') {
      if (phaseTimer < 1.8) return;
      phaseTimer = 0;
      if (canTravel && patrolWaypoint && playback.hasClip('walk')) {
        dogPhase = 'walk_out';
        playback.moveTo('walk');
      } else if (playback.hasClip('sniff')) {
        dogPhase = 'sniff_spot';
        playback.moveTo('sniff');
      } else {
        dogPhase = 'idle';
        playback.moveTo('idle');
      }
      return;
    }

    if (dogPhase === 'walk_out') {
      if (!patrolWaypoint) {
        dogPhase = 'idle';
        playback.moveTo('idle');
        return;
      }
      const res = advanceAlongTarget(
        patrolWaypoint.x,
        patrolWaypoint.z,
        simDt,
        rootDeltaLocalX,
        rootDeltaLocalZ,
      );
      if (res.arrived || res.blocked) {
        phaseTimer = 0;
        if (playback.hasClip('sniff')) {
          dogPhase = 'sniff_waypoint';
          playback.moveTo('sniff');
        } else {
          dogPhase = 'walk_back';
          playback.moveTo('walk');
        }
      }
      return;
    }

    if (dogPhase === 'sniff_waypoint') {
      if (phaseTimer < 2.4) return;
      phaseTimer = 0;
      dogPhase = 'walk_back';
      playback.moveTo('walk');
      return;
    }

    if (dogPhase === 'walk_back') {
      const res = advanceAlongTarget(0, 0, simDt, rootDeltaLocalX, rootDeltaLocalZ);
      if (res.arrived || res.blocked) {
        phaseTimer = 0;
        if (playback.hasClip('wag')) {
          dogPhase = 'wag_end';
          playback.moveTo('wag');
        } else {
          dogPhase = 'idle';
          cycleCount += 1;
          playback.moveTo('idle');
        }
      }
      return;
    }

    if (dogPhase === 'wag_end') {
      currentYaw += shortestAngleDiff(currentYaw, authoredYaw) * Math.min(1, simDt * 8);
      if (phaseTimer < 1.8) return;
      currentYaw = authoredYaw;
      phaseTimer = 0;
      cycleCount += 1;
      dogPhase = 'idle';
      playback.moveTo('idle');
      return;
    }

    // dogPhase === 'sniff_spot'
    if (phaseTimer < 2.4) return;
    phaseTimer = 0;
    cycleCount += 1;
    dogPhase = 'idle';
    playback.moveTo('idle');
  };

  const stepCoqui = (): void => {
    const idleHold = cycleCount === 0 ? 1.2 + staggerSec : 1.5 + staggerSec;
    if (coquiPhase === 'idle') {
      if (phaseTimer < idleHold) return;
      phaseTimer = 0;
      if (playback.hasClip('call')) {
        coquiPhase = 'call';
        playback.moveTo('call');
      } else if (playback.hasClip('hop')) {
        coquiPhase = 'hop';
        playback.moveTo('hop');
      }
      return;
    }

    if (coquiPhase === 'call') {
      const dur = Math.max(1.8, playback.getClipDuration('call'));
      if (phaseTimer < dur) return;
      phaseTimer = 0;
      coquiPhase = 'idle_mid';
      if (playback.hasClip('idle')) playback.moveTo('idle');
      return;
    }

    if (coquiPhase === 'idle_mid') {
      if (phaseTimer < 1.0) return;
      phaseTimer = 0;
      if (playback.hasClip('hop')) {
        coquiPhase = 'hop';
        playback.moveTo('hop');
      } else {
        cycleCount += 1;
        coquiPhase = 'idle';
      }
      return;
    }

    if (coquiPhase === 'hop') {
      const dur = Math.max(1.4, playback.getClipDuration('hop'));
      if (phaseTimer < dur) return;
      phaseTimer = 0;
      if (playback.hasClip('listen')) {
        coquiPhase = 'listen';
        playback.moveTo('listen');
      } else {
        cycleCount += 1;
        coquiPhase = 'idle';
        if (playback.hasClip('idle')) playback.moveTo('idle');
      }
      return;
    }

    // coquiPhase === 'listen'
    if (phaseTimer < 1.8) return;
    phaseTimer = 0;
    cycleCount += 1;
    coquiPhase = 'idle';
    if (playback.hasClip('idle')) playback.moveTo('idle');
  };

  applyTransformToScene();

  return {
    id: spec.id,
    kind,
    playback,
    supportAnchored,
    get canTravel(): boolean {
      return canTravel;
    },
    get patrolWaypoint(): { readonly x: number; readonly z: number } | null {
      return patrolWaypoint;
    },
    update(simDt: number, reducedMotion: boolean): void {
      if (disposed) return;
      if (reducedMotion) {
        if (!wasReducedMotion) {
          wasReducedMotion = true;
          resetStateToRest();
        }
        return;
      }
      wasReducedMotion = false;
      if (!propGroup.visible) return;
      const dt = Number.isFinite(simDt) && simDt > 0 ? simDt : 0;
      if (dt <= 0) return;

      const { rootDeltaLocalX, rootDeltaLocalZ } = playback.update(dt);
      phaseTimer += dt;

      if (kind === 'cat') {
        stepCat(dt, rootDeltaLocalX, rootDeltaLocalZ);
      } else if (kind === 'dog') {
        stepDog(dt, rootDeltaLocalX, rootDeltaLocalZ);
      } else {
        stepCoqui();
      }

      applyTransformToScene();
    },
    resetToRest(): void {
      if (disposed) return;
      resetStateToRest();
    },
    syncBaseOrigin(): void {
      if (disposed) return;
      patrolWaypoint = findPatrolWaypoint();
      canTravel = patrolWaypoint !== null;
      if (!canTravel && (localOffsetX !== 0 || localOffsetZ !== 0)) {
        resetStateToRest();
      } else {
        applyTransformToScene();
      }
    },
    getLocalOffset(): StageVec3 {
      const base = getBaseWorldXZ();
      const wx = base.x + localOffsetX;
      const wz = base.z + localOffsetZ;
      return {
        x: localOffsetX,
        y: getFloorY(wx, wz) - getFloorY(base.x, base.z),
        z: localOffsetZ,
      };
    },
    getWorldPosition(): StageVec3 {
      const base = getBaseWorldXZ();
      const wx = base.x + localOffsetX;
      const wz = base.z + localOffsetZ;
      return {
        x: wx,
        y: getFloorY(wx, wz) + baseOffsetY,
        z: wz,
      };
    },
    getCurrentFloorY(): number {
      const base = getBaseWorldXZ();
      return getFloorY(base.x + localOffsetX, base.z + localOffsetZ);
    },
    getStateSnapshot(): AnimalPropStateSnapshot {
      const base = getBaseWorldXZ();
      const wx = base.x + localOffsetX;
      const wz = base.z + localOffsetZ;
      const floorY = getFloorY(wx, wz);
      return {
        id: spec.id,
        kind,
        phase: currentPhaseLabel(),
        clipName: playback.currentClipName,
        queuedDestination: playback.queuedDestination,
        canTravel,
        supportAnchored,
        worldPosition: { x: wx, y: floorY + baseOffsetY, z: wz },
        yaw: currentYaw,
        localOffset: { x: localOffsetX, y: floorY - getFloorY(base.x, base.z), z: localOffsetZ },
      };
    },
    dispose(): void {
      if (disposed) return;
      disposed = true;
      playback.dispose();
    },
  };
}
