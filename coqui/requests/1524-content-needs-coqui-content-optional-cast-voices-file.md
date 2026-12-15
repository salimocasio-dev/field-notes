# Request: Optional `cast_voices.json` support in `coqui_content`

## What I need

Optional first-class support in `coqui_content` (`TownPackLayerParser` and `LoadedTownPack`) for an optional `"castVoices": "cast_voices.json"` key in `manifest.files` (and/or optional loading of `cast_voices.json` when present in a Town pack directory).

Currently `TownPackLayerParser` strictly rejects unknown keys in `manifest.files`, so `content/town/*/cast_voices.json` cannot be declared in `manifest.json` yet.

Schema of `content/town/<pack>/cast_voices.json` (`schemaVersion: 1`):
- Top-level: `schemaVersion` (`int`), `packCode` (`String`), `language` (`String`), `defaultDialect` (`String`), `provider` (`String`), `model` (`String`), `accountProfile` (`String`), `speedPresets` (`Map<String, {multiplier: double, styleGuidance: String}>`), `voices` (`List<Map>`).
- Each entry in `voices`:
  - `slotId` (`String`, matching `npcs.json` `voiceId` and `audio_manifest.json` clip `voiceId`, e.g. `"mama__es-PR"`, `"vecina__es-PR"`)
  - `characterId` (`String`)
  - `dialect` (`String`, pack dialect matching `slotId` suffix)
  - `earTrainingDialect` (`String?`, `null` for pack-native anchors, or regional ear-training dialect e.g. `"es-DO"` for mixed-accent A2+ learners)
  - `languageCode` (`String`)
  - `fallbackLanguageCode` (`String?`)
  - `voiceId` (`String?`, non-empty when `status == "active"`, `null` when `status == "pending"`)
  - `voiceKind` (`"stored_custom" | "prebuilt" | "unassigned"`)
  - `speed` (`String`, key in `speedPresets`)
  - `speedMultiplier` (`double`)
  - `status` (`"active" | "pending"`)
  - `wave` (`int`)
  - `overrideDialects` (`List<String>`)
  - `notes` (`String?`)

## Why

Issue `#1524` adds swappable cast voice config tables (`content/town/es/cast_voices.json`, `content/town/fr/cast_voices.json`, `content/town/ar/cast_voices.json`) so voice design slots, stored custom voice IDs, prebuilt voice names, ear-training dialects, dialect overrides, and per-character synthesis speed presets live as data alongside `npcs.json`. Having `coqui_content` parse and expose `cast_voices.json` optionally allows future tooling and runtime layers to inspect cast voice metadata without breaking packs that omit `cast_voices.json`.

## What I am using meanwhile

`content/town/<pack>/cast_voices.json` sits alongside `manifest.json` without modifying `manifest.json` (`manifest.files` stays unchanged so `TownPackLayerParser` continues to validate all packs strictly), and `content/town/es/test_es_pack.py` plus `content/town/es/verify_with_loader.dart` validate `cast_voices.json` directly from disk.

## Order and branch

- Issue: `#1524`
- Branch: `lane/content/1524`
