import type { TownStageSnapshot } from '@coqui/contracts';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  familyHouseHeldHiddenStageIds,
  familyHouseHeldKeeping,
  familyHouseHeldSourceStageIds,
  type EmptyGlassSource,
  type HandKeeping,
} from './family-house-targets.ts';
import type { StageHandsChange } from './stage-view.tsx';

/**
 * A drink the learner carries is drawn in their hand by the stage. The save says a drink is held
 * the moment the story gives it; the stage holds it only once a hand really closed on it: the grab
 * of a pick-up, someone handing it over, or the stage being asked to show it there. The story can
 * give a drink with no action at all (a line that ends), and a pick-up can be cut short before the
 * grab. The stage also forgets what it held whenever its hands are emptied: a new stage (back from
 * the town map, the app opened again), a drawing surface that came back, another room.
 *
 * So the room keeps track here of whether the stage shows the drink in the hand. The glass leaves
 * the table only once it does, so it is never gone from both the hand and the table.
 *
 * The empty glass of Quest 7 is carried too. A stage that carries the porch's glasses
 * (`stageKeepsGlassInHand`) keeps it in the hand by itself, like a full one: its pick-up ends
 * after the grab, and the glass is in the hand through every walk until the put-down takes it to
 * the table. One thing differs from a full glass: such a stage keeps the empty one only once the
 * action that put it in the hand is over. Cut short before then (the learner walks off mid-reach),
 * the glass is back where it was, drawn there, and the stage is asked again when they stand. That
 * is only a reach cut short before the grab: once the hand has closed, what the learner asks for
 * waits the few frames until the action is over (`HandClosingWait`, in the stage view). It is
 * held for nobody else: Papi's empty glass from the living room (Quest 11) has the same name in
 * the hand, and is not the porch's wherever it is carried (`emptyGlassFrom`).
 *
 * A stage that does not carry it has the empty glass in the hand only while an action holds it
 * there. So its pick-up holds it (see `PLAYER_HAND_HOLD_KEY`), a walk ends that hold, and the
 * stage is asked to hold it again when the learner stands still. Once a hand has closed on it, it
 * is with the learner and is not drawn back on the chair it was picked up from: between holds (a
 * few steps of walking) such a stage cannot draw it at all, and the put-down takes it from the
 * hand to the table.
 */

/**
 * What is known of the stage's hands. `epoch` goes up each time they are emptied behind the room's
 * back (a new stage, a drawing surface that came back); `canHold` is null until a stage is up, then
 * whether it can put a thing in a hand at all; `carriesGlass` is whether it keeps the porch's empty
 * glass in the hand by itself; `drawnSceneId` is the scene the stage has finished drawing (a hand
 * and a glass can only be joined in a scene that is there).
 */
interface StageHands {
  readonly epoch: number;
  readonly canHold: boolean | null;
  readonly carriesGlass: boolean;
  readonly drawnSceneId: string | null;
}

/**
 * Whether the drink the learner carries is in their hand on the stage, and since which hands.
 * `carry` counts the times something came to be carried, or the hands changed under it.
 */
interface CarriedDrink {
  readonly handsKey: string;
  readonly heldPropId: string | null;
  readonly inHand: boolean;
  /** A hand closed on it on this stage at least once: it left the place it was picked up from. */
  readonly taken: boolean;
  readonly carry: number;
}

export interface CarriedDrinkView {
  /** What the stage is told not to draw: what is held, and its table glass once it is in the hand. */
  readonly hiddenItemIds: ReadonlySet<string>;
  /** For the stage view: the stage's hands were emptied, or it drew another scene. */
  readonly onStageHands: (change: StageHandsChange) => void;
  /** For the stage view: a walk of the learner's is over (they got there, or it was called off). */
  readonly onPlayerWalkEnd: () => void;
  /**
   * For the action controller: the stage put the thing named in the learner's hand (they grabbed
   * it, it was handed to them, or the stage was asked to show it there).
   */
  readonly onTakenInHand: (itemId: string) => void;
  /**
   * For the action controller: an action that was to put these things in the learner's hand was
   * cut short. The stage puts a drink it held for that action back on the table.
   */
  readonly onHandTransferCutShort: (itemIds: readonly string[]) => void;
  /** What `useCarriedDrinkRestore` goes by. */
  readonly restore: {
    /** The stage is up and can hold a thing, and the carried drink is not in the hand on it. */
    readonly wanted: boolean;
    /** What is carried, by which hands: the stage is asked once for each. */
    readonly askKey: string;
    readonly drawnSceneId: string | null;
    /** The stage ids of the table glass the carried drink came from. */
    readonly tableItemIds: ReadonlySet<string>;
    /** How the stage has this thing in the hand once it is there (see `HandKeeping`). */
    readonly keeping: HandKeeping;
    /** Goes up when a walk of the learner's ends: a reason to look again. */
    readonly walksEnded: number;
  };
}

