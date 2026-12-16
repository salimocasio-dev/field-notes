import { buildingById, slotForStep } from '@coqui/contracts';
import {
  familyHouseBeat, familyHouseHasTarget, familyHousePrompt, finishFamilyHouseSleep, houseDoors,
  initialFamilyHouseState, reduceFamilyHouse, type FamilyHouseContext, type FamilyHouseInput, type FamilyHouseState,
} from './family-house';
import { FAMILY_HOUSE_ROOMS, FAMILY_HOUSE_STEPS, HOUSE_DRAWS, type FamilyHouseStep } from './family-house-steps';
import { FAMILY_HOUSE_GRAPH, type HouseTrigger } from './family-house-table';
import { HOUSE_NOW_YOU } from './family-house-turns';

export interface FamilyHouseGraphIssue {
  readonly code: 'missing-room' | 'missing-target' | 'missing-beat' | 'missing-turn' | 'invalid-edge';
  readonly step: FamilyHouseStep;
  readonly key: string;
}

export interface FamilyHouseGraphReport {
  readonly ok: boolean;
  readonly reachable: readonly FamilyHouseStep[];
  readonly unreachableRequired: readonly FamilyHouseStep[];
  readonly deadEnds: readonly FamilyHouseStep[];
  readonly issues: readonly FamilyHouseGraphIssue[];
  readonly executableStateCount: number;
}

function inputFor(on: HouseTrigger): readonly FamilyHouseInput[] {
  if ('ids' in on) return on.ids.map((id) => ({ kind: on.kind, id }));
  switch (on.kind) {
    case 'choice': return [on];
    case 'timeout':
    case 'useHeld': return [{ kind: on.kind }];
    default: return [];
  }
}

function candidates(context: FamilyHouseContext, state: FamilyHouseState): readonly FamilyHouseInput[] {
  const beat = state.beats[0];
  if (beat !== undefined) {
    const playing = familyHouseBeat(context, beat);
    return playing === null ? [] : [{ kind: 'played', lineKey: playing.lineKey, clipId: playing.clipId }];
  }
  const spec = (context.graph ?? FAMILY_HOUSE_GRAPH)[state.step];
  const answers = state.step === 'q0SayMami' ? ['item_mom']
    : slotForStep(context.houseTurns, state.step)?.options.map((option) => option.coreItemId) ?? [];
  const speech: FamilyHouseInput[] = state.phase !== 'turn' || !context.speechEnabled ? []
    : [...answers.map((id) => context.pack.items[id]?.lemma ?? ''), '123', 'zzq'].map((text) => ({
      kind: 'speech', result: { alternatives: [text], error: null, confidence: 1, msToSound: 0 },
    }));
  return [
    ...spec.edges.flatMap((edge) => inputFor(edge.on)),
    ...spec.wrong?.flatMap((wrong) => inputFor(wrong.on)) ?? [],
    ...houseDoors(context, state.room).map(({ id }): FamilyHouseInput => ({ kind: 'door', id })),
    ...speech, { kind: 'timeout' }, { kind: 'speechUnavailable' },
  ];
}

// Collapse purely visual fields. Keep the exact reducer inputs that can change reachability.
function stateKey(state: FamilyHouseState): string {
  const { step, room, phase, beats, heldItemId, heldCanDrink, fields } = state;
  return JSON.stringify([
    step, room, phase, beats, heldItemId, heldCanDrink,
    fields['q12Draw'], fields['kitchenGuineo'], fields['turnMissCount'], fields['turnRedirectUsed'],
    fields['houseSpeechClosed'], fields['q09ChoseYes'], fields['q09ChoseAnother'],
  ]);
}

