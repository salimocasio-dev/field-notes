# What I need

Resolve the optional `town_workshop` catalog IDs, including shared pinned models, once the registry makes the pack available. Reassemble models from their verified ordered slices and load them with Three.js MeshoptDecoder and KTX2Loader. Bundle the matching Basis JS and WASM locally and initialize KTX2Loader against the active renderer. Keep the existing WebP asset route available.

# Why

Story #1740 emits Meshopt GLBs with ETC1S color and UASTC normal or attribute textures for optional Town workshop media. The consumer needs the verified catalog and offline decoder setup before these assets can be activated.

# What I am using meanwhile

The private pipeline verifies byte-identical assembly, decodes the compressed mesh views and transcodes the Basis textures locally. The existing House and Day 1 build remain independent of the optional archive.

# Order and branch

#1740, `lane/next-asset-pipeline/1740`.
