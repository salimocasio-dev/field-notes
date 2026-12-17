# The voice pipeline must speak call socket wire v1

## What I need

In `next-call-relay`, the voice pipeline story must speak the call socket wire v1 that the
client in `@coqui/platform` (`coqui-next/packages/core/platform/src/call/call-wire.ts`)
implements, and the host's WebSocket message cap must allow an audio frame.

Every frame is a JSON text frame. The first frame from the app is `auth` (already in the relay).

App to server:

| Message | Fields |
|---|---|
| `auth` | `credential`, `appCheck` (exactly these, with `type`) |
| `audio` | `pcm`: base64 of PCM16 little-endian bytes, one 20 ms chunk (320 samples) |
| `user_text` | `text`: trimmed, at most 500 characters |
| `end` | none |

Server to app:

| Message | Fields |
|---|---|
| `ready` | `maxDurationSeconds` (a number above 0 and at most 3600) |
| `goodbye` | none |
| `agent_line` | `text` (1 to 2000 characters) |
| `heard` | `text` (1 to 2000 characters) |
| `mode` | `mode`: `speaking` or `listening` |
| `show_picture` | `picture` (1 to 200 characters) |
| `audio` | `pcm`: base64 of PCM16 little-endian bytes, at most 320000 bytes decoded, an even count |
| `error` | none needed; the app shows a fixed text and ignores any other field |
| `ended` | `reason`: `completed`, `learner_left`, `time_limit`, `turn_limit` or `day_changed` (anything else shows as the agent ending it) |

Audio format both ways: PCM16 little-endian, 16 kHz, mono, base64 inside the JSON text frame.
The app sends nothing but `auth` before it has read `ready`, and drops what it hears from the
server before `ready`.

The host's WebSocket message cap must allow server text frames of at least 1 MiB (the client
refuses more than 1,048,576 characters) and client audio frames of about 1 KB.

## Why

The client cannot be tested against a server that speaks something else. These names and
limits are what `call-wire.ts` and its tests fix.

## What I am using meanwhile

The client's tests use a fake socket that speaks exactly this wire.

## Order and branch

Order #1605, branch `lane/next-platform/1605`.
