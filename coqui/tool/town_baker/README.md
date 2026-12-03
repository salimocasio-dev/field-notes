# town_baker

The pure-Dart pipeline that turns the Meshy models (GLB files) into the pixel sprites the Town draws. Two steps. Run both at `coqui/`.

`<models>` is the folder of Meshy GLB files (from the Drive folder "7 Town Assets (Meshy)"). `<baked>` is the folder the baker writes.

## Step 1: bake

```
dart run tool/bake_town_sprites.dart --input <models> --output <baked> [--contact-sheets] [--audit-missing]
```

It writes `<baked>/manifest.json` and `<baked>/sprites/`. `--contact-sheets` adds pictures to check by eye. `--audit-missing` writes `missing_assets_report.json` (it spends nothing). Other flags: `--jobs`, `--cell-size`, `--directions`; see `--help`.

## Step 2: pack the world sprites

```
dart run tool/pack_town_world_sprites.dart --input <baked> --output <out>
```

It packs the `ext_`, `prop_`, `veh_` and `ani_` sprites into two files in `<out>`: `town_world_manifest.json` and `town_world_sprites.bin`. A `feature_town` story commits those two files into `coqui/packages/features/feature_town/assets/`. This tool never writes there.

### How to verify

The committed pack was made from the current baked folder. Pack again and compare:

- the run prints `Packed 99 world sprites (ext=8, prop=79, veh=7, ani=5)`;
- `shasum -a 256 <out>/town_world_sprites.bin` gives `69042ca5127c880cd73b93cf0551395838bf895b0ca5780620fb871f217e9a32`, the same as the committed `town_world_sprites.bin`;
- the manifest is the same JSON as the committed one (the whitespace may differ, so compare the parsed JSON).

## Characters

The creator pack (the bodies, hairs and gear of the Character Creator and the NPCs) is a different file, and this folder cannot make it.

- These are baked in `<baked>/manifest.json`: `body_apron`, `acc_beard_short`, `acc_mustache` (the French and Arabic grocers: `content/town/fr/npcs.json` and `content/town/ar/npcs.json`) and `body_toddler`.
- The committed `creator_sprites.bin` (with `creator_manifest.json`) does not have them. It holds 9 bodies, 9 hairs and 3 gear items:
  - bodies: `body_cardigan`, `body_casual_skirt`, `body_casual_tee`, `body_child`, `body_hoodie`, `body_kid_dress`, `body_kid_hoodie`, `body_kid_overalls`, `body_work_shirt`;
  - hairs: `hair_bob`, `hair_braids`, `hair_bun`, `hair_curly_afro`, `hair_fade`, `hair_long_straight`, `hair_short_messy`, `hair_side_part`, `hair_wavy_mid`;
  - gear: `acc_backpack`, `acc_cap`, `acc_glasses_round`.
- The one-off packer that made `creator_sprites.bin` was never committed (the files came in with the Character Creator screen and no tool). The world packer's `--categories` only accepts `ext`, `prop`, `veh` and `ani`, so it cannot make that file. A new `tool` story has to add a creator packer before those assets can ship.
