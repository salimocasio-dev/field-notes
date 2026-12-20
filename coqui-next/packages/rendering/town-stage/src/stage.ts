import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownActionActorRef,
  type TownActionEvent,
  type TownActionRequest,
  type TownActionSupport,
  type TownPoint,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageOptions,
  type TownStageQuality,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { AnimalPropStateSnapshot } from './animal-motion.ts';
import { GuideBeacon, TapPulseRing } from './beacon.ts';
import { installMeshBvhExtensions } from './bvh-raycast.ts';
import { TownCameraController } from './camera.ts';
import { resolveFamilyHouseRoomKey } from './family-house/index.ts';
import {
  acquirePbrTextures,
  DEFAULT_PBR_TEXTURES_BASE_URL,
} from './family-house/pbr-loader.ts';
import { GlbAssetLoader } from './glb-loader.ts';
import { DisposableRegistry } from './materials.ts';
import type { RoomNavController } from './nav-locomotion.ts';
import { OcclusionManager } from './occlusion.ts';
import { canvasPoint, pickTargetAtScreenPos } from './raycast.ts';
import { updateCharacterAnimation } from './rigging.ts';
import {
  buildSceneFromDescriptor,
  type BuiltScene,
  createFallbackSceneDescriptor,
} from './room-builder.ts';
import { frameCameraInSafeArea, resolveSafeInsets } from './safe-frame.ts';
import { SfxEngine } from './sfx-engine.ts';
import { type GateSegments, StageEventBus } from './event-gate.ts';
import { LivingTown } from './living-town.ts';
import { resolveSnapshotSymbols, resolveWalkDestination, shutterApertureOpen } from './snapshot-symbols.ts';
import {
  FloorPartitionedSpatialIndex,
  type SpatialTriggerEntry,
} from './spatial-index.ts';
import {
  type ActorState,
  AdaptiveDprController,
  applyStageLighting,
  auditStageSceneLayout,
  cancelActorWalkById,
  clearStageSceneObjects,
  collectSceneAssetIds,
  collectSceneNavPortals,
  configureStageNavAndSpatialIndex,
  createDefaultWebgl2Renderer,
  createStageBudgetStats,
  disposeStageVisualObjects,
  type DynamicItemEntry,
  evaluateStageSpatialTriggers,
  executeActorWalkCommand,
  isSystemReducedMotion,
  measureStageRigDiagnostics,
  projectStageTarget,
  reconcileActorsState,
  reconcileDoorwaysState,
  reconcileItemsState,
  rejectAllActorWalks,
  releaseStageLostContextGpuResources,
  requestNextAnimationFrame,
  resetBuiltAnimalsToRest,
  resolveStageAsyncNavAndSpatial,
  resolveStageCameraInputs,
  resolveStageTargetWorldPos,
  settleActiveWalksState,
  stepStageActorsSimulation,
  syncFamilyHouseAutoShutters,
  syncStageFadeVisuals,
  syncStageLockedDoorIds,
  updateBuiltAnimals,
  validatedSnapshot,
} from './stage-helpers.ts';
import { type ActionStateSnapshotForTest, TownActionRunner } from './town-action-runner.ts';
import { TOWN_STAGE_ACTION_SUPPORT } from './town-action-catalog.ts';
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

export class ThreeTownStage implements ThreeTownStageController {
  private readonly mount: HTMLElement;
  private readonly config: ThreeTownStageFactoryConfig;
  private readonly quality: TownStageQuality;
  private viewport: TownStageViewport;
  private snapshot: TownStageSnapshot;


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
  private readonly actionRunner: TownActionRunner;
  readonly townActionSupport: TownActionSupport = TOWN_STAGE_ACTION_SUPPORT;

  private beacon: GuideBeacon | null = null;
  private pulseRing: TapPulseRing | null = null;

  private roomRegistry: DisposableRegistry | null = null;
  private pbrRelease: (() => void) | null = null;
  private shuttersOpenOverride: boolean | null = null;
  private builtScene: BuiltScene | null = null;
  private currentDescriptor: StageSceneDescriptor | null = null;
  private navController: RoomNavController | null = null;
  private readonly living: LivingTown;
  private readonly events = new StageEventBus<TownStageEvent>(() => this.disposed);
  private readonly spatialIndex = new FloorPartitionedSpatialIndex();
  private readonly lockedDoorIds = new Set<string>();
  private readonly actors = new Map<string, ActorState>();
  private readonly dynamicItems = new Map<string, DynamicItemEntry>();
  private sceneMissing = false;
  private sceneLoadGen = 0;
  private loadingSceneId: string | null = null;

