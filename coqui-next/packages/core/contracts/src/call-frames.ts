// Not in Dart. The typed frames Coquí's own call relay adds to the call socket
// (docs/proyecto/42-coqui-voice-calls.md). Every frame is one JSON object; v1 frames (auth,
// audio, user_text, end, ready, goodbye, agent_line, heard, mode, error, ended) stay in
// @coqui/platform's call-wire.ts. Parsers return null for anything that is not a known, valid
// frame (network input); extra keys are ignored. Encoders throw TypeError on an invalid frame
// so a malformed frame is never sent.
import { isRecord } from './json';

export const MAX_CALL_TURN_ID = 1000;
export const MAX_CALL_REVISION = 16;
export const MAX_CALL_PICTURE_CHARS = 200;

/** One turn of a call: `turnId` 0 is the opening line; `revision` counts replacements of that turn's reply. */
export interface CallTurnRef {
  readonly turnId: number;
  readonly revision: number;
}

/** Server to app. */
export type CallServerFrame =
  /** The relay confirmed the call; the app may now send captured audio. */
  | { readonly type: 'media_ready' }
  /** Show the verified picture of this Town item; the app answers with `picture_result`. */
  | { readonly type: 'show_picture'; readonly picture: string; readonly turnId: number; readonly revision: number }
  /** Take the picture of this turn down. */
  | { readonly type: 'clear_picture'; readonly turnId: number; readonly revision: number }
  /** The last audio chunk of this turn's reply was sent; the app answers with `playback_done`. */
  | { readonly type: 'audio_end'; readonly turnId: number; readonly revision: number };

/** App to server. */
export type CallClientFrame =
  /** Whether the picture really rendered; a broken-image fallback is `shown: false`. */
  | {
      readonly type: 'picture_result';
      readonly picture: string;
      readonly turnId: number;
      readonly revision: number;
      readonly shown: boolean;
    }
  /** The reply of this turn finished playing. */
  | { readonly type: 'playback_done'; readonly turnId: number; readonly revision: number }
  /** The learner asked for Help on this turn. */
  | { readonly type: 'help'; readonly turnId: number }
  /** The learner chose to finish; the server says goodbye. */
  | { readonly type: 'finish' };

export const CALL_SERVER_FRAME_TYPES = ['media_ready', 'show_picture', 'clear_picture', 'audio_end'] as const;
export const CALL_CLIENT_FRAME_TYPES = ['picture_result', 'playback_done', 'help', 'finish'] as const;

type Field = 'turnId' | 'revision' | 'picture' | 'shown';

const SERVER_FIELDS: Readonly<Record<(typeof CALL_SERVER_FRAME_TYPES)[number], readonly Field[]>> = {
  media_ready: [],
  show_picture: ['picture', 'turnId', 'revision'],
  clear_picture: ['turnId', 'revision'],
  audio_end: ['turnId', 'revision'],
};

const CLIENT_FIELDS: Readonly<Record<(typeof CALL_CLIENT_FRAME_TYPES)[number], readonly Field[]>> = {
  picture_result: ['picture', 'turnId', 'revision', 'shown'],
  playback_done: ['turnId', 'revision'],
  help: ['turnId'],
  finish: [],
};

function boundedInt(value: unknown, max: number): boolean {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0 && value <= max;
}

function validField(field: Field, value: unknown): boolean {
  switch (field) {
    case 'turnId':
      return boundedInt(value, MAX_CALL_TURN_ID);
    case 'revision':
      return boundedInt(value, MAX_CALL_REVISION);
    case 'picture':
      return typeof value === 'string' && value.trim() !== '' && value.length <= MAX_CALL_PICTURE_CHARS;
    case 'shown':
      return value === true || value === false;
  }
}

function parseFrame(
  json: unknown,
  fields: Readonly<Record<string, readonly Field[]>>,
): Record<string, unknown> | null {
  if (!isRecord(json)) return null;
  const type = json['type'];
  if (typeof type !== 'string' || !Object.prototype.hasOwnProperty.call(fields, type)) return null;
  const out: Record<string, unknown> = { type };
  for (const field of fields[type] ?? []) {
    const value = json[field];
    if (!validField(field, value)) return null;
    out[field] = value;
  }
  return Object.freeze(out);
}

/** Parses a server frame from the network; null if it is not a known, valid one. */
export function parseCallServerFrame(json: unknown): CallServerFrame | null {
  return parseFrame(json, SERVER_FIELDS) as CallServerFrame | null;
}

/** Parses an app frame from the network; null if it is not a known, valid one. */
export function parseCallClientFrame(json: unknown): CallClientFrame | null {
  return parseFrame(json, CLIENT_FIELDS) as CallClientFrame | null;
}

function encode(
  frame: { readonly type: string },
  fields: Readonly<Record<string, readonly Field[]>>,
): Record<string, unknown> {
  const source = frame as unknown as Record<string, unknown>;
  const record: Record<string, unknown> = { type: frame.type };
  for (const field of fields[frame.type] ?? []) record[field] = source[field];
  if (parseFrame(record, fields) === null) {
    throw new TypeError(`${String(frame.type)}: invalid call frame.`);
  }
  return record;
}

/** The JSON object of a server frame. Throws `TypeError` on an invalid frame. */
export function callServerFrameToJson(frame: CallServerFrame): Record<string, unknown> {
  return encode(frame, SERVER_FIELDS);
}

/** The JSON object of an app frame. Throws `TypeError` on an invalid frame. */
export function callClientFrameToJson(frame: CallClientFrame): Record<string, unknown> {
  return encode(frame, CLIENT_FIELDS);
}
