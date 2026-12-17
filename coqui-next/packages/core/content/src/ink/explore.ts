// Choice traversal adapted from inkcheck v0.1.0, src/explore.ts, by Daniel Strader.
// Upstream commit fb44654b56451f34845a6ca1d9705b90183cea87. See LICENSE.inkcheck.
import { InkList, type Story } from 'inkjs/full';
import { ErrorType } from 'inkjs/engine/Error';
import type { AuthoredKnot, InkSourceMap, QueryReference } from './source';
import { checkInkTag } from './tags';
import type { InkChoiceStep, InkDiagnostic, InkExplorationLimits, InkLocation, InkWorldHost } from './types';
import { bindInkWorld, type InkWorld } from './world';

export const DEFAULT_LIMITS: InkExplorationLimits = {
  maxStates: 500,
  maxDepth: 30,
  maxStepsPerState: 10_000,
};

interface Snapshot {
  readonly props: readonly string[];
  readonly doors: readonly string[];
}

interface Frame {
  readonly stateJson: string;
  readonly worldState: Snapshot;
  readonly trail: readonly InkChoiceStep[];
  readonly offered: readonly { readonly choice: InkChoiceStep; readonly location: InkLocation }[];
}

interface ExploreInput {
  readonly story: Story;
  readonly world: InkWorld;
  readonly knots: readonly AuthoredKnot[];
  readonly queries: readonly QueryReference[];
  readonly choiceLocations: ReadonlyMap<string, InkLocation>;
  readonly sourceMap: InkSourceMap;
  readonly limits: InkExplorationLimits;
  readonly diagnostics: InkDiagnostic[];
}

class InkStepLimit extends Error {}

function worldSimulation() {
  let props = new Set<string>();
  let doors = new Set<string>();
  const host: InkWorldHost = {
    holdingProp: (id) => props.has(id),
    doorUnlocked: (id) => doors.has(id),
    giveProp: (id) => { props.add(id); },
    takeProp: (id) => { props.delete(id); },
    unlockDoor: (id) => { doors.add(id); },
    lockDoor: (id) => { doors.delete(id); },
    teachVocab: () => {},
  };
  return {
    host,
    save: (): Snapshot => ({ props: [...props].sort(), doors: [...doors].sort() }),
    load(snapshot: Snapshot) {
      props = new Set(snapshot.props);
      doors = new Set(snapshot.doors);
    },
  };
}

function* initialWorlds(queries: readonly QueryReference[]): Generator<Snapshot> {
  // Generate host states lazily so their total is subject to the same exploration budget.
  const flags = queries.map(() => false);
  for (;;) {
    const first: Record<QueryReference['kind'], string[]> = { props: [], doors: [] };
    queries.forEach(({ kind, id }, index) => {
      if (flags[index]) first[kind].push(id);
    });
    yield first;
    const index = flags.indexOf(false);
    if (index < 0) return;
    flags.fill(false, 0, index);
    flags[index] = true;
  }
}

