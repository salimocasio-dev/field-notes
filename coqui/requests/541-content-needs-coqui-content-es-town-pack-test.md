# Request: Add permanent `real_town_pack_test.dart` in `coqui_content`

## What I need

In `coqui/packages/core/coqui_content/test/real_town_pack_test.dart`, add a permanent Dart unit test that loads `content/town/es/` from disk through `TownPackLoader(fetch, basePath: 'content/town').load('es')` (matching the pattern of `real_tree_test.dart`) and asserts:
- zero `TownPackValidationException` issues,
- exact item counts (`426` `level: a2` items = `364` core + `14` `pcic_a1_gap` + `48` `verbForm` split `34` `active` / `14` `receptiveFirst`; `168` `level: a1` items without `situationId`),
- `33` false friends (`isFalseFriend == true`), `45` `pr_confirm` items, `5` rooms, `12` buildings, `25` NPCs with unique `voiceId`s,
- all `dialogueRules` `clipId`s resolve in `audioManifest`.

## Why

Order `#541` (`T6.3 content: Puerto Rican Spanish v1 Town pack`) is scoped to `lane:content` (`content/town/es/**` and `coqui/requests/**`) and cannot edit `coqui/packages/core/coqui_content/test/`. Adding a permanent test in `coqui_content/test/` ensures future changes to `TownPackLoader` or `content/town/es/` are automatically verified in CI (`dart test -p vm`).

## What I am using meanwhile

`content/town/es/verify_with_loader.dart` (run via `dart run --packages=coqui/.dart_tool/package_config.json content/town/es/verify_with_loader.dart` and invoked inside `content/town/es/test_es_pack.py`) loads `content/town/es/` directly through the real `TownPackLoader` and verifies all invariants plus a thin `es-419` overlay.

## Order and branch

Order `#541` on branch `lane/content/541`.
