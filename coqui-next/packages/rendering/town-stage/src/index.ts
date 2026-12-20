export {
  type AnimalKind,
  type AnimalPlayback,
  type AnimalPlayOptions,
  type AnimalPropController,
  type AnimalPropControllerConfig,
  type AnimalPropStateSnapshot,
  type AnimalUpdateResult,
  createAnimalPlayback,
  createAnimalPropController,
  hasSkinnedMesh,
  isAnimatedAnimalGltf,
  resolveAnimalKind,
} from './animal-motion.ts';
export { GuideBeacon, TapPulseRing } from './beacon.ts';
export {
  centerGeometryForMesh,
  deinterleaveBufferGeometry,
  deserializeMeshBvh,
  disposeGeometryBoundsTree,
  hasInterleavedAttributes,
  installMeshBvhExtensions,
  prepareMeshForBvh,
  serializeMeshBvh,
  verifyMeshBvhCompliance,
} from './bvh-raycast.ts';
export {
  shortestAngleDiff,
  suggestCornerForPlayer,
  TownCameraController,
} from './camera.ts';
export {
  CHARACTER_BODY_MODEL_MAP,
  CHARACTER_HAIR_MODEL_MAP,
  resolveCharacterBodyModelId,
  resolveCharacterHairModelId,
} from './character-models.ts';
export { GlbAssetLoader, type GlbLoaderOptions, type GltfLoadFn } from './glb-loader.ts';
export {
  createBackdropTexture,
  createContactShadowMaterial,
  createFloorWallAoMaterial,
  createMaterialForPreset,
  createSunPatchMaterial,
  DisposableRegistry,
  disposeTextureSafely,
} from './materials.ts';
export {
  buildNavMeshFromDescriptor,
  type ComposedRoomInput,
  createStageQueryFilter,
  NAV_AREA_DOOR_LOCKED,
  NAV_AREA_DOOR_OPEN,
  NAV_AREA_WALKABLE,
  NAV_FLAG_DOOR_LOCKED,
  NAV_FLAG_DOOR_OPEN,
  NAV_FLAG_WALKABLE,
  NAV_POINT_TOLERANCE,
  type NavMoveResult,
  type NavPathResult,
  type NavWaypoint,
  parseBakedNavMesh,
  RoomNavController,
  type StageNavPortal,
} from './nav-locomotion.ts';
export {
  type CutawayWallEntry,
  type CutawayWallSide,
  OcclusionManager,
} from './occlusion.ts';
export {
  blendToken,
  clampSafeHue,
  resolveAtmosphereLighting,
  resolveBeaconColors,
  resolveContactShadowColor,
  resolveGarmentColor,
  resolveHairColor,
  resolveMaterialColor,
  resolveSkinToneColor,
  type StageAtmosphereLighting,
  type StageBeaconColors,
} from './palette.ts';
export * from './scenes/index.ts';
export { auditRoomLayout, type WalkVec2 } from './pathfinding.ts';
export {
  pickTargetAtScreenPos,
  projectTargetToScreen,
  type RaycastPickResult,
} from './raycast.ts';
export {
  attachHandProp,
  buildFallbackCharacter,
  buildRiggedCharacter,
  clearHandProp,
  DEFAULT_HAIR_FIT,
  type FallbackLimbRefs,
  HAIR_FIT_TABLE,
  resetCharacterToIdle,
  type RiggedCharacter,
  solveCharacterArmToWorldTarget,
  updateCharacterAnimation,
  updateNpcHeadLook,
} from './rigging.ts';
export {
  ALL_PBR_TEXTURE_KEYS,
  acquirePbrTextures,
  DEFAULT_PBR_TEXTURES_BASE_URL,
  disposePbrTextures,
  type PbrTextureKey,
} from './family-house/pbr-loader.ts';
export {
  ALL_FAMILY_HOUSE_ROOM_KEYS,
  type FamilyHouseRoomKey,
  resolveFamilyHouseRoomKey,
} from './family-house/index.ts';
export {
  buildSceneFromDescriptor,
  type BuildSceneOptions,
  type BuiltDoorwayEntry,
  type BuiltPropEntry,
  type BuiltScene,
  createFallbackSceneDescriptor,
} from './room-builder.ts';
export {
  type FamilyHouseQuestWorld,
  familyHouseSpatialRooms,
  houseStepTargets,
} from './family-house/spatial-rooms.ts';
export {
  frameCameraInSafeArea,
  NO_SAFE_INSETS,
  resolveSafeInsets,
  sameSafeInsets,
} from './safe-frame.ts';
export {
  ARRIVED_DISTANCE,
  BOUND_PROP_TAP_BODY_REACH,
  BOUND_PROP_TAP_MARGIN,
  type BoundPropRef,
  boundPropAtLayoutPoint,
  resolveTargetApproach,
  type TargetApproach,
} from './scene-approach.ts';
export {
  layoutFloorDistance,
  layoutHeadingToward,
  layoutOnWalkFloor,
  type SceneAnchorPart,
  sceneAnchorPoint,
  sceneNpcPoint,
  scenePropPoint,
  sceneSmartSpot,
  sceneSmartSpotCatalog,
  sceneSmartSpotIds,
  type SceneSmartSpotView,
  sceneSpawnPoint,
  sceneStandSpot,
  sceneStandSpotAt,
  sceneStandSpotIds,
  type SceneStandSpotView,
} from './scene-layout.ts';
export { SfxEngine } from './sfx-engine.ts';
export {
  apertureDoorwayViews,
  resolveSnapshotSymbols,
  resolveWalkDestination,
  sceneSpotLayoutPoint,
  shutterApertureOpen,
} from './snapshot-symbols.ts';
export {
  DEFAULT_DOOR_PROXIMITY_RADIUS,
  DEFAULT_FLOOR_HEIGHT,
  DEFAULT_NPC_PROXIMITY_RADIUS,
  DEFAULT_PROP_PROXIMITY_RADIUS,
  FloorPartitionedSpatialIndex,
  resolveFloorIndex,
  type SpatialTriggerEntry,
  type SpatialTriggerKind,
  type SpatialTriggerShape,
  type StageSpatialTriggerEvent,
} from './spatial-index.ts';
export {
  buildProceduralPropVisual,
  type ColoredGeometryPart,
  mergeColoredParts,
  mergeUniformParts,
} from './sculpts.ts';
export { ThreeTownStage } from './stage.ts';
export { createTownStageFactory, ThreeTownStageFactory } from './stage-factory.ts';
export {
  type CharacterPoseDiagnostics,
  HITBOX_LAYER,
  MOBILE_STAGE_LIMITS,
  type StageAtmospherePreset,
  type StageBudgetStats,
  type StageCameraConfig,
  type StageCameraState,
  type StageCameraZoneSpec,
  type StageElevationZone,
  type StageFloorSpaceMapping,
  type StageInteractionAnchor,
  type StageLayoutAuditResult,
  type StageMaterialPreset,
  type StageMobileGuardrails,
  type StageRigDiagnostics,
  type StageSceneDescriptor,
  type StageSceneDoorway,
  type StageSceneNpcAnchor,
  type StageSceneObstacle,
  type StageSceneOutdoorKind,
  type StageSceneOverlayBinding,
  type StageScenePropPlacement,
  type StageSceneShell,
  type StageSceneShellKind,
  type StageSceneSignAnchor,
  type StageSceneSourceKind,
  type StageSceneSpot,
  type StageSceneWindowSpec,
  type StageScreenProjection,
  type StageVec3,
  type StageWalkBounds,
  type StageWorldBox3,
  type ThreeTownStageController,
  type ThreeTownStageFactoryConfig,
  type ThreeTownStageFactoryInterface,
  type ThreeTownStagePaletteOverrides,
  type ThreeTownStageRendererAdapter,
  type ThreeTownStageRendererFactory,
  type TownActionClipResolution,
  type TownActionClipResolver,
  type TownRoomCorner,
  type TownSceneResolver,
  type TownStageTurnMode,
  type TownStageZoomStep,
} from './types.ts';
export {
  type ActionClipTrackSummary,
  bindActionClipToRig,
  type BoundActionClip,
  HOUSE_ACTION_SPECS,
  type HouseActionKind,
  type HouseActionSpec,
  resolveActionCandidateAssetIds,
  resolveHouseActionKind,
  selectAuthoredActionClip,
  TOWN_HOUSE_ACTION_NAMES,
  TOWN_STAGE_ACTION_SUPPORT,
} from './town-action-catalog.ts';
export {
  type ActorDimensions,
  applyActionPoseFrame,
  type LegBones,
  measureRigDimensions,
  resolveActionTargetInfo,
  type ResolvedTargetInfo,
} from './town-action-poses.ts';
export {
  type ActionStateSnapshotForTest,
  TownActionRunner,
  type TownActionRunnerContext,
} from './town-action-runner.ts';
