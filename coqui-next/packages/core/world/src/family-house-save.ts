import { isRecord, strings } from './data';
import {
  familyHouseHeld, familyHousePrompt, initialFamilyHouseState, type FamilyHouseContext, type FamilyHouseState,
} from './family-house';
import { FAMILY_HOUSE_STEPS, houseQuestId, houseQuestNumber, type FamilyHouseRoom, type FamilyHouseStep } from './family-house-steps';
import { FAMILY_HOUSE_GRAPH, type HousePhase } from './family-house-table';

export const FAMILY_HOUSE_FLAG = 'quest.family_house';
const PHASES: readonly HousePhase[] = ['task', 'intro', 'turn', 'resolve', 'settle', 'sleep'];

// family_house_migration.dart: applyExternalQuest, for saves containing only a quest number.
const QUEST_STARTS: readonly FamilyHouseStep[] = [
  'q0SayMami', 'q1TapDoor', 'q2HowAreYou', 'q3PickWater1', 'q4PickJuice', 'q5PickWater1',
  'q6NeedThirst', 'q7PickGlass', 'q8EnterLiving', 'q9EnterKitchen', 'q10PickGuineo',
  'q11NeedMessy', 'q12GoFrontWater', 'q13GoBath', 'q14GoFront', 'q15NeedMessySelf',
];

export function readFamilyHouseFlag(raw: unknown): Readonly<Record<string, unknown>> {
  return isRecord(raw) ? raw : {};
}

const stringOrNull = (raw: unknown): string | null => typeof raw === 'string' && raw !== '' ? raw : null;

function resumePhase(step: FamilyHouseStep, fields: FamilyHouseState['fields']): HousePhase {
  switch (step) {
    case 'q5WaterSmall':
      if (fields['plantSmall1'] === 'watered' || fields['plantSmall2'] === 'watered') return 'intro';
      break;
    case 'q6JuiceOffer':
      if (fields['q06ChoseYes'] === false) return 'settle';
      break;
    case 'q10GivePapaGuineo':
      if (fields['kitchenGuineo'] === 'given') return 'intro';
      break;
    case 'q13TakeEat':
      if (fields['kitchenGuineo'] === 'eaten') return 'intro';
      break;
    case 'q14CheckVaso':
      if (fields['porchChairEmptyGlass'] === 'on_table') return 'resolve';
      break;
    case 'q14AbuelaRests':
      if (fields['q14DuskPausePending'] === true) return 'settle';
      break;
    case 'q15CheckAbre':
      if (fields['porchDoor'] === 'open') return 'resolve';
      break;
    case 'q15SleepBed':
      if (typeof fields['pendingSleepFromDay'] === 'number' || fields['bedroomBed'] === 'tucked_in') return 'sleep';
      break;
    default: break;
  }
  return FAMILY_HOUSE_GRAPH[step].startIn ?? 'task';
}

function resumeBeats(
  context: FamilyHouseContext, step: FamilyHouseStep, phase: HousePhase, fields: FamilyHouseState['fields'],
): readonly string[] {
  if (phase === 'resolve' && step === 'q14CheckVaso') return ['q14_8_u2'];
  if (phase === 'resolve' && step === 'q15CheckAbre') return ['q15_1_u2'];
  if (phase === 'sleep' && typeof fields['pendingSleepFromDay'] !== 'number') return ['q15_5_u2'];
  if (phase === 'settle' && (step === 'q6JuiceOffer' || step === 'q14AbuelaRests')) return [];
  if (phase === 'intro') {
    if (step === 'q5WaterSmall') return ['q05_5_u2'];
    if (step === 'q10GivePapaGuineo') return ['q10_2_u2'];
    if (step === 'q13TakeEat') return ['q13_4_u1'];
  }
  return phase === 'sleep' ? [] : familyHousePrompt(context, step, fields);
}

export function restoreFamilyHouse(
  context: FamilyHouseContext, raw: Readonly<Record<string, unknown>>, room: FamilyHouseRoom,
): FamilyHouseState {
  const initial = initialFamilyHouseState(room);
  if (Object.keys(raw).length === 0) return initial;
  const script = readFamilyHouseFlag(raw['scriptState']);
  const legacyQuest = raw['questNumber'];
  const step = FAMILY_HOUSE_STEPS.find((id) => id === script['step']) ??
    (typeof legacyQuest === 'number' && Number.isFinite(legacyQuest)
      ? legacyQuest >= 16 ? 'q15Done' : QUEST_STARTS[Math.max(0, Math.trunc(legacyQuest))] ?? initial.step
      : initial.step);
  const fields = { ...initial.fields, ...script };
  const phase = PHASES.find((value) => value === script['headlessPhase']) ?? resumePhase(step, fields);
  const beats = Array.isArray(script['headlessBeats']) ? strings(script['headlessBeats'])
    : resumeBeats(context, step, phase, fields);
  const savedHeld = stringOrNull(Object.hasOwn(script, 'heldItemId') ? script['heldItemId'] : raw['heldItemId']);
  const item = savedHeld ?? (step === 'q14CheckToma' ? 'item_water' : null);
  const canDrinkDefault = ['q6DrinkWater', 'q6DrinkJuice', 'q9EatGuineo', 'q9EatSecondGuineo', 'q13TakeEat', 'q14CheckToma'].includes(step);
  const canDrink = script['heldCanDrink'] ?? raw['heldCanDrink'];
  const held = familyHouseHeld(item, typeof canDrink === 'boolean' && savedHeld !== null ? canDrink : canDrinkDefault);
  return {
    ...initial, ...held, step, phase, beats, fields,
    heldPropId: item === null ? null : stringOrNull(script['heldPropId'] ?? raw['heldPropId']) ?? held.heldPropId,
    heldLiquidId: item === null ? null : stringOrNull(script['heldLiquidId'] ?? raw['heldLiquidId']) ?? held.heldLiquidId,
    completedQuests: Object.hasOwn(script, 'completedQuests') ? strings(script['completedQuests'])
      : Array.from({ length: step === 'q15Done' ? 16 : houseQuestNumber(step) }, (_, index) => houseQuestId(index)),
    provenNeeds: strings(raw['provenNeeds']),
  };
}

export function writeFamilyHouseFlag(
  raw: Readonly<Record<string, unknown>>, state: FamilyHouseState, taughtLedger: Readonly<Record<string, unknown>>,
): Readonly<Record<string, unknown>> {
  const { heldItemId, heldPropId, heldLiquidId, heldCanDrink } = state;
  const held = { heldItemId, heldPropId, heldLiquidId, heldCanDrink };
  const quest = houseQuestNumber(state.step);
  return {
    ...raw, ...held, v: 1, questNumber: quest, taughtLedger, provenNeeds: [...state.provenNeeds].sort(),
    scriptState: {
      ...state.fields, ...held, scriptVersion: 4, step: state.step, quest,
      completedQuests: [...state.completedQuests].sort(), headlessPhase: state.phase, headlessBeats: [...state.beats],
      turnActive: state.phase === 'turn', turnModelPlaying: state.phase === 'turn' && state.beats.length > 0,
    },
  };
}
