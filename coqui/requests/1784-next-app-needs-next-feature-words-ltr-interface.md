# Keep the Words tab's English interface left to right

## What I need

The Words tab keeps its English interface LTR, like the Flutter shell, which wraps every tab in
`Directionality(textDirection: TextDirection.ltr)` (`coqui/app/lib/src/shell.dart`, the tab deck).
Course words keep their own `lang` and `dir`. `packages/features/words/src/words-tab.tsx:264` and
`:290` put `dir={dir}` (the course direction) on `.words-root`; that should be `ltr`, with only the
course text carrying `courseDirection(lang)`.

## Why

#1784 made the app root follow the course language's direction (`<html dir>` and `[data-noche-root]`
are `rtl` for Arabic) while the shell and the tab bar stay LTR. In Arabic the Words tab then
mirrors its English interface:

- "+ Add a word" sits on the left, the mirrored end.
- "words come back today" and its big 0 are right-aligned.
- The day chart reads Later, This week, 3 days, Tomorrow, Today from left to right.
- The Speaking/Listening toggle is reversed.
- "Play in the Town. Your words show up here." has its full stop on the left.

## What I am using meanwhile

Nothing: the Words tab mirrors in Arabic.

## Order and branch

#1784, `lane/next-app/1784`.
