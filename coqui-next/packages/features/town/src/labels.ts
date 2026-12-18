import type {
  CharacterSex,
  NeedArea,
  TownBuilding,
  TownDialogueRule,
  TownPack,
  TownRoomLayout,
  TownSnapshot,
} from '@coqui/contracts';
import {
  FAMILY_HOUSE_GRAPH,
  houseQuestNumber,
  type FamilyHouseStep,
  type FamilyHouseView,
} from '@coqui/world';
import { TOWN_WORDING } from './wording.ts';

const ROOM_SIGN_KEYS: Readonly<Record<string, string>> = {
  family_house_front: 'sign_family_front',
  family_house_living: 'sign_family_living',
  family_house_kitchen: 'sign_family_kitchen',
  family_house_patio: 'sign_family_patio',
  family_house_bedroom: 'sign_family_bedroom',
  family_house_bathroom: 'sign_family_bathroom',
};

export interface FamilyHouseQuestDef {
  readonly id: string;
  readonly questNumber: number;
  readonly labelKey: string;
  /** The things and words the quest is about: its cues on the task card, in the pack's words. */
  readonly iconItemIds: readonly string[];
  readonly stepsTotal: number;
}

export const FAMILY_HOUSE_QUEST_DEFS: readonly FamilyHouseQuestDef[] = Object.freeze([
  { id: 'quest_house_00', questNumber: 0, labelKey: 'q00_1_u1', iconItemIds: ['item_mom'], stepsTotal: 1 },
  { id: 'quest_house_01', questNumber: 1, labelKey: 'q01_1_u2', iconItemIds: ['item_door', 'item_window'], stepsTotal: 4 },
  { id: 'quest_house_02', questNumber: 2, labelKey: 'q02_1_u1', iconItemIds: ['adv_well', 'item_door'], stepsTotal: 3 },
  { id: 'quest_house_03', questNumber: 3, labelKey: 'q03_1_u1', iconItemIds: ['item_water', 'item_drinking_glass'], stepsTotal: 4 },
  { id: 'quest_house_04', questNumber: 4, labelKey: 'q04_1_u1', iconItemIds: ['item_juice'], stepsTotal: 6 },
  { id: 'quest_house_05', questNumber: 5, labelKey: 'q05_1_u1', iconItemIds: ['adj_big', 'adj_small'], stepsTotal: 5 },
  { id: 'quest_house_06', questNumber: 6, labelKey: 'q06_2_u1', iconItemIds: ['phrase_please', 'item_water'], stepsTotal: 5 },
  { id: 'quest_house_07', questNumber: 7, labelKey: 'q07_1_u1', iconItemIds: ['verb_close', 'phrase_goodbye'], stepsTotal: 7 },
  { id: 'quest_house_08', questNumber: 8, labelKey: 'q08_1_u1', iconItemIds: ['item_house', 'item_door'], stepsTotal: 5 },
  { id: 'quest_house_09', questNumber: 9, labelKey: 'q09_1_u1', iconItemIds: ['adv_yes', 'adv_no'], stepsTotal: 7 },
  { id: 'quest_house_10', questNumber: 10, labelKey: 'q10_1_u2', iconItemIds: ['item_juice', 'phrase_youre_welcome'], stepsTotal: 4 },
  { id: 'quest_house_11', questNumber: 11, labelKey: 'q11_2_u1', iconItemIds: ['item_chair', 'verb_sit_down'], stepsTotal: 4 },
  { id: 'quest_house_12', questNumber: 12, labelKey: 'q12_1_u1', iconItemIds: ['adj_big', 'adj_small'], stepsTotal: 10 },
  { id: 'quest_house_13', questNumber: 13, labelKey: 'q13_1_u1', iconItemIds: ['item_soap', 'item_banana'], stepsTotal: 4 },
  { id: 'quest_house_14', questNumber: 14, labelKey: 'q14_1_u1', iconItemIds: ['item_house', 'item_chair'], stepsTotal: 10 },
  { id: 'quest_house_15', questNumber: 15, labelKey: 'q15_1_u1', iconItemIds: ['item_chair'], stepsTotal: 5 },
]);

