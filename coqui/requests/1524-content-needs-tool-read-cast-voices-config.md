# Request: Read `cast_voices.json` by default in Town audio recorders (`lane:tool`)

## What I need

Update `coqui/tool/town_audio/record_town_audio.py` and `coqui/tool/make_town_audio.dart` so they read `content/town/<pack>/cast_voices.json` by default when resolving a manifest `slotId` (`voiceId`) to a concrete Gemini TTS `voiceId`, `speed` preset, `speedMultiplier`, and `styleGuidance` (preserving `--voices <file.json>` as an optional flat `{ "<slotId>": "<voiceId>" }` CLI override for ad-hoc runs or account swaps).

## Why

Issue `#1524` introduces `content/town/es/cast_voices.json`, `content/town/fr/cast_voices.json`, and `content/town/ar/cast_voices.json` as the swappable data registry for cast voices, speed presets, and account profiles. Reading `cast_voices.json` in `lane:tool` ensures that swapping voices across accounts or languages requires zero code edits in Python or Dart recorder scripts, while keeping the flat `--voices <file.json>` CLI flag unambiguous and intact.

## What I am using meanwhile

`content/town/<pack>/cast_voices.json` lives as validated pack data alongside `npcs.json` and `audio_manifest.json` (and is verified against both by `content/town/es/test_es_pack.py` and `content/town/es/verify_with_loader.dart`), while the existing recorders continue using their current defaults or `--voices <file.json>` overrides until `lane:tool` picks up this request.

## Order and branch

- Issue: `#1524`
- Branch: `lane/content/1524`
