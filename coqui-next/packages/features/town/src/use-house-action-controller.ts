import type { TownActionEvent } from '@coqui/contracts';
import type { FamilyHouseStep } from '@coqui/world';
import { useCallback, useEffect, useMemo, useRef, useState, type RefObject } from 'react';
import {
  planFamilyHouseActions,
  type FamilyHouseActionName,
  type HouseActionDirective,
  type HouseActionTransitionContext,
} from './house-actions.ts';
import type { StageViewHandle } from './stage-view.tsx';

export interface UseHouseActionControllerOptions {
  readonly stageHandleRef: RefObject<StageViewHandle | null>;
  readonly activeRoomId: string | null;
  readonly running: boolean;
}

export interface HouseActionController {
  readonly isFollowUpGated: boolean;
  readonly activeActionItemIds: ReadonlySet<string>;
  readonly transientVesselIds: ReadonlySet<string>;
  readonly recordAcceptedTransition: (context: HouseActionTransitionContext) => void;
  readonly handleActionEvent: (event: TownActionEvent) => void;
  readonly cancelAll: () => void;
}

interface PendingActionBatch {
  readonly releaseSustainedKeys: readonly string[];
  readonly directives: readonly HouseActionDirective[];
}

interface TrackedActionItems {
  readonly requiredItemIds: readonly string[];
  readonly transientItemIds: readonly string[];
}

const EMPTY_STRING_SET: ReadonlySet<string> = new Set<string>();
const HOUSE_ACTION_GATE_TIMEOUT_MS = 4500;

function buildSetFromTracked(
  tracked: ReadonlyMap<string, TrackedActionItems>,
  pick: (entry: TrackedActionItems) => readonly string[],
): ReadonlySet<string> {
  if (tracked.size === 0) return EMPTY_STRING_SET;
  const next = new Set<string>();
  for (const entry of tracked.values()) {
    for (const id of pick(entry)) next.add(id);
  }
  return next.size === 0 ? EMPTY_STRING_SET : next;
}

function setsEqual(left: ReadonlySet<string>, right: ReadonlySet<string>): boolean {
  if (left === right) return true;
  if (left.size !== right.size) return false;
  for (const value of left) {
    if (!right.has(value)) return false;
  }
  return true;
}

/**
 * Coordinates Family House action execution with `StageView` post-commit, tracks sustained poses,
 * protects active vessels from being hidden mid-action, and gates `q6DrinkWater` follow-up beats.
 */
