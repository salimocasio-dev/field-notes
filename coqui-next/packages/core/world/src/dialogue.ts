import {
  townItemProgressKey,
  type CefrLevel, type NeedArea, type ProgressStore, type Rng, type TownDialogueRule,
  type TownItem, type TownPack, type TownPromptKind, type TownTimeBlock,
} from '@coqui/contracts';
import { isRecord, strings } from './data';
import { rngIndex } from './daily';
import { dialogueDueWordKey, ruleViolatesMaxOneDueWord } from './interaction';
import {
  agreementTagForCount, IMPLICIT_ITEM_FORMS, PLACEHOLDER_PATTERN, renderDialogueTemplate, type SlotContext,
} from './slots';
import { byId } from './unlocks';

export interface DialogueContext {
  readonly event?: string | null;
  readonly speaker?: string | null | undefined;
  readonly place?: string | null;
  readonly room?: string | null;
  readonly timeBlock?: TownTimeBlock | null;
  readonly activeNeed?: NeedArea | null;
  readonly recentEvent?: string | null;
  readonly level?: CefrLevel | null;
  readonly worldFlags?: Readonly<Record<string, unknown>>;
  readonly itemTags?: ReadonlySet<string>;
  readonly item?: TownItem | null | undefined;
  readonly promptKind?: TownPromptKind | null | undefined;
  readonly count?: number | null;
  readonly dueWordIds?: ReadonlySet<string>;
  readonly dueProgressKeys?: ReadonlySet<string>;
  readonly graded?: boolean;
}

interface SelectionOptions {
  readonly rng?: Rng;
  readonly applyCooldown?: boolean;
  readonly cooldownsOverride?: Readonly<Record<string, number>>;
}

interface ScoredRule {
  readonly rule: TownDialogueRule;
  readonly specificity: number;
}

export interface DialogueSelection extends ScoredRule {
  readonly renderedText: string;
}

const METADATA = new Set(['maxDueWords', 'dueWordCount', 'dueWordSlots', 'graded', 'wordIds', 'lineWordIds']);

export function matchesCriterion(expected: unknown, actual: string | null | undefined): boolean {
  return actual != null && (expected === actual || (Array.isArray(expected) && expected.includes(actual)));
}

function matchesFlagValue(expected: unknown, actual: unknown): boolean {
  if (expected == null) return actual == null;
  if (actual == null) return false;
  if (Array.isArray(expected)) return expected.some((entry: unknown) => matchesFlagValue(entry, actual));
  return expected === actual;
}

function matchesCount(expected: unknown, actual: number | null | undefined): boolean {
  if (actual == null) return false;
  if (typeof expected === 'number') return expected === actual;
  if (typeof expected === 'string') {
    const text = expected.trim();
    return /^[+-]?(?:\d+|0x[\da-f]+)$/i.test(text) && Number(text) === actual;
  }
  return Array.isArray(expected) && expected.some((entry: unknown) => matchesCount(entry, actual));
}

function matchesRange(expected: unknown, actual: number | null | undefined): boolean {
  if (actual == null) return false;
  if (typeof expected === 'string') {
    const range = /^\s*(-?\d+)\s*-\s*(-?\d+)\s*$/.exec(expected);
    return range !== null && actual >= Number(range[1]) && actual <= Number(range[2]);
  }
  if (Array.isArray(expected)) {
    const min: unknown = expected[0];
    const max: unknown = expected[1];
    return expected.length === 2 && typeof min === 'number' && typeof max === 'number' && actual >= min && actual <= max;
  }
  if (!isRecord(expected)) return false;
  const min = expected['min'];
  const max = expected['max'];
  return (min != null || max != null) && (min == null || (typeof min === 'number' && actual >= min)) &&
    (max == null || (typeof max === 'number' && actual <= max));
}

