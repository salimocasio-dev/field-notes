import "./profile.css";

export { AboutSheet } from "./about/AboutSheet.tsx";
export type { AboutSheetProps } from "./about/AboutSheet.tsx";
export {
  DICTIONARY_BLOB_REVOKE_AFTER_MS,
  DICTIONARY_NOTICE_FILE_NAME,
  DICTIONARY_NOTICE_MIME,
  DICTIONARY_TSV_FILE_NAME,
  DICTIONARY_TSV_MIME,
  exportDictionaryBundle,
  saveSingleDictionaryFile,
  WEB_DOWNLOADS_PLACE,
} from "./about/dictionary-export.ts";
export type {
  DictionaryExportResult,
  DictionaryExportStatus,
  ExportDictionaryBundleParams,
  SavedDictionaryFile,
  SaveSingleDictionaryFileParams,
  SingleDictionaryFileResult,
  WebDownloadHost,
} from "./about/dictionary-export.ts";
export { LicensesView } from "./about/LicensesView.tsx";
export type { LicensesViewProps } from "./about/LicensesView.tsx";
export {
  BUNDLED_SPDX_NOTICES,
  SPDX_DOCUMENT_META,
  VERBATIM_DICTIONARY_NOTICE_MD,
} from "./about/spdx-notices.ts";
export type { SpdxDocumentMeta } from "./about/spdx-notices.ts";

export { MoveProgressSheet } from "./backup/MoveProgressSheet.tsx";
export type { MoveProgressSheetProps } from "./backup/MoveProgressSheet.tsx";
export { StartOverSheet } from "./backup/StartOverSheet.tsx";
export type { StartOverSheetProps } from "./backup/StartOverSheet.tsx";

export {
  createServicesLanguagesSource,
  CURRENT_LANGUAGE_SETTING_KEY,
  DEFAULT_LANGUAGE_LEVEL,
  isValidLanguageCode,
  languageEntryFrom,
  partitionLanguages,
  progressHasActivity,
} from "./languages/languages-data.ts";
export type {
  LanguageEntry,
  LanguagesPartition,
  LanguagesSource,
} from "./languages/languages-data.ts";
export { LanguagesSheet } from "./languages/LanguagesSheet.tsx";
export type { LanguagesSheetProps } from "./languages/LanguagesSheet.tsx";

export { createProfileModule, ownsProfileRoute, ProfileScreen } from "./module.tsx";
export type { ProfileAppModule } from "./module.tsx";

export {
  DEFAULT_STARTER_PACK,
  STARTER_PACK_ENTRY_COUNT,
  STARTER_PACK_SIZE_BYTES,
} from "./packs/default-packs.ts";
export { OfflinePacksSheet } from "./packs/OfflinePacksSheet.tsx";
export type { OfflinePacksSheetProps } from "./packs/OfflinePacksSheet.tsx";

export { PlansScreen } from "./plans/PlansScreen.tsx";

export {
  HOW_IT_WORKS_STEPS,
  WELCOME_STEPS,
  WelcomeSheet,
} from "./welcome/WelcomeSheet.tsx";
export type { WelcomeSheetProps } from "./welcome/WelcomeSheet.tsx";
export { WelcomeGate } from "./welcome/WelcomeGate.tsx";
export type { WelcomeGateProps } from "./welcome/WelcomeGate.tsx";

export {
  buildMeViewData,
  civilIsoDay,
  currentPlaceIndex,
  DEFAULT_GOAL_MINUTES,
  hasReadyLevelCheck,
  isCountedWord,
  jsRound,
  levelCheckActionLabel,
  levelCheckHelpText,
  localCalendarDateAt,
  ME_CHART_DAYS,
  MINUTE_PILLS,
  minutePillIndex,
  readMinutesOn,
  resolveGoalMinutes,
  resolveLevel,
  tracksReadingForLevel,
  weekdayInitial,
} from "./yo/me-data.ts";
export type { BuildMeViewDataInput, MeDayBar, MeViewData } from "./yo/me-data.ts";
export { StudyBarChart } from "./yo/StudyBarChart.tsx";
export type { StudyBarChartProps } from "./yo/StudyBarChart.tsx";
export {
  activeTownMapBuildings,
  primaryLanguageSubtag,
  resolveTownPlaceProgress,
  RETIRED_TOWN_BUILDING_ID,
  samePrimaryLanguageCode,
  townBuildingDisplayName,
} from "./yo/town-place-progress.ts";
export type { TownPlaceProgress } from "./yo/town-place-progress.ts";
export { YoScreen } from "./yo/YoScreen.tsx";
export type { YoScreenProps } from "./yo/YoScreen.tsx";

