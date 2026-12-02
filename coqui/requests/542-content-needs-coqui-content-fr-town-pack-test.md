# Request: Add permanent `fr_town_pack_test.dart` in `coqui_content`

## What I need

In `coqui/packages/core/coqui_content/test/`, add a permanent Dart unit test that loads `content/town/fr/` from disk through `TownPackLoader(fetch, basePath: 'content/town').load('fr')` (alongside `content/town/es/`) and asserts:
- zero `TownPackValidationException` issues,
- `packCode == 'fr'`, `language.code == 'fr-FR'`, `language.direction == LanguageDirection.ltr`, `language.script == 'Latn'`,
- `18` items (`14` `a1` + `4` `a2` with `speakingTier` and `situationId`), `2` rooms (`home_living`, `corner_shop_interior`), `2` buildings (`home`, `corner_shop`), `1` street (`street_rue_du_coin`), `1` NPC (`epicier` / `epicier__fr-FR`), `19` dialogue rules, `56` audio manifest entries,
- all dialogue rule `clipId`s and item `forms.clipId`s resolve in `audioManifest`.

## Why

Order `#542` (`T6.4a content: Tiny French proof-pack`) is scoped to `lane:content` (`content/town/fr/**` and `coqui/requests/**`) and cannot edit `coqui/packages/core/coqui_content/test/`. Adding a permanent test in `coqui_content/test/` ensures future changes to `TownPackLoader` or `content/town/fr/` are verified automatically in CI (`dart test -p vm`).

## What I am using meanwhile

`content/town/fr/verify_with_loader.dart` (run via `dart run --packages=coqui/.dart_tool/package_config.json content/town/fr/verify_with_loader.dart` and invoked inside `content/town/fr/test_fr_pack.py`) loads `content/town/fr/` directly through the real `TownPackLoader` and verifies a full simulated day on `TownWorldEngine`, `PalabrasStore`, and `TownRoomRuntime`.

## Order and branch

Order `#542` on branch `lane/content/542`.