  private cameraModeOverride: 'follow' | 'focus' | 'overview' | null = null;
  private focusTargetOverride: TownStageTarget | null = null;
  private guidedPos: StageVec3 | null = null;
  private guidedActor: ActorState | undefined;

  private active = true;
  private reentryPending = false;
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

  private pointerDownPos: { x: number; y: number; id: number } | null = null;
  private pointerLastPos: { x: number; y: number } | null = null;
  private pointerDragged = false;
  private dispatchingFloorTap: TownPoint | null = null;
  private readonly raycaster = new THREE.Raycaster();

  constructor(
    mount: HTMLElement,
    options: TownStageOptions,
    config: ThreeTownStageFactoryConfig = {},
  ) {
    this.mount = mount;
    this.config = config;
    this.snapshot = this.withSymbols(validatedSnapshot(options.initial));
    this.viewport = options.viewport;
    this.defaultAntialias = config.antialias ?? options.quality.maxPixelRatio > 1.5;
    this.quality = {
      maxPixelRatio: Math.min(
        MOBILE_STAGE_LIMITS.maxPixelRatio,
        Math.max(1, options.quality.maxPixelRatio || MOBILE_TOWN_STAGE_QUALITY.maxPixelRatio),
      ),
      shadows: options.quality.shadows,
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
    for (const id of config.lockedDoorIds ?? []) this.lockedDoorIds.add(id);
    this.living = new LivingTown({
      actors: this.actors,
      emit: (event) => { this.emit(event); },
      resolveTarget: (target) => this.resolveTargetWorldPos(target),
      isReducedMotion: () => this.isReducedMotion(),
      elapsedSec: () => this.elapsedSec,
      isActionControlled: (actorId) => this.actionRunner.isActorControlled(actorId),
      isLoading: () => this.loadingSceneId !== null,
      renderNow: () => { this.renderNow(); },
      descriptor: () => this.currentDescriptor,
      builtScene: () => this.builtScene,
      nav: () => this.navController,
      setNav: (controller) => { this.navController = controller; },
      navInputs: () => ({
        portals: this.currentDescriptor ? collectSceneNavPortals(this.currentDescriptor, this.config.navPortals) : [],
        lockedDoorIds: this.lockedDoorIds,
      }),
    });
    this.actionRunner = new TownActionRunner({
      getSnapshot: () => this.snapshot,
      getDescriptor: () => this.currentDescriptor,
      getBuiltScene: () => this.builtScene,
      getNavController: () => this.navController,
      getActors: () => this.actors,
      getDynamicItems: () => this.dynamicItems,
      getGlbLoader: () => this.glbLoader,
      getConfig: () => this.config,
      isReducedMotion: () => this.isReducedMotion(),
      isDisposed: () => this.disposed,
      cancelActorWalk: (actorId) => {
        cancelActorWalkById(this.actors, actorId, (reqId, reason) => { this.emit({ type: 'rejected', requestId: reqId, reason }); });
      },
      renderNow: () => { this.renderNow(); },
      scheduleLoopIfNeeded: () => { this.scheduleLoopIfNeeded(); },
      syncItems: () => { this.syncItems(this.snapshot); },
    });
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
      this.events.queueStartup({
        type: 'error',
        code: 'webglUnavailable',
        detail: 'WebGL2 rendering context unavailable for ThreeTownStage.',
      });
      return;
    }

    this.canvas = renderer.domElement;
    this.renderer = renderer;
    renderer.shadowMap.enabled = this.quality.shadows;
    if (this.quality.shadows) {
      renderer.shadowMap.type = THREE.PCFShadowMap;
    }
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = BASE_TONE_MAPPING_EXPOSURE;
    renderer.setPixelRatio(this.dprController.currentPixelRatio);
    renderer.setSize(Math.max(1, Math.round(this.viewport.width)), Math.max(1, Math.round(this.viewport.height)), false);
    this.mount.appendChild(renderer.domElement);

    const scene = new THREE.Scene();
    this.scene = scene;

    const camera = new THREE.PerspectiveCamera(44, 1, 0.1, 120);
    this.camera = camera;
    this.frameCamera();

    const hemi = new THREE.HemisphereLight();
    const key = new THREE.DirectionalLight();
    key.position.set(8.5, 8.0, 7.5);
    key.castShadow = this.quality.shadows;
    if (this.quality.shadows) {
      key.shadow.mapSize.set(2048, 2048);
    }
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
      this.events.queueStartup({ type: 'ready', sceneId: this.snapshot.sceneId });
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
      this.actionRunner.onReducedMotionEnabled();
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
    this.handlePointerCancel();
    this.contextLost = true;
    this.contextLostCount += 1;
    this.stopLoop();
    this.rejectAllActiveWalks('unreachable');
    this.actionRunner.onContextLost();
    this.releaseLostContextGpuResources();
    this.emit({ type: 'contextLost' });
  };

