import { describe, expect, test } from 'vitest';
import {
  TOWN_ACTION_CONTACT_EFFECTS,
  TOWN_ACTION_CONTRACT_VERSION,
  TOWN_ACTION_DEGRADATIONS,
  TOWN_ACTION_INTERRUPT_REASONS,
  TOWN_ACTION_MODES,
  TOWN_ACTION_OUTCOMES,
  TOWN_ACTION_REJECT_REASONS,
  TOWN_STAGE_CONTRACT_VERSION,
  makeCharacterAppearance,
  parseTownActionRequest,
  supportsTownStageActions,
  townActionRejection,
  townActionRequestToJson,
  validateTownActionRequest,
  validateTownStageSnapshot,
  type TownActionRequest,
  type TownActionSupport,
  type TownStage,
  type TownStageActorView,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageSnapshot,
} from '../src/index';

const player: TownStageActorView = {
  id: 'me',
  kind: 'player',
  position: { x: 1, y: 2 },
  heading: 0,
  animation: 'idle',
  appearance: makeCharacterAppearance({
    bodyId: 'body_1',
    skinToneId: 'skin_1',
    hairId: 'hair_1',
    hairColorId: 'hair_brown',
    accentColorId: 'accent_1',
  }),
};
const abuela: TownStageActorView = { ...player, id: 'abuela', kind: 'npc', appearance: null };

const snapshot: TownStageSnapshot = {
  version: TOWN_STAGE_CONTRACT_VERSION,
  sceneId: 'porch',
  buildingId: 'family_house',
  roomId: 'family_house_porch',
  timeBlock: 'morning',
  actors: [player, abuela],
  items: [
    { id: 'glass', position: null, state: 'normal' },
    { id: 'chair', position: null, state: 'highlighted' },
    { id: 'ghost', position: null, state: 'hidden' },
  ],
  doorways: [],
  camera: { mode: 'follow', actorId: 'me' },
  reducedMotion: false,
};

const support: TownActionSupport = {
  version: 1,
  actions: ['drink', 'sit', 'handOff'],
  sustained: true,
  handOff: true,
};

const drink: TownActionRequest = {
  version: 1,
  actionId: 'a1',
  action: 'drink',
  mode: 'oneShot',
  roomId: 'family_house_porch',
  actor: { kind: 'actor', id: 'abuela' },
  target: { kind: 'actor', id: 'me' },
  vessel: { kind: 'item', id: 'glass' },
  gear: [],
  partner: { kind: 'actor', id: 'me' },
  contacts: [
    { id: 'c1', effect: 'grab', prop: { kind: 'item', id: 'glass' } },
    { id: 'c2', effect: 'handOff', prop: { kind: 'item', id: 'glass' } },
  ],
};
const sit: TownActionRequest = {
  ...drink,
  actionId: 'a2',
  action: 'sit',
  mode: 'sustained',
  target: { kind: 'spot', id: 'chair_seat' },
  vessel: null,
  partner: null,
  contacts: [],
};
const catSit: TownActionRequest = { ...sit, actionId: 'a3', actor: { kind: 'animal', id: 'cat' } };
const everyRef: TownActionRequest = {
  ...drink,
  actionId: 'a4',
  target: { kind: 'point', point: { x: 1.5, y: -2 } },
  gear: [{ kind: 'gear', id: 'apron' }],
  partner: { kind: 'animal', id: 'cat' },
};

test('the contract constants', () => {
  expect(TOWN_ACTION_CONTRACT_VERSION).toBe(1);
  expect(TOWN_ACTION_MODES).toEqual(['oneShot', 'sustained']);
  expect(TOWN_ACTION_CONTACT_EFFECTS).toEqual(['touch', 'grab', 'release', 'handOff']);
  expect(TOWN_ACTION_REJECT_REASONS).toEqual([
    'unsupportedVersion',
    'invalidRequest',
    'unsupportedAction',
    'duplicateAction',
    'wrongRoom',
    'unknownActor',
    'unknownTarget',
    'actorBusy',
    'propBusy',
    'disposed',
  ]);
  expect(TOWN_ACTION_DEGRADATIONS).toEqual([
    'reducedMotion',
    'clipMissing',
    'propAssetMissing',
    'gearAssetMissing',
  ]);
  expect(TOWN_ACTION_OUTCOMES).toEqual(['finished', 'cancelled', 'interrupted', 'disposed']);
  expect(TOWN_ACTION_INTERRUPT_REASONS).toEqual([
    'superseded',
    'sceneChanged',
    'participantRemoved',
    'contextLost',
  ]);
});

