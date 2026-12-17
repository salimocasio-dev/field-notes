import {
  courseLanguage, isUntouchedSkill, supportsSkillPlacement, supportsTownProgress, townItemProgressKey, wordProgressKey,
  type CourseCatalog, type Language, type ProgressStore, type Rng, type SkillPlacementProgressStore, type TownPack, type TownProgressStore, type WordRecord,
} from '@coqui/contracts';
import type { CheckLevel, CheckSkill, SkillCheckResult } from '@coqui/progress';
import { fields, levelRank, string } from './models.ts';

interface PlacementProgress extends ProgressStore, TownProgressStore, SkillPlacementProgressStore {
  readonly language: Language;
  readonly words: Iterable<WordRecord>;
}
function supportsPlacement(store: ProgressStore): store is PlacementProgress {
  return 'language' in store && 'words' in store && supportsTownProgress(store) && supportsSkillPlacement(store);
}

const placementSkills = [['listening', 'ear'], ['reading', 'read'], ['speaking', 'mouth']] as const;

function eligibleKeys(course: CourseCatalog, town: TownPack | undefined, level: CheckLevel): Set<string> {
  const keys = new Set<string>();
  const levelled = new Set<string>();
  if (town !== undefined && town.language.code === courseLanguage(course).code) {
    for (const item of Object.values(town.items)) {
      const key = townItemProgressKey(item);
      if (key === '') continue;
      levelled.add(key);
      if (levelRank(item.level) <= levelRank(level)) keys.add(key);
    }
  }
  const repaso = 'repaso' in course ? fields(course.repaso)['palabras'] : undefined;
  const reviewWords = Array.isArray(repaso) ? repaso.map((row: unknown) => string(fields(row)['w'])) : [];
  for (const word of [...reviewWords, ...course.pairs.map(({ word }) => word), ...course.levelItems.map(({ word }) => word)]) {
    const key = wordProgressKey(word);
    if (key !== '' && !levelled.has(key)) keys.add(key);
  }
  return keys;
}

/** Only cold records of the assessed skill are scheduled. No word is credited as practised. */
export function applyPlacement(
  store: ProgressStore, course: CourseCatalog, town: TownPack | undefined, rng: Rng,
  results: ReadonlyMap<CheckSkill, SkillCheckResult>,
): number {
  if (results.size !== 4 || !supportsPlacement(store) || store.language.code !== courseLanguage(course).code) return 0;
  let placed = 0;
  for (const [checkSkill, skill] of placementSkills) {
    const level = results.get(checkSkill)?.level;
    if (level === undefined || level === 'belowA1') continue;
    const keys = eligibleKeys(course, town, level);
    for (const record of store.words) {
      const key = wordProgressKey(record.w);
      const track = record[skill];
      if (record.w !== key || (track !== null && !isUntouchedSkill(track))) keys.delete(key);
    }
    // The Flutter listening path excludes session rechecks before scheduling.
    if (skill === 'ear') {
      const rawWords = fields(store.raw['palabras']);
      for (const key of keys) {
        const existing = rawWords[key];
        const ear = fields(existing)['ear'];
        // The listening scheduler assumes an ear object on a previously saved word.
        if (store.needsSessionRecheck(key) ||
            (existing !== undefined && (typeof ear !== 'object' || ear === null || Array.isArray(ear)))) keys.delete(key);
      }
    }
    if (keys.size === 0) continue;
    const options = { rng, minDays: 14, maxDays: 60 };
    if (skill === 'ear') {
      store.presumeSpread([...keys], [], [], options);
      placed += keys.size;
    } else {
      placed += store.presumeSkillSpread(skill, [...keys], options).length;
    }
  }
  return placed;
}
