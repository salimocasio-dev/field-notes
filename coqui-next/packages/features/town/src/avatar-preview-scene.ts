import type { CharacterAppearance, TownStageAssetResolver } from '@coqui/contracts';
import {
  buildFallbackCharacter,
  buildRiggedCharacter,
  DisposableRegistry,
  GlbAssetLoader,
  resetCharacterToIdle,
  resolveAtmosphereLighting,
  resolveCharacterBodyModelId,
  resolveCharacterHairModelId,
  resolveHairColor,
  shortestAngleDiff,
  updateCharacterAnimation,
  type RiggedCharacter,
} from '@coqui/town-stage';
import * as THREE from 'three';
import { attachAvatarPreviewParts } from './avatar-preview-parts.ts';
import { toStageAppearance, type CreatorDirection, type CreatorPose } from './creator-catalog.ts';

/** Yaw of each facing, in radians. The rig faces the camera at 0. */
const DIRECTION_YAW: Readonly<Record<CreatorDirection, number>> = {
  front: 0,
  right: Math.PI / 2,
  back: Math.PI,
  left: -Math.PI / 2,
};

const TWO_PI = Math.PI * 2;
const QUARTER_TURN = Math.PI / 2;

/** Nearest cardinal facing for a yaw in radians (matching `DIRECTION_YAW`). */
export function directionFromYaw(yaw: number): CreatorDirection {
  if (!Number.isFinite(yaw)) return 'front';
  const normalized = ((yaw % TWO_PI) + TWO_PI) % TWO_PI;
  const quadrant = Math.round(normalized / QUARTER_TURN) % 4;
  switch (quadrant) {
    case 1:
      return 'right';
    case 2:
      return 'back';
    case 3:
      return 'left';
    default:
      return 'front';
  }
}

const TURN_SECONDS = 0.3;
const MAX_DPR = 2;
const CAMERA_FOV_DEGREES = 26;
/** Half of the framed height in world units: the figure is about 1.6 tall with hair. */
const FRAME_HALF_HEIGHT = 0.9;
const FRAME_HALF_WIDTH = 0.62;
const FRAME_CENTER_Y = 0.8;
const CAMERA_ELEVATION = 0.34;

export type AvatarRenderer = THREE.WebGLRenderer;

export interface AvatarPreviewSceneOptions {
  readonly canvas: HTMLCanvasElement;
  readonly assets?: TownStageAssetResolver | undefined;
  /** Replaces the WebGL renderer, so tests can run without a GPU. Null means no WebGL. */
  readonly createRenderer?: ((canvas: HTMLCanvasElement) => AvatarRenderer | null) | undefined;
  readonly reducedMotion?: boolean | undefined;
}

export function createAvatarRenderer(canvas: HTMLCanvasElement): AvatarRenderer | null {
  try {
    return new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true });
  } catch {
    return null;
  }
}

function systemReducedMotion(): boolean {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return true;
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function requestNextFrame(callback: FrameRequestCallback): number | null {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return null;
  }
  const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (prefersReducedMotion) {
    return null;
  }
  return requestAnimationFrame(callback);
}

/**
 * Draws the player's avatar on a transparent canvas for the character creator. The figure is built
 * by the same town-stage builders the room stage uses, so what the learner picks is what walks the
 * house. No React: the loop and every per-frame value live here.
 */
export class AvatarPreviewScene {
  private readonly renderer: AvatarRenderer | null;
  private readonly scene = new THREE.Scene();
  private readonly camera = new THREE.PerspectiveCamera(CAMERA_FOV_DEGREES, 1, 0.1, 40);
  private readonly pivot = new THREE.Group();
  private readonly loader: GlbAssetLoader | null;
  private reducedMotion: boolean;

  private character: RiggedCharacter | null = null;
  private characterRegistry: DisposableRegistry | null = null;
  private buildToken = 0;

  private yaw = 0;
  private targetYaw = 0;
  private pose: CreatorPose = 'idle';
  private active = true;
  private disposed = false;
  private frameHandle: number | null = null;
  private lastTimeMs: number | null = null;
  private elapsedSec = 0;
  private width = 1;
  private height = 1;

  constructor(options: AvatarPreviewSceneOptions) {
    this.reducedMotion = options.reducedMotion ?? systemReducedMotion();
    this.renderer = (options.createRenderer ?? createAvatarRenderer)(options.canvas);
    this.loader =
      options.assets !== undefined ? new GlbAssetLoader({ assets: options.assets }) : null;

    if (this.renderer !== null) {
      this.renderer.setClearAlpha(0);
      this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
      this.renderer.toneMappingExposure = 1.04;
      this.renderer.setPixelRatio(1);
    }

    this.buildLights();
    this.scene.add(this.pivot);
    this.frameCamera();
  }

