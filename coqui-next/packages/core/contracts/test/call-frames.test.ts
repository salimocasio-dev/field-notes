import { describe, expect, test } from 'vitest';
import {
  CALL_CLIENT_FRAME_TYPES,
  CALL_SERVER_FRAME_TYPES,
  callClientFrameToJson,
  callServerFrameToJson,
  parseCallClientFrame,
  parseCallServerFrame,
  type CallClientFrame,
  type CallServerFrame,
} from '../src/index';

const serverFixtures: readonly (readonly [CallServerFrame, string])[] = [
  [{ type: 'media_ready' }, '{"type":"media_ready"}'],
  [
    { type: 'show_picture', picture: 'item_mom', turnId: 2, revision: 0 },
    '{"type":"show_picture","picture":"item_mom","turnId":2,"revision":0}',
  ],
  [{ type: 'clear_picture', turnId: 2, revision: 1 }, '{"type":"clear_picture","turnId":2,"revision":1}'],
  [{ type: 'audio_end', turnId: 0, revision: 3 }, '{"type":"audio_end","turnId":0,"revision":3}'],
];
const clientFixtures: readonly (readonly [CallClientFrame, string])[] = [
  [
    { type: 'picture_result', picture: 'item_mom', turnId: 2, revision: 0, shown: true },
    '{"type":"picture_result","picture":"item_mom","turnId":2,"revision":0,"shown":true}',
  ],
  [
    { type: 'picture_result', picture: 'item_mom', turnId: 2, revision: 0, shown: false },
    '{"type":"picture_result","picture":"item_mom","turnId":2,"revision":0,"shown":false}',
  ],
  [{ type: 'playback_done', turnId: 4, revision: 2 }, '{"type":"playback_done","turnId":4,"revision":2}'],
  [{ type: 'help', turnId: 3 }, '{"type":"help","turnId":3}'],
  [{ type: 'finish' }, '{"type":"finish"}'],
];

describe('call frames', () => {
  test('type lists', () => {
    expect(CALL_SERVER_FRAME_TYPES).toEqual(['media_ready', 'show_picture', 'clear_picture', 'audio_end']);
    expect(CALL_CLIENT_FRAME_TYPES).toEqual(['picture_result', 'playback_done', 'help', 'finish']);
  });

  test.each(serverFixtures)('server frame %j serializes exactly and round-trips', (frame, text) => {
    expect(JSON.stringify(callServerFrameToJson(frame))).toBe(text);
    const parsed = parseCallServerFrame(JSON.parse(text));
    expect(parsed).toEqual(frame);
    expect(Object.isFrozen(parsed)).toBe(true);
  });

  test.each(clientFixtures)('client frame %j serializes exactly and round-trips', (frame, text) => {
    expect(JSON.stringify(callClientFrameToJson(frame))).toBe(text);
    const parsed = parseCallClientFrame(JSON.parse(text));
    expect(parsed).toEqual(frame);
    expect(Object.isFrozen(parsed)).toBe(true);
  });

  test('extra keys are dropped', () => {
    const parsed = parseCallServerFrame({ type: 'audio_end', turnId: 1, revision: 0, extra: 1 });
    expect(parsed).toEqual({ type: 'audio_end', turnId: 1, revision: 0 });
    expect(Object.keys(parsed ?? {})).toEqual(['type', 'turnId', 'revision']);
  });

  test('rejects anything that is not a known valid frame', () => {
    const bad: unknown[] = [
      null,
      'media_ready',
      [],
      {},
      { type: 'nope' },
      { type: 'help', turnId: 1 },
      { type: 'audio_end', revision: 0 },
      { type: 'audio_end', turnId: 1.5, revision: 0 },
      { type: 'audio_end', turnId: -1, revision: 0 },
      { type: 'audio_end', turnId: 1001, revision: 0 },
      { type: 'audio_end', turnId: '1', revision: 0 },
      { type: 'audio_end', turnId: NaN, revision: 0 },
      { type: 'audio_end', turnId: Infinity, revision: 0 },
      { type: 'audio_end', turnId: 1, revision: 17 },
      { type: 'show_picture', picture: '', turnId: 1, revision: 0 },
      { type: 'show_picture', picture: '   ', turnId: 1, revision: 0 },
      { type: 'show_picture', picture: 'a'.repeat(201), turnId: 1, revision: 0 },
    ];
    for (const value of bad) expect(parseCallServerFrame(value)).toBeNull();
    const badClient: unknown[] = [
      { type: 'media_ready' },
      { type: 'picture_result', picture: 'x', turnId: 1, revision: 0, shown: 'true' },
      { type: 'picture_result', picture: 'x', turnId: 1, revision: 0 },
      { type: 'help' },
    ];
    for (const value of badClient) expect(parseCallClientFrame(value)).toBeNull();
    expect(parseCallClientFrame(null)).toBeNull();
    expect(parseCallClientFrame([])).toBeNull();
  });

  test('boundaries are accepted', () => {
    expect(parseCallServerFrame({ type: 'audio_end', turnId: 0, revision: 0 })).not.toBeNull();
    expect(parseCallServerFrame({ type: 'audio_end', turnId: 1000, revision: 16 })).not.toBeNull();
    expect(
      parseCallServerFrame({ type: 'show_picture', picture: 'a'.repeat(200), turnId: 1, revision: 0 }),
    ).not.toBeNull();
  });

  test('encoders throw TypeError on an invalid frame', () => {
    expect(() => callServerFrameToJson({ type: 'audio_end', turnId: -1, revision: 0 })).toThrow(TypeError);
    expect(() =>
      callServerFrameToJson({ type: 'show_picture', picture: ' ', turnId: 1, revision: 0 }),
    ).toThrow(TypeError);
    expect(() => callClientFrameToJson({ type: 'help', turnId: 1001 })).toThrow(TypeError);
    expect(() =>
      callClientFrameToJson({ type: 'nope' } as unknown as CallClientFrame),
    ).toThrow(TypeError);
    expect(() =>
      callClientFrameToJson({
        type: 'picture_result',
        picture: 'x',
        turnId: 1,
        revision: 0,
        shown: 'yes',
      } as unknown as CallClientFrame),
    ).toThrow(TypeError);
  });
});
