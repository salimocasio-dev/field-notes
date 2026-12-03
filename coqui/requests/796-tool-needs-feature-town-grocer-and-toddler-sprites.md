# Request: Grocer and toddler sprites in `feature_town`'s creator pack

## What I need

`feature_town` needs these four baked assets in its creator pack (`assets/creator_sprites.bin` and `assets/creator_manifest.json`) and in its picker and compositor (`creator_catalog.dart`, `character_compositor.dart`):

- `body_apron`, `acc_beard_short`, `acc_mustache`: the French and Arabic grocers (`content/town/fr/npcs.json`: `epicier`, body `body_apron` and gear `acc_mustache`; `content/town/ar/npcs.json`: `baqqal`, body `body_apron` and gear `acc_beard_short`). The grocer clothes are for NPCs only and stay hidden from the kid creator. `acc_mustache` is also on `papa` in `content/town/es/npcs.json`.
- `body_toddler`: offered to the kid in the creator (page 34, section 1.2, beat 0).

All four are baked in `<baked>/manifest.json`. None is in the committed `creator_sprites.bin`, which has 9 bodies, 9 hairs and 3 gear items (see `coqui/tool/town_baker/README.md`).

The packer that made `creator_sprites.bin` was never committed, and the world packer cannot make it (its `--categories` are `ext`, `prop`, `veh`, `ani`). So a `tool` story must add a creator packer first; then a `feature_town` story commits the new pack and adds the four ids to the picker and compositor.

## Why

Story #796 (sprite pipeline). Page 34 section 1.2 lists `body_toddler` among the kid bodies, and page 34 section 4.1 lists the grocer assets as baked.

## What I am using meanwhile

Nothing changes in `feature_town` yet. What the code does today (read in `creator_catalog.dart` and `character_compositor.dart`):

- `CharacterCompositor.compose` calls `CreatorCatalog.normalizeAppearance` without a level. A `bodyId` that is not in `allBodies` becomes `defaultAppearance.bodyId`, which is `body_child`. So the French and Arabic grocers draw as a child body, with their own skin and hair (those ids exist).
- A gear id that is not in the gear catalog is dropped, so `acc_mustache` and `acc_beard_short` are not drawn (this also applies to `papa`'s mustache).
- The kid creator lists 4 kid bodies (`body_child`, `body_kid_overalls`, `body_kid_dress`, `body_kid_hoodie`); there is no `body_toddler`.

## Order and branch

- Order: #796
- Branch: `lane/tool/796`