export function resolveBuildingLabel(building: TownBuilding, pack: TownPack): string {
  const signText = pack.signs[`sign_${building.id}`]?.trim();
  if (signText !== undefined && signText !== '') return signText;
  const entryRoom = pack.rooms[building.entryRoomId];
  if (entryRoom !== undefined) {
    for (const anchor of entryRoom.signAnchors) {
      const candidate = pack.signs[anchor.textKey]?.trim();
      if (candidate !== undefined && candidate !== '') return candidate;
    }
  }
  return TOWN_WORDING.buildingFallbackLabel(building.id);
}

export function resolveRoomLabel(
  pack: TownPack,
  roomId: string | null,
  buildingId?: string,
): string {
  if (roomId !== null) {
    const mappedKey = ROOM_SIGN_KEYS[roomId];
    if (mappedKey !== undefined) {
      const mapped = pack.signs[mappedKey]?.trim();
      if (mapped !== undefined && mapped !== '') return mapped;
    }
    const direct = pack.signs[`sign_${roomId}`]?.trim();
    if (direct !== undefined && direct !== '') return direct;

    const room: TownRoomLayout | undefined = pack.rooms[roomId];
    if (room !== undefined) {
      for (const anchor of room.signAnchors) {
        const candidate = pack.signs[anchor.textKey]?.trim();
        if (candidate !== undefined && candidate !== '') return candidate;
      }
      const building = pack.layout.buildings.find((b) => b.id === room.buildingId);
      if (building !== undefined && building.entryRoomId === roomId) {
        return resolveBuildingLabel(building, pack);
      }
    }
    return TOWN_WORDING.roomFallbackLabel(roomId);
  }
  if (buildingId !== undefined) {
    const building = pack.layout.buildings.find((b) => b.id === buildingId);
    if (building !== undefined) return resolveBuildingLabel(building, pack);
    return TOWN_WORDING.buildingFallbackLabel(buildingId);
  }
  return TOWN_WORDING.noRoomAvailable;
}

export function resolveItemLabel(pack: TownPack, itemId: string): string {
  const item = pack.items[itemId];
  if (item !== undefined && item.lemma.trim() !== '') {
    return item.lemma;
  }
  return TOWN_WORDING.itemFallbackLabel(itemId);
}

/** One cue on a task card: a thing or word the quest is about, as the pack writes it. */
export interface QuestCue {
  readonly itemId: string;
  readonly word: string;
}

/**
 * The cues of a quest, from its `iconItemIds`: each is the pack's own word for the item. An item
 * the pack does not have gives no cue (never an id or a made-up word).
 */
export function resolveQuestCues(pack: TownPack, def: FamilyHouseQuestDef): readonly QuestCue[] {
  const cues: QuestCue[] = [];
  for (const itemId of def.iconItemIds) {
    const word = pack.items[itemId]?.lemma.trim() ?? '';
    if (word === '' || cues.some((cue) => cue.itemId === itemId)) continue;
    cues.push({ itemId, word });
  }
  return cues;
}

export function resolveNpcName(pack: TownPack, npcId: string | null): string | null {
  if (npcId === null) return null;
  return pack.npcs[npcId]?.name ?? TOWN_WORDING.itemFallbackLabel(npcId);
}

/**
 * The name a person goes by on screen: the pack's name without its bracketed note
 * ("Mami (Elena)" is "Mami").
 */
export function resolveNpcShortName(pack: TownPack, npcId: string | null): string | null {
  const name = resolveNpcName(pack, npcId);
  if (name === null) return null;
  const short = name.replace(/\s*\([^)]*\)\s*$/u, '').trim();
  return short === '' ? name : short;
}

export function resolveBeatLine(
  pack: TownPack,
  beatKey: string,
  learnerSex: CharacterSex = 'male',
): string | null {
  const sign = pack.signs[beatKey]?.trim();
  if (sign !== undefined && sign !== '') return sign;
  const genderTag = learnerSex === 'female' ? 'girl' : 'boy';
  const matchRule = (rule: TownDialogueRule, key: string): boolean => {
    const beat = rule.criteria['beat'];
    const ruleGender = rule.criteria['learnerGender'];
    return beat === key && (ruleGender == null || ruleGender === genderTag);
  };
  for (const rule of pack.dialogueRules) {
    if (matchRule(rule, beatKey) && rule.template.trim() !== '') {
      return rule.template.trim();
    }
  }
  const genderedKey = `${beatKey}_${genderTag}`;
  for (const rule of pack.dialogueRules) {
    if (matchRule(rule, genderedKey) && rule.template.trim() !== '') {
      return rule.template.trim();
    }
  }
  for (const rule of pack.dialogueRules) {
    if (rule.id === beatKey && rule.template.trim() !== '') {
      return rule.template.trim();
    }
  }
  return null;
}

