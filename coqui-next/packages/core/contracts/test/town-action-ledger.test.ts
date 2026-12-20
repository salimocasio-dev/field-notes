import { describe, expect, test } from 'vitest';
import {
  createTownActionLedger,
  parseTownActionLedgerCheckpoint,
  restoreTownActionLedger,
  TOWN_ACTION_LEDGER_CHECKPOINT_VERSION,
  townActionLedgerCheckpointToJson,
  type TownActionLedger,
  type TownActionLedgerCheckpoint,
  townActionRequestToJson,
  validateTownActionLedgerCheckpoint,
  type TownActionAdmission,
  type TownActionEvent,
  type TownActionOutcome,
  type TownActionRequest,
} from '../src/index';

const glass = { kind: 'item', id: 'glass' } as const;
const abuela = { kind: 'actor', id: 'abuela' } as const;
const me = { kind: 'actor', id: 'me' } as const;

const drink: TownActionRequest = {
  version: 1,
  actionId: 'drink1',
  action: 'drink',
  mode: 'oneShot',
  roomId: 'room',
  actor: abuela,
  target: me,
  vessel: glass,
  gear: [],
  partner: me,
  contacts: [
    { id: 'c1', effect: 'grab', prop: glass },
    { id: 'c2', effect: 'handOff', prop: glass },
  ],
};
const sit: TownActionRequest = {
  ...drink,
  actionId: 'sit1',
  action: 'sit',
  mode: 'sustained',
  target: { kind: 'spot', id: 'chair_seat' },
  vessel: null,
  partner: null,
  contacts: [{ id: 's1', effect: 'touch', prop: null }],
};

const accepted = (actionId: string): TownActionEvent => ({
  type: 'accepted',
  actionId,
  presentation: 'animated',
  degraded: [],
});
const grab = (actionId: string): TownActionEvent => ({
  type: 'contact',
  actionId,
  contactId: 'c1',
  effect: 'grab',
  prop: glass,
  from: abuela,
  to: null,
});
const handOff = (actionId: string): TownActionEvent => ({
  type: 'contact',
  actionId,
  contactId: 'c2',
  effect: 'handOff',
  prop: glass,
  from: abuela,
  to: me,
});
const touch = (actionId: string): TownActionEvent => ({
  type: 'contact',
  actionId,
  contactId: 's1',
  effect: 'touch',
  prop: null,
  from: abuela,
  to: null,
});
const holding = (actionId: string): TownActionEvent => ({ type: 'holding', actionId });
const ended = (actionId: string, outcome: TownActionOutcome = 'finished'): TownActionEvent =>
  ({
    type: 'ended',
    actionId,
    outcome,
    reason: outcome === 'interrupted' ? 'superseded' : null,
  });

const OK: TownActionAdmission = { admitted: true };
const no = (reason: string): TownActionAdmission =>
  ({ admitted: false, reason }) as TownActionAdmission;

function started(request: TownActionRequest) {
  const ledger = createTownActionLedger();
  expect(ledger.open(request)).toBe('opened');
  expect(ledger.admit(accepted(request.actionId))).toEqual(OK);
  return ledger;
}

describe('open', () => {
  test('opens once, then reports a duplicate, also after the action ended', () => {
    const ledger = createTownActionLedger();
    expect(ledger.open(sit)).toBe('opened');
    expect(ledger.status('sit1')).toBe('requested');
    expect(ledger.open(sit)).toBe('duplicate');
    ledger.admit({ type: 'rejected', actionId: 'sit1', reason: 'actorBusy' });
    expect(ledger.open(sit)).toBe('duplicate');
  });

  test('an invalid request is not tracked', () => {
    const ledger = createTownActionLedger();
    expect(ledger.open({ ...sit, actionId: '' })).toBe('invalid');
    expect(ledger.status('')).toBe('unknown');
    expect(ledger.active()).toEqual([]);
  });
});

