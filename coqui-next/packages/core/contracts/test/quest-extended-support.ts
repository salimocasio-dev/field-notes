// Fixtures for the extended quest tests: neutral English ids, a house-like world, not real content.
import { createExtendedDeclarativeQuestSchema, createWorldIdSchemas } from '../src/index';

export const HOUSE_MANIFEST = {
  rooms: ['porch', 'livingRoom', 'kitchen', 'patio', 'bedroom'],
  npcs: ['mama', 'abuela', 'papa', 'sister'],
  props: [
    'waterGlass',
    'juiceGlass',
    'smallPot1',
    'smallPot2',
    'bigPot',
    'bigBall',
    'smallBall',
    'bed',
    'banana',
    'window',
    'spare1',
    'spare2',
  ],
  doors: ['frontDoor'],
  audioClips: ['clipMami', 'clipDoor', 'clipHelp', 'clipWater', 'clipYes', 'clipNo'],
  vocab: ['ventana', 'puerta', 'grande', 'pequeno', 'agua', 'si', 'no', 'jugo'],
} as const;

export const houseIds = createWorldIdSchemas(HOUSE_MANIFEST);
export const extendedSchema = createExtendedDeclarativeQuestSchema(houseIds);

type Json = Record<string, unknown>;

export function line(speakerId: string | null, text: string, audioClipId: string | null = null): Json {
  return { speakerId, text, audioClipId, vocabIds: [] };
}

interface StepOptions {
  readonly room: string;
  readonly target: string;
  readonly trigger: Json;
  readonly prompt?: string;
  readonly preconditions?: Json[];
  readonly effects?: Json[];
  readonly lines?: Json[];
  readonly extra?: Json;
}

function step(stepId: string, o: StepOptions): Json {
  return {
    stepId,
    hudPrompt: o.prompt ?? stepId,
    targetRoomId: o.room,
    targetEntityId: o.target,
    preconditions: o.preconditions ?? [],
    trigger: o.trigger,
    effects: o.effects ?? [],
    onExitRoomBehavior: 'keepActive',
    lines: o.lines ?? [],
    ...o.extra,
  };
}

