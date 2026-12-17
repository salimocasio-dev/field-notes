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
  shortestAngleDiff,
  suggestCornerForPlayer,
  TownCameraController,
} from './camera.ts';
export { GlbAssetLoader, type GlbLoaderOptions, type GltfLoadFn } from './glb-loader.ts';
export {
  createBackdropTexture,
  createContactShadowMaterial,
  createMaterialForPreset,
  DisposableRegistry,
  disposeTextureSafely,
} from './materials.ts';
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
export {
  auditRoomLayout,
  AVATAR_RADIUS,
  findPath,
  GRID_STEP,
  hasClearLineOfSight,
  type PathResult,
  pointBlocked,
  runDisconnectedBarrierCheck,
  snapPointToWalkable,
  type WalkVec2,
} from './pathfinding.ts';
export {
  layoutPointToWorld,
  pickTargetAtScreenPos,
  projectTargetToScreen,
  type RaycastPickResult,
  worldPointToLayout,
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
  updateCharacterAnimation,
  updateNpcHeadLook,
} from './rigging.ts';
export {
  buildSceneFromDescriptor,
  type BuiltDoorwayEntry,
  type BuiltPropEntry,
  type BuiltScene,
  createFallbackSceneDescriptor,
} from './room-builder.ts';
export { SfxEngine } from './sfx-engine.ts';
export {
  buildProceduralPropVisual,
  type ColoredGeometryPart,
  mergeColoredParts,
  mergeUniformParts,
} from './sculpts.ts';
export {
  createTownStageFactory,
  ThreeTownStage,
  ThreeTownStageFactory,
} from './stage.ts';
export {
  type CharacterPoseDiagnostics,
  HITBOX_LAYER,
  MOBILE_STAGE_LIMITS,
  type StageAtmospherePreset,
  type StageBudgetStats,
  type StageCameraConfig,
  type StageCameraState,
  type StageElevationZone,
  type StageFloorSpaceMapping,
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
  type TownRoomCorner,
  type TownSceneResolver,
  type TownStageTurnMode,
  type TownStageZoomStep,
} from './types.ts';
