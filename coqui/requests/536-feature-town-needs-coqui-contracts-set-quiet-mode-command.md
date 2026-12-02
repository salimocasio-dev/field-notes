# 536 feature_town needs coqui_contracts SetQuietMode command

## What I need

Add `final class SetQuietMode extends TownCommand { const SetQuietMode(this.enabled); final bool enabled; }` (with value equality, `hashCode`, and `toString`) to `coqui/packages/core/coqui_contracts/lib/src/town.dart`, and handle `SetQuietMode` in `coqui_world`'s `TownWorldEngine.dispatch` so `TownSnapshot.quietMode` updates and notifies listeners on `TownEngine.changes`.

## Why

Story #536 (`T5.1 feature_town: Home & El colmado playable rooms`) requires a Quiet mode toggle in the room screen that mutes the mic while keeping audio on and synchronizes with `TownEngine` (`TownSnapshot.quietMode` / `TownActivePrompt.allowQuietBubbles`).

## What I am using meanwhile

Local Quiet mode toggle state in `TownRoomScreen` synced with `TownSnapshot.quietMode` and an optional `onQuietModeChanged` callback; mic listening is blocked/cancelled locally while `ClipPlayer.muted` stays unchanged, and `TownQuietReplyBubbles` is strictly gated on `quietMode && snapshot.learnerLevel.index >= CefrLevel.a2.index && prompt.allowQuietBubbles`.

## Order and branch

#536, `lane/feature_town/536`.
