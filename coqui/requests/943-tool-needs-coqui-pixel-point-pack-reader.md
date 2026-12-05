## What I need

Wave 3 needs a pure Dart TPP1 reader and a point-prop draw entry point in `coqui_pixel`. The reader should expose the shared palette and a lookup by asset ID. It should validate the file once and allow the renderer to read a packed prop many times. The draw entry point should take a decoded prop, an engine-space ground pivot `(x, y, floorZ)`, yaw in radians, a positive engine-units-per-meter scale, and whether it casts a shadow. It should draw depth-tested points using the current room camera, shade their base color using the decoded normals, and feed projected shadows to PpEngine's shadow mask.

### TPP1 v1 wire contract

All multi-byte values are little-endian. Offsets count from byte zero. The file is packed.

| Offset | Field |
| --- | --- |
| 0 | 4-byte ASCII magic `TPP1` |
| 4 | uint16 version, value 1 |
| 6 | uint16 prop count N, 1–65535 |
| 8–1031 | 256 RGBA8888 entries in R, G, B, A byte order. The baker uses `TownPalettes` with a shared `FixedPaletteQuantizer` |
| 1032 onward | N variable-length table records sorted by unique ASCII asset ID, then the payloads in table order |

Each record is a uint16 ID byte length (1–65535), that many ASCII bytes, six IEEE float32 AABB values `minX,minY,minZ,maxX,maxY,maxZ`, a uint32 absolute payload offset, and a uint32 point count (at least one). Bounds are finite, ordered and in meters in transformed glTF bind/rest world coordinates (+Y up). The first payload starts directly at the end of the table. Payloads are contiguous and end at EOF. The complete file fits `min(25,000 × N, 1,500,000)` bytes.

Each point is five uint8 values in order `qx,qy,qz,paletteIndex,normalCode`. On each axis the writer rounds and clamps `255 × (p - min) / (max - min)` to 0–255. Zero extent encodes zero. Decode `p = min + q × (max - min) / 255`. Look up each opaque base color directly in the embedded palette at slots 22–255. Convert the four palette bytes to the engine's packed `0xAABBGGRR` when needed.

The normal code is the dominant signed component of the world-space triangle winding normal. Codes 0–5 mean +X, −X, +Y, −Y, +Z, −Z in glTF space. Ties use X, then Y, then Z. Validate magic and version, record sizes, ID order and uniqueness, finite bounds, exact offsets and EOF, positive point counts, zero-extent coordinates, opaque fixed palette references and the normal range before making the pack drawable.

### Placement contract

The ground pivot in model meters is `((minX + maxX) / 2, minY, (minZ + maxZ) / 2)`. Subtract it from the decoded position and apply the right-handed axis map `(x, y, z) → (x, -z, y)`. Apply the same map to the decoded normal. Engine yaw rotates the local X/Y vector about +Z, with positive yaw sending +X toward +Y. Use `(x cos θ − y sin θ, x sin θ + y cos θ)` for positions and normals. Multiply the rotated position by engine units per meter, then translate it by the engine-space ground pivot. Use PpEngine's current `project` transform and its larger-depth-wins rule.

The four corners of the base AABB at glTF `minY`, transformed by the same pivot, axes, yaw and scale, bound the ground footprint. For each cast-shadow sample at placed `(x, y, z)`, set `h = z - floorZ` and project `(x + SHADOW_X × h, y + SHADOW_Y × h, floorZ)`. Stamp the floor shadow mask from that projection, using the rotated footprint and sample spacing to bound and fill the shadow.

## Why

Issue #943 delivers point packs for the true 3D kitchen and house props. The room renderer needs to project the same prop geometry from the four corner cameras and include it in depth and shadow rendering.

## What I am using meanwhile

The offline baker writes TPP1 and its tests decode fixture bytes independently. The baker documents the same contract and describes the character sprite export. [Town baker README](../tool/town_baker/README.md)

## Order and branch

#943 on `lane/tool/943`
