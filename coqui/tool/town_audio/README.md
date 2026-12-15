# town_audio

The Town recorder reads the pack manifest and writes 24 kHz mono MP3s at
48 kbps. The Python CLI runs from the repository root with no third-party
Python packages. It takes named packs (`es`, `fr`, `ar`), defaults to
`wave1_a1`, and selects clips in manifest order.

```sh
coqui/tool/town_audio/record_town_audio.py --pack es --dry-run --batch
coqui/tool/town_audio/record_town_audio.py --pack es --wave all --dry-run
coqui/tool/town_audio/record_town_audio.py --speakers mama,abuela --limit 4 --dry-run
```

A dry run prints the pending paths, planned cast, duration and route prices
for 2026 and 2027. Existing nonempty MP3s are skipped before applying
`--limit`. Use `--no-resume` to include existing files in a retake.

A recording run requires `GEMINI_API_KEY` in the environment and both `ffmpeg`
and `ffprobe` on PATH. Omit `--dry-run` to record the selected Wave 1 clips. Use `--batch`
for Gemini Batch pricing. Standard is the default for immediate requests.
Wave 2 is available in dry runs.

## Cast settings for both recorders

Both recorders read the optional `cast_voices.json` beside
`audio_manifest.json`. The manifest's `voiceId` is the logical slot ID.
The cast registry assigns a Gemini voice and a speed preset to that slot.
Dry runs show the effective voice, preset name and multiplier. The preset's
`styleGuidance` supplies pacing through [`speechMetadata.style`](../../../docs/proyecto/31-town-cast-voices.md)
alongside the clip's own cues. The multiplier describes the preset and
leaves duration and cost estimates as entered in the manifest.

Edit an active slot's `voiceId` and `voiceKind` in the registry to swap its
voice across runs. For a one-off change, pass `--voices <file.json>` with a
flat map such as `{"mama__es-PR": "voice_abc123"}`. It overrides only the
listed voices and keeps their pacing settings. Maps used with a registry
accept stored IDs and prebuilt names. Python also accepts
`--voice-override mama=voice_abc123` for a stored ID. Use the same voice
if a slot is specified through both options.

A pending slot in Python can use a recorded assignment or the recorder's
legacy voice. Dart uses an explicit map to fill a pending slot. Both
report and skip slots that have no effective voice. Packs without a
registry keep the original recorded or default assignments in Python and
require a complete stored-ID map to record in Dart. A Python map for a
legacy pack still requires stored IDs for the clips selected for recording.

## Python resume and spending

Python keeps existing MP3s when you swap voices unless you use
`--no-resume`. Each published clip stores the voice used in the manifest.
If a request is awaiting recovery, finish it with its original request
settings before swapping that slot.

Both recorders share a cumulative $1.00 Wave 1 cap across packs, batches, and
runs in a checkout. The Python recorder counts prior Dart ledger spend and
reserves budget for one concurrent group or one batch at a time. After
publishing each clip, it updates `ttsCallsExecuted` and
`costEstimate.amountSpentUsd` using Gemini's token counts. Spanish Wave 1
also gets its own running total. The recorder stores MP3 playback seconds in
`metadata.dur` and keeps the original estimate in `metadata.estimatedDur`
for retake pricing.

Keep `content/town/.town-audio/` and `content/town/.town-audio.lock` in the
checkout between runs. The journal holds batch names, unfinished writes and
budget for requests with unsettled charges. A restart settles previous work
before making new requests. If a batch submission has an unknown outcome,
use its logged display name to identify the job in Gemini before reconciling
the journal. Keep the local journal and lock out of content commits.

The API contract is documented in the
[Gemini Batch guide](https://ai.google.dev/gemini-api/docs/batch-api) and the
[v1beta discovery document](https://generativelanguage.googleapis.com/$discovery/rest?version=v1beta).

## Dart Day 1 recorder

The Day 1 CLI is `coqui/tool/make_town_audio.dart`.

### What `day1` is

The first couple of playable minutes: Mamá in `family_house_front`, then `family_house_living`, Day-1 morning (page 34, section 1.1, beats 1 and 2).

It picks, from the pack in `content/town/es/` and nothing else:

1. the word-tap clip of every touch area in those two rooms, in order;
2. Mamá's A1 lines for the events a learner can hear on Day 1 (greet, intro, poke, prompt, unrecognized, speech accepted, speech missed, wrong item) that have a clip.

Only Wave 1 clips are picked. Mamá's template lines (the ones with `{item:...}` slots) have no clip and stay silent; the plan lists them.

The word taps use four voice slots: `mama__es-PR`, `hermana__es-PR`,
`colmado_clerk__es-PR` and `papa__es-PR`.

### Dry run (the default)

At `coqui/`:

```
dart run tool/make_town_audio.dart --slice day1
```

It prints every clip, the seconds, the effective voices and presets, the
cost for 2026 and 2027, and whether it fits the cap. It makes zero network
requests and writes zero files.

### A real run

Only `--record` makes calls. It needs:

- `GEMINI_API_KEY` in the environment (sent as a header, never printed);
- resolved voices from the pack registry or `--voices <file.json>`;
- `ffmpeg` on the PATH.

```
dart run tool/make_town_audio.dart --slice day1 --record
```

It writes the mp3 files to `<pack>/audio/<dialect>/`, one clip at a time. There is one output place, the pack folder, so there is one ledger.

### The cap

`approvedCapUsd` is the shared $1.00 Wave 1 cap Salim approved on Dec 5, 2026. The Dart recorder uses the synchronous endpoint at the Standard price and includes a 1.25 retake buffer in its estimate. It refuses before the first call if what is already spent plus what is still to record would pass the cap, and it checks again before every call.

Every request has a hard limit, `maxOutputTokens` 1024 (about 41 seconds of audio; the longest day1 clip is under 4 seconds). Before every call, retries included, the run stops if the ledger total plus the most that one call can cost (its request at the input price plus 1024 output tokens at the output price) would pass the cap. A call that times out, or whose answer has no usage numbers, counts that worst case. If an answer stops at the limit (`MAX_TOKENS`) or is billed above it, the audio is saved raw, the spend is kept, and the run stops.

### The ledger

`<pack>/audio/<dialect>/recordings.json` is written after every paid call: the total spent and, per clip, the manifest voice id, the Gemini voice used, text, style, seconds, dollars and whether it finished. The money is written the moment the answer arrives, before the audio is read or encoded. A finished clip with the same voice IDs, text, and style is skipped if its MP3 exists. Changing the effective voice or style schedules a retake. A corrupt ledger stops the run. Commit `recordings.json` together with the mp3 files so later runs can account for the Day 1 spend.

A call that times out or breaks may still have been billed. The most that call could cost is counted as spent (not finished), and the run stops.

If a paid answer cannot be used (an unknown audio type, no audio, a failed encode), the raw bytes are saved next to the target as `<clip id>.raw`, the spend stays in the ledger as not finished, and the run stops. The `.raw` files are leftovers: they are never committed.

### Retakes

Delete the clip's mp3 and run again. Its earlier spend stays in the total.

### Day 1 rollout (#785)

The app side is done: the app plays Town clips from `content/town/<pack>/` (`townClipPlayer` with `townClipBaseOf` in `real_platform.dart`, #791). What is left, in this order:

1. A push that touches `content/town/**` must start a site publish (#795, still open). Without it the recorded files would not reach the live site.
2. Salim confirms the four effective voices in the recording plan.
3. Then recording, in the content lane.

Do not record before those are done.
