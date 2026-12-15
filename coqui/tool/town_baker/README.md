# town_baker

The pure-Dart pipeline that turns the Meshy models (GLB files) into the pixel sprites the Town draws. Run everything at `coqui/`.

`<models>` is the folder of Meshy GLB files (from the Drive folder "7 Town Assets (Meshy)"). `<baked>` is a folder the baker writes.

## Step 1: bake

```
dart run tool/bake_town_sprites.dart --input <models> --output <baked> [--contact-sheets] [--audit-missing]
```

It writes `<baked>/manifest.json` and `<baked>/sprites/`. `--contact-sheets` adds pictures to check by eye. `--audit-missing` writes `missing_assets_report.json` (it spends nothing). Other flags: `--jobs`, `--cell-size`, `--directions`; see `--help`.

### Angled character export

```sh
dart run tool/bake_town_sprites.dart --input <models> --output <angled> --angled-characters --contact-sheets
```

The sprite baker defaults to four level views. With `--angled-characters`, bodies, hair and accessories use a 30° downward pitch with the old CPU pixel engine's `SIN = 0.5` and `COS = sqrt(3) / 2`. Their sheet rows follow this order.

| Yaw (°) | Direction |
| --- | --- |
| 0 | `front` |
| 45 | `front_right` |
| 90 | `right` |
| 135 | `back_right` |
| 180 | `back` |
| 225 | `back_left` |
| 270 | `left` |
| 315 | `front_left` |

Use each asset's `directions` to locate its sheet rows and look up pose anchors. Angled assets also report `cameraPitchDegrees` and `directionYawDegrees`. The top-level `directions` gives the configured rows for level views. Body scale and framing are shared across the eight yaws and all grounded frames of that body. Accessories and the two hair layers use the same pitch and row order, with head anchors for compositing. Yaw zero views the glTF +Z side. The 90° view looks from +X.

Step 2b packs these sheets with `--angled` for the eight-direction Character Creator bundle.

### Angled prop and animal export

```sh
dart run tool/bake_town_sprites.dart --input <models> --output <baked> --angled-props --cell-size 128x128 --outline 0
```

`--angled-props` uses a 30° pitch with rows `front_right`, `back_right`, `back_left`, and `front_left` for props and animals. Both angled flags work with `--cell-size` in the same bake. The baker draws a 1-pixel outline by default. Use `--outline 0` to omit it.

## Step 2a: pack the world sprites

```
dart run tool/pack_town_world_sprites.dart --input <baked> --output <out>
```

It packs the `ext_`, `prop_`, `veh_` and `ani_` sprites into two files in `<out>`: `town_world_manifest.json` and `town_world_sprites.bin`. A `feature_town` story commits those two files into `coqui/packages/features/feature_town/assets/`. This tool never writes there.

Add `--angled` to pack the prop and animal entries from an angled bake manifest into `town_props_angled_manifest.json` and `town_props_angled_sprites.bin`. Use `--categories prop` or `--categories ani` to select one category.

### How to verify

The committed pack was made from the current baked folder. Pack again and compare:

- the run prints `Packed 99 world sprites (ext=8, prop=79, veh=7, ani=5)`;
- `shasum -a 256 <out>/town_world_sprites.bin` gives `69042ca5127c880cd73b93cf0551395838bf895b0ca5780620fb871f217e9a32`, the same as the committed `town_world_sprites.bin`;
- the manifest is the same JSON as the committed one (the whitespace may differ, so compare the parsed JSON).

## Step 2b: pack the characters

The Character Creator and the NPCs draw from a second bundle, `creator_manifest.json` and `creator_sprites.bin`:

```
dart run tool/pack_town_creator_sprites.dart --input <baked> [--input <rebaked> ...] --output <out> [--exclude <csv of ids>] [--angled]
```

- `--input` can be given several times. A later folder wins for an asset it has. A `_rigged` suffix on a baked id is ignored.
- `--output` is refused inside a package. A `feature_town` story commits the two files into its `assets/`.
- `--exclude` leaves ids out.
- The creator pack takes its cell width and height from the included entries. All included entries must use the same positive integer dimensions.
- `--angled` requires all eight directions and a 30° pitch on each included asset. It writes `creator_angled_manifest.json` and `creator_angled_sprites.bin`.
- A missing asset stops the run and names it.