function inspectContent(context: FamilyHouseContext): FamilyHouseGraphIssue[] {
  const graph = context.graph ?? FAMILY_HOUSE_GRAPH;
  const issues: FamilyHouseGraphIssue[] = [];
  for (const step of FAMILY_HOUSE_STEPS) {
    const node = graph[step];
    const issue = (code: FamilyHouseGraphIssue['code'], key: string): void => { issues.push({ code, step, key }); };
    if (context.pack.rooms[node.room]?.buildingId !== 'family_house') issue('missing-room', node.room);
    const beats = new Set([
      ...node.prompt ?? [], ...node.help === undefined ? [] : [node.help], ...node.turn?.after ?? [],
      ...node.edges.flatMap(({ beats }) => beats ?? []), ...node.wrong?.map(({ beat }) => beat) ?? [],
      ...HOUSE_DRAWS.flatMap((draw) => familyHousePrompt(context, step, { q12Draw: draw })),
    ]);
    for (const edge of [...node.edges, ...node.wrong ?? []]) {
      if (!familyHouseHasTarget(context, node.room, edge.on) && 'ids' in edge.on) {
        for (const key of edge.on.ids) {
          if (!familyHouseHasTarget(context, node.room, { ...edge.on, ids: [key] })) issue('missing-target', key);
        }
      }
    }
    for (const edge of node.edges) {
      if (edge.next !== undefined && !Object.hasOwn(graph, edge.next)) issue('invalid-edge', edge.next);
      const items = [...edge.met ?? [], edge.check, edge.held, edge.requireHeld];
      for (const id of new Set(items)) {
        if (id != null && !Object.hasOwn(context.pack.items, id)) issue('missing-target', id);
      }
    }
    if (node.turn?.kind === 'plain' || node.turn?.kind === 'elige') {
      const slot = slotForStep(context.houseTurns, step);
      if (slot?.shape !== node.turn.kind) issue('missing-turn', node.turn.kind);
      if (slot !== null) {
        const options = node.turn.kind === 'plain' ? ['plain'] : ['yes', 'no'];
        for (const option of options) {
          const model = slot.modelLineKeys[option];
          if (model === undefined || !slot.options.some(({ id }) => id === option)) issue('missing-turn', option);
          else beats.add(model);
        }
        for (const { coreItemId } of slot.options) {
          if (!Object.hasOwn(context.pack.items, coreItemId)) issue('missing-target', coreItemId);
        }
        for (const redirect of slot.redirects) beats.add(redirect.replayLineKey);
        if (node.turn.kind === 'plain') beats.add(HOUSE_NOW_YOU);
      }
    }
    if (step === 'q0SayMami') for (const beat of ['q00_1_u2', 'q00_1_u3', 'q00_1_h1', 'q00_1_h2']) beats.add(beat);
    if (step === 'q10PickGuineo') beats.add('q10_1_u1');
    if (step === 'q13GoBath') beats.add('q13_1_u2');
    if (step === 'q15NeedMessySelf') beats.add('q15_3_h2');
    for (const beat of beats) if (familyHouseBeat(context, beat) === null) issue('missing-beat', beat);
  }
  return issues;
}

/** Traverse reducer transitions and then walk backwards from actual terminal states. */
export function validateFamilyHouseGraph(context: FamilyHouseContext): FamilyHouseGraphReport {
  const issues = inspectContent(context);
  const graph = context.graph ?? FAMILY_HOUSE_GRAPH;
  const entry = buildingById(context.pack.layout, 'family_house')?.entryRoomId;
  if (entry !== FAMILY_HOUSE_ROOMS.front) issues.push({ code: 'missing-room', step: 'q0SayMami', key: FAMILY_HOUSE_ROOMS.front });
  const initial = initialFamilyHouseState();
  const states = new Map<string, FamilyHouseState>(entry === initial.room && context.pack.rooms[entry] !== undefined
    ? [[stateKey(initial), initial]] : []);
  const predecessors = new Map<string, Set<string>>();
  const terminals = new Set<string>();
  const missingPlayedBeats = new Set(issues.filter(({ code }) => code === 'missing-beat').map(({ step, key }) => `${step}/${key}`));
  for (const [key, state] of states) {
    if (state.step === 'q15Done') {
      terminals.add(key);
      continue;
    }
    const waiting = state.beats[0];
    if (waiting !== undefined && !missingPlayedBeats.has(`${state.step}/${waiting}`) &&
        familyHouseBeat(context, waiting) === null) {
      missingPlayedBeats.add(`${state.step}/${waiting}`);
      issues.push({ code: 'missing-beat', step: state.step, key: waiting });
    }
    const add = (next: FamilyHouseState): void => {
      const nextKey = stateKey(next);
      if (!states.has(nextKey)) states.set(nextKey, next);
      const parents = predecessors.get(nextKey) ?? new Set<string>();
      parents.add(key);
      predecessors.set(nextKey, parents);
    };
    const simulatedSleep = finishFamilyHouseSleep(context, state, 1, 2);
    if (simulatedSleep !== null) add(simulatedSleep.state);
    for (const input of candidates(context, state)) {
      const draws = state.step === 'q12GoPatio' && input.kind === 'door' ? HOUSE_DRAWS : ['GP'] as const;
      for (const draw of draws) {
        const result = reduceFamilyHouse(context, state, input, { draw, ballsSwapped: false });
        if (result !== null && Object.hasOwn(graph, result.state.step)) add(result.state);
      }
    }
  }
  for (const key of terminals) {
    for (const previous of predecessors.get(key) ?? []) terminals.add(previous);
  }
  const visited = new Set([...states.values()].map((state) => state.step));
  const trapped = new Set([...states].flatMap(([key, state]) => terminals.has(key) ? [] : [state.step]));
  const reachable = FAMILY_HOUSE_STEPS.filter((step) => visited.has(step));
  const unreachableRequired = FAMILY_HOUSE_STEPS.filter((step) => !visited.has(step));
  const deadEnds = FAMILY_HOUSE_STEPS.filter((step) => trapped.has(step));
  return {
    ok: issues.length === 0 && unreachableRequired.length === 0 && deadEnds.length === 0,
    issues, reachable, unreachableRequired, deadEnds, executableStateCount: states.size,
  };
}
