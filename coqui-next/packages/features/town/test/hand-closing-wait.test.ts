import type { TownActionEvent, TownActionRequest } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  HAND_CLOSING_WAIT_MS,
  HandClosingWait,
  type HeldIntent,
} from '../src/hand-closing-wait.ts';

/**
 * Issue #1890: what the learner asks for while their hand closes on a thing waits until the action
 * that closed it is over, and is then carried out. Here the rule itself, with no stage: which
 * actions are waited for, from when, and what becomes of what waited.
 */

const PLAYER = { kind: 'actor', id: 'player' } as const;
const MAMA = { kind: 'actor', id: 'mama' } as const;
const GLASS = { kind: 'item', id: 'ta_fh_front_drinking_glass' } as const;
const ROOM = 'family_house_front';

function request(over: Partial<TownActionRequest> & { actionId: string }): TownActionRequest {
  return {
    version: 1,
    action: 'pickUp',
    mode: 'oneShot',
    roomId: ROOM,
    actor: PLAYER,
    partner: null,
    target: GLASS,
    vessel: null,
    gear: [],
    contacts: [{ id: 'grab', effect: 'grab', prop: GLASS }],
    ...over,
  };
}

const accepted = (actionId: string): TownActionEvent => ({
  type: 'accepted',
  actionId,
  presentation: 'animated',
  degraded: [],
});
const grabbed = (actionId: string, from: typeof PLAYER | typeof MAMA = PLAYER): TownActionEvent => ({
  type: 'contact',
  actionId,
  contactId: 'grab',
  effect: 'grab',
  prop: GLASS,
  from,
  to: null,
});
const ended = (
  actionId: string,
  outcome: 'finished' | 'cancelled' | 'interrupted' | 'disposed' = 'finished',
  reason: 'superseded' | 'sceneChanged' | 'participantRemoved' | 'contextLost' | null = null,
): TownActionEvent => ({ type: 'ended', actionId, outcome, reason });

function floorTap(requestId: string): HeldIntent {
  return {
    kind: 'tap',
    requestId,
    roomId: ROOM,
    target: { kind: 'point', point: { x: 120, y: 300 } },
    point: { x: 120, y: 300 },
  };
}

function watching(): { wait: HandClosingWait; done: HeldIntent[] } {
  const wait = new HandClosingWait();
  const done: HeldIntent[] = [];
  wait.carryOut = (intent) => done.push(intent);
  return { wait, done };
}

afterEach(() => {
  vi.useRealTimers();
});

