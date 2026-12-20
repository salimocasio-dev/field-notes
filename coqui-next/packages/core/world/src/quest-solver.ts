import { DirectedGraph } from 'graphology';
import type { QuestAnchor } from './quest-definition';
import { questProofSteps, type CompiledQuest, type QuestSnapshot, type QuestTraceEvent } from './quest-machine';
import { questOutcome, type QuestState } from './quest-model';
import { dayAt } from './quest-state';

export interface SolveQuestOptions {
  readonly maxStates?: number;
}

export type QuestSolveError =
  | { readonly code: 'stateBudget'; readonly limit: number; readonly trace: readonly QuestTraceEvent[] }
  | { readonly code: 'unsolvable' }
  | { readonly code: 'softLock'; readonly count: number; readonly trace: readonly QuestTraceEvent[] }
  | { readonly code: 'affordance'; readonly count: number; readonly trace: readonly QuestTraceEvent[]; readonly issues: readonly string[] }
  | { readonly code: 'walkabilityEvidence'; readonly anchors: readonly QuestAnchor[]; readonly trace: readonly QuestTraceEvent[] };

export interface QuestSolveResult {
  readonly ok: boolean;
  readonly exhaustive: boolean;
  readonly reachableStates: number;
  readonly reachableEdges: number;
  readonly completionStates: number;
  readonly coReachableStates: number | null;
  readonly softLockStates: number | null;
  readonly affordanceFailureStates: number;
  readonly witness: readonly QuestTraceEvent[] | null;
  readonly shortestSoftLock: readonly QuestTraceEvent[] | null;
  readonly errors: readonly QuestSolveError[];
}

interface SearchNode {
  readonly id: string;
  readonly snapshot: QuestSnapshot;
  readonly parent: { readonly node: SearchNode; readonly event: QuestTraceEvent } | null;
}

function entriesInKeyOrder(values: QuestState['fields']): readonly unknown[] {
  return Object.keys(values).sort().map((key) => [key, values[key]]);
}

/** Identifies equivalent states for reachability within one compiled quest. Replay uses full snapshots. */
export function questProofKey(state: QuestState): string {
  // Membership and dictionary order cannot produce different quest behavior.
  // Proof edges cover all draw choices and jump to the current time milestone. Absolute
  // clock and PRNG values are retained in replay snapshots instead of multiplying graph states.
  return JSON.stringify([
    state.roomId, state.spawnId, state.quests.map(({ status, stepIndex, prompted }) =>
      [status, stepIndex, prompted === true]), state.heldPropIds, state.lockedDoorIds,
    state.trueFlags, state.taughtVocabIds, state.dialogue, state.feedback, state.wait,
    state.sleep === null ? null : [state.sleep.questIndex, state.sleep.roomId, dayAt(state.daily.nowMs) > state.sleep.fromDay],
    entriesInKeyOrder(state.fields), entriesInKeyOrder(state.draws),
  ]);
}

function traceTo(node: SearchNode): QuestTraceEvent[] {
  const trace: QuestTraceEvent[] = [];
  for (let parent = node.parent; parent !== null; parent = parent.node.parent) {
    trace.push(parent.event);
  }
  return trace.reverse();
}

function reverseReachable(graph: DirectedGraph, completions: readonly SearchNode[]): ReadonlySet<string> {
  const reached = new Set(completions.map(({ id }) => id));
  for (const id of reached) {
    graph.forEachInNeighbor(id, (neighbor) => { reached.add(neighbor); });
  }
  return reached;
}

