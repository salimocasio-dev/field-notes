import type { ExtendedDeclarativeQuestInput, QuestLine, SpeechResult } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { DeclarativeFamilyHouseAdapter, FAMILY_HOUSE_ROOMS, type FamilyHouseQuestCues, type FamilyHouseStep } from '../src/index';
import { door, fixture, fixtureManifest, greeter, lines, point, room, talk } from './quest-fixtures';
import { loadFamilyHouseFixture } from './family-house-fixture';

const aliases = {
  enter: 'q0SayMami', offer: 'q6JuiceOffer', speak: 'q6DrinkJuice',
  drink: 'q7PickGlass', pause: 'q7Goodbye', bed: 'q15SleepBed',
} satisfies Record<string, FamilyHouseStep>;
const mapStep = (_questId: string, id: string): FamilyHouseStep => {
  if (Object.hasOwn(aliases, id)) return aliases[id as keyof typeof aliases];
  throw new Error(`Unknown test step ${id}`);
};

const speech = (value: string): SpeechResult => ({ alternatives: [value], error: null, confidence: 0.95, msToSound: 120 });
function required<T>(value: T | null | undefined): T {
  if (value == null) throw new Error('Expected an available Family House view or line');
  return value;
}

const line = required(lines[0]);

function scenario() {
  const quests: ExtendedDeclarativeQuestInput = {
    questId: 'quest_house_00', prerequisites: [], startRoomId: 'hall',
    steps: [
      {
        ...talk(), stepId: 'enter', targetRoomId: 'kitchen', targetEntityId: 'garden-gate',
        trigger: { kind: 'useDoor', doorId: 'garden-gate' }, doorway: 'unhelped',
      },
      {
        ...talk(), stepId: 'offer', targetRoomId: 'garden', inkKnot: 'ask',
        trigger: { kind: 'choice', buttons: true, speech: { turnSlotId: 'offer', turnKind: 'elige' }, options: [
          { optionId: 'yes', entityIds: ['greeter'], effects: [{ kind: 'giveProp', propId: 'cup' }], lines: [line] },
          { optionId: 'no', entityIds: ['key'], effects: [{ kind: 'giveProp', propId: 'cup' }], lines: [line] },
        ] },
      },
      {
        ...talk(), stepId: 'speak', targetRoomId: 'garden', targetEntityId: 'cook',
        trigger: { kind: 'speech', turnSlotId: 'plain', turnKind: 'plain' },
        effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
      },
      {
        ...talk(), stepId: 'drink', targetRoomId: 'garden', targetEntityId: 'cup',
        trigger: { kind: 'useHeld', propId: 'cup' }, effects: [{ kind: 'takeProp', propId: 'cup' }],
      },
      { ...talk(), stepId: 'pause', targetRoomId: 'garden', trigger: { kind: 'wait', milliseconds: 20 } },
      {
        ...talk(), stepId: 'bed', targetRoomId: 'garden', targetEntityId: 'key',
        trigger: { kind: 'sleep', entityId: 'key' }, effects: [{ kind: 'proveNeed', need: 'rest' }],
      },
    ],
  };
  const input = fixture({
    quests, completedQuestIds: ['external'], resolveKnot: () => [line],
    rooms: [
      room('hall', { doors: [door('side-door', 'kitchen'), door('hall-kitchen', 'kitchen', 'bidirectional')] }),
      room('kitchen', { doors: [door('garden-gate', 'garden', 'bidirectional')] }),
      room('garden', { npcAnchors: [greeter], propAnchors: [{ propId: 'key', position: point() }] }),
    ],
    lockedDoorIds: ['side-door'],
  });
  let day = 8;
  const options = {
    mapStep,
    mapRoom: (roomId: string) => roomId === 'hall' ? FAMILY_HOUSE_ROOMS.front
      : roomId === 'kitchen' ? FAMILY_HOUSE_ROOMS.kitchen : FAMILY_HOUSE_ROOMS.bedroom,
    mapHeldItem: () => 'item_water',
    speechAvailable: true,
    matchSpeech: (result: SpeechResult, { turnSlotId }: { turnSlotId: string }) => {
      const answer = result.alternatives[0];
      if (turnSlotId === 'offer') return answer === 'yes' ? { optionId: 'yes' } : null;
      return answer === 'water' ? {} : null;
    },
    getTownDay: () => day,
  };
  return {
    adapter: new DeclarativeFamilyHouseAdapter(input, options),
    restore: () => new DeclarativeFamilyHouseAdapter(input, options),
    nextDay: () => { day += 1; },
  };
}

