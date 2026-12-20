import type {
  CefrLevel,
  TownDoorwayDirection,
  TownDoorwayTargetKind,
  TownPoint,
  TownSpotPosture,
} from '@coqui/contracts';

export const TOWN_SCENE_SCHEMA_VERSION = 1 as const;

export interface Vec3 {
  readonly x: number;
  readonly y: number;
  readonly z: number;
}

export interface WorldBox3 {
  readonly minX: number;
  readonly minY: number;
  readonly minZ: number;
  readonly maxX: number;
  readonly maxY: number;
  readonly maxZ: number;
}

export interface WalkBounds {
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
}

export interface ElevationZone {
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

export interface FloorSpaceMapping {
  readonly minLx: number;
  readonly maxLx: number;
  readonly minLy: number;
  readonly maxLy: number;
  readonly minWx: number;
  readonly maxWx: number;
  readonly minWz: number;
  readonly maxWz: number;
}

export type SceneShellKind = 'home' | 'shop' | 'outdoor';

export type SceneOutdoorKind = 'plaza' | 'park' | 'beach' | 'busStop';

export type SceneSourceKind = 'house_spike' | 'authored_3d' | 'generic_3d';

export type SceneMaterialPreset =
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

export type SceneAtmospherePreset =
  | 'old_san_juan_day'
  | 'old_san_juan_golden_hour'
  | 'coqui_pueblo_golden_hour'
  | 'warm_interior_day'
  | 'cool_bath_interior'
  | 'courtyard_sunlight'
  | 'tropical_park_day'
  | 'coastal_breeze_day'
  | 'commercial_interior_day';

export interface SceneWindowSpec {
  readonly id: string;
  readonly wall: 'north' | 'west' | 'east';
  readonly position: Vec3;
  readonly width: number;
  readonly height: number;
  readonly hasShutters?: boolean;
  readonly touchAreaId?: string;
}

export interface SceneShell {
  readonly kind: SceneShellKind;
  readonly outdoorKind?: SceneOutdoorKind;
  readonly halfW: number;
  readonly halfD: number;
  readonly wallHeight: number;
  readonly floorMaterial: SceneMaterialPreset;
  readonly floorAccentMaterial?: SceneMaterialPreset;
  readonly wallMaterial?: SceneMaterialPreset;
  readonly wallBaseMaterial?: SceneMaterialPreset;
  readonly trimMaterial?: SceneMaterialPreset;
  readonly plinthMaterial: SceneMaterialPreset;
  readonly atmosphere: SceneAtmospherePreset;
  readonly hasWestWall?: boolean;
  readonly hasEastWall?: boolean;
  readonly hasNorthWall?: boolean;
  readonly windows?: readonly SceneWindowSpec[];
}

export interface SceneSpot {
  readonly id: string;
  readonly position: Vec3;
  readonly layoutPoint: TownPoint;
}

/**
 * A named place a person stands on, published by the scene so the Town feature can stage people
 * and walks by symbol. `reachSpotId` names the stand spot the learner stands on to reach whoever
 * is here, when that is a place of its own (beside them in the same porch bay, or in front of the
 * window they are behind).
 */
export interface SceneStandSpot {
  readonly id: string;
  readonly position: Vec3;
  readonly layoutPoint: TownPoint;
  readonly reachSpotId?: string;
}

/** The ambient verbs a Smart Spot can afford: small things people do at a place, never quests. */
export const AMBIENT_VERBS = [
  'cook',
  'wipeCounter',
  'listenRadio',
  'browseShelf',
  'tendCart',
  'tendPlant',
  'converse',
] as const;
/** One of `AMBIENT_VERBS`. */
export type AmbientVerb = (typeof AMBIENT_VERBS)[number];

/**
 * A place people use, published as a Smart Spot. Its `resourceId` is the canonical coordinate-free
 * resource; several smart spots may alias one resource (every alias repeats its `capacity`). The
 * stage walks a person to `position` and faces them to `facing`.
 */
export interface SceneSmartSpot {
  /** Spot id, unique across `spots`, `standSpots` and `smartSpots`. */
  readonly id: string;
  readonly resourceId: string;
  readonly position: Vec3;
  readonly layoutPoint: TownPoint;
  /** Where the user faces: the stove, the radio, the shelf. */
  readonly facing: Vec3;
  readonly posture: TownSpotPosture;
  /** Capacity of the resource; every alias of a resource repeats the same value. */
  readonly capacity: number;
  readonly verbs: readonly AmbientVerb[];
}

export interface SceneObstacle {
  readonly id: string;
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
  readonly surfaceGroup?: string;
  readonly height?: number;
  /**
   * Set on a box that stands for an npc: it blocks the nav mesh only while that npc is on stage,
   * not walking and still standing in it. Must match an npc anchor's `npcId` and `obstacleId`.
   */
  readonly dynamicActorId?: string;
}

export interface SceneDoorway {
  readonly id: string;
  readonly targetKind: TownDoorwayTargetKind;
  readonly targetRoomId: string | null;
  readonly direction: TownDoorwayDirection;
  readonly labelKey: string | null;
  readonly position: Vec3;
  readonly rotationY: number;
  readonly walkTo: Vec3;
  readonly arrival: Vec3;
  readonly hitBox: WorldBox3;
  readonly isFrontThreshold?: boolean;
  readonly touchAreaId?: string;
  readonly itemId?: string;
}

export interface ScenePropPlacement {
  readonly id: string;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly modelId: string | null;
  readonly displayKind: 'glb' | 'architecture' | 'easel' | 'custom_sculpt';
  readonly position: Vec3;
  readonly rotationY: number;
  readonly targetHeight?: number;
  readonly targetMaxDim?: number;
  readonly surfaceGroup?: string;
  readonly bounds3d: WorldBox3;
  readonly hitBox: WorldBox3;
  readonly walkTo: Vec3 | null;
  readonly faceTarget: Vec3;
  readonly beaconPos?: Vec3;
  readonly interactive: boolean;
}

export interface SceneNpcAnchor {
  readonly id: string;
  readonly npcId: string;
  readonly bodyModelId: string;
  readonly hairModelId: string | null;
  readonly hairTokenId: string;
  readonly position: Vec3;
  readonly rotationY: number;
  readonly walkTo: Vec3;
  readonly spotId: string;
  readonly obstacleId?: string;
  readonly interactive: boolean;
}

export interface SceneSignAnchor {
  readonly id: string;
  readonly textKey: string;
  readonly position: Vec3;
  readonly layoutRect: {
    readonly x: number;
    readonly y: number;
    readonly w: number;
    readonly h: number;
  };
}

export interface SceneOverlayBinding {
  readonly id: string;
  readonly kind: string;
  readonly stateFlag: string;
  readonly position: Vec3;
}

export interface SceneCameraConfig {
  readonly position: Vec3;
  readonly target: Vec3;
  readonly fov: number;
  readonly supportsCornerTurn: boolean;
}

export interface MobileSceneGuardrails {
  readonly maxDevicePixelRatio: number;
  readonly shadowMapEnabled: boolean;
  readonly floatPmremEnabled: boolean;
  readonly maxConcurrentGlbs: number;
  readonly maxVisibleTriangles: number;
  readonly maxTextureEdge: number;
  readonly maxDrawCalls: number;
}

export type SceneInteractionAnchorKind = 'prop' | 'seat' | 'door' | 'npc';

export interface SceneInteractionAnchor {
  readonly id: string;
  readonly roomId: string;
  readonly kind: SceneInteractionAnchorKind;
  readonly linkedPlacementId: string | null;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly approach: Vec3;
  readonly facing: Vec3;
  readonly contact: Vec3;
  readonly seatRoles?: readonly string[];
}

export interface TownSceneDescriptor {
  readonly schemaVersion: typeof TOWN_SCENE_SCHEMA_VERSION;
  readonly id: string;
  readonly buildingId: string;
  readonly level: CefrLevel;
  readonly sourceKind: SceneSourceKind;
  readonly floorSpace: FloorSpaceMapping;
  readonly shell: SceneShell;
  readonly spawn: Vec3;
  readonly walkBounds: WalkBounds;
  readonly elevationZones: readonly ElevationZone[];
  readonly spots: Readonly<Record<string, SceneSpot>>;
  /** Stand spots by id; absent means the scene publishes none beyond `spots`. */
  readonly standSpots?: Readonly<Record<string, SceneStandSpot>>;
  /** Smart Spots by id; absent means the scene publishes none. */
  readonly smartSpots?: Readonly<Record<string, SceneSmartSpot>>;
  /** Shuttered windows that open and close as apertures, by aperture id. */
  readonly shutterApertureIds?: readonly string[];
  readonly obstacles: readonly SceneObstacle[];
  readonly doorways: readonly SceneDoorway[];
  readonly props: readonly ScenePropPlacement[];
  readonly npcs: readonly SceneNpcAnchor[];
  readonly signAnchors: readonly SceneSignAnchor[];
  readonly dynamicOverlays: readonly SceneOverlayBinding[];
  readonly interactionAnchors?: Readonly<Record<string, SceneInteractionAnchor>>;
  readonly camera: SceneCameraConfig;
  readonly guardrails: MobileSceneGuardrails;
  readonly estimatedArchitectureTriangles: number;
  readonly estimatedArchitectureDrawCalls: number;
}

export type ModelAssetPack = 'starter' | 'town_extended';

export type ModelAssetCategory =
  | 'animals'
  | 'bodies'
  | 'exteriors'
  | 'hair'
  | 'props'
  | 'vehicles';

export interface ModelAssetEntry {
  readonly id: string;
  readonly pack: ModelAssetPack;
  readonly category: ModelAssetCategory;
  readonly triangles: number;
  readonly maxTextureEdge: number;
  readonly drawCalls: number;
}

export type SpatialValidationCode =
  | 'E_SPATIAL_OVERLAP'
  | 'E_SURFACE_OVERLAP'
  | 'E_SPAWN_BLOCKED'
  | 'E_UNREACHABLE_TARGET'
  | 'E_INVALID_BOUNDS'
  | 'E_INVALID_HITBOX'
  | 'E_DUPLICATE_ID'
  | 'E_BARRIER_CHECK_FAILED'
  | 'E_SMART_SPOT_INVALID'
  | 'E_SMART_SPOT_BLOCKED'
  | 'E_REACH_SPOT_BLOCKED'
  | 'E_DYNAMIC_OBSTACLE_UNLINKED';

export interface SpatialValidationIssue {
  readonly code: SpatialValidationCode;
  readonly sceneId: string;
  readonly targetId?: string;
  readonly message: string;
}

export interface SpatialValidationResult {
  readonly ok: boolean;
  readonly sceneId: string;
  readonly issues: readonly SpatialValidationIssue[];
}

export type AssetBudgetCode =
  | 'E_UNKNOWN_MODEL'
  | 'E_TRIANGLE_BUDGET'
  | 'E_DRAW_CALL_BUDGET'
  | 'E_TEXTURE_BUDGET'
  | 'E_MOBILE_GUARDRAIL'
  | 'E_STARTER_PACK_VIOLATION';

export interface AssetBudgetIssue {
  readonly code: AssetBudgetCode;
  readonly sceneId: string;
  readonly modelId?: string;
  readonly message: string;
}

export interface AssetBudgetModelUsage {
  readonly modelId: string;
  readonly count: number;
  readonly unitTriangles: number;
  readonly totalTriangles: number;
  readonly pack: ModelAssetPack;
  readonly maxTextureEdge: number;
}

export interface AssetBudgetReport {
  readonly sceneId: string;
  readonly sceneModelTriangles: number;
  readonly playerTriangles: number;
  readonly heldPropTriangles: number;
  readonly estimatedArchitectureTriangles: number;
  readonly totalVisibleTriangles: number;
  readonly estimatedDrawCalls: number;
  readonly maxTextureEdgeUsed: number;
  readonly uniqueModelCount: number;
  readonly models: readonly AssetBudgetModelUsage[];
}

export interface AssetBudgetValidationResult {
  readonly ok: boolean;
  readonly sceneId: string;
  readonly report: AssetBudgetReport;
  readonly issues: readonly AssetBudgetIssue[];
}

export interface SceneValidationResult {
  readonly ok: boolean;
  readonly sceneId: string;
  readonly spatial: SpatialValidationResult;
  readonly budget: AssetBudgetValidationResult;
  readonly issues: readonly (SpatialValidationIssue | AssetBudgetIssue)[];
}