The bundle holds 14 bodies, 10 hairs and 11 gear items, in this fixed order. Bodies: `body_child`, `body_kid_overalls`, `body_kid_dress`, `body_kid_hoodie`, `body_casual_tee`, `body_casual_skirt`, `body_cardigan`, `body_hoodie`, `body_work_shirt`, `body_apron`, `body_toddler`, `body_coat_medical`, `body_formal_suit`, `body_formal_dress`. Hairs: `hair_short_messy`, `hair_side_part`, `hair_fade`, `hair_curly_afro`, `hair_bob`, `hair_wavy_mid`, `hair_long_straight`, `hair_bun`, `hair_braids`, `hair_ponytail`. Gear: `acc_glasses_round`, `acc_cap`, `acc_backpack`, `acc_mustache`, `acc_beard_short`, `acc_glasses_rect`, `acc_sunglasses`, `acc_sunhat`, `acc_beanie`, `acc_tote_bag`, `acc_briefcase`. Every id used in `content/town/{es,fr,ar}/npcs.json` is in it, except the animal's `ani_coqui`; a test checks this.

Every cell is a plain cut of the baked sheet, stored as run-length pairs. The output is the same every time.

### Mounts

The manifest gives each gear item a `mount`: `head` (glasses, drawn on the head anchor), `face` (mustache, beard), `backpack`, `hat` and `hand`. All placement lives in the anchors, so the app draws every item with one formula: scale = body head radius / the item's `headRadiusPx`, and the item's point (`headX`, `headY`) lands on the target point.

- `hat` (`acc_sunhat`, `acc_beanie`): the target is the body's head anchor with no offset. The look is in the anchors: `headRadiusPx` is the baked 4.81 divided by 1.45 (sunhat) or 1.05 (beanie), so the hat is that much bigger than the head, and `headY` is the baked value plus 4 (sunhat) or 4.5 (beanie) adult pixels, in units of the new radius (`up / 4.81 * headRadiusPx`), so the hat rides up. `headX` is the baked one.
- `hand` (`acc_tote_bag`, `acc_briefcase`): the target is the body cell's right hand (`handX`, `handY`). In 48x64 cells, the grip point is the middle of the bag's box (`x + width / 2 - 0.5`) and two pixels below its top. `headRadiusPx` is 19.24 (4.81 / 0.25) for the tote and 21.86 (4.81 / 0.22) for the briefcase. The grip depth scales with cell height, and the radius scales with the smaller of the width and height ratios.

Every body cell has two more fields after `headRadiusPx`: `handX` and `handY`, the baked `handRight` anchor of that frame. Code that does not know them ignores them.

### The ponytail

`hair_ponytail` is baked with the tail behind the head, which makes a block above the head in the front view. The packer keeps the front layer of the front view as baked and makes its back layer empty. In the right, back and left views both layers are drawn at 0.85: `headRadiusPx` is the baked value divided by 0.85 and `headY` is the baked value plus 0.15 of that new radius.

The angled pack uses the same correction for the rear diagonals. At the front diagonals it keeps both layers and uses half the correction, with scale 0.925 and a shift of 0.075 times the adjusted radius.

### Face gear

The mustache and the beard have no head mount in the bake. The packer writes `"mount": "face"` (the app treats any mount that is not `backpack` as a head mount), moves the accent slots 14 to 17 to the hair slots 6 to 9 (in the cells and in the palette) so the gear takes the hair colour, and makes the back cell empty. Its anchors are made so the app's usual head-aligned drawing puts it on the face: the sprite's front width is 1.5 head radii (mustache) or 1.9 (beard), its centre is 0.5 radii below the head anchor, and in the side views 0.8 (mustache) or 0.2 (beard) radii to the side.

Each diagonal uses its own pixel bounds and projects the side offset by `sqrt(1/2)` in the corresponding direction.

### Proof that it reproduces the committed bundle

Without the ten assets added by #825, the packer gives back the committed `creator_sprites.bin` (11 bodies, 9 hairs, 5 gear items) byte for byte, and the committed manifest as JSON once `handX` and `handY` are taken out of the body cells:

```
dart run tool/pack_town_creator_sprites.dart --input <baked> --input <rebaked> \
    --exclude body_coat_medical,body_formal_suit,body_formal_dress,hair_ponytail,acc_glasses_rect,acc_sunglasses,acc_sunhat,acc_beanie,acc_tote_bag,acc_briefcase \
    --output <out>
```