function play(house: DeclarativeFamilyHouseAdapter): boolean {
  const view = required(house.view());
  const playback = required(view.playback);
  return house.apply(view.cue, { kind: 'played', lineKey: playback.lineKey, clipId: playback.clipId });
}

describe('Declarative Family House adapter', () => {
  it('routes via usable unlocked doors, projects same-room door targets, and rejects stale cues and lines', () => {
    const { adapter: house } = scenario();
    const start = required(house.view());
    expect(start).toMatchObject({
      step: 'q0SayMami', quest: 0, room: FAMILY_HOUSE_ROOMS.front, doorway: 'unhelped',
      doorTarget: 'hall-kitchen', completedQuests: ['external'], needsSleep: false, heldItemId: null,
    });
    expect(house.view()?.cue).toBe(start.cue);
    expect(house.apply(start.cue, { kind: 'door', id: 'side-door' })).toBe(false);
    expect(house.view()?.cue).toBe(start.cue);
    expect(house.apply(start.cue, { kind: 'door', id: 'hall-kitchen' })).toBe(true);
    const inKitchen = required(house.view());
    expect(inKitchen).toMatchObject({ room: FAMILY_HOUSE_ROOMS.kitchen, doorTarget: 'garden-gate' });
    expect(house.apply(start.cue, { kind: 'door', id: 'garden-gate' })).toBe(false);
    expect(house.apply(inKitchen.cue, { kind: 'door', id: 'garden-gate' })).toBe(true);
    const prompt = required(house.view());
    expect(prompt).toMatchObject({ step: 'q6JuiceOffer', quest: 6, canSpeak: false, playback: { clipId: 'cup-clip' } });
    expect(house.apply(prompt.cue, { kind: 'npc', id: 'cook' })).toBe(false);
    expect(house.apply(prompt.cue, { kind: 'played', lineKey: 'wrong', clipId: 'cup-clip' })).toBe(false);
    expect(house.view()?.cue).toBe(prompt.cue);
    expect(house.apply(prompt.cue, { kind: 'npc', id: 'greeter' })).toBe(true);
    const response = required(house.view());
    expect(response.playback?.lineKey).not.toBe(prompt.playback?.lineKey);
    expect(house.apply(response.cue, { kind: 'played', lineKey: required(prompt.playback).lineKey, clipId: 'cup-clip' })).toBe(false);
    expect(play(house)).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q6DrinkJuice', canSpeak: true, heldItemId: 'item_water' });
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('wrong') })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q6DrinkJuice', canSpeak: true });
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('water') })).toBe(true);
    expect(house.snapshot.context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    expect(house.view()).toMatchObject({ heldPropId: 'porch_water_glass_full', heldLiquidId: 'water', heldCanDrink: true });
  });

  it('shows yes/no buttons in quiet mode, handles fallback, partial wait and host-confirmed sleep after restore', () => {
    const { adapter: house, restore, nextDay } = scenario();
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'hall-kitchen' })).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'garden-gate' })).toBe(true);
    expect(play(house)).toBe(true);
    const live = required(house.view());
    expect(live).toMatchObject({ choices: ['yes', 'no'], canSpeak: true });
    house.setQuietMode(true);
    const quiet = required(house.view());
    expect(quiet).toMatchObject({ choices: ['yes', 'no'], canSpeak: false });
    expect(house.apply(live.cue, { kind: 'speech', result: speech('yes') })).toBe(false);
    expect(house.apply(quiet.cue, { kind: 'choice', option: 'no' })).toBe(true);
    expect(play(house)).toBe(true);
    expect(house.snapshot.context.checks).toEqual([{ itemId: 'cup-word', passed: false }]);
    expect(house.apply(required(house.view()).cue, { kind: 'useHeld' })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q7Goodbye', waitsForTimeout: true, waitMilliseconds: 20 });
    expect(house.advanceTime(required(house.view()).cue, 10)).toBe(true);
    expect(house.view()?.waitMilliseconds).toBe(10);
    expect(house.apply(required(house.view()).cue, { kind: 'timeout' })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q15SleepBed', needsSleep: false });
    expect(house.apply(required(house.view()).cue, { kind: 'prop', id: 'cup' })).toBe(false);
    expect(house.apply(required(house.view()).cue, { kind: 'prop', id: 'key' })).toBe(true);
    expect(house.advanceTime(required(house.view()).cue, 86_400_000)).toBe(false);
    const resumed = restore();
    resumed.restore(house.serialize());
    expect(resumed.view()?.needsSleep).toBe(true);
    expect(resumed.sleep(required(resumed.view()).cue)).toBe(false);
    nextDay();
    expect(resumed.sleep(required(resumed.view()).cue)).toBe(true);
    expect(resumed.view()).toMatchObject({
      step: 'q15Done', quest: 15, needsSleep: false,
      provenNeeds: ['rest'], completedQuests: ['external', 'quest_house_00'],
    });
  });
});

