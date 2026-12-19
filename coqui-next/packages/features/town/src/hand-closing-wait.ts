import type { TownActionEvent, TownActionRequest, TownPoint, TownStageTarget } from '@coqui/contracts';
import { itemsTakenInPlayerHand } from './house-actions.ts';
import { PLAYER_ACTOR_ID } from './stage-snapshot.ts';

/**
 * The learner's hand closing on a thing, and what they ask for meanwhile.
 *
 * An action that ends by itself puts a thing in the learner's hand part-way through: a pick-up at
 * its grab, a hand-over at the moment it is passed, and the empty glass shown back in the hand
 * from the first frame (`inHandFromStart`). Until that action is over the stage has the thing for
 * the action only. Anything that moves or turns the learner ends the action there, and the stage
 * puts the thing back where it was: it was in the hand, then on the chair again for the whole
 * walk, then in the hand again.
 *
 * So from the moment the hand closes until the action is over (well under a second), what the
 * learner asks for waits: a tap on the floor, on a person or thing, a row of the list, a door. Only
 * the latest is kept, as ever. It is carried out the moment the action is over, with the thing in
 * the hand to stay.
 *
 * Before the hand closes nothing waits: the thing has not moved, and a walk leaves it where it is.
 * An action that holds on until it is let go of (the pick-up on a stage that does not carry the
 * glass) is never waited for: a walk is what ends it.
 */

/** What the learner asked for, kept until the hand has closed for good. */
export type HeldIntent =
  | {
      readonly kind: 'tap';
      readonly requestId: string;
      readonly roomId: string | null;
      readonly target: TownStageTarget;
      readonly point: TownPoint;
    }
  | {
      readonly kind: 'row';
      readonly requestId: string;
      readonly roomId: string | null;
      readonly target: TownStageTarget;
    }
  | {
      readonly kind: 'door';
      readonly requestId: string;
      readonly roomId: string | null;
      readonly doorwayId: string;
    };

/**
 * How long, in ms, what was asked for waits at most. Every action that ends by itself is over well
 * before this; a stage that never says so (its frames stopped) does not keep the learner standing.
 */
export const HAND_CLOSING_WAIT_MS = 2000;

/** When the hand has the thing: at a contact of the action, or from its first frame. */
type ClosesAt = 'contact' | 'start';

function isPlayer(ref: { readonly kind: string; readonly id: string } | null): boolean {
  return ref !== null && ref.kind === 'actor' && ref.id === PLAYER_ACTOR_ID;
}

/** When an action that ends by itself has a thing in the learner's hand, or null if it never has. */
function closesAt(request: TownActionRequest, inHandFromStart: boolean): ClosesAt | null {
  if (request.mode !== 'oneShot') return null;
  if (itemsTakenInPlayerHand(request).length > 0) return 'contact';
  return inHandFromStart ? 'start' : null;
}

export class HandClosingWait {
  /** Carries out what waited, as the screen is now. Set by the stage view each time it is drawn. */
  carryOut: ((intent: HeldIntent) => void) | null = null;

  /** The actions watched, by id: whether the hand has closed on the thing yet. */
  private readonly watched = new Map<string, { readonly at: ClosesAt; closed: boolean }>();
  private held: HeldIntent | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;

  /** A hand has closed on a thing, and the action that closed it is not over. */
  get closing(): boolean {
    for (const watch of this.watched.values()) {
      if (watch.closed) return true;
    }
    return false;
  }

  /**
   * The stage is about to be asked for this action. It may answer before it returns.
   * `inHandFromStart`: the action has a thing in the learner's hand from its first frame, and the
   * stage takes it back out if the action is cut short.
   */
  asked(request: TownActionRequest, inHandFromStart: boolean): void {
    const at = closesAt(request, inHandFromStart);
    if (at !== null) this.watched.set(request.actionId, { at, closed: false });
  }

  /** The stage was not there to ask. */
  notAsked(actionId: string): void {
    this.watched.delete(actionId);
    this.settle(false);
  }

  /** What the stage said of an action. */
  heard(event: TownActionEvent): void {
    const watch = this.watched.get(event.actionId);
    if (watch === undefined) return;
    if (event.type === 'accepted') {
      if (watch.at === 'start') watch.closed = true;
      return;
    }
    if (event.type === 'contact') {
      const taken =
        event.prop !== null &&
        ((event.effect === 'grab' && isPlayer(event.from)) ||
          (event.effect === 'handOff' && isPlayer(event.to)));
      if (taken) watch.closed = true;
      return;
    }
    if (event.type !== 'ended' && event.type !== 'rejected') return;
    this.watched.delete(event.actionId);
    // Over by itself: what waited is carried out. Ended any other way, it is forgotten: the stage
    // or the room went, the action was called off, or another action of the story's took the
    // learner's hands (the stage says so while it is still starting that one, and a walk asked
    // for there would be called off with it).
    this.settle(event.type === 'ended' && event.outcome === 'finished');
  }

  /** Keeps what the learner asked for until the hand has closed for good; the latest only. */
  hold(intent: HeldIntent): void {
    this.held = intent;
    // Counted from the first thing that waited: tapping again does not make the wait longer.
    this.timer ??= setTimeout(() => {
      // The stage never said the action was over: the learner is not kept standing.
      this.timer = null;
      this.watched.clear();
      this.settle(true);
    }, HAND_CLOSING_WAIT_MS);
  }

  /** The stage is gone, or another is up: nothing is watched and nothing waits. */
  reset(): void {
    this.watched.clear();
    this.settle(false);
  }

  /** No hand is closing any more: what waited is carried out (`goOn`) or forgotten. */
  private settle(goOn: boolean): void {
    if (this.closing) return;
    const intent = this.held;
    this.held = null;
    if (this.timer !== null) {
      clearTimeout(this.timer);
      this.timer = null;
    }
    if (intent !== null && goOn) this.carryOut?.(intent);
  }
}