describe('a oneShot action', () => {
  test('accepted, contacts in order, one ended finished', () => {
    const ledger = started(drink);
    expect(ledger.status('drink1')).toBe('running');
    expect(ledger.admit(grab('drink1'))).toEqual(OK);
    expect(ledger.admit(handOff('drink1'))).toEqual(OK);
    expect(ledger.firedContacts('drink1')).toEqual(['c1', 'c2']);
    expect(ledger.admit(ended('drink1'))).toEqual(OK);
    expect(ledger.status('drink1')).toBe('ended');
  });

  test('a second ended and a late contact are afterTerminal', () => {
    const ledger = started(drink);
    ledger.admit(grab('drink1'));
    ledger.admit(handOff('drink1'));
    ledger.admit(ended('drink1'));
    for (const outcome of TERMINALS) {
      expect(ledger.admit(ended('drink1', outcome))).toEqual(no('afterTerminal'));
    }
    expect(ledger.admit(grab('drink1'))).toEqual(no('afterTerminal'));
  });

  test('finished before every contact is finishedEarly', () => {
    const ledger = started(drink);
    ledger.admit(grab('drink1'));
    expect(ledger.admit(ended('drink1'))).toEqual(no('finishedEarly'));
    expect(ledger.status('drink1')).toBe('running');
  });

  test('holding on a oneShot is notSustained', () => {
    const ledger = started(drink);
    expect(ledger.admit(holding('drink1'))).toEqual(no('notSustained'));
  });
});

const TERMINALS: readonly TownActionOutcome[] = ['finished', 'cancelled', 'interrupted', 'disposed'];

describe('a sustained action', () => {
  test('accepted, contact, holding, ended finished', () => {
    const ledger = started(sit);
    expect(ledger.admit(touch('sit1'))).toEqual(OK);
    expect(ledger.admit(holding('sit1'))).toEqual(OK);
    expect(ledger.status('sit1')).toBe('holding');
    expect(ledger.admit(ended('sit1'))).toEqual(OK);
  });

  test('finished before holding is finishedEarly', () => {
    const ledger = started(sit);
    ledger.admit(touch('sit1'));
    expect(ledger.admit(ended('sit1'))).toEqual(no('finishedEarly'));
  });

  test('holding before every contact is finishedEarly', () => {
    const ledger = started(sit);
    expect(ledger.admit(holding('sit1'))).toEqual(no('finishedEarly'));
  });

  test('a duplicate holding is duplicateHolding', () => {
    const ledger = started(sit);
    ledger.admit(touch('sit1'));
    ledger.admit(holding('sit1'));
    expect(ledger.admit(holding('sit1'))).toEqual(no('duplicateHolding'));
  });

  test('a contact after holding is contactAfterHolding', () => {
    const ledger = started(sit);
    ledger.admit(touch('sit1'));
    ledger.admit(holding('sit1'));
    expect(ledger.admit(touch('sit1'))).toEqual(no('contactAfterHolding'));
  });

  test('cancelling while holding is admitted', () => {
    const ledger = started(sit);
    ledger.admit(touch('sit1'));
    ledger.admit(holding('sit1'));
    expect(ledger.admit(ended('sit1', 'cancelled'))).toEqual(OK);
  });
});

describe('cancel, interruption and reasons', () => {
  test('cancel before any contact: the late contact is afterTerminal', () => {
    const ledger = started(drink);
    expect(ledger.admit(ended('drink1', 'cancelled'))).toEqual(OK);
    expect(ledger.firedContacts('drink1')).toEqual([]);
    expect(ledger.admit(grab('drink1'))).toEqual(no('afterTerminal'));
  });

  test('an interruption after the first of two contacts keeps only the first', () => {
    const ledger = started(drink);
    ledger.admit(grab('drink1'));
    expect(ledger.admit(ended('drink1', 'interrupted'))).toEqual(OK);
    expect(ledger.firedContacts('drink1')).toEqual(['c1']);
    expect(ledger.admit(handOff('drink1'))).toEqual(no('afterTerminal'));
  });

  test('interrupted without a reason, or finished with one, is reasonMismatch', () => {
    const ledger = started(sit);
    expect(
      ledger.admit({ type: 'ended', actionId: 'sit1', outcome: 'interrupted', reason: null }),
    ).toEqual(no('reasonMismatch'));
    expect(
      ledger.admit({ type: 'ended', actionId: 'sit1', outcome: 'finished', reason: 'superseded' }),
    ).toEqual(no('reasonMismatch'));
    expect(ledger.status('sit1')).toBe('running');
  });
});

