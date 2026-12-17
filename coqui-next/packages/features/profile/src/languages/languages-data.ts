import {
  courseLanguage,
  SPANISH,
  type CourseCatalog,
  type Language,
  type ProgressStore,
  type ProgressStoreCollection,
  type Subscribable,
  type TownEngine,
  type TownPack,
} from "@coqui/contracts";
import type { CoquiServices } from "@coqui/wiring";
import type { ProfileExtras } from "../types.ts";
import { languageSummaryLine, pluralWord } from "../wording.ts";
import {
  hasSavedChecksFromRaw,
  isCountedWord,
  isRecord,
  jsTruthy,
  resolveEffectiveCefr,
} from "../yo/checks-inspect.ts";
import { currentPlaceIndex } from "../yo/me-data.ts";
import { resolveTownPlaceProgress, samePrimaryLanguageCode } from "../yo/town-place-progress.ts";

/** Shared setting key holding the active language code (`coqui.shared.v1` `'idioma'`). */
export const CURRENT_LANGUAGE_SETTING_KEY = "idioma";

/** Default CEFR level label. */
export const DEFAULT_LANGUAGE_LEVEL = "A1";

export function isValidLanguageCode(code: string): boolean {
  return code !== "" && !code.includes(".") && !/\s/.test(code);
}

/**
 * Whether `progress` has at least one recorded word, story, or valid saved check
 * record, matching `ProgressStores.hasProgress`.
 */
export function progressHasActivity(progress: ProgressStore, course: CourseCatalog): boolean {
  for (const _word of progress.words) {
    return true;
  }
  const rawStories = progress.raw["cuentos"];
  if (isRecord(rawStories) && Object.values(rawStories).some(jsTruthy)) {
    return true;
  }
  for (const place of course.places) {
    if (place.stories.some((id) => progress.played(id))) return true;
  }
  return hasSavedChecksFromRaw(progress.raw["checks"]);
}

export interface LanguageEntry {
  readonly language: Language;
  readonly hasProgress: boolean;
  readonly wordCount: number;
  readonly placeNumber: number;
  readonly placeTotal: number;
  readonly level: string;
  readonly currentPlaceName: string | null;
  readonly summaryLine: string;
}

export function languageEntryFrom(params: {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly progressStores?: ProgressStoreCollection | undefined;
  readonly level?: string | undefined;
  readonly townPack?: TownPack | undefined;
  readonly townEngine?: TownEngine | undefined;
}): LanguageEntry {
  const { course, progress, progressStores, townPack, townEngine } = params;
  const language = courseLanguage(course);
  const resolvedLevel = resolveEffectiveCefr(progress, params.level);
  const townPlaces = resolveTownPlaceProgress({
    townPack,
    townEngine,
    progress,
    resolvedLevel,
    courseLanguageCode: language.code,
  });

  let placeTotal: number;
  let placeNumber: number;
  let currentPlaceName: string | null;

  if (townPlaces !== null) {
    placeTotal = townPlaces.placeTotal;
    placeNumber = townPlaces.currentPlace.n;
    currentPlaceName = townPlaces.currentPlace.name;
  } else {
    const places = course.places;
    placeTotal = places.length;
    const active = places[currentPlaceIndex(progress, places)];
    placeNumber = placeTotal === 0 || active === undefined ? 0 : active.n;
    currentPlaceName = null;
  }

  const hasProgress =
    progressStores !== undefined && isValidLanguageCode(language.code)
      ? progressStores.hasProgress(language.code)
      : progressHasActivity(progress, course);

  const wordCount = [...progress.words].filter(isCountedWord).length;

  return {
    language,
    hasProgress,
    wordCount,
    placeNumber,
    placeTotal,
    level: resolvedLevel,
    currentPlaceName,
    summaryLine: languageSummaryLine({
      level: resolvedLevel,
      placeNumber,
      placeTotal,
      wordCount,
      wordUnit: pluralWord(wordCount, "word"),
      placeName: currentPlaceName,
    }),
  };
}

export interface LanguagesSource {
  currentLanguageCode(): string;
  entries(): readonly LanguageEntry[];
  readonly changes: Subscribable<void>;
  selectLanguage(code: string): void;
}

