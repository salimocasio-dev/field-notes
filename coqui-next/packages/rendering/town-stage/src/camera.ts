import * as THREE from 'three';
import type {
  StageCameraConfig,
  StageCameraState,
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
  readonly reducedMotion: boolean;
}

export class TownCameraController {
  private corner: TownRoomCorner = 'se';
  private zoomStep: TownStageZoomStep = 2;
  private turnMode: TownStageTurnMode = 'quarter_turn_fade';
  private freeOrbitEnabled = false;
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
    if (options?.freeOrbitEnabled !== undefined) {
      this.freeOrbitEnabled = options.freeOrbitEnabled;
    }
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
    if (this.corner === corner) return false;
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

  private computeDesired(
    camera: THREE.PerspectiveCamera,
    inputs: CameraUpdateInputs,
  ): { pos: THREE.Vector3; look: THREE.Vector3 } {
    const aspect = Math.max(0.4, camera.aspect || 1.6);
    const isPortrait = aspect < 1;
    const portraitBoost = isPortrait ? Math.min(1.88, Math.max(1.0, 0.92 / aspect)) : 1.0;
    const effectiveYaw = this.currentYaw + (this.freeOrbitEnabled ? this.orbitYawOffset : 0);
    const effectivePitch = this.freeOrbitEnabled ? this.orbitPitchOffset : 0;

    const roomCenterX = (inputs.walkBounds.minX + inputs.walkBounds.maxX) * 0.5;
    const roomCenterZ = (inputs.walkBounds.minZ + inputs.walkBounds.maxZ) * 0.5;

    if (inputs.mode === 'focus' && inputs.focusTargetPos) {
      const tx = inputs.focusTargetPos.x;
      const ty = inputs.focusTargetPos.y;
      const tz = inputs.focusTargetPos.z;
      const focusX = inputs.playerPos.x * 0.35 + tx * 0.65;
      const focusZ = inputs.playerPos.z * 0.35 + tz * 0.65;
      const focusDist = 5.4 * portraitBoost;
      const focusHeight = (4.1 + effectivePitch * 2.4) * portraitBoost;
      const offset = new THREE.Vector3(0, focusHeight, focusDist).applyAxisAngle(Y_AXIS, effectiveYaw);
      const look = new THREE.Vector3(focusX, Math.max(0.65, ty * 0.5 + 0.55), focusZ);
      return {
        pos: look.clone().add(offset),
        look,
      };
    }

    const rawFocusX = inputs.focusTargetPos
      ? inputs.playerPos.x * 0.62 + inputs.focusTargetPos.x * 0.38
      : inputs.playerPos.x * (isPortrait ? 0.38 : 0.55) + roomCenterX * (isPortrait ? 0.62 : 0.45);
    const rawFocusZ = inputs.focusTargetPos
      ? inputs.playerPos.z * 0.62 + inputs.focusTargetPos.z * 0.38
      : inputs.playerPos.z * (isPortrait ? 0.38 : 0.55) + roomCenterZ * (isPortrait ? 0.62 : 0.45);
    const minFocusX = roomCenterX + (inputs.walkBounds.minX - roomCenterX) * 0.72;
    const maxFocusX = roomCenterX + (inputs.walkBounds.maxX - roomCenterX) * 0.72;
    const minFocusZ = roomCenterZ + (inputs.walkBounds.minZ - roomCenterZ) * 0.75;
    const maxFocusZ = roomCenterZ + (inputs.walkBounds.maxZ - roomCenterZ) * 0.82;
    const focusX = Math.max(minFocusX, Math.min(maxFocusX, rawFocusX));
    const focusZ = Math.max(minFocusZ, Math.min(maxFocusZ, rawFocusZ));

    if (!this.supportsCornerTurn) {
      const baseOffset = new THREE.Vector3(
        inputs.sceneCamera.position.x - inputs.sceneCamera.target.x,
        inputs.sceneCamera.position.y - inputs.sceneCamera.target.y,
        inputs.sceneCamera.position.z - inputs.sceneCamera.target.z,
      );
      const scale =
        inputs.mode === 'overview' || this.zoomStep === 1 ? 1.24 * portraitBoost : portraitBoost;
      baseOffset.multiplyScalar(scale);
      if (this.freeOrbitEnabled) {
        baseOffset.applyAxisAngle(Y_AXIS, this.orbitYawOffset);
        baseOffset.y += this.orbitPitchOffset * 2.8 * portraitBoost;
      }
      const look = new THREE.Vector3(
        inputs.focusTargetPos ? focusX : inputs.sceneCamera.target.x * 0.5 + focusX * 0.5,
        inputs.sceneCamera.target.y,
        inputs.focusTargetPos ? focusZ : inputs.sceneCamera.target.z * 0.5 + focusZ * 0.5,
      );
      return {
        pos: look.clone().add(baseOffset),
        look,
      };
    }

    if (inputs.mode === 'overview' || this.zoomStep === 1) {
      const dist = 9.4 * portraitBoost;
      const height = (7.6 + effectivePitch * 3.8) * portraitBoost;
      const offset = new THREE.Vector3(0, height, dist).applyAxisAngle(Y_AXIS, effectiveYaw);
      const look = new THREE.Vector3(roomCenterX, isPortrait ? 0.9 : 0.85, roomCenterZ - 0.4);
      return {
        pos: look.clone().add(offset),
        look,
      };
    }

    const followDist = 7.35 * portraitBoost;
    const followHeight = (5.45 + effectivePitch * 2.8) * portraitBoost;
    const offset = new THREE.Vector3(0, followHeight, followDist).applyAxisAngle(Y_AXIS, effectiveYaw);
    const lookZBias = inputs.focusTargetPos ? 0 : -0.22;
    const look = new THREE.Vector3(focusX, isPortrait ? 0.92 : 0.96, focusZ + lookZBias);
    return {
      pos: look.clone().add(offset),
      look,
    };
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