export function exploreInk({
  story, world, knots, queries, choiceLocations, sourceMap, limits, diagnostics,
}: ExploreInput) {
  const simulation = worldSimulation();
  bindInkWorld(story, InkList, world, simulation.host);
  story.state.storySeed = 1765;
  story.state.previousRandom = 0;
  const initialState = story.state.ToJson();
  const visited = new Set<string>();
  const seen = new Set<string>();
  let statesExplored = 0;
  let endings = 0;
  let branching = false;
  let truncated = false;
  let steps = 0;
  let path: readonly InkChoiceStep[] = [];
  let at = sourceMap.start;
  let currentSymbol = 'story';
  let frames: Frame[] = [];
  const initialDiagnostics = diagnostics.length;
  const hasDiagnostics = () => diagnostics.length > initialDiagnostics;

  const step = story.Step.bind(story);
  story.Step = () => {
    at = sourceMap.location(story.currentDebugMetadata) ?? at;
    currentSymbol = story.state.currentPathString ?? currentSymbol;
    if (++steps > limits.maxStepsPerState) {
      throw new InkStepLimit(`Exceeded ${String(limits.maxStepsPerState)} Ink steps before the next choice or ending.`);
    }
    step();
  };

  function report(code: string, message: string, location = at, symbol = currentSymbol): void {
    diagnostics.push({ ...location, code, symbol, message, choices: path });
  }

  story.onError = (raw, type) => {
    const detail = sourceMap.message(raw);
    report(type === ErrorType.Error ? 'ink-runtime' : 'ink-runtime-warning', detail.message, detail.location ?? at);
  };

  function validateTags(tags: readonly string[] | null, location: InkLocation): void {
    for (const tag of tags ?? []) {
      for (const problem of checkInkTag(world, tag)) {
        report('ink-runtime-tag', problem.message, location, problem.symbol);
      }
    }
  }

  function continueToChoice(): void {
    statesExplored += 1;
    while (story.canContinue && !hasDiagnostics()) {
      story.Continue();
      validateTags(story.currentTags, sourceMap.location(story.currentDebugMetadata) ?? at);
    }
    for (const knot of knots) {
      if (!visited.has(knot.name) && (story.state.VisitCountAtPathString(knot.name) ?? 0) > 0) {
        visited.add(knot.name);
      }
    }
    if (hasDiagnostics()) return;

    const offered = story.currentChoices;
    const indexedChoices = offered.map((choice) => {
      const location = choiceLocations.get(choice.sourcePath) ?? at;
      validateTags(choice.tags, location);
      return { choice: { index: choice.index, text: choice.text }, location };
    });
    if (hasDiagnostics()) return;
    if (offered.length === 0) {
      endings += 1;
      return;
    }
    branching ||= offered.length > 1;
    const stateJson = story.state.ToJson();
    const worldState = simulation.save();
    // Preserve all counters, RNG, call stacks and indexed choices, along with host state.
    const key = JSON.stringify([stateJson, worldState]);
    if (seen.has(key)) return;
    seen.add(key);
    if (path.length >= limits.maxDepth) {
      truncated = true;
      report('ink-limit', `Choice depth exceeds the limit of ${String(limits.maxDepth)}.`);
      return;
    }
    frames.push({ stateJson, worldState, trail: path, offered: indexedChoices });
  }

  function restore(stateJson: string, worldState: Snapshot, next: readonly InkChoiceStep[], location: InkLocation): boolean {
    path = next;
    at = location;
    steps = 0;
    currentSymbol = 'story';
    if (statesExplored >= limits.maxStates) {
      truncated = true;
      report('ink-limit', `Exploration exceeds the limit of ${String(limits.maxStates)} states.`);
      return false;
    }
    story.state.LoadJson(stateJson);
    simulation.load(worldState);
    return true;
  }

  try {
    outer: for (const worldState of initialWorlds(queries)) {
      if (!restore(initialState, worldState, [], sourceMap.start)) break;
      frames = [];
      continueToChoice();
      if (hasDiagnostics()) break;
      for (let head = 0; head < frames.length; head += 1) {
        const frame = frames[head];
        if (!frame) throw new Error('Missing Ink choice frame.');
        for (const { choice, location } of frame.offered) {
          if (!restore(frame.stateJson, frame.worldState, [...frame.trail, choice], location)) {
            break outer;
          }
          story.ChooseChoiceIndex(choice.index);
          continueToChoice();
          if (hasDiagnostics()) break outer;
        }
      }
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (error instanceof InkStepLimit) {
      truncated = true;
      report('ink-limit', message);
    } else {
      report('ink-runtime', message);
    }
  }

  const visitedKnots = knots.filter((knot) => visited.has(knot.name)).map((knot) => knot.name);
  const unvisitedKnots = knots.filter((knot) => !visited.has(knot.name));
  return { statesExplored, endings, branching, visitedKnots, unvisitedKnots, truncated };
}
