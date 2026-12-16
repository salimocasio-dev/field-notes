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
The optimizer checks all originals and keeps the 73 spike WebP inputs.
It adds clipboard and lightbulb from their original GLBs and encodes their
textures to WebP at up to 512 px. Meshopt compression preserves named nodes,
joint order and animation channels. Body meshes keep their triangle counts.
Other meshes target 42% of original triangle count with a 2.5% simplification
error limit. The optimizer checks named rig and animation data, mesh extents,
embedded bitstream headers, texture dimensions and scene geometry. The ledger
has the original, intermediate input and optimized fingerprints plus actual
geometry and texture dimensions.

`generate` reads and validates the private bytes, then writes the SPDX 2.3
manifest, copied and generated notices, the measured archive record and the
starter inventory. The committed third-party notices are upstream source
copies with pinned SHA-256 hashes. Their mapping is in
[assets/notices](../../assets/notices/README.md). The document's creation date
is fixed for reproducibility. The pipeline copies the original dictionary TSV
and its NOTICE byte for byte, retaining one canonical TSV in the repository.

## Room and audio inputs

The six room JSON files come from `content/town/es/rooms`. The spike's
`roomBuilders.ts` placements are enumerated in `profile.json`, including its
NPC bodies and hair. Each model's multiplicity is the greater of its spike
placement count and canonical `touchAreas` count for that room. The budget
adds the largest permitted player body and hair plus one held prop. GLB
instance counts are included. This bounds imported model geometry with every
listed instance counted as visible. M17 (#1588) updates the placement
inventory as it converts rooms. M19 (#1590) measures total rendered triangles
including procedural architecture and effects, and enforces the exported
mobile metadata on device. That metadata sets DPR at most 1.5, shadow mapping
and float PMREM off, and at most six concurrent GLB loads.

Day-1 selection includes the 139 unique spike keys from `sync-audio.py`,
family-house and V4 dialogue rules, and V4 recordings in the audio catalog.
Turn model-line keys resolve via dialogue-rule beats to recorded clip IDs.
Eleven source entries are pinned as planned recordings. Removing a recorded
file or adding a previously planned one requires updating the source and
regenerating. The package reads local audio and makes no synthesis calls.

## Verify the installation and optional packs

```sh
node src/cli.ts stage --models "$PRIVATE_MODELS" --stage "$STARTER_STAGE"
pnpm run check:assets --stage "$STARTER_STAGE"
pnpm run check:assets --stage "$ASSEMBLED_STARTER" --artifact "$SIGNED_APK_OR_IPA"
node src/cli.ts verify-pack --file "$OPTIONAL_PACK" --sha256 "$TRUSTED_SHA256"
```

The starter measurement uses a sorted ustar archive with normalized headers
and gzip level 9 over the actual bytes for all 75 optimized models, six rooms,
recorded Day-1 audio and its canonical metadata, the dictionary, UI fonts and
notices, and SPDX. The reference archive was measured with Node 22.23.2
and zlib 1.2.12. The committed measurement binds its result to those input
paths and hashes. CI checks the committed ledger, generated files, repository
bytes, room totals, and the measured archive record without access to
the private GLBs.

Explicit model or stage mode requires every private GLB and validates its
bytes and structure. The staging command writes the expected file layout to
a fresh external directory. Stage checking compares the required starter
paths and actually compresses every staged file, including extra files added
by assembly. The canonical stage must reproduce the pinned archive. With
`--artifact` the check also validates ZIP framing and gates the actual size
of the supplied APK, IPA or ZIP file. Every compressed measurement must be
at most 140,000,000 bytes inclusive.

M36 (#1607) owns final assembly, native/software notices, signing, and the
installed build check. Supply the optional pack SHA-256 from trusted release
metadata. Verification streams and hashes the actual pack bytes before use.
