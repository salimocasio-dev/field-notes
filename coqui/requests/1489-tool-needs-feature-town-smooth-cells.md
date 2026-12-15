## What I need

In #1497, restore each cropped color and mask PNG to its logical cell in
the three Town loaders. Decode the slice at its declared offset, even when
another frame shares that offset. Use the crop dimensions for PNG validation.
Place the pixels at `cropX`, `cropY` on a transparent canvas for color and
an opaque black canvas for the mask. Keep anchors in full-cell coordinates.
Use the full cell at (0, 0) for older v2 packs without crop fields.

Follow the Town recipe in `coqui/tool/town_baker/README.md`. The runtime
profile needs the existing body and hair swatches. Keep the pupil visibility
test and use the same search rows for Dress and Casual in
`character_creator_test.dart`, since both now share the Casual rig.

## Why

#1489 changes the stored PNG dimensions. The existing loader expects full
cells, and the eye regression test assumes the old Dress skeleton.

## What I am using meanwhile

The tool tests reconstruct both channels, compare the bake byte for byte,
and check the rig, hem and crown. The app and its bundled assets stay on
the existing v2 files until the loader and packs land together.

## Order and branch

#1489, `lane/tool/1489`. Adoption belongs to #1497.
