import {
  courseLanguage,
  minutesOn as storeMinutesOn,
  stageMax as storeStageMax,
  supportsLanguageCatalog,
  type CalendarDate,
  type CourseCatalog,
  type Language,
  type LocalDayKey,
  type Place,
  type ProgressStore,
  type ProgressStoreCollection,
  type TownEngine,
  type TownPack,
} from "@coqui/contracts";
import type { DashState } from "../types.ts";
import {
  meLevelCheckDoneSuffix,
  meLevelCheckPartialSuffix,
  mePlaceDashesActiveLabel,
  mePlaceDashesSummaryLabel,
  meStreakLabel,
  meTodayLabel,
  meWeekChartLabel,
  meWeekdayInitials,
  pluralWord,
  yoLevelCheckContinue,
  yoLevelCheckHelp,
  yoLevelCheckInProgress,
  yoLevelCheckNotDone,
  yoLevelCheckView,
  yoStart,
} from "../wording.ts";
import {
  CHECK_SKILLS,
  checkPlacementStageFromRaw,
  hasInProgressCheckFromRaw,
  higherCefr,
  isCountedWord,
  isRecord,
  resolveEffectiveCefr,
  skillCheckResultsFromRaw,
} from "./checks-inspect.ts";
import { resolveTownPlaceProgress } from "./town-place-progress.ts";

export { hasReadyLevelCheck, isCountedWord } from "./checks-inspect.ts";

/** Default minutes-a-day goal when `ajustes.min` is missing or non-positive. */
export const DEFAULT_GOAL_MINUTES = 30;

/** Number of days plotted in the Me minutes bar chart. */
export const ME_CHART_DAYS = 7;

/** Minutes options offered by the segmented pill control (`[15, 30, 60, 120]`). */
export const MINUTE_PILLS: readonly number[] = [15, 30, 60, 120];

const A2_AND_UP = new Set<string>(["A2", "B1", "B2", "C1", "C2"]);

/** `Math.round(x)` matching Dart's `jsRound` (`(x + 0.5).floor()`, halves go up). */
export function jsRound(value: number): number {
  return Math.floor(value + 0.5);
}

/** Index of `min` in `MINUTE_PILLS`, or `-1` when not one of the preset pills. */
export function minutePillIndex(min: unknown): number {
  if (typeof min !== "number" || !Number.isFinite(min)) return -1;
  return MINUTE_PILLS.indexOf(min);
}

/** Computes the help text for the Me Level check row from `progress` and `resolvedLevel`. */
export function levelCheckHelpText(progress: ProgressStore, resolvedLevel: string): string {
  const checks = progress.raw["checks"];
  const placement = checkPlacementStageFromRaw(checks);
  if (placement !== null) {
    return `${yoLevelCheckHelp} ${meLevelCheckDoneSuffix(higherCefr(resolvedLevel, placement))}`;
  }
  const results = skillCheckResultsFromRaw(checks);
  if (results.size > 0) {
    return `${yoLevelCheckHelp} ${meLevelCheckPartialSuffix(results.size, CHECK_SKILLS.length)}`;
  }
  if (hasInProgressCheckFromRaw(checks)) {
    return `${yoLevelCheckHelp} ${yoLevelCheckInProgress}`;
  }
  const rawHistorias = progress.levelResult?.["historias"];
  if (typeof rawHistorias === "number" && Number.isFinite(rawHistorias)) {
    return `${yoLevelCheckHelp} ${meLevelCheckDoneSuffix(resolvedLevel)}`;
  }
  return `${yoLevelCheckHelp} ${yoLevelCheckNotDone}`;
}

/** Computes the button label for the Me Level check row from `progress`. */
export function levelCheckActionLabel(progress: ProgressStore): string {
  const checks = progress.raw["checks"];
  if (checkPlacementStageFromRaw(checks) !== null) return yoLevelCheckView;
  if (skillCheckResultsFromRaw(checks).size > 0) return yoLevelCheckContinue;
  if (hasInProgressCheckFromRaw(checks)) return yoLevelCheckContinue;
  const rawHistorias = progress.levelResult?.["historias"];
  if (typeof rawHistorias === "number" && Number.isFinite(rawHistorias)) {
    return yoLevelCheckView;
  }
  return yoStart;
}

/** Formats a `CalendarDate` as `YYYY-MM-DD`. */
export function civilIsoDay(day: CalendarDate): LocalDayKey {
  const year = String(day.year).padStart(4, "0");
  const month = String(day.month).padStart(2, "0");
  const date = String(day.day).padStart(2, "0");
  return `${year}-${month}-${date}`;
}

/**
 * Reads daily study minutes for `dayKey` from `progressStores` (when present) or
 * `progress` (`LanguageProgress.minutesOn`), falling back to `progress.raw['minutosDia'][dayKey]`.
 */