describe('What the learner asks for while their hand closes on a thing', () => {
  it('nothing waits before the grab; from the grab to the end of the pick-up it does', () => {
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    expect(wait.closing).toBe(false);
    wait.heard(accepted('a'));
    expect(wait.closing).toBe(false);
    wait.heard(grabbed('a'));
    expect(wait.closing).toBe(true);

    wait.hold(floorTap('t1'));
    expect(done).toEqual([]);
    wait.heard(ended('a'));
    expect(wait.closing).toBe(false);
    expect(done.map((intent) => intent.requestId)).toEqual(['t1']);
    // Carried out once.
    wait.heard(ended('a'));
    expect(done).toHaveLength(1);
  });

  it('only the latest thing asked for is carried out', () => {
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    wait.heard(grabbed('a'));
    wait.hold(floorTap('t1'));
    wait.hold({ kind: 'row', requestId: 't2', roomId: ROOM, target: GLASS });
    wait.hold({ kind: 'door', requestId: 't3', roomId: ROOM, doorwayId: 'door_to_living' });
    wait.heard(ended('a'));
    expect(done).toEqual([
      { kind: 'door', requestId: 't3', roomId: ROOM, doorwayId: 'door_to_living' },
    ]);
  });

  it('a hand-over to the learner closes their hand too; someone else’s grab does not', () => {
    const { wait } = watching();
    const handOver = request({
      actionId: 'h',
      action: 'handOff',
      actor: MAMA,
      partner: PLAYER,
      contacts: [{ id: 'give', effect: 'handOff', prop: GLASS }],
    });
    wait.asked(handOver, false);
    wait.heard({
      type: 'contact',
      actionId: 'h',
      contactId: 'give',
      effect: 'handOff',
      prop: GLASS,
      from: MAMA,
      to: PLAYER,
    });
    expect(wait.closing).toBe(true);
    wait.heard(ended('h'));
    expect(wait.closing).toBe(false);

    // Mamá picks something up: no thing of the learner's is at stake.
    wait.asked(request({ actionId: 'm', actor: MAMA }), false);
    wait.heard(grabbed('m', MAMA));
    expect(wait.closing).toBe(false);
  });

  it('an action that holds on until let go of is never waited for: a walk is what ends it', () => {
    const { wait } = watching();
    wait.asked(request({ actionId: 's', mode: 'sustained' }), false);
    wait.heard(accepted('s'));
    wait.heard(grabbed('s'));
    wait.heard({ type: 'holding', actionId: 's' });
    expect(wait.closing).toBe(false);
    // Nor is a glass held again that way.
    wait.asked(
      request({ actionId: 'q', mode: 'sustained', target: null, vessel: GLASS, contacts: [] }),
      true,
    );
    wait.heard(accepted('q'));
    expect(wait.closing).toBe(false);
  });

  it('a glass shown back in the hand is in it from the first frame, when the room says so', () => {
    const { wait, done } = watching();
    const shown = request({ actionId: 'q', target: null, vessel: GLASS, contacts: [] });
    wait.asked(shown, true);
    expect(wait.closing).toBe(false);
    wait.heard(accepted('q'));
    expect(wait.closing).toBe(true);
    wait.hold(floorTap('t1'));
    wait.heard(ended('q'));
    expect(done).toHaveLength(1);

    // A full glass the stage keeps whatever becomes of the action: nothing waits for it.
    wait.asked({ ...shown, actionId: 'k' }, false);
    wait.heard(accepted('k'));
    expect(wait.closing).toBe(false);
  });

  it('only an action that ran to its end carries out what waited', () => {
    for (const [outcome, reason, carried] of [
      ['finished', null, true],
      ['interrupted', 'superseded', false],
      ['interrupted', 'sceneChanged', false],
      ['interrupted', 'contextLost', false],
      ['interrupted', 'participantRemoved', false],
      ['cancelled', null, false],
      ['disposed', null, false],
    ] as const) {
      const { wait, done } = watching();
      wait.asked(request({ actionId: 'a' }), false);
      wait.heard(grabbed('a'));
      wait.hold(floorTap('t1'));
      wait.heard(ended('a', outcome, reason));
      expect(wait.closing).toBe(false);
      expect(done.length === 1, `${outcome} ${String(reason)}`).toBe(carried);
    }
  });

  it('waits for every hand that is closing', () => {
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    wait.asked(request({ actionId: 'b' }), false);
    wait.heard(grabbed('a'));
    wait.heard(grabbed('b'));
    wait.hold(floorTap('t1'));
    wait.heard(ended('a'));
    expect(done).toEqual([]);
    expect(wait.closing).toBe(true);
    wait.heard(ended('b'));
    expect(done).toHaveLength(1);
  });

  it('a stage that turns the action down, or was not there to ask, leaves nothing waiting', () => {
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    wait.heard({ type: 'rejected', actionId: 'a', reason: 'propBusy' });
    wait.heard(grabbed('a'));
    expect(wait.closing).toBe(false);

    wait.asked(request({ actionId: 'b' }), false);
    wait.notAsked('b');
    wait.heard(grabbed('b'));
    expect(wait.closing).toBe(false);
    expect(done).toEqual([]);
  });

  it('a new stage forgets what was watched and what waited', () => {
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    wait.heard(grabbed('a'));
    wait.hold(floorTap('t1'));
    wait.reset();
    expect(wait.closing).toBe(false);
    wait.heard(ended('a'));
    expect(done).toEqual([]);
  });

  it('a stage that never says the action is over does not keep the learner standing', () => {
    vi.useFakeTimers();
    const { wait, done } = watching();
    wait.asked(request({ actionId: 'a' }), false);
    wait.heard(grabbed('a'));
    wait.hold(floorTap('t1'));
    vi.advanceTimersByTime(HAND_CLOSING_WAIT_MS - 1);
    expect(done).toEqual([]);
    // A later tap replaces the first and does not make the wait any longer.
    wait.hold(floorTap('t2'));
    expect(done).toEqual([]);
    vi.advanceTimersByTime(1);
    expect(done.map((intent) => intent.requestId)).toEqual(['t2']);
    // The action is no longer waited for: the next tap acts at once.
    expect(wait.closing).toBe(false);

    // Over in time, the timer does nothing more.
    wait.asked(request({ actionId: 'b' }), false);
    wait.heard(grabbed('b'));
    wait.hold(floorTap('t3'));
    wait.heard(ended('b'));
    vi.advanceTimersByTime(HAND_CLOSING_WAIT_MS * 2);
    expect(done.map((intent) => intent.requestId)).toEqual(['t2', 't3']);
  });
});