/** Exhausts player-reachable quest states, then searches backward from every completion. */
export function solveQuest(compiled: CompiledQuest, { maxStates = 50_000 }: SolveQuestOptions = {}): QuestSolveResult {
  if (!Number.isSafeInteger(maxStates) || maxStates < 1) throw new RangeError('maxStates needs a positive safe integer');
  const initial: SearchNode = { id: '0', snapshot: compiled.initial(), parent: null };
  const graph = new DirectedGraph();
  graph.addNode(initial.id);
  const visited = new Map([[questProofKey(initial.snapshot.context), initial]]);
  const nodes = [initial];
  const completions: SearchNode[] = [];
  let firstAffordance: { readonly node: SearchNode; readonly issues: readonly string[] } | null = null;
  let affordanceFailureStates = 0;
  let budgetTrace: readonly QuestTraceEvent[] | null = null;
  let alternateDraws = 0;
  let unverifiedTrace: readonly QuestTraceEvent[] | null = null;
  const unverifiedAnchors = new Set<QuestAnchor>();

  // Array iteration visits newly appended nodes in first-discovery order.
  for (const node of nodes) {
    const outcome = questOutcome(node.snapshot.context);
    if (outcome === 'completed') completions.push(node);
    if (outcome !== 'active') continue;
    const issues = compiled.affordanceIssues(node.snapshot);
    if (issues.length > 0) {
      affordanceFailureStates += 1;
      firstAffordance ??= { node, issues };
    }
    const currentKey = questProofKey(node.snapshot.context);
    for (const { event, anchors } of compiled.enabledActions(node.snapshot)) {
      for (const { event: recorded, snapshot } of compiled[questProofSteps](node.snapshot, event)) {
        // Charge alternate outcomes even when a later effect overwrites the draw and graph states merge.
        if (recorded.type === 'qaDraws') {
          if (alternateDraws === maxStates) {
            budgetTrace ??= [...traceTo(node), recorded];
            break;
          }
          alternateDraws += 1;
        }
        const key = questProofKey(snapshot.context);
        if (key === currentKey) continue;
        for (const anchor of anchors) {
          if (anchor.walkable !== undefined) continue;
          unverifiedAnchors.add(anchor);
          unverifiedTrace ??= [...traceTo(node), recorded];
        }
        let next = visited.get(key);
        if (next === undefined) {
          if (nodes.length >= maxStates) {
            budgetTrace ??= [...traceTo(node), recorded];
            break;
          }
          next = { id: String(nodes.length), snapshot, parent: { node, event: recorded } };
          visited.set(key, next);
          graph.addNode(next.id);
          nodes.push(next);
        }
        if (!graph.hasDirectedEdge(node.id, next.id)) {
          graph.addDirectedEdgeWithKey(`${node.id}/${next.id}`, node.id, next.id);
        }
      }
    }
  }

  const errors: QuestSolveError[] = [];
  const exhaustive = budgetTrace === null;
  if (budgetTrace !== null) errors.push({ code: 'stateBudget', limit: maxStates, trace: budgetTrace });
  const firstCompletion = completions[0];
  const witness = firstCompletion === undefined ? null : traceTo(firstCompletion);
  if (exhaustive && witness === null) errors.push({ code: 'unsolvable' });

  const coReachable = exhaustive ? reverseReachable(graph, completions) : null;
  const softLockStates = coReachable === null ? null : nodes.length - coReachable.size;
  const firstSoftLock = coReachable === null ? undefined : nodes.find(({ id }) => !coReachable.has(id));
  const shortestSoftLock = firstSoftLock === undefined ? null : traceTo(firstSoftLock);
  if (shortestSoftLock !== null && softLockStates !== null) {
    errors.push({ code: 'softLock', count: softLockStates, trace: shortestSoftLock });
  }
  if (firstAffordance !== null) {
    errors.push({
      code: 'affordance', count: affordanceFailureStates,
      trace: traceTo(firstAffordance.node), issues: firstAffordance.issues,
    });
  }
  if (unverifiedTrace !== null) {
    errors.push({ code: 'walkabilityEvidence', anchors: [...unverifiedAnchors], trace: unverifiedTrace });
  }
  return {
    ok: errors.length === 0,
    exhaustive,
    reachableStates: graph.order,
    reachableEdges: graph.size,
    completionStates: completions.length,
    coReachableStates: coReachable?.size ?? null,
    softLockStates,
    affordanceFailureStates,
    witness,
    shortestSoftLock,
    errors,
  };
}