describe('endAll', () => {
  test('disposal ends running actions and rejects requested ones', () => {
    const ledger = createTownActionLedger();
    const second: TownActionRequest = { ...drink, actionId: 'drink2' };
    const third: TownActionRequest = { ...sit, actionId: 'sit3' };
    ledger.open(drink);
    ledger.open(second);
    ledger.open(third);
    ledger.admit(accepted('drink1'));
    ledger.admit(accepted('drink2'));
    expect(ledger.endAll('disposed', null)).toEqual([
      { type: 'ended', actionId: 'drink1', outcome: 'disposed', reason: null },
      { type: 'ended', actionId: 'drink2', outcome: 'disposed', reason: null },
      { type: 'rejected', actionId: 'sit3', reason: 'disposed' },
    ]);
    expect(ledger.active()).toEqual([]);
    for (const id of ['drink1', 'drink2', 'sit3']) {
      expect(ledger.admit(accepted(id))).toEqual(no('afterTerminal'));
      expect(ledger.admit(ended(id))).toEqual(no('afterTerminal'));
      expect(ledger.admit(holding(id))).toEqual(no('afterTerminal'));
    }
    expect(ledger.endAll('disposed', null)).toEqual([]);
  });

  test('a wrong outcome and reason pairing throws', () => {
    const ledger = started(drink);
    expect(() => ledger.endAll('interrupted', null)).toThrow(TypeError);
    expect(() => ledger.endAll('disposed', 'superseded')).toThrow(TypeError);
    expect(ledger.status('drink1')).toBe('running');
  });

  test('a scene change ends running actions and leaves a requested one requested', () => {
    const ledger = createTownActionLedger();
    ledger.open(drink);
    ledger.open(sit);
    ledger.admit(accepted('drink1'));
    expect(ledger.endAll('interrupted', 'sceneChanged')).toEqual([
      { type: 'ended', actionId: 'drink1', outcome: 'interrupted', reason: 'sceneChanged' },
    ]);
    expect(ledger.status('sit1')).toBe('requested');
    expect(ledger.active()).toEqual(['sit1']);
    expect(ledger.admit(accepted('sit1'))).toEqual(OK);
  });
});

describe('acknowledgement', () => {
  test('rejected is admitted, and a later accepted is afterTerminal', () => {
    const ledger = createTownActionLedger();
    ledger.open(sit);
    expect(ledger.admit({ type: 'rejected', actionId: 'sit1', reason: 'actorBusy' })).toEqual(OK);
    expect(ledger.status('sit1')).toBe('rejected');
    expect(ledger.admit(accepted('sit1'))).toEqual(no('afterTerminal'));
  });

  test('a duplicate-start rejection never ends the running action', () => {
    const ledger = started(sit);
    expect(ledger.admit({ type: 'rejected', actionId: 'sit1', reason: 'duplicateAction' })).toEqual(
      no('duplicateAttempt'),
    );
    expect(ledger.status('sit1')).toBe('running');
    expect(ledger.admit(accepted('sit1'))).toEqual(no('alreadyAcknowledged'));
  });
});

describe('a duplicate-start rejection', () => {
  const duplicate = (actionId: string): TownActionEvent => ({
    type: 'rejected',
    actionId,
    reason: 'duplicateAction',
  });

  test('while the original is still requested, the original then runs and ends normally', () => {
    const ledger = createTownActionLedger();
    expect(ledger.open(drink)).toBe('opened');
    expect(ledger.open(drink)).toBe('duplicate');
    expect(ledger.admit(duplicate('drink1'))).toEqual(no('duplicateAttempt'));
    expect(ledger.status('drink1')).toBe('requested');
    const results = [
      accepted('drink1'),
      grab('drink1'),
      handOff('drink1'),
      ended('drink1'),
      ended('drink1', 'cancelled'),
    ].map((event) => ledger.admit(event));
    expect(results).toEqual([OK, OK, OK, OK, no('afterTerminal')]);
    expect(results.filter((result) => result.admitted)).toHaveLength(4);
  });

  test('a running, holding or ended original is not changed', () => {
    const running = started(sit);
    expect(running.admit(duplicate('sit1'))).toEqual(no('duplicateAttempt'));
    expect(running.status('sit1')).toBe('running');
    running.admit(touch('sit1'));
    running.admit(holding('sit1'));
    expect(running.admit(duplicate('sit1'))).toEqual(no('duplicateAttempt'));
    expect(running.status('sit1')).toBe('holding');
    running.admit(ended('sit1'));
    expect(running.admit(duplicate('sit1'))).toEqual(no('duplicateAttempt'));
    expect(running.status('sit1')).toBe('ended');
  });

  test('an unknown id is still unknownAction', () => {
    expect(createTownActionLedger().admit(duplicate('nope'))).toEqual(no('unknownAction'));
  });
});