  get hasRenderer(): boolean {
    return this.renderer !== null;
  }

  /** Nearest cardinal facing for the figure's current yaw. */
  get facing(): CreatorDirection {
    return directionFromYaw(this.yaw);
  }

  private buildLights(): void {
    const lighting = resolveAtmosphereLighting('warm_interior_day', 'midday');
    const hemi = new THREE.HemisphereLight(lighting.hemiSky, lighting.hemiGround, lighting.hemiIntensity);
    const key = new THREE.DirectionalLight(lighting.keyColor, lighting.keyIntensity);
    key.position.set(1.6, 3.2, 3.4);
    const rim = new THREE.DirectionalLight(lighting.fillColor, lighting.fillIntensity * 2.2);
    rim.position.set(-2.4, 2.4, -2.6);
    this.scene.add(hemi, key, rim);
  }

  private frameCamera(): void {
    const aspect = this.width / this.height;
    this.camera.aspect = aspect;
    const halfFov = THREE.MathUtils.degToRad(CAMERA_FOV_DEGREES) / 2;
    const fitHeight = FRAME_HALF_HEIGHT / Math.tan(halfFov);
    const fitWidth = FRAME_HALF_WIDTH / (Math.tan(halfFov) * aspect);
    const distance = Math.max(fitHeight, fitWidth);
    this.camera.position.set(0, FRAME_CENTER_Y + CAMERA_ELEVATION, distance);
    this.camera.lookAt(0, FRAME_CENTER_Y - 0.04, 0);
    this.camera.updateProjectionMatrix();
  }

  /**
   * Rebuilds the figure for a new look and disposes the old one. The saved body and hair ids are
   * resolved to the shipped Meshy models exactly as the room stage resolves them. The plain figure
   * is the fallback only when there is no resolver or the body model genuinely fails to load; while
   * the models load nothing is shown, so the blocky figure never flashes.
   */
  setAppearance(appearance: CharacterAppearance): void {
    if (this.disposed) return;
    this.buildToken += 1;
    const token = this.buildToken;
    const loader = this.loader;
    const bodyModelId = resolveCharacterBodyModelId(appearance.bodyId);
    if (loader === null || bodyModelId === null) {
      this.installCharacter(appearance, null, null, null);
      return;
    }
    const hairModelId = resolveCharacterHairModelId(appearance.hairId);
    const ids = hairModelId === null ? [bodyModelId] : [bodyModelId, hairModelId];
    const settled = (): boolean => ids.every((id) => loader.has(id) || loader.hasFailed(id));
    const install = (): void => {
      const bodyGltf = loader.get(bodyModelId);
      this.installCharacter(
        appearance,
        bodyGltf,
        hairModelId === null ? null : loader.get(hairModelId),
        hairModelId,
      );
    };
    if (settled()) {
      install();
      return;
    }
    this.removeCharacter();
    this.requestRender();
    void loader
      .preload(ids)
      .catch(() => {})
      .then(() => {
        if (this.disposed || token !== this.buildToken) return;
        install();
      });
  }

  private installCharacter(
    appearance: CharacterAppearance,
    bodyGltf: ReturnType<GlbAssetLoader['get']>,
    hairGltf: ReturnType<GlbAssetLoader['get']>,
    hairModelId: string | null,
  ): void {
    this.removeCharacter();
    const registry = new DisposableRegistry();
    const stageAppearance = bodyGltf !== null ? toStageAppearance(appearance) : appearance;
    const rig =
      bodyGltf !== null
        ? buildRiggedCharacter(
            bodyGltf,
            hairGltf,
            hairModelId ?? 'hair_short_messy',
            resolveHairColor(stageAppearance.hairColorId),
            registry,
            false,
            // The room's look goes with it, mapped to the stage ids exactly as the room maps them,
            // so the real body shows the picked skin tone, top and bottom colours and gear the
            // same way it walks the house.
            stageAppearance,
          )
        : buildFallbackCharacter(appearance, registry);
    // Without the real models the plain figure still shows the hair, outfit and gear picked.
    if (bodyGltf === null) attachAvatarPreviewParts(rig, appearance, registry);
    this.pivot.add(rig.root);
    this.character = rig;
    this.characterRegistry = registry;
    this.pivot.rotation.y = this.yaw;
    this.poseNow(0);
    this.requestRender();
  }

