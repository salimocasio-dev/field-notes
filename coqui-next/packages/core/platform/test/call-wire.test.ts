import { describe, expect, it } from 'vitest';
import {
  encodeAudio,
  encodeAuth,
  encodeEnd,
  encodeUserText,
  MAX_SERVER_MESSAGE_CHARS,
  parseServerMessage,
} from '../src/index';

const b64 = (bytes: number[]): string => {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
};
const frame = (value: unknown): string => JSON.stringify(value);

describe('app to server frames', () => {
  it('auth has exactly the relay\'s three keys', () => {
    const parsed = JSON.parse(encodeAuth('cred', 'chk')) as Record<string, unknown>;
    expect(Object.keys(parsed).sort().join(',')).toBe('appCheck,credential,type');
    expect(parsed).toEqual({ type: 'auth', credential: 'cred', appCheck: 'chk' });
  });

  it('end is just its type', () => {
    expect(JSON.parse(encodeEnd())).toEqual({ type: 'end' });
  });

  it('user text is trimmed, cut at 500 characters and null when empty', () => {
    expect(JSON.parse(encodeUserText('  hola  ') ?? '')).toEqual({ type: 'user_text', text: 'hola' });
    const long = JSON.parse(encodeUserText('a'.repeat(900)) ?? '') as { text: string };
    expect(long.text).toHaveLength(500);
    expect(encodeUserText('   \n ')).toBeNull();
  });

  it('audio writes little-endian bytes and round trips, negatives included', () => {
    const pcm = Int16Array.from([0, 1, -1, 32767, -32768, 258, -2]);
    const sent = JSON.parse(encodeAudio(pcm)) as { type: string; pcm: string };
    expect(sent.type).toBe('audio');
    const bytes = Uint8Array.from(atob(sent.pcm), (c) => c.charCodeAt(0));
    // 258 = 0x0102 is written 02 01
    expect([...bytes.slice(10, 12)]).toEqual([2, 1]);
    // -2 = 0xfffe is written fe ff
    expect([...bytes.slice(12, 14)]).toEqual([0xfe, 0xff]);
    const back = parseServerMessage(frame({ type: 'audio', pcm: sent.pcm }));
    expect(back).toEqual({ type: 'audio', pcm });
  });
});

describe('server frames', () => {
  it('reads each known type', () => {
    expect(parseServerMessage(frame({ type: 'ready', maxDurationSeconds: 420 }))).toEqual({
      type: 'ready',
      maxDurationSeconds: 420,
    });
    expect(parseServerMessage(frame({ type: 'goodbye' }))).toEqual({ type: 'goodbye' });
    expect(parseServerMessage(frame({ type: 'agent_line', text: 'Hola', extra: 1 }))).toEqual({
      type: 'agent_line',
      text: 'Hola',
    });
    expect(parseServerMessage(frame({ type: 'heard', text: 'casa' }))).toEqual({
      type: 'heard',
      text: 'casa',
    });
    expect(parseServerMessage(frame({ type: 'mode', mode: 'listening' }))).toEqual({
      type: 'mode',
      mode: 'listening',
    });
    expect(parseServerMessage(frame({ type: 'show_picture', picture: 'casa' }))).toEqual({
      type: 'show_picture',
      picture: 'casa',
    });
    expect(parseServerMessage(frame({ type: 'error', message: 'secret' }))).toEqual({
      type: 'error',
    });
    expect(parseServerMessage(frame({ type: 'ended', reason: 'completed' }))).toEqual({
      type: 'ended',
      reason: 'completed',
    });
  });

  it('decodes audio as little-endian Int16', () => {
    const message = parseServerMessage(frame({ type: 'audio', pcm: b64([1, 0, 0xff, 0xff]) }));
    expect(message).toEqual({ type: 'audio', pcm: Int16Array.from([1, -1]) });
  });

  const refused: [string, string][] = [
    ['too long', 'x'.repeat(MAX_SERVER_MESSAGE_CHARS + 1)],
    ['bad json', '{nope'],
    ['an array', '[]'],
    ['a string', '"ready"'],
    ['null', 'null'],
    ['unknown type', frame({ type: 'dance' })],
    ['no type', frame({})],
    ['ready without seconds', frame({ type: 'ready' })],
    ['ready zero', frame({ type: 'ready', maxDurationSeconds: 0 })],
    ['ready negative', frame({ type: 'ready', maxDurationSeconds: -3 })],
    ['ready too long', frame({ type: 'ready', maxDurationSeconds: 3601 })],
    ['ready as text', frame({ type: 'ready', maxDurationSeconds: '420' })],
    ['agent_line empty', frame({ type: 'agent_line', text: '' })],
    ['agent_line long', frame({ type: 'agent_line', text: 'a'.repeat(2001) })],
    ['agent_line number', frame({ type: 'agent_line', text: 5 })],
    ['heard empty', frame({ type: 'heard', text: '' })],
    ['heard long', frame({ type: 'heard', text: 'a'.repeat(2001) })],
    ['mode other', frame({ type: 'mode', mode: 'thinking' })],
    ['picture empty', frame({ type: 'show_picture', picture: '' })],
    ['picture long', frame({ type: 'show_picture', picture: 'p'.repeat(201) })],
    ['audio not text', frame({ type: 'audio', pcm: [1, 2] })],
    ['audio not base64', frame({ type: 'audio', pcm: '!!!!' })],
    ['audio odd bytes', frame({ type: 'audio', pcm: b64([1, 2, 3]) })],
    ['audio too big', frame({ type: 'audio', pcm: b64(new Array<number>(320_002).fill(0)) })],
    ['ended without reason', frame({ type: 'ended' })],
    ['ended number', frame({ type: 'ended', reason: 4 })],
  ];
  it.each(refused)('refuses %s', (_name, text) => {
    expect(parseServerMessage(text)).toBeNull();
  });

  it('accepts audio of exactly 320000 bytes', () => {
    const message = parseServerMessage(
      frame({ type: 'audio', pcm: b64(new Array<number>(320_000).fill(0)) }),
    );
    expect(message?.type).toBe('audio');
  });
});