const front = FAMILY_HOUSE_ROOMS.front;
const living = FAMILY_HOUSE_ROOMS.living;
const bedroom = FAMILY_HOUSE_ROOMS.bedroom;

function localSpeechQuest() {
  return fixture({
    manifest: { ...fixtureManifest, rooms: [front] },
    rooms: [room(front)],
    quests: {
      questId: 'quest_house_00', startRoomId: front, prerequisites: [],
      steps: [
        {
          ...talk(), stepId: 'q0SayMami_speech', targetRoomId: front,
          trigger: { kind: 'speech', turnSlotId: 'q0SayMami', turnKind: 'tutorial' },
          effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
        },
        {
          ...talk(), stepId: 'q1MeetAbuela_speech', targetRoomId: front,
          trigger: { kind: 'speech', turnSlotId: 'S01', turnKind: 'plain' },
          effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
        },
        {
          ...talk(), stepId: 'q2HowAreYou', targetRoomId: front,
          trigger: { kind: 'speech', turnSlotId: 'S02', turnKind: 'plain' },
          effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
        },
      ],
    },
  });
}

describe('authored Family House turns', () => {
  it('assists after two valid custom misses or timeout without cues and keeps the next turn live', () => {
    const input = localSpeechQuest();
    const options = { speechAvailable: true, matchSpeech: (result: SpeechResult) =>
      result.alternatives[0] === 'recognized' ? {} : null };
    const house = new DeclarativeFamilyHouseAdapter(input, options);
    const start = required(house.view());
    expect(start).toMatchObject({ step: 'q0SayMami', canSpeak: true, waitsForTimeout: true });
    expect(house.apply(start.cue, { kind: 'speech', result: speech('  ') })).toBe(false);
    expect(house.view()?.cue).toBe(start.cue);
    expect(house.apply(start.cue, { kind: 'speech', result: speech('miss') })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q0SayMami', canSpeak: true });
    expect(house.snapshot.context.checks).toEqual([]);
    const resumed = new DeclarativeFamilyHouseAdapter(input, options);
    resumed.restore(house.serialize());
    expect(resumed.apply(required(resumed.view()).cue, { kind: 'speech', result: speech('another miss') })).toBe(true);
    expect(resumed.view()).toMatchObject({ step: 'q1MeetAbuela', canSpeak: true, waitsForTimeout: true });
    expect(resumed.apply(required(resumed.view()).cue, { kind: 'timeout' })).toBe(true);
    expect(resumed.view()).toMatchObject({ step: 'q2HowAreYou', canSpeak: true, waitsForTimeout: true });
    expect(resumed.apply(required(resumed.view()).cue, { kind: 'speech', result: speech('recognized') })).toBe(true);
    expect(resumed.snapshot.context.checks.map(({ passed }) => passed)).toEqual([false, false, true]);
  });

  it('selects gendered result lines, plays a first tutorial miss and replaces success on assistance', () => {
    const clip = (audioClipId: string): QuestLine => ({ ...line, audioClipId });
    const json = localSpeechQuest();
    const quests = {
      questId: 'quest_house_00', startRoomId: front, prerequisites: [],
      steps: [
        {
          ...talk(), stepId: 'q0SayMami', targetRoomId: front, trigger: { kind: 'talkTo', npcId: 'greeter' },
        },
        {
          ...talk(), stepId: 'q0SayMami_speech', targetRoomId: front,
          trigger: { kind: 'speech', turnSlotId: 'q0SayMami', turnKind: 'tutorial' },
          lines: [clip('success')], helpLine: clip('first-miss'),
        },
      ],
    } satisfies ExtendedDeclarativeQuestInput;
    const cues: FamilyHouseQuestCues = {
      boy: { q0SayMami_result: [clip('boy-result')] },
      girl: { q0SayMami_result: [clip('girl-result')], q0SayMami_speech_assisted: [clip('assisted')] },
    };
    const input = {
      ...json, rooms: [room(front, { npcAnchors: [greeter] })], quests, gender: 'girl' as const,
      manifest: { ...fixtureManifest, rooms: [front], audioClips: ['boy-result', 'girl-result', 'first-miss', 'success', 'assisted'] },
    };
    const house = new DeclarativeFamilyHouseAdapter(input, { cues, speechAvailable: true, matchSpeech: () => null });
    expect(house.apply(required(house.view()).cue, { kind: 'npc', id: 'greeter' })).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('girl-result');
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('no match') })).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('first-miss');
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'timeout' })).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('assisted');
    expect(play(house)).toBe(true);
    expect(house.view()?.step).toBe('q15Done');
    expect(() => new DeclarativeFamilyHouseAdapter(input, { cues: {
      ...cues, girl: { q0SayMami_result: [clip('unknown')] },
    } })).toThrow(/Family House cue.*audioClipId/);
  });

  it('uses the actual recognizer redirect and models only unspoken choice picks', async () => {
    const { pack, options } = await loadFamilyHouseFixture();
    const clip = (audioClipId: string): QuestLine => ({ ...line, audioClipId });
    const manifest = { ...fixtureManifest, rooms: [front, living], audioClips: ['model', 'now', 'redirect', 'option-model', 'answer'] };
    const quests = {
      questId: 'quest_house_06', startRoomId: front, prerequisites: [],
      steps: [
        {
          ...talk(), stepId: 'q6AskWater', targetRoomId: front,
          trigger: { kind: 'speech', turnSlotId: 'S04', turnKind: 'plain' },
        },
        {
          ...talk(), stepId: 'q6JuiceOffer', targetRoomId: front,
          trigger: {
            kind: 'choice', buttons: true, speech: { turnSlotId: 'S05', turnKind: 'elige' }, options: [
              { optionId: 'yes', entityIds: ['greeter'], lines: [clip('answer')], effects: [] },
              { optionId: 'no', entityIds: [], lines: [clip('answer')], effects: [] },
            ],
          },
        },
      ],
    } satisfies ExtendedDeclarativeQuestInput;
    const boy = {
      q6AskWater_model: [clip('model')], house_now_you: [clip('now')],
      q6AskWater_redirect1: [clip('redirect')], q6JuiceOffer_yes_model: [clip('option-model')],
    };
    const input = fixture({
      manifest, quests, rooms: [
        room(front, { npcAnchors: [greeter], doors: [door('hall-kitchen', living, 'bidirectional')] }), room(living),
      ],
    });
    const newHouse = () => new DeclarativeFamilyHouseAdapter(input, {
      cues: { boy, girl: boy }, speechAvailable: true, recognizer: { pack, houseTurns: options.houseTurns },
    });
    const house = newHouse();
    expect(house.view()).toMatchObject({ canSpeak: false, playback: { clipId: 'model' } });
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'hall-kitchen' })).toBe(false);
    expect(play(house)).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('now');
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('agua') })).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('redirect');
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('por favor') })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q6JuiceOffer', canSpeak: true });
    const ready = house.serialize();
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('sí') })).toBe(true);
    expect(house.view()?.playback?.clipId).toBe('answer');
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'hall-kitchen' })).toBe(false);
    const button = newHouse();
    button.restore(ready);
    expect(button.apply(required(button.view()).cue, { kind: 'timeout' })).toBe(true);
    expect(button.view()).toMatchObject({ canSpeak: false, choices: ['yes', 'no'] });
    expect(button.apply(required(button.view()).cue, { kind: 'choice', option: 'yes' })).toBe(true);
    expect(button.view()?.playback?.clipId).toBe('option-model');
    expect(play(button)).toBe(true);
    expect(button.view()?.playback?.clipId).toBe('answer');
    const tap = newHouse();
    tap.restore(ready);
    expect(tap.apply(required(tap.view()).cue, { kind: 'npc', id: 'greeter' })).toBe(true);
    expect(tap.view()?.playback?.clipId).toBe('option-model');
  });

  it('keeps porch actions local, guides travel, and arms Q15 sleep from the single bed tap', () => {
    const porchDoor = 'door_to_living';
    const loftDoor = 'door_to_bedroom';
    const quests = [{
      questId: 'quest_house_08', startRoomId: front, prerequisites: [],
      steps: [
        {
          ...talk(), stepId: 'q8TapHouse', targetRoomId: front, targetEntityId: 'greeter',
          trigger: { kind: 'tapAny', entityIds: ['greeter', porchDoor] }, inkKnot: 'housePrompt',
        },
        {
          ...talk(), stepId: 'q8OpenDoorPapi', targetRoomId: front, targetEntityId: porchDoor,
          trigger: { kind: 'useDoor', doorId: porchDoor },
        },
        {
          ...talk(), stepId: 'q8EnterLiving', targetRoomId: living, targetEntityId: porchDoor,
          trigger: { kind: 'enterRoom', roomId: living }, inkKnot: 'move', helpLine: line, doorway: 'unhelped',
          interruptibleAudio: false,
        },
      ],
    }, {
      questId: 'quest_house_15', startRoomId: front, prerequisites: ['quest_house_08'],
      steps: [
        {
          ...talk(), stepId: 'q15GoBedroom', targetRoomId: bedroom, targetEntityId: loftDoor,
          trigger: { kind: 'enterRoom', roomId: bedroom },
        },
        {
          ...talk(), stepId: 'q15SleepBed', targetRoomId: bedroom, targetEntityId: 'key',
          trigger: { kind: 'tap', entityId: 'key' },
        },
        {
          ...talk(), stepId: 'q15SleepBed_sleep', targetRoomId: bedroom, targetEntityId: 'key',
          trigger: { kind: 'sleep', entityId: 'key' },
        },
      ],
    }] satisfies ExtendedDeclarativeQuestInput[];
    const input = fixture({
      quests, rooms: [
        room(front, { npcAnchors: [greeter], doors: [door(porchDoor, living), door('side-door', bedroom)] }),
        room(living, { doors: [door(loftDoor, bedroom)] }),
        room(bedroom, { propAnchors: [{ propId: 'key', position: point() }] }),
      ],
      manifest: { ...fixtureManifest, rooms: [front, living, bedroom], doors: [porchDoor, loftDoor, 'side-door'] },
    });
    let day = 7;
    const cues = { housePrompt: [line], move: [line], q15SleepBed_result: [line] };
    const house = new DeclarativeFamilyHouseAdapter(input, { getTownDay: () => day, cues: { boy: cues, girl: cues } });
    expect(house.view()).toMatchObject({ doorTarget: porchDoor, playback: { clipId: 'cup-clip' } });
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'side-door' })).toBe(false);
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: porchDoor })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q8OpenDoorPapi', room: front, doorTarget: porchDoor });
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: porchDoor })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q8EnterLiving', room: front, doorway: 'unhelped' });
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: porchDoor })).toBe(false);
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: 'side-door' })).toBe(true);
    expect(house.view()).toMatchObject({ room: front, doorway: 'guided', playback: { clipId: 'cup-clip' } });
    expect(play(house)).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: porchDoor })).toBe(true);
    expect(house.view()).toMatchObject({ room: living, step: 'q15GoBedroom', doorTarget: loftDoor });
    expect(house.apply(required(house.view()).cue, { kind: 'door', id: loftDoor })).toBe(true);
    expect(house.apply(required(house.view()).cue, { kind: 'prop', id: 'key' })).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q15SleepBed', needsSleep: false, playback: { clipId: 'cup-clip' } });
    expect(play(house)).toBe(true);
    expect(house.view()).toMatchObject({ step: 'q15SleepBed', needsSleep: true });
    expect(house.sleep(required(house.view()).cue)).toBe(false);
    day += 1;
    expect(house.sleep(required(house.view()).cue)).toBe(true);
    expect(house.view()?.step).toBe('q15Done');

    const crossing = new DeclarativeFamilyHouseAdapter({ ...input, quests: {
      questId: 'quest_house_15', startRoomId: front, prerequisites: [],
      steps: [{
        ...talk(), stepId: 'q15CheckAbre', targetRoomId: front, targetEntityId: porchDoor,
        trigger: { kind: 'useDoor', doorId: porchDoor },
      }],
    } });
    expect(crossing.apply(required(crossing.view()).cue, { kind: 'door', id: porchDoor })).toBe(true);
    expect(crossing.view()?.room).toBe(living);
  });

  it.each([['porch_water_glass_full', 'item_water', 'water'], ['porch_juice_glass_full', 'item_juice', 'juice']])(
    'projects held %s using the default Family House item mapping', (propId, heldItemId, heldLiquidId) => {
      const house = new DeclarativeFamilyHouseAdapter(fixture({
        manifest: { ...fixtureManifest, rooms: [front], props: [propId] },
        rooms: [room(front)], heldPropIds: [propId],
        quests: {
          questId: 'quest_house_06', startRoomId: front, prerequisites: [],
          steps: [{
            ...talk(), stepId: 'q6DrinkWater', targetRoomId: front, targetEntityId: propId,
            trigger: { kind: 'useHeld', propId },
          }],
        },
      }));
      expect(house.view()).toMatchObject({ heldPropId: propId, heldItemId, heldLiquidId, heldCanDrink: true });
    },
  );
});

