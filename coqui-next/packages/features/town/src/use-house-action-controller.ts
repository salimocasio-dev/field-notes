import type { TownActionActorRef, TownActionEvent } from '@coqui/contracts';
import type { FamilyHouseStep } from '@coqui/world';
import type { HandKeeping } from './family-house-targets.ts';
import { useCallback, useEffect, useMemo, useRef, useState, type RefObject } from 'react';
import {
  houseActionForStage,
  itemsTakenInPlayerHand,
  planCarriedDrinkRestore,
  planFamilyHouseActions,
  stageKeepsGlassInHand,
  type FamilyHouseActionName,
  type HouseActionDirective,
  type HouseActionTransitionContext,
} from './house-actions.ts';
import type { StageViewHandle } from './stage-view.tsx';

export interface UseHouseActionControllerOptions {
  readonly stageHandleRef: RefObject<StageViewHandle | null>;
  readonly activeRoomId: string | null;
  readonly running: boolean;
  /**
   * The stage put the thing named in the learner's hand: they grabbed it, it was handed to them,
   * or the stage took a carried drink back there (see `restoreCarriedDrink`). It is no longer where
   * it was picked up from.
   */
  readonly onTakenInHand?: ((itemId: string) => void) | undefined;
  /**
   * An action that was to put these things in the learner's hand ended before it was done. The
   * stage puts a drink it held for such an action back on the table.
   */
  readonly onHandTransferCutShort?: ((itemIds: readonly string[]) => void) | undefined;
}

export interface HouseActionController {
  readonly isFollowUpGated: boolean;
  readonly activeActionItemIds: ReadonlySet<string>;
  readonly transientVesselIds: ReadonlySet<string>;
  readonly recordAcceptedTransition: (context: HouseActionTransitionContext) => void;
  readonly handleActionEvent: (event: TownActionEvent) => void;
  readonly cancelAll: () => void;
  /**
   * Asks the stage to show, in the learner's hand, the drink they already carry. `tableItemId` is
   * the glass on the table it was picked up from, which must still be drawn there. Answers through
   * `onTakenInHand` once the stage holds it; a stage that will not leaves it on the table.
   * `keeping` is how the stage has the thing in the hand after that (`HandKeeping`). `kept`, the
   * default: for good from the moment it takes it. `keptOnceOver`: for good once the action is
   * over; `onHandTransferCutShort` says if it was cut short, and the hand is empty again. `held`:
   * only while the action lasts, so it is made to last, and `onHandTransferCutShort` says when it
   * is over.
   */
  readonly restoreCarriedDrink: (
    roomId: string,
    tableItemId: string,
    keeping?: HandKeeping,
  ) => void;
  /**
   * Whether an action waiting or playing is still to put one of these things in the learner's
   * hand (a pick-up before its grab, a hand-over to them). Read when asked: it is true from the
   * moment the story step is taken, before the screen is drawn again.
   */
  readonly hasPendingHandTransfer: (itemIds: ReadonlySet<string>) => boolean;
  /** Goes up whenever such an action is over, whichever way it ended. */
  readonly handTransfersSettled: number;
}

interface PendingActionBatch {
  readonly releaseSustainedKeys: readonly string[];
  readonly directives: readonly HouseActionDirective[];
}

interface TrackedActionItems {
  readonly requiredItemIds: readonly string[];
  readonly transientItemIds: readonly string[];
  /** What the action is to put in the learner's hand (see `itemsTakenInPlayerHand`). */
  readonly handItemIds: readonly string[];
}

const NO_ITEM_IDS: readonly string[] = [];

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