- `creator_sprites.bin`: sha256 `70bf527f9d33aaed1e006881a27868520b0b9a10a8f656680cb2df7295183b12` (392854 bytes)
- `creator_manifest.json` of that run (with the hand fields): sha256 `2bff23eac825d20690d0b731deee0360ccf76b456c9a9d1eaae28ff3ccb5162c` (66223 bytes)

### The full bundle

Same command without `--exclude`:

- `creator_manifest.json`: 83478 bytes, sha256 `5a787e241293fc53753bee771c8dba38f47a874040d23f9bd0976f0cf3140c53`
- `creator_sprites.bin`: 506650 bytes, sha256 `57e1713c6ccd046c18c333786d7cc97d209589597b15fc8a825a074e5c716d96`

Here `<baked>` is the older bake of the whole catalog, and `<rebaked>` is a fresh bake with the current baker of the bodies and the ponytail listed below.

### Bake again

Bodies baked before the baker fix of commit `0a160282` are wrong, and the packer cannot tell. When a body is wrong it looks like this: `body_casual_skirt` has bare skin where the top should be, and `body_toddler` has half-skin shorts. Bake these with the current baker (put their GLB files in a folder and run step 1 on it) and give that folder as the later `--input`, so it wins:

`body_apron`, `body_cardigan`, `body_casual_skirt`, `body_casual_tee`, `body_coat_medical`, `body_formal_dress`, `body_formal_suit`, `body_toddler`, and `hair_ponytail`. The old ponytail bake sits back to front on the head.

## Smooth v2 bake and packs

Run all three commands from `coqui/`. Set `models` to the local GLB catalog. The
outputs stay in a temporary directory.

```sh
models=/path/to/town-models
out="$(mktemp -d)"
dart run tool/bake_town_sprites.dart --input "$models" --output "$out/baked" \
    --smooth --town-runtime --angled-characters --angled-props --walk-frames 8 --idle-frames 4
dart run tool/pack_town_world_sprites.dart --input "$out/baked" --output "$out/packed" \
    --smooth --angled
dart run tool/pack_town_creator_sprites.dart --input "$out/baked" --output "$out/packed" \
    --smooth --angled --poses idle,walk
```

This example matches the Town app's frame set. For full-precision, standalone
RGBA art, omit `--town-runtime`. Both packers crop the baked PNGs losslessly.

- `--town-runtime` is only for Town's swatch compositor. It preserves alpha,
  fixed pixels, accessory colors and every mask byte. Dark pupil samples in
  the skin band (RGB sum below 160) keep their original color. Other tinted
  body and hair samples store neutral values that preserve the eye and
  glasses brightness checks and the overalls' blue-denim test.
  Always supply all body swatches and the hair swatch when drawing these
  cells. The world bake rounds each RGB channel to the nearest multiple of
  three (maximum error 1 out of 255). No cell is resized. The bake manifest
  records `townRuntime: true`.
- Smooth `body_kid_dress` needs `body_child` in the same input catalog. The
  dress supplies its fabric color. Both outfits use the child's mesh, clips,
  camera and anchors. A fitted skirt flares around the moving thighs, and a
  shorter version covers the tee seam on `body_child` and `body_casual_tee`.
  The tilted `hair_short_messy` front layer includes the entire projected
  crown so the body layer cannot cover it.
- `--smooth` uses 2× supersampling on each axis. Set `--ssaa 4` for 4× on each
  axis. Either explicit `--ssaa 2` or `--ssaa 4` enables smooth mode by itself.
  The smooth renderer uses repeated bilinear texture sampling around texel
  centers, material color factors, continuous lighting, and straight RGBA. It
  resolves each cell before rendering the next. The smooth path has no indexed
  palette, outline, or contact-sheet support. Use a legacy bake for contact sheets.
- Smooth cells default to 144×192 for bodies, hair and accessories and 256×256
  for the world. `--cell-size WxH` overrides both defaults. The angled flags
  select the same eight character yaws and four world diagonal yaws described
  above. The smooth world pack supports props, animals including `ani_coqui`,
  vehicles and exteriors, and honors `--categories`.