export function useHouseActionController({
  stageHandleRef,
  activeRoomId,
  running,
}: UseHouseActionControllerOptions): HouseActionController {
  const mountedRef = useRef(true);
  const activeRoomIdRef = useRef(activeRoomId);
  activeRoomIdRef.current = activeRoomId;
  const prevRoomRef = useRef(activeRoomId);

  const actionSeqRef = useRef(0);
  const pendingQueueRef = useRef<PendingActionBatch[]>([]);
  const activeItemsByActionRef = useRef(new Map<string, TrackedActionItems>());
  const sustainedByActorRef = useRef(new Map<string, string>());
  const blockingActionIdRef = useRef<string | null>(null);

  const [queueTick, setQueueTick] = useState(0);
  const [blockingActionId, setBlockingActionId] = useState<string | null>(null);
  const [activeActionItemIds, setActiveActionItemIds] =
    useState<ReadonlySet<string>>(EMPTY_STRING_SET);
  const [transientVesselIds, setTransientVesselIds] =
    useState<ReadonlySet<string>>(EMPTY_STRING_SET);

  const syncItemSets = useCallback(() => {
    if (!mountedRef.current) return;
    const nextActive = buildSetFromTracked(
      activeItemsByActionRef.current,
      (entry) => entry.requiredItemIds,
    );
    const nextTransient = buildSetFromTracked(
      activeItemsByActionRef.current,
      (entry) => entry.transientItemIds,
    );
    setActiveActionItemIds((prev) => (setsEqual(prev, nextActive) ? prev : nextActive));
    setTransientVesselIds((prev) => (setsEqual(prev, nextTransient) ? prev : nextTransient));
  }, []);

  const clearBlocking = useCallback((onlyIfActionId?: string) => {
    if (
      onlyIfActionId !== undefined &&
      blockingActionIdRef.current !== onlyIfActionId
    ) {
      return;
    }
    if (blockingActionIdRef.current === null) return;
    blockingActionIdRef.current = null;
    if (mountedRef.current) {
      setBlockingActionId((prev) => (prev === null ? prev : null));
    }
  }, []);

  const cancelAll = useCallback(() => {
    pendingQueueRef.current = [];
    activeItemsByActionRef.current.clear();
    sustainedByActorRef.current.clear();
    blockingActionIdRef.current = null;
    if (mountedRef.current) {
      setBlockingActionId((prev) => (prev === null ? prev : null));
      setActiveActionItemIds((prev) => (prev.size === 0 ? prev : EMPTY_STRING_SET));
      setTransientVesselIds((prev) => (prev.size === 0 ? prev : EMPTY_STRING_SET));
    }
    stageHandleRef.current?.cancelAllActions();
  }, [stageHandleRef]);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      cancelAll();
    };
  }, [cancelAll]);

  useEffect(() => {
    if (prevRoomRef.current !== activeRoomId) {
      prevRoomRef.current = activeRoomId;
      cancelAll();
    }
  }, [activeRoomId, cancelAll]);

  useEffect(() => {
    if (!running) {
      cancelAll();
    }
  }, [running, cancelAll]);

  useEffect(() => {
    if (blockingActionId === null) return undefined;
    const actionId = blockingActionId;
    const timer = setTimeout(() => {
      clearBlocking(actionId);
    }, HOUSE_ACTION_GATE_TIMEOUT_MS);
    return () => {
      clearTimeout(timer);
    };
  }, [blockingActionId, clearBlocking]);

  const nextActionId = useCallback(
    (action: FamilyHouseActionName, step: FamilyHouseStep): string => {
      actionSeqRef.current += 1;
      return `fh-${step}-${action}-${String(actionSeqRef.current)}`;
    },
    [],
  );

  const recordAcceptedTransition = useCallback(
    (context: HouseActionTransitionContext): void => {
      const support = stageHandleRef.current?.actionSupport() ?? null;
      if (support === null) return;

      const plan = planFamilyHouseActions(context, nextActionId);
      if (plan.releaseSustainedKeys.length === 0 && plan.start.length === 0) return;

      pendingQueueRef.current.push({
        releaseSustainedKeys: plan.releaseSustainedKeys,
        directives: plan.start,
      });

      for (const directive of plan.start) {
        const { actionId } = directive.request;
        activeItemsByActionRef.current.set(actionId, {
          requiredItemIds: directive.requiredItemIds,
          transientItemIds: directive.transientItemIds,
        });
        if (directive.gateFollowUp) {
          blockingActionIdRef.current = actionId;
          setBlockingActionId(actionId);
        }
      }
      syncItemSets();
      setQueueTick((tick) => tick + 1);
    },
    [nextActionId, stageHandleRef, syncItemSets],
  );

  const handleActionEvent = useCallback(
    (event: TownActionEvent): void => {
      if (event.type !== 'ended' && event.type !== 'rejected') return;
      activeItemsByActionRef.current.delete(event.actionId);
      for (const [key, trackedId] of sustainedByActorRef.current) {
        if (trackedId === event.actionId) {
          sustainedByActorRef.current.delete(key);
        }
      }
      syncItemSets();
      clearBlocking(event.actionId);
    },
    [clearBlocking, syncItemSets],
  );

  // Runs after StageView's useLayoutEffect has called stage.apply(stageSnapshot).
  useEffect(() => {
    if (!running || pendingQueueRef.current.length === 0) return;
    const handle = stageHandleRef.current;
    if (handle === null || handle.actionSupport() === null) {
      pendingQueueRef.current = [];
      activeItemsByActionRef.current.clear();
      clearBlocking();
      syncItemSets();
      return;
    }

    const batches = pendingQueueRef.current;
    pendingQueueRef.current = [];
    for (const batch of batches) {
      for (const key of batch.releaseSustainedKeys) {
        const sustainedId = sustainedByActorRef.current.get(key);
        if (sustainedId !== undefined) {
          sustainedByActorRef.current.delete(key);
          handle.releaseAction(sustainedId);
        }
      }
      for (const directive of batch.directives) {
        const { actionId, roomId } = directive.request;
        if (roomId !== activeRoomIdRef.current) {
          activeItemsByActionRef.current.delete(actionId);
          clearBlocking(actionId);
          continue;
        }
        const started = handle.startAction(directive.request);
        if (!started) {
          activeItemsByActionRef.current.delete(actionId);
          clearBlocking(actionId);
        } else if (
          directive.sustainedKey !== null &&
          activeItemsByActionRef.current.has(actionId)
        ) {
          sustainedByActorRef.current.set(directive.sustainedKey, actionId);
        }
      }
    }
    syncItemSets();
  }, [queueTick, activeRoomId, running, stageHandleRef, clearBlocking, syncItemSets]);

  return useMemo(
    () => ({
      isFollowUpGated: blockingActionId !== null,
      activeActionItemIds,
      transientVesselIds,
      recordAcceptedTransition,
      handleActionEvent,
      cancelAll,
    }),
    [
      blockingActionId,
      activeActionItemIds,
      transientVesselIds,
      recordAcceptedTransition,
      handleActionEvent,
      cancelAll,
    ],
  );
}
