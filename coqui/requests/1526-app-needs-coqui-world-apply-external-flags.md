# app needs coqui_world: apply external world flags

## What I need

`TownWorldEngine` needs a way to replace its external (non-engine) world flags without `loadSave`'s transient resets (`a1ExtraIntroQueue`, `companionPokeCycle`) and without a change emission, so dialogue conditions that read `externalWorldFlags` see the flags feature_town writes mid-session.

## Why

Story #1526: `AppTownEngine` is now the one record of the Town save and holds the feature-owned flags itself. The inner world engine only learns them at start, at a home swap, or when an engine-owned value changes (which calls `loadSave`). Between those, dialogue conditions that read `externalWorldFlags` can see an older set.

## What I am using meanwhile

`AppTownEngine` keeps the feature flags itself and only calls `loadSave` when an engine-owned value changes (appearance, life stage, moved-out, A1 stage, current building or room).

## Order and branch

#1526, `lane/app/1526`.
