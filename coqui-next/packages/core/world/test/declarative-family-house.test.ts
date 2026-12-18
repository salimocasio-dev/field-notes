import type { ExtendedDeclarativeQuestInput, SpeechResult } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { DeclarativeFamilyHouseAdapter, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '../src/index';
import { door, fixture, greeter, lines, point, room, talk } from './quest-fixtures';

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
    expect(house.apply(required(house.view()).cue, { kind: 'speech', result: speech('wrong') })).toBe(false);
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
