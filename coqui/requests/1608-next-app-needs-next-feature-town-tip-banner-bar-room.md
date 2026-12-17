# Let the Town's first-quest tip banner keep clear of the tab bar

## What I need

`FirstQuestTipBanner` (`.town-tip-banner`, in `quest-sheet.tsx`, rendered by `town-room-screen.tsx`) should leave `--noche-size-above-tab-bar` of room under it when no caption dock follows it. The dock pads its own end by that size (`.town-dock`), but the banner has no bottom room, so while nothing is being said the banner is the last thing on the screen and the tab bar sits on top of it, hiding its "Skip tips" button and the tab names.

## Why

M37 #1608 shows the Town full bleed (the screen runs to the bottom edge; the Town packages pad their own ends). In a fresh Family House at the first step the banner ("Mami (Elena) wants to talk. Tap her.") is flush with the bottom edge and the bar covers it. Once Mami speaks, the dock appears and everything clears the bar.

## What I am using meanwhile

Nothing. The shell cannot fairly fix this without cutting the Town scene short again, which is what the layout change took out.

## Order and branch

M37 #1608, `lane/next-app/1608`. Small: a bottom margin on the banner, or put it inside the dock.