describe('validateTownActionRequest', () => {
  const glassRef = { kind: 'item', id: 'glass' };
  test.each([
    ['a oneShot drink with a handoff', drink],
    ['a sustained sit on a spot', sit],
    ['an animal actor', catSit],
    ['every ref kind', everyRef],
  ])('%s has no problems', (_name, request) => {
    expect(validateTownActionRequest(request)).toEqual([]);
  });

  const bad = (patch: Record<string, unknown>): TownActionRequest =>
    ({ ...drink, ...patch });
  const glass = { kind: 'item', id: 'glass' };

  test.each<[string, TownActionRequest, string]>([
    ['version', bad({ version: 2 }), 'unsupported version 2'],
    ['empty actionId', bad({ actionId: '' }), 'empty actionId'],
    ['action name', bad({ action: 'Drink' }), 'action "Drink" is not lowerCamelCase'],
    ['action with a dash', bad({ action: 'wash-hands' }), 'action "wash-hands" is not lowerCamelCase'],
    ['mode', bad({ mode: 'forever' }), 'unknown mode "forever"'],
    ['empty roomId', bad({ roomId: '' }), 'empty roomId'],
    ['actor kind', bad({ actor: { kind: 'robot', id: 'x' } }), 'actor has unknown kind "robot"'],
    ['actor id', bad({ actor: { kind: 'actor', id: '' } }), 'actor has an empty id'],
    ['partner kind', bad({ partner: { kind: 'item', id: 'x' } }), 'partner has unknown kind "item"'],
    ['partner id', bad({ partner: { kind: 'actor', id: '' } }), 'partner has an empty id'],
    ['target kind', bad({ target: { kind: 'sky', id: 'x' } }), 'target has unknown kind "sky"'],
    ['target id', bad({ target: { kind: 'spot', id: '' } }), 'target has an empty id'],
    [
      'point target',
      bad({ target: { kind: 'point', point: { x: Number.NaN, y: 0 } } }),
      'target point is not finite',
    ],
    ['vessel id', bad({ vessel: { kind: 'item', id: '' } }), 'vessel has an empty id'],
    ['gear kind', bad({ gear: [{ kind: 'item', id: 'a' }] }), 'gear has unknown kind'],
    ['gear id', bad({ gear: [{ kind: 'gear', id: '' }] }), 'gear has an empty id'],
    [
      'partner is the actor',
      bad({ partner: { kind: 'actor', id: 'abuela' } }),
      'partner "abuela" is the actor',
    ],
    [
      'duplicate gear',
      bad({
        gear: [
          { kind: 'gear', id: 'apron' },
          { kind: 'gear', id: 'apron' },
        ],
      }),
      'duplicate gear id "apron"',
    ],
    [
      'vessel is the target',
      bad({ target: glass, vessel: glass }),
      'vessel "glass" is the target',
    ],
    [
      'contact empty id',
      bad({ contacts: [{ id: '', effect: 'touch', prop: null }] }),
      'contact has an empty id',
    ],
    [
      'duplicate contact',
      bad({
        contacts: [
          { id: 'c', effect: 'touch', prop: null },
          { id: 'c', effect: 'touch', prop: null },
        ],
      }),
      'duplicate contact id "c"',
    ],
    [
      'contact effect',
      bad({ contacts: [{ id: 'c', effect: 'poke', prop: null }] }),
      'contact "c" has unknown effect "poke"',
    ],
    [
      'contact prop id',
      bad({ contacts: [{ id: 'c', effect: 'touch', prop: { kind: 'item', id: '' } }] }),
      'contact "c" prop has an empty id',
    ],
    [
      'grab without prop',
      bad({ contacts: [{ id: 'c', effect: 'grab', prop: null }] }),
      'contact "c" (grab) has no prop',
    ],
    [
      'release without prop',
      bad({ contacts: [{ id: 'c', effect: 'release', prop: null }] }),
      'contact "c" (release) has no prop',
    ],
    [
      'handOff without prop',
      bad({ contacts: [{ id: 'c', effect: 'handOff', prop: null }] }),
      'contact "c" (handOff) has no prop',
    ],
    [
      'handOff without partner',
      bad({ partner: null, contacts: [{ id: 'c', effect: 'handOff', prop: glass }] }),
      'contact "c" (handOff) has no partner',
    ],
    [
      'two handOffs of one prop',
      bad({
        contacts: [
          { id: 'c1', effect: 'handOff', prop: glass },
          { id: 'c2', effect: 'handOff', prop: glass },
        ],
      }),
      'prop "glass" is handed off more than once',
    ],
  ])('%s is reported', (_name, request, problem) => {
    expect(validateTownActionRequest(request).some((text) => text.includes(problem))).toBe(true);
  });

  test('the actor must hold a prop to release or hand it off', () => {
    const grabGlass = { id: 'g', effect: 'grab', prop: glassRef };
    const handGlass = { id: 'h', effect: 'handOff', prop: glassRef };
    const releaseGlass = { id: 'r', effect: 'release', prop: glassRef };
    const held = (problems: readonly string[]): boolean =>
      problems.some((text) => text.includes('does not hold'));
    const none = { vessel: null, target: { kind: 'spot', id: 'table' } };

    const codex = bad({
      ...none,
      vessel: null,
      contacts: [grabGlass, handGlass, releaseGlass],
    });
    expect(validateTownActionRequest(codex)).toEqual([
      'contact "r" (release) uses prop "glass" the actor does not hold',
    ]);
    expect(held(validateTownActionRequest(bad({ ...none, contacts: [handGlass] })))).toBe(true);
    expect(held(validateTownActionRequest(bad({ ...none, contacts: [releaseGlass] })))).toBe(true);
    expect(validateTownActionRequest(bad({ contacts: [releaseGlass] }))).toEqual([]);
    expect(
      validateTownActionRequest(
        bad({ ...none, contacts: [grabGlass, releaseGlass, { ...grabGlass, id: 'g2' }, handGlass] }),
      ),
    ).toEqual([]);
    expect(validateTownActionRequest(bad({ contacts: [handGlass, handGlass] }))).toContain(
      'prop "glass" is handed off more than once',
    );
  });

  test('a touch contact may have no prop, and zero contacts is fine for both modes', () => {
    const touch = bad({ contacts: [{ id: 'c', effect: 'touch', prop: null }] });
    expect(validateTownActionRequest(touch)).toEqual([]);
    expect(validateTownActionRequest(bad({ contacts: [] }))).toEqual([]);
    expect(validateTownActionRequest(sit)).toEqual([]);
  });
});

