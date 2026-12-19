import type { BackupFileReason, BackupSummary, Entitlements } from "@coqui/contracts";
import type { OfflinePackStatus } from "./types.ts";

// ---- Yo / Me ----

export const yoMinutesADay = "Minutes a day";
export const yoPlanSized = "Your daily goal. Minutes count for everything you do.";
export const yoSpeakInStories = "Speak in stories";
export const yoSpeakInStoriesHelp =
  "Some of the coquí's lines become your turn: you say them and the app listens.";
export const yoSpeechNote = "Speaking in stories isn't available on this device right now.";
export const yoSpeechUnavailable = "Unavailable on this device right now.";
export const yoLevelCheck = "Level check";
export const yoLevelCheckHelp =
  "Four tests: reading, listening, writing and speaking, one at a time.";
export const yoLevelCheckNotDone = "Finds your level from A1 to C1.";
export const yoLevelCheckInProgress = "In progress.";
export const yoStart = "Start";
export const yoLevelCheckContinue = "Continue";
export const yoLevelCheckView = "View";

export function minutePillLabel(minutes: number): string {
  return `${String(minutes)} min`;
}

// ---- Welcome / How Coquí works ----

export const welcomeTitle = "Welcome to Coquí";
export const welcomeP1 =
  "You live in a small town where people talk to you every day. You start at home with your family, and more of town opens as your words grow.";
export const welcomeP2 =
  "Tap things around you and answer out loud. Your needs for the day guide what you do next.";
export const welcomeP3 = "Words come back just before you would forget them.";
export const welcomeP4 = "Tap any word on screen to see its meaning.";
export const welcomeLevelCheck = "Level check";
export const levelCheckText =
  "Four tests: reading, listening, writing and speaking, one at a time. Each starts easy and gets harder, then tells you your level from A1 to C1. You can do them on different days.";
export const welcomeBack = "Back";
export const welcomeNext = "Next";
export const welcomeDone = "Done";
export const welcomeTimeTitle = "How much time a day?";
export const welcomeTimeHelp =
  "Set your daily goal. Minutes count for everything you do, and you can change this anytime in Me.";
export const welcomeStartTitle = "Where do you start?";
export const welcomeStartHelp =
  "Start from day one at home in town, or take the level check: four tests (reading, listening, writing and speaking), one at a time, to find your level from A1 to C1.";

export function welcomeNewFor(languageName: string): string {
  const clean = languageName.trim();
  return `I'm new to ${clean !== "" ? clean : "this language"}`;
}

export function welcomeSomeFor(languageName: string): string {
  const clean = languageName.trim();
  return `I understand some ${clean !== "" ? clean : "this language"}`;
}

export const welcomeNew = welcomeNewFor("Spanish");
export const welcomeSome = welcomeSomeFor("Spanish");

// ---- About / Licenses / Dictionary Export ----

export const aboutContactHeading = "Contact";
export const aboutContactBody =
  "Questions, feedback, or privacy requests? Use the support link on Coquí's store page or reply to your test invite.";
export const aboutPrivacyHeading = "Privacy";
export const aboutPrivacyBody =
  "Your progress and settings stay on this device. Coquí does not run ads or track you. Speech recognition and live calls use your microphone only while you use them.";
export const aboutLicensesHeading = "Licenses";
export const aboutLicensesRow = "Licenses";
export const aboutLicensesBack = "Back";
export const aboutDictionaryHeading = "Offline dictionary";
export const aboutDictionaryCredit =
  "Word meanings: Wiktionary (en.wiktionary.org), by its contributors, under CC BY-SA 4.0 (creativecommons.org/licenses/by-sa/4.0). We shortened them. Extracted with wiktextract by Tatu Ylonen (kaikki.org). Which words, and their order: FrequencyWords by Hermit Dave, from OpenSubtitles, CC BY-SA 4.0. The dictionary file is free to copy under the same licence.";
export const aboutExportDictionaryButton = "Export dictionary";
export const aboutExportDictionaryBusy = "Exporting dictionary…";
export const aboutExportDictionaryUnavailable =
  "Exporting the dictionary is not available on this device yet.";
export const aboutExportDictionaryFailed = "Coquí could not export the dictionary files.";
export const aboutExportDictionaryWebNextNotice =
  "Saved es-en.tsv to your downloads. Select Save NOTICE.md to download the license notice.";
export const aboutRow = "About";

export function aboutExportSaveMissingButton(fileName: string): string {
  return `Save ${fileName}`;
}

