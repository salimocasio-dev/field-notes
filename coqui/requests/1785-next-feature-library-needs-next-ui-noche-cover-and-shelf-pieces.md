# Add the cover and shelf pieces the Flutter kit has

## What I need

Four pieces that `coqui_ui` has and `@coqui/ui` lacks:

- `NocheCover` with `nocheStableHash(id)`: the typographic book cover, blue for an even hash and plum for an odd one, in the regular (90 x 120) and small (60 x 84) sizes, using the `cover` and `coverSmall` types.
- `NocheSectionLabel`: the uppercase `label` heading with a bottom gap.
- `NocheProgressBar`: 4 or 8 high, a text-colour fill over a `line` track.
- `NochePlayDisc`: the orange 64px disc with a play or pause mark.

## Why

#1785 ports the library home, the reader and the import screen to match the Flutter app. All three use these pieces.

## What I am using meanwhile

Local copies in `packages/features/library/src/ui/` (`LibraryCover.tsx` and `LibraryPieces.tsx`), written from the Flutter sources with the same sizes and tokens. They can be deleted once the kit exports the pieces.

## Order and branch

#1785, `lane/next-feature-library/1785`.
