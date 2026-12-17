# Let the Town screen pause in place

## What I need

An `active: boolean` prop on `TownScreen` (and on the module's `Screen`), so that the app can pause the Town's scene, timers and audio while it stays mounted, and resume it. `createTownModule` should pass it through.

## Why

The old shell kept the Town mounted behind the other screens and paused it when another tab or the page went to the background. The Town screen now comes from `createTownModule`, which has no way to pause it. Nothing pauses it when the app goes to the background, and coming back to the Town tab builds the scene again.

## What I am using meanwhile

Nothing pauses it when the app goes to the background. The shell unmounts the Town part when another part's address shows (the module host is keyed by the part), which stops it, and a new visit mounts it and builds the scene again. The test that checked pausing on a backgrounded page was removed with the placeholder Town, and comes back with this.

## Order and branch

M37 #1608, `lane/next-app/1608`. Needed before the airplane-mode and battery checks on phones (M38).
