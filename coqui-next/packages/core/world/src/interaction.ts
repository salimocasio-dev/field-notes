import {
  addedWordKey, findAddedWord, normalizeForLanguage, recordedClipIds,
  supportsTownProgress, topGuess, townItemProgressKey,
  type ProgressStore, type Rng, type SpeechResult, type TownDialogueRule, type TownItem,
  type TownPack, type TownPromptOption, type TownSpeechOutcomeKind,
} from '@coqui/contracts';
import { strings, compareCodeUnits } from './data';
import { shuffle } from './daily';
import { CONTEXT_SLOTS, IMPLICIT_ITEM_FORMS, PLACEHOLDER_PATTERN } from './slots';

export const WRONG_ITEM_CONFIRM_OPTION_ID = 'confirm_wrong';
export const WRONG_ITEM_RETRY_OPTION_ID = 'retry';
export const MIN_LISTENING_CHOICES = 3;
export const MAX_LISTENING_CHOICES = 4;
export const MIN_QUIET_BUBBLE_CHOICES = 2;
export const MAX_QUIET_BUBBLE_CHOICES = 3;
export const DEFAULT_MIN_SPEECH_CONFIDENCE = 0.5;

export interface TownInteractionOptions {
  readonly minSpeechConfidence?: number;
  readonly defaultListeningChoiceCount?: number;
  readonly unrecognizedSignKey?: string;
  readonly wrongItemSignKey?: string;
  readonly retryOptionSignKey?: string;
  readonly confirmWrongOptionSignKey?: string;
  readonly quietReplyOptionsBySpeaker?: Readonly<Record<string, readonly TownPromptOption[]>>;
}

export class TownInteractionConfig {
  readonly values: Required<TownInteractionOptions>;

  constructor(options: TownInteractionOptions = {}) {
    this.values = Object.freeze({
      minSpeechConfidence: DEFAULT_MIN_SPEECH_CONFIDENCE, unrecognizedSignKey: 'prompt_unrecognized',
      wrongItemSignKey: 'prompt_wrong_item', retryOptionSignKey: 'option_retry',
      confirmWrongOptionSignKey: 'option_confirm_wrong', quietReplyOptionsBySpeaker: {},
      ...options, defaultListeningChoiceCount: listenCount(options.defaultListeningChoiceCount ?? 4),
    });
  }
}

const listenCount = (count: number): number =>
  Math.min(MAX_LISTENING_CHOICES, Math.max(MIN_LISTENING_CHOICES, count));

export function displayLabelForItem(pack: TownPack, id: string): string {
  const item = pack.items[id];
  return item?.forms['singular'] ?? item?.lemma ?? id;
}

export function playableClip(pack: TownPack, clipId: string | null | undefined): string | null {
  if (clipId == null || clipId.trim() === '') return null;
  const recorded = recordedClipIds(pack);
  return recorded === null || recorded.has(clipId) ? clipId : null;
}

export function clipIdForItem(pack: TownPack, id: string): string | null {
  const forms = pack.items[id]?.forms;
  return playableClip(pack, forms?.['clipId'] ?? forms?.['audio']);
}

export function canonicalItemId(pack: TownPack, raw: string): string {
  const id = raw.trim();
  if (id === '' || Object.hasOwn(pack.items, id)) return id;
  const items = Object.values(pack.items);
  const exact = items.find((item) => item.lemma === id);
  if (exact !== undefined) return exact.id;
  const normalized = normalizeForLanguage(pack.language, id).trim();
  if (!normalized) return id;
  return items.find((item) => normalizeForLanguage(pack.language, item.lemma).trim() === normalized ||
    normalizeForLanguage(pack.language, item.id).trim() === normalized)?.id ?? id;
}

export function dialogueDueWordKey(pack: TownPack, id: string, progress?: ProgressStore): string {
  const direct = pack.items[id];
  if (direct !== undefined) return townItemProgressKey(direct);
  const saved = progress === undefined ? null : findAddedWord(progress, id);
  if (saved !== null) return addedWordKey(saved.word);
  const itemId = canonicalItemId(pack, id);
  const item = pack.items[itemId];
  return item === undefined ? itemId : townItemProgressKey(item);
}

export function collectDueKeys(progress: ProgressStore, atMs: number): ReadonlySet<string> {
  return new Set([
    ...progress.due('ear', atMs), ...progress.due('mouth', atMs),
    ...(supportsTownProgress(progress) ? progress.due('read', atMs) : []),
  ]);
}

export class TownDueWordGuardError extends Error {
  constructor(readonly dueWordIds: readonly string[], context?: string) {
    super(`Graded interaction may hold at most 1 due word${context === undefined ? '' : ` (${context})`}${
      dueWordIds.length === 0 ? '' : `: ${dueWordIds.join(', ')}`
    }`);
    this.name = 'TownDueWordGuardError';
  }
}

