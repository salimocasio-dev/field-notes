import * as THREE from 'three';
import type {
  StageCameraConfig,
  StageCameraState,
  StageSceneShell,
  StageVec3,
  StageWalkBounds,
  TownRoomCorner,
  TownStageTurnMode,
  TownStageZoomStep,
} from './types.ts';

const CORNER_SEQUENCE: readonly TownRoomCorner[] = ['se', 'sw', 'nw', 'ne'];

const CORNER_YAW: Readonly<Record<TownRoomCorner, number>> = {
  se: Math.PI / 4,
  sw: -Math.PI / 4,
  nw: -(3 * Math.PI) / 4,
  ne: (3 * Math.PI) / 4,
};

const Y_AXIS = new THREE.Vector3(0, 1, 0);
/** How much of the scene camera's rise over its aim the porch keeps on a portrait screen. */
const PORTRAIT_PORCH_RISE = 0.86;
const FADE_DOWN_SEC = 0.075;
const FADE_UP_SEC = 0.105;
const FADE_TOTAL_SEC = FADE_DOWN_SEC + FADE_UP_SEC;
const FADE_MIN_OPACITY = 0.55;

export function shortestAngleDiff(from: number, to: number): number {
  let diff = (to - from + Math.PI) % (Math.PI * 2);
  if (diff < 0) diff += Math.PI * 2;
  return diff - Math.PI;
}

/**
 * Hysteresis-guarded corner suggestion from player world coordinates `(worldX, worldZ)`.
 * Keeps a wide center dead-zone (`|nx| < 0.42 && |nz| < 0.42`) and a `0.52` quadrant
 * threshold so walking near the room center never triggers corner flicker.
 */
export function suggestCornerForPlayer(
  worldX: number,
  worldZ: number,
  walkBounds: StageWalkBounds,
  currentCorner: TownRoomCorner,
): TownRoomCorner {
  const cx = (walkBounds.minX + walkBounds.maxX) * 0.5;
  const cz = (walkBounds.minZ + walkBounds.maxZ) * 0.5;
  const hw = Math.max(0.5, (walkBounds.maxX - walkBounds.minX) * 0.5);
  const hd = Math.max(0.5, (walkBounds.maxZ - walkBounds.minZ) * 0.5);

  const nx = (worldX - cx) / hw;
  const nz = (worldZ - cz) / hd;

  if (Math.abs(nx) < 0.42 && Math.abs(nz) < 0.42) {
    return currentCorner;
  }

  const threshold = 0.52;
  const keepCurrent =
    currentCorner === 'se'
      ? nx < threshold && nz < threshold
      : currentCorner === 'sw'
        ? nx > -threshold && nz < threshold
        : currentCorner === 'nw'
          ? nx > -threshold && nz > -threshold
          : nx < threshold && nz > -threshold;

  if (keepCurrent) {
    return currentCorner;
  }

  if (nz >= threshold) {
    return nx >= 0 ? 'nw' : 'ne';
  }
  if (nz <= -threshold) {
    return nx >= 0 ? 'sw' : 'se';
  }
  if (nx >= threshold) {
    return nz > 0 ? 'nw' : 'sw';
  }
  return nz > 0 ? 'ne' : 'se';
}

export interface CameraUpdateInputs {
  readonly mode: 'follow' | 'focus' | 'overview';
  readonly playerPos: StageVec3;
  readonly focusTargetPos: StageVec3 | null;
  readonly walkBounds: StageWalkBounds;
  readonly sceneCamera: StageCameraConfig;
  readonly frontPorch?: boolean;
  readonly interior?: StageSceneShell | undefined;
  readonly reducedMotion: boolean;
}

// Leave room for the player's hit box and a guided prop side by side. Moving
// the look point alone can't separate subjects that share a line of sight.
function guidedYawOffset(yaw: number, player: StageVec3, target: StageVec3): number {
  const dx = player.x - target.x;
  const dz = player.z - target.z;
  const distance = Math.hypot(dx, dz);
  if (distance < 0.01) return 0;
  const angle = shortestAngleDiff(yaw, Math.atan2(dx, dz));
  // Allow 0.3 m for the player and 0.75 m for the prop and tap margin.
  const clearance = Math.asin(Math.min(1, 1.05 / distance));
  const turn = THREE.MathUtils.clamp(clearance - Math.abs(angle), 0, Math.PI / 6);
  return angle < 0 ? turn : -turn;
}

export class TownCameraController {
  private corner: TownRoomCorner = 'se';
  private zoomStep: TownStageZoomStep = 2;
  private turnMode: TownStageTurnMode = 'quarter_turn_fade';
  private freeOrbitEnabled: boolean;
  private cornerPinnedByUser = false;
  private zoomPinnedByUser = false;