describe('invalid events', () => {
  test('unknown id', () => {
    expect(createTownActionLedger().admit(accepted('nope'))).toEqual(no('unknownAction'));
  });

  test('events before accepted are notAccepted', () => {
    const ledger = createTownActionLedger();
    ledger.open(drink);
    expect(ledger.admit(grab('drink1'))).toEqual(no('notAccepted'));
    expect(ledger.admit(holding('drink1'))).toEqual(no('notAccepted'));
    expect(ledger.admit(ended('drink1', 'cancelled'))).toEqual(no('notAccepted'));
  });

  test('unknown, out-of-order, duplicate and mismatched contacts', () => {
    const ledger = started(drink);
    expect(ledger.admit({ ...grab('drink1'), contactId: 'zzz' } as TownActionEvent)).toEqual(
      no('unknownContact'),
    );
    expect(ledger.admit(handOff('drink1'))).toEqual(no('contactOutOfOrder'));
    expect(ledger.admit({ ...grab('drink1'), to: me } as TownActionEvent)).toEqual(
      no('contactMismatch'),
    );
    expect(ledger.admit({ ...grab('drink1'), effect: 'touch' } as TownActionEvent)).toEqual(
      no('contactMismatch'),
    );
    expect(ledger.admit({ ...grab('drink1'), prop: null } as TownActionEvent)).toEqual(
      no('contactMismatch'),
    );
    expect(ledger.admit({ ...grab('drink1'), from: me } as TownActionEvent)).toEqual(
      no('contactMismatch'),
    );
    expect(ledger.admit(grab('drink1'))).toEqual(OK);
    expect(ledger.admit(grab('drink1'))).toEqual(no('duplicateContact'));
    expect(ledger.admit({ ...handOff('drink1'), to: null } as TownActionEvent)).toEqual(
      no('contactMismatch'),
    );
    expect(ledger.firedContacts('drink1')).toEqual(['c1']);
  });
});

test('a handoff contact goes from the actor to the partner exactly once', () => {
  const ledger = started(drink);
  ledger.admit(grab('drink1'));
  expect(ledger.admit(handOff('drink1'))).toEqual(OK);
  expect(ledger.admit(handOff('drink1'))).toEqual(no('duplicateContact'));
});

test('activeFor finds the action for the actor and the partner, and not after it ends', () => {
  const ledger = started(drink);
  expect(ledger.activeFor(abuela)).toEqual(['drink1']);
  expect(ledger.activeFor(me)).toEqual(['drink1']);
  expect(ledger.activeFor({ kind: 'animal', id: 'me' })).toEqual([]);
  ledger.admit(ended('drink1', 'cancelled'));
  expect(ledger.activeFor(abuela)).toEqual([]);
  expect(ledger.activeFor(me)).toEqual([]);
});

describe('presentations', () => {
  test('the settled path of reduced motion gives the same outcome as animated', () => {
    const ledger = createTownActionLedger();
    ledger.open(drink);
    const events: TownActionEvent[] = [
      { type: 'accepted', actionId: 'drink1', presentation: 'settled', degraded: ['reducedMotion'] },
      grab('drink1'),
      handOff('drink1'),
      ended('drink1'),
    ];
    expect(events.map((event) => ledger.admit(event))).toEqual([OK, OK, OK, OK]);
    expect(ledger.status('drink1')).toBe('ended');
  });

  test('a settled sustained action reaches holding', () => {
    const ledger = createTownActionLedger();
    ledger.open(sit);
    ledger.admit({ type: 'accepted', actionId: 'sit1', presentation: 'settled', degraded: ['reducedMotion'] });
    expect(ledger.admit(touch('sit1'))).toEqual(OK);
    expect(ledger.admit(holding('sit1'))).toEqual(OK);
  });

  test('missing assets are admitted, settled or animated', () => {
    const ledger = createTownActionLedger();
    ledger.open(drink);
    ledger.open(sit);
    expect(
      ledger.admit({ type: 'accepted', actionId: 'drink1', presentation: 'settled', degraded: ['clipMissing'] }),
    ).toEqual(OK);
    expect(
      ledger.admit({ type: 'accepted', actionId: 'sit1', presentation: 'animated', degraded: ['propAssetMissing'] }),
    ).toEqual(OK);
  });
});

describe('exactly one terminal event', () => {
  test.each(TERMINALS)('after a first %s, three more terminal events are all dropped', (first) => {
    const ledger = started(sit);
    ledger.admit(touch('sit1'));
    ledger.admit(holding('sit1'));
    const sequence = [first, 'cancelled', 'finished', 'interrupted', 'disposed'] as const;
    const extra = [sequence[1], sequence[2], sequence[3]];
    const results = [first, ...extra].map((outcome) => ledger.admit(ended('sit1', outcome)));
    expect(results.filter((result) => result.admitted)).toHaveLength(1);
    expect(results[0]).toEqual(OK);
    expect(ledger.endAll('disposed', null)).toEqual([]);
  });
});

