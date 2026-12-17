import {
  a1Done,
  CEFR_LEVELS,
  type CefrLevel,
  type Place,
  type ProgressStore,
  type TownBuilding,
  type TownEngine,
  type TownLayout,
  type TownPack,
} from "@coqui/contracts";
import type { DashState } from "../types.ts";
import { meTownPlaceDashesLabel } from "../wording.ts";

/** Retired Town building excluded from the live Town Map layout. */
export const RETIRED_TOWN_BUILDING_ID = "town_fort";

const FAMILY_HOUSE_BUILDING_ID = "family_house";
const ADULT_HOME_BUILDING_ID = "home";

export interface TownPlaceProgress {
  readonly currentPlace: Place;
  readonly placeTotal: number;
  readonly placeDashes: readonly DashState[];
  readonly placeDashesSemanticLabel: string;
}

/** Extracts the normalized primary language subtag from a BCP-47 code. */
export function primaryLanguageSubtag(code: string): string {
  const trimmed = code.trim().toLowerCase();
  if (trimmed === "") return "";
  return trimmed.split(/[-_]/, 1)[0] ?? "";
}

/** Whether `left` and `right` share a non-empty primary language subtag. */
export function samePrimaryLanguageCode(left: string, right: string): boolean {
  const subLeft = primaryLanguageSubtag(left);
  const subRight = primaryLanguageSubtag(right);
  return subLeft !== "" && subLeft === subRight;
}

/** Active buildings shown on the live Town Map, excluding retired buildings. */
export function activeTownMapBuildings(layout: TownLayout): readonly TownBuilding[] {
  return layout.buildings.filter((building) => building.id !== RETIRED_TOWN_BUILDING_ID);
}

/**
 * Resolves the localized display name for `building` from `pack.signs` or its
 * entry room sign anchors, falling back to a humanized building id.
 */
export function townBuildingDisplayName(building: TownBuilding, pack: TownPack): string {
  const signText = pack.signs[`sign_${building.id}`]?.trim();
  if (signText !== undefined && signText !== "") {
    return signText;
  }
  const entryRoom = pack.rooms[building.entryRoomId];
  if (entryRoom !== undefined) {
    for (const anchor of entryRoom.signAnchors) {
      const anchorText = pack.signs[anchor.textKey]?.trim();
      if (anchorText !== undefined && anchorText !== "") {
        return anchorText;
      }
    }
  }
  const parts = building.id.split("_").filter((part) => part !== "");
  if (parts.length === 0) return building.id;
  const joined = parts.join(" ");
  const first = joined.slice(0, 1).toUpperCase();
  return `${first}${joined.slice(1)}`;
}

function cefrRank(level: CefrLevel): number {
  return CEFR_LEVELS.indexOf(level);
}

/**
 * Resolves live Town place progress when `townPack` is available and matches
 * `courseLanguageCode`, or returns `null` to fall back to `course.places`.
 */
export function resolveTownPlaceProgress(params: {
  readonly townPack?: TownPack | undefined;
  readonly townEngine?: TownEngine | undefined;
  readonly progress: ProgressStore;
  readonly resolvedLevel: string;
  readonly courseLanguageCode: string;
}): TownPlaceProgress | null {
  const { townPack, townEngine, progress, resolvedLevel, courseLanguageCode } = params;
  if (townPack === undefined || !samePrimaryLanguageCode(courseLanguageCode, townPack.language.code)) {
    return null;
  }
  const active = activeTownMapBuildings(townPack.layout);
  if (active.length === 0) return null;

  const isA1Kid =
    resolvedLevel.trim().toUpperCase() === "A1" &&
    !a1Done(progress) &&
    active.some(
      (building) =>
        building.id === FAMILY_HOUSE_BUILDING_ID && building.lockedUntilLevel === "a1",
    );

  const hasAdultHome = active.some((building) => building.id === ADULT_HOME_BUILDING_ID);
  const firstActive = active[0];
  if (firstActive === undefined) return null;
  const startBuildingId = isA1Kid
    ? FAMILY_HOUSE_BUILDING_ID
    : hasAdultHome
      ? ADULT_HOME_BUILDING_ID
      : firstActive.id;

  const tierFor = (building: TownBuilding): number => {
    if (building.id === startBuildingId) return 0;
    if (isA1Kid && building.id === ADULT_HOME_BUILDING_ID) return 2;
    if (building.lockedUntilLevel === "a1") return 1;
    return cefrRank(building.lockedUntilLevel) + 2;
  };

  const ordered = active
    .map((building, index) => ({ index, building }))
    .sort((left, right) => {
      const tierCmp = tierFor(left.building) - tierFor(right.building);
      if (tierCmp !== 0) return tierCmp;
      return left.index - right.index;
    })
    .map((pair) => pair.building);

  const findById = (id: string): TownBuilding | undefined =>
    ordered.find((building) => building.id === id);

  const engineBuilding =
    townEngine !== undefined ? findById(townEngine.state.currentBuildingId) : undefined;
  const currentBuilding = engineBuilding ?? findById(startBuildingId) ?? ordered[0];
  if (currentBuilding === undefined) return null;

  const currentIndex = ordered.indexOf(currentBuilding);
  const placeNumber = currentIndex + 1;

  const activeIds = new Set(ordered.map((building) => building.id));
  const unlockedIds = new Set<string>([currentBuilding.id]);
  if (townEngine !== undefined) {
    for (const id of townEngine.state.unlockedBuildingIds) {
      if (activeIds.has(id)) unlockedIds.add(id);
    }
  }

  const placeDashes: DashState[] = ordered.map((building, index) => {
    if (index === currentIndex) return "current";
    if (unlockedIds.has(building.id)) return "done";
    return "notYet";
  });

  const openCount = unlockedIds.size;
  const lockedCount = ordered.length - openCount;
  const label = townBuildingDisplayName(currentBuilding, townPack);

  return {
    currentPlace: {
      id: currentBuilding.id,
      n: placeNumber,
      name: label,
      en: label,
      fork: null,
      stories: [],
      pictureStories: [],
      routines: [],
      scenes: [],
    },
    placeTotal: ordered.length,
    placeDashes,
    placeDashesSemanticLabel: meTownPlaceDashesLabel({
      open: openCount,
      currentNumber: placeNumber,
      total: ordered.length,
      locked: lockedCount,
    }),
  };
}
