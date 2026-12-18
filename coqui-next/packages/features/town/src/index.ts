import './town.css';

export {
  AvatarPreview3D,
  type AvatarPreview3DProps,
} from './avatar-preview-3d.tsx';
export {
  AvatarPreviewScene,
  createAvatarRenderer,
  directionFromYaw,
  type AvatarPreviewSceneOptions,
  type AvatarRenderer,
} from './avatar-preview-scene.ts';
export {
  CaptionAndTurnDock,
  type CaptionAndTurnDockProps,
} from './caption-and-turn.tsx';
export {
  CharacterCreatorScreen,
  type CharacterCreatorMode,
  type CharacterCreatorProps,
} from './character-creator.tsx';
export {
  ACCENT_COLOR_SWATCHES,
  ADULT_BODIES,
  ALL_BODIES,
  bodiesForLevel,
  CREATOR_DIRECTIONS,
  CREATOR_POSES,
  DEFAULT_ADULT_APPEARANCE,
  DEFAULT_APPEARANCE,
  DEFAULT_KID_APPEARANCE,
  defaultAppearanceForLevel,
  HAIR_COLOR_SWATCHES,
  HAIR_STYLES,
  isAdultBodyId,
  isKidBodyId,
  isKidLevel,
  KID_BODIES,
  normalizeAppearance,
  normalizePlayerAppearance,
  NPC_BODY_IDS,
  NPC_GEAR_IDS,
  NPC_HAIR_IDS,
  PRIMARY_COLOR_SWATCHES,
  SKIN_TONE_SWATCHES,
  STARTER_GEAR,
  toStageAppearance,
  transitionKidToAdultAppearance,
  turnLeft,
  turnRight,
  type CharacterPartOption,
  type CreatorDirection,
  type CreatorPose,
  type CreatorSwatchOption,
} from './creator-catalog.ts';
export {
  activeNeedsForRoom,
  FAMILY_HOUSE_QUEST_DEFS,
  resolveActiveQuestInfo,
  resolveBeatLine,
  resolveBuildingLabel,
  resolveItemLabel,
  resolveNpcName,
  resolveRoomLabel,
  type FamilyHouseQuestDef,
} from './labels.ts';
export {
  createTownModule,
  ownsTownRoute,
  TownScreen,
  type TownAppModule,
  type TownModuleOptions,
  type TownModuleScreenProps,
} from './module.tsx';
export {
  FirstQuestTipBanner,
  GoalRingButton,
  TownQuestSheet,
  type FirstQuestTipBannerProps,
  type GoalRingButtonProps,
  type TownQuestSheetProps,
} from './quest-sheet.tsx';
export {
  NeedsRing,
  QuestPrompt,
  type NeedsRingProps,
  type QuestPromptProps,
} from './hud-parts.tsx';
export {
  RoomTargetsSheet,
  type RoomTargetsSheetProps,
} from './room-targets-sheet.tsx';
export {
  RoomHud,
  type RoomHudProps,
} from './room-hud.tsx';
export {
  RoomSwitcherDrawer,
  type RoomSwitcherDrawerProps,
} from './room-switcher.tsx';
export {
  A1_STAGE_FLAG,
  CHARACTER_CREATED_FLAG,
  hasCreatedCharacter,
  hasMovedOut,
  isMapOpen,
  LIFE_STAGE_ADULT,
  LIFE_STAGE_FLAG,
  LIFE_STAGE_KID,
  lifeStageOf,
  MOVED_OUT_FLAG,
  persistAppearance,
  persistMapOpen,
  persistQuietMode,
  persistTipsState,
  persistWorldFlags,
  readQuietMode,
  readTipsState,
  readTownSave,
  resolveTownStore,
  TOWN_MAP_OPEN_KEY,
  TOWN_QUIET_MODE_KEY,
  TOWN_SAVE_KEY,
  TOWN_STORAGE_SPACE,
  TOWN_TIPS_KEY,
  type FirstQuestTipsState,
  type PersistAppearanceInput,
} from './save-store.ts';
export {
  buildTownStageSnapshot,
  createDefaultTownStageFactory,
  PLAYER_ACTOR_ID,
  resolveActiveRoomId,
  type BuildTownStageSnapshotInput,
  type DefaultStageFactoryOptions,
} from './stage-snapshot.ts';
export {
  StageView,
  type StageFallbackTarget,
  type StageViewHandle,
  type StageViewProps,
} from './stage-view.tsx';
export {
  TownEntryScreen,
  type TownEntryMode,
  type TownEntryScreenProps,
} from './town-entry-screen.tsx';
export {
  TownMapScreen,
  type TownMapScreenProps,
} from './town-map.tsx';
export {
  TownRoomScreen,
  type TownRoomScreenProps,
} from './town-room-screen.tsx';
export {
  buildCaptionWords,
  buildPackCaptionWords,
  collapseSyllableToken,
  dictionaryForPack,
  formatDictionaryGloss,
  isVocativeUse,
  normalizedDisplayWord,
  normalizeExactLower,
  normalizeFolded,
  prVocativeMeaningOverride,
  resolveWordClipId,
  stripSurroundingPunctuation,
  tokenizeCaption,
  TownWordLookup,
  type CaptionWordsOptions,
  type TownCaptionToken,
} from './word-lookup.ts';
export { TOWN_WORDING } from './wording.ts';