/** A line of the story with who says it and its recording, as the caption shows it. */
export interface BeatCaption {
  readonly text: string;
  readonly speakerId: string | null;
  readonly clipId: string | null;
}

/** The pack's line for a beat with its speaker and recording, or null when the pack has no line. */
export function resolveBeatCaption(
  pack: TownPack,
  beatKey: string,
  learnerSex: CharacterSex = 'male',
): BeatCaption | null {
  const text = resolveBeatLine(pack, beatKey, learnerSex);
  if (text === null) return null;
  const genderTag = learnerSex === 'female' ? 'girl' : 'boy';
  const keys = [beatKey, `${beatKey}_${genderTag}`];
  const rule = pack.dialogueRules.find((candidate) => {
    const beat = candidate.criteria['beat'];
    const ruleGender = candidate.criteria['learnerGender'];
    const byBeat =
      typeof beat === 'string' &&
      keys.includes(beat) &&
      (ruleGender == null || ruleGender === genderTag);
    return (byBeat || candidate.id === beatKey) && candidate.template.trim() === text;
  });
  const speaker = rule?.criteria['speaker'];
  return {
    text,
    speakerId: typeof speaker === 'string' ? speaker : null,
    clipId: rule?.clipId ?? null,
  };
}

/** The one beat every list ends on, or null when there is none or they end on different ones. */
function onlyLastBeat(lists: readonly (readonly string[] | undefined)[]): string | null {
  const last = new Set<string>();
  for (const beats of lists) {
    const beat = beats?.at(-1);
    if (beat !== undefined) last.add(beat);
  }
  const [only] = last;
  return last.size === 1 && only !== undefined ? only : null;
}

/**
 * The last line said on the way into a step that says nothing itself, read from the story's own
 * table. A step is come into by the edges of other steps: an edge with lines ends on the line that
 * was said last; an edge without lines, taken while the step before still waited on its own task,
 * leaves that step's task line standing (picking the water up says nothing: "now I want water" is
 * still what is asked); an edge without lines that closes a spoken turn leaves the turn's last
 * answer. Every way in must end on the same line; where they differ, or where the table does not
 * say what came last, nothing is known and null is the answer.
 */
function lastBeatOnTheWayIn(
  step: FamilyHouseStep,
  seen: ReadonlySet<FamilyHouseStep> = new Set(),
): string | null {
  if (seen.has(step)) return null;
  const visited = new Set(seen).add(step);
  const found = new Set<string>();
  const steps = Object.keys(FAMILY_HOUSE_GRAPH) as FamilyHouseStep[];
  for (const from of steps) {
    const spec = FAMILY_HOUSE_GRAPH[from];
    for (const edge of spec.edges) {
      if (edge.next !== step) continue;
      let beat = edge.beats?.at(-1) ?? null;
      if (beat === null && edge.from === 'resolve') {
        // The step before ended on a spoken turn: what was said after it was said last.
        beat = spec.turn?.after?.at(-1) ?? null;
      } else if (beat === null) {
        const quiet = (edge.from ?? 'task') === 'task' && (spec.startIn ?? 'task') === 'task';
        if (quiet) beat = spec.prompt?.at(-1) ?? lastBeatOnTheWayIn(from, visited);
      }
      if (beat === null) return null;
      found.add(beat);
    }
  }
  const [only] = found;
  return found.size === 1 && only !== undefined ? only : null;
}

/**
 * The beat that says what a house step asks for right now. A step with a prompt is known by its
 * prompt's last line. A step without one (handing the glass over, drinking, eating) says nothing
 * when it starts, so the line in force is the one that was said last on the way in; once such a
 * step has moved on from where it starts, it is the last line the step itself said. Never the line
 * the whole quest opens with: by a later step that is someone else's request ("now I want juice"
 * from Abuela while Mamá waits for water).
 */
