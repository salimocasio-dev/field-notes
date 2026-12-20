export { TownWorldEngine, type PayExpenseInput } from './world-engine';
export { type TownWorldEngineOptions } from './world-state';
export {
  TownCalendar, TownEconomyConfig, evaluateNeeds, evaluateRealDayRollover, refreshDailyState,
  slumpTierForLevel, bingeNewWordThreshold, DEFAULT_NORMAL_DAILY_NEED_TARGET, MAX_SLUMP_LEVEL,
  type TownDailyState, type TownEconomyOptions, type TownNeedReport, type SlumpRolloverResult,
} from './daily';
export {
  DialogueSelector, selectDialogueRule, type DialogueContext, type DialogueSelection, type SelectDialogueOptions,
} from './dialogue';
export { renderDialogueTemplate, agreementTagForCount, type SlotContext } from './slots';
export {
  TownDueWordGuardError, TownInteractionConfig, assertGradedLineMaxOneDueWord, assertMaxOneDueWord,
  assertRuleMaxOneDueWord, buildListeningOptions, clipIdForItem, displayLabelForItem,
  matchTopOneSpeech, normalizedFormsForItem, normalizeTownSpeech, ruleViolatesMaxOneDueWord,
  DEFAULT_MIN_SPEECH_CONFIDENCE, WRONG_ITEM_CONFIRM_OPTION_ID, WRONG_ITEM_RETRY_OPTION_ID,
  type TownInteractionOptions, type TownSpeechMatchResult,
} from './interaction';
export { type ListeningChallengeInput, type QuietBubblePromptInput, type SpeakingChallengeInput } from './challenges';
export {
  compareTownSchedule, resolveScheduledSlot, shortestStreetPath, type CompleteStopInput, type SchedulePlanInput,
} from './navigation';
export {
  compareA1StageKeys, computeUnlockedA1Stages, computeUnlockedSituations, extractA1Stages,
  findCompanionNpc, isA1GraduationReady, isA1GraduationReadyForPack, isA1ItemMet,
  isItemEligibleForSpeaking, isWordKnown, itemA1StageKeys, packSupportsA1KidMode,
  resolveLearnerLevel, roomCast, shouldTriggerGrowUp, type TownA1Stage, type TownRoomCastMember,
} from './unlocks';
export {
  FAMILY_HOUSE_ROOMS, FAMILY_HOUSE_STEPS, HOUSE_DRAWS, houseQuestNumber,
  type FamilyHouseRoom, type FamilyHouseStep, type HouseDraw,
} from './family-house-steps';
export { FAMILY_HOUSE_GRAPH, type FamilyHouseGraph, type FamilyHouseStepSpec, type HouseChoice } from './family-house-table';
export {
  activeFamilyHouseDoorTarget, familyHouseBeat, initialFamilyHouseState, reduceFamilyHouse, finishFamilyHouseSleep,
  type FamilyHouseContent, type FamilyHouseContext, type FamilyHouseEntropy, type FamilyHouseInput,
  type FamilyHousePlayback, type FamilyHouseState, type FamilyHouseTransition,
} from './family-house';
export { type FamilyHouseOptions, type FamilyHouseView } from './family-house-session';
export { validateFamilyHouseGraph, type FamilyHouseGraphIssue, type FamilyHouseGraphReport } from './family-house-validate';
export { type A1StageExamHandoff, type TownMoveOut } from './graduation';
export {
  QuestCompileError, type CompileQuestInput, type QuestAnchor, type QuestAnchorLocation,
  type QuestEntityOverride, type QuestSpawn, type QuestWalkability,
} from './quest-definition';
export { compileQuest, type CompiledQuest, type QuestPlayerView, type QuestSnapshot } from './quest-machine';
export { type QuestAction, type QuestEvent, type QuestObjective, type QuestProgress, type QuestState } from './quest-model';
export { questProofKey, solveQuest, type QuestSolveError, type QuestSolveResult, type SolveQuestOptions } from './quest-solver';
export {
  DeclarativeFamilyHouseAdapter, type DeclarativeFamilyHouseOptions, type DeclarativeFamilyHouseView,
} from './declarative-family-house';
export type { FamilyHouseQuestCues, QuestKnotContext } from './quest-definition';
export type { QuestTraceEvent } from './quest-machine';
export type { QuestPlayback } from './quest-model';
export type { QuestCheck } from './quest-state';
export { restoreMulberry32, townDraw, type Mulberry32Cursor, type TrackedMulberry32 } from './random-streams';
export {
  TOWN_WORLD_CHECKPOINT_VERSION, type TownWorldCheckpoint, type TownWorldCheckpointOptions,
} from './world-checkpoint';
export type { TownKernelCheckpoint } from './kernel-checkpoint';
