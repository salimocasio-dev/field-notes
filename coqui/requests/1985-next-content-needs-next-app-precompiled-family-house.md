## What I need

Pass `'precompiled'` as the third argument to `loadFamilyHouseQuests` at Spanish app startup. Update the startup test to assert that it makes no `.ink` source read. Review whether the app still needs to serve `family_house.ink` for any other consumer and update its asset handling and tests if the file is no longer needed.

## Why

#1985 adds a loader mode that uses the gated Family House Ink and recorded cues generated in the content package. Switching the app call removes the Ink compilation, gate and cue resolution from Spanish startup.

## What I am using meanwhile

The app currently caches its default source-mode load per reader. Content tests exercise both loader modes and compare their complete results.

## Order and branch

#1985 on `lane/next-content/1985`. The app startup and asset serving changes belong to `lane:next-app`.