export function houseRestingBeat(step: FamilyHouseStep, phase: string): string | null {
  const spec = FAMILY_HOUSE_GRAPH[step];
  const own = spec.prompt?.at(-1);
  if (own !== undefined) return own;
  if (phase !== (spec.startIn ?? 'task')) {
    return onlyLastBeat(spec.edges.filter((edge) => edge.next === undefined).map((edge) => edge.beats));
  }
  return lastBeatOnTheWayIn(step);
}

/**
 * The line that says what a house step is about, for when nothing else is on the caption: the
 * room has just been come back to (from the town map, or the app was opened again) and the line
 * that set the task was said before. See `houseRestingBeat` for which line that is. Null when the
 * story's table does not settle it or the pack has no such line, before the story's very first tap
 * (nobody has said anything yet), and once the story is over.
 */
export function resolveHouseRestingCaption(
  pack: TownPack,
  familyHouse: FamilyHouseView,
  phase: string,
  learnerSex: CharacterSex,
): BeatCaption | null {
  const step = familyHouse.step;
  if (step === 'q15Done' || familyHouse.needsSleep) return null;
  if (step === 'q0SayMami' && phase === 'task') return null;
  const beat = houseRestingBeat(step, phase);
  return beat === null ? null : resolveBeatCaption(pack, beat, learnerSex);
}

/**
 * The story line that was on the caption when the room was left, with the room and step it was
 * left at. The screen that shows the room and the town map by turns keeps one of these, so the
 * room can show the same line again when the learner comes straight back.
 */
export interface HouseLineMemory {
  readonly roomId: string | null;
  readonly step: FamilyHouseStep;
  readonly line: BeatCaption;
}

/**
 * The remembered line, when it was left at this very room and step. A line left at another step
 * says nothing about this one: the story moved on, and its own line is looked up afresh.
 */
export function recallHouseLine(
  memory: HouseLineMemory | null | undefined,
  roomId: string | null,
  step: FamilyHouseStep | null,
): BeatCaption | null {
  if (memory == null || step === null) return null;
  return memory.roomId === roomId && memory.step === step ? memory.line : null;
}

export function activeNeedsForRoom(snapshot: TownSnapshot): readonly NeedArea[] {
  const buildingNeeds = snapshot.buildingNeeds[snapshot.currentBuildingId];
  if (buildingNeeds !== undefined && buildingNeeds.size > 0) {
    return [...buildingNeeds];
  }
  return (Object.entries(snapshot.areaNeeds) as [NeedArea, string | undefined][])
    .filter(([, severity]) => severity !== undefined && severity !== 'none')
    .map(([area]) => area);
}

export function resolveActiveQuestInfo(
  pack: TownPack,
  familyHouse: FamilyHouseView | null,
  learnerSex: CharacterSex,
): {
  readonly questDef: FamilyHouseQuestDef;
  readonly sentence: string;
  readonly targetRoomId: string;
  readonly progressFraction: number;
  /** 1-based step in the quest, for the "1/8" badge. */
  readonly stepNumber: number;
  readonly stepCount: number;
} | null {
  if (familyHouse === null) return null;
  const def =
    FAMILY_HOUSE_QUEST_DEFS.find((item) => item.questNumber === familyHouse.quest) ??
    FAMILY_HOUSE_QUEST_DEFS[0];
  if (def === undefined) return null;
  const stepSpec = FAMILY_HOUSE_GRAPH[familyHouse.step];
  const sentence =
    resolveBeatLine(pack, def.labelKey, learnerSex) ??
    resolveRoomLabel(pack, stepSpec.room, 'family_house');
  const stepKeys = Object.keys(FAMILY_HOUSE_GRAPH) as (keyof typeof FAMILY_HOUSE_GRAPH)[];
  const questSteps = stepKeys.filter((step) => houseQuestNumber(step) === def.questNumber);
  const currentIdx = questSteps.indexOf(familyHouse.step);
  const isDone = familyHouse.completedQuests.includes(def.id);
  const fraction = isDone
    ? 1
    : questSteps.length <= 1
      ? 0.15
      : Math.max(0.1, (currentIdx + 1) / questSteps.length);
  return {
    questDef: def,
    sentence,
    targetRoomId: stepSpec.room,
    progressFraction: fraction,
    stepNumber: isDone ? Math.max(1, questSteps.length) : Math.max(1, currentIdx + 1),
    stepCount: Math.max(1, questSteps.length),
  };
}
