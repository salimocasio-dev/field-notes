# Let Biblioteca own its side margins and the room for the tab bar

## What I need

The library screen (`.library-home` and its sections) should have its own 16px left and right margins, and should pad its own end by `--noche-size-above-tab-bar` as words, town, profile and speaking do. The import screen and the book reader already have their own page and need nothing.

## Why

M37 #1608 registers the library feature. Its home screen touched the screen's edges, and it left no room for the tab bar, so its last row scrolled under the bar.

## What I am using meanwhile

The shell gives the library part what it lacks, through `AppModule.layout` in `src/modules/parts/library.tsx`: `sideMargins` (16px at the left and right) and `aboveBar` (the screen ends above the bar). Once the package owns both, remove the two fields; if it keeps its margins while they are still set, they would double.

## Order and branch

M37 #1608, `lane/next-app/1608`.
