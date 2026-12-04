## What I need

Populate concise English `meaning` strings on `TownItem` entries across `content/town/es/items.json`, `content/town/fr/items.json`, and `content/town/ar/items.json` (using the optional `meaning` field added in `#856`/`#864`).

## Why

Story `#762` (`lane:feature_town`) implements tap-any-word subtitle meaning lookup per Salim's `#434` / Dec 4 ruling; `feature_town` cannot edit `content/town/*/items.json`.

## What I am using meanwhile

`TownRoomScreen` prefers explicit `TownItem.meaning` when present, and falls back to deriving a concise English gloss from canonical semantic `TownItem.id` prefixes (`item_*`, `verb_*`, `adj_*`, `adv_*`, `phrase_*`, `vform_*`, `num_*`, `pron_*`, `prep_*`, `conj_*`, `interj_*`) on unmodified production packs.

## Order and branch

`#762`, `lane/feature_town/762`.
