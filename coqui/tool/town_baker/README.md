# town_baker

The pure-Dart pipeline that turns the Meshy models (GLB files) into the pixel sprites the Town draws. Run everything at `coqui/`.

`<models>` is the folder of Meshy GLB files (from the Drive folder "7 Town Assets (Meshy)"). `<baked>` is a folder the baker writes.

## Step 1: bake

```
dart run tool/bake_town_sprites.dart --input <models> --output <baked> [--contact-sheets] [--audit-missing]
```

It writes `<baked>/manifest.json` and `<baked>/sprites/`. `--contact-sheets` adds pictures to check by eye. `--audit-missing` writes `missing_assets_report.json` (it spends nothing). Other flags: `--jobs`, `--cell-size`, `--directions`; see `--help`.

## Step 2a: pack the world sprites

```
dart run tool/pack_town_world_sprites.dart --input <baked> --output <out>
```

It packs the `ext_`, `prop_`, `veh_` and `ani_` sprites into two files in `<out>`: `town_world_manifest.json` and `town_world_sprites.bin`. A `feature_town` story commits those two files into `coqui/packages/features/feature_town/assets/`. This tool never writes there.

### How to verify

The committed pack was made from the current baked folder. Pack again and compare:

- the run prints `Packed 99 world sprites (ext=8, prop=79, veh=7, ani=5)`;
- `shasum -a 256 <out>/town_world_sprites.bin` gives `69042ca5127c880cd73b93cf0551395838bf895b0ca5780620fb871f217e9a32`, the same as the committed `town_world_sprites.bin`;
- the manifest is the same JSON as the committed one (the whitespace may differ, so compare the parsed JSON).

## Step 2b: pack the characters

The Character Creator and the NPCs draw from a second bundle, `creator_manifest.json` and `creator_sprites.bin`:

```
dart run tool/pack_town_creator_sprites.dart --input <baked> [--input <rebaked> ...] --output <out> [--exclude <csv of ids>]
```

- `--input` can be given several times. A later folder wins for an asset it has. A `_rigged` suffix on a baked id is ignored.
- `--output` is refused inside a package. A `feature_town` story commits the two files into its `assets/`.
- `--exclude` leaves ids out.
- A missing asset stops the run and names it.

The bundle holds 11 bodies, 9 hairs and 5 gear items, in this fixed order: the 9 bodies, 9 hairs and 3 gear items of the first bundle (`body_child`, `body_kid_overalls`, `body_kid_dress`, `body_kid_hoodie`, `body_casual_tee`, `body_casual_skirt`, `body_cardigan`, `body_hoodie`, `body_work_shirt`; `hair_short_messy`, `hair_side_part`, `hair_fade`, `hair_curly_afro`, `hair_bob`, `hair_wavy_mid`, `hair_long_straight`, `hair_bun`, `hair_braids`; `acc_glasses_round`, `acc_cap`, `acc_backpack`), then the new `body_apron`, `body_toddler`, `acc_mustache` and `acc_beard_short`. The apron and the face gear are for the grocers (`content/town/fr/npcs.json`, `content/town/ar/npcs.json`) and Papá; `body_toddler` is for the kid.

Every cell is a plain cut of the baked sheet, stored as run-length pairs. The output is the same every time.

### Face gear

The mustache and the beard have no head mount in the bake. The packer writes `"mount": "face"` (the app treats any mount that is not `backpack` as a head mount), moves the accent slots 14 to 17 to the hair slots 6 to 9 (in the cells and in the palette) so the gear takes the hair colour, and makes the back cell empty. Its anchors are made so the app's usual head-aligned drawing puts it on the face: the sprite's front width is 1.5 head radii (mustache) or 1.9 (beard), its centre is 0.5 radii below the head anchor, and in the side views 0.8 (mustache) or 0.2 (beard) radii to the side.

### Proof that it reproduces the committed bundle

Without the four new assets, the packer gives back the committed `creator_manifest.json` and `creator_sprites.bin` byte for byte:

```
dart run tool/pack_town_creator_sprites.dart --input <baked> --input <rebaked> \
    --exclude body_apron,body_toddler,acc_mustache,acc_beard_short --output <out>
```

- `creator_manifest.json`: sha256 `b7852288c4ac240dcb79c6ef1a86bb1f120849ffa39950c938f348d9822034f4`
- `creator_sprites.bin`: sha256 `f65724692c80eede1538ad858492f45961f618dee6e8523ec707487efb0b56b1`

Here `<baked>` is the older bake that the committed bundle mostly came from, and `<rebaked>` is a fresh bake of the five bodies `body_casual_tee`, `body_casual_skirt`, `body_cardigan`, `body_apron` and `body_toddler`. The full bundle (11 bodies, 9 hairs, 5 gear items) from the same two folders is 56439 bytes of manifest and 392854 bytes of sprites.

### Bake the bodies again

Bodies baked before the baker fix of commit `0a160282` are wrong, and the packer cannot tell. When a body is wrong it looks like this: `body_casual_skirt` has bare skin where the top should be, and `body_toddler` has half-skin shorts. Bake those bodies again with the current baker (put their GLB files in a folder and run step 1 on it) and give that folder as the later `--input`, so it wins.