  private supportsCornerTurn = true;
  private currentYaw = CORNER_YAW.se;
  private targetYaw = CORNER_YAW.se;
  private pendingCornerSnap = false;
  private orbitYawOffset = 0;
  private orbitPitchOffset = 0;

  private fadeElapsedSec = FADE_TOTAL_SEC;
  private fadeOpacity = 1;

  private readonly currentPos = new THREE.Vector3(6.2, 5.8, 6.2);
  private readonly currentLook = new THREE.Vector3(0, 0.9, 0);

  constructor(options?: {
    readonly turnMode?: TownStageTurnMode | undefined;
    readonly freeOrbitEnabled?: boolean | undefined;
  }) {
    if (options?.turnMode) {
      this.turnMode = options.turnMode;
    }
    this.freeOrbitEnabled = options?.freeOrbitEnabled ?? true;
  }

  resetForScene(sceneCamera: StageCameraConfig): void {
    this.supportsCornerTurn = sceneCamera.supportsCornerTurn;
    this.corner = 'se';
    this.cornerPinnedByUser = false;
    this.zoomPinnedByUser = false;
    this.zoomStep = 2;
    this.orbitYawOffset = 0;
    this.orbitPitchOffset = 0;
    this.targetYaw = this.supportsCornerTurn ? CORNER_YAW.se : 0;
    this.currentYaw = this.targetYaw;
    this.pendingCornerSnap = false;
    this.fadeOpacity = 1;
    this.fadeElapsedSec = FADE_TOTAL_SEC;
  }

  setCorner(corner: TownRoomCorner, pin = false, reducedMotion = false): boolean {
    const newlyPinned = pin && !this.cornerPinnedByUser;
    if (pin) {
      this.cornerPinnedByUser = true;
    }
    if (!this.supportsCornerTurn) {
      this.targetYaw = 0;
      this.currentYaw = 0;
      this.pendingCornerSnap = false;
      this.fadeOpacity = 1;
      this.fadeElapsedSec = FADE_TOTAL_SEC;
      return false;
    }
    // Pinning the current corner also clears automatic guidance framing.
    if (this.corner === corner) return newlyPinned;
    this.corner = corner;
    this.targetYaw = CORNER_YAW[corner];

    if (reducedMotion) {
      this.currentYaw = this.targetYaw;
      this.pendingCornerSnap = false;
      this.fadeOpacity = 1;
      this.fadeElapsedSec = FADE_TOTAL_SEC;
      return true;
    }

    if (this.turnMode === 'quarter_turn_fade') {
      this.pendingCornerSnap = true;
      this.fadeElapsedSec = 0;
      this.fadeOpacity = 1;
    } else {
      this.pendingCornerSnap = false;
      this.fadeOpacity = 1;
      this.fadeElapsedSec = FADE_TOTAL_SEC;
    }
    return true;
  }

  cycleCorner(step: 1 | -1 = 1, reducedMotion = false): TownRoomCorner {
    const idx = CORNER_SEQUENCE.indexOf(this.corner);
    const nextIdx = (idx + step + CORNER_SEQUENCE.length) % CORNER_SEQUENCE.length;
    const nextCorner = CORNER_SEQUENCE[nextIdx] ?? 'se';
    this.setCorner(nextCorner, true, reducedMotion);
    return this.corner;
  }

  setZoomStep(step: TownStageZoomStep, pin = false): boolean {
    if (pin) {
      this.zoomPinnedByUser = true;
    }
    if (this.zoomStep === step) return false;
    this.zoomStep = step;
    return true;
  }

  toggleZoomStep(): TownStageZoomStep {
    const next: TownStageZoomStep = this.zoomStep === 1 ? 2 : 1;
    this.setZoomStep(next, true);
    return this.zoomStep;
  }

  setTurnMode(mode: TownStageTurnMode): void {
    this.turnMode = mode;
    this.pendingCornerSnap = false;
    this.fadeOpacity = 1;
    this.fadeElapsedSec = FADE_TOTAL_SEC;
    if (mode === 'quarter_turn_fade') {
      this.currentYaw = this.targetYaw;
    }
  }

  setFreeOrbitEnabled(enabled: boolean): void {
    this.freeOrbitEnabled = enabled;
    if (!enabled) {
      this.orbitYawOffset = 0;
      this.orbitPitchOffset = 0;
    }
  }

  applyOrbitDrag(dx: number, dy: number): boolean {
    if (!this.freeOrbitEnabled) return false;
    this.orbitYawOffset = Math.max(-0.65, Math.min(0.65, this.orbitYawOffset - dx * 0.0045));
    this.orbitPitchOffset = Math.max(-0.25, Math.min(0.35, this.orbitPitchOffset + dy * 0.003));
    return true;
  }

