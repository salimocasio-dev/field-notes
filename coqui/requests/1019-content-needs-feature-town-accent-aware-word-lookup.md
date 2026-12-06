# Request: Accent-aware word-meaning lookup in `feature_town` (`_wordIndexForPack` and `TownQuestSheet`)

## What I need
Update `feature_town`'s word-meaning lookup (`_wordIndexForPack` in `coqui/packages/features/feature_town/lib/src/town_room_screen.dart` and the upcoming `TownQuestSheet` in `#1020`/`#1021`) so it checks an exact accent-preserving lowercase index **before** falling back to accent-folded `language.normalize(...)`.

## Why
Story `#1019` adds `"imp_refl": "tómate"` to `verb_drink_take` in `content/town/es/items.json` so tapping `"Tómate"` in the quest card `"Tómate el jugo de Mamá."` shows the verb meaning (`toma — drinks / takes`). Because `item_tomato` (`lemma: "tomate"`, `meaning: "tomato"`) appears earlier in `items.json`, folding accents before indexing maps `"tómate"` and `"tomate"` to the same normalized key `"tomate"` and resolves `"Tómate"` to `item_tomato` (`tomato`) instead of `verb_drink_take`. Checking an exact accent-preserving lowercase key first ensures `"tómate"` resolves to `verb_drink_take` while `"tomate"` still resolves to `item_tomato`.

## What I am using meanwhile
`lane:content` cannot edit `coqui/packages/features/feature_town/`. In `content/town/es/items.json`, `verb_drink_take.forms["imp_refl"] = "tómate"` is already present, and `content/town/es/test_es_pack.py` verifies exact accent-preserving lowercase lookup before accent-folded fallback for the Porch Room 1 quest cards.

## Order and branch
Order `#1019`, branch `lane/content/1019`.
