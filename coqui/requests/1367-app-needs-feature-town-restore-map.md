## What I need

Have `feature_town` remember when the learner is on the Town Map for the
active pack. On reload, restore the map with its back-to-room destination.
Clear that preference when the learner returns to a room or travels into
one. Keep the first character creator and grow-up flow ahead of restoration.

Test by creating a character, tapping the map button in the family house,
and remounting the Town with the same storage. Check that the map appears
without another tap and that the shell receives no room-mode notification
of `true`. Repeat after returning to a room and check that the room opens.

## Why

Story #1367 requires all five tabs after a reload on the map. On main
`71cbd3eb`, the room and map share `#/town`. Reloading that address from
the map with the saved character opened the room at 1280×800, 390×844 and
375×667. In `town_entry_screen.dart`, `initState` selects
`_TownEntryMode.room` for a returning character outside the grow-up flow.
`TownModule` exposes no way for the shell to select the initial view.

## What I am using meanwhile

The shell uses the existing `Services.onTownRoomModeChanged` callback.
The real map button restores all five tabs at each size. Showing them over
a restored room would cover its controls.

## Order and branch

#1367 on `lane/app/1367`.
