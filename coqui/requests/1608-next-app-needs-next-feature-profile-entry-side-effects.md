# Keep Me's stylesheet in a production build, and let Me own its margins

## What I need

1. `packages/features/profile/package.json` lists only `**/*.css` in `sideEffects`, and `src/profile.css` is imported only by `src/index.ts`. A production build treats `src/index.ts` as free of side effects and drops the stylesheet. Add `./src/index.ts` to `sideEffects` (town and words already do), or import the stylesheet from the component that uses it.
2. `.profile-page` in `profile.css` has no side padding of its own. Give the Me screen and its sub-screens (Languages, Plans) their 16px left and right margins in the package, as other features do, so that they do not depend on what they are wrapped in. The bar room at the end (`--noche-size-above-tab-bar`) is already the package's.

## Why

M37 #1608 registers the profile feature. In the built app the Me tab had no styles at all until the app's Vite config marked the entry of every `@coqui/feature-*` package as having side effects.

## What I am using meanwhile

`vite/features.ts` marks each feature entry as having side effects as it is loaded, and `test/feature-styles.test.ts` builds a small page through that plugin and checks that a class of each of the eight stylesheets is in the CSS. When the package fixes item 1 the plugin can go. Item 2: the shell adds nothing for Me.

## Order and branch

M37 #1608, `lane/next-app/1608`.