  private readonly handleContextRestored = (): void => {
    if (this.disposed) return;
    this.contextLost = false;
    if (this.renderer && this.camera) {
      this.renderer.shadowMap.enabled = this.quality.shadows;
      if (this.quality.shadows) {
        this.renderer.shadowMap.type = THREE.PCFShadowMap;
      }
      this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
      this.renderer.toneMappingExposure = BASE_TONE_MAPPING_EXPOSURE;
      this.renderer.setPixelRatio(this.dprController.currentPixelRatio);
      this.renderer.setSize(Math.max(1, Math.round(this.viewport.width)), Math.max(1, Math.round(this.viewport.height)), false);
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
    if (event.target !== this.canvas || this.pointerDownPos) return;
    if (event.isTrusted) this.canvas.setPointerCapture(event.pointerId);
    this.beacon?.press(event, this.canvas, this.viewport, this.camera, this.raycaster);
    this.pointerDownPos = { x: event.clientX, y: event.clientY, id: event.pointerId };
    this.pointerLastPos = { x: event.clientX, y: event.clientY };
    this.pointerDragged = false;
    void this.sfxEngine?.unlock();
  };

  private readonly handlePointerMove = (event: PointerEvent): void => {
    if (this.disposed || this.contextLost) return;
    if (!this.pointerDownPos || event.pointerId !== this.pointerDownPos.id || !this.pointerLastPos) return;
    const totalDist = Math.hypot(
      event.clientX - this.pointerDownPos.x,
      event.clientY - this.pointerDownPos.y,
    );
    if (totalDist > 6 || this.pointerDragged) {
      const dx = event.clientX - this.pointerLastPos.x;
      const dy = event.clientY - this.pointerLastPos.y;
      this.pointerDragged = true;
      // The active frame loop already smooths the view using real elapsed time.
      if (this.cameraController.applyOrbitDrag(dx, dy) && this.rafId === null) {
        this.refreshCameraView();
      }
      this.pointerLastPos = { x: event.clientX, y: event.clientY };
    }
  };

  private readonly handlePointerCancel = (event?: PointerEvent): void => {
    if (event && event.pointerId !== this.pointerDownPos?.id) return;
    this.pointerDownPos = null;
    this.pointerLastPos = null;
    this.pointerDragged = false;
  };

  private readonly handlePointerUp = (event: PointerEvent): void => {
    if (!this.pointerDownPos || event.pointerId !== this.pointerDownPos.id) return;
    const start = this.pointerDownPos;
    const wasDragged = this.pointerDragged;
    this.handlePointerCancel();

    if (this.disposed || this.contextLost || !this.canvas || !this.scene || !this.camera) return;
    const moveDist = Math.hypot(event.clientX - start.x, event.clientY - start.y);
    if (wasDragged || moveDist >= 10) return;

    const { x, y } = canvasPoint(event, this.canvas, this.viewport);
    const picked = this.beacon?.release(this.currentDescriptor?.floorSpace) ?? this.pickAtScreenInternal(x, y);
    if (!picked) return;
    // The host first tests the true floor hit against bound props. Only a
    // walkTo sent in response to the tap should snap through solid furniture.
    this.dispatchingFloorTap = picked.target.kind === 'point' ? picked.floorPoint : null;
    try {
      this.emit({ type: 'tap', target: picked.target, point: picked.floorPoint });
    } finally {
      this.dispatchingFloorTap = null;
    }
  };

  subscribe(listener: (event: TownStageEvent) => void): () => void {
    return this.events.subscribe(listener);
  }

  private emit(event: TownStageEvent): void {
    this.events.emit(event);
  }

  private emitLoadEvent(isInitial: boolean, event: TownStageEvent): void {
    if (isInitial) {
      this.events.queueStartup(event);
    } else {
      this.emit(event);
    }
  }

  /** The snapshot with its spot and anchor ids placed on the scene they name, when it is known. */
  private withSymbols(snapshot: TownStageSnapshot): TownStageSnapshot {
    const current = this.currentDescriptor?.id === snapshot.sceneId ? this.currentDescriptor : null;
    return resolveSnapshotSymbols(snapshot, current ?? this.config.sceneResolver?.(snapshot.sceneId) ?? null);
  }

  /** The shutters as the snapshot's aperture says, else as the host last set them, else free. */
  private shutterOverride(): boolean | null {
    return shutterApertureOpen(this.snapshot, this.currentDescriptor) ?? this.shuttersOpenOverride;
  }

  /** Frames the camera inside the HUD's safe area (`safeInsets`) of the viewport. */
  private frameCamera(): void {
    if (this.camera) frameCameraInSafeArea(this.camera, this.viewport, resolveSafeInsets(this.viewport, this.snapshot));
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

  /** Runs the load with stage events held back while its synchronous segments run. */
  private loadScene(snapshot: TownStageSnapshot, isInitial: boolean): Promise<boolean> {
    const seg = this.events.segments();
    seg.resume();
    return this.loadSceneBody(snapshot, isInitial, seg);
  }

  private async loadSceneBody(
    snapshot: TownStageSnapshot,
    isInitial: boolean,
    seg: GateSegments,
  ): Promise<boolean> {
    try {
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

      seg.pause();
      const asyncResolved = await resolveStageAsyncNavAndSpatial({
        sceneId: descriptor.id,
        navMeshResolver: this.config.navMeshResolver,
        spatialRoomResolver: this.config.spatialRoomResolver,
        isStale: () => this.disposed || myLoadGen !== this.sceneLoadGen,
        onAssetError: (detail) => {
          this.emitLoadEvent(isInitial, { type: 'error', code: 'assetLoadFailed', detail });
        },
      });
      seg.resume();
      if (asyncResolved.stale) {
        return false;
      }
      const resolvedNavMesh = asyncResolved.navMesh;
      const resolvedSpatialRoom = asyncResolved.spatialRoom;

      const assetIds = collectSceneAssetIds(descriptor, snapshot, this.config.actionAssetIds);
      if (assetIds.length > 0 && this.shouldPreloadGlbs()) {
        seg.pause();
        await this.glbLoader.preload(assetIds, (assetId, error) => {
          if (this.disposed || myLoadGen !== this.sceneLoadGen) return;
          const message = error instanceof Error ? error.message : String(error);
          this.emitLoadEvent(isInitial, {
            type: 'error',
            code: 'assetLoadFailed',
            detail: `Failed to load GLB "${assetId}": ${message}`,
          });
        });
        seg.resume();
        if (this.disposed || myLoadGen !== this.sceneLoadGen) {
          return false;
        }
      }

      let nextPbrRelease: (() => void) | null = null;
      const rawBaseUrl = this.config.texturesBaseUrl;
      const pbrBaseUrl =
        rawBaseUrl === undefined ? DEFAULT_PBR_TEXTURES_BASE_URL : rawBaseUrl;
      if (
        resolveFamilyHouseRoomKey(descriptor.id) !== null &&
        pbrBaseUrl !== null &&
        pbrBaseUrl !== ''
      ) {
        seg.pause();
        nextPbrRelease = await acquirePbrTextures(pbrBaseUrl);
        seg.resume();
        if (this.disposed || myLoadGen !== this.sceneLoadGen) {
          nextPbrRelease();
          return false;
        }
      }

      this.clearSceneObjects();
      this.pbrRelease?.();
      this.pbrRelease = nextPbrRelease;
      this.shuttersOpenOverride = null;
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
        {
          shadowsEnabled: this.quality.shadows,
          texturesBaseUrl: this.config.texturesBaseUrl,
          anisotropy: this.quality.maxPixelRatio <= 1.5 ? 1 : 4,
        },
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
        this.living.initialObstacles(descriptor),
      );
      this.living.onRoomBuilt(descriptor, resolvedNavMesh);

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
      this.frameCamera();
      this.handlePointerCancel();
      this.cameraController.resetForScene(descriptor.camera);
      this.cameraModeOverride = null;
      this.focusTargetOverride = null;

      const latestSnapshot = this.snapshot;
      this.applyLighting();
      const { missingAssetIds } = this.reconcileAll(latestSnapshot);
      built.update?.(0, this.elapsedSec, true);
      if (missingAssetIds.length > 0 && this.shouldPreloadGlbs()) {
        void this.preloadMissingActorAssets(missingAssetIds, myLoadGen, latestSnapshot.sceneId);
      }
      this.evaluateSpatialTriggers(this.isReducedMotion());
      this.syncCamera(true);
      this.updateOcclusion();

      return true;
    } finally {
      seg.pause();
    }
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
    this.living.onRoomCleared();
    this.actionRunner.clearAllHeldProps();
    this.occlusionManager.reset();
    clearStageSceneObjects({
      scene: this.scene,
      builtScene: this.builtScene,
      roomRegistry: this.roomRegistry,
      actors: this.actors,
      dynamicItems: this.dynamicItems,
      spatialIndex: this.spatialIndex,
      beacon: this.beacon,
    });
    this.builtScene = null;
    this.currentDescriptor = null;
    this.navController = null;
    this.roomRegistry = null;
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

  private reconcileAll(
    snapshot: TownStageSnapshot,
    reentering = false,
    settledTurns?: ReadonlySet<string>,
  ): { readonly missingAssetIds: readonly string[] } {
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
      (requestId, reason) => { this.emit({ type: 'rejected', requestId, reason }); },
      this.spatialIndex,
      this.quality.shadows,
      (actorId) => this.actionRunner.isActorControlled(actorId),
      reentering ? this.navController : null,
      settledTurns,
    );
    reconcileDoorwaysState(this.builtScene, snapshot);
    syncFamilyHouseAutoShutters(
      this.builtScene, this.currentDescriptor, this.actors, this.shutterOverride(), this.elapsedSec,
    );
    if (reduced) this.builtScene.update?.(0, this.elapsedSec, true);
    this.syncItems(snapshot);
    this.living.reconcile(snapshot, reduced);
    return { missingAssetIds };
  }

  private syncItems(snapshot: TownStageSnapshot): void {
    if (!this.scene || !this.builtScene || !this.currentDescriptor) return;
    const reduced = this.isReducedMotion();
    const { guidedPos, guidedFloorY, guidedTarget } = reconcileItemsState(
      this.scene, this.builtScene, this.currentDescriptor, snapshot, this.dynamicItems,
      this.quality.shadows, this.config.palette, this.actionRunner.getHiddenHeldPropIds(), this.actors,
    );
    this.guidedActor = guidedTarget?.kind === 'actor' ? this.actors.get(guidedTarget.id) : undefined;
    const door = this.builtScene.doorways.find((entry) => entry.highlighted)?.spec;
    if (!guidedPos && door) {
      // Mark low thresholds directly. Stand clear of walls and porch roofs on tall doors.
      this.guidedPos = { ...door.position, y: door.hitBox.maxY + 0.25 };
      const anchor = door.isFrontThreshold ? door.position : door.walkTo;
      const y = Math.min(this.guidedPos.y, anchor.y + 1.7);
      this.beacon?.setTarget({ ...anchor, y }, anchor.y + 0.03, reduced, door.id);
    } else {
      this.guidedPos = guidedPos;
      this.beacon?.setTarget(guidedPos, guidedFloorY, reduced, guidedTarget, this.guidedActor?.rig);
    }
  }

  setShuttersOpen(open: boolean): void {
    if (this.disposed) return;
    this.shuttersOpenOverride = open;
    syncFamilyHouseAutoShutters(
      this.builtScene, this.currentDescriptor, this.actors, this.shutterOverride(), this.elapsedSec,
    );
    this.syncItems(this.snapshot);
    this.builtScene?.update?.(0, this.elapsedSec, this.isReducedMotion());
    this.renderNow();
  }

  apply(snapshot: TownStageSnapshot): void {
    this.events.run(() => { this.applyNow(snapshot); });
  }

  private applyNow(snapshot: TownStageSnapshot): void {
    if (this.disposed) return;
    const next = this.withSymbols(validatedSnapshot(snapshot));
    const prev = this.snapshot;
    // Only a host apply consumes re-entry. Asset preloads can also reconcile the scene.
    const reentering = this.reentryPending;
    this.reentryPending = false;
    this.snapshot = next;

    if (!this.scene || !this.camera) return;

    this.actionRunner.onSnapshotApplied(prev, next);

    if (!this.sceneMissing && this.loadingSceneId === next.sceneId) return;

    if (next.sceneId !== prev.sceneId || this.sceneMissing || this.loadingSceneId !== null) {
      // Pending turns end now: staying actors settle, the rest are rejected, before the async load.
      this.living.kinetics.onApply(new Set(next.actors.map((a) => a.id)));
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
    const settledTurns = this.living.kinetics.onApply(new Set(next.actors.map((a) => a.id)));
    const { missingAssetIds } = this.reconcileAll(next, reentering, settledTurns);
    if (missingAssetIds.length > 0 && this.shouldPreloadGlbs()) {
      void this.preloadMissingActorAssets(missingAssetIds, this.sceneLoadGen, next.sceneId);
    }
    if (this.isReducedMotion()) {
      this.settleActiveWalksForReducedMotion();
      this.actionRunner.onReducedMotionEnabled();
    }
    this.evaluateSpatialTriggers(this.isReducedMotion());
    this.frameCamera();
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
    this.living.kinetics.settleAll();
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
    this.events.run(() => { this.sendNow(command); });
  }

  private sendNow(command: TownStageCommand): void {
    const { requestId } = command;
    if (this.disposed) {
      this.emit({ type: 'rejected', requestId, reason: 'disposed' });
      return;
    }

    switch (command.type) {
      case 'walkTo': {
        this.actionRunner.onCommandForActor('walkTo', command.actorId);
        this.living.kinetics.settleById(command.actorId);
        this.handleWalkTo(command.requestId, command.actorId, resolveWalkDestination(this.currentDescriptor, command.to, command.spotId));
        return;
      }
      case 'turnTo': {
        this.actionRunner.onCommandForActor('turnTo', command.actorId);
        this.living.kinetics.turnTo(command);
        this.scheduleLoopIfNeeded();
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
        this.actionRunner.onCommandForActor('playAnimation', command.actorId);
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
        this.living.kinetics.recordPulse(targetPos);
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

    const obstacles = this.living.prepareWalk(actorId);
    const result = executeActorWalkCommand({
      ...(obstacles ? { obstacles } : {}),
      requestId,
      actor,
      to,
      fromFloorTap: actor.kind === 'player' && this.dispatchingFloorTap?.x === to.x && this.dispatchingFloorTap.y === to.y,
      descriptor: this.currentDescriptor,
      builtScene: this.builtScene,
      navController: this.navController,
      reducedMotion: this.isReducedMotion(),
      onReject: (id, reason) => { this.emit({ type: 'rejected', requestId: id, reason }); },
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
    this.living.syncNav();
  }

  private rejectAllActiveWalks(reason: 'unreachable' | 'disposed'): void {
    rejectAllActorWalks(this.actors, reason, (id, why) => { this.emit({ type: 'rejected', requestId: id, reason: why }); });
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

  private syncCamera(snap: boolean, dt = 0.016): void {
    if (!this.camera || !this.currentDescriptor) return;
    if (this.guidedActor && this.guidedPos instanceof THREE.Vector3) this.guidedPos.copy(this.guidedActor.rig.root.position);
    const inputs = resolveStageCameraInputs(
      this.snapshot,
      this.currentDescriptor,
      this.builtScene,
      this.actors,
      this.dynamicItems,
      this.cameraModeOverride,
      this.focusTargetOverride,
    );
    const room = resolveFamilyHouseRoomKey(this.currentDescriptor.id);
    const cameraInputs = {
      mode: inputs.mode,
      playerPos: inputs.playerPos,
      focusTargetPos: inputs.mode === 'follow' ? this.guidedPos : inputs.focusTargetPos,
      walkBounds: this.currentDescriptor.walkBounds,
      sceneCamera: this.currentDescriptor.camera,
      frontPorch: room === 'front',
      interior: room && room !== 'front' ? this.currentDescriptor.shell : undefined,
      reducedMotion: this.isReducedMotion(),
    };
    if (snap) {
      this.cameraController.snap(this.camera, cameraInputs);
    } else {
      this.cameraController.update(this.camera, dt, cameraInputs);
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
    this.renderer.setSize(Math.max(1, Math.round(viewport.width)), Math.max(1, Math.round(viewport.height)), false);
    this.frameCamera();
    this.syncCamera(this.isReducedMotion());
    this.updateOcclusion();
    this.renderNow();
  }

  setActive(active: boolean): void {
    if (this.disposed) return;
    if (active && !this.active) this.reentryPending = true;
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
      if (this.disposed || !this.active || this.contextLost || this.isReducedMotion()) return;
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
    this.events.run(() => { this.stepFrameBody(nowMs); });
  }

  private stepFrameBody(nowMs: number): void {
    if (!this.renderer || !this.scene || !this.camera || !this.currentDescriptor || !this.builtScene) return;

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
      this.actionRunner.onReducedMotionEnabled();
    }
    if (this.active) {
      this.actionRunner.step(simDt);
    }
    this.living.kinetics.step(simDt);
    const built = this.builtScene;
    const { completedWalks, rejectedWalks } = stepStageActorsSimulation({
      actors: this.actors,
      builtScene: built,
      navController: this.navController,
      simDt,
      elapsedSec: this.elapsedSec,
      reduced,
      onFootstep: () => {
        this.sfxEngine?.playFootstep();
      },
      isActionControlled: (actorId) => this.actionRunner.isActorControlled(actorId),
      isActionActive: (actorId) => this.actionRunner.isActorInActiveAction(actorId),
      kinetics: this.living.kinetics,
    });
    this.living.frame(simDt, this.elapsedSec, reduced);

    updateBuiltAnimals(this.builtScene, simDt, reduced);
    syncFamilyHouseAutoShutters(built, this.currentDescriptor, this.actors, this.shutterOverride(), this.elapsedSec);
    built.update?.(simDt, this.elapsedSec, reduced);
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

    this.syncCamera(reduced, simDt);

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

  private renderNow(): void {
    if (
      this.disposed ||
      this.contextLost ||
      !this.renderer ||
      !this.scene ||
      !this.camera ||
      !this.active ||
      this.renderer.getContext().isContextLost()
    ) {
      return;
    }
    syncStageFadeVisuals(
      this.renderer,
      BASE_TONE_MAPPING_EXPOSURE,
      this.cameraController.getState().fadeOpacity,
      this.isReducedMotion(),
    );
    this.beacon?.update(this.elapsedSec, this.isReducedMotion());
    this.actionRunner.syncCarriedVessels();
    this.renderer.render(this.scene, this.camera);
  }

  getStats(): StageBudgetStats {
    return createStageBudgetStats({
      renderer: this.renderer,
      currentFps: this.currentFps,
      pixelRatio: this.dprController.currentPixelRatio,
      roomSwitches: this.roomSwitches,
      contextLostCount: this.contextLostCount,
      currentSceneId: this.snapshot.sceneId,
      activeConcurrentGlbs: this.glbLoader.activeConcurrentLoads,
      peakConcurrentGlbs: this.glbLoader.peakConcurrentLoads,
      quality: this.quality,
    });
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
    return projectStageTarget(
      target,
      this.camera,
      this.builtScene,
      this.currentDescriptor,
      this.actors,
      this.dynamicItems,
      this.viewport.width,
      this.viewport.height, this.snapshot.camera.mode === 'overview' && !this.cameraModeOverride,
    );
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
      this.currentDescriptor.elevationZones,
      resolveFamilyHouseRoomKey(this.currentDescriptor.id) === 'front' ? this.currentDescriptor.walkBounds : undefined,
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

  startAction(request: TownActionRequest): void {
    this.living.kinetics.settleById(request.actor.id);
    this.events.run(() => { this.actionRunner.startAction(request); });
  }

  releaseAction(actionId: string): void {
    this.events.run(() => { this.actionRunner.releaseAction(actionId); });
  }

  cancelAction(actionId: string): void {
    this.events.run(() => { this.actionRunner.cancelAction(actionId); });
  }

  subscribeActions(listener: (event: TownActionEvent) => void): () => void {
    return this.actionRunner.subscribeActions(listener);
  }

  getActionStateForTest(actionId: string): ActionStateSnapshotForTest | null {
    return this.actionRunner.getActionStateForTest(actionId);
  }

  getHeldPropOwner(propId: string): TownActionActorRef | null {
    return this.actionRunner.getHeldPropOwner(propId);
  }

  dispose(): void {
    this.events.run(() => { this.disposeNow(); });
  }

  private disposeNow(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.active = false;
    this.stopLoop();
    this.rejectAllActiveWalks('disposed');
    this.living.onDispose();
    this.actionRunner.onDispose();
    this.unbindEvents();

    this.clearSceneObjects();
    this.pbrRelease?.();
    this.pbrRelease = null;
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
    this.events.clearStartup();
  }
}