export function readMinutesOn(
  progress: ProgressStore,
  dayKey: LocalDayKey,
  progressStores?: ProgressStoreCollection,
): number {
  if (progressStores !== undefined) {
    const fromCollection = progressStores.minutesOn(dayKey);
    if (Number.isFinite(fromCollection) && fromCollection > 0) {
      return fromCollection;
    }
  }
  const fromStore = storeMinutesOn(progress, dayKey);
  if (Number.isFinite(fromStore) && fromStore > 0) {
    return fromStore;
  }
  const byDay = progress.raw["minutosDia"];
  if (!isRecord(byDay)) return 0;
  const value = byDay[dayKey];
  if (typeof value === "number" && Number.isFinite(value) && value > 0) {
    return value;
  }
  return 0;
}

/** English single-letter weekday initial for ISO weekday (`1` = Mon .. `7` = Sun). */
export function weekdayInitial(isoWeekday: number): string {
  if (isoWeekday < 1 || isoWeekday > 7) return "";
  return meWeekdayInitials[isoWeekday - 1] ?? "";
}

/** Resolves the learner's CEFR level label (`override` or effective `progress` CEFR). */
export function resolveLevel(progress: ProgressStore, override?: string): string {
  return resolveEffectiveCefr(progress, override);
}

/** Whether reading counts toward word mastery at `level` (A2 and above). */
export function tracksReadingForLevel(level: string): boolean {
  return A2_AND_UP.has(level.trim().toUpperCase());
}

/** Resolves the positive daily goal in minutes from `ajustes.min`. */
export function resolveGoalMinutes(rawMin: unknown): number {
  if (typeof rawMin === "number" && Number.isFinite(rawMin) && rawMin > 0) {
    return Math.max(1, jsRound(rawMin));
  }
  return DEFAULT_GOAL_MINUTES;
}

export interface MeDayBar {
  readonly dayKey: LocalDayKey;
  readonly label: string;
  readonly minutes: number;
  readonly roundedMinutes: number;
  readonly isToday: boolean;
}

export interface MeViewData {
  readonly totalMinutes: number;
  readonly streak: number;
  readonly streakLabel: string;
  readonly goalMinutes: number;
  readonly selectedMinutePill: number | null;
  readonly weekBars: readonly MeDayBar[];
  readonly weekChartSemanticLabel: string;
  readonly language: Language;
  readonly level: string;
  readonly tracksReading: boolean;
  readonly currentPlace: Place | null;
  readonly placeTotal: number;
  readonly placeDashes: readonly DashState[];
  readonly placeDashesSemanticLabel: string;
  readonly totalWords: number;
  readonly listeningGood: number;
  readonly speakingGood: number;
  readonly listeningFraction: number;
  readonly speakingFraction: number;
  readonly stageMax: number;
  readonly levelCheckHelp: string;
  readonly levelCheckActionLabel: string;
}

function isPlaceDone(progress: ProgressStore, place: Place): boolean {
  return place.stories.length > 0 && place.stories.every((id) => progress.played(id));
}

export function currentPlaceIndex(progress: ProgressStore, places: readonly Place[]): number {
  const index = places.findIndex(
    (place) => place.stories.length > 0 && !place.stories.every((id) => progress.played(id)),
  );
  return Math.max(0, index);
}

export function localCalendarDateAt(instantMs: number, utcOffsetMinutes?: number): CalendarDate {
  if (utcOffsetMinutes !== undefined) {
    const shifted = new Date(instantMs + utcOffsetMinutes * 60_000);
    return {
      year: shifted.getUTCFullYear(),
      month: shifted.getUTCMonth() + 1,
      day: shifted.getUTCDate(),
    };
  }
  const local = new Date(instantMs);
  return {
    year: local.getFullYear(),
    month: local.getMonth() + 1,
    day: local.getDate(),
  };
}

function clampFraction(value: number): number {
  if (!Number.isFinite(value) || value <= 0) return 0;
  return value >= 1 ? 1 : value;
}

export interface BuildMeViewDataInput {
  readonly progress: ProgressStore;
  readonly course: CourseCatalog;
  readonly language?: Language;
  readonly nowMs: number;
  readonly progressStores?: ProgressStoreCollection | undefined;
  readonly townPack?: TownPack | undefined;
  readonly townEngine?: TownEngine | undefined;
  readonly minutesOn?: ((dayKey: LocalDayKey) => number) | undefined;
  readonly stageMax?: number | undefined;
  readonly level?: string | undefined;
  readonly utcOffsetMinutes?: number | undefined;
}

