// coqui_progress/lib/src/palabras_word_records.dart: the pure word-key merge and alias
// folding rules over a plain JSON words map. The input map and records are never
// mutated, and fields these rules do not know are kept.
import { dartToLowerCase } from './dart-lowercase';
import { isRecord, own } from './json';
import { jsToNumber, jsTruthy } from './js-values';
import { SKILLS, type Skill } from './progress-records';
import { dartTrim } from './text';
import { wordProgressKey } from './word-progress-key';

type StoredRecord = Readonly<Record<string, unknown>>;

export interface WordKeyResult {
  readonly changed: boolean;
  readonly words: Record<string, unknown>;
}

// palabras_word_records.dart: newSkill keys and presunta (_scheduleFields)
const SCHEDULE_FIELDS: ReadonlySet<string> = new Set([
  'etapa',
  'paso',
  'seguidas',
  'fallos',
  'gap',
  'due',
  'aciertos',
  'ultima',
  'aparcada',
  'marca',
  'n',
  'bien',
  'presunta',
]);

// palabras_word_records.dart: _finiteNumber
function finiteNumber(value: unknown): number {
  const number = jsToNumber(value);
  // Adding zero turns -0 into 0, as Dart's jsNumberOut does.
  return Number.isFinite(number) ? number + 0 : 0;
}

function field(record: StoredRecord | null, key: string): unknown {
  return record === null ? undefined : own(record, key);
}

// palabras_word_records.dart: _skillMap
function skillMap(record: StoredRecord, skill: Skill): StoredRecord | null {
  const value = own(record, skill);
  return isRecord(value) ? value : null;
}

// palabras_word_records.dart: _preferSource
function preferSource(source: StoredRecord, destination: StoredRecord | null): boolean {
  if (destination === null) return true;
  for (const key of ['etapa', 'bien', 'ultima']) {
    const from = finiteNumber(own(source, key));
    const into = finiteNumber(own(destination, key));
    if (from !== into) return from > into;
  }
  return false;
}

// palabras_word_records.dart: isAddedOnlyRecord
function isAddedOnlyRecord(record: StoredRecord): boolean {
  return (
    jsTruthy(own(record, 'agregada')) &&
    // A missing count is NaN, not zero.
    jsToNumber(own(record, 'oida')) === 0 &&
    !jsTruthy(own(record, 'met')) &&
    !jsTruthy(field(skillMap(record, 'ear'), 'presunta'))
  );
}

// palabras_word_records.dart: _hasSkillProgress
function hasSkillProgress(skill: StoredRecord | null): boolean {
  return (
    skill !== null &&
    (finiteNumber(own(skill, 'etapa')) > 0 ||
      finiteNumber(own(skill, 'n')) > 0 ||
      finiteNumber(own(skill, 'bien')) > 0 ||
      finiteNumber(own(skill, 'ultima')) !== 0 ||
      jsTruthy(own(skill, 'due')) ||
      jsTruthy(own(skill, 'presunta')))
  );
}

// palabras_word_records.dart: _isSyntheticEar
function isSyntheticEar(record: StoredRecord): boolean {
  const ear = skillMap(record, 'ear');
  return (
    ear !== null &&
    finiteNumber(own(record, 'oida')) === 0 &&
    !jsTruthy(own(ear, 'presunta')) &&
    finiteNumber(own(ear, 'n')) === 0 &&
    finiteNumber(own(ear, 'bien')) === 0 &&
    finiteNumber(own(ear, 'ultima')) === 0 &&
    (isAddedOnlyRecord(record) || jsTruthy(own(record, 'earAgregada')))
  );
}

// palabras_word_records.dart: _hasEarnedEar
function hasEarnedEar(record: StoredRecord): boolean {
  return (
    finiteNumber(own(record, 'oida')) !== 0 ||
    (!isSyntheticEar(record) && hasSkillProgress(skillMap(record, 'ear')))
  );
}

// palabras_word_records.dart: _isAddedOnlyForMerge
function isAddedOnlyForMerge(record: StoredRecord): boolean {
  return (
    isAddedOnlyRecord(record) &&
    !hasEarnedEar(record) &&
    !hasSkillProgress(skillMap(record, 'mouth')) &&
    !hasSkillProgress(skillMap(record, 'read'))
  );
}

// palabras_word_records.dart: _mergeAddedWordMarkers
function mergeAddedWordMarkers(
  merged: Map<string, unknown>,
  records: readonly StoredRecord[],
  earOwner: StoredRecord,
): void {
  // Removing an added word may delete the whole record or reset its ear. Keep the
  // whole-record marker only if neither side has independent work.
  const addedOnly = records.every(isAddedOnlyForMerge);
  if (!addedOnly) merged.delete('agregada');

  merged.delete('earAgregada');
  if (
    isSyntheticEar(earOwner) &&
    !records.some((record) => record !== earOwner && hasEarnedEar(record))
  ) {
    const marker = own(earOwner, 'earAgregada');
    if (jsTruthy(marker)) merged.set('earAgregada', marker);
    // The word must stay, but its add-only ear can still be cleaned up.
    else if (!addedOnly) merged.set('earAgregada', 1);
  }
}

