# Let the Town room pad its own end for the tab bar when no caption dock is shown

## What I need

`.town-room-screen` should leave `--noche-size-above-tab-bar` (plus the bottom safe area) of room at its end whenever no caption dock (`.town-dock`) is on screen. The dock pads its own end, but while nothing is being said there is no dock, so the first-quest tip banner (`.town-tip-banner`, from `FirstQuestTipBanner`) and the target chips end flush with the bottom edge, under the tab bar. The scene (`.town-stage-shell`) must keep running to the bottom edge, as it does now: it is absolutely positioned, so end padding on the room moves only the HUD, the chips and the banner.

## Why

M37 #1608 shows the Town full bleed. In a fresh Family House at the first step ("Mami (Elena) wants to talk. Tap her.") and again at "Tap what glows." the banner sat on top of the tab bar and covered its tab names, so a new player could not leave the Town. Once a caption is showing, the dock appears and everything clears the bar.

## What I am using meanwhile

A rule in `apps/coqui/src/app.css`, for the Town room only, while the tab bar is shown and no dock is on screen:

`.coqui-screen[data-bar='true'][data-bleed='true'] .town-room-screen:not(:has(> .town-dock))` gets `padding-block-end` of the bar's room plus 12px plus the bottom safe area.

A test in `apps/coqui/test/feature-styles.test.ts` checks that a production build keeps it. Remove the rule when the town package pads its own end (and keep the dock from padding it twice).

## Order and branch

M37 #1608, `lane/next-app/1608`. Small.
