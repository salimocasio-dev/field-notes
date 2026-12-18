import type { TownStageSnapshot } from '@coqui/contracts';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  familyHouseHeldHiddenStageIds,
  familyHouseHeldSourceStageIds,
} from './family-house-targets.ts';
import type { StageHandsChange } from './stage-view.tsx';

/**
 * A drink the learner carries is drawn in their hand by the stage, and the stage forgets it
 * whenever its hands are emptied: a new stage (back from the town map, the app opened again), a
 * drawing surface that came back, another room. The save still says the drink is held, so the room
 * keeps track here of whether the stage shows it. The glass leaves the table only once it does, so
 * it is never gone from both the hand and the table.
 */

/**
 * What is known of the stage's hands. `epoch` goes up each time they are emptied behind the room's
 * back (a new stage, a drawing surface that came back); `canHold` is null until a stage is up, then
 * whether it can put a thing in a hand at all; `drawnSceneId` is the scene the stage has finished
 * drawing (a hand and a glass can only be joined in a scene that is there).
 */
interface StageHands {
  readonly epoch: number;
  readonly canHold: boolean | null;
  readonly drawnSceneId: string | null;
}

/** Whether the drink the learner carries is in their hand on the stage, and since which hands. */
interface CarriedDrink {
  readonly handsKey: string;
  readonly heldPropId: string | null;
  readonly inHand: boolean;
}

export interface CarriedDrinkView {
  /** What the stage is told not to draw: what is held, and its table glass once it is in the hand. */
  readonly hiddenItemIds: ReadonlySet<string>;
  /** For the stage view: the stage's hands were emptied, or it drew another scene. */
  readonly onStageHands: (change: StageHandsChange) => void;
  /** For the action controller: the stage took the glass named back into the hand. */
  readonly onCarriedDrinkRestored: (tableItemId: string) => void;
  /** What `useCarriedDrinkRestore` goes by. */
  readonly restore: {
    /** The stage is up and can hold a thing, and the carried drink is not in the hand on it. */
    readonly wanted: boolean;
    /** The hands that would take it: asked once for each. */
    readonly handsKey: string;
    readonly drawnSceneId: string | null;
    /** The stage ids of the table glass the carried drink came from. */
    readonly tableItemIds: ReadonlySet<string>;
  };
}

export function useCarriedDrink(
  activeRoomId: string | null,
  heldPropId: string | null,
): CarriedDrinkView {
  const [stageHands, setStageHands] = useState<StageHands>({
    epoch: 0,
    canHold: null,
    drawnSceneId: null,
  });
  const onStageHands = useCallback((change: StageHandsChange): void => {
    setStageHands((prev) =>
      change.kind === 'drawn'
        ? prev.drawnSceneId === change.sceneId
          ? prev
          : { ...prev, drawnSceneId: change.sceneId }
        : {
            epoch: prev.epoch + 1,
            canHold: change.canHold,
            drawnSceneId: change.sceneId ?? prev.drawnSceneId,
          },
    );
  }, []);
  // Another room is another scene: the stage has yet to draw it, and says so when it has.
  const [roomDrawnFor, setRoomDrawnFor] = useState(activeRoomId);
  if (roomDrawnFor !== activeRoomId) {
    setRoomDrawnFor(activeRoomId);
    setStageHands((prev) => (prev.drawnSceneId === null ? prev : { ...prev, drawnSceneId: null }));
  }

  const handsKey = `${String(stageHands.epoch)}|${activeRoomId ?? ''}`;
  const [carriedDrink, setCarriedDrink] = useState<CarriedDrink>({
    handsKey,
    heldPropId,
    inHand: false,
  });
  if (carriedDrink.handsKey !== handsKey || carriedDrink.heldPropId !== heldPropId) {
    // Picked up with these same hands: the pick-up itself puts it in the hand. Held from before
    // (other hands, another visit): it is not in the hand until the stage is asked to show it.
    setCarriedDrink({
      handsKey,
      heldPropId,
      inHand: carriedDrink.handsKey === handsKey && heldPropId !== null,
    });
  }
  const heldSourceIds = useMemo(
    () => familyHouseHeldSourceStageIds(activeRoomId, heldPropId),
    [activeRoomId, heldPropId],
  );
  const heldSourceIdsRef = useRef(heldSourceIds);
  heldSourceIdsRef.current = heldSourceIds;
  const onCarriedDrinkRestored = useCallback((tableItemId: string): void => {
    if (!heldSourceIdsRef.current.has(tableItemId)) return;
    setCarriedDrink((prev) => (prev.inHand ? prev : { ...prev, inHand: true }));
  }, []);

  // What is in the learner's hand is not also drawn where it was picked up from. A drink the stage
  // does not show in the hand yet stays on the table. A stage that can put nothing in a hand has
  // only the table to say it with: there the glass is taken off it.
  const tableCopyStays =
    heldSourceIds.size > 0 && !carriedDrink.inHand && stageHands.canHold !== false;
  const hiddenItemIds = useMemo(() => {
    const hidden = familyHouseHeldHiddenStageIds(activeRoomId, heldPropId);
    if (!tableCopyStays) return hidden;
    return new Set([...hidden].filter((id) => !heldSourceIds.has(id)));
  }, [activeRoomId, heldPropId, heldSourceIds, tableCopyStays]);

  const restore = useMemo(
    () => ({
      wanted: tableCopyStays && stageHands.canHold === true,
      handsKey,
      drawnSceneId: stageHands.drawnSceneId,
      tableItemIds: heldSourceIds,
    }),
    [handsKey, heldSourceIds, stageHands.canHold, stageHands.drawnSceneId, tableCopyStays],
  );
  return { hiddenItemIds, onStageHands, onCarriedDrinkRestored, restore };
}

/**
 * Asks the stage to put the carried drink back in the learner's hand when it is not there: once
 * for each set of hands, and again each time the screen runs again. A stage that says no leaves
 * the glass on the table, and is not asked over and over.
 */
export function useCarriedDrinkRestore(
  { restore }: CarriedDrinkView,
  activeRoomId: string | null,
  running: boolean,
  stageSnapshot: TownStageSnapshot,
  restoreCarriedDrink: (roomId: string, tableItemId: string) => void,
): void {
  // The glass the carried drink came from, as this room's stage draws it; null where the room has
  // no such glass (the drink was carried in from the porch).
  const tableItemId = useMemo(
    () => stageSnapshot.items.find((item) => restore.tableItemIds.has(item.id))?.id ?? null,
    [restore.tableItemIds, stageSnapshot.items],
  );
  const askedRef = useRef<string | null>(null);
  const sceneId = stageSnapshot.sceneId;
  useEffect(() => {
    if (!running) {
      askedRef.current = null;
      return;
    }
    if (
      !restore.wanted ||
      // Another room is still being drawn: its glass and the learner are not there to be joined.
      restore.drawnSceneId !== sceneId ||
      activeRoomId === null ||
      tableItemId === null
    ) {
      return;
    }
    const ask = `${restore.handsKey}|${tableItemId}`;
    if (askedRef.current === ask) return;
    askedRef.current = ask;
    restoreCarriedDrink(activeRoomId, tableItemId);
  }, [activeRoomId, restore, restoreCarriedDrink, running, sceneId, tableItemId]);
}