function scoreRule(rule: TownDialogueRule, context: DialogueContext): number | null {
  const { criteria } = rule;
  if (Object.hasOwn(criteria, 'event')) {
    if (!matchesCriterion(criteria['event'], context.event)) return null;
  } else if (context.event != null && context.event !== 'greet' && !Object.hasOwn(criteria, 'promptKind')) {
    return null;
  }

  const { item, count, worldFlags = {} } = context;
  const regular: Readonly<Record<string, string | null | undefined>> = {
    speaker: context.speaker, npc: context.speaker, place: context.place, building: context.place,
    room: context.room, timeBlock: context.timeBlock, activeNeed: context.activeNeed ?? item?.area,
    need: context.activeNeed ?? item?.area, recentEvent: context.recentEvent,
    level: context.level, promptKind: context.promptKind, itemId: item?.id, itemKind: item?.kind,
    itemLevel: item?.level, itemArea: item?.area, itemSituationId: item?.situationId, itemSpeakingTier: item?.speakingTier,
  };
  const hasTag = (tag: unknown): boolean => typeof tag === 'string' &&
    (context.itemTags?.has(tag) === true || item?.tags.has(tag) === true);

  let score = 0;
  for (const [key, value] of Object.entries(criteria)) {
    if (METADATA.has(key)) continue;
    let weight = 1;
    if (Object.hasOwn(regular, key)) {
      if (!matchesCriterion(value, regular[key])) return null;
    } else {
      switch (key) {
        case 'event': break;
        case 'count': if (!matchesCount(value, count)) return null; break;
        case 'countRange': if (!matchesRange(value, count)) return null; break;
        case 'agreement': {
          const supportsDual = ['dual', 'dualAcc', 'measureDual', 'measureDualAcc'].some(
            (form) => Boolean(item?.forms[form]?.trim()),
          );
          if (count == null || !matchesCriterion(value, agreementTagForCount(count, supportsDual))) return null;
          break;
        }
        case 'itemIds':
          if (item == null || !Array.isArray(value) || !value.includes(item.id)) return null;
          break;
        case 'itemTag':
          if (!hasTag(value)) return null;
          break;
        case 'itemTags':
          if (Array.isArray(value)) {
            if (!value.every(hasTag)) return null;
            weight = value.length;
          } else if (!hasTag(value)) return null;
          break;
        case 'requiredForms':
          if (item == null || !Array.isArray(value) || !value.every(
            (form: unknown) => typeof form === 'string' && Boolean(item.forms[form]?.trim()),
          )) return null;
          weight = value.length;
          break;
        case 'worldFlags':
          if (isRecord(value)) {
            const entries = Object.entries(value);
            if (!entries.every(([flag, expected]) =>
              Object.hasOwn(worldFlags, flag) && matchesFlagValue(expected, worldFlags[flag]))) return null;
            weight = entries.length;
          } else if (Array.isArray(value)) {
            if (!value.every((flag: unknown) => typeof flag === 'string' && worldFlags[flag] === true)) return null;
            weight = value.length;
          } else if (typeof value !== 'string' || worldFlags[value] !== true) return null;
          break;
        default:
          if (!Object.hasOwn(worldFlags, key) || !matchesFlagValue(value, worldFlags[key])) return null;
      }
    }
    score += weight;
  }
  return score;
}

function isGradedRule(rule: TownDialogueRule, context: DialogueContext): boolean {
  const gradedKind = (kind: unknown): boolean => kind === 'listening' || kind === 'speaking';
  const kind = rule.criteria['promptKind'];
  return context.graded === true || gradedKind(context.promptKind) || rule.dueWordSlot !== null ||
    rule.criteria['graded'] === true || rule.criteria['dueWordSlots'] != null ||
    (Array.isArray(kind) ? kind.some(gradedKind) : gradedKind(kind));
}

function hasItemSlot(rule: TownDialogueRule): boolean {
  return [...rule.template.matchAll(PLACEHOLDER_PATTERN)].some((match) => {
    const root = match[1];
    return root !== undefined && (root === 'item' || root === rule.dueWordSlot?.trim() ||
      (match[2] === undefined && IMPLICIT_ITEM_FORMS.has(root)));
  });
}

// town_dialogue_selector.dart
export class DialogueSelector {
  readonly #cooldowns = new Map<string, number>();
  readonly #violationCache = new WeakMap<TownDialogueRule, boolean>();
  readonly #progress: ProgressStore | undefined;

  constructor(readonly pack: TownPack, options: {
    readonly initialCooldowns?: Readonly<Record<string, number>>;
    readonly progress?: ProgressStore;
  } = {}) {
    this.#progress = options.progress;
    this.setCooldowns(options.initialCooldowns ?? {});
  }

