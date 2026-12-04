## What I need

`content/town/es/test_es_pack.py`, `test_audio_manifest_cost_and_zero_spend`, must accept a manifest that has recorded audio. Today it asserts `ttsCallsExecuted == 0` and `amountSpentUsd == 0.0` (the total and `waves.wave1_a1`). The first recorded audio PR makes both false.

Change it so that:

- `ttsCallsExecuted >= 0`;
- `amountSpentUsd` (total and `wave1_a1`) is at least 0 and at most 0.29 for wave 1;
- `wave2_a2` `amountSpentUsd` is still 0.0;
- every clip that has a `recordedVoice` has its mp3 at the clip's `path` under `content/town/es/`.

## Why

#881 adds the manual `Town audio` workflow, which records Wave 1 A1 clips and opens a PR that changes `content/town/es/audio_manifest.json` and adds mp3 files. That PR is correct only if the pack test accepts recorded state.

## What I am using meanwhile

Nothing runs that test in CI (`bash coqui/tool/test_all.sh` and `pr_guardrails.sh` do not call it), so the audio PR is not blocked. Whoever merges the first audio PR should run `python3 content/town/es/test_es_pack.py` and update it in the same change.

## Order and branch

- #881 (`lane/github/881`), blocks nothing; content lane follow-up for #785.