describe('Family House fast taps during audio', () => {
  it('takes the Q1 door, window and Abuela taps in sequence and commits reactions only for valid inputs', () => {
    const porchDoor = 'door_to_living';
    const abuela = { npcId: 'abuela', position: point() };
    const mama = { npcId: 'mama', position: point() };
    const clip = (audioClipId: string): QuestLine => ({ ...line, speakerId: 'mama', audioClipId });
    const clips = ['ask-door', 'door-praise', 'ask-window', 'window-praise', 'wrong', 'abuela-praise'];
    const manifest = {
      ...fixtureManifest, rooms: [front, living], doors: [porchDoor], audioClips: clips,
      npcs: ['abuela', 'mama'], props: ['porch_shutters', 'porch_table_water'],
    };
    const quests = {
      questId: 'quest_house_01', startRoomId: front, prerequisites: [],
      steps: [
        {
          ...talk(), stepId: 'q1TapDoor', targetRoomId: front, targetEntityId: porchDoor,
          trigger: { kind: 'useDoor', doorId: porchDoor }, inkKnot: 'askDoor',
          lines: [clip('door-praise')], effects: [{ kind: 'setState', key: 'doorAcknowledged', value: true }],
        },
        {
          ...talk(), stepId: 'q1TapWindow', targetRoomId: front, targetEntityId: 'porch_shutters',
          trigger: { kind: 'tap', entityId: 'porch_shutters' }, inkKnot: 'askWindow',
          preconditions: [{ kind: 'stateEquals', key: 'doorAcknowledged', value: true }],
          wrongHints: [{ trigger: { kind: 'tap', entityId: 'porch_table_water' }, line: clip('wrong') }],
          lines: [clip('window-praise')], effects: [{ kind: 'setState', key: 'windowAcknowledged', value: true }],
        },
        {
          ...talk(), stepId: 'q1MeetAbuela', targetRoomId: front, targetEntityId: 'abuela',
          trigger: { kind: 'talkTo', npcId: 'abuela' },
          preconditions: [{ kind: 'stateEquals', key: 'windowAcknowledged', value: true }],
          wrongHints: [{ trigger: { kind: 'talkTo', npcId: 'mama' }, line: clip('wrong') }],
          lines: [clip('abuela-praise')], effects: [{ kind: 'proveNeed', need: 'talk' }],
        },
      ],
    } satisfies ExtendedDeclarativeQuestInput;
    const cues = { askDoor: [clip('ask-door')], askWindow: [clip('ask-window')] };
    const house = new DeclarativeFamilyHouseAdapter(fixture({
      manifest, quests, rooms: [
        room(front, {
          npcAnchors: [abuela, mama], doors: [door(porchDoor, living)],
          propAnchors: [{ propId: 'porch_shutters', position: point() }, { propId: 'porch_table_water', position: point() }],
        }),
        room(living),
      ],
    }), { cues: { boy: cues, girl: cues } });

    const start = required(house.view());
    const doorPrompt = required(start.playback);
    expect(start).toMatchObject({ step: 'q1TapDoor', doorTarget: porchDoor, playback: { clipId: 'ask-door' } });
    expect(house.apply(start.cue, { kind: 'prop', id: 'porch_shutters' })).toBe(false);
    expect(house.apply(start.cue, { kind: 'door', id: porchDoor })).toBe(true);

    const duringDoorPraise = required(house.view());
    const doorSnapshot = house.snapshot;
    expect(duringDoorPraise).toMatchObject({ step: 'q1TapWindow', room: front, playback: { clipId: 'door-praise' } });
    expect(house.snapshot.context.fields['doorAcknowledged']).toBeUndefined();
    expect(house.apply(start.cue, { kind: 'prop', id: 'porch_shutters' })).toBe(false);
    expect(house.apply(duringDoorPraise.cue, { kind: 'prop', id: 'porch_table_water' })).toBe(false);
    expect(house.apply(duringDoorPraise.cue, {
      kind: 'played', lineKey: doorPrompt.lineKey, clipId: doorPrompt.clipId,
    })).toBe(false);
    expect(house.snapshot).toBe(doorSnapshot);
    expect(house.view()?.cue).toBe(duringDoorPraise.cue);
    expect(house.apply(duringDoorPraise.cue, { kind: 'prop', id: 'porch_shutters' })).toBe(true);

    const duringWindowPraise = required(house.view());
    const windowSnapshot = house.snapshot;
    expect(duringWindowPraise).toMatchObject({ step: 'q1MeetAbuela', playback: { clipId: 'window-praise' } });
    expect(house.snapshot.context.fields).toEqual({ doorAcknowledged: true });
    expect(house.apply(duringDoorPraise.cue, { kind: 'npc', id: 'abuela' })).toBe(false);
    expect(house.apply(duringWindowPraise.cue, { kind: 'npc', id: 'mama' })).toBe(false);
    expect(house.snapshot).toBe(windowSnapshot);
    expect(house.view()?.cue).toBe(duringWindowPraise.cue);
    expect(house.apply(duringWindowPraise.cue, { kind: 'npc', id: 'abuela' })).toBe(true);

    expect(house.view()?.playback?.clipId).toBe('abuela-praise');
    expect(house.snapshot.context.fields).toEqual({ doorAcknowledged: true, windowAcknowledged: true });
    expect(house.snapshot.context.provenNeeds).toEqual([]);
    expect(play(house)).toBe(true);
    expect(house.snapshot.context.provenNeeds).toEqual(['talk']);
  });

  it('accepts the highlighted Q8 door during an interruptible arrival prompt and ignores a wrong door', () => {
    const porchDoor = 'door_to_living';
    const sideDoor = 'side-door';
    const quests = {
      questId: 'quest_house_08', startRoomId: front, prerequisites: [],
      steps: [{
        ...talk(), stepId: 'q8EnterLiving', targetRoomId: living, targetEntityId: porchDoor,
        trigger: { kind: 'enterRoom', roomId: living }, inkKnot: 'move', helpLine: line, doorway: 'guided',
        effects: [{ kind: 'setState', key: 'entered', value: true }],
      }],
    } satisfies ExtendedDeclarativeQuestInput;
    const house = new DeclarativeFamilyHouseAdapter(fixture({
      manifest: { ...fixtureManifest, rooms: [front, living, bedroom], doors: [porchDoor, sideDoor] },
      quests, rooms: [room(front, { doors: [door(sideDoor, bedroom), door(porchDoor, living)] }), room(living), room(bedroom)],
    }), { cues: { boy: { move: [line] }, girl: { move: [line] } } });
    const prompt = required(house.view());
    const starting = house.snapshot;
    expect(prompt).toMatchObject({ room: front, step: 'q8EnterLiving', doorTarget: porchDoor, playback: { clipId: 'cup-clip' } });
    expect(house.apply(prompt.cue, { kind: 'door', id: sideDoor })).toBe(false);
    expect(house.snapshot).toBe(starting);
    expect(house.view()?.cue).toBe(prompt.cue);
    expect(house.apply(prompt.cue, { kind: 'door', id: porchDoor })).toBe(true);
    expect(house.view()).toMatchObject({ room: living, playback: null, completedQuests: ['quest_house_08'] });
    expect(house.snapshot.context.fields['entered']).toBe(true);
  });
});
