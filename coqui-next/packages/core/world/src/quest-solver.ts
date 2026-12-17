import { DirectedGraph } from 'graphology';
import type { QuestAnchor } from './quest-definition';
import type { CompiledQuest, QuestSnapshot } from './quest-machine';
import { questOutcome, type QuestEvent, type QuestState } from './quest-model';

export interface SolveQuestOptions {
  readonly maxStates?: number;
}

export type QuestSolveError =
  | { readonly code: 'stateBudget'; readonly limit: number; readonly trace: readonly QuestEvent[] }
  | { readonly code: 'unsolvable' }
  | { readonly code: 'softLock'; readonly count: number; readonly trace: readonly QuestEvent[] }
  | { readonly code: 'affordance'; readonly count: number; readonly trace: readonly QuestEvent[]; readonly issues: readonly string[] }
  | { readonly code: 'walkabilityEvidence'; readonly anchors: readonly QuestAnchor[]; readonly trace: readonly QuestEvent[] };

export interface QuestSolveResult {
  readonly ok: boolean;
  readonly exhaustive: boolean;
  readonly reachableStates: number;
  readonly reachableEdges: number;
  readonly completionStates: number;
  readonly coReachableStates: number | null;
  readonly softLockStates: number | null;
  readonly affordanceFailureStates: number;
  readonly witness: readonly QuestEvent[] | null;
  readonly shortestSoftLock: readonly QuestEvent[] | null;
  readonly errors: readonly QuestSolveError[];
}

interface SearchNode {
  readonly id: string;
  readonly snapshot: QuestSnapshot;
  readonly parent: { readonly node: SearchNode; readonly event: QuestEvent } | null;
}

function stateKey(state: QuestState): string {
  // Membership arrays in the reducer are sorted. Chart value is derived from context.
  // Daily state and PRNG position cannot affect a QF02 trigger, effect, guard, or affordance.
  return JSON.stringify([
    state.roomId, state.spawnId, state.quests, state.heldPropIds, state.lockedDoorIds,
    state.trueFlags, state.taughtVocabIds, state.dialogue,
  ]);
}

function traceTo(node: SearchNode): QuestEvent[] {
  const trace: QuestEvent[] = [];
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
  const visited = new Map([[stateKey(initial.snapshot.context), initial]]);
  const nodes = [initial];
  const completions: SearchNode[] = [];
  let firstAffordance: { readonly node: SearchNode; readonly issues: readonly string[] } | null = null;
  let affordanceFailureStates = 0;
  let budgetTrace: readonly QuestEvent[] | null = null;
  let unverifiedTrace: readonly QuestEvent[] | null = null;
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
    const currentKey = stateKey(node.snapshot.context);
    for (const { event, anchors } of compiled.enabledActions(node.snapshot)) {
      const snapshot = compiled.step(node.snapshot, event);
      const key = stateKey(snapshot.context);
      if (key === currentKey) continue;
      for (const anchor of anchors) {
        if (anchor.walkable !== undefined) continue;
        unverifiedAnchors.add(anchor);
        unverifiedTrace ??= [...traceTo(node), event];
      }
      let next = visited.get(key);
      if (next === undefined) {
        if (nodes.length >= maxStates) {
          budgetTrace ??= [...traceTo(node), event];
          continue;
        }
        next = { id: String(nodes.length), snapshot, parent: { node, event } };
        visited.set(key, next);
        graph.addNode(next.id);
        nodes.push(next);
      }
      if (!graph.hasDirectedEdge(node.id, next.id)) {
        graph.addDirectedEdgeWithKey(`${node.id}/${next.id}`, node.id, next.id);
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
