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
import type { AnimalPropStateSnapshot } from './animal-motion.ts';
import { GuideBeacon, TapPulseRing } from './beacon.ts';
import { installMeshBvhExtensions } from './bvh-raycast.ts';
import { TownCameraController } from './camera.ts';
import { GlbAssetLoader } from './glb-loader.ts';
import {
  DisposableRegistry,
} from './materials.ts';
import type { RoomNavController } from './nav-locomotion.ts';
import { OcclusionManager } from './occlusion.ts';
import {
  layoutPointToWorld,
  pickTargetAtScreenPos,
  projectTargetToScreen,
} from './raycast.ts';
import {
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
  FloorPartitionedSpatialIndex,
  type SpatialTriggerEntry,
} from './spatial-index.ts';
import {
  type ActorState,
  AdaptiveDprController,
  advanceActorWalkOnNavMesh,
  applyStageLighting,
  auditStageSceneLayout,
  collectSceneAssetIds,
  configureStageNavAndSpatialIndex,
  createDefaultWebgl2Renderer,
  disposeBuiltAnimals,
  disposeStageVisualObjects,
  type DynamicItemEntry,
  evaluateStageSpatialTriggers,
  executeActorWalkCommand,
  measureStageRigDiagnostics,
  reconcileActorsState,
  reconcileDoorwaysState,
  reconcileItemsState,
  rejectAllActorWalks,
  releaseStageLostContextGpuResources,
  resetBuiltAnimalsToRest,
  resolveStageAsyncNavAndSpatial,
  resolveStageCameraInputs,
  resolveStageTargetWorldPos,
  settleActiveWalksState,
  syncStageLockedDoorIds,
  updateBuiltAnimals,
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
  private navController: RoomNavController | null = null;
  private readonly spatialIndex = new FloorPartitionedSpatialIndex();
  private readonly lockedDoorIds = new Set<string>();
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
    if (config.lockedDoorIds) {
      for (const id of config.lockedDoorIds) {
        this.lockedDoorIds.add(id);
      }
    }
  }

  async initialize(): Promise<void> {
    if (this.disposed) return;
    installMeshBvhExtensions();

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

  private releaseLostContextGpuResources(): void {
    releaseStageLostContextGpuResources({
      scene: this.scene,
      backdropRegistry: this.backdropRegistry,
      roomRegistry: this.roomRegistry,
      actors: this.actors,
      dynamicItems: this.dynamicItems,
      glbLoader: this.glbLoader,
    });
    this.backdropRegistry = null;
  }

  private readonly handleContextLost = (event: Event): void => {
    event.preventDefault();
    if (this.disposed) return;
    this.contextLost = true;
    this.contextLostCount += 1;
    this.stopLoop();
    this.rejectAllActiveWalks('unreachable');
    this.releaseLostContextGpuResources();
    this.emit({ type: 'contextLost' });
  };

  private readonly handleContextRestored = (): void => {
    if (this.disposed) return;
    this.contextLost = false;
    if (this.renderer && this.camera) {
      this.renderer.shadowMap.enabled = false;
      this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
      this.renderer.toneMappingExposure = BASE_TONE_MAPPING_EXPOSURE;
      this.renderer.setPixelRatio(this.dprController.currentPixelRatio);
      this.renderer.setSize(
        Math.max(1, Math.round(this.viewport.width)),
        Math.max(1, Math.round(this.viewport.height)),
        false,
      );
      this.applyLighting();
      this.syncCamera(true);
      this.updateOcclusion();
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

  private emitLoadEvent(isInitial: boolean, event: TownStageEvent): void {
    if (isInitial) {
      this.queueStartupEvent(event);
    } else {
      this.emit(event);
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
      this.emitLoadEvent(isInitial, {
        type: 'error',
        code: 'sceneMissing',
        detail: `Scene "${snapshot.sceneId}" could not be resolved.`,
      });
      return false;
    }
    this.sceneMissing = false;

    this.rejectAllActiveWalks('unreachable');

    const asyncResolved = await resolveStageAsyncNavAndSpatial({
      sceneId: descriptor.id,
      navMeshResolver: this.config.navMeshResolver,
      spatialRoomResolver: this.config.spatialRoomResolver,
      isStale: () => this.disposed || myLoadGen !== this.sceneLoadGen,
      onAssetError: (detail) => {
        this.emitLoadEvent(isInitial, { type: 'error', code: 'assetLoadFailed', detail });
      },
    });
    if (asyncResolved.stale) {
      return false;
    }
    const resolvedNavMesh = asyncResolved.navMesh;
    const resolvedSpatialRoom = asyncResolved.spatialRoom;

    const assetIds = collectSceneAssetIds(descriptor, snapshot);
    if (assetIds.length > 0 && this.shouldPreloadGlbs()) {
      await this.glbLoader.preload(assetIds, (assetId, error) => {
        if (this.disposed || myLoadGen !== this.sceneLoadGen) return;
        const message = error instanceof Error ? error.message : String(error);
        this.emitLoadEvent(isInitial, {
          type: 'error',
          code: 'assetLoadFailed',
          detail: `Failed to load GLB "${assetId}": ${message}`,
        });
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

    this.navController = configureStageNavAndSpatialIndex(
      descriptor,
      resolvedNavMesh,
      resolvedSpatialRoom,
      this.lockedDoorIds,
      this.spatialIndex,
      this.config.navPortals,
      (detail) => {
        this.emitLoadEvent(isInitial, { type: 'error', code: 'assetLoadFailed', detail });
      },
    );

    this.occlusionManager.configureRoom(
      {
        x: (descriptor.walkBounds.minX + descriptor.walkBounds.maxX) * 0.5,
        y: 0,
        z: (descriptor.walkBounds.minZ + descriptor.walkBounds.maxZ) * 0.5,
      },
      built.cutawayWalls,
      built.occludableProps,
      [...built.doorwayWallVisuals, ...built.wallAttachedVisuals],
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
    this.evaluateSpatialTriggers(this.isReducedMotion());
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
    this.rejectAllActiveWalks('unreachable');
    this.occlusionManager.reset();
    disposeBuiltAnimals(this.builtScene);
    if (this.scene && this.builtScene) {
      this.scene.remove(this.builtScene.group);
    }
    this.builtScene = null;
    this.currentDescriptor = null;
    this.navController = null;
    this.spatialIndex.clear();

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
    this.backdropRegistry = applyStageLighting(
      this.scene,
      this.currentDescriptor,
      this.snapshot.timeBlock,
      this.hemiLight,
      this.keyLight,
      this.fillLight,
      this.backdropRegistry,
    );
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
      this.spatialIndex,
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
      void this.loadScene(next, false)
        .then((loaded) => {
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
        })
        .catch((error: unknown) => {
          if (this.disposed) return;
          if (this.loadingSceneId === next.sceneId) {
            this.loadingSceneId = null;
          }
          const message = error instanceof Error ? error.message : String(error);
          this.emit({
            type: 'error',
            code: 'assetLoadFailed',
            detail: `Unexpected error loading scene "${next.sceneId}": ${message}`,
          });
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
    this.evaluateSpatialTriggers(this.isReducedMotion());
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
    resetBuiltAnimalsToRest(this.builtScene);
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
    if (this.loadingSceneId !== null) {
      this.emit({ type: 'rejected', requestId, reason: 'unreachable' });
      return;
    }
    const actor = this.actors.get(actorId);
    if (!actor) {
      this.emit({ type: 'rejected', requestId, reason: 'unknownActor' });
      return;
    }
    if (
      !Number.isFinite(to.x) ||
      !Number.isFinite(to.y) ||
      !this.currentDescriptor ||
      !this.builtScene ||
      !this.navController
    ) {
      this.emit({ type: 'rejected', requestId, reason: 'unreachable' });
      return;
    }

    const result = executeActorWalkCommand({
      requestId,
      actor,
      to,
      descriptor: this.currentDescriptor,
      builtScene: this.builtScene,
      navController: this.navController,
      reducedMotion: this.isReducedMotion(),
      onReject: (id, reason) => {
        this.emit({ type: 'rejected', requestId: id, reason });
      },
    });
    if (result.outcome === 'completed_reduced') {
      const hasZoneCorner = this.evaluateSpatialTriggers(true);
      if (actor.kind === 'player' && !hasZoneCorner) {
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
    if (result.outcome === 'queued') {
      this.scheduleLoopIfNeeded();
    }
  }

  private rejectAllActiveWalks(reason: 'unreachable' | 'disposed'): void {
    rejectAllActorWalks(this.actors, reason, (id, why) => {
      this.emit({ type: 'rejected', requestId: id, reason: why });
    });
  }

  private resolveTargetWorldPos(target: TownStageTarget): StageVec3 | null {
    return resolveStageTargetWorldPos(
      target,
      this.currentDescriptor,
      this.builtScene,
      this.actors,
      this.dynamicItems,
    );
  }

  private resolveCameraInputs(): {
    mode: 'follow' | 'focus' | 'overview';
    playerPos: StageVec3;
    focusTargetPos: StageVec3 | null;
  } {
    return resolveStageCameraInputs(
      this.snapshot,
      this.currentDescriptor,
      this.builtScene,
      this.actors,
      this.dynamicItems,
      this.cameraModeOverride,
      this.focusTargetOverride,
    );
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
    const rejectedWalks: string[] = [];

    const built = this.builtScene;
    for (const actor of this.actors.values()) {
      let isWalking = false;
      if (actor.walkQueue.length > 0 && !reduced) {
        const walkStep = advanceActorWalkOnNavMesh(
          actor,
          this.navController,
          (wx, wz) => built.getFloorY(wx, wz),
          simDt,
          () => {
            this.sfxEngine?.playFootstep();
          },
        );
        isWalking = walkStep.isWalking;
        for (const reqId of walkStep.rejectedWalks) {
          rejectedWalks.push(reqId);
        }
        if (
          walkStep.rejectedWalks.length === 0 &&
          actor.walkQueue.length === 0 &&
          actor.activeWalkRequestId !== null
        ) {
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

    updateBuiltAnimals(this.builtScene, simDt, reduced);
    this.beacon?.update(this.elapsedSec, reduced);
    this.pulseRing?.update(simDt);

    const hasZoneCorner = this.evaluateSpatialTriggers(reduced);

    for (const done of completedWalks) {
      if (done.actor.kind === 'player' && !hasZoneCorner) {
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

    for (const reqId of rejectedWalks) {
      this.emit({ type: 'rejected', requestId: reqId, reason: 'unreachable' });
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

  private refreshCameraView(): void {
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();
  }

  setCorner(corner: TownRoomCorner, pin = true): void {
    if (this.disposed) return;
    if (this.cameraController.setCorner(corner, pin, this.isReducedMotion())) {
      this.refreshCameraView();
    }
  }

  cycleCorner(step: 1 | -1 = 1): void {
    if (this.disposed) return;
    this.cameraController.cycleCorner(step, this.isReducedMotion());
    this.refreshCameraView();
  }

  setZoomStep(step: TownStageZoomStep, pin = true): void {
    if (this.disposed) return;
    if (this.cameraController.setZoomStep(step, pin)) {
      this.refreshCameraView();
    }
  }

  toggleZoomStep(): void {
    if (this.disposed) return;
    this.cameraController.toggleZoomStep();
    this.refreshCameraView();
  }

  setTurnMode(mode: TownStageTurnMode): void {
    this.cameraController.setTurnMode(mode);
    if (!this.disposed) {
      this.refreshCameraView();
    }
  }

  setFreeOrbitEnabled(enabled: boolean): void {
    this.cameraController.setFreeOrbitEnabled(enabled);
    if (!this.disposed) {
      this.refreshCameraView();
    }
  }

  getRigDiagnostics(): StageRigDiagnostics | null {
    if (this.disposed || !this.currentDescriptor) return null;
    return measureStageRigDiagnostics(this.snapshot.sceneId, this.actors);
  }

  getAnimalStates(): readonly AnimalPropStateSnapshot[] {
    if (this.disposed || !this.builtScene) return [];
    return this.builtScene.animals.map((animal) => animal.getStateSnapshot());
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
    return auditStageSceneLayout(this.currentDescriptor);
  }

  private evaluateSpatialTriggers(reduced: boolean): boolean {
    return evaluateStageSpatialTriggers(
      this.currentDescriptor,
      this.actors,
      this.spatialIndex,
      this.cameraController,
      reduced,
      this.config.onSpatialTrigger,
    );
  }

  setDoorLocked(doorId: string, locked: boolean): void {
    if (locked) {
      this.lockedDoorIds.add(doorId);
    } else {
      this.lockedDoorIds.delete(doorId);
    }
    this.navController?.setDoorLocked(doorId, locked);
    this.spatialIndex.setDoorLocked(doorId, locked);
  }

  setLockedDoorIds(ids: Iterable<string>): void {
    syncStageLockedDoorIds(ids, this.lockedDoorIds, this.navController, this.spatialIndex);
  }

  getActiveSpatialTriggers(actorId = 'player'): readonly SpatialTriggerEntry[] {
    if (this.disposed) return [];
    return this.spatialIndex.getActiveTriggers(actorId);
  }

  querySpatialTriggersAt(
    x: number,
    z: number,
    floor = 0,
    queryRadius = 0,
  ): readonly SpatialTriggerEntry[] {
    if (this.disposed) return [];
    return this.spatialIndex.queryPoint(x, z, floor, queryRadius);
  }

  getNavController(): RoomNavController | null {
    return this.disposed ? null : this.navController;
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
    disposeStageVisualObjects({
      scene: this.scene,
      backdropRegistry: this.backdropRegistry,
      beacon: this.beacon,
      pulseRing: this.pulseRing,
      renderer: this.renderer,
    });
    this.backdropRegistry = null;
    this.beacon = null;
    this.pulseRing = null;
    this.hemiLight = null;
    this.keyLight = null;
    this.fillLight = null;
    this.glbLoader.dispose();
    this.sfxEngine?.dispose();
    this.scene = null;
    this.renderer = null;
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