export function assertMaxOneDueWord(ids: Iterable<string>, context?: string): void {
  const words = [...new Set([...ids].map((id) => id.trim()).filter(Boolean))].sort();
  if (words.length > 1) throw new TownDueWordGuardError(words, context);
}

function ruleViolation(rule: TownDialogueRule): readonly string[] | null {
  const declared = rule.dueWordSlot?.trim();
  const split = /[,;|\s]+/;
  if (declared && split.test(declared)) return declared.split(split).filter(Boolean);
  const max = rule.criteria['maxDueWords'];
  const count = rule.criteria['dueWordCount'];
  if ((typeof max === 'number' && max > 1) || (typeof count === 'number' && count > 1)) return [];
  const rawSlots = rule.criteria['dueWordSlots'];
  const slots = new Set((typeof rawSlots === 'string' ? rawSlots.split(split) : strings(rawSlots))
    .map((slot) => slot.trim()).filter(Boolean));
  if (declared) slots.add(declared);
  for (const match of rule.template.matchAll(PLACEHOLDER_PATTERN)) {
    const root = match[1];
    if (root === undefined || root === 'verb' || root === 'agree' || CONTEXT_SLOTS.has(root)) continue;
    if (match[2] === undefined && IMPLICIT_ITEM_FORMS.has(root)) continue;
    slots.add(root);
  }
  return slots.size > 1 ? [...slots].sort() : null;
}

export const ruleViolatesMaxOneDueWord = (rule: TownDialogueRule): boolean => ruleViolation(rule) !== null;
export function assertRuleMaxOneDueWord(rule: TownDialogueRule): void {
  const violation = ruleViolation(rule);
  if (violation !== null) throw new TownDueWordGuardError(violation, rule.id);
}

export interface GradedLineInput {
  readonly targetWordId?: string;
  readonly lineWordIds?: Iterable<string>;
  readonly dueWordIds?: Iterable<string>;
  readonly rule?: TownDialogueRule | null;
}

export function assertGradedLineMaxOneDueWord(
  pack: TownPack, progress: ProgressStore, atMs: number, input: GradedLineInput,
): void {
  if (input.rule != null) assertRuleMaxOneDueWord(input.rule);
  const canonicalKeys = (words: Iterable<string>): string[] => [...words]
    .filter((id) => id.trim() !== '').map((id) => dialogueDueWordKey(pack, id, progress));
  const ids = canonicalKeys([...(input.dueWordIds ?? []), input.targetWordId ?? '']);
  const line = canonicalKeys(input.lineWordIds ?? []);
  if (line.length > 0) {
    const due = collectDueKeys(progress, atMs);
    ids.push(...line.filter((id) => due.has(id)));
  }
  assertMaxOneDueWord(ids, input.rule?.id ?? input.targetWordId);
}

interface ListeningOptions {
  readonly targetWordId: string;
  readonly currentRoomId?: string | null;
  readonly explicitOptionItemIds?: readonly string[] | undefined;
  readonly desiredCount?: number;
  readonly isItemAllowed?: ((item: TownItem) => boolean) | undefined;
}

export function buildListeningOptions(pack: TownPack, rng: Rng, options: ListeningOptions): readonly TownPromptOption[] {
  const { targetWordId, currentRoomId, explicitOptionItemIds, desiredCount = 4, isItemAllowed } = options;
  let chosen: string[];
  if (explicitOptionItemIds !== undefined) {
    chosen = [...new Set(explicitOptionItemIds)];
    if (chosen.length < MIN_LISTENING_CHOICES || chosen.length > MAX_LISTENING_CHOICES || !chosen.includes(targetWordId)) {
      throw new RangeError(`Listening prompts require 3–4 distinct options including target "${targetWordId}".`);
    }
  } else {
    const room = currentRoomId == null ? undefined : pack.rooms[currentRoomId];
    const roomIds = new Set(room?.touchAreas.flatMap(({ itemId }) =>
      itemId !== null && itemId !== targetWordId && Object.hasOwn(pack.items, itemId) ? [itemId] : [],
    ));
    const target = pack.items[targetWordId];
    const buckets = Array.from({ length: 8 }, (): string[] => []);
    const add = (id: string, item: TownItem, inRoom: boolean): void => {
      const allowed = isItemAllowed?.(item) ?? true;
      const related = target !== undefined && ((target.area !== null && target.area === item.area) ||
        [...item.tags].some((tag) => target.tags.has(tag)));
      const bucket = (allowed ? 0 : 4) + (inRoom ? 0 : 2) + (related ? 0 : 1);
      buckets[bucket]?.push(id);
    };
    for (const id of roomIds) {
      const item = pack.items[id];
      if (item !== undefined) add(id, item, true);
    }
    const needed = listenCount(desiredCount) - 1;
    if ((buckets[0]?.length ?? 0) + (buckets[1]?.length ?? 0) < needed) {
      for (const [id, item] of Object.entries(pack.items)) {
        if (id !== targetWordId && !roomIds.has(id)) add(id, item, false);
      }
    }
    const distractors: string[] = [];
    for (const bucket of buckets) {
      if (distractors.length >= needed) break;
      bucket.sort();
      shuffle(bucket, rng);
      distractors.push(...bucket.slice(0, needed - distractors.length));
    }
    chosen = [...distractors, targetWordId].sort();
    shuffle(chosen, rng);
  }
  return chosen.map((id) => ({ id, label: displayLabelForItem(pack, id), clipId: clipIdForItem(pack, id), itemId: id }));
}