/** What the save says is held now, and the stage ids of the table glass it came from. */
interface HeldNow {
  readonly heldPropId: string | null;
  readonly sourceIds: ReadonlySet<string>;
}

/** Whether a stage id stands for the thing carried: the table glass it came from, or its own id. */
function isCarried(held: HeldNow, itemId: string): boolean {
  return held.heldPropId !== null && (held.sourceIds.has(itemId) || held.heldPropId === itemId);
}

/**
 * `emptyGlassFrom` is which of the house's two empty glasses the save says is held
 * (`heldEmptyGlassSource`): only the porch's has a place on the porch to leave and a hand there to
 * be in.
 */
export function useCarriedDrink(
  activeRoomId: string | null,
  heldPropId: string | null,
  emptyGlassFrom: EmptyGlassSource,
): CarriedDrinkView {
  const [stageHands, setStageHands] = useState<StageHands>({
    epoch: 0,
    canHold: null,
    carriesGlass: false,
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
            carriesGlass: change.carriesGlass,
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
    taken: false,
    carry: 0,
  });
  if (carriedDrink.handsKey !== handsKey || carriedDrink.heldPropId !== heldPropId) {
    // The save saying a drink is held does not put it in the hand: the stage says when it is
    // there (`onTakenInHand`). Until then it is where the stage draws it, on the table.
    setCarriedDrink({
      handsKey,
      heldPropId,
      inHand: false,
      taken: false,
      carry: carriedDrink.carry + 1,
    });
  }
  // Whether the stage keeps what is held in the hand by itself (a full glass on any stage, the
  // empty glass on a stage that carries it), or only while an action holds it there.
  const keeping = familyHouseHeldKeeping(heldPropId, stageHands.carriesGlass);
  const staysInHand = keeping !== 'held';
  const keepingRef = useRef(keeping);
  keepingRef.current = keeping;
  const heldSourceIds = useMemo(
    () => familyHouseHeldSourceStageIds(activeRoomId, heldPropId, emptyGlassFrom),
    [activeRoomId, emptyGlassFrom, heldPropId],
  );
  const heldRef = useRef<HeldNow>({ heldPropId, sourceIds: heldSourceIds });
  heldRef.current = { heldPropId, sourceIds: heldSourceIds };
  const onTakenInHand = useCallback((itemId: string): void => {
    if (!isCarried(heldRef.current, itemId)) return;
    setCarriedDrink((prev) =>
      prev.inHand && prev.taken ? prev : { ...prev, inHand: true, taken: true },
    );
  }, []);
  const onHandTransferCutShort = useCallback((itemIds: readonly string[]): void => {
    if (!itemIds.some((itemId) => isCarried(heldRef.current, itemId))) return;
    setCarriedDrink((prev) => {
      if (!prev.inHand) return prev;
      // A thing the stage keeps whatever becomes of the action is asked for once. Any other is
      // asked for again (`carry`): its hold is over, or the action that was to leave it in the
      // hand never got to its end.
      return keepingRef.current === 'kept'
        ? { ...prev, inHand: false }
        : { ...prev, inHand: false, carry: prev.carry + 1 };
    });
  }, []);

  const [walksEnded, setWalksEnded] = useState(0);
  const onPlayerWalkEnd = useCallback((): void => {
    setWalksEnded((count) => count + 1);
  }, []);

  // What is in the learner's hand is not also drawn where it was picked up from. A drink the stage
  // does not show in the hand yet stays on the table. A stage that can put nothing in a hand has
  // only the table to say it with: there the glass is taken off it. A thing only an action holds
  // (the empty glass, on a stage that does not carry it) has left its place for good once a hand
  // closed on it: it is not put back there each time a hold ends.
  const leftItsPlace = staysInHand ? carriedDrink.inHand : carriedDrink.taken;
  const tableCopyStays = heldSourceIds.size > 0 && !leftItsPlace && stageHands.canHold !== false;
  const hiddenItemIds = useMemo(() => {
    const hidden = familyHouseHeldHiddenStageIds(activeRoomId, heldPropId, emptyGlassFrom);
    if (!tableCopyStays) return hidden;
    return new Set([...hidden].filter((id) => !heldSourceIds.has(id)));
  }, [activeRoomId, emptyGlassFrom, heldPropId, heldSourceIds, tableCopyStays]);

  const askKey = `${handsKey}|${String(carriedDrink.carry)}`;
  const notInHand = heldSourceIds.size > 0 && !carriedDrink.inHand;
  const restore = useMemo(
    () => ({
      wanted: notInHand && stageHands.canHold === true,
      askKey,
      drawnSceneId: stageHands.drawnSceneId,
      tableItemIds: heldSourceIds,
      keeping,
      walksEnded,
    }),
    [
      askKey,
      heldSourceIds,
      keeping,
      notInHand,
      stageHands.canHold,
      stageHands.drawnSceneId,
      walksEnded,
    ],
  );
  return {
    hiddenItemIds,
    onStageHands,
    onPlayerWalkEnd,
    onTakenInHand,
    onHandTransferCutShort,
    restore,
  };
}