  evaluateAutoCorner(
    playerPos: StageVec3,
    walkBounds: StageWalkBounds,
    reducedMotion: boolean,
  ): boolean {
    if (!this.supportsCornerTurn || this.cornerPinnedByUser) {
      return false;
    }
    const next = suggestCornerForPlayer(playerPos.x, playerPos.z, walkBounds, this.corner);
    if (next === this.corner) return false;
    return this.setCorner(next, false, reducedMotion);
  }

  // coqui-house-3d: computeDesiredCamera. The stage contract calls its
  // close-up mode "focus" and also allows a pinned overview via zoom step 1.
  private computeDesired(
    camera: THREE.PerspectiveCamera,
    inputs: CameraUpdateInputs,
  ): { pos: THREE.Vector3; look: THREE.Vector3 } {
    const { playerPos: player, focusTargetPos: target, walkBounds: bounds } = inputs;
    const aspect = Math.max(0.2, camera.aspect || 1.6);
    const portrait = aspect < 1;
    const boost = THREE.MathUtils.clamp(0.88 / aspect, 1, 1.65);
    const pitch = this.orbitPitchOffset;
    const close = inputs.mode === 'focus' && target !== null;
    const overview = !close && (inputs.mode === 'overview' || this.zoomStep === 1);
    const cx = (bounds.minX + bounds.maxX) / 2;
    const cz = (bounds.minZ + bounds.maxZ) / 2;
    const focus = new THREE.Vector3(cx, 0, cz);
    const follow = portrait ? 0.34 : 0.52;
    if (!overview) {
      const weight = portrait ? 0.48 : 0.42;
      const x = target ? THREE.MathUtils.lerp(player.x, target.x, weight) : THREE.MathUtils.lerp(cx, player.x, follow);
      const z = target ? THREE.MathUtils.lerp(player.z, target.z, weight) : THREE.MathUtils.lerp(cz, player.z, follow);
      const bias = target ? THREE.MathUtils.lerp(-0.15, 0.28, THREE.MathUtils.smoothstep(target.z, 1.7, 2.7))
        : portrait ? -0.55 : -0.3;
      focus.x = THREE.MathUtils.clamp(x, THREE.MathUtils.lerp(cx, bounds.minX, 0.72), THREE.MathUtils.lerp(cx, bounds.maxX, 0.72));
      focus.z = THREE.MathUtils.clamp(z + bias, THREE.MathUtils.lerp(cz, bounds.minZ, 0.75), THREE.MathUtils.lerp(cz, bounds.maxZ, 0.82));
    }

    // A single bounded distance adjustment keeps guidance calm. Orbit and
    // corner turns never feed back into distance or change the pitch.
    let zoom = 1;
    if (target && !overview) {
      const tanV = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)) / camera.zoom;
      const spanX = Math.max(Math.abs(player.x - focus.x), Math.abs(target.x - focus.x)) + 0.75;
      const spanZ = Math.max(Math.abs(player.z - focus.z), Math.abs(target.z - focus.z)) + 0.85;
      const distance = Math.max(spanX / Math.max(0.12, 0.78 * tanV * aspect), spanZ / Math.max(0.12, 0.58 * tanV));
      zoom = THREE.MathUtils.clamp(distance / (9.35 * boost), 1, portrait ? 1.48 : 1.42);
    }
    const offset = new THREE.Vector3();
    const look = focus.clone();
    if (inputs.frontPorch && !this.supportsCornerTurn && !close) {
      // Keep the facade upright and the central bay open between the columns.
      const { position, target: aim } = inputs.sceneCamera;
      // On a phone the camera comes down a little, so the line to the window alcove passes under
      // the porch eaves: whoever stands in the window shows to the top of their head.
      offset.set(0, (position.y - aim.y) * (portrait ? PORTRAIT_PORCH_RISE : 1) + pitch * 3, position.z - aim.z)
        .multiplyScalar(boost * (overview || portrait ? 1.12 : 1));
      if (!target) focus.x *= 0.5;
      focus.z = (focus.z + aim.z) / 2;
      look.set(focus.x, portrait ? 1.3 : aim.y, focus.z);
      focus.y = look.y;
    } else if (overview) {
      offset.set(0, 7.6 + pitch * 4, 9.2).multiplyScalar(boost);
      look.set(cx, portrait ? 0.9 : 0.85, cz - 0.55);
    } else if (close) {
      // Allow for a full-height appliance in a diagonal kitchen view.
      const diagonal = this.supportsCornerTurn && portrait;
      offset.set(0.4, 2.65 + pitch * 2, 3.8).multiplyScalar(diagonal ? boost * 1.2 : Math.min(1.32, boost));
      look.set(focus.x, player.y + (diagonal ? 0.52 : portrait ? 0.64 : 0.95), diagonal ? focus.z : focus.z - 0.35);
    } else {
      offset.set(0, 5.55 + pitch * 3, 7.55).multiplyScalar(boost);
      look.set(focus.x, portrait ? 0.92 : 0.96, focus.z - 0.3);
    }
    const guide = target && !overview && this.supportsCornerTurn && !this.cornerPinnedByUser
      ? guidedYawOffset(this.currentYaw + Math.atan2(offset.x, offset.z), player, target)
      : 0;
    if (inputs.interior && !overview && !close && camera.fov > 47) {
      // La sala uses a wider lens for its overview. Give follow mode the
      // same subject scale as the other rooms without changing that lens.
      offset.multiplyScalar(Math.tan(THREE.MathUtils.degToRad(23.5)) / Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)));
    }
    offset.sub(look.clone().sub(focus)).multiplyScalar(zoom)
      .applyAxisAngle(Y_AXIS, this.currentYaw + guide + this.orbitYawOffset);
    return { pos: offset.add(look), look };
  }

  snap(camera: THREE.PerspectiveCamera, inputs: CameraUpdateInputs): void {
    this.targetYaw = this.supportsCornerTurn ? CORNER_YAW[this.corner] : 0;
    this.currentYaw = this.targetYaw;
    this.pendingCornerSnap = false;
    this.fadeOpacity = 1;
    this.fadeElapsedSec = FADE_TOTAL_SEC;
    const { pos, look } = this.computeDesired(camera, inputs);
    this.currentPos.copy(pos);
    this.currentLook.copy(look);
    camera.position.copy(pos);
    camera.lookAt(look);
    camera.updateMatrixWorld();
  }

  update(camera: THREE.PerspectiveCamera, dt: number, inputs: CameraUpdateInputs): void {
    if (inputs.reducedMotion) {
      this.snap(camera, inputs);
      return;
    }

    let snappedThisFrame = false;

    if (this.turnMode === 'smooth_turn') {
      const yawDiff = shortestAngleDiff(this.currentYaw, this.targetYaw);
      const yawStep = 1 - Math.exp(-dt * 8.0);
      this.currentYaw += yawDiff * yawStep;
      this.pendingCornerSnap = false;
      this.fadeOpacity = 1;
    } else if (this.fadeElapsedSec < FADE_TOTAL_SEC) {
      this.fadeElapsedSec = Math.min(FADE_TOTAL_SEC, this.fadeElapsedSec + dt);
      if (this.fadeElapsedSec < FADE_DOWN_SEC) {
        const t = this.fadeElapsedSec / FADE_DOWN_SEC;
        this.fadeOpacity = 1 - (1 - FADE_MIN_OPACITY) * t;
      } else {
        if (this.pendingCornerSnap) {
          this.pendingCornerSnap = false;
          this.currentYaw = this.targetYaw;
          snappedThisFrame = true;
        }
        const t = Math.min(1, (this.fadeElapsedSec - FADE_DOWN_SEC) / FADE_UP_SEC);
        this.fadeOpacity = FADE_MIN_OPACITY + (1 - FADE_MIN_OPACITY) * t;
      }
    } else {
      if (this.pendingCornerSnap) {
        this.pendingCornerSnap = false;
        this.currentYaw = this.targetYaw;
        snappedThisFrame = true;
      }
      this.fadeOpacity = 1;
    }

    const { pos, look } = this.computeDesired(camera, inputs);
    if (snappedThisFrame) {
      this.currentPos.copy(pos);
      this.currentLook.copy(look);
    } else {
      const camLerp = 1 - Math.exp(-dt * 6.5);
      this.currentPos.lerp(pos, camLerp);
      this.currentLook.lerp(look, camLerp);
    }
    camera.position.copy(this.currentPos);
    camera.lookAt(this.currentLook);
    camera.updateMatrixWorld();
  }

  getState(): StageCameraState {
    return {
      corner: this.corner,
      zoomStep: this.zoomStep,
      turnMode: this.turnMode,
      freeOrbitEnabled: this.freeOrbitEnabled,
      cornerPinnedByUser: this.cornerPinnedByUser,
      zoomPinnedByUser: this.zoomPinnedByUser,
      fadeOpacity: Number(this.fadeOpacity.toFixed(4)),
      yawRadians: this.currentYaw,
      orbitYawOffset: this.orbitYawOffset,
      orbitPitchOffset: this.orbitPitchOffset,
      position: {
        x: this.currentPos.x,
        y: this.currentPos.y,
        z: this.currentPos.z,
      },
      target: {
        x: this.currentLook.x,
        y: this.currentLook.y,
        z: this.currentLook.z,
      },
    };
  }
}
