import type {
  SpatialRoom,
  TownStage,
  TownStageActions,
  TownStageAnimation,
  TownStageFactory,
  TownStageTarget,
} from '@coqui/contracts';
import type { NavMesh } from 'navcat';
import type * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import type { RoomNavController, StageNavPortal } from './nav-locomotion.ts';
import type { SpatialTriggerEntry, StageSpatialTriggerEvent } from './spatial-index.ts';

import type { SceneDoorway, SceneMaterialPreset, TownSceneDescriptor, Vec3 } from './scenes/types.ts';

export type {
  Vec3 as StageVec3,
  WorldBox3 as StageWorldBox3,
  WalkBounds as StageWalkBounds,
  ElevationZone as StageElevationZone,
  FloorSpaceMapping as StageFloorSpaceMapping,
  SceneShellKind as StageSceneShellKind,
  SceneOutdoorKind as StageSceneOutdoorKind,
  SceneSourceKind as StageSceneSourceKind,
  SceneMaterialPreset as StageMaterialPreset,
  SceneAtmospherePreset as StageAtmospherePreset,
  SceneWindowSpec as StageSceneWindowSpec,
  SceneShell as StageSceneShell,
  SceneSpot as StageSceneSpot,
  SceneObstacle as StageSceneObstacle,
  ScenePropPlacement as StageScenePropPlacement,
  SceneNpcAnchor as StageSceneNpcAnchor,
  SceneSignAnchor as StageSceneSignAnchor,
  SceneOverlayBinding as StageSceneOverlayBinding,
  SceneInteractionAnchor as StageInteractionAnchor,
  SceneCameraConfig as StageCameraConfig,
  MobileSceneGuardrails as StageMobileGuardrails,
} from './scenes/types.ts';

export interface StageCameraZoneSpec {
  readonly id: string;
  readonly polygon: ReadonlyArray<readonly [number, number]>;
  readonly floor?: number;
  readonly cornerHint?: TownRoomCorner;
}

export interface StageSceneDoorway extends SceneDoorway {
  readonly locked?: boolean;
  readonly traversal?: 'oneWay' | 'bidirectional';
}

export interface StageSceneDescriptor extends Omit<TownSceneDescriptor, 'schemaVersion' | 'doorways'> {
  readonly schemaVersion: number;
  readonly doorways: readonly StageSceneDoorway[];
  readonly navMesh?: NavMesh | string;
  readonly navPortals?: readonly StageNavPortal[] | undefined;
  readonly spatialRoom?: SpatialRoom;
  readonly floorIndex?: number;
  readonly cameraZones?: readonly StageCameraZoneSpec[];
}

export type TownSceneResolver = (sceneId: string) => StageSceneDescriptor | null;

export type TownRoomCorner = 'se' | 'sw' | 'nw' | 'ne';

export type TownStageZoomStep = 1 | 2;

export type TownStageTurnMode = 'quarter_turn_fade' | 'smooth_turn';

export const HITBOX_LAYER = 1 as const;

export const MOBILE_STAGE_LIMITS = Object.freeze({
  maxPixelRatio: 1.5,
  adaptiveFloorPixelRatio: 1.25,
  maxConcurrentGlbs: 6,
  maxDrawCalls: 60,
  maxVisibleTriangles: 50_000,
  maxTextureEdge: 512,
  shadowMapEnabled: false,
  floatPmremEnabled: false,
});

export interface StageBudgetStats {
  readonly fps: number;
  readonly draws: number;
  readonly triangles: number;
  readonly geometries: number;
  readonly textures: number;
  readonly pixelRatio: number;
  readonly roomSwitches: number;
  readonly contextLostCount: number;
  readonly currentSceneId: string;
  readonly activeConcurrentGlbs: number;
  readonly peakConcurrentGlbs: number;
  readonly shadowMapEnabled: boolean;
  readonly floatPmremEnabled: boolean;
}

export interface StageCameraState {
  readonly corner: TownRoomCorner;
  readonly zoomStep: TownStageZoomStep;
  readonly turnMode: TownStageTurnMode;
  readonly freeOrbitEnabled: boolean;
  readonly cornerPinnedByUser: boolean;
  readonly zoomPinnedByUser: boolean;
  readonly fadeOpacity: number;
  readonly yawRadians: number;
  readonly orbitYawOffset: number;
  readonly orbitPitchOffset: number;
  readonly position: Vec3;
  readonly target: Vec3;
}

export interface StageScreenProjection {
  readonly x: number;
  readonly y: number;
  readonly visible: boolean;
}

export interface CharacterPoseDiagnostics {
  readonly id: string;
  readonly headY: number;
  readonly handY: number;
  readonly handSocketY: number;
  readonly handToHeadDy: number;
  readonly handToHeadDist: number;
  readonly hasHeldProp: boolean;
  readonly leftFootY: number;
  readonly rightFootY: number;
  readonly footDeltaY: number;
  readonly footDeltaZ: number;
  readonly hipsY: number;
  readonly shoulderY: number;
  readonly animState: TownStageAnimation;
}

export interface StageRigDiagnostics {
  readonly sceneId: string;
  readonly player: CharacterPoseDiagnostics | null;
  readonly npcs: readonly CharacterPoseDiagnostics[];
}

export interface StageLayoutAuditResult {
  readonly ok: boolean;
  readonly issues: readonly string[];
}

