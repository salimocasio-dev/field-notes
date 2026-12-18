# Drop the library's shell layout stand-in

## What I need

Remove `layout: { aboveBar, sideMargins }` from the library module in `src/modules/parts/library.tsx`, and update `test/modules.test.tsx` so it no longer expects those two fields for the library.

## Why

#1785 gives the library package its own side margins (16px, or the safe area when it is larger) and its own end room for the tab bar (`--noche-size-above-tab-bar` plus the safe-area bottom, plus Flutter's 24px end gap). While the shell still sets `data-margins` and `data-above` on `main.coqui-screen` for the library, the two would double.

## What I am using meanwhile

One commented block at the top of `packages/features/library/src/ui/library.css` cancels the shell's stand-in on the library's own elements only (`.library-root`), so the content's left edge is at 16px and the end room is not doubled. The package now owns both. Once the two fields are gone, that block can be deleted.

## Order and branch

#1785, `lane/next-feature-library/1785`.