function isPlayerRef(ref: TownActionActorRef | null): boolean {
  return ref !== null && ref.kind === 'actor' && ref.id === 'player';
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
  onTakenInHand,
  onHandTransferCutShort,
}: UseHouseActionControllerOptions): HouseActionController {
  const mountedRef = useRef(true);
  const onTakenInHandRef = useRef(onTakenInHand);
  onTakenInHandRef.current = onTakenInHand;
  const onHandTransferCutShortRef = useRef(onHandTransferCutShort);
  onHandTransferCutShortRef.current = onHandTransferCutShort;
  const activeRoomIdRef = useRef(activeRoomId);
  activeRoomIdRef.current = activeRoomId;
  const prevRoomRef = useRef(activeRoomId);

  const actionSeqRef = useRef(0);
  const pendingQueueRef = useRef<PendingActionBatch[]>([]);
  const activeItemsByActionRef = useRef(new Map<string, TrackedActionItems>());
  const sustainedByActorRef = useRef(new Map<string, string>());
  const blockingActionIdRef = useRef<string | null>(null);
  /**
   * Restores the stage has not answered yet, by action id: the glass each is to put in the hand.
   * One whose glass is in the hand for good only once its action is over, or only while it lasts
   * (`untilOver`, see `restoreCarriedDrink`), stays here until that action is over.
   */
  const restoresRef = useRef(
    new Map<string, { readonly itemId: string; readonly untilOver: boolean }>(),
  );

  const [queueTick, setQueueTick] = useState(0);
  const [handTransfersSettled, setHandTransfersSettled] = useState(0);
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

  /**
   * Stops keeping track of an action that is over or was never started. `cutShort` says it did not
   * run to its end: what it was to put in the learner's hand is not there (the stage puts a drink
   * back on the table when the action that held it is cut short).
   */
  const forgetAction = useCallback((actionId: string, cutShort: boolean): void => {
    const tracked = activeItemsByActionRef.current.get(actionId);
    activeItemsByActionRef.current.delete(actionId);
    restoresRef.current.delete(actionId);
    if (tracked === undefined || tracked.handItemIds.length === 0 || !mountedRef.current) return;
    if (cutShort) onHandTransferCutShortRef.current?.(tracked.handItemIds);
    setHandTransfersSettled((count) => count + 1);
  }, []);

  const hasPendingHandTransfer = useCallback((itemIds: ReadonlySet<string>): boolean => {
    for (const tracked of activeItemsByActionRef.current.values()) {
      if (tracked.handItemIds.some((id) => itemIds.has(id))) return true;
    }
    return false;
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
    for (const actionId of [...activeItemsByActionRef.current.keys()]) forgetAction(actionId, true);
    sustainedByActorRef.current.clear();
    restoresRef.current.clear();
    blockingActionIdRef.current = null;
    if (mountedRef.current) {
      setBlockingActionId((prev) => (prev === null ? prev : null));
      setActiveActionItemIds((prev) => (prev.size === 0 ? prev : EMPTY_STRING_SET));
      setTransientVesselIds((prev) => (prev.size === 0 ? prev : EMPTY_STRING_SET));
    }
    stageHandleRef.current?.cancelAllActions();
  }, [forgetAction, stageHandleRef]);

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

      const plan = planFamilyHouseActions(context, nextActionId, {
        keepsGlassInHand: stageKeepsGlassInHand(support),
      });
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
          handItemIds: itemsTakenInPlayerHand(directive.request),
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

  const restoreCarriedDrink = useCallback(
    (roomId: string, tableItemId: string, keeping: HandKeeping = 'kept'): void => {
      if ((stageHandleRef.current?.actionSupport() ?? null) === null) return;
      actionSeqRef.current += 1;
      const actionId = `fh-carry-${String(actionSeqRef.current)}`;
      const directive = planCarriedDrinkRestore(roomId, tableItemId, actionId, keeping === 'held');
      if (directive === null) return;
      pendingQueueRef.current.push({ releaseSustainedKeys: [], directives: [directive] });
      // Until the stage has it in the hand, the glass stays drawn on the table. A thing the stage
      // does not keep from the moment it takes it stays with its action to the end: only then is
      // it known whether the hand still has it.
      const untilOver = keeping !== 'kept';
      activeItemsByActionRef.current.set(actionId, {
        requiredItemIds: directive.requiredItemIds,
        transientItemIds: directive.transientItemIds,
        handItemIds: untilOver ? [tableItemId] : NO_ITEM_IDS,
      });
      restoresRef.current.set(actionId, { itemId: tableItemId, untilOver });
      syncItemSets();
      setQueueTick((tick) => tick + 1);
    },
    [stageHandleRef, syncItemSets],
  );

  const handleActionEvent = useCallback(
    (event: TownActionEvent): void => {
      if (event.type === 'accepted') {
        // The vessel is in the hand from the moment the action is accepted. The table glass is let
        // go of here, not when the action ends: once it is hidden the stage ends the action and
        // keeps the glass in the hand, so no reach is played for a drink already picked up.
        const restore = restoresRef.current.get(event.actionId);
        if (restore === undefined) return;
        // Any other thing is different: it is in the hand only while its action lasts, or for
        // good only once that action has run to its end. So the action is kept (and the thing
        // kept drawn for it) until the stage says it is over, and how.
        if (!restore.untilOver) {
          forgetAction(event.actionId, false);
          syncItemSets();
        }
        onTakenInHandRef.current?.(restore.itemId);
        return;
      }
      if (event.type === 'contact') {
        // The hand closed on it: a grab of the learner's own, or someone's hand-over to them. This
        // and nothing earlier is when the thing leaves where it was.
        const taken =
          event.prop !== null &&
          ((event.effect === 'grab' && isPlayerRef(event.from)) ||
            (event.effect === 'handOff' && isPlayerRef(event.to)));
        if (taken) onTakenInHandRef.current?.(event.prop.id);
        return;
      }
      if (event.type !== 'ended' && event.type !== 'rejected') return;
      forgetAction(event.actionId, event.type === 'rejected' || event.outcome !== 'finished');
      for (const [key, trackedId] of sustainedByActorRef.current) {
        if (trackedId === event.actionId) {
          sustainedByActorRef.current.delete(key);
        }
      }
      syncItemSets();
      clearBlocking(event.actionId);
    },
    [clearBlocking, forgetAction, syncItemSets],
  );

  // Runs after StageView's useLayoutEffect has called stage.apply(stageSnapshot).
  useEffect(() => {
    if (!running || pendingQueueRef.current.length === 0) return;
    const handle = stageHandleRef.current;
    if (handle === null || handle.actionSupport() === null) {
      pendingQueueRef.current = [];
      for (const id of [...activeItemsByActionRef.current.keys()]) forgetAction(id, true);
      restoresRef.current.clear();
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
          forgetAction(actionId, true);
          clearBlocking(actionId);
          continue;
        }
        const support = handle.actionSupport();
        const started = handle.startAction(
          support === null ? directive.request : houseActionForStage(directive.request, support),
          // A glass shown back in the hand that the stage keeps only once this is over.
          restoresRef.current.get(actionId)?.untilOver === true,
        );
        if (!started) {
          forgetAction(actionId, true);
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
  }, [queueTick, activeRoomId, running, stageHandleRef, clearBlocking, forgetAction, syncItemSets]);

  return useMemo(
    () => ({
      isFollowUpGated: blockingActionId !== null,
      activeActionItemIds,
      transientVesselIds,
      recordAcceptedTransition,
      handleActionEvent,
      cancelAll,
      restoreCarriedDrink,
      hasPendingHandTransfer,
      handTransfersSettled,
    }),
    [
      blockingActionId,
      activeActionItemIds,
      transientVesselIds,
      recordAcceptedTransition,
      handleActionEvent,
      cancelAll,
      restoreCarriedDrink,
      hasPendingHandTransfer,
      handTransfersSettled,
    ],
  );
}