  get cooldowns(): Readonly<Record<string, number>> {
    return Object.freeze(Object.fromEntries(this.#cooldowns));
  }

  remainingCooldown(id: string): number { return this.#cooldowns.get(id) ?? 0; }
  isOnCooldown(id: string): boolean { return this.remainingCooldown(id) > 0; }
  clearCooldowns(): void { this.#cooldowns.clear(); }

  setCooldowns(cooldowns: Readonly<Record<string, number>>): void {
    this.clearCooldowns();
    for (const [id, ticks] of Object.entries(cooldowns)) {
      if (ticks > 0) this.#cooldowns.set(id, ticks);
    }
  }

  tickCooldowns(ticks = 1): void {
    if (ticks <= 0) return;
    for (const [id, left] of this.#cooldowns) {
      if (left <= ticks) this.#cooldowns.delete(id);
      else this.#cooldowns.set(id, left - ticks);
    }
  }

  recordSelected(rule: TownDialogueRule): void {
    if (rule.cooldownTicks > 0) this.#cooldowns.set(rule.id, rule.cooldownTicks);
  }

  select(context: DialogueContext, options: SelectionOptions = {}): TownDialogueRule | null {
    return this.pick(context, options)?.rule ?? null;
  }

  selectAndRender(
    context: DialogueContext, options: SelectionOptions & SlotContext = {},
  ): DialogueSelection | null {
    const chosen = this.pick(context, options);
    if (chosen === null) return null;
    return {
      ...chosen,
      renderedText: renderDialogueTemplate(this.pack, chosen.rule.template, {
        ...options, item: context.item, dueWordSlot: chosen.rule.dueWordSlot,
        count: context.count, speakerId: context.speaker, buildingId: context.place,
        roomId: context.room, timeBlock: context.timeBlock,
      }),
    };
  }

  private pick(context: DialogueContext, options: SelectionOptions): ScoredRule | null {
    const { rng, applyCooldown = true, cooldownsOverride } = options;
    let specificity = -1;
    let tied: TownDialogueRule[] = [];
    let due: ReadonlySet<string> | undefined;
    const progressKey = (id: string): string => dialogueDueWordKey(this.pack, id, this.#progress);
    for (const rule of this.pack.dialogueRules) {
      const cooldown = cooldownsOverride === undefined ? this.remainingCooldown(rule.id) : cooldownsOverride[rule.id] ?? 0;
      if (cooldown > 0) continue;
      const score = scoreRule(rule, context);
      if (score === null || score < specificity) continue;
      if (isGradedRule(rule, context)) {
        const bad = this.#violationCache.get(rule) ?? ruleViolatesMaxOneDueWord(rule);
        this.#violationCache.set(rule, bad);
        if (bad) continue;
        if (Object.hasOwn(rule.criteria, 'wordIds') || Object.hasOwn(rule.criteria, 'lineWordIds')) {
          due ??= new Set([
            ...context.dueProgressKeys ?? [],
            ...[...context.dueWordIds ?? []].filter((id) => id.trim() !== '').map(progressKey),
          ]);
          if (due.size > 1) {
            const words = ['wordIds', 'lineWordIds'].flatMap((key) => {
              const raw = rule.criteria[key];
              return typeof raw === 'string' ? [raw] : strings(raw);
            });
            const line = new Set(words.filter((id) => id.trim() !== '').map(progressKey));
            if (context.item != null && (rule.dueWordSlot !== null || hasItemSlot(rule))) {
              line.add(townItemProgressKey(context.item));
            }
            if ([...line].filter((key) => due?.has(key)).length > 1) continue;
          }
        }
      }
      if (score > specificity) {
        specificity = score;
        tied = [rule];
      } else {
        tied.push(rule);
      }
    }

    tied.sort(byId);
    const rule = tied[tied.length > 1 && rng !== undefined ? rngIndex(rng, tied.length) : 0];
    if (rule === undefined) return null;
    if (applyCooldown && cooldownsOverride === undefined) this.recordSelected(rule);
    return { rule, specificity };
  }
}

export interface SelectDialogueOptions extends DialogueContext, SelectionOptions {
  readonly speakerId?: string;
  readonly buildingId?: string;
  readonly placeId?: string;
  readonly roomId?: string;
  readonly needArea?: NeedArea;
  readonly learnerLevel?: CefrLevel;
  readonly cooldowns?: Readonly<Record<string, number>>;
}

export function selectDialogueRule(pack: TownPack, options: SelectDialogueOptions): TownDialogueRule | null {
  return new DialogueSelector(pack).select({
    ...options, speaker: options.speakerId ?? options.speaker ?? null,
    place: options.placeId ?? options.buildingId ?? options.place ?? null,
    room: options.roomId ?? options.room ?? null, activeNeed: options.activeNeed ?? options.needArea ?? null,
    level: options.learnerLevel ?? options.level ?? null,
  }, { ...options, ...(options.cooldowns === undefined ? {} : { cooldownsOverride: options.cooldowns }), applyCooldown: false });
}