export interface LanguagesPartition {
  readonly currentCode: string;
  readonly yourLanguages: readonly LanguageEntry[];
  readonly addableLanguages: readonly LanguageEntry[];
}

/**
 * Splits `source.entries()` into "Your languages" (current first, then any other
 * language with progress) and "Add a language" (catalog languages with no progress yet).
 */
export function partitionLanguages(source: LanguagesSource): LanguagesPartition {
  const seen = new Set<string>();
  const unique: LanguageEntry[] = [];
  for (const entry of source.entries()) {
    if (!seen.has(entry.language.code)) {
      seen.add(entry.language.code);
      unique.push(entry);
    }
  }
  const requestedCode = source.currentLanguageCode();
  const firstEntry = unique[0];
  if (firstEntry === undefined) {
    return {
      currentCode: requestedCode,
      yourLanguages: [],
      addableLanguages: [],
    };
  }

  const current =
    unique.find((entry) => entry.language.code === requestedCode) ?? firstEntry;
  const effectiveCurrentCode = current.language.code;

  const yourLanguages: LanguageEntry[] = [
    current,
    ...unique.filter(
      (entry) => entry.language.code !== effectiveCurrentCode && entry.hasProgress,
    ),
  ];
  const addableLanguages = unique.filter(
    (entry) => entry.language.code !== effectiveCurrentCode && !entry.hasProgress,
  );

  return {
    currentCode: effectiveCurrentCode,
    yourLanguages,
    addableLanguages,
  };
}

/** Default `LanguagesSource` backed by `CoquiServices` and optional `ProfileExtras`. */
export function createServicesLanguagesSource(
  services: CoquiServices,
  extras?: ProfileExtras,
): LanguagesSource {
  const progressStores = extras?.progressStores;
  const availableCourses = extras?.availableCourses ?? [];

  const currentLanguageCode = (): string => {
    if (progressStores !== undefined && isValidLanguageCode(progressStores.currentLanguageCode)) {
      return progressStores.currentLanguageCode;
    }
    const stored = services.progressStore.setting(CURRENT_LANGUAGE_SETTING_KEY);
    if (typeof stored === "string" && isValidLanguageCode(stored)) {
      return stored;
    }
    return courseLanguage(services.courseCatalog).code || SPANISH.code;
  };

  const entries = (): readonly LanguageEntry[] => {
    if (progressStores !== undefined) {
      const activeCourseLang = courseLanguage(services.courseCatalog).code;
      const courses: readonly CourseCatalog[] =
        availableCourses.length > 0
          ? availableCourses.some((c) => courseLanguage(c).code === activeCourseLang)
            ? availableCourses
            : [services.courseCatalog, ...availableCourses]
          : [services.courseCatalog];
      const activeCode = currentLanguageCode();
      const hasActiveMatch = courses.some((c) =>
        samePrimaryLanguageCode(courseLanguage(c).code, activeCode),
      );
      return courses.map((course, index) => {
        const lang = courseLanguage(course);
        const store = progressStores.forLanguage(lang);
        const isActive = hasActiveMatch
          ? samePrimaryLanguageCode(lang.code, activeCode)
          : index === 0;
        return languageEntryFrom({
          course,
          progress: store,
          progressStores,
          townPack: isActive ? extras?.townPack : undefined,
          townEngine: isActive ? services.townEngine : undefined,
        });
      });
    }

    return [
      languageEntryFrom({
        course: services.courseCatalog,
        progress: services.progressStore,
        townPack: extras?.townPack,
        townEngine: services.townEngine,
      }),
    ];
  };

  const changes: Subscribable<void> = {
    subscribe: (listener) => {
      const unsubProgress = (progressStores?.changes ?? services.progressStore.changes).subscribe(
        listener,
      );
      const unsubTown = services.townEngine.changes.subscribe(() => {
        listener();
      });
      return () => {
        unsubProgress();
        unsubTown();
      };
    },
  };

  const selectLanguage = (code: string): void => {
    if (!isValidLanguageCode(code)) {
      throw new TypeError(`Invalid language code: ${code}`);
    }
    if (progressStores !== undefined) {
      progressStores.currentLanguageCode = code;
      return;
    }
    services.progressStore.setSetting(CURRENT_LANGUAGE_SETTING_KEY, code);
  };

  return { currentLanguageCode, entries, changes, selectLanguage };
}