export type {
  BackupFilePicker,
  DashState,
  DictionaryExportSource,
  DictionaryFileSaver,
  ExportedTextFile,
  LicenseNoticeEntry,
  LicenseNoticeFile,
  OfflinePackInfo,
  OfflinePackManager,
  OfflinePackStatus,
  PickedTextFile,
  ProfileExtras,
  ProfileScreenProps,
  ProfileServicesProps,
} from "./types.ts";

export {
  aboutContactBody,
  aboutContactHeading,
  aboutDictionaryCredit,
  aboutDictionaryHeading,
  aboutExportDictionaryBusy,
  aboutExportDictionaryButton,
  aboutExportDictionaryFailed,
  aboutExportDictionaryPartialFailed,
  aboutExportDictionaryPartialSaved,
  aboutExportDictionarySavedSummary,
  aboutExportDictionarySuccess,
  aboutExportDictionaryUnavailable,
  aboutExportDictionaryWebNextNotice,
  aboutExportSaveMissingButton,
  aboutLicensesBack,
  aboutLicensesHeading,
  aboutLicensesRow,
  aboutPrivacyBody,
  aboutPrivacyHeading,
  aboutRow,
  addLanguageHeading,
  backupCancelButton,
  backupErrorDamaged,
  backupErrorForReason,
  backupErrorNewerVersion,
  backupErrorNotBackup,
  backupErrorPickerUnavailable,
  backupErrorWriteFailed,
  backupMoveIntro,
  backupMoveTitle,
  backupOpenButton,
  backupReplaceButton,
  backupReplacePrompt,
  backupSaveButton,
  backupSavedTo,
  formatBackupSummary,
  formatStorageBytes,
  installHint,
  languagesFootLine,
  languagesRadioGroupA11y,
  languagesSectionA11y,
  languagesSheetTitle,
  levelCheckText,
  meAllLanguages,
  meBuildLabel,
  meHowCoquiWorks,
  meLevelCheckDoneSuffix,
  meLevelCheckPartialSuffix,
  meListening,
  meMinutesStudied,
  mePlaceDashesActiveLabel,
  mePlaceDashesSummaryLabel,
  mePlaceProgressLabel,
  meReading,
  meReadingNote,
  meReadingOpenNote,
  meSkillGoodLabel,
  meSkillGoodSemanticLabel,
  meSkillNoWordsYet,
  meSpeaking,
  meStreakLabel,
  meTitle,
  meTodayLabel,
  meTownPlaceDashesLabel,
  meWeekChartLabel,
  meWeekdayInitials,
  minutePillLabel,
  offlinePackArchiveSizeLabel,
  offlinePackFilesCount,
  offlinePacksActionFailed,
  offlinePacksCancelRemoveButton,
  offlinePacksConfirmRemoveButton,
  offlinePacksDownloadButton,
  offlinePacksEmptyBody,
  offlinePacksEmptyTitle,
  offlinePacksIntro,
  offlinePacksRemoveButton,
  offlinePacksTitle,
  offlinePacksTotalUsageLabel,
  offlinePacksVerifiedLabel,
  offlinePacksVerifyButton,
  offlinePacksVerifyFailed,
  offlinePackStatusLabel,
  plansAvailabilityBody,
  plansBackLabel,
  plansCourseAndLibraryOpenBody,
  plansPreBillingBody,
  plansTitle,
  plansUnavailableBody,
  plansUnavailableTitle,
  pluralWord,
  startOverContinueButton,
  startOverEraseEverythingButton,
  startOverEraseItems,
  startOverErrorEraseFailed,
  startOverIntro,
  startOverSaveBackupFirst,
  startOverSecondConfirmBody,
  startOverSecondConfirmTitle,
  startOverTitle,
  switchLanguageLabel,
  welcomeBack,
  welcomeDone,
  welcomeLevelCheck,
  welcomeNew,
  welcomeNewFor,
  welcomeNext,
  welcomeP1,
  welcomeP2,
  welcomeP3,
  welcomeP4,
  welcomeSome,
  welcomeSomeFor,
  welcomeStartHelp,
  welcomeStartTitle,
  welcomeTimeHelp,
  welcomeTimeTitle,
  welcomeTitle,
  yoLevelCheck,
  yoLevelCheckContinue,
  yoLevelCheckHelp,
  yoLevelCheckInProgress,
  yoLevelCheckNotDone,
  yoLevelCheckView,
  yoMinutesADay,
  yoPlanSized,
  yoSpeakInStories,
  yoSpeakInStoriesHelp,
  yoSpeechNote,
  yoSpeechUnavailable,
  yoStart,
} from "./wording.ts";
