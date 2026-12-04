# Request: Read `meaning` on Town items

## What I need

In `coqui/packages/core/coqui_content/`, `town_pack_loader.dart` builds each `TownItem` field by field (around line 2183), so it drops the new `meaning`. Read `meaning` as an optional string and pass it to `TownItem`.

For a value that is not a string, or is blank, report an issue in the pack validation list. Do not throw. A missing `meaning` stays valid for every pack.

Then content can fill the meanings for the Spanish pack.

## Why

Story #793 adds `TownItem.meaning` to `coqui_contracts`: the word's meaning in English, shown when the learner taps the word. The French and Arabic proof packs have none, so it must stay optional.

## What I am using meanwhile

`TownItem.meaning` stays null for every item the loader builds.

## Order and branch

#793, `contracts/793`.