// One quest with a step for each Family House beat that needs an extended feature. Steps that
// omit wrongHints, interruptibleAudio and skipIf rely on the schema defaults.
export function validHouseQuest(): Json {
  return {
    questId: 'houseDay',
    startRoomId: 'porch',
    prerequisites: [],
    steps: [
      // q0SayMami: say the first word out loud, led by the Ink knot.
      step('q0SayMami', {
        room: 'porch',
        target: 'mama',
        trigger: { kind: 'speech', turnSlotId: 'sayMami', turnKind: 'tutorial' },
        extra: { inkKnot: 'say_mami.boy' },
      }),
      // q1TapDoor: tap the door; a help beat plays when the learner idles.
      step('q1TapDoor', {
        room: 'porch',
        target: 'frontDoor',
        trigger: { kind: 'tap', entityId: 'frontDoor' },
        lines: [line('mama', 'La puerta.', 'clipDoor')],
        extra: { helpLine: line('mama', 'Toca la puerta.', 'clipHelp') },
      }),
      // q1TapWindow: tap the window and remember it in the state bag.
      step('q1TapWindow', {
        room: 'livingRoom',
        target: 'window',
        trigger: { kind: 'tap', entityId: 'window' },
        effects: [
          { kind: 'setState', key: 'windowOpen', value: true },
          { kind: 'setState', key: 'lastTapped', value: null },
        ],
      }),
      // q3PickWater1: pick up the water; the juice is a wrong answer with its own hint.
      step('q3PickWater1', {
        room: 'kitchen',
        target: 'waterGlass',
        trigger: { kind: 'tap', entityId: 'waterGlass' },
        effects: [{ kind: 'giveProp', propId: 'waterGlass' }],
        extra: {
          wrongHints: [
            {
              trigger: { kind: 'tap', entityId: 'juiceGlass' },
              line: line('mama', 'Eso es jugo. Busca el agua.'),
            },
          ],
        },
      }),
      // q3GiveAbuela1: give the water to Abuela, which proves her need.
      step('q3GiveAbuela1', {
        room: 'livingRoom',
        target: 'abuela',
        trigger: { kind: 'giveProp', propId: 'waterGlass', npcId: 'abuela' },
        preconditions: [{ kind: 'holdingProp', propId: 'waterGlass' }],
        effects: [
          { kind: 'takeProp', propId: 'waterGlass' },
          { kind: 'proveNeed', need: 'thirst' },
        ],
      }),
      // q5TapSmall: tap either of the small pots.
      step('q5TapSmall', {
        room: 'patio',
        target: 'smallPot1',
        trigger: { kind: 'tapAny', entityIds: ['smallPot1', 'smallPot2'] },
      }),
      // q5WaterSmall: a taps-only choice; each pot is an option with its own effect.
      step('q5WaterSmall', {
        room: 'patio',
        target: 'smallPot1',
        trigger: {
          kind: 'choice',
          speech: null,
          buttons: false,
          options: [
            {
              optionId: 'pot1',
              entityIds: ['smallPot1'],
              effects: [{ kind: 'setState', key: 'wateredPot', value: 'pot1' }],
              lines: [],
            },
            {
              optionId: 'pot2',
              entityIds: ['smallPot2'],
              effects: [{ kind: 'setState', key: 'wateredPot', value: 'pot2' }],
              lines: [],
            },
          ],
        },
      }),
      // q6DrinkWater: drink the held water; the voice line must not be cut off.
      step('q6DrinkWater', {
        room: 'kitchen',
        target: 'waterGlass',
        trigger: { kind: 'useHeld', propId: 'waterGlass' },
        lines: [line('mama', 'Agua.', 'clipWater')],
        extra: { interruptibleAudio: false },
      }),
      // q6JuiceOffer: yes or no; tapping Abuela also counts as yes.
      step('q6JuiceOffer', {
        room: 'kitchen',
        target: 'mama',
        trigger: {
          kind: 'choice',
          speech: { turnSlotId: 'juiceAnswer', turnKind: 'elige' },
          buttons: true,
          options: [
            {
              optionId: 'yes',
              entityIds: ['abuela'],
              effects: [{ kind: 'setState', key: 'choseYes', value: true }],
              lines: [line(null, 'Sí.', 'clipYes'), line('mama', 'Toma el jugo.')],
            },
            {
              optionId: 'no',
              entityIds: [],
              effects: [{ kind: 'setState', key: 'choseYes', value: false }],
              lines: [line(null, 'No.', 'clipNo')],
            },
          ],
        },
      }),
      // q6DrinkJuice: only when the learner said yes.
      step('q6DrinkJuice', {
        room: 'kitchen',
        target: 'juiceGlass',
        trigger: { kind: 'tap', entityId: 'juiceGlass' },
        extra: { skipIf: [{ kind: 'stateEquals', key: 'choseYes', value: false }] },
      }),
      // q7CheckVentana: the word check for ventana.
      step('q7CheckVentana', {
        room: 'livingRoom',
        target: 'window',
        trigger: { kind: 'tap', entityId: 'window' },
        effects: [{ kind: 'recordCheck', itemId: 'ventana' }],
      }),
      // q12GoPatio: on arrival, draw which pots and balls the patio asks for.
      step('q12GoPatio', {
        room: 'patio',
        target: 'frontDoor',
        trigger: { kind: 'enterRoom', roomId: 'patio' },
        effects: [{ kind: 'drawVariant', key: 'patioDraw', choices: ['GG', 'GP', 'PG', 'PP'] }],
        extra: { doorway: 'unhelped' },
      }),
      // q12SofiaPlays: the sister plays for a moment, then the step moves on by itself.
      step('q12SofiaPlays', {
        room: 'patio',
        target: 'sister',
        trigger: { kind: 'wait', milliseconds: 3000 },
        effects: [{ kind: 'setState', key: 'sofiaDone', value: true }],
        lines: [line('sister', 'Qué divertido.')],
        extra: { skipIf: [{ kind: 'stateEquals', key: 'choseYes', value: false }] },
      }),
      // q12Ball1: the big ball, skipped when the draw wants the small one.
      step('q12Ball1', {
        room: 'patio',
        target: 'bigBall',
        trigger: { kind: 'tap', entityId: 'bigBall' },
        extra: { skipIf: [{ kind: 'drawIn', key: 'patioDraw', values: ['PG', 'PP'] }] },
      }),
      // q14CheckCasa: tap Mama or the sister; the fruit and the small ball are distractors.
      step('q14CheckCasa', {
        room: 'livingRoom',
        target: 'mama',
        trigger: { kind: 'tapAny', entityIds: ['mama', 'sister'] },
        extra: {
          wrongHints: [
            {
              trigger: { kind: 'tapAny', entityIds: ['banana', 'smallBall'] },
              line: line('mama', 'Busca a una persona.'),
            },
          ],
        },
      }),
      // q15SleepBed: go to sleep in the bed.
      step('q15SleepBed', {
        room: 'bedroom',
        target: 'bed',
        trigger: { kind: 'sleep', entityId: 'bed' },
      }),
    ],
  };
}
