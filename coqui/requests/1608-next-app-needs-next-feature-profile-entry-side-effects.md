# Keep Me's stylesheet in a production build, and fit two cut labels

## What I need

1. `packages/features/profile/package.json` lists only `**/*.css` in `sideEffects`, and `src/profile.css` is imported only by `src/index.ts`. A production build treats `src/index.ts` as free of side effects and drops the stylesheet. Add `./src/index.ts` to `sideEffects` (town and words already do), or import the stylesheet from the component that uses it.
2. Two labels are cut at a 393px-wide phone. The level check's "Start" button (`yoStart`) shows as "S.." beside its description, because its row lets the text squeeze the button, and the chart's last day label "Today" shows as "TOD...". Give the button its natural width (or put it under the text) and let the day label fit (a smaller label or `min-inline-size`).

## Why

M37 #1608 registers the profile feature. In the built app the Me tab had no styles at all until the app's Vite config marked the entry of every `@coqui/feature-*` package as having side effects.

## What I am using meanwhile

`vite/features.ts` marks each feature entry as having side effects as it is loaded, and `test/feature-styles.test.ts` builds a small page through that plugin and checks that a class of each of the eight stylesheets is in the CSS. When the package fixes item 1 the plugin can go. Item 2: nothing; the shell must not restyle the package. Me's side margins and bar room are already right today, so the shell adds nothing for it.

## Order and branch

M37 #1608, `lane/next-app/1608`.