describe('checkpoints', () => {
  test('a ledger with only the original members is still a TownActionLedger', () => {
    const legacy: TownActionLedger = {
      open: () => 'opened',
      admit: () => ({ admitted: true }),
      status: () => 'unknown',
      firedContacts: () => [],
      active: () => [],
      activeFor: () => [],
      endAll: () => [],
    };
    expect(legacy.open(sit)).toBe('opened');
  });

  test('parse and restore copy the fired lists', () => {
    const raw = {
      version: 1,
      entries: [{ request: townActionRequestToJson(sit), status: 'running', fired: ['s1'] }],
    };
    const parsed = parseTownActionLedgerCheckpoint(raw);
    raw.entries[0]?.fired.splice(0);
    const ledger = restoreTownActionLedger(parsed);
    expect(ledger.firedContacts('sit1')).toEqual(['s1']);
    expect(ledger.admit(touch('sit1'))).toEqual(no('duplicateContact'));

    const object: TownActionLedgerCheckpoint = {
      version: 1,
      entries: [{ request: sit, status: 'running', fired: ['s1'] }],
    };
    const restored = restoreTownActionLedger(object);
    (object.entries[0]?.fired as string[]).splice(0);
    expect(restored.firedContacts('sit1')).toEqual(['s1']);
  });

  const rejectedAction: TownActionRequest = { ...sit, actionId: 'rej1' };
  const second: TownActionRequest = { ...drink, actionId: 'drink2' };
  const third: TownActionRequest = { ...sit, actionId: 'sit2' };
  const endedAction: TownActionRequest = { ...sit, actionId: 'end1' };

  /** requested, running (1 of 2 fired), holding, ended, rejected. */
  function midRun() {
    const ledger = createTownActionLedger();
    for (const request of [second, drink, sit, endedAction, rejectedAction, third]) {
      ledger.open(request);
    }
    ledger.admit(accepted('drink1'));
    ledger.admit(grab('drink1'));
    ledger.admit(accepted('sit1'));
    ledger.admit(touch('sit1'));
    ledger.admit(holding('sit1'));
    ledger.admit(accepted('end1'));
    ledger.admit(touch('end1'));
    ledger.admit(holding('end1'));
    ledger.admit(ended('end1'));
    ledger.admit({ type: 'rejected', actionId: 'rej1', reason: 'actorBusy' });
    return ledger;
  }

  const tail: TownActionEvent[] = [
    accepted('drink2'),
    grab('drink2'),
    handOff('drink1'),
    handOff('drink2'),
    ended('drink1'),
    grab('drink1'),
    touch('sit2'),
    accepted('sit2'),
    touch('sit2'),
    ended('sit1'),
    ended('sit1', 'cancelled'),
    ended('end1'),
    accepted('rej1'),
    { type: 'rejected', actionId: 'drink2', reason: 'duplicateAction' },
    holding('sit2'),
    ended('sit2', 'interrupted'),
    { type: 'accepted', actionId: 'nobody', presentation: 'animated', degraded: [] },
  ];
  const ids = ['drink1', 'drink2', 'sit1', 'sit2', 'end1', 'rej1', 'nobody'];

  function observe(ledger: ReturnType<typeof createTownActionLedger>) {
    const log: unknown[] = [];
    for (const event of tail) {
      log.push(ledger.admit(event));
      log.push(ids.map((id) => [id, ledger.status(id), ledger.firedContacts(id)]));
      log.push(ledger.active(), ledger.activeFor(abuela), ledger.activeFor(me));
    }
    log.push(ledger.endAll('interrupted', 'superseded'), ledger.checkpoint());
    return log;
  }

  test('captures every status in open order', () => {
    const checkpoint = midRun().checkpoint();
    expect(checkpoint.version).toBe(TOWN_ACTION_LEDGER_CHECKPOINT_VERSION);
    expect(checkpoint.entries.map((entry) => [entry.request.actionId, entry.status, entry.fired])).toEqual([
      ['drink2', 'requested', []],
      ['drink1', 'running', ['c1']],
      ['sit1', 'holding', ['s1']],
      ['end1', 'ended', ['s1']],
      ['rej1', 'rejected', []],
      ['sit2', 'requested', []],
    ]);
    expect(validateTownActionLedgerCheckpoint(checkpoint)).toEqual([]);
  });

  test('survives a JSON round trip', () => {
    const checkpoint = midRun().checkpoint();
    const json: unknown = JSON.parse(JSON.stringify(townActionLedgerCheckpointToJson(checkpoint)));
    expect(parseTownActionLedgerCheckpoint(json)).toEqual(checkpoint);
  });

  test('a restored ledger behaves exactly like the original for the same tail', () => {
    const original = midRun();
    const restored = restoreTownActionLedger(
      parseTownActionLedgerCheckpoint(
        JSON.parse(JSON.stringify(townActionLedgerCheckpointToJson(original.checkpoint()))),
      ),
    );
    expect(restored.checkpoint()).toEqual(original.checkpoint());
    expect(restored.active()).toEqual(original.active());
    expect(restored.open(drink)).toBe('duplicate');
    expect(observe(restored)).toEqual(observe(original));
  });

  test('a taken checkpoint never changes', () => {
    const ledger = midRun();
    const checkpoint = ledger.checkpoint();
    const frozen = JSON.stringify(checkpoint);
    ledger.admit(handOff('drink1'));
    ledger.admit(ended('drink1'));
    ledger.endAll('disposed', null);
    ledger.open({ ...sit, actionId: 'later' });
    expect(JSON.stringify(checkpoint)).toBe(frozen);
    expect(ledger.checkpoint()).not.toEqual(checkpoint);
  });

  test('restoring then changing the restored ledger leaves the checkpoint alone', () => {
    const checkpoint = midRun().checkpoint();
    const frozen = JSON.stringify(checkpoint);
    const restored = restoreTownActionLedger(checkpoint);
    restored.admit(handOff('drink1'));
    restored.endAll('disposed', null);
    expect(JSON.stringify(checkpoint)).toBe(frozen);
  });

  describe('restore refuses', () => {
    const entry = (
      request: TownActionRequest,
      status: TownActionLedgerCheckpoint['entries'][number]['status'],
      fired: string[],
    ) => ({ request, status, fired });
    const of = (...entries: TownActionLedgerCheckpoint['entries'][number][]): TownActionLedgerCheckpoint => ({
      version: 1,
      entries,
    });

    test.each<[string, TownActionLedgerCheckpoint]>([
      ['a duplicate id', of(entry(sit, 'requested', []), entry(sit, 'requested', []))],
      ['fired contacts out of order', of(entry(drink, 'running', ['c2']))],
      ['more fired than contacts', of(entry(sit, 'running', ['s1', 's2']))],
      ['fired on requested', of(entry(drink, 'requested', ['c1']))],
      ['fired on rejected', of(entry(drink, 'rejected', ['c1']))],
      ['holding on a oneShot', of(entry(drink, 'holding', ['c1', 'c2']))],
      ['holding with unfired contacts', of(entry({ ...sit, contacts: drink.contacts }, 'holding', ['c1']))],
      ['a bad version', { version: 2 as unknown as 1, entries: [] }],
      ['an invalid request', of(entry({ ...sit, actionId: '' }, 'requested', []))],
      ['an unknown status', of(entry(sit, 'unknown' as 'running', []))],
    ])('%s', (_name, checkpoint) => {
      expect(validateTownActionLedgerCheckpoint(checkpoint).length).toBeGreaterThan(0);
      expect(() => restoreTownActionLedger(checkpoint)).toThrow(TypeError);
      expect(() => parseTownActionLedgerCheckpoint(townActionLedgerCheckpointToJson(checkpoint))).toThrow(
        TypeError,
      );
    });

    test('a bad shape', () => {
      expect(() => parseTownActionLedgerCheckpoint(null)).toThrow(TypeError);
      expect(() => parseTownActionLedgerCheckpoint({ version: 1, entries: 5 })).toThrow(TypeError);
      expect(() =>
        parseTownActionLedgerCheckpoint({ version: 1, entries: [{ request: {}, status: 'running', fired: [] }] }),
      ).toThrow(TypeError);
      expect(() =>
        parseTownActionLedgerCheckpoint({
          version: 1,
          entries: [{ request: townActionRequestToJson(sit), status: 'weird', fired: [] }],
        }),
      ).toThrow(TypeError);
      expect(() =>
        parseTownActionLedgerCheckpoint({
          version: 1,
          entries: [{ request: townActionRequestToJson(sit), status: 'running', fired: [1] }],
        }),
      ).toThrow(TypeError);
    });
  });
});
