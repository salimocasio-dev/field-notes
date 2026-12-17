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

## Quest Factory playtesting

Pass QF06 compile options, typed QF05 rooms, decoded navcat meshes keyed by each
room's `navmesh.path`, and a fresh learner progress adapter for each session.

```ts
import {
  createQuestHarness, fuzzQuest, playQuest, QUEST_FUZZ_COMMANDS,
} from '@coqui/testing';

const harness = createQuestHarness({ ...compileInput, rooms, navmeshes, createProgress });
const { checkpoints } = playQuest(harness);
const first = checkpoints.at(0);
if (first) playQuest(harness, { session: harness.createSession(JSON.stringify(first)) });

fuzzQuest(harness, { seed: 1767, numRuns: 256, requiredCommands: QUEST_FUZZ_COMMANDS });
```

The bot walks baked corridors in fixed distance and time steps. Every step
checkpoint is taken at its trigger position before the trigger fires. For a
room entry or door trigger, this is the source side of the crossing.
A version-1 checkpoint carries the serialized QF06 world (including its RNG
and dialogue state), virtual time, player pose and spawn, step prompt and
target, and separate learner progress JSON from the injected adapter. Restore
against the same quest definitions, room data and movement options.

Set `requiredCommands` to the commands your chapter can exercise. A
`QuestFuzzFailure` carries fast-check's seed, property path, command path,
and the applied command trace after shrinking. Use `fuzzQuest` with
`{ seed, replay: { path, commandPath } }` to reproduce the fast-check run, or
`replayQuestFuzz(harness, trace)` to replay the named commands directly.