describe('the JSON codec', () => {
  test.each([
    ['drink', drink],
    ['sit', sit],
    ['an animal actor', catSit],
    ['every ref kind', everyRef],
  ])('%s round-trips through JSON text', (_name, request) => {
    const json = townActionRequestToJson(request);
    const back = JSON.parse(JSON.stringify(json)) as unknown;
    expect(back).toEqual(json);
    expect(parseTownActionRequest(back)).toEqual(request);
  });

  test('every field is written, null and empty included', () => {
    expect(Object.keys(townActionRequestToJson(sit)).sort()).toEqual(
      [
        'action',
        'actionId',
        'actor',
        'contacts',
        'gear',
        'mode',
        'partner',
        'roomId',
        'target',
        'version',
        'vessel',
      ].sort(),
    );
    expect(townActionRequestToJson(sit)['partner']).toBeNull();
    expect(townActionRequestToJson(sit)['contacts']).toEqual([]);
  });

  test('an old, minimal payload parses with defaults', () => {
    const request = parseTownActionRequest({
      version: 1,
      actionId: 'a',
      action: 'sit',
      mode: 'sustained',
      roomId: 'r',
      actor: { kind: 'actor', id: 'me' },
    });
    expect(request).toEqual({
      version: 1,
      actionId: 'a',
      action: 'sit',
      mode: 'sustained',
      roomId: 'r',
      actor: { kind: 'actor', id: 'me' },
      target: null,
      vessel: null,
      gear: [],
      partner: null,
      contacts: [],
    });
  });

  test('unknown extra keys are ignored', () => {
    const json = { ...townActionRequestToJson(sit), future: true };
    const parsed = parseTownActionRequest({ ...json, actor: { kind: 'actor', id: 'me', x: 1 } });
    expect(parsed.actor).toEqual({ kind: 'actor', id: 'me' });
    expect(parsed).not.toHaveProperty('future');
  });

  test('version 2 parses, and validation reports it', () => {
    const parsed = parseTownActionRequest({ ...townActionRequestToJson(sit), version: 2 });
    expect(validateTownActionRequest(parsed)).toContain('unsupported version 2');
  });

  const base = townActionRequestToJson(sit);
  test.each<[string, unknown]>([
    ['a non-object', 'sit'],
    ['null', null],
    ['an array', []],
    ['a missing version', { ...base, version: undefined }],
    ['a string version', { ...base, version: '1' }],
    ['a number actionId', { ...base, actionId: 3 }],
    ['an unknown mode', { ...base, mode: 'forever' }],
    ['a missing actor', { ...base, actor: undefined }],
    ['an unknown actor kind', { ...base, actor: { kind: 'item', id: 'x' } }],
    ['an unknown target kind', { ...base, target: { kind: 'sky', id: 'x' } }],
    ['a point target without numbers', { ...base, target: { kind: 'point', point: { x: 'a', y: 1 } } }],
    ['a gear that is not gear', { ...base, gear: [{ kind: 'item', id: 'x' }] }],
    ['gear that is not a list', { ...base, gear: 'apron' }],
    ['a vessel that is not an item', { ...base, vessel: { kind: 'gear', id: 'x' } }],
    ['an unknown effect', { ...base, contacts: [{ id: 'c', effect: 'poke', prop: null }] }],
    ['a contact that is not an object', { ...base, contacts: [1] }],
  ])('%s throws a TypeError', (_name, json) => {
    expect(() => parseTownActionRequest(json)).toThrow(TypeError);
  });
});