/** Computes `MeViewData` from `progress`, `course`, `nowMs`, and optional overrides. */
export function buildMeViewData(input: BuildMeViewDataInput): MeViewData {
  const { progress, course, nowMs, progressStores, townPack, townEngine } = input;
  const language =
    input.language ??
    (supportsLanguageCatalog(course) ? courseLanguage(course) : courseLanguage(course));
  const resolvedStageMax = Math.max(1, input.stageMax ?? storeStageMax(progress));
  const rawTotalMinutes = progressStores?.minutes ?? progress.minutes;
  const totalMinutes = Math.max(
    0,
    jsRound(Number.isFinite(rawTotalMinutes) ? rawTotalMinutes : 0),
  );
  const rawStreak = progressStores?.streak ?? progress.streak;
  const streak = Math.max(0, Number.isFinite(rawStreak) ? Math.trunc(rawStreak) : 0);

  const rawMin = progress.setting("min");
  const goalMinutes = resolveGoalMinutes(rawMin);
  const pillIdx = minutePillIndex(rawMin);
  const selectedMinutePill = pillIdx >= 0 ? (MINUTE_PILLS[pillIdx] ?? null) : null;

  const today = localCalendarDateAt(nowMs, input.utcOffsetMinutes);
  const readDay =
    input.minutesOn ??
    ((dayKey: LocalDayKey): number => readMinutesOn(progress, dayKey, progressStores));

  const weekBars: MeDayBar[] = [];
  for (let offset = ME_CHART_DAYS - 1; offset >= 0; offset -= 1) {
    const utcDay = new Date(Date.UTC(today.year, today.month - 1, today.day - offset));
    const calendarDay: CalendarDate = {
      year: utcDay.getUTCFullYear(),
      month: utcDay.getUTCMonth() + 1,
      day: utcDay.getUTCDate(),
    };
    const dayKey = civilIsoDay(calendarDay);
    const rawValue = readDay(dayKey);
    const safeMinutes = Number.isFinite(rawValue) && rawValue > 0 ? rawValue : 0;
    const isToday = offset === 0;
    const isoWeekday = ((utcDay.getUTCDay() + 6) % 7) + 1;
    weekBars.push({
      dayKey,
      label: isToday ? meTodayLabel : weekdayInitial(isoWeekday),
      minutes: safeMinutes,
      roundedMinutes: jsRound(safeMinutes),
      isToday,
    });
  }

  const priorSix = weekBars.slice(0, -1).map((bar) => bar.roundedMinutes);
  const todayBar = weekBars[weekBars.length - 1];
  const weekChartSemanticLabel = meWeekChartLabel({
    priorSix,
    today: todayBar?.roundedMinutes ?? 0,
    goal: goalMinutes,
  });

  const resolvedLevel = resolveLevel(progress, input.level);
  const townPlaces = resolveTownPlaceProgress({
    townPack,
    townEngine,
    progress,
    resolvedLevel,
    courseLanguageCode: language.code,
  });

  let currentPlace: Place | null;
  let placeTotal: number;
  let placeDashes: readonly DashState[];
  let placeDashesSemanticLabel: string;

  if (townPlaces !== null) {
    currentPlace = townPlaces.currentPlace;
    placeTotal = townPlaces.placeTotal;
    placeDashes = townPlaces.placeDashes;
    placeDashesSemanticLabel = townPlaces.placeDashesSemanticLabel;
  } else {
    const places = course.places;
    const activeIndex = places.length === 0 ? -1 : currentPlaceIndex(progress, places);
    currentPlace = activeIndex >= 0 ? (places[activeIndex] ?? null) : null;
    const hasActivePlace =
      currentPlace !== null &&
      currentPlace.stories.length > 0 &&
      !isPlaceDone(progress, currentPlace);

    const fallbackDashes: DashState[] = [];
    let doneCount = 0;
    let toGoCount = 0;
    for (let i = 0; i < places.length; i += 1) {
      const place = places[i];
      if (place === undefined) continue;
      if (hasActivePlace && i === activeIndex) {
        fallbackDashes.push("current");
      } else if (isPlaceDone(progress, place)) {
        fallbackDashes.push("done");
        doneCount += 1;
      } else {
        fallbackDashes.push("notYet");
        toGoCount += 1;
      }
    }

    placeTotal = places.length;
    placeDashes = fallbackDashes;
    placeDashesSemanticLabel =
      hasActivePlace && currentPlace !== null
        ? mePlaceDashesActiveLabel({
            done: doneCount,
            currentNumber: currentPlace.n,
            toGo: toGoCount,
          })
        : mePlaceDashesSummaryLabel({ done: doneCount, toGo: toGoCount });
  }

  const countedWords = [...progress.words].filter(isCountedWord);
  const totalWords = countedWords.length;
  const listeningGood = countedWords.filter((word) => word.ear.etapa >= resolvedStageMax).length;
  const speakingGood = countedWords.filter((word) => word.mouth.etapa >= resolvedStageMax).length;

  return {
    totalMinutes,
    streak,
    streakLabel: meStreakLabel(streak, pluralWord(streak, "day")),
    goalMinutes,
    selectedMinutePill,
    weekBars,
    weekChartSemanticLabel,
    language,
    level: resolvedLevel,
    tracksReading: tracksReadingForLevel(resolvedLevel),
    currentPlace,
    placeTotal,
    placeDashes,
    placeDashesSemanticLabel,
    totalWords,
    listeningGood,
    speakingGood,
    listeningFraction: totalWords <= 0 ? 0 : clampFraction(listeningGood / totalWords),
    speakingFraction: totalWords <= 0 ? 0 : clampFraction(speakingGood / totalWords),
    stageMax: resolvedStageMax,
    levelCheckHelp: levelCheckHelpText(progress, resolvedLevel),
    levelCheckActionLabel: levelCheckActionLabel(progress),
  };
}
