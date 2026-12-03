# town_audio

Records the Town voices of one slice of the town with Gemini TTS. The CLI is `tool/make_town_audio.dart`; this folder holds the plan (`plan.dart`) and the recorder (`recorder.dart`).

## What `day1` is

The first couple of playable minutes: Mamá in `family_house_front`, then `family_house_living`, Day-1 morning (page 34, section 1.1, beats 1 and 2).

It picks, from the pack in `content/town/es/` and nothing else:

1. the word-tap clip of every touch area in those two rooms, in order;
2. Mamá's A1 lines for the events a learner can hear on Day 1 (greet, intro, poke, prompt, unrecognized, speech accepted, speech missed, wrong item) that have a clip.

Only Wave 1 clips are picked. Mamá's template lines (the ones with `{item:...}` slots) have no clip and stay silent; the plan lists them.

The word taps are not all Mamá's voice. The slice needs four voices, and the `--voices` map must have all four: `mama__es-PR`, `hermana__es-PR`, `colmado_clerk__es-PR` and `papa__es-PR`.

## Dry run (the default)

At `coqui/`:

```
dart run tool/make_town_audio.dart --slice day1
```

It prints every clip, the seconds, the voices, the cost for 2026 and 2027, and whether it fits the cap. No network, no files, no key. The same text every run.

## A real run

Only `--record` makes calls. It needs:

- `GEMINI_API_KEY` in the environment (sent as a header, never printed);
- `--voices <file.json>`: the voice ids Salim confirmed, for example `{"mama__es-PR": "voice_abc123"}`. Every voice in the plan must be there. No map is committed;
- `ffmpeg` on the PATH.

```
GEMINI_API_KEY=... dart run tool/make_town_audio.dart --slice day1 --record --voices <file.json>
```

It writes the mp3 files to `<out>/audio/<dialect>/` (`--out`, default the pack folder), one clip at a time.

## The cap

`approvedCapUsd` is 0.29 dollars: Salim's approval of Dec 3, 2026 for the whole of Wave 1. The recorder bills at the Standard price (it uses the synchronous endpoint), with the 1.25 retake buffer. It refuses before the first call if what is already spent plus what is still to record would pass the cap, and it checks again before every call. There is no flag to raise it.

## The ledger

`<out>/audio/<dialect>/recordings.json` is written after every paid call: the total spent and, per clip, the manifest voice id, the stored Gemini voice, text, style, seconds, dollars and whether it finished. The money is written the moment the answer arrives, before the audio is read or encoded. A clip that is finished with the same voice ids, text and style, and whose mp3 exists, is skipped; a different stored voice in `--voices` records the clip again. A corrupt ledger stops the run; it is never reset.

A call that times out or breaks may still have been billed. Its estimate is counted as spent (not finished), and the run stops.

If a paid answer cannot be used (an unknown audio type, no audio, a failed encode), the raw bytes are saved next to the target as `<clip id>.raw`, the spend stays in the ledger as not finished, and the run stops. The `.raw` files are leftovers: they are never committed.

## Retakes

Delete the clip's mp3 and run again. Its earlier spend stays in the total.

## What must come first (#785)

1. The Town clip base. The app must play Town clips from `content/town/<pack>/`. Today the app's clip player resolves every clip under `historia/` (`real_platform.dart` gives it the `historia/` base; the `content/town/` base is used only for the Town data files). So a clip recorded here would not play until that changes.
2. Publishing `content/town/**`.
3. Recording, in the content lane.

Do not record before those are done.
