# Request: the Town pack loader must not ask for optional files a pack does not have

## What I need
`TownPackLoader` (`coqui_content`, `town_pack_layer_parser.dart`) always asks for the optional layer files (`house_v4_turns.json`, the signs, the audio manifest) even when the pack has none. Ask for an optional layer file only when the pack says it has it, for example when it is named under the manifest's `files`; the Spanish manifest names its own in a content change. Then loading `fr` or `ar` makes no request that answers 404.

## Why
Story 1492. French and Arabic have no `house_v4_turns.json`, so every French or Arabic load logs a 404 in the browser console.

## What I am using meanwhile
The app no longer fetches a pack twice (one `TownPackCache` per run) and no longer asks for `check/fr/` or `check/ar/` files, but this one 404 remains until the loader changes.

## Order and branch
Order `#1492`, branch `lane/app/1492`. The fix is in `coqui_content`.
