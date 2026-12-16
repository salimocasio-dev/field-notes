# @coqui/testing

Deterministic contract implementations for test and development entry points.
Use the package root with the `test` or `development` resolution condition.

```ts
import { createFakeHost } from "@coqui/testing";

const host = createFakeHost();
const services = { ...otherTestServices, ...host };

host.clipPlayer.outcomes.push("pending");
const played = services.clipPlayer.play("clip-id");
const call = host.clipPlayer.calls.at(-1);
if (call?.kind === "play") call.finish();
await played; // true
```

- Each host starts with its own clock at zero, empty storage, and empty logs and scripts. Use `clock.set` or `clock.advance` to move time, and `new FakeKeyValueStore(entries)` for seeded storage.
- Clip, speech and voice operations share one audio owner. Starting a turn settles the previous one immediately. A saved completion or cancel handle only affects its own turn. Stopping clips or voice only affects that service's current turn.
- Clips succeed by default. Muted playback and IDs in `missingClips` return false. Preload reports missing IDs once in input order. Tones, noise and loops are logged. Playback options are recorded without timing playback.
- Speech defaults to `no-speech`, or `not-allowed` when unavailable. Queue a result or `"pending"` in `outcomes`. On a pending turn, call `endSpeech()` and `finish(result)` independently. Finishing also ends speech, and cancellation settles both promises with an `aborted` result.
- Enable voice locales with `supportedLocales`. Supported nonblank utterances succeed by default. Queue a boolean or `"pending"` in voice or clip `outcomes`. Call `finish()` on the recorded operation to complete it. Only eligible calls consume queued outcomes.
- Pass `host.httpFetcher.fetch` as a fetch implementation. Script one response or error per call with `queueResponse` or `queueError`. The queue is FIFO for each URL and method. Unscripted requests reject.
- The headless stage factory accepts any mount and records successful creations. Stages validate snapshots before replacing them, record commands and reply synchronously. Configure `canWalkTo` to simulate blocked routes. Use the explicit `emit*` methods for lifecycle and tap events. Disposed stages still report command rejections to subscribers until they unsubscribe.

The default package export is blocked. The workspace-wide production import
check is tracked in `coqui/requests/1581-next-testing-needs-next-guardrails-production-imports.md`.