- Smooth bodies use 8–12 frames each for walk and run and 4–6 for idle, with
  defaults of 12 and 6. Locomotion samples available clips at `frame / count`
  of their duration and uses a procedural cycle when a clip is absent. Idle
  uses a cosine breathing cycle. The manifest gives each pose's `fps`,
  `frameDurationMs`, `frameCount` and `loop`. Multiply frame duration by frame
  count for the loop duration. Idle is 2000 ms, walk is 600 ms, and run is
  426 ms. The bake keeps all other poses at their legacy counts and timings.
- The bake manifest has `version: 2`, `encoding: "rgba_png"` and `ssaa`.
  For each asset, `cellDirectory` is relative to the bake manifest. A color cell
  is `<row>_<column>_<layer>.png`. The character mask is
  `<row>_<column>_<layer>_mask.png`. Rows index the asset's `directions`;
  columns are the pose's `startColumn` plus its zero-based frame index. The
  layer is `main`, or `back` or `front` for the two split hair layers.
- The world filenames are `town_world_smooth_angled_manifest.json` and
  `town_world_smooth_angled_sprites.bin`. The creator filenames are
  `creator_smooth_angled_manifest.json` and `creator_smooth_angled_sprites.bin`.
  Smooth creator packs default to idle, walk and run for each body. Use
  `--poses <csv>` or the `packCreatorSprites(poses: ...)` option to select at
  least one of those poses. Selected poses are written in idle, walk, run
  order. Both hair layers and gear are packed with their usual mount and
  anchor corrections regardless of pose selection.
  `--input` overrides and `--exclude` still apply to the creator catalog.
  Every input to a smooth pack must be a v2 bake with the appropriate angled
  views. The legacy commands still accept their v1 inputs.

### Decode the v2 binary

Both pack manifests have `version: 2` and `encoding: "rgba_png"`. The binary
is a concatenation of complete 8-bit RGBA PNGs, encoded with adaptive row
filters and ZLib level 9. The packer compares each adaptive stream to all
five fixed filters and keeps the smallest compressed result. Each frame gives `offset` and `length`. Slice the
binary at `[offset, offset + length)` and pass those bytes to a PNG decoder.
Byte-identical PNGs share their offset and length within a pack. Read each
slice by its declared range.

Frame `width` and `height` are the full logical cell dimensions. The PNG
dimensions are `cropWidth` and `cropHeight`. To restore the color cell, fill
the full cell with `[0, 0, 0, 0]` and copy the decoded PNG into it at
`(cropX, cropY)`. The crop is the tight box containing every pixel with alpha
greater than zero. Split hair layers have independent crops. Empty and
intentionally blank frames use a transparent 1×1 PNG at `(0, 0)`.
For earlier v2 packs without crop fields, use the full `width` and `height`
at `(0, 0)`. The baker's loose PNG files keep the full dimensions.

Visible bounds, `cellWidth`/`cellHeight`, and all anchors use full cell
coordinates. The world manifest
keeps the feet anchor as `ax` and `ay`, the visible `bbox`, and all source
`anchors`. The creator manifest keeps its mount fields and placement anchors
such as `headX`, `headY`, `headRadiusPx`, `handX` and `handY`.

Creator frame entries give a second PNG slice through `maskOffset` and
`maskLength`, with the same crop as the color PNG. To restore the mask cell,
fill the full cell with `[0, 0, 0, 255]` and copy the decoded mask into it at
`(cropX, cropY)`. The packer requires these color and mask padding values
wherever cropping discards pixels. The creator manifest
declares `maskEncoding: "band_light_rgba8"`. Treat the mask channels as bytes.
Read mask texels with nearest sampling and disable color-space conversions.
The mask is opaque RGBA data with these channels.

| Channel | Meaning |
| --- | --- |
| R | Band ID, 0 fixed, 1 skin, 2 hair, 3 primary, 4 accent |
| G | Lighting multiplier from 0 to 2, decoded as `2 * G / 255` |
| B | Reserved, always 0 |
| A | Always 255 |

Without `--town-runtime`, the color PNG is the default appearance, including the model's textured
colors and lighting. For a customized band, look up the selected RGB color
by the band ID and multiply each component by the decoded lighting value.
Round and clamp each channel to 0–255, and copy alpha from the color PNG.
This takes constant time per pixel. Keep the original color PNG pixel when
the band is fixed or the user has not customized it. Use the color PNG's alpha
at every edge and on translucent lenses and visors. When several bands share
a resolved pixel, the mask stores the band with the most visible coverage
and its coverage-weighted average light. Fixed wins ties with other bands.
The creator pack remaps face gear's accent band to hair so it follows the
selected hair color.