function formatSavedDictionaryList(
  saved: readonly { readonly fileName: string; readonly place: string }[],
): string {
  return saved
    .map((item) => (item.place.trim() !== "" ? `${item.fileName} (${item.place})` : item.fileName))
    .join(", ");
}

export function aboutExportDictionaryPartialSaved(
  saved: readonly { readonly fileName: string; readonly place: string }[],
  missingFileNames: readonly string[],
): string {
  const savedList = formatSavedDictionaryList(saved);
  const actions = missingFileNames.map((name) => aboutExportSaveMissingButton(name)).join(", ");
  return `Saved ${savedList}. Select ${actions} to export ${missingFileNames.join(", ")}.`;
}

export function aboutExportDictionarySavedSummary(
  saved: readonly { readonly fileName: string; readonly place: string }[],
): string {
  return `Saved ${formatSavedDictionaryList(saved)}.`;
}

export function aboutExportDictionaryPartialFailed(missingFileNames: readonly string[]): string {
  const actions = missingFileNames.map((name) => aboutExportSaveMissingButton(name)).join(", ");
  return `Could not save ${missingFileNames.join(", ")}. Select ${actions} to try again.`;
}

export function aboutExportDictionarySuccess(places: readonly string[]): string {
  const unique: string[] = [];
  const seen = new Set<string>();
  for (const place of places) {
    const trimmed = place.trim();
    if (trimmed === "" || seen.has(trimmed)) continue;
    seen.add(trimmed);
    unique.push(trimmed);
  }
  if (unique.length === 0) return "Exported es-en.tsv and NOTICE.md.";
  return `Exported es-en.tsv and NOTICE.md (${unique.join(", ")}).`;
}

export function licensesSummaryLine(count: number, spdxVersion: string): string {
  return `${String(count)} bundled and build components (${spdxVersion}).`;
}

export const licensesCopyrightLabel = "Copyright";
export const licensesSourceLabel = "Source";
export const licensesNoticeToggleLabel = "View notice text";

// ---- Install Hint ----

export const installHint = "To install: Share, then Add to Home Screen";
export const installHintDismissLabel = "Close";

// ---- Me Stats & Progress ----

export const meTitle = "Me";
export const meHowCoquiWorks = "How Coquí works";
export const meMinutesStudied = "minutes studied";
export const meAllLanguages = "all languages";
export const meTodayLabel = "Today";
export const meWeekdayInitials: readonly string[] = ["M", "T", "W", "T", "F", "S", "S"];
export const meListening = "Listening";
export const meSpeaking = "Speaking";
export const meReading = "Reading";
export const meReadingNote = "Open now. Counts from A2.";
export const meReadingOpenNote = "Open now.";

export function pluralWord(count: number, one: string, many?: string): string {
  return count === 1 ? one : (many ?? `${one}s`);
}

export function meStreakLabel(streak: number, dayWord: string): string {
  return `${String(streak)} ${dayWord}`;
}

export function meWeekChartLabel(params: {
  readonly priorSix: readonly number[];
  readonly today: number;
  readonly goal: number;
}): string {
  return `Minutes studied in the last 7 days: ${params.priorSix.join(", ")}, and ${String(params.today)} so far today. Your goal is ${String(params.goal)} min a day.`;
}

export function mePlaceProgressLabel(params: {
  readonly level: string;
  readonly placeNumber: number;
  readonly placeTotal: number;
}): string {
  return `${params.level} · place ${String(params.placeNumber)} of ${String(params.placeTotal)}`;
}

export function languageSummaryLine(params: {
  readonly level: string;
  readonly placeNumber: number;
  readonly placeTotal: number;
  readonly wordCount: number;
  readonly wordUnit: string;
  readonly placeName?: string | null;
}): string {
  const trimmedPlace = params.placeName?.trim();
  if (params.placeTotal > 0 && trimmedPlace !== undefined && trimmedPlace !== "") {
    return `${mePlaceProgressLabel({
      level: params.level,
      placeNumber: params.placeNumber,
      placeTotal: params.placeTotal,
    })} · ${trimmedPlace}`;
  }
  const wordsPart = `${String(params.wordCount)} ${params.wordUnit}`;
  if (params.placeTotal <= 0) return `${params.level} · ${wordsPart}`;
  return `${mePlaceProgressLabel({
    level: params.level,
    placeNumber: params.placeNumber,
    placeTotal: params.placeTotal,
  })} · ${wordsPart}`;
}

