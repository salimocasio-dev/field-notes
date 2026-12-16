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
