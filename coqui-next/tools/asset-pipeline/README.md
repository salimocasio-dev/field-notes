# Coquí starter asset pipeline

Run the package from `coqui-next/tools/asset-pipeline` with Node 22.18 or later.
The workspace's recursive build runs the offline check.

```sh
pnpm run check:assets
pnpm test
pnpm run typecheck
```

## Rebuild the private models and published manifests

Use original GLBs from the Coquí Town model library and the flattened,
WebP-optimized `public/models` directory from the house spike. The reference
run used the macOS ARM release of [gltfpack
1.0](https://github.com/zeux/meshoptimizer/releases/tag/v1.0). The executable
is checked against the pinned release SHA-256 before it runs. The package
also recognizes the macOS Intel and Ubuntu release executables. The checked-in
output hashes identify the reference build.

```sh
pnpm run optimize --gltfpack "$GLTFPACK" --originals "$ORIGINAL_MODELS" \
  --spike "$HOUSE_SPIKE_MODELS" --models "$PRIVATE_MODELS"
pnpm run generate --models "$PRIVATE_MODELS" --archive "$STARTER_TAR_GZ"
pnpm run check:assets --models "$PRIVATE_MODELS"
```

Use new paths for `PRIVATE_MODELS` and the optional `STARTER_TAR_GZ`.
The optimizer checks all originals and keeps the 73 starter spike WebP inputs.
It adds clipboard and lightbulb from their original GLBs and encodes their
textures to WebP at up to 512 px. Meshopt compression preserves named nodes,
joint order and animation channels. Body meshes keep their triangle counts.
Other meshes target 42% of original triangle count with a 2.5% simplification
error limit. The optimizer checks named rig and animation data, mesh extents,
embedded bitstream headers, texture dimensions and scene geometry. The ledger records original, intermediate and optimized fingerprints,
geometry and texture dimensions. Its 75-entry `models` array is the canonical
M16 starter subset. The separate 29-entry `extendedModels` array uses the
same optimizer with WebP encoding directly from the original GLBs.

`generate` reads and validates the private bytes, then writes the SPDX 2.3
manifest, copied and generated notices, the measured archive record and the
starter inventory. The committed third-party notices are upstream source
copies with pinned SHA-256 hashes. Their mapping is in
[assets/notices](../../assets/notices/README.md). The document's creation date
is fixed for reproducibility. The pipeline copies the original dictionary TSV
and its NOTICE byte for byte, retaining one canonical TSV in the repository.

## Prepare the private Family House workshop assets

```sh
node src/cli.ts prepare-house --workshop "$WORKSHOP_ROOT" \
  --gltfpack "$GLTFPACK" --dest "$PRIVATE_HOUSE_STAGE"
```

Use the trusted local workshop handoff, including
`checks/next-integration/loader-check.json`. The command selects the five
supported child bodies, Abuela with her glasses, Abuelo, Mami, Papi, Sofía,
the three house animals, and four drink and handoff motion references.
It matches exact source keys and relative paths and verifies each file's
size, SHA-256 and sampled clip names against the handoff. It passes the
three verified animal files through byte for byte and converts the portable
GLBs with the pinned gltfpack release, Meshopt and embedded WebP up to 512 px.

Choose a new directory outside the checkout and workshop with an existing
parent. The command writes `actors/`, `motion-references/` and
`inventory.json` inside it. Motion-reference GLBs include their demonstration
actors and props. The inventory records source and output fingerprints,
geometry and clip counts, and the loader check and optimizer fingerprints.
Keep the staging directory and editable workshop files private.

## Build the private Family House test starter

Use the same private model directory as M16, the workshop root and the pinned
macOS ARM optimizer. Run from this package with Node 22.23.2 and zlib 1.2.12
for the reference gzip bytes. Leave calls and optional downloads disabled.
The destination must be new, private and outside the checkout and workshop.

```sh
node src/cli.ts assemble-house --models "$PRIVATE_MODELS" --workshop "$WORKSHOP_ROOT" \
  --gltfpack "$GLTFPACK" --dest "$HOUSE_TEST"
node src/cli.ts check-house --stage "$HOUSE_TEST"
```

The build recreates the prepared set in private scratch space. The fixed
17-source allowlist and loader fingerprints establish the preparation
inventory. The separate integration map assigns NPCs, animal models and
step cues. A changed handoff requires reviewing its pins in `house-pack.ts`.
Neither input report, the demo GLBs nor their captions ship.

The test adds 13 actor files and 21 shared motion files to a normal starter.
The original model IDs still resolve to the same bytes. Select the separate
`house-profile.json` for test integrations. It maps each scene's NPC and
animal roles to the new IDs, removes duplicate hair from the dressed cast,
and counts a player with hair and a held prop against the 50,000 triangle
limit. The five child bodies share the kid role. Animal clips stay embedded
on their own rigs. Source and output SHA-256 values identify each conversion.

Use `cues[step]` to select a motion ID for the accepted event. Multiple
entries distinguish the two ball sizes, sit and seated, or recline and
sleep. The 21 motion files contain the original clip name and duration,
actor tracks by cast role, separate prop tracks and named contact events
in seconds. The landmarks follow the workshop's porch, interact, wash,
sit, rest and patio timelines. Preserve event meaning when selecting
contact beats. For example, only `transfer` changes ownership. Track
names use Three.js properties and the original joint names without cast
prefixes. Use the actor's tracks with `AnimationClip.parse` and a unique
clip UUID. Bind optional morph tracks only on a matching mesh with the
same ordered target names. Preserve grip signals for rigs without grip
shapes. Prop curves target the existing room objects and effects.

The test build checks decompressed rigs with the Town stage binder. Its
CPU pass checks WebP headers separately and skips texture decoding. The
offline traversal checks both profiles against the installed game data
and recordings. App activation, rendered interaction QA and native
measurements remain separate. The app's default resolver stays unchanged.

Only `generate-house` (same arguments as `assemble-house`) refreshes
`assets/manifests/house-test.json` and `assets/packs/starter-notices/house-test.md`.
Review changes before accepting a new reference. Both assembly commands
build a control with the same test-only Vite inventory, then measure both
complete web trees as deterministic gzip archives under 140,000,000 bytes.
The release receipt and SPDX cover the worker, packages, PBR textures,
workshop files and notices. `check-house` compares the installed tree
against the committed pins without requiring workshop access.

## Room and audio inputs

The six M16 room JSON files come from `content/town/es/rooms`. The
original spike placement counts remain in `profile.json` for the M16
receipt, including NPC bodies and hair. Each model's multiplicity is the greater of its spike
placement count and canonical `touchAreas` count for that room. The budget
adds the largest permitted player body and hair plus one held prop. GLB
instance counts are included. This bounds imported model geometry with every
listed instance counted as visible. The same profile separately records the public
`SCENE_MODEL_INVENTORY` for the 23 active Spanish Town scenes.
`check:assets` compares those counts and model IDs against
`@coqui/town-scenes` and checks actual optimized geometry for each room,
including the player and held prop. The Family House uses starter models
throughout. M19 owns total on-device rendering measurements including
procedural architecture and effects. That metadata sets DPR at most 1.5, shadow mapping
and float PMREM off, and at most six concurrent GLB loads.

Day-1 selection includes the 139 unique spike keys from `sync-audio.py`,
family-house and V4 dialogue rules, and V4 recordings in the audio catalog.
Turn model-line keys resolve via dialogue-rule beats to recorded clip IDs.
Eleven source entries are pinned as planned recordings. Removing a recorded
file or adding a previously planned one requires updating the source and
regenerating. The package reads local audio and makes no synthesis calls.

## Compile Quest Factory rooms

From this package with Node 22.18 or later, pass all room definitions that belong
to the same world. The parent of `--dest` must exist outside the checkout. The
compiler creates the destination only after every input and bake passes.

```sh
pnpm run compile:rooms --dest /tmp/quest-rooms --catalog /tmp/catalog.json \
  /tmp/hall.json /tmp/yard.glb
```

The optional catalog is an object with `audioClips` and `vocab` arrays of ID
strings. With no catalog, those arrays are empty. `compileRooms` in
`src/room-compiler.ts` accepts in-memory `{ filename, bytes }` inputs and returns
the generated files by relative path. Each `rooms/<id>.spatial.json` points to
`rooms/<id>.navmesh.json` relative to the output directory. Parse the latter
with `JSON.parse` and pass the resulting navcat `NavMesh` to its query functions.
The output also includes `world-manifest.generated.ts` and `_world_externals.ink`.

Use right-handed, Y-up metres. The world floor plane is `Y=0`. Compact JSON
has a `roomId` and a `nodes` array. Its positions and `[x,z]` polygon pairs
are already in world coordinates. A spawn's `facingYawRadians` rotates local
`+Z` toward world `+X` at positive angles.

```json
{
  "roomId": "hall",
  "nodes": [
    {"role": "walkable_floor", "entityId": "floor", "polygon": [[0,0],[8,0],[8,6],[0,6]]},
    {"role": "spawn", "entityId": "arrival", "position": [2,0,2], "facingYawRadians": 0},
    {"role": "door", "entityId": "yard_exit", "position": [6,0,4],
     "targetRoom": "yard", "targetSpawn": "entry", "traversal": "oneWay"}
  ]
}
```

GLBs use `extras.roomId` on the active scene. If the file has one scene, the
scene can be implicit. Put `role` and `entityId` in tagged node extras. For
`walkable_floor`, `obstacle` and `camera_zone`, also set `polygon` to an open
ring of at least three local `[x,z]` pairs in the node's local `Y=0` plane. For
`spawn`, `door`, `prop` and `npc_anchor`, the compiler uses the transformed
node origin. A spawn faces the horizontal projection of its transformed
local `+Z`. GLB helpers derive their placement from the full parent chain.
Meshes can serve as visual geometry while the tagged helpers define the
spatial data. Untagged decoration is ignored. Use self-contained GLBs with
zero Khronos validator errors or warnings.

Door nodes require `targetRoom` and `traversal` (`oneWay` or `bidirectional`).
Use an existing spawn ID in the destination room for `targetSpawn`, or omit it
or set it to `null` to leave arrival selection unspecified. Room IDs must be
portable filename stems and unique under ASCII case folding. NPC, prop and
door IDs share a world-wide namespace. Spawn and zone IDs are local to each room.

`interactRadius` gives props, doors and spawns a positive circular footprint
in metres, with defaults of 0.35, 0.30 and 0.25 respectively. GLB scale and
shear use the largest planar stretch for the clearance circle. Any contact
between these footprints and other footprints or obstacle polygons fails
validation. Only obstacle polygons cut holes in the floor. A prop anchor marks
where a player stands to interact. For a solid table with an item on it, draw
the table as an `obstacle` and place the item's `prop` helper beside the table
with room for its clearance circle.

Rooms support simple horizontal polygons, including concave floors. Use separate
obstacle polygons for holes. Floors must share the world floor plane. Obstacles
and camera zones project to XZ. Coordinates, yaw and radii round to six decimal
places before the bake, and polygons have canonical winding and starting points.
The limits are 512 tagged nodes per room, 128 vertices per polygon, and ±1000 m
per coordinate. Navcat uses 0.10 m horizontal and 0.05 m vertical cells, a
0.20 m agent radius, and up to 512 cells on either axis and 131,072 cells total.
Spawns and prop anchors must lie on the baked surface in XZ within one vertical
cell of it.

Include the generated Ink header with `INCLUDE _world_externals.ink`. For
in-memory compilation, supply it through inkjs's file handler. Its nonempty ID
groups are `LIST world_<kind>` and items are `id_<kind>_<hex>`, where each
UTF-16 code unit of the ID contributes four lowercase hex digits. The header
declares `holdingProp`, `doorUnlocked`, `giveProp`, `takeProp`, `unlockDoor`,
`lockDoor` and `teachVocab`. With Ink external fallbacks enabled, the query
functions return false and the effect functions do nothing.

## Reproduce M16 and assemble the offline starter

```sh
node src/cli.ts stage --models "$PRIVATE_MODELS" --stage "$M16_STAGE"
pnpm run check:assets --stage "$M16_STAGE"
node src/cli.ts assemble --models "$PRIVATE_MODELS" --dest "$STARTER_DIST"
node src/cli.ts check-release --stage "$STARTER_DIST"
COQUI_VERIFY_DIST="$STARTER_DIST" pnpm test
```

M16's measurement uses normalized ustar headers, lexically sorted paths and
gzip level 9 over the 75 private optimized GLBs, six rooms, recorded M16
audio, canonical content, fonts, dictionary and notices. The archive
reproduces on Node 22.23.2 with zlib 1.2.12. Its receipt binds the original
serialized starter ledger subset and file fingerprints. This is a base
archive measurement.

`assemble` verifies that receipt with the actual models, stages the
release inputs, and runs the production app Vite build using
`COQUI_STARTER_PACK_DIR`. Use a new destination outside the checkout.
The returned folder can be copied as the Capacitor app's `dist` before
`pnpm run cap:sync`. It includes the canonical Spanish Town JSON under
`content/town/es/`, the dictionary under `coqui/app/assets/dictionary/`,
the worklet, the UI fonts and 1,606 recorded clips. These cover the M16
clips, Family House dialogue and applicable general rules, and recordings
linked by items in its six rooms. Unrecorded catalog entries remain
planned. The other recorded Town MP3s and all 29 extended GLBs live in
the optional archives.

Assembly inventories the actual Vite outputs and lists contributors to each
JavaScript chunk. `release-receipt.json` binds the files to their sizes,
SHA-1 and SHA-256. The final `licenses.spdx.json` identifies every other
file in the starter, including the receipt. Its offline notices cover
runtime JavaScript, native dependencies, the worklet, fonts, dictionary,
models and recorded content. `check-release` checks the exact file list,
canonical inputs, all checksums and the generated SPDX. The Family House
check traverses the real reducer with filesystem-only content and the
actual packaged MP3s for both character variants. It exercises the six
rooms and all 85 steps. Installed browser/WebView interaction, sound
output, and clean airplane-mode tests belong to the app and release lanes.

The release-only notice sources live in
[`assets/packs/starter-notices`](../../assets/packs/starter-notices).
The existing profile notice panel uses the original M16 source inventory.

## Publish or install optional media

```sh
node src/cli.ts generate-packs --models "$PRIVATE_MODELS" --dest "$PRIVATE_PACKS"
node src/cli.ts install-pack --id town_extended \
  --file "$PRIVATE_PACKS/town_extended.tar.gz" --dest "$MEDIA_STORE"
node src/cli.ts install-pack --id town_audio \
  --file "$PRIVATE_PACKS/town_audio.tar.gz" --dest "$MEDIA_STORE"
```

Generation writes two deterministic private archives and the public
[optional media inventory](../../assets/packs/optional-media.json). Each
archive ships an SPDX manifest and an offline notice. The repository holds
only the pins and member inventory. Keep the archive bytes outside the
checkout. The installer accepts the two media IDs, copies an archive to a
temporary directory inside the existing media store, checks the pinned
size and SHA-256, and atomically replaces the installed archive. A failed
check leaves the previous archive usable. App integration can consume
the verified archive separately from the Plan entitlement decision.

## Measure the signed native starter

Work in a disposable native checkout. Copy the assembled folder into the
app's `dist`, sync Capacitor, and build the target using its existing
signing configuration. Generate the Android resolved runtime dependency
report with the same Gradle variant that builds the AAB:

```sh
# From the disposable app's android directory. Select debugRuntimeClasspath
# for a local debug AAB.
./gradlew -q -I "$PIPELINE/android-runtime.gradle" \
  -PcoquiRuntimeConfiguration=releaseRuntimeClasspath \
  :app:coquiRuntimeComponents > "$ANDROID_COMPONENTS"

# From the asset pipeline directory.
node src/cli.ts verify-android --stage "$STARTER_DIST" --artifact "$AAB" \
  --bundletool "$BUNDLETOOL_JAR" --dependencies "$ANDROID_COMPONENTS"
node src/cli.ts verify-ios --stage "$STARTER_DIST" --artifact "$DEVICE_IPA" \
  --dependencies "$SWIFT_PACKAGE_RESOLVED"
node src/cli.ts verify-ios-simulator --stage "$STARTER_DIST" \
  --artifact "$SIMULATOR_APP" --dependencies "$SWIFT_PACKAGE_RESOLVED"
```

Android verification requires the complete signed AAB to be smaller than
150,000,000 bytes. It checks the JAR signatures, verifies the embedded web
tree, builds the split APK set with bundletool, and checks that
`get-size total` MAX is at most 140,000,000 bytes. The
[Android bundletool documentation](https://developer.android.com/tools/bundletool)
defines the download estimate.

The device IPA check requires an iPhoneOS Mach-O, an Apple-anchored valid
signature, the exact embedded web tree, the approved Swift dependencies
and a compressed file no larger than 140,000,000 bytes. The separate
simulator check verifies its Xcode signature, simulator Mach-O and embedded
files. It produces no device-size or device-signing evidence. See
[Apple's code-signing guidance](https://developer.apple.com/documentation/technotes/tn3161-inside-code-signing-certificates).

## Optional Town Workshop archive

Use the local workshop, the M16 model files, the workshop's Town exterior
originals, a pinned House test tree and the pinned gltfpack 1.0 executable.
Create both private destinations outside the checkout and workshop. Run from
`coqui-next/tools/asset-pipeline`.

```sh
node src/cli.ts assemble-town-workshop \
  --workshop "$WORKSHOP_SOURCE" --models "$PRIVATE_MODELS" \
  --originals "$TOWN_ORIGINALS" --house "$HOUSE_TEST" \
  --gltfpack "$GLTFPACK" --dest "$PRIVATE_PACKS"

node src/cli.ts install-pack --id town_workshop \
  --file "$PRIVATE_PACKS/town_workshop.tar.gz" --dest "$OPTIONAL_MEDIA"
```

`generate-town-workshop` takes the same options and regenerates the public
`assets/packs/town-workshop.json` evidence for an intentional pin update.
`assemble-town-workshop` verifies the regenerated evidence against Git.
Keep the archive and full catalog private. The catalog records ordered GLB
slices and exact shared media pointers, ride configuration and attachment
nodes, and separate joint, root, morph and prop destinations. Track sample
blobs are keyed by their content across every actor and motion. The archived
catalog, SPDX inventory and notices travel with those blobs. The standalone
catalog written beside the archive is for inspection.

Resolve a model by its catalog `id`. For an `assembly`, concatenate
`glb-slices/<sha256>` in the listed order and verify the result against the
assembly fingerprint. For a `shared` model, resolve its `pack` and `id` through
the existing starter, `town_extended`, or House test inventory and verify
the referenced bytes. Each motion track pairs its target `name` with a
`hash` of the JSON samples in `track-samples/<sha256>`. Use the motion's
`playback` and keep actor root, joint, morph and prop bindings in their
cataloged scopes.

The installer checks the expected compressed size and digest on a staged
copy, then atomically replaces the archive. A corrupt download leaves the
previous archive available. The optional archive is independent of the
starter, legacy optional pack pins and the House verification receipt.
