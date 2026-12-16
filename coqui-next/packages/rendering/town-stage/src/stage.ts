import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownPoint,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageFactory,
  type TownStageOptions,
  type TownStageQuality,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
  validateTownStageSnapshot,
} from '@coqui/contracts';
import * as THREE from 'three';
import { GuideBeacon, TapPulseRing } from './beacon.ts';
import { shortestAngleDiff, TownCameraController } from './camera.ts';
import { GlbAssetLoader } from './glb-loader.ts';
import { createBackdropTexture, DisposableRegistry } from './materials.ts';
import { OcclusionManager } from './occlusion.ts';
import { resolveAtmosphereLighting } from './palette.ts';
import {
  auditRoomLayout,
  AVATAR_RADIUS,
  findPath,
  pointBlocked,
  snapPointToWalkable,
} from './pathfinding.ts';
import {
  layoutPointToWorld,
  pickTargetAtScreenPos,
  projectTargetToScreen,
} from './raycast.ts';
import {
  resetCharacterToIdle,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from './rigging.ts';
import {
  buildSceneFromDescriptor,
  type BuiltScene,
  createFallbackSceneDescriptor,
} from './room-builder.ts';
import { SfxEngine } from './sfx-engine.ts';
import {
  type ActorState,
  AdaptiveDprController,
  collectSceneAssetIds,
  type DynamicItemEntry,
  measureStageRigDiagnostics,
  reconcileActorsState,
  reconcileDoorwaysState,
  reconcileItemsState,
  settleActiveWalksState,
} from './stage-helpers.ts';
import {
  MOBILE_STAGE_LIMITS,
  type StageBudgetStats,
  type StageCameraState,
  type StageLayoutAuditResult,
  type StageRigDiagnostics,
  type StageSceneDescriptor,
  type StageScreenProjection,
  type StageVec3,
  type ThreeTownStageController,
  type ThreeTownStageFactoryConfig,
  type ThreeTownStageRendererAdapter,
  type TownRoomCorner,
  type TownStageTurnMode,
  type TownStageZoomStep,
} from './types.ts';

const BASE_TONE_MAPPING_EXPOSURE = 1.04;

function requestNextAnimationFrame(callback: FrameRequestCallback): number | null {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return null;
  }
  const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (prefersReducedMotion) {
    return null;
  }
  return requestAnimationFrame(callback);
}

function isSystemReducedMotion(): boolean {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return false;
  }
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function validatedSnapshot(snapshot: TownStageSnapshot): TownStageSnapshot {
  const problems = validateTownStageSnapshot(snapshot);
  if (problems.length > 0) {
    throw new Error(`Invalid TownStage snapshot: ${problems.join(', ')}`);
  }
  return snapshot;
}