export interface ThreeTownStageRendererAdapter {
  readonly domElement: HTMLCanvasElement;
  readonly shadowMap: {
    enabled: boolean;
    type?: THREE.ShadowMapType;
  };
  toneMapping: THREE.ToneMapping;
  toneMappingExposure: number;
  readonly info: {
    readonly render: {
      readonly calls: number;
      readonly triangles: number;
    };
    readonly memory: {
      readonly geometries: number;
      readonly textures: number;
    };
  };
  setPixelRatio(value: number): void;
  getPixelRatio(): number;
  setSize(width: number, height: number, updateStyle?: boolean): void;
  getContext(): { isContextLost(): boolean } | WebGLRenderingContext | WebGL2RenderingContext;
  render(scene: THREE.Object3D, camera: THREE.Camera): void;
  forceContextLoss?(): void;
  dispose(): void;
}

export type ThreeTownStageRendererFactory = (
  canvas: HTMLCanvasElement,
  options: { readonly antialias: boolean; readonly powerPreference: WebGLPowerPreference },
) => ThreeTownStageRendererAdapter;

export type ThreeTownStagePaletteOverrides = Readonly<Partial<Record<SceneMaterialPreset, THREE.Color>>>;

export type TownActionClipResolution =
  | THREE.AnimationClip
  | { readonly clip: THREE.AnimationClip; readonly contactBeatsSec?: readonly number[] }
  | 'missing'
  | null
  | undefined;

export type TownActionClipResolver = (
  action: string,
  actorId: string,
  context: { readonly roomId: string; readonly sceneId: string },
) => TownActionClipResolution;

export interface ThreeTownStageFactoryConfig {
  readonly sceneResolver?: TownSceneResolver | undefined;
  readonly navMeshResolver?:
    | ((sceneId: string) => NavMesh | string | null | Promise<NavMesh | string | null>)
    | undefined;
  readonly navPortals?: readonly StageNavPortal[] | undefined;
  readonly spatialRoomResolver?:
    | ((sceneId: string) => SpatialRoom | null | Promise<SpatialRoom | null>)
    | undefined;
  readonly onSpatialTrigger?: ((event: StageSpatialTriggerEvent) => void) | undefined;
  readonly lockedDoorIds?: Iterable<string> | undefined;
  readonly allowFallbackScene?: boolean | undefined;
  readonly palette?: ThreeTownStagePaletteOverrides | undefined;
  readonly turnMode?: TownStageTurnMode | undefined;
  readonly freeOrbitEnabled?: boolean | undefined;
  readonly maxConcurrentGlbs?: number | undefined;
  readonly antialias?: boolean | undefined;
  readonly createRenderer?: ThreeTownStageRendererFactory | undefined;
  readonly loadGltf?: ((url: string) => Promise<GLTF>) | undefined;
  readonly texturesBaseUrl?: string | null | undefined;
  readonly sfxEnabled?: boolean | undefined;
  readonly actionClipResolver?: TownActionClipResolver | undefined;
  readonly requireAuthoredActionClips?: boolean | undefined;
  readonly actionAssetIds?: Readonly<Record<string, string>> | undefined;
}

export interface ThreeTownStageController extends TownStage, TownStageActions {
  getStats(): StageBudgetStats;
  getCameraState(): StageCameraState;
  setCorner(corner: TownRoomCorner, pin?: boolean): void;
  cycleCorner(step?: 1 | -1): void;
  setZoomStep(step: TownStageZoomStep, pin?: boolean): void;
  toggleZoomStep(): void;
  setTurnMode(mode: TownStageTurnMode): void;
  setFreeOrbitEnabled(enabled: boolean): void;
  setShuttersOpen?(open: boolean): void;
  getRigDiagnostics(): StageRigDiagnostics | null;
  projectTargetToScreen(target: TownStageTarget): StageScreenProjection | null;
  pickTargetAtScreenPos(x: number, y: number): TownStageTarget | null;
  auditActiveSceneLayout(): StageLayoutAuditResult;
  setDoorLocked(doorId: string, locked: boolean): void;
  setLockedDoorIds(ids: Iterable<string>): void;
  getActiveSpatialTriggers(actorId?: string): readonly SpatialTriggerEntry[];
  querySpatialTriggersAt(
    x: number,
    z: number,
    floor?: number,
    queryRadius?: number,
  ): readonly SpatialTriggerEntry[];
  getNavController(): RoomNavController | null;
  stepFrameForTest(nowMs: number): void;
}

export type ThreeTownStageFactoryInterface = TownStageFactory<HTMLElement>;

export function getUserData(target: { readonly userData: object }): Record<string, unknown> {
  return target.userData as Record<string, unknown>;
}

export type TypedMesh = THREE.Mesh;

export function isMesh(obj: object): obj is THREE.Mesh {
  return 'isMesh' in obj && (obj as { isMesh?: unknown }).isMesh === true;
}

export function isInstancedMesh(obj: object): obj is THREE.InstancedMesh {
  return 'isInstancedMesh' in obj && (obj as { isInstancedMesh?: unknown }).isInstancedMesh === true;
}

export function isSkinnedMesh(obj: object): obj is THREE.SkinnedMesh {
  return 'isSkinnedMesh' in obj && (obj as { isSkinnedMesh?: unknown }).isSkinnedMesh === true;
}

export function isBone(obj: object): obj is THREE.Bone {
  return 'isBone' in obj && (obj as { isBone?: unknown }).isBone === true;
}
