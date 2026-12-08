# App requests feature_town to answer the phone's back in a room with the Town Map

## What I need

In feature_town's `TownEntryScreen`, while the mode is a room (`_TownEntryMode.room`), a `PopScope(canPop: false, onPopInvokedWithResult: ...)` that answers the phone's back by going to the Town Map (the same as the room's Map button / `onOpenMap`). On the map, no `PopScope` of its own, so back there may leave the app as today.

## Why

Story `#1217` hides the tab bar inside rooms and makes the shell's back stay in the Town while a room fills home (the shell forwards it to home's navigator with `maybePop`). Without a room back handler, back in a room does nothing. Story line: "Ensure phone back-button behavior returns from a room to the Town Map cleanly."

## What I am using meanwhile

The shell blocks leaving the app from a room; the room's own Map button still opens the map. Calling `services.onTownRoomModeChanged` is already covered by `#1219`.

## Order and branch

Story `#1217`, branch `lane/app/1217`.