// palabras_word_records.dart: _mergeWordFields
function mergeWordFields(
  merged: Map<string, unknown>,
  destination: StoredRecord,
  into: string,
): void {
  const sourceFirst = finiteNumber(merged.get('primera'));
  const destinationFirst = finiteNumber(own(destination, 'primera'));
  const first =
    sourceFirst === 0 || destinationFirst === 0
      ? sourceFirst + destinationFirst
      : Math.min(sourceFirst, destinationFirst);
  const sourceMet = jsTruthy(merged.get('met'));
  const destinationMet = jsTruthy(own(destination, 'met'));
  const met = sourceMet || destinationMet;
  const recheck =
    met &&
    (!sourceMet || jsTruthy(merged.get('recheck'))) &&
    (!destinationMet || jsTruthy(own(destination, 'recheck')));
  const heard = finiteNumber(merged.get('oida')) + finiteNumber(own(destination, 'oida'));
  for (const [key, value] of Object.entries(destination)) merged.set(key, value);
  merged.set('w', into);
  merged.set('primera', first);
  merged.set('oida', heard);
  if (met) merged.set('met', true);
  else merged.delete('met');
  if (recheck) merged.set('recheck', true);
  else merged.delete('recheck');
}

// palabras_word_records.dart: _mergeWordRecords
function mergeWordRecords(
  source: StoredRecord,
  destination: StoredRecord,
  into: string,
): StoredRecord {
  const merged = new Map(Object.entries(source));
  mergeWordFields(merged, destination, into);
  let earOwner = destination;
  for (const skill of SKILLS) {
    const sourceSkill = skillMap(source, skill);
    const destinationSkill = skillMap(destination, skill);
    if (sourceSkill !== null && preferSource(sourceSkill, destinationSkill)) {
      merged.set(skill, sourceSkill);
      if (skill === 'ear') earOwner = source;
    } else if (destinationSkill !== null) {
      merged.set(skill, destinationSkill);
    } else {
      merged.delete(skill);
    }
  }
  mergeAddedWordMarkers(merged, [source, destination], earOwner);
  return Object.fromEntries(merged);
}

interface ScheduleOwner {
  readonly owner: StoredRecord;
  readonly schedule: StoredRecord;
}

// palabras_word_records.dart: _preferAliasSchedule
function preferAliasSchedule(
  candidate: StoredRecord,
  candidateOwner: StoredRecord,
  selected: StoredRecord,
  selectedOwner: StoredRecord,
  skill: Skill,
): boolean {
  if (skill === 'ear') {
    if (isSyntheticEar(candidateOwner) && hasEarnedEar(selectedOwner)) return false;
    if (isSyntheticEar(selectedOwner) && hasEarnedEar(candidateOwner)) return true;
  }
  const candidateReview = finiteNumber(own(candidate, 'ultima'));
  const selectedReview = finiteNumber(own(selected, 'ultima'));
  if (candidateReview !== selectedReview) return candidateReview > selectedReview;
  return preferSource(candidate, selected);
}

function historyOrder(value: unknown): number {
  const number = jsToNumber(value);
  return Number.isFinite(number) ? number : Number.NEGATIVE_INFINITY;
}

// Dart's num.compareTo, which puts -0.0 before 0.0.
function compareHistory(left: unknown, right: unknown): number {
  const from = historyOrder(left);
  const to = historyOrder(right);
  if (from < to) return -1;
  if (from > to) return 1;
  return Number(Object.is(to, -0)) - Number(Object.is(from, -0));
}