  private removeCharacter(): void {
    if (this.character !== null) this.pivot.remove(this.character.root);
    this.characterRegistry?.disposeAll();
    this.character = null;
    this.characterRegistry = null;
  }

  /** Turns to a facing: tweens about 300 ms, or snaps under reduced motion. */
  setDirection(direction: CreatorDirection): void {
    if (this.disposed) return;
    const next = DIRECTION_YAW[direction];
    // Keep the target on the shortest way round from where the figure is now.
    this.targetYaw = this.yaw + shortestAngleDiff(this.yaw, next);
    if (this.reducedMotion) {
      this.yaw = this.targetYaw;
      this.pivot.rotation.y = this.yaw;
    }
    this.requestRender();
  }

  setPose(pose: CreatorPose): void {
    if (this.disposed) return;
    this.pose = pose;
    this.poseNow(0);
    this.requestRender();
  }

  /** Follows the reduced-motion setting without rebuilding anything: snaps the turn and stills the figure. */
  setReducedMotion(reducedMotion: boolean): void {
    if (this.disposed || this.reducedMotion === reducedMotion) return;
    this.reducedMotion = reducedMotion;
    if (reducedMotion) {
      this.yaw = this.targetYaw;
      this.pivot.rotation.y = this.yaw;
    }
    this.poseNow(0);
    this.requestRender();
  }

  /** Drag: turns the figure by this many radians right away. */
  rotateBy(deltaYaw: number): void {
    if (this.disposed) return;
    this.yaw += deltaYaw;
    this.targetYaw = this.yaw;
    this.pivot.rotation.y = this.yaw;
    this.requestRender();
  }

  resize(width: number, height: number, devicePixelRatio: number): void {
    if (this.disposed) return;
    this.width = Math.max(1, Math.floor(width));
    this.height = Math.max(1, Math.floor(height));
    this.renderer?.setPixelRatio(Math.min(MAX_DPR, Math.max(1, devicePixelRatio)));
    this.renderer?.setSize(this.width, this.height, false);
    this.frameCamera();
    this.requestRender();
  }

  setActive(active: boolean): void {
    if (this.disposed || this.active === active) return;
    this.active = active;
    if (active) {
      this.lastTimeMs = null;
      this.requestRender();
    } else {
      this.cancelFrame();
    }
  }

  private poseNow(dt: number): void {
    if (this.character === null) return;
    if (this.reducedMotion) resetCharacterToIdle(this.character);
    updateCharacterAnimation(
      this.character,
      dt,
      this.elapsedSec,
      this.pose === 'walk' && !this.reducedMotion ? 'walk' : 'idle',
      0,
      this.reducedMotion,
    );
  }

  private cancelFrame(): void {
    if (this.frameHandle !== null) {
      cancelAnimationFrame(this.frameHandle);
      this.frameHandle = null;
    }
  }

  /** Draws once now, and keeps drawing frames while the figure moves and the view is active. */
  private requestRender(): void {
    if (this.disposed || !this.active) return;
    this.renderNow();
    this.scheduleFrame();
  }

  private scheduleFrame(): void {
    if (this.disposed || !this.active || this.frameHandle !== null) return;
    this.frameHandle = requestNextFrame(this.tick);
  }

  private readonly tick = (timeMs: number): void => {
    this.frameHandle = null;
    if (this.disposed || !this.active) return;
    const dt = this.lastTimeMs === null ? 0.016 : Math.min(0.1, (timeMs - this.lastTimeMs) / 1000);
    this.lastTimeMs = timeMs;
    this.elapsedSec += dt;

    if (this.yaw !== this.targetYaw) {
      const step = 1 - Math.exp(-dt * (6 / TURN_SECONDS));
      const diff = this.targetYaw - this.yaw;
      this.yaw = Math.abs(diff) < 0.002 ? this.targetYaw : this.yaw + diff * step;
      this.pivot.rotation.y = this.yaw;
    }
    this.poseNow(dt);
    this.renderNow();
    // Idle breathing keeps the loop alive; the loop stops only when paused or disposed.
    this.scheduleFrame();
  };

  private renderNow(): void {
    if (this.renderer === null || this.disposed) return;
    this.renderer.render(this.scene, this.camera);
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.cancelFrame();
    this.removeCharacter();
    this.loader?.dispose();
    if (this.renderer !== null) {
      this.renderer.dispose();
      this.renderer.forceContextLoss();
    }
  }
}