export function mePlaceDashesActiveLabel(params: {
  readonly done: number;
  readonly currentNumber: number;
  readonly toGo: number;
}): string {
  return `Places: ${String(params.done)} done, on place ${String(params.currentNumber)}, ${String(params.toGo)} to go`;
}

export function mePlaceDashesSummaryLabel(params: {
  readonly done: number;
  readonly toGo: number;
}): string {
  return `Places: ${String(params.done)} done, ${String(params.toGo)} to go`;
}

export function meTownPlaceDashesLabel(params: {
  readonly open: number;
  readonly currentNumber: number;
  readonly total: number;
  readonly locked: number;
}): string {
  return `Places: ${String(params.open)} of ${String(params.total)} open, on place ${String(params.currentNumber)}, ${String(params.locked)} locked`;
}

export function meSkillGoodLabel(good: number, total: number): string {
  return `${String(good)} of ${String(total)} good`;
}

/** Shown in place of "0 of 0 good" while a course has no counted words yet. */
export const meSkillNoWordsYet = "No words yet";

export function meSkillGoodSemanticLabel(good: number, total: number): string {
  return `${String(good)} of ${String(total)} words good`;
}

export function meLevelCheckPartialSuffix(done: number, total: number): string {
  return `${String(done)} of ${String(total)} skills done.`;
}

export function meLevelCheckDoneSuffix(level: string): string {
  return `Level: ${level}.`;
}

export function meBuildLabel(build: string): string {
  return `build ${build}`;
}

export function languageChipAriaLabel(englishName: string, level?: string): string {
  return level !== undefined && level !== ""
    ? `${englishName}, level ${level}. Change language.`
    : `${englishName}. Change language.`;
}

// ---- Plans ----

export const plansTitle = "Plans";
export const plansBackLabel = "Back";
export const plansUnavailableTitle = "Plans aren't open yet";
export const plansUnavailableBody =
  "Everything in Coquí is open at no cost while we build it.";
export const plansCourseAndLibraryOpenBody =
  "The course, Town, and library are open at no cost while we build Coquí. Live speaking calls aren't enabled in this build.";
export const plansPreBillingBody =
  "Paid plans aren't open yet. No purchases are available while we build Coquí.";

export function plansAvailabilityBody(entitlements: Pick<Entitlements, "plan" | "has">): string {
  const hasCourse = entitlements.has("everyPlace") && entitlements.has("library");
  if (hasCourse && entitlements.has("calls")) {
    return plansUnavailableBody;
  }
  if (hasCourse) {
    return plansCourseAndLibraryOpenBody;
  }
  return plansPreBillingBody;
}

// ---- Languages Sheet ----

export const languagesSheetTitle = "Your languages";
export const addLanguageHeading = "Add a language";
export const switchLanguageLabel = "Switch";
export const languagesSectionA11y = "Languages";
export const languagesRadioGroupA11y = "Language you are learning now";
export const languagesFootLine =
  "Each language keeps its own map and its own words. Your streak and your minutes count across all of them.";

// ---- Move my progress & Start over ----

export const backupMoveTitle = "Move my progress";
export const startOverTitle = "Start over";
export const backupMoveIntro =
  "Save your progress to a file, or open a backup file from another device.";
export const backupSaveButton = "Save a backup file";
export const backupOpenButton = "Open a backup file";
export const backupReplacePrompt = "Replace my progress with this file?";
export const backupReplaceButton = "Replace";
export const backupCancelButton = "Cancel";

export const backupErrorNotBackup = "This is not a Coquí backup file.";
export const backupErrorNewerVersion =
  "This file is from a newer Coquí. Update the app first.";
export const backupErrorDamaged = "This file is damaged. Nothing was changed.";
export const backupErrorWriteFailed = "Coquí could not save it. Nothing was changed.";
export const backupErrorPickerUnavailable = "Opening a backup file is not available here.";

export function backupSavedTo(place: string): string {
  return `Saved to ${place}.`;
}

export function backupErrorForReason(reason: BackupFileReason): string {
  switch (reason) {
    case "notBackup":
      return backupErrorNotBackup;
    case "newerVersion":
      return backupErrorNewerVersion;
    case "damaged":
      return backupErrorDamaged;
    case "writeFailed":
      return backupErrorWriteFailed;
  }
}

const BACKUP_MONTHS: readonly string[] = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
];

