# Request: Send the Quiet mode toggle to the town engine from `feature_town`

## What I need

In `coqui/packages/features/feature_town/`:

1. `TownRoomScreen._toggleQuietMode` (`lib/src/town_room_screen.dart`) dispatches `SetQuietMode(next)` to the town engine when there is one, so the engine knows about Quiet mode, not only the screen's local `_quietMode` flag, and it is saved (`TownWorldEngine.exportSave()` writes `world.quietMode`).
2. Then remove the workaround that carries the toggle across screen rebuilds: `initialQuietMode` and `onQuietModeChanged` in `lib/src/town_room_screen.dart`, and `_quietModeOverride` in `lib/src/town_entry_screen.dart`.
3. The `SetQuietMode()` arm in `tool/dev_main.dart` (still `quiet_mode_not_wired`) emits a snapshot with the new `quietMode`.

## Why

`TownWorldEngine.dispatch` now handles `SetQuietMode`, but `_toggleQuietMode` only sets the screen's flag and calls `onQuietModeChanged`. Until the learner's toggle reaches the engine, it keeps offering speaking prompts (the screen hides the mic on them) and never offers A2+ reply bubbles.

Dispatching the command is not enough on its own to show reply bubbles: the engine only offers them for speakers listed in `TownInteractionConfig.quietReplyOptionsBySpeaker`, which is empty by default, and neither `app` nor `feature_town` passes one today.

## What I am using meanwhile

Nothing is needed in `coqui_world`: its engine tests drive the command directly.

## Order and branch

Order `#724` on branch `lane/coqui_world/724`.
