# Pass `active` to the Town screen and drop the shell's tab-bar rule

## What I need

Three changes in `apps/coqui`:

1. Pass `active` to the Town module's screen (`TownModuleScreenProps.active`, default true). Send false while another tab is shown or the page is in the background, and true when the Town is showing again. The Town now pauses its scene, its sound and its line and mic timers while `active` is false, and resumes them when it is true.
2. Remove the temporary rule `.coqui-screen[data-bar='true'][data-bleed='true'] .town-room-screen:not(:has(> .town-dock))` in `apps/coqui/src/app.css`, with the comment above it, and the matching assertion in `apps/coqui/test/feature-styles.test.ts`. The town package now pads its own end by the same amount (`.town-room-screen:not(:has(> .town-dock))` in `town.css`), and the dock pads its own end only when it is on screen.
3. Pass `previewModels: true` to `createTownModule` / `TownScreen` when the build holds the 3D model files (`__COQUI_MODELS__` or the `town_extended` pack installed, the same test `createPackStageFactory` gets). The character creator's 3D preview then loads the real body and hair models through `assets`. Without it the preview draws the plain figure and asks for no file, so a build without models makes no 404 request (the real-browser acceptance test fails on those).

## Why

M37 #1608 asked for both (requests `1608-next-app-needs-next-feature-town-active-prop` and `1608-next-app-needs-next-feature-town-tip-banner-bar-room`, now fulfilled and deleted). The package side is done in #1792, so the shell's stand-in rule is a second, duplicate bar rule, and the shell is the only caller that knows when the Town is hidden.

## What I am using meanwhile

The creator preview draws the plain 3D figure (`previewModels` defaults to false). Nothing else is needed to keep working. Until the app passes `active`, the Town stays active (the default), and it still pauses by itself while the page is in the background (`visibilitychange`). The shell's rule and the package's rule give the same value, so they do not conflict.

## Order and branch

M37 #1608 follow-up, from #1792, `lane/next-feature-town/1792`. Small.