/** What the room knows of the stage that the restore waits on. */
export interface CarriedDrinkRestoreGate {
  /** Asks the stage to show, in the learner's hand, the drink they carry (see the controller). */
  readonly restoreCarriedDrink: (roomId: string, tableItemId: string, keeping?: HandKeeping) => void;
  /**
   * An action that will put one of these things in the learner's hand is waiting or playing: the
   * glass gets to the hand by it, or it is cut short and says so.
   */
  readonly hasPendingHandTransfer: (itemIds: ReadonlySet<string>) => boolean;
  /** Goes up whenever such an action is over, whichever way: a reason to look again. */
  readonly handTransfersSettled: number;
  /** The learner is walking somewhere. Asking the stage for anything of theirs would stop them. */
  readonly isPlayerWalking: () => boolean;
}

/**
 * How many times in one place the stage is asked again for a thing it did not leave in the hand:
 * one whose hold it ended, or one put back before the action that carried it there was over. That
 * happens when the learner turns or walks; a stage that ends every such action at once must not be
 * asked without end. The count starts again each time a walk of the learner's is over.
 */
const HOLD_ASKS_PER_STAND = 3;

/**
 * Asks the stage to put the carried drink in the learner's hand when it is not there: once for
 * each thing carried by each set of hands, and again each time the screen runs again. It waits for
 * a pick-up or a hand-over that is still to put it there, and for the learner to stop walking. A
 * stage that says no leaves the glass on the table, and is not asked over and over.
 */
export function useCarriedDrinkRestore(
  { restore }: CarriedDrinkView,
  activeRoomId: string | null,
  running: boolean,
  stageSnapshot: TownStageSnapshot,
  gate: CarriedDrinkRestoreGate,
): void {
  // The glass the carried drink came from, as this room's stage draws it; null where the room has
  // no such glass (the drink was carried in from the porch).
  const tableItemId = useMemo(
    () => stageSnapshot.items.find((item) => restore.tableItemIds.has(item.id))?.id ?? null,
    [restore.tableItemIds, stageSnapshot.items],
  );
  const askedRef = useRef<string | null>(null);
  const holdAsksRef = useRef({ walksEnded: -1, count: 0 });
  const sceneId = stageSnapshot.sceneId;
  const { restoreCarriedDrink, hasPendingHandTransfer, handTransfersSettled, isPlayerWalking } =
    gate;
  useEffect(() => {
    if (!running) {
      askedRef.current = null;
      return;
    }
    if (
      handTransfersSettled < 0 ||
      !restore.wanted ||
      // Another room is still being drawn: its glass and the learner are not there to be joined.
      restore.drawnSceneId !== sceneId ||
      activeRoomId === null ||
      tableItemId === null
    ) {
      return;
    }
    const ask = `${restore.askKey}|${tableItemId}`;
    if (askedRef.current === ask) return;
    if (hasPendingHandTransfer(restore.tableItemIds) || isPlayerWalking()) return;
    if (restore.keeping !== 'kept') {
      const asks = holdAsksRef.current;
      if (asks.walksEnded !== restore.walksEnded) {
        asks.walksEnded = restore.walksEnded;
        asks.count = 0;
      }
      if (asks.count >= HOLD_ASKS_PER_STAND) return;
      asks.count += 1;
    }
    askedRef.current = ask;
    restoreCarriedDrink(activeRoomId, tableItemId, restore.keeping);
  }, [
    activeRoomId,
    handTransfersSettled,
    hasPendingHandTransfer,
    isPlayerWalking,
    restore,
    restoreCarriedDrink,
    running,
    sceneId,
    tableItemId,
  ]);
}