// palabras_word_records.dart: _mergeAliasSkill
// Case aliases contribute lifetime counters and chronological successes to the latest
// earned schedule. The id merge keeps one whole skill under its stage-first rule.
function mergeAliasSkill(
  records: readonly StoredRecord[],
  canonical: StoredRecord | null,
  skill: Skill,
): ScheduleOwner | null {
  const canonicalSkill = canonical === null ? null : skillMap(canonical, skill);
  let best: ScheduleOwner | null =
    canonical === null || canonicalSkill === null
      ? null
      : { owner: canonical, schedule: canonicalSkill };
  const fields = new Map<string, unknown>();
  let attempts = 0;
  let correct = 0;
  let history: unknown[] | null = null;
  for (const record of records) {
    const candidate = skillMap(record, skill);
    if (candidate === null) continue;
    if (
      best === null ||
      preferAliasSchedule(candidate, record, best.schedule, best.owner, skill)
    ) {
      best = { owner: record, schedule: candidate };
    }
    for (const [key, value] of Object.entries(candidate)) fields.set(key, value);
    attempts += finiteNumber(own(candidate, 'n'));
    correct += finiteNumber(own(candidate, 'bien'));
    const successes = own(candidate, 'aciertos');
    if (Array.isArray(successes)) {
      history ??= [];
      // One at a time: spreading a long history into one call overflows the stack.
      for (const success of successes as readonly unknown[]) history.push(success);
    }
  }
  if (best === null) return null;
  const schedule = new Map<string, unknown>();
  for (const [key, value] of fields) {
    if (!SCHEDULE_FIELDS.has(key)) schedule.set(key, value);
  }
  for (const [key, value] of Object.entries(best.schedule)) schedule.set(key, value);
  if (fields.has('n')) schedule.set('n', attempts);
  if (fields.has('bien')) schedule.set('bien', correct);
  if (history !== null) schedule.set('aciertos', history.sort(compareHistory));
  return { owner: best.owner, schedule: Object.fromEntries(schedule) };
}

// palabras_word_records.dart: _mergeCaseAliases
function mergeCaseAliases(
  records: readonly StoredRecord[],
  canonical: StoredRecord | null,
  key: string,
): StoredRecord {
  const [first = {}, ...rest] = records;
  const merged = new Map(Object.entries(first));
  for (const record of rest) mergeWordFields(merged, record, key);
  let earOwner: StoredRecord = first;
  for (const skill of SKILLS) {
    const result = mergeAliasSkill(records, canonical, skill);
    if (result === null) {
      merged.delete(skill);
    } else {
      merged.set(skill, result.schedule);
      if (skill === 'ear') earOwner = result.owner;
    }
  }
  mergeAddedWordMarkers(merged, records, earOwner);
  return Object.fromEntries(merged);
}

// palabras_word_records.dart: mergeWordKey
/**
 * Moves the record saved under `from` onto `into`. Unchanged when there is no record
 * under `from` or both names are equal; both names are used exactly as given.
 */
export function mergeWordKeyRecords(
  words: StoredRecord,
  from: string,
  into: string,
): WordKeyResult {
  const records = new Map(Object.entries(words));
  const source = records.get(from);
  if (from === into || !isRecord(source)) {
    return { changed: false, words: Object.fromEntries(records) };
  }
  const destination = records.get(into);
  records.set(
    into,
    isRecord(destination)
      ? mergeWordRecords(source, destination, into)
      : Object.fromEntries([...Object.entries(source), ['w', into]]),
  );
  records.delete(from);
  return { changed: true, words: Object.fromEntries(records) };
}

export interface FoldOptions {
  /** Also fold keys that differ from their saved name only by case (on load). */
  readonly includeCaseDuplicates?: boolean;
}

// palabras_word_records.dart: foldWordAliases
/** Folds added spellings and, when asked, keys that differ only by case. */
export function foldWordAliasRecords(
  words: StoredRecord,
  addedKeys: ReadonlySet<string>,
  options: FoldOptions = {},
): WordKeyResult {
  const includeCaseDuplicates = options.includeCaseDuplicates ?? false;
  const records = new Map(Object.entries(words));
  const groups = new Map<string, Map<string, StoredRecord>>();
  for (const [spelled, value] of records) {
    const key = wordProgressKey(spelled);
    if (key === '' || !isRecord(value)) continue;
    const saved = own(value, 'w');
    if (typeof saved !== 'string' || dartTrim(saved) === '') continue;
    if (!addedKeys.has(key) && (!includeCaseDuplicates || dartToLowerCase(spelled) !== key)) {
      continue;
    }
    const group = groups.get(key) ?? new Map<string, StoredRecord>();
    groups.set(key, group.set(spelled, value));
  }

  let changed = false;
  for (const [key, aliases] of groups) {
    const canonical = aliases.get(key) ?? null;
    aliases.delete(key);
    // A malformed destination must stay exactly where it was saved.
    if (canonical === null && records.has(key)) continue;
    // The canonical record goes last in the merge order.
    if (canonical !== null) aliases.set(key, canonical);
    const entries = [...aliases.values()];
    const [only] = entries;
    if (only === undefined) continue;
    if (entries.length === 1) {
      if (field(canonical, 'w') === key || !addedKeys.has(key)) continue;
      records.set(key, Object.fromEntries([...Object.entries(only), ['w', key]]));
    } else {
      records.set(key, mergeCaseAliases(entries, canonical, key));
    }
    for (const alias of aliases.keys()) {
      if (alias !== key) records.delete(alias);
    }
    changed = true;
  }
  return { changed, words: Object.fromEntries(records) };
}