describe('supportsTownStageActions', () => {
  const noop = (): void => undefined;
  const stage: TownStage = {
    apply: noop,
    send: noop,
    subscribe: () => noop,
    resize: noop,
    setActive: noop,
    dispose: noop,
  };
  const full = {
    ...stage,
    townActionSupport: support,
    startAction: noop,
    releaseAction: noop,
    cancelAction: noop,
    subscribeActions: () => noop,
  };
  const guard = (value: unknown): boolean => supportsTownStageActions(value as TownStage);

  test('a stage with only the TownStage methods is not a match', () => {
    expect(guard(stage)).toBe(false);
  });

  test('a full fake is a match', () => {
    expect(guard(full)).toBe(true);
  });

  test.each(['startAction', 'releaseAction', 'cancelAction', 'subscribeActions'])(
    'a missing %s is not a match',
    (name) => {
      expect(guard({ ...full, [name]: undefined })).toBe(false);
    },
  );

  test.each<[string, unknown]>([
    ['support version 2', { ...support, version: 2 }],
    ['support missing', undefined],
    ['support null', null],
    ['support a string', 'yes'],
    ['actions not a list', { ...support, actions: 'drink' }],
  ])('%s is not a match', (_name, townActionSupport) => {
    expect(guard({ ...full, townActionSupport })).toBe(false);
  });

  test('it never throws', () => {
    const hostile = new Proxy(
      {},
      {
        get() {
          throw new Error('no');
        },
      },
    );
    expect(guard(hostile)).toBe(false);
    expect(guard(null)).toBe(false);
    expect(guard(undefined)).toBe(false);
    expect(guard(3)).toBe(false);
  });
});

