# Support `--poses` filter in `tool/pack_town_creator_sprites.dart`

## What I need

Add a `--poses <csv>` filter option (for example `--poses idle,walk`) to `coqui/tool/pack_town_creator_sprites.dart` and `packCreatorSprites` in `coqui/tool/town_baker/creator_sprite_packer.dart` so future `creator_smooth_angled` bakes only pack the requested poses and omit unused poses (such as `run`) directly during packing.

## Why

#1480: `feature_town` only uses `CreatorPose.idle` and `CreatorPose.walk`. Packing the unused `run` pose added ~13.4 MB (38%) of dead PNG slices to `creator_smooth_angled_sprites.bin` (35.15 MB -> 21.73 MB without `run`), inflating the Flutter web/app asset bundle.

## What I am using meanwhile

Compacted the committed `creator_smooth_angled_manifest.json` and `creator_smooth_angled_sprites.bin` in `coqui/packages/features/feature_town/assets/` to strip the unused `run` pose slices and updated `CreatorSpritePack.decode` so `run` pose parsing is omitted/optional.

## Order and branch

#1480, `lane/feature_town/1480`.
