import type {
  CefrLevel,
  SpatialRoom,
  TownDoorwayDirection,
  TownDoorwayTargetKind,
  TownPoint,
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

export interface StageVec3 {
  readonly x: number;
  readonly y: number;
  readonly z: number;
}

export interface StageWorldBox3 {
  readonly minX: number;
  readonly minY: number;
  readonly minZ: number;
  readonly maxX: number;
  readonly maxY: number;
  readonly maxZ: number;
}

export interface StageWalkBounds {
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
}

export interface StageElevationZone {
  readonly id: string;
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
  readonly y: number;
  readonly rampSouthToY?: number;
  readonly rampMinZ?: number;
  readonly rampMaxZ?: number;
}

export interface StageFloorSpaceMapping {
  readonly minLx: number;
  readonly maxLx: number;
  readonly minLy: number;
  readonly maxLy: number;
  readonly minWx: number;
  readonly maxWx: number;
  readonly minWz: number;
  readonly maxWz: number;
}

export type StageSceneShellKind = 'home' | 'shop' | 'outdoor';

export type StageSceneOutdoorKind = 'plaza' | 'park' | 'beach' | 'busStop';

export type StageSceneSourceKind = 'house_spike' | 'authored_3d' | 'generic_3d';

export type StageMaterialPreset =
  | 'terracotta_tile'
  | 'interior_plaster'
  | 'bedroom_plaster'
  | 'bath_mosaic_floor'
  | 'bath_wet_wall'
  | 'mahogany'
  | 'mahogany_trim'
  | 'mahogany_shuttered'
  | 'cream_trim'
  | 'white_plaster'
  | 'plinth_stone'
  | 'cedar_rafters'
  | 'wrought_iron'
  | 'brass'
  | 'warm_amber_glass'
  | 'window_glow'
  | 'linen_curtain'
  | 'sheer_curtain'
  | 'caribbean_rug'
  | 'bedroom_rug'
  | 'azulejo_backsplash'
  | 'quartz_counter'
  | 'butcher_block'
  | 'shower_glass'
  | 'adoquines_street'
  | 'sidewalk_stone'
  | 'porch_tile'
  | 'navy_zocalo'
  | 'ochre_stucco'
  | 'pastel_coral_wall'
  | 'pastel_mint_wall'
  | 'terracotta_roof'
  | 'patio_coral_pavers'
  | 'patio_stucco'
  | 'home_wood_floor'
  | 'home_kitchen_tile'
  | 'shop_terrazzo'
  | 'shop_mint_wall'
  | 'plaza_stone_pavers'
  | 'park_meadow_grass'
  | 'sandstone_path'
  | 'beach_sand'
  | 'coastal_water'
  | 'asphalt_street';

export type StageAtmospherePreset =
  | 'old_san_juan_day'
  | 'old_san_juan_golden_hour'
  | 'coqui_pueblo_golden_hour'
  | 'warm_interior_day'
  | 'cool_bath_interior'
  | 'courtyard_sunlight'
  | 'tropical_park_day'
  | 'coastal_breeze_day'
  | 'commercial_interior_day';

export interface StageSceneWindowSpec {
  readonly id: string;
  readonly wall: 'north' | 'west' | 'east';
  readonly position: StageVec3;
  readonly width: number;
  readonly height: number;
  readonly hasShutters?: boolean;
  readonly touchAreaId?: string;
}

export interface StageSceneShell {
  readonly kind: StageSceneShellKind;
  readonly outdoorKind?: StageSceneOutdoorKind;
  readonly halfW: number;
  readonly halfD: number;
  readonly wallHeight: number;
  readonly floorMaterial: StageMaterialPreset;
  readonly floorAccentMaterial?: StageMaterialPreset;
  readonly wallMaterial?: StageMaterialPreset;
  readonly wallBaseMaterial?: StageMaterialPreset;
  readonly trimMaterial?: StageMaterialPreset;
  readonly plinthMaterial: StageMaterialPreset;
  readonly atmosphere: StageAtmospherePreset;
  readonly hasWestWall?: boolean;
  readonly hasEastWall?: boolean;
  readonly hasNorthWall?: boolean;
  readonly windows?: readonly StageSceneWindowSpec[];
}

export interface StageSceneSpot {
  readonly id: string;
  readonly position: StageVec3;
  readonly layoutPoint: TownPoint;
}

export interface StageSceneObstacle {
  readonly id: string;
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
  readonly surfaceGroup?: string;
  readonly height?: number;
}

export interface StageCameraZoneSpec {
  readonly id: string;
  readonly polygon: ReadonlyArray<readonly [number, number]>;
  readonly floor?: number;
  readonly cornerHint?: TownRoomCorner;
}

export interface StageSceneDoorway {
  readonly id: string;
  readonly targetKind: TownDoorwayTargetKind;
  readonly targetRoomId: string | null;
  readonly direction: TownDoorwayDirection;
  readonly labelKey: string | null;
  readonly position: StageVec3;
  readonly rotationY: number;
  readonly walkTo: StageVec3;
  readonly arrival: StageVec3;
  readonly hitBox: StageWorldBox3;
  readonly isFrontThreshold?: boolean;
  readonly touchAreaId?: string;
  readonly itemId?: string;
  readonly locked?: boolean;
  readonly traversal?: 'oneWay' | 'bidirectional';
}

export interface StageScenePropPlacement {
  readonly id: string;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly modelId: string | null;
  readonly displayKind: 'glb' | 'architecture' | 'easel' | 'custom_sculpt';
  readonly position: StageVec3;
  readonly rotationY: number;
  readonly targetHeight?: number;
  readonly targetMaxDim?: number;
  readonly surfaceGroup?: string;
  readonly bounds3d: StageWorldBox3;
  readonly hitBox: StageWorldBox3;
  readonly walkTo: StageVec3 | null;
  readonly faceTarget: StageVec3;
  readonly beaconPos?: StageVec3;
  readonly interactive: boolean;
}

export interface StageSceneNpcAnchor {
  readonly id: string;
  readonly npcId: string;
  readonly bodyModelId: string;
  readonly hairModelId: string | null;
  readonly hairTokenId: string;
  readonly position: StageVec3;
  readonly rotationY: number;
  readonly walkTo: StageVec3;
  readonly spotId: string;
  readonly obstacleId?: string;
  readonly interactive: boolean;
}

export interface StageSceneSignAnchor {
  readonly id: string;
  readonly textKey: string;
  readonly position: StageVec3;
  readonly layoutRect: {
    readonly x: number;
    readonly y: number;
    readonly w: number;
    readonly h: number;
  };
}

export interface StageSceneOverlayBinding {
  readonly id: string;
  readonly kind: string;
  readonly stateFlag: string;
  readonly position: StageVec3;
}

export interface StageInteractionAnchor {
  readonly id: string;
  readonly roomId: string;
  readonly kind: 'prop' | 'seat' | 'door' | 'npc';
  readonly linkedPlacementId: string | null;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly approach: StageVec3;
  readonly facing: StageVec3;
  readonly contact: StageVec3;
  readonly seatRoles?: readonly string[];
}

export interface StageCameraConfig {
  readonly position: StageVec3;
  readonly target: StageVec3;
  readonly fov: number;
  readonly supportsCornerTurn: boolean;
}

export interface StageMobileGuardrails {
  readonly maxDevicePixelRatio: number;
  readonly shadowMapEnabled: boolean;
  readonly floatPmremEnabled: boolean;
  readonly maxConcurrentGlbs: number;
  readonly maxVisibleTriangles: number;
  readonly maxTextureEdge: number;
  readonly maxDrawCalls: number;
}

export interface StageSceneDescriptor {
  readonly schemaVersion: number;
  readonly id: string;
  readonly buildingId: string;
  readonly level: CefrLevel;
  readonly sourceKind: StageSceneSourceKind;
  readonly floorSpace: StageFloorSpaceMapping;
  readonly shell: StageSceneShell;
  readonly spawn: StageVec3;
  readonly walkBounds: StageWalkBounds;
  readonly elevationZones: readonly StageElevationZone[];
  readonly spots: Readonly<Record<string, StageSceneSpot>>;
  readonly obstacles: readonly StageSceneObstacle[];
  readonly doorways: readonly StageSceneDoorway[];
  readonly props: readonly StageScenePropPlacement[];
  readonly npcs: readonly StageSceneNpcAnchor[];
  readonly signAnchors: readonly StageSceneSignAnchor[];
  readonly dynamicOverlays: readonly StageSceneOverlayBinding[];
  readonly interactionAnchors?: Readonly<Record<string, StageInteractionAnchor>>;
  readonly camera: StageCameraConfig;
  readonly guardrails: StageMobileGuardrails;
  readonly estimatedArchitectureTriangles: number;
  readonly estimatedArchitectureDrawCalls: number;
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
  readonly position: StageVec3;
  readonly target: StageVec3;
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

export type ThreeTownStagePaletteOverrides = Readonly<Partial<Record<StageMaterialPreset, THREE.Color>>>;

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
