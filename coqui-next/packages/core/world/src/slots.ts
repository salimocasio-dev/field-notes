import type { TownItem, TownPack, TownTimeBlock } from '@coqui/contracts';

export const PLACEHOLDER_PATTERN = /\{([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?\}/g;
export const CONTEXT_SLOTS: ReadonlySet<string> = new Set([
  'count', 'speaker', 'npc', 'player', 'place', 'building', 'room', 'timeBlock', 'day', 'money', 'price',
]);
const MEASURE_FORMS = ['measureWord', 'measurePlural', 'measureDual', 'measureDualAcc'];
export const IMPLICIT_ITEM_FORMS: ReadonlySet<string> = new Set([
  'singular', 'plural', 'dual', 'dualAcc', 'definite', 'indefinite', 'gender', 'article',
  ...MEASURE_FORMS, 'elided', 'partitive', 'sg', 'pl',
]);
type Forms = Readonly<Record<string, string>>;

export interface SlotContext {
  readonly item?: TownItem | null | undefined;
  readonly dueWordSlot?: string | null | undefined;
  readonly count?: number | null | undefined;
  readonly useMeasure?: boolean;
  readonly verbItem?: TownItem | null;
  readonly speakerId?: string | null | undefined;
  readonly speakerName?: string | null | undefined;
  readonly playerName?: string | null;
  readonly buildingId?: string | null | undefined;
  readonly placeName?: string | null;
  readonly roomId?: string | null | undefined;
  readonly timeBlock?: TownTimeBlock | null | undefined;
  readonly townDay?: number | null;
  readonly money?: number | null;
  readonly price?: number | null;
  readonly extraSlots?: Forms;
}

export function agreementTagForCount(count: number | null | undefined, supportsDual = false): 'sg' | 'dual' | 'pl' {
  if (count == null || count === 1) return 'sg';
  return count === 2 && supportsDual ? 'dual' : 'pl';
}

const nonEmpty = (value: string | undefined): string | undefined => value?.trim() ? value : undefined;
function firstForm(forms: Forms, ...keys: string[]): string | undefined {
  for (const key of keys) {
    const value = nonEmpty(forms[key]);
    if (value !== undefined) return value;
  }
  return undefined;
}

function agreementForm(forms: Forms, count: number | null | undefined): string | undefined {
  return firstForm(forms, agreementTagForCount(count, nonEmpty(forms['dual']) !== undefined), 'sg', 'default');
}

function prefixedAgreement(
  forms: Forms, prefix: string, count: number | null | undefined, dotted: boolean,
): string | undefined {
  const suffixes = count === 2 ? ['dual', 'pl'] : [agreementTagForCount(count)];
  return firstForm(forms, ...suffixes.flatMap((suffix) =>
    dotted ? [`${prefix}.${suffix}`, `${prefix}_${suffix}`] : [`${prefix}_${suffix}`],
  ));
}

function countText(
  pack: TownPack, count: number, modifier: string | undefined, item: TownItem | null | undefined, measure: boolean,
): string {
  const forms = pack.countWords[count];
  if (forms !== undefined) {
    const keys: string[] = modifier === undefined ? [] : [modifier];
    if (item != null) {
      const tags = [...item.tags].sort();
      if (measure) {
        for (const key of ['measureGender', 'measureClassifier', 'classifier']) {
          const form = nonEmpty(item.forms[key]);
          if (form !== undefined) keys.push(form);
        }
        for (const tag of tags) {
          if (tag.startsWith('measure_')) {
            keys.push(tag);
            if (tag.length > 8) keys.push(tag.slice(8));
          }
        }
      }
      for (const key of ['countForm', 'classifier']) {
        const form = nonEmpty(item.forms[key]);
        if (form !== undefined) keys.push(form);
      }
      keys.push(...tags);
      const gender = nonEmpty(item.forms['gender']);
      if (gender !== undefined) keys.push(gender);
    }
    const text = firstForm(forms, ...keys, 'default');
    if (text !== undefined) return text;
  }
  return nonEmpty(pack.digitWords[String(count)]) ?? String(count);
}

function itemText(
  item: TownItem, modifier: string | undefined, count: number | null | undefined, measure: boolean,
): string {
  const plural = count != null && count !== 1;
  const dual = count === 2;
  let keys: string[];
  switch (modifier) {
    case 'agree':
    case 'verb':
      keys = plural ? [...(dual ? ['dual'] : []), 'pl', 'plural'] : ['sg', 'singular'];
      break;
    case 'dualAcc':
      keys = measure ? ['measureDualAcc', 'dualAcc', 'measureDual', 'dual'] : ['dualAcc', 'dual'];
      break;
    case 'measureDualAcc': keys = ['measureDualAcc', 'dualAcc', 'measureDual', 'dual']; break;
    case 'measureDual': keys = ['measureDual', 'dual']; break;
    case 'measurePlural': keys = ['measurePlural', 'plural']; break;
    case undefined:
      keys = [
        ...(measure ? [
          ...(dual ? ['measureDual', 'dual'] : []),
          ...(plural ? ['measurePlural', 'plural'] : []), 'measureWord',
        ] : []),
        ...(dual ? ['dual'] : []), ...(plural ? ['plural'] : []), 'singular',
      ];
      break;
    default: keys = [modifier];
  }
  return firstForm(item.forms, ...keys) ?? item.lemma;
}

// town_slot_renderer.dart: table-driven surface realization.
export function renderDialogueTemplate(pack: TownPack, template: string, context: SlotContext = {}): string {
  const {
    item, count, useMeasure, verbItem, extraSlots = {}, dueWordSlot, speakerId, speakerName,
    buildingId, placeName, roomId, timeBlock, playerName, townDay, money, price,
  } = context;
  if (!template.includes('{')) return template;
  const templateMeasures = item != null && useMeasure === undefined && template.includes('measure') &&
    [...template.matchAll(PLACEHOLDER_PATTERN)].some((match) => MEASURE_FORMS.includes(match[2] ?? match[1] ?? ''));
  const measure = item != null && (useMeasure ?? (templateMeasures ||
    (count != null && firstForm(item.forms, ...MEASURE_FORMS, 'measureGender') !== undefined &&
      (item.tags.has('measurable') || !item.tags.has('countable')))));
  const speaker = speakerName ?? (speakerId == null ? undefined : pack.npcs[speakerId]?.name);
  const scope: Readonly<Record<string, string | null | undefined>> = {
    speaker, npc: speaker, player: playerName, place: placeName ?? buildingId,
    building: placeName ?? buildingId, room: roomId, timeBlock,
    day: townDay?.toString(), money: money?.toString(), price: price?.toString(),
  };
  const declared = dueWordSlot?.trim();
  return template.replace(PLACEHOLDER_PATTERN, (raw: string, root: string, modifier?: string) => {
    if (root === 'count') return count == null
      ? (modifier === undefined ? extraSlots['count'] ?? raw : raw)
      : countText(pack, count, modifier, item, measure);
    if (root === 'item' || root === declared) {
      return item == null ? raw : itemText(item, modifier, count, measure);
    }
    if (root === 'article' && modifier === undefined) {
      if (item == null) return raw;
      return firstForm(item.forms, ...(measure ? ['measureArticle'] : []),
        ...(count === 2 ? ['articleDual'] : []), ...(count != null && count !== 1 ? ['articlePlural'] : []),
        'article') ?? item.lemma;
    }
    if (root === 'verb' || root === 'agree') {
      if (modifier === undefined) {
        return verbItem != null ? agreementForm(verbItem.forms, count) ?? verbItem.lemma
          : (item == null ? raw : agreementForm(item.forms, count) ?? raw);
      }
      const verb = pack.items[modifier];
      if (verb !== undefined) return agreementForm(verb.forms, count) ?? verb.lemma;
      return prefixedAgreement(pack.signs, modifier, count, true) ??
        (item == null ? raw : prefixedAgreement(item.forms, modifier, count, false) ?? raw);
    }
    if (modifier === undefined && Object.hasOwn(extraSlots, root)) return extraSlots[root] ?? raw;
    if (Object.hasOwn(scope, root)) return scope[root] ?? raw;
    if (item != null && modifier === undefined && IMPLICIT_ITEM_FORMS.has(root)) {
      return itemText(item, root, count, measure);
    }
    const ref = pack.items[root];
    if (ref !== undefined) {
      if (modifier !== undefined) return nonEmpty(ref.forms[modifier]) ?? ref.lemma;
      if (ref.kind === 'verbForm' || ['sg', 'pl', 'dual'].some((form) => Object.hasOwn(ref.forms, form))) {
        return agreementForm(ref.forms, count) ?? ref.lemma;
      }
      return nonEmpty(ref.forms['singular']) ?? ref.lemma;
    }
    if (modifier === undefined) return prefixedAgreement(pack.signs, root, count, true) ?? nonEmpty(pack.signs[root]) ?? raw;
    return item == null ? raw : nonEmpty(item.forms[modifier]) ?? item.lemma;
  });
}
