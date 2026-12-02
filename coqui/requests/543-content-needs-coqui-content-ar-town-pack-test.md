# Request: Add permanent `ar_town_pack_test.dart` in `coqui_content`

## What I need

In `coqui/packages/core/coqui_content/test/`, add a permanent Dart unit test (`ar_town_pack_test.dart`) that loads `content/town/ar/` from disk through `TownPackLoader(fetch, basePath: 'content/town').load('ar')` (alongside `content/town/es/` and `content/town/fr/`) and asserts:
- zero `TownPackValidationException` issues,
- `packCode == 'ar'`, `language.code == 'ar-XA'`, `language.recognitionLocale == 'ar-SA'`, `language.direction == LanguageDirection.rtl`, `language.script == 'Arab'`, `language.partnerName == 'أبو كريم'`,
- `18` items (`14` `a1` + `4` `a2` with `speakingTier: SpeakingTier.active` and `situationId`), `2` rooms (`home_living`, `corner_shop_interior`), `2` buildings (`home`, `corner_shop`), `1` street (`street_suq_al_hayy`), `1` NPC (`baqqal` / `baqqal__ar-XA`), `19` dialogue rules, `56` audio manifest entries,
- `countWords` `1–5` (including reverse gender polarity for `3–5`) and all `58` Western + Eastern Arabic-Indic `digitWords`,
- all dialogue rule `clipId`s and item `forms.clipId`s resolve in `audioManifest`.

## Why

Order `#543` (`T6.4b content: Tiny Arabic proof-pack`) is scoped to `lane:content` (`content/town/ar/**` and `coqui/requests/**`) and cannot edit `coqui/packages/core/coqui_content/test/`. Adding a permanent test in `coqui_content/test/` ensures future changes to `TownPackLoader` or `content/town/ar/` are verified automatically in CI (`dart test -p vm`).

## What I am using meanwhile

`content/town/ar/verify_with_loader.dart` (run via `dart run --packages=coqui/.dart_tool/package_config.json content/town/ar/verify_with_loader.dart` and invoked inside `content/town/ar/test_ar_pack.py`) loads `content/town/ar/` directly through the real `TownPackLoader` and verifies a full simulated day on `TownWorldEngine`, `PalabrasStore`, and `TownRoomRuntime`.

## Order and branch

Order `#543` on branch `lane/content/543`.