describe('townActionRejection', () => {
  const withRequest = (patch: Record<string, unknown>): TownActionRequest =>
    ({ ...drink, ...patch });
  const reject = (request: TownActionRequest, withSupport: TownActionSupport = support) =>
    townActionRejection(request, snapshot, withSupport);

  test('a valid request is accepted', () => {
    expect(reject(drink)).toBeNull();
    expect(reject(sit)).toBeNull();
    expect(reject(catSit)).toBeNull();
  });

  test('unsupportedVersion comes before invalidRequest', () => {
    expect(reject(withRequest({ version: 2, actionId: '' }))).toBe('unsupportedVersion');
  });

  test('invalidRequest comes before unsupportedAction', () => {
    expect(reject(withRequest({ actionId: '', action: 'dance' }))).toBe('invalidRequest');
  });

  test('unsupportedAction: an unknown name, sustained, or handOff the stage cannot do', () => {
    expect(reject(withRequest({ action: 'dance', roomId: 'elsewhere' }))).toBe('unsupportedAction');
    expect(reject(sit, { ...support, sustained: false })).toBe('unsupportedAction');
    expect(reject(drink, { ...support, handOff: false })).toBe('unsupportedAction');
  });

  test('wrongRoom comes before unknownActor', () => {
    expect(
      reject(withRequest({ roomId: 'family_house_kitchen', actor: { kind: 'actor', id: 'nobody' } })),
    ).toBe('wrongRoom');
  });

  test('unknownActor: the actor or the partner is not in the snapshot', () => {
    expect(reject(withRequest({ actor: { kind: 'actor', id: 'nobody' } }))).toBe('unknownActor');
    expect(reject(withRequest({ partner: { kind: 'actor', id: 'nobody' } }))).toBe('unknownActor');
  });

  test('an animal actor or partner is left to the stage', () => {
    expect(reject(withRequest({ partner: { kind: 'animal', id: 'nobody' } }))).toBeNull();
  });

  test('unknownTarget: an actor or item target, vessel or contact prop that is not there', () => {
    expect(reject(withRequest({ target: { kind: 'actor', id: 'nobody' } }))).toBe('unknownTarget');
    expect(reject(withRequest({ target: { kind: 'item', id: 'nothing' } }))).toBe('unknownTarget');
    expect(reject(withRequest({ vessel: { kind: 'item', id: 'nothing' } }))).toBe('unknownTarget');
    expect(
      reject(
        withRequest({
          contacts: [{ id: 'c', effect: 'grab', prop: { kind: 'item', id: 'nothing' } }],
        }),
      ),
    ).toBe('unknownTarget');
  });

  test('a hidden item as the vessel or a contact prop is an unknownTarget', () => {
    expect(reject(withRequest({ vessel: { kind: 'item', id: 'ghost' } }))).toBe('unknownTarget');
    expect(
      reject(
        withRequest({ contacts: [{ id: 'c', effect: 'grab', prop: { kind: 'item', id: 'ghost' } }] }),
      ),
    ).toBe('unknownTarget');
  });

  test('spot and point targets and gear are left to the stage', () => {
    expect(reject(withRequest({ target: { kind: 'spot', id: 'nowhere' } }))).toBeNull();
    expect(reject(withRequest({ gear: [{ kind: 'gear', id: 'anything' }] }))).toBeNull();
  });
});

describe('compatibility with the TownStage contract', () => {
  test('a snapshot without any new field still validates, at version 1', () => {
    expect(TOWN_STAGE_CONTRACT_VERSION).toBe(1);
    expect(snapshot.version).toBe(1);
    expect(validateTownStageSnapshot(snapshot)).toEqual([]);
  });

  test('the five commands and the event shapes still compile', () => {
    const commands: readonly TownStageCommand[] = [
      { type: 'walkTo', requestId: '1', actorId: 'me', to: { x: 0, y: 0 } },
      { type: 'turnTo', requestId: '2', actorId: 'me', target: { kind: 'actor', id: 'abuela' } },
      { type: 'focusCamera', requestId: '3', target: { kind: 'item', id: 'glass' } },
      { type: 'playAnimation', requestId: '4', actorId: 'me', animation: 'wave' },
      { type: 'pulse', requestId: '5', target: { kind: 'doorway', id: 'door' } },
    ];
    const events: readonly TownStageEvent[] = [
      { type: 'ready', sceneId: 's' },
      { type: 'tap', target: { kind: 'point', point: { x: 0, y: 0 } }, point: { x: 0, y: 0 } },
      { type: 'completed', requestId: '1' },
      { type: 'rejected', requestId: '1', reason: 'disposed' },
      { type: 'contextLost' },
      { type: 'contextRestored' },
      { type: 'error', code: 'sceneMissing', detail: 'd' },
    ];
    expect(commands.map((command) => command.type)).toEqual([
      'walkTo',
      'turnTo',
      'focusCamera',
      'playAnimation',
      'pulse',
    ]);
    expect(events).toHaveLength(7);
  });
});
