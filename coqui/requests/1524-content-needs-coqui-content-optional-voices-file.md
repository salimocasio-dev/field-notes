# Request: Optional `voices.json` support in `coqui_content`

## What I need

Optional first-class support in `coqui_content` (`TownPackLayerParser` and `LoadedTownPack`) for an optional `"voices": "voices.json"` key in `manifest.files` (and/or optional loading of `voices.json` when present in a Town pack directory).

Currently `TownPackLayerParser` strictly rejects unknown keys in `manifest.files`, so `content/town/*/voices.json` cannot be declared in `manifest.json` yet.

Schema of `content/town/<pack>/voices.json` (`schemaVersion: 1`):
- Top-level: `schemaVersion` (`int`), `packCode` (`String`), `language` (`String`), `defaultDialect` (`String`), `provider` (`String`), `model` (`String`), `accountProfile` (`String`), `speedPresets` (`Map<String, {multiplier: double, styleGuidance: String}>`), `voices` (`List<Map>`).
- Each entry in `voices`:
  - `slotId` (`String`, e.g. `"mama__es-PR"`)
  - `characterId` (`String`)
  - `dialect` (`String`)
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

Issue `#1524` adds swappable cast voice config tables (`content/town/es/voices.json`, `content/town/fr/voices.json`, `content/town/ar/voices.json`) so voice design slots, stored custom voice IDs, prebuilt voice names, dialect overrides, and per-character synthesis speed presets live as data alongside `npcs.json`. Having `coqui_content` parse and expose `voices.json` optionally allows future tooling and runtime layers to inspect cast voice metadata without breaking packs that omit `voices.json`.

## What I am using meanwhile

`content/town/<pack>/voices.json` sits alongside `manifest.json` without modifying `manifest.json` (`manifest.files` stays unchanged so `TownPackLayerParser` continues to validate all packs strictly), and `content/town/es/test_es_pack.py` plus `content/town/es/verify_with_loader.dart` validate `voices.json` directly from disk.

## Order and branch

- Issue: `#1524`
- Branch: `lane/content/1524`