const SURFACE_FORMS = new Set(['singular', 'plural', 'dual', 'sg', 'pl', 'elided', 'partitive', 'spoken', 'inflected']);

export function normalizeTownSpeech(pack: TownPack, raw: string): string {
  const base = normalizeForLanguage(pack.language, raw).trim();
  if (!base) return '';
  const digits = new Map<string, string>();
  for (const [key, word] of Object.entries(pack.digitWords)) {
    const normalized = normalizeForLanguage(pack.language, word).trim();
    if (key.trim() && normalized) digits.set(key.trim(), normalized);
  }
  for (const [key, forms] of Object.entries(pack.countWords)) {
    const normalized = normalizeForLanguage(pack.language, forms['default'] ?? null).trim();
    if (!digits.has(key) && normalized) digits.set(key, normalized);
  }
  return ` ${base.split(/\s+/).map((token) => digits.get(token) ?? token).join(' ')} `;
}

export function normalizedFormsForItem(pack: TownPack, item: TownItem): readonly string[] {
  const forms = [item.lemma, ...item.synonyms,
    ...Object.entries(item.forms).flatMap(([key, value]) => SURFACE_FORMS.has(key) ? [value] : [])];
  return [...new Set(forms.map((form) => normalizeTownSpeech(pack, form)).filter(Boolean))];
}

export interface SpeechMatchInput {
  readonly result: SpeechResult;
  readonly targetWordId: string;
  readonly sceneItemIds: Iterable<string>;
  readonly progress?: ProgressStore;
  readonly acceptedPhrases?: Iterable<string>;
  readonly minConfidence?: number;
}

export interface TownSpeechMatchResult {
  readonly kind: TownSpeechOutcomeKind;
  readonly matchedItemId: string | null;
  readonly spokenText: string | null;
  readonly normalizedSpokenText: string | null;
}

// town_speech_matcher.dart: top-1 only, longest token-bounded form wins.
export function matchTopOneSpeech(pack: TownPack, input: SpeechMatchInput): TownSpeechMatchResult {
  const { result, targetWordId, sceneItemIds, progress, acceptedPhrases = [],
    minConfidence = DEFAULT_MIN_SPEECH_CONFIDENCE } = input;
  const spokenText = topGuess(result);
  const unrecognized = { kind: 'unrecognized', matchedItemId: null, spokenText, normalizedSpokenText: null } as const;
  if (result.error?.trim() || spokenText === null ||
      (result.confidence !== null && (!Number.isFinite(result.confidence) || result.confidence < minConfidence))) {
    return unrecognized;
  }
  const normalized = normalizeTownSpeech(pack, spokenText);
  if (!normalized) return unrecognized;
  const normalizedSpokenText = normalized.trim();
  const target = pack.items[targetWordId];
  const saved = progress === undefined ? null : findAddedWord(progress, targetWordId);
  const forms = target === undefined ? [normalizeTownSpeech(pack, saved?.word ?? targetWordId)]
    : normalizedFormsForItem(pack, target);
  const targetForms = new Set([...forms, ...[...acceptedPhrases].map((phrase) => normalizeTownSpeech(pack, phrase))]);
  const candidates: { form: string; itemId: string; isTarget: boolean; count: number }[] = [];
  const append = (candidateForms: Iterable<string>, itemId: string, isTarget: boolean): void => {
    for (const form of candidateForms) {
      if (form) candidates.push({ form, itemId, isTarget, count: form.trim().split(/\s+/).length });
    }
  };
  append(targetForms, targetWordId, true);
  for (const id of new Set(sceneItemIds)) {
    const item = pack.items[id];
    if (id !== targetWordId && item !== undefined) append(normalizedFormsForItem(pack, item), id, false);
  }
  candidates.sort((left, right) => right.count - left.count || right.form.length - left.form.length ||
    Number(right.isTarget) - Number(left.isTarget) || compareCodeUnits(left.itemId, right.itemId));
  const match = candidates.find(({ form }) => normalized.includes(form));
  if (match === undefined) return { ...unrecognized, normalizedSpokenText };
  return {
    kind: match.isTarget ? 'accepted' : 'wrongValidItem', matchedItemId: match.itemId, spokenText, normalizedSpokenText,
  };
}
