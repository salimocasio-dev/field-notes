// The client side of the call socket, wire v1. Every frame is a JSON text frame. Audio is PCM16
// little-endian, 16 kHz mono, in 20 ms chunks (320 samples), base64 inside the JSON.
//
// App to server: auth, audio, user_text, end. Server to app: ready, goodbye, agent_line, heard,
// mode, show_picture, audio, error, ended.

export const CALL_PCM_SAMPLE_RATE = 16000;
export const CALL_CHUNK_SAMPLES = 320;
export const MAX_SERVER_MESSAGE_CHARS = 1_048_576;
export const MAX_USER_TEXT_CHARS = 500;

const MAX_LINE_CHARS = 2000;
const MAX_PICTURE_CHARS = 200;
const MAX_AUDIO_BYTES = 320_000;
const MAX_CALL_SECONDS = 3600;
const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/;

export type ServerMessage =
  | { readonly type: 'ready'; readonly maxDurationSeconds: number }
  | { readonly type: 'goodbye' }
  | { readonly type: 'agent_line'; readonly text: string }
  | { readonly type: 'heard'; readonly text: string }
  | { readonly type: 'mode'; readonly mode: 'speaking' | 'listening' }
  | { readonly type: 'show_picture'; readonly picture: string }
  | { readonly type: 'audio'; readonly pcm: Int16Array }
  | { readonly type: 'error' }
  | { readonly type: 'ended'; readonly reason: string };

export function encodeAuth(credential: string, appCheck: string): string {
  return JSON.stringify({ type: 'auth', credential, appCheck });
}

export function encodeEnd(): string {
  return JSON.stringify({ type: 'end' });
}

/** The learner's typed text, trimmed and cut to 500 characters; null when nothing is left. */
export function encodeUserText(text: string): string | null {
  const trimmed = text.trim().slice(0, MAX_USER_TEXT_CHARS);
  if (trimmed === '') return null;
  return JSON.stringify({ type: 'user_text', text: trimmed });
}

export function encodeAudio(pcm: Int16Array): string {
  const view = new DataView(new ArrayBuffer(pcm.length * 2));
  for (let i = 0; i < pcm.length; i++) view.setInt16(i * 2, pcm[i] ?? 0, true);
  const bytes = new Uint8Array(view.buffer);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return JSON.stringify({ type: 'audio', pcm: btoa(binary) });
}

function decodePcm(base64: string): Int16Array | null {
  if (base64.length > Math.ceil(MAX_AUDIO_BYTES / 3) * 4 + 4) return null;
  if (!BASE64.test(base64) || base64.length % 4 !== 0) return null;
  let binary: string;
  try {
    binary = atob(base64);
  } catch {
    return null;
  }
  if (binary.length % 2 !== 0 || binary.length > MAX_AUDIO_BYTES) return null;
  const view = new DataView(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) view.setUint8(i, binary.charCodeAt(i));
  const pcm = new Int16Array(binary.length / 2);
  for (let i = 0; i < pcm.length; i++) pcm[i] = view.getInt16(i * 2, true);
  return pcm;
}

const text = (value: unknown, max: number): string | null =>
  typeof value === 'string' && value.length >= 1 && value.length <= max ? value : null;

/** One server frame, or null when it is too long, not JSON, not an object or not a known shape. */
export function parseServerMessage(frame: string): ServerMessage | null {
  if (frame.length > MAX_SERVER_MESSAGE_CHARS) return null;
  let parsed: unknown;
  try {
    parsed = JSON.parse(frame);
  } catch {
    return null;
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return null;
  const record = parsed as Record<string, unknown>;
  switch (record['type']) {
    case 'ready': {
      const seconds = record['maxDurationSeconds'];
      if (typeof seconds !== 'number' || !Number.isFinite(seconds)) return null;
      if (seconds <= 0 || seconds > MAX_CALL_SECONDS) return null;
      return { type: 'ready', maxDurationSeconds: seconds };
    }
    case 'goodbye':
      return { type: 'goodbye' };
    case 'agent_line': {
      const line = text(record['text'], MAX_LINE_CHARS);
      return line === null ? null : { type: 'agent_line', text: line };
    }
    case 'heard': {
      const line = text(record['text'], MAX_LINE_CHARS);
      return line === null ? null : { type: 'heard', text: line };
    }
    case 'mode': {
      const mode = record['mode'];
      return mode === 'speaking' || mode === 'listening' ? { type: 'mode', mode } : null;
    }
    case 'show_picture': {
      const picture = text(record['picture'], MAX_PICTURE_CHARS);
      return picture === null ? null : { type: 'show_picture', picture };
    }
    case 'audio': {
      const encoded = record['pcm'];
      if (typeof encoded !== 'string') return null;
      const pcm = decodePcm(encoded);
      return pcm === null ? null : { type: 'audio', pcm };
    }
    case 'error':
      return { type: 'error' };
    case 'ended': {
      const reason = record['reason'];
      return typeof reason === 'string' ? { type: 'ended', reason } : null;
    }
    default:
      return null;
  }
}
