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