const FALLBACK_LANGUAGE_NAMES: Readonly<Record<string, string>> = {
  es: "Spanish",
  fr: "French",
  ar: "Arabic",
};

/**
 * Formats a `BackupSummary` for display before confirming a backup restore.
 * Reads UTC calendar fields of `summary.made` so formatting is consistent across timezones.
 */
export function formatBackupSummary(
  summary: BackupSummary,
  languageNames: Readonly<Record<string, string>> = {},
): string {
  const made = new Date(summary.made);
  const monthName = BACKUP_MONTHS[made.getUTCMonth()] ?? "Jan";
  const parts: string[] = [
    `From ${monthName} ${String(made.getUTCDate())}, ${String(made.getUTCFullYear())} (UTC).`,
  ];

  for (const [code, count] of Object.entries(summary.wordsByLanguage)) {
    const name = languageNames[code] ?? FALLBACK_LANGUAGE_NAMES[code] ?? code;
    const unit = count === 1 ? "word" : "words";
    parts.push(`${name}: ${String(count)} ${unit}.`);
  }

  parts.push(`${String(summary.streakDays)}-day streak.`);

  const total = summary.totalMinutes < 0 ? 0 : summary.totalMinutes;
  const hours = Math.floor(total / 60);
  const mins = total % 60;
  if (hours > 0 && mins > 0) {
    parts.push(`${String(hours)} h ${String(mins)} min.`);
  } else if (hours > 0) {
    parts.push(`${String(hours)} h.`);
  } else {
    parts.push(`${String(mins)} min.`);
  }

  parts.push(`${String(summary.bookCount)} ${summary.bookCount === 1 ? "book" : "books"}.`);
  parts.push(
    `${String(summary.savedVideoCount)} ${summary.savedVideoCount === 1 ? "video" : "videos"}.`,
  );

  return parts.join(" ");
}

export const startOverIntro = "Starting over erases everything on this device:";
export const startOverBullet = "•";
export const startOverEraseItems: readonly string[] = [
  "Every language's words",
  "Your streak and minutes",
  "The Town",
  "Books",
  "Videos",
  "Settings",
];
export const startOverSaveBackupFirst = "Save a backup file first";
export const startOverContinueButton = "Start over";
export const startOverSecondConfirmTitle = "Erase everything on this device?";
export const startOverSecondConfirmBody = "This cannot be undone unless you saved a backup file.";
export const startOverEraseEverythingButton = "Erase everything";
export const startOverErrorEraseFailed = "Coquí could not erase your progress. Try again.";

// ---- Offline Packs ----

export const offlinePacksTitle = "Offline packs";
export const offlinePacksIntro =
  "Content stored on this device so stories, the dictionary, and town scenes work without internet.";
export const offlinePacksDownloadButton = "Download";
export const offlinePacksVerifyButton = "Verify";
export const offlinePacksRemoveButton = "Remove";
export const offlinePacksConfirmRemoveButton = "Confirm remove";
export const offlinePacksCancelRemoveButton = "Keep";
export const offlinePacksVerifiedLabel = "Verified";
export const offlinePacksVerifyFailed = "Pack check found a problem.";
export const offlinePacksActionFailed = "Coquí could not update this pack. Try again.";
export const offlinePacksEmptyTitle = "No offline packs available";
export const offlinePacksEmptyBody =
  "This build loads stories and scenes directly. Downloadable offline packs will appear here when available.";

export function offlinePackStatusLabel(status: OfflinePackStatus): string {
  switch (status) {
    case "bundled":
      return "Included offline archive";
    case "installed":
      return "Installed";
    case "available":
      return "Not downloaded";
    case "downloading":
      return "Downloading…";
    case "verifying":
      return "Checking…";
    case "error":
      return "Error";
  }
}

export function offlinePackFilesCount(count: number): string {
  return `${String(count)} ${pluralWord(count, "file")}`;
}

export function offlinePackArchiveSizeLabel(bytes: number): string {
  return `Archive size: ${formatStorageBytes(bytes)}`;
}

export function formatStorageBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return "0 KB";
  const mb = 1000 * 1000;
  if (bytes >= mb) {
    const value = bytes / mb;
    return `${value >= 10 ? value.toFixed(0) : value.toFixed(1)} MB`;
  }
  const kb = Math.max(1, Math.round(bytes / 1000));
  return `${String(kb)} KB`;
}

export function offlinePacksTotalUsageLabel(bytes: number): string {
  return `Offline pack archive size: ${formatStorageBytes(bytes)}`;
}