## Bake 3D props directly to a point pack

```sh
dart run tool/bake_town_sprites.dart point-pack --input <models> --output <out>/house.tpp --density 2400
```

This command runs offline and writes one TPP1 file. The density defaults to 2400 points per square meter.

### TPP1 layout

Point-pack mode discovers local `.glb` props recursively using the baker's asset categories and uses the filename stem as the ID. It evaluates the selected scene in its rest pose with node transforms applied. For textured color, supply embedded PNG base-color textures with `TEXCOORD_0`. The baker uses wrapped UVs, nearest texels, base-color factors and material alpha cutoffs. Surviving samples are opaque. Their color is unlit so the engine can apply lighting after placing the model.

The exact byte layout is packed and little-endian.

| Offset | Data |
| --- | --- |
| 0 | ASCII `TPP1` (4 bytes) |
| 4 | Version (uint16, value 1) |
| 6 | Prop count N (uint16, 1–65535) |
| 8–1031 | 256 RGBA8888 colors in R, G, B, A byte order, built with `TownPalettes` and one shared `FixedPaletteQuantizer` |
| 1032 onward | N table records in ascending ASCII ID order, followed by all point payloads in the same order |

A table record contains the following fields in order.

| Field | Encoding |
| --- | --- |
| Asset ID length | uint16, 1–65535 bytes |
| Asset ID | Unique ASCII bytes of that length |
| AABB | Six float32 values in order minX, minY, minZ, maxX, maxY, maxZ. Units are meters in the transformed glTF bind/rest world, with +Y up |
| Payload offset | uint32 absolute byte offset from the start of the file |
| Point count | uint32, at least 1 |

Each payload has exactly `count × 5` bytes. Each point is five uint8 values in order `qx, qy, qz, paletteIndex, normalCode`. The first payload begins immediately after the final record. Payloads are contiguous and the last point ends at EOF.

For each axis, encode `clamp(round(255 × (p - min) / (max - min)), 0, 255)` and use zero when the extent is zero. Decode with `p = min + q × (max - min) / 255`. Palette indices 22–255 refer to opaque entries in the shared file palette. The normal code comes from the dominant signed component of the transformed triangle's winding normal, with ties resolved X, then Y, then Z.

| Code | glTF normal | Old CPU pixel engine normal at zero yaw |
| --- | --- | --- |
| 0 | +X | +X |
| 1 | −X | −X |
| 2 | +Y | +Z |
| 3 | −Y | −Z |
| 4 | +Z | −Y |
| 5 | −Z | +Y |

### Placement and shadows

Use the glTF ground pivot `((minX + maxX) / 2, minY, (minZ + maxZ) / 2)`. Subtract it from the decoded point and map the relative vector `(x, y, z)` to the old CPU pixel engine's `(x, -z, y)`. This keeps the axes right-handed and puts the pivot at the prop's ground position. Apply the same axis mapping to the decoded normal. Rotate positions and normals about engine +Z at object yaw θ, with positive yaw sending +X toward +Y. For the horizontal axes use `(x cos θ - y sin θ, x sin θ + y cos θ)`. Scale positions to engine units, translate to the placement pivot, and send each point to the engine's camera projection and depth buffer.

For a floor at `floorZ`, use the four transformed base AABB corners as a conservative footprint. For a cast shadow from a placed point `(x, y, z)`, set `h = z - floorZ` and project `(x + SHADOW_X × h, y + SHADOW_Y × h, floorZ)` into the existing shadow mask. The horizontal footprint and the sampled geometry rotate with the prop.

### Sampling and size

The density is a positive finite number in points per square meter. The baker distributes deterministic samples over triangle interiors in proportion to transformed surface area. It reserves one point per prop, then reduces the shared density when the estimated points would exceed the available budget. Opacity filtering can reduce the actual count. If all initial samples are rejected, a bounded second set of probes looks for one surviving sample. A prop with no sampleable surface fails the export.

The entire file, including the palette, IDs, records, and points, is at most `min(25,000 × N, 1,500,000)` decimal bytes. The baker rejects catalogs whose mandatory bytes exceed that limit before loading the meshes. Identical inputs and density produce identical bytes.