function createDefaultWebgl2Renderer(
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

export class ThreeTownStage implements ThreeTownStageController {
  private readonly mount: HTMLElement;
  private readonly config: ThreeTownStageFactoryConfig;
  private readonly quality: TownStageQuality;
  private viewport: TownStageViewport;
  private snapshot: TownStageSnapshot;

  private readonly listeners = new Set<(event: TownStageEvent) => void>();
  private readonly pendingStartupEvents: TownStageEvent[] = [];
  private startupMicrotaskScheduled = false;

  private renderer: ThreeTownStageRendererAdapter | null = null;
  private canvas: HTMLCanvasElement | null = null;
  private scene: THREE.Scene | null = null;
  private camera: THREE.PerspectiveCamera | null = null;
  private hemiLight: THREE.HemisphereLight | null = null;
  private keyLight: THREE.DirectionalLight | null = null;
  private fillLight: THREE.DirectionalLight | null = null;
  private backdropRegistry: DisposableRegistry | null = null;

  private readonly dprController: AdaptiveDprController;
  private readonly cameraController: TownCameraController;
  private readonly occlusionManager = new OcclusionManager();
  private readonly glbLoader: GlbAssetLoader;
  private readonly sfxEngine: SfxEngine | null;

  private beacon: GuideBeacon | null = null;
  private pulseRing: TapPulseRing | null = null;

  private roomRegistry: DisposableRegistry | null = null;
  private builtScene: BuiltScene | null = null;
  private currentDescriptor: StageSceneDescriptor | null = null;
  private readonly actors = new Map<string, ActorState>();
  private readonly dynamicItems = new Map<string, DynamicItemEntry>();
  private sceneMissing = false;
  private sceneLoadGen = 0;
  private loadingSceneId: string | null = null;

  private cameraModeOverride: 'follow' | 'focus' | 'overview' | null = null;
  private focusTargetOverride: TownStageTarget | null = null;

  private active = true;
  private disposed = false;
  private contextLost = false;
  private contextLostCount = 0;
  private roomSwitches = 0;
  private readonly defaultAntialias: boolean;
  private reducedMotionQuery: MediaQueryList | null = null;

  private rafId: number | null = null;
  private lastFrameMs = 0;
  private elapsedSec = 0;
  private currentFps = 60;
  private readonly fpsSamples: number[] = [];

  private pointerDownPos: { x: number; y: number } | null = null;
  private pointerLastPos: { x: number; y: number } | null = null;
  private pointerDragged = false;
  private readonly raycaster = new THREE.Raycaster();

  constructor(
    mount: HTMLElement,
    options: TownStageOptions,
    config: ThreeTownStageFactoryConfig = {},
  ) {
    this.mount = mount;
    this.config = config;
    this.snapshot = validatedSnapshot(options.initial);
    this.viewport = options.viewport;
    this.defaultAntialias = config.antialias ?? options.quality.maxPixelRatio > 1.5;
    this.quality = {
      maxPixelRatio: Math.min(
        MOBILE_STAGE_LIMITS.maxPixelRatio,
        Math.max(1, options.quality.maxPixelRatio || MOBILE_TOWN_STAGE_QUALITY.maxPixelRatio),
      ),
      shadows: false,
      floatEnvironmentMaps: false,
    };
    this.dprController = new AdaptiveDprController(this.viewport, this.quality);
    this.cameraController = new TownCameraController({
      turnMode: config.turnMode,
      freeOrbitEnabled: config.freeOrbitEnabled,
    });
    this.glbLoader = new GlbAssetLoader({
      assets: options.assets,
      maxConcurrentGlbs: config.maxConcurrentGlbs,
      loadGltf: config.loadGltf,
    });
    this.sfxEngine = config.sfxEnabled ? new SfxEngine() : null;
  }

  async initialize(): Promise<void> {
    if (this.disposed) return;

    const canvas = document.createElement('canvas');
    canvas.style.width = '100%';
    canvas.style.height = '100%';
    canvas.style.display = 'block';
    canvas.style.touchAction = 'none';

    const rendererOptions = {
      antialias: this.defaultAntialias,
      powerPreference: 'high-performance' as const,
    };
    const renderer = this.config.createRenderer
      ? this.config.createRenderer(canvas, rendererOptions)
      : createDefaultWebgl2Renderer(canvas, rendererOptions);

    if (!renderer) {
      this.queueStartupEvent({
        type: 'error',
        code: 'webglUnavailable',
        detail: 'WebGL2 rendering context unavailable for ThreeTownStage.',
      });
      return;
    }

    this.canvas = renderer.domElement;
    this.renderer = renderer;
    renderer.shadowMap.enabled = false;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = BASE_TONE_MAPPING_EXPOSURE;
    renderer.setPixelRatio(this.dprController.currentPixelRatio);
    renderer.setSize(
      Math.max(1, Math.round(this.viewport.width)),
      Math.max(1, Math.round(this.viewport.height)),
      false,
    );
    this.mount.appendChild(renderer.domElement);

    const scene = new THREE.Scene();
    this.scene = scene;

    const aspect = Math.max(0.2, this.viewport.width / Math.max(1, this.viewport.height));
    const camera = new THREE.PerspectiveCamera(44, aspect, 0.1, 120);
    this.camera = camera;

    const hemi = new THREE.HemisphereLight();
    const key = new THREE.DirectionalLight();
    key.position.set(8.5, 8.0, 7.5);
    key.castShadow = false;
    const fill = new THREE.DirectionalLight();
    fill.position.set(-6.0, 6.0, 4.0);
    fill.castShadow = false;
    scene.add(hemi, key, key.target, fill);
    this.hemiLight = hemi;
    this.keyLight = key;
    this.fillLight = fill;

    const beacon = new GuideBeacon();
    const pulseRing = new TapPulseRing();
    scene.add(beacon.group, pulseRing.mesh);
    this.beacon = beacon;
    this.pulseRing = pulseRing;

    this.bindEvents(renderer.domElement);

    const initGen = this.sceneLoadGen + 1;
    const loaded = await this.loadScene(this.snapshot, true);
    if (this.isDisposed() || initGen !== this.sceneLoadGen) return;

    if (loaded) {
      this.renderNow();
      this.scheduleLoopIfNeeded();
      this.queueStartupEvent({ type: 'ready', sceneId: this.snapshot.sceneId });
    }
  }

  private isDisposed(): boolean {
    return this.disposed;
  }

  private bindEvents(domElement: HTMLCanvasElement): void {
    domElement.addEventListener('webglcontextlost', this.handleContextLost);
    domElement.addEventListener('webglcontextrestored', this.handleContextRestored);
    domElement.addEventListener('pointerdown', this.handlePointerDown);
    if (typeof window !== 'undefined') {
      window.addEventListener('pointermove', this.handlePointerMove);
      window.addEventListener('pointerup', this.handlePointerUp);
      window.addEventListener('pointercancel', this.handlePointerCancel);
      if (typeof window.matchMedia === 'function') {
        this.reducedMotionQuery = window.matchMedia('(prefers-reduced-motion: reduce)');
        this.reducedMotionQuery.addEventListener('change', this.handleReducedMotionChange);
      }
    }
  }

  private unbindEvents(): void {
    if (this.canvas) {
      this.canvas.removeEventListener('webglcontextlost', this.handleContextLost);
      this.canvas.removeEventListener('webglcontextrestored', this.handleContextRestored);
      this.canvas.removeEventListener('pointerdown', this.handlePointerDown);
    }
    if (typeof window !== 'undefined') {
      window.removeEventListener('pointermove', this.handlePointerMove);
      window.removeEventListener('pointerup', this.handlePointerUp);
      window.removeEventListener('pointercancel', this.handlePointerCancel);
    }
    if (this.reducedMotionQuery) {
      this.reducedMotionQuery.removeEventListener('change', this.handleReducedMotionChange);
      this.reducedMotionQuery = null;
    }
  }

  private readonly handleReducedMotionChange = (): void => {
    if (this.disposed) return;
    if (this.isReducedMotion()) {
      this.settleActiveWalksForReducedMotion();
      this.syncCamera(true);
      this.updateOcclusion();
      this.renderNow();
      this.stopLoop();
    } else {
      this.scheduleLoopIfNeeded();
    }
  };

  private readonly handleContextLost = (event: Event): void => {
    event.preventDefault();
    this.contextLost = true;
    this.contextLostCount += 1;
    this.stopLoop();
    this.rejectAllActiveWalks('unreachable');
    this.emit({ type: 'contextLost' });
  };

  private readonly handleContextRestored = (): void => {
    this.contextLost = false;
    if (this.renderer && this.camera) {
      this.renderer.shadowMap.enabled = false;
      this.renderer.setPixelRatio(this.dprController.currentPixelRatio);
      this.renderer.setSize(
        Math.max(1, Math.round(this.viewport.width)),
        Math.max(1, Math.round(this.viewport.height)),
        false,
      );
      this.applyLighting();
      this.syncCamera(true);
      this.renderNow();
    }
    this.scheduleLoopIfNeeded();
    this.emit({ type: 'contextRestored' });
  };

  private readonly handlePointerDown = (event: PointerEvent): void => {
    if (this.disposed || this.contextLost || !this.canvas) return;
    if (event.target !== this.canvas) return;
    this.pointerDownPos = { x: event.clientX, y: event.clientY };
    this.pointerLastPos = { x: event.clientX, y: event.clientY };
    this.pointerDragged = false;
    void this.sfxEngine?.unlock();
  };

  private readonly handlePointerMove = (event: PointerEvent): void => {
    if (this.disposed || this.contextLost) return;
    if (!this.pointerDownPos || !this.pointerLastPos) return;
    const totalDist = Math.hypot(
      event.clientX - this.pointerDownPos.x,
      event.clientY - this.pointerDownPos.y,
    );
    if (totalDist > 6 || this.pointerDragged) {
      const dx = event.clientX - this.pointerLastPos.x;
      const dy = event.clientY - this.pointerLastPos.y;
      this.pointerDragged = true;
      if (this.cameraController.applyOrbitDrag(dx, dy)) {
        this.syncCamera(this.isReducedMotion());
        this.renderNow();
      }
      this.pointerLastPos = { x: event.clientX, y: event.clientY };
    }
  };

  private readonly handlePointerCancel = (): void => {
    this.pointerDownPos = null;
    this.pointerLastPos = null;
    this.pointerDragged = false;
  };

  private readonly handlePointerUp = (event: PointerEvent): void => {
    if (!this.pointerDownPos) return;
    const start = this.pointerDownPos;
    const wasDragged = this.pointerDragged;
    this.pointerDownPos = null;
    this.pointerLastPos = null;
    this.pointerDragged = false;

    if (this.disposed || this.contextLost || !this.canvas || !this.scene || !this.camera) return;
    const moveDist = Math.hypot(event.clientX - start.x, event.clientY - start.y);
    if (wasDragged || moveDist >= 10) return;

    const rect = this.canvas.getBoundingClientRect();
    const localX = rect.width > 0 ? event.clientX - rect.left : event.clientX;
    const localY = rect.height > 0 ? event.clientY - rect.top : event.clientY;
    const picked = this.pickAtScreenInternal(localX, localY);
    if (picked) {
      this.emit({
        type: 'tap',
        target: picked.target,
        point: picked.floorPoint,
      });
    }
  };

  private queueStartupEvent(event: TownStageEvent): void {
    this.pendingStartupEvents.push(event);
    this.scheduleStartupFlush();
  }

  private scheduleStartupFlush(): void {
    if (this.startupMicrotaskScheduled) return;
    this.startupMicrotaskScheduled = true;
    queueMicrotask(() => {
      this.startupMicrotaskScheduled = false;
      if (this.disposed || this.listeners.size === 0 || this.pendingStartupEvents.length === 0) {
        return;
      }
      const events = this.pendingStartupEvents.splice(0, this.pendingStartupEvents.length);
      for (const evt of events) {
        this.emit(evt);
      }
    });
  }

  subscribe(listener: (event: TownStageEvent) => void): () => void {
    const subscription = (event: TownStageEvent): void => {
      listener(event);
    };
    this.listeners.add(subscription);
    if (this.pendingStartupEvents.length > 0) {
      this.scheduleStartupFlush();
    }
    return () => {
      this.listeners.delete(subscription);
    };
  }

  private emit(event: TownStageEvent): void {
    for (const listener of [...this.listeners]) {
      listener(event);
    }
  }

  private isReducedMotion(): boolean {
    return this.snapshot.reducedMotion || isSystemReducedMotion();
  }

  private resolveDescriptor(snapshot: TownStageSnapshot): StageSceneDescriptor | null {
    if (this.config.sceneResolver) {
      return this.config.sceneResolver(snapshot.sceneId);
    }
    if (this.config.allowFallbackScene === false) {
      return null;
    }
    return createFallbackSceneDescriptor(snapshot.sceneId, snapshot);
  }

  private shouldPreloadGlbs(): boolean {
    return (
      this.config.loadGltf !== undefined ||
      (typeof WebGL2RenderingContext !== 'undefined' && this.config.createRenderer === undefined)
    );
  }

  private async loadScene(snapshot: TownStageSnapshot, isInitial: boolean): Promise<boolean> {
    if (!this.scene || !this.camera) return false;

    const myLoadGen = ++this.sceneLoadGen;
    this.loadingSceneId = snapshot.sceneId;

    const descriptor = this.resolveDescriptor(snapshot);
    if (!descriptor) {
      this.loadingSceneId = null;
      this.sceneMissing = true;
      const err: TownStageEvent = {
        type: 'error',
        code: 'sceneMissing',
        detail: `Scene "${snapshot.sceneId}" could not be resolved.`,
      };
      if (isInitial) {
        this.queueStartupEvent(err);
      } else {
        this.emit(err);
      }
      return false;
    }
    this.sceneMissing = false;

    this.rejectAllActiveWalks('unreachable');

    const assetIds = collectSceneAssetIds(descriptor, snapshot);
    if (assetIds.length > 0 && this.shouldPreloadGlbs()) {
      await this.glbLoader.preload(assetIds, (assetId, error) => {
        if (this.disposed || myLoadGen !== this.sceneLoadGen) return;
        const message = error instanceof Error ? error.message : String(error);
        const errEvt: TownStageEvent = {
          type: 'error',
          code: 'assetLoadFailed',
          detail: `Failed to load GLB "${assetId}": ${message}`,
        };
        if (isInitial) {
          this.queueStartupEvent(errEvt);
        } else {
          this.emit(errEvt);
        }
      });
      if (this.disposed || myLoadGen !== this.sceneLoadGen) {
        return false;
      }
    }

    this.clearSceneObjects();
    if (!isInitial) {
      this.roomSwitches += 1;
    }
    this.loadingSceneId = null;

    const reg = new DisposableRegistry();
    this.roomRegistry = reg;
    this.currentDescriptor = descriptor;

    const built = buildSceneFromDescriptor(
      descriptor,
      (id) => this.glbLoader.get(id),
      reg,
      this.config.palette,
    );
    this.builtScene = built;
    this.scene.add(built.group);

    this.occlusionManager.configureRoom(
      {
        x: (descriptor.walkBounds.minX + descriptor.walkBounds.maxX) * 0.5,
        y: 0,
        z: (descriptor.walkBounds.minZ + descriptor.walkBounds.maxZ) * 0.5,
      },
      built.cutawayWalls,
      built.occludableProps,
    );

    this.camera.fov = descriptor.camera.fov || 44;
    this.camera.updateProjectionMatrix();
    this.cameraController.resetForScene(descriptor.camera);
    this.cameraModeOverride = null;
    this.focusTargetOverride = null;

    const latestSnapshot = this.snapshot;
    this.applyLighting();
    const { missingAssetIds } = this.reconcileAll(latestSnapshot);
    if (missingAssetIds.length > 0 && this.shouldPreloadGlbs()) {
      void this.preloadMissingActorAssets(missingAssetIds, myLoadGen, latestSnapshot.sceneId);
    }
    this.syncCamera(true);
    this.updateOcclusion();

    return true;
  }

  private async preloadMissingActorAssets(
    assetIds: readonly string[],
    loadGen: number,
    sceneId: string,
  ): Promise<void> {
    await this.glbLoader.preload(assetIds, (assetId, error) => {
      if (this.disposed || loadGen !== this.sceneLoadGen) return;
      const message = error instanceof Error ? error.message : String(error);
      this.emit({
        type: 'error',
        code: 'assetLoadFailed',
        detail: `Failed to load GLB "${assetId}": ${message}`,
      });
    });
    if (
      this.disposed ||
      loadGen !== this.sceneLoadGen ||
      this.loadingSceneId !== null ||
      this.snapshot.sceneId !== sceneId
    ) {
      return;
    }
    this.reconcileAll(this.snapshot);
    this.renderNow();
  }

  private clearSceneObjects(): void {
    this.occlusionManager.reset();
    if (this.scene && this.builtScene) {
      this.scene.remove(this.builtScene.group);
    }
    this.builtScene = null;
    this.currentDescriptor = null;

    this.roomRegistry?.disposeAll();
    this.roomRegistry = null;

    for (const actor of this.actors.values()) {
      this.scene?.remove(actor.rig.root);
      actor.registry.disposeAll();
    }
    this.actors.clear();

    for (const item of this.dynamicItems.values()) {
      this.scene?.remove(item.group);
      item.registry.disposeAll();
    }
    this.dynamicItems.clear();

    this.beacon?.setTarget(null);
  }

  private applyLighting(): void {
    if (!this.scene || !this.currentDescriptor) return;
    const lighting = resolveAtmosphereLighting(
      this.currentDescriptor.shell.atmosphere,
      this.snapshot.timeBlock,
    );

    if (this.hemiLight) {
      this.hemiLight.color.copy(lighting.hemiSky);
      this.hemiLight.groundColor.copy(lighting.hemiGround);
      this.hemiLight.intensity = lighting.hemiIntensity;
    }
    if (this.keyLight) {
      this.keyLight.color.copy(lighting.keyColor);
      this.keyLight.intensity = lighting.keyIntensity;
    }
    if (this.fillLight) {
      this.fillLight.color.copy(lighting.fillColor);
      this.fillLight.intensity = lighting.fillIntensity;
    }

    this.backdropRegistry?.disposeAll();
    const bgReg = new DisposableRegistry();
    this.backdropRegistry = bgReg;
    const tex = createBackdropTexture(lighting.backdropTop, lighting.backdropBottom, bgReg);
    this.scene.background = tex ?? lighting.backdropTop.clone();
    this.scene.fog = lighting.isExterior ? new THREE.Fog(lighting.fogColor, 20, 52) : null;
  }

  private reconcileAll(snapshot: TownStageSnapshot): { readonly missingAssetIds: readonly string[] } {
    if (!this.scene || !this.builtScene || !this.currentDescriptor) {
      return { missingAssetIds: [] };
    }
    const reduced = this.isReducedMotion();
    const { missingAssetIds } = reconcileActorsState(
      this.scene,
      this.builtScene,
      this.currentDescriptor,
      snapshot,
      this.actors,
      this.glbLoader,
      this.elapsedSec,
      reduced,
      (requestId, reason) => {
        this.emit({ type: 'rejected', requestId, reason });
      },
    );
    const { guidedPos, guidedFloorY } = reconcileItemsState(
      this.scene,
      this.builtScene,
      this.currentDescriptor,
      snapshot,
      this.dynamicItems,
    );
    this.beacon?.setTarget(guidedPos, guidedFloorY, reduced);
    reconcileDoorwaysState(this.builtScene, snapshot);
    return { missingAssetIds };
  }

  apply(snapshot: TownStageSnapshot): void {
    if (this.disposed) return;
    const next = validatedSnapshot(snapshot);
    const prev = this.snapshot;
    this.snapshot = next;

    if (!this.scene || !this.camera) return;

    if (!this.sceneMissing && this.loadingSceneId === next.sceneId) {
      return;
    }

    if (next.sceneId !== prev.sceneId || this.sceneMissing || this.loadingSceneId !== null) {
      void this.loadScene(next, false).then((loaded) => {
        if (
          !this.disposed &&
          loaded &&
          this.loadingSceneId === null &&
          this.currentDescriptor?.id === next.sceneId
        ) {
          this.renderNow();
          this.scheduleLoopIfNeeded();
          this.emit({ type: 'ready', sceneId: next.sceneId });
        }
      });
      return;
    }

    if (next.timeBlock !== prev.timeBlock) {
      this.applyLighting();
    }

    this.cameraModeOverride = null;
    this.focusTargetOverride = null;
    const { missingAssetIds } = this.reconcileAll(next);
    if (missingAssetIds.length > 0 && this.shouldPreloadGlbs()) {
      void this.preloadMissingActorAssets(missingAssetIds, this.sceneLoadGen, next.sceneId);
    }
    if (this.isReducedMotion()) {
      this.settleActiveWalksForReducedMotion();
    }
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();

    if (this.isReducedMotion()) {
      this.stopLoop();
    } else {
      this.scheduleLoopIfNeeded();
    }
  }

  private settleActiveWalksForReducedMotion(): void {
    const { completedIds, playerGoalPos } = settleActiveWalksState(this.actors, this.builtScene);
    if (playerGoalPos && this.currentDescriptor) {
      this.cameraController.evaluateAutoCorner(
        playerGoalPos,
        this.currentDescriptor.walkBounds,
        true,
      );
    }
    for (const reqId of completedIds) {
      this.emit({ type: 'completed', requestId: reqId });
    }
  }

  send(command: TownStageCommand): void {
    const { requestId } = command;
    if (this.disposed) {
      this.emit({ type: 'rejected', requestId, reason: 'disposed' });
      return;
    }

    switch (command.type) {
      case 'walkTo': {
        this.handleWalkTo(command.requestId, command.actorId, command.to);
        return;
      }
      case 'turnTo': {
        const actor = this.actors.get(command.actorId);
        if (!actor) {
          this.emit({ type: 'rejected', requestId, reason: 'unknownActor' });
          return;
        }
        const targetPos = this.resolveTargetWorldPos(command.target);
        if (!targetPos) {
          this.emit({ type: 'rejected', requestId, reason: 'unknownTarget' });
          return;
        }
        const dx = targetPos.x - actor.position.x;
        const dz = targetPos.z - actor.position.z;
        if (Math.hypot(dx, dz) > 0.02) {
          actor.yaw = Math.atan2(dx, dz);
          actor.targetYaw = null;
          actor.rig.root.rotation.y = actor.yaw;
        }
        this.renderNow();
        this.emit({ type: 'completed', requestId });
        return;
      }
      case 'focusCamera': {
        const targetPos = this.resolveTargetWorldPos(command.target);
        if (!targetPos) {
          this.emit({ type: 'rejected', requestId, reason: 'unknownTarget' });
          return;
        }
        this.cameraModeOverride = 'focus';
        this.focusTargetOverride = command.target;
        this.syncCamera(this.isReducedMotion());
        this.updateOcclusion();
        this.renderNow();
        this.emit({ type: 'completed', requestId });
        return;
      }
      case 'playAnimation': {
        const actor = this.actors.get(command.actorId);
        if (!actor) {
          this.emit({ type: 'rejected', requestId, reason: 'unknownActor' });
          return;
        }
        actor.poseKind = command.animation;
        updateCharacterAnimation(
          actor.rig,
          0.016,
          this.elapsedSec,
          command.animation,
          actor.phaseOffset,
          this.isReducedMotion(),
        );
        this.renderNow();
        this.emit({ type: 'completed', requestId });
        return;
      }
      case 'pulse': {
        const targetPos = this.resolveTargetWorldPos(command.target);
        if (!targetPos) {
          this.emit({ type: 'rejected', requestId, reason: 'unknownTarget' });
          return;
        }
        this.pulseRing?.trigger(targetPos, this.isReducedMotion());
        this.renderNow();
        this.emit({ type: 'completed', requestId });
        return;
      }
    }
  }

  private handleWalkTo(requestId: string, actorId: string, to: TownPoint): void {
    const actor = this.actors.get(actorId);
    if (!actor) {
      this.emit({ type: 'rejected', requestId, reason: 'unknownActor' });
      return;
    }
    if (!Number.isFinite(to.x) || !Number.isFinite(to.y) || !this.currentDescriptor || !this.builtScene) {
      this.emit({ type: 'rejected', requestId, reason: 'unreachable' });
      return;
    }

    const goalXZ = layoutPointToWorld(this.currentDescriptor.floorSpace, to, 0);
    const goalWorld: StageVec3 = {
      x: goalXZ.x,
      y: this.builtScene.getFloorY(goalXZ.x, goalXZ.z),
      z: goalXZ.z,
    };

    let start: StageVec3 = { ...actor.position };
    if (
      pointBlocked(
        start.x,
        start.z,
        this.currentDescriptor.walkBounds,
        this.currentDescriptor.obstacles,
        AVATAR_RADIUS,
      )
    ) {
      const nudged = snapPointToWalkable(
        start,
        this.currentDescriptor.walkBounds,
        this.currentDescriptor.obstacles,
        0.35,
      );
      if (!nudged) {
        this.emit({ type: 'rejected', requestId, reason: 'unreachable' });
        return;
      }
      start = nudged;
    }

    const path = findPath(
      start,
      goalWorld,
      this.currentDescriptor.walkBounds,
      this.currentDescriptor.obstacles,
    );
    if (!path.reachable || path.points.length === 0) {
      this.emit({ type: 'rejected', requestId, reason: 'unreachable' });
      return;
    }

    if (actor.activeWalkRequestId !== null) {
      const prevId = actor.activeWalkRequestId;
      actor.activeWalkRequestId = null;
      actor.walkQueue = [];
      this.emit({ type: 'rejected', requestId: prevId, reason: 'unreachable' });
    }

    if (this.isReducedMotion()) {
      const dx = goalWorld.x - actor.position.x;
      const dz = goalWorld.z - actor.position.z;
      if (Math.hypot(dx, dz) > 0.02) {
        actor.yaw = Math.atan2(dx, dz);
      }
      actor.position = goalWorld;
      actor.rig.root.position.set(goalWorld.x, goalWorld.y, goalWorld.z);
      actor.rig.root.rotation.y = actor.yaw;
      resetCharacterToIdle(actor.rig);
      if (actor.kind === 'player') {
        this.cameraController.evaluateAutoCorner(
          actor.position,
          this.currentDescriptor.walkBounds,
          true,
        );
      }
      this.syncCamera(true);
      this.updateOcclusion();
      this.renderNow();
      this.emit({ type: 'completed', requestId });
      return;
    }

    actor.walkQueue = [...path.points];
    actor.activeWalkRequestId = requestId;
    actor.footstepTimer = 0.2;
    this.scheduleLoopIfNeeded();
  }

  private rejectAllActiveWalks(reason: 'unreachable' | 'disposed'): void {
    for (const actor of this.actors.values()) {
      if (actor.activeWalkRequestId !== null) {
        const id = actor.activeWalkRequestId;
        actor.activeWalkRequestId = null;
        actor.walkQueue = [];
        this.emit({ type: 'rejected', requestId: id, reason });
      }
    }
  }

  private resolveTargetWorldPos(target: TownStageTarget): StageVec3 | null {
    if (!this.currentDescriptor || !this.builtScene) return null;
    if (target.kind === 'point') {
      if (!Number.isFinite(target.point.x) || !Number.isFinite(target.point.y)) return null;
      const xz = layoutPointToWorld(this.currentDescriptor.floorSpace, target.point, 0);
      return { x: xz.x, y: this.builtScene.getFloorY(xz.x, xz.z), z: xz.z };
    }
    if (target.kind === 'actor') {
      const actor = this.actors.get(target.id);
      return actor ? { ...actor.position } : null;
    }
    if (target.kind === 'doorway') {
      const dw = this.builtScene.doorwaysById.get(target.id);
      return dw ? { ...dw.spec.position } : null;
    }
    const prop = this.builtScene.propsById.get(target.id);
    if (prop) {
      return {
        x: prop.spec.faceTarget.x + prop.group.position.x,
        y: prop.spec.faceTarget.y + prop.group.position.y,
        z: prop.spec.faceTarget.z + prop.group.position.z,
      };
    }
    const dyn = this.dynamicItems.get(target.id);
    return dyn ? { ...dyn.position } : null;
  }

  private resolveCameraInputs(): {
    mode: 'follow' | 'focus' | 'overview';
    playerPos: StageVec3;
    focusTargetPos: StageVec3 | null;
  } {
    const player =
      Array.from(this.actors.values()).find((a) => a.kind === 'player') ??
      Array.from(this.actors.values())[0];
    const playerPos = player ? player.position : { x: 0, y: 0, z: 0 };

    if (this.cameraModeOverride === 'focus' && this.focusTargetOverride) {
      return {
        mode: 'focus',
        playerPos,
        focusTargetPos: this.resolveTargetWorldPos(this.focusTargetOverride),
      };
    }

    const cam = this.snapshot.camera;
    if (cam.mode === 'overview') {
      return { mode: 'overview', playerPos, focusTargetPos: null };
    }
    if (cam.mode === 'focus') {
      return {
        mode: 'focus',
        playerPos,
        focusTargetPos: this.resolveTargetWorldPos(cam.target),
      };
    }
    const followActor = this.actors.get(cam.actorId);
    return {
      mode: 'follow',
      playerPos: followActor ? followActor.position : playerPos,
      focusTargetPos: null,
    };
  }

  private syncCamera(snap: boolean): void {
    if (!this.camera || !this.currentDescriptor) return;
    const inputs = this.resolveCameraInputs();
    const cameraInputs = {
      mode: inputs.mode,
      playerPos: inputs.playerPos,
      focusTargetPos: inputs.focusTargetPos,
      walkBounds: this.currentDescriptor.walkBounds,
      sceneCamera: this.currentDescriptor.camera,
      reducedMotion: this.isReducedMotion(),
    };
    if (snap) {
      this.cameraController.snap(this.camera, cameraInputs);
    } else {
      this.cameraController.update(this.camera, 0.016, cameraInputs);
    }
  }

  private updateOcclusion(): void {
    if (!this.camera) return;
    const player = Array.from(this.actors.values()).find((a) => a.kind === 'player');
    const pos = player ? player.position : { x: 0, y: 0, z: 0 };
    this.occlusionManager.update(this.camera, pos);
  }

  resize(viewport: TownStageViewport): void {
    if (this.disposed) return;
    this.viewport = viewport;
    if (!this.renderer || !this.camera) return;

    const nextDpr = this.dprController.updateBudget(viewport, this.quality);
    this.renderer.setPixelRatio(nextDpr);
    this.renderer.setSize(
      Math.max(1, Math.round(viewport.width)),
      Math.max(1, Math.round(viewport.height)),
      false,
    );
    this.camera.aspect = Math.max(0.2, viewport.width / Math.max(1, viewport.height));
    this.camera.updateProjectionMatrix();
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();
  }

  setActive(active: boolean): void {
    if (this.disposed) return;
    this.active = active;
    if (!active) {
      this.stopLoop();
      return;
    }
    this.lastFrameMs = typeof performance !== 'undefined' ? performance.now() : 0;
    this.renderNow();
    this.scheduleLoopIfNeeded();
  }

  private scheduleLoopIfNeeded(): void {
    if (
      this.disposed ||
      !this.active ||
      this.contextLost ||
      this.rafId !== null ||
      this.isReducedMotion()
    ) {
      return;
    }
    const tick = (nowMs: number): void => {
      this.rafId = null;
      if (this.disposed || !this.active || this.contextLost || this.isReducedMotion()) {
        return;
      }
      this.stepFrameInternal(nowMs);
      this.scheduleLoopIfNeeded();
    };
    this.rafId = requestNextAnimationFrame(tick);
  }

  private stopLoop(): void {
    if (this.rafId !== null && typeof cancelAnimationFrame === 'function') {
      cancelAnimationFrame(this.rafId);
    }
    this.rafId = null;
  }

  stepFrameForTest(nowMs: number): void {
    if (this.disposed || this.contextLost) return;
    this.stepFrameInternal(nowMs);
  }

  private stepFrameInternal(nowMs: number): void {
    if (!this.renderer || !this.scene || !this.camera || !this.currentDescriptor || !this.builtScene) {
      return;
    }

    const rawDtMs = this.lastFrameMs > 0 ? Math.max(0.1, nowMs - this.lastFrameMs) : 16.67;
    this.lastFrameMs = nowMs;

    const dprChanged = this.dprController.recordFrameDuration(rawDtMs);
    if (dprChanged) {
      this.renderer.setPixelRatio(this.dprController.currentPixelRatio);
    }

    const rawDt = rawDtMs / 1000;
    const simDt = Math.min(0.1, rawDt);
    this.elapsedSec += simDt;

    this.fpsSamples.push(1 / Math.max(0.001, rawDt));
    if (this.fpsSamples.length > 24) this.fpsSamples.shift();
    this.currentFps = Math.round(
      this.fpsSamples.reduce((a, b) => a + b, 0) / Math.max(1, this.fpsSamples.length),
    );

    const reduced = this.isReducedMotion();
    if (reduced) {
      this.settleActiveWalksForReducedMotion();
    }
    const completedWalks: { actor: ActorState; requestId: string }[] = [];

    for (const actor of this.actors.values()) {
      let isWalking = false;
      if (actor.walkQueue.length > 0 && !reduced) {
        let rem = Math.min(0.25, simDt);
        while (rem > 1e-5 && actor.walkQueue.length > 0) {
          const subDt = Math.min(0.05, rem);
          rem -= subDt;
          const nextPt = actor.walkQueue[0];
          if (!nextPt) break;
          const dx = nextPt.x - actor.position.x;
          const dz = nextPt.z - actor.position.z;
          const dist = Math.hypot(dx, dz);
          const stepDist = 2.65 * subDt;

          if (dist <= stepDist + 0.03) {
            actor.position = {
              x: nextPt.x,
              y: this.builtScene.getFloorY(nextPt.x, nextPt.z),
              z: nextPt.z,
            };
            actor.walkQueue.shift();
          } else {
            const nx = actor.position.x + (dx / dist) * stepDist;
            const nz = actor.position.z + (dz / dist) * stepDist;
            actor.position = {
              x: nx,
              y: this.builtScene.getFloorY(nx, nz),
              z: nz,
            };
            const desiredYaw = Math.atan2(dx, dz);
            actor.yaw += shortestAngleDiff(actor.yaw, desiredYaw) * Math.min(1, subDt * 14);
          }

          isWalking = true;
          actor.footstepTimer += subDt;
          if (actor.footstepTimer >= 0.34) {
            actor.footstepTimer -= 0.34;
            this.sfxEngine?.playFootstep();
          }
        }

        if (actor.walkQueue.length === 0 && actor.activeWalkRequestId !== null) {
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
        this.elapsedSec,
        isWalking ? 'walk' : actor.poseKind,
        actor.phaseOffset,
        reduced,
      );
    }

    const player = Array.from(this.actors.values()).find((a) => a.kind === 'player');
    if (player) {
      for (const actor of this.actors.values()) {
        if (actor.kind === 'npc') {
          updateNpcHeadLook(
            actor.rig,
            new THREE.Vector3(player.position.x, player.position.y, player.position.z),
            simDt,
            reduced,
          );
        }
      }
    }

    this.beacon?.update(this.elapsedSec, reduced);
    this.pulseRing?.update(simDt);

    for (const done of completedWalks) {
      if (done.actor.kind === 'player') {
        this.cameraController.evaluateAutoCorner(
          done.actor.position,
          this.currentDescriptor.walkBounds,
          reduced,
        );
      }
    }

    const inputs = this.resolveCameraInputs();
    this.cameraController.update(this.camera, simDt, {
      mode: inputs.mode,
      playerPos: inputs.playerPos,
      focusTargetPos: inputs.focusTargetPos,
      walkBounds: this.currentDescriptor.walkBounds,
      sceneCamera: this.currentDescriptor.camera,
      reducedMotion: reduced,
    });

    this.updateOcclusion();
    this.renderNow();
    if (reduced) {
      this.stopLoop();
    }

    for (const done of completedWalks) {
      this.emit({ type: 'completed', requestId: done.requestId });
    }
  }

  private applyFadeVisuals(): void {
    if (!this.renderer) return;
    const reduced = this.isReducedMotion();
    const fade = reduced ? 1 : this.cameraController.getState().fadeOpacity;
    const clampedFade = Math.max(0.55, Math.min(1, fade));
    const isOpaque = reduced || clampedFade >= 0.999;
    this.renderer.domElement.style.opacity = isOpaque ? '1' : clampedFade.toFixed(3);
    this.renderer.toneMappingExposure = isOpaque
      ? BASE_TONE_MAPPING_EXPOSURE
      : BASE_TONE_MAPPING_EXPOSURE * (0.45 + 0.55 * clampedFade);
  }

  private renderNow(): void {
    if (
      this.disposed ||
      this.contextLost ||
      !this.renderer ||
      !this.scene ||
      !this.camera
    ) {
      return;
    }
    if (!this.active) {
      return;
    }
    if (this.renderer.getContext().isContextLost()) {
      return;
    }
    this.applyFadeVisuals();
    this.renderer.render(this.scene, this.camera);
  }

  getStats(): StageBudgetStats {
    const info = this.renderer?.info;
    return {
      fps: this.currentFps,
      draws: info?.render.calls ?? 0,
      triangles: info?.render.triangles ?? 0,
      geometries: info?.memory.geometries ?? 0,
      textures: info?.memory.textures ?? 0,
      pixelRatio: this.dprController.currentPixelRatio,
      roomSwitches: this.roomSwitches,
      contextLostCount: this.contextLostCount,
      currentSceneId: this.snapshot.sceneId,
      activeConcurrentGlbs: this.glbLoader.activeConcurrentLoads,
      peakConcurrentGlbs: this.glbLoader.peakConcurrentLoads,
      shadowMapEnabled: this.renderer?.shadowMap.enabled ?? false,
      floatPmremEnabled: false,
    };
  }

  getCameraState(): StageCameraState {
    return this.cameraController.getState();
  }

  setCorner(corner: TownRoomCorner, pin = true): void {
    if (this.disposed) return;
    if (this.cameraController.setCorner(corner, pin, this.isReducedMotion())) {
      this.syncCamera(this.isReducedMotion());
      this.updateOcclusion();
      this.renderNow();
    }
  }

  cycleCorner(step: 1 | -1 = 1): void {
    if (this.disposed) return;
    this.cameraController.cycleCorner(step, this.isReducedMotion());
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();
  }

  setZoomStep(step: TownStageZoomStep, pin = true): void {
    if (this.disposed) return;
    if (this.cameraController.setZoomStep(step, pin)) {
      this.syncCamera(this.isReducedMotion());
      this.updateOcclusion();
      this.renderNow();
    }
  }

  toggleZoomStep(): void {
    if (this.disposed) return;
    this.cameraController.toggleZoomStep();
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();
  }

  setTurnMode(mode: TownStageTurnMode): void {
    this.cameraController.setTurnMode(mode);
    if (!this.disposed) {
      this.syncCamera(this.isReducedMotion());
      this.updateOcclusion();
      this.renderNow();
    }
  }

  setFreeOrbitEnabled(enabled: boolean): void {
    this.cameraController.setFreeOrbitEnabled(enabled);
    if (!this.disposed) {
      this.syncCamera(this.isReducedMotion());
      this.updateOcclusion();
      this.renderNow();
    }
  }

  getRigDiagnostics(): StageRigDiagnostics | null {
    if (this.disposed || !this.currentDescriptor) return null;
    return measureStageRigDiagnostics(this.snapshot.sceneId, this.actors);
  }

  projectTargetToScreen(target: TownStageTarget): StageScreenProjection | null {
    if (this.disposed || !this.camera || !this.builtScene || !this.currentDescriptor) return null;

    let obj: THREE.Object3D | null;
    if (target.kind === 'actor') {
      obj = this.actors.get(target.id)?.hitProxy ?? null;
    } else if (target.kind === 'doorway') {
      obj = this.builtScene.doorwaysById.get(target.id)?.hitProxy ?? null;
    } else if (target.kind === 'item') {
      obj =
        this.builtScene.propsById.get(target.id)?.hitProxy ??
        this.dynamicItems.get(target.id)?.hitProxy ??
        null;
    } else {
      const worldXZ = layoutPointToWorld(this.currentDescriptor.floorSpace, target.point, 0);
      const y = this.builtScene.getFloorY(worldXZ.x, worldXZ.z);
      const marker = new THREE.Object3D();
      marker.position.set(worldXZ.x, y, worldXZ.z);
      return projectTargetToScreen(marker, this.camera, this.viewport.width, this.viewport.height);
    }

    if (!obj) return null;
    return projectTargetToScreen(obj, this.camera, this.viewport.width, this.viewport.height);
  }

  private pickAtScreenInternal(x: number, y: number) {
    if (!this.scene || !this.camera || !this.builtScene || !this.currentDescriptor) return null;
    const built = this.builtScene;
    return pickTargetAtScreenPos(
      x,
      y,
      this.viewport.width,
      this.viewport.height,
      this.camera,
      this.scene,
      (wx, wz) => built.getFloorY(wx, wz),
      this.currentDescriptor.floorSpace,
      this.raycaster,
    );
  }

  pickTargetAtScreenPos(x: number, y: number): TownStageTarget | null {
    if (this.disposed || this.contextLost) return null;
    return this.pickAtScreenInternal(x, y)?.target ?? null;
  }

  auditActiveSceneLayout(): StageLayoutAuditResult {
    if (this.disposed || !this.currentDescriptor || !this.builtScene) {
      return { ok: false, issues: ['Stage has no active scene.'] };
    }
    const walkTargets: { readonly id: string; readonly walkTo: StageVec3 }[] = [];
    for (const dw of this.currentDescriptor.doorways) {
      walkTargets.push({ id: dw.id, walkTo: dw.walkTo });
    }
    for (const prop of this.currentDescriptor.props) {
      if (prop.walkTo) {
        walkTargets.push({ id: prop.id, walkTo: prop.walkTo });
      }
    }
    return auditRoomLayout(
      this.currentDescriptor.id,
      this.currentDescriptor.spawn,
      this.currentDescriptor.walkBounds,
      this.currentDescriptor.obstacles,
      walkTargets,
    );
  }

  getOcclusionState(): {
    readonly visibleWalls: readonly string[];
    readonly hiddenWalls: readonly string[];
  } {
    return {
      visibleWalls: this.occlusionManager.getVisibleWallSides(),
      hiddenWalls: this.occlusionManager.getHiddenWallSides(),
    };
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.active = false;
    this.stopLoop();
    this.rejectAllActiveWalks('disposed');
    this.unbindEvents();

    this.clearSceneObjects();
    this.backdropRegistry?.disposeAll();
    this.backdropRegistry = null;

    if (this.scene && this.beacon) {
      this.scene.remove(this.beacon.group);
    }
    this.beacon?.dispose();
    this.beacon = null;

    if (this.scene && this.pulseRing) {
      this.scene.remove(this.pulseRing.mesh);
    }
    this.pulseRing?.dispose();
    this.pulseRing = null;

    this.hemiLight = null;
    this.keyLight = null;
    this.fillLight = null;

    this.glbLoader.dispose();
    this.sfxEngine?.dispose();

    if (this.scene) {
      this.scene.fog = null;
      this.scene.background = null;
      this.scene = null;
    }

    if (this.renderer) {
      this.renderer.forceContextLoss?.();
      this.renderer.dispose();
      this.renderer.domElement.remove();
      this.renderer = null;
    }

    this.canvas = null;
    this.camera = null;
    this.pendingStartupEvents.length = 0;
  }
}

export class ThreeTownStageFactory implements TownStageFactory<HTMLElement> {
  private readonly config: ThreeTownStageFactoryConfig;

  constructor(config: ThreeTownStageFactoryConfig = {}) {
    this.config = config;
  }

  async create(mount: HTMLElement, options: TownStageOptions): Promise<ThreeTownStage> {
    const stage = new ThreeTownStage(mount, options, this.config);
    await stage.initialize();
    return stage;
  }
}

export function createTownStageFactory(
  config: ThreeTownStageFactoryConfig = {},
): ThreeTownStageFactory {
  return new ThreeTownStageFactory(config);
}
