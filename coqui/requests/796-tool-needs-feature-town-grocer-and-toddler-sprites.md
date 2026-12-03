# Request: Commit the new creator bundle and use the grocer and toddler sprites in `feature_town`

## What I need

The tool part is done: `dart run tool/pack_town_creator_sprites.dart` (see `coqui/tool/town_baker/README.md`) makes a creator bundle with `body_apron`, `body_toddler`, `acc_mustache` and `acc_beard_short` added, and it reproduces the committed bundle byte for byte without them. What is left is in `feature_town`:

1. Commit the new `creator_manifest.json` and `creator_sprites.bin` into `assets/`. The command, with `<baked>` the baked folder and `<rebaked>` a fresh bake of the bodies (the README says why):

   ```
   dart run tool/pack_town_creator_sprites.dart --input <baked> --input <rebaked> --output <out>
   ```

   The bundle then has 11 bodies, 9 hairs and 5 gear items.
2. Add the ids to the picker and the compositor (`creator_catalog.dart`, `character_compositor.dart`):
   - `body_apron` is for NPCs only (the French and Arabic grocers, `epicier` and `baqqal`): hidden from the kid creator.
   - `body_toddler` is offered to the kid (page 34, section 1.2, beat 0).
   - `acc_mustache` and `acc_beard_short` are for NPCs only (the two grocers, and `papa` has the mustache).
3. Draw the two face gear items after the hair and before the glasses, with the hair colour ramp on palette slots 6 to 9, and hidden when the character faces away. Their `mount` is `face`; the anchors already place them with the usual head-aligned drawing (`dyOffset` 0).

## Why

Story #796 (sprite pipeline). Page 34 section 1.2 lists `body_toddler` among the kid bodies, and page 34 section 4.1 lists the grocer assets as baked.

## What I am using meanwhile

Nothing changes in `feature_town` until its story lands. What the code does today (`creator_catalog.dart`, `character_compositor.dart`):

- `CharacterCompositor.compose` calls `CreatorCatalog.normalizeAppearance` without a level. A `bodyId` that is not in `allBodies` becomes `defaultAppearance.bodyId`, which is `body_child`. So the French and Arabic grocers draw as a child body, with their own skin and hair (those ids exist).
- A gear id that is not in the gear catalog is dropped, so `acc_mustache` and `acc_beard_short` are not drawn (this also applies to `papa`'s mustache).
- The kid creator lists 4 kid bodies (`body_child`, `body_kid_overalls`, `body_kid_dress`, `body_kid_hoodie`); there is no `body_toddler`.

## Order and branch

- Order: #796
- Branch: `lane/tool/796`
